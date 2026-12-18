# =========================================================================
#   Ceedling - Test-Centered Build System for C
#   ThrowTheSwitch.org
#   Copyright (c) 2010-26 Mike Karlesky, Mark VanderVoord, & Greg Williams
#   SPDX-License-Identifier: MIT
# =========================================================================

require 'migration/edit/operations'
require 'migration/edit/change_set'
require 'migration/rules/plan_events'
require 'migration/document/key_path'

module Migration

  # Everything a rule can see and do. A rule reads the document through the plan, asks
  # its questions through the plan, and makes every change through the plan, which turns
  # each into a text edit with its data effect and an Event for the log.
  #
  # A change that cannot be made safely in the text (it overlaps another change, touches
  # text an alias refers to, or has no lines of its own) becomes an UNMIGRATED event with
  # the reason, and the configuration is left as it was there. A rule never has to check.
  class Plan
    include PlanEvents

    attr_reader :doc, :events, :change_set, :context

    def initialize(doc:, origins:, rule_id:, step:, context:, session: nil)
      @doc = doc
      @origins = origins
      @rule_id = rule_id
      @step = step
      @context = context
      @session = session
      @operations = Operations.new( doc )
      @change_set = ChangeSet.new( protected_spans: doc.index.protected_spans )
      @events = []
      @made = {}.compare_by_identity
    end

    def value(path, default = nil) = @doc.value( path, default )
    def present?(path) = @doc.present?( path )
    def entry(path) = @doc.entry( path )
    def indirect?(path) = @doc.indirect?( path )

    # Keys (or indexes) of the entries directly under `path`, in file order
    def keys(path)
      return @doc.children( path ).map( &:key )
    end

    def rename_key(path, new_key, reason: nil)
      change = "#{KeyPath.render( path )} ➡️ #{KeyPath.key_token( new_key )}"
      return submit( 'RENAMED', path, change, reason ) { @operations.rename_key( path, new_key ) }
    end

    # A new value in place. `label` is RENAMED for a renamed list value such as a plugin name.
    def rewrite(path, new_value, reason: nil, label: 'REWRITTEN')
      change = "#{KeyPath.render( path )}  #{token( value( path ) )} ➡️ #{token( new_value )}"
      return submit( label, path, change, reason ) { @operations.replace_value( path, new_value ) }
    end

    def remove(path, reason: nil, action: nil)
      return submit( 'REMOVED', path, KeyPath.render( path ), reason, action: action ) { @operations.remove( path ) }
    end

    def move(path, to_path, reason: nil)
      change = "#{KeyPath.render( path )} ➡️ #{KeyPath.render( to_path )}"
      return submit( 'MOVED', path, change, reason, target_path: to_path ) { @operations.move( path, to_path ) }
    end

    # `after` is the key of an existing sibling to place the new entry after (not an Entry);
    # without it the entry goes last among its siblings
    def add(path, new_value, reason: nil, after: nil)
      change = "#{KeyPath.render( path )}: #{token( new_value )}"
      return submit( 'ADDED', path[0...-1], change, reason, target_path: path ) { @operations.insert( path[0...-1], path.last, new_value, after: after ) }
    end

    # The entry at `path` written anew as `new_key: new_value`
    def restructure(path, new_value, new_key: path.last, reason: nil)
      target = path[0...-1] + [new_key]
      change = new_key == path.last ? KeyPath.render( path ) : "#{KeyPath.render( path )} ➡️ #{KeyPath.render( target )}"
      return submit( 'RESTRUCTURED', path, change, reason, target_path: target ) { @operations.rewrite( path, new_key, new_value ) }
    end

    # Comment lines inserted before 0-based line `line` of the current text. The data is
    # unchanged, so the event names no key.
    # Comment lines added before `line`, or in place of the `replace` lines from `line` on
    def add_comment(line, comments, change:, reason: nil, replace: 0)
      made = Change.new( edits: [LinesEdit.new( first_line: line, last_line: line - 1 + replace, lines: comments )], effects: [] )
      return refused( [], change, 'it overlaps another change', nil ) unless @change_set.add( made )

      return @made[made] = record( 'ADDED', [], change, reason: reason, changed: true )
    end

    # A change accepted earlier could not be made after all: its event now says so
    def revoke(change, why)
      event = @made[change]
      revoked( event, why ) unless event.nil?
    end

    # Ask `question`; events recorded inside the block show the decision. Returns the block's
    # value. Without a session (a rule run with no interview) the safe default is taken.
    def decide(question)
      answer = @session.nil? ? nil : @session.ask( question )
      value = answer.nil? ? question.safe_default : answer.value
      @decision = answer.nil? || answer.defaulted? ? :defaulted : :answered
      return yield( value )
    ensure
      @decision = nil
    end

    def decision?
      return !@decision.nil?
    end

    # "Line 12  :project ↳ :options_paths", for question context, using original line
    # numbers, or the path alone for an entry the migration added
    def locate(path)
      lines = lines_of( path )
      return KeyPath.render( path ) if lines.nil?

      return "#{lines.first == lines.last ? "Line #{lines.first}" : "Lines #{lines.first}–#{lines.last}"}  #{KeyPath.render( path )}"
    end

    # A short rendering of a value for the log
    def token(value)
      text = BlockEmitter.new( @doc.style ).flow( value )
      return text.length > 60 ? "#{text[0, 57]}..." : text
    end

    private

    # Make one change, or report why it could not be made
    def submit(label, path, change, reason, action: nil, target_path: nil)
      lines = lines_of( path )
      result = yield
      return refused( path, change, 'it overlaps another change or text an alias refers to', lines ) unless @change_set.add( result.change )

      request = { label: label, path: path, change: change, reason: reason, action: action, target_path: target_path }
      return @made[result.change] = changed( request, lines, result )
    rescue Unsupported => e
      return refused( path, change, e.message, lines )
    end

    # `request` is what submit was asked for: label, path, change, reason, action, target_path
    def changed(request, lines, result)
      event = record( request[:label], request[:path], request[:change], reason: changed_reason( request, result ), action: request[:action],
                      changed: true, lines: lines, target_path: request[:target_path] || result.path )
      event.dropped = original_comments( result.dropped )
      event.relocated = original_comments( result.relocated )
      return event
    end

    # A removal that took its emptied parent with it says so
    def changed_reason(request, result)
      return request[:reason] unless request[:label] == 'REMOVED' && result.path != request[:path]

      return [request[:reason], "#{KeyPath.render( result.path )} was left empty and went too"].compact.join( '; ' )
    end

    def refused(path, change, why, lines)
      return record( 'UNMIGRATED', path, "#{change} not made", reason: "could not be changed safely: #{why}",
                     action: "Make this change by hand: #{change}.", lines: lines )
    end
  end
end
