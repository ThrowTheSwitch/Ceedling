# =========================================================================
#   Ceedling - Test-Centered Build System for C
#   ThrowTheSwitch.org
#   Copyright (c) 2010-26 Mike Karlesky, Mark VanderVoord, & Greg Williams
#   SPDX-License-Identifier: MIT
# =========================================================================


require 'spec_helper'
require 'migration_helper'
require 'migration/edit/operations'
require 'migration/verify/verifier'

# Fuzz specs for the migration's text-and-YAML editing. Whatever configuration a user wrote,
# reading and writing it back must not change a byte, and every edit operation must either
# refuse (Migration::Unsupported) or produce text that parses and holds exactly the data its
# declared effects describe, losing no comment it does not report dropped.
#
# The inputs are random but repeatable. Set MIGRATION_FUZZ_SEED to try others, and
# MIGRATION_FUZZ_ITERATIONS for more of them. A failure names the seed and iteration.
describe 'Migration editing of fuzzed configuration' do
  include MigrationHelper

  SECTION_KEYS = %i[project paths files defines flags tools plugins cmock unity gcov environment extension].freeze
  ENTRY_KEYS = %i[build_root test source include enabled compile link arguments executable use_mocks mock_path name list options].freeze
  WORDS = ['build', 'src/**', 'test/**', 'with space', 'a#b', 'gcc', '-Wall', 'x.c', "'single quoted'", '"double #quoted"', '3', '1.5',
           'TRUE', 'FALSE', ':sym', "'123'", 'é', '~/path'].freeze
  FLOW_WORDS = ['a', 'b c', '-I', 'x.h', '7', "'q, r'"].freeze

  # Random-but-valid YAML in the shapes Ceedling configurations take
  class FuzzYaml
    def initialize(random)
      @random = random
      @comment = 0
      @width = [2, 4].sample( random: random )
      @sequence_indent = [0, @width].sample( random: random )
    end

    def lines
      out = []
      out << '---' if chance( 0.2 )
      out << comment_line( 0 ) if chance( 0.4 )
      anchor = nil
      SECTION_KEYS.sample( @random.rand( 1..5 ), random: @random ).each_with_index do |key, index|
        out << '' if index.positive? && chance( 0.6 )
        out << comment_line( 0 ) if chance( 0.3 )
        if anchor && chance( 0.4 )
          out << ":#{key}: *anchor#{trailing}"
          next
        end
        head = ":#{key}:"
        if anchor.nil? && chance( 0.2 )
          head += ' &anchor'
          anchor = key
        end
        out << head + trailing
        out.concat( mapping( @width, 1 ) )
      end
      out << '...' if chance( 0.1 )
      return out
    end

    private

    def chance(probability)
      return @random.rand < probability
    end

    def comment_line(indent)
      return "#{' ' * indent}#{comment}"
    end

    # Each comment carries a unique token so its survival can be checked
    def comment
      @comment += 1
      return "# c#{@comment}z note"
    end

    def trailing
      return chance( 0.25 ) ? "  #{comment}" : ''
    end

    def word
      return WORDS.sample( random: @random )
    end

    def mapping(indent, depth)
      return ENTRY_KEYS.sample( @random.rand( 1..4 ), random: @random ).flat_map { |key| entry( key, indent, depth ) }
    end

    def entry(key, indent, depth)
      pad = ' ' * indent
      out = chance( 0.25 ) ? [comment_line( indent )] : []
      kinds = %i[scalar scalar null flow_seq flow_map block_seq block_scalar multiline_flow]
      kinds += %i[map map] if depth < 3
      return out + value_lines( kinds.sample( random: @random ), "#{pad}:#{key}:", indent, depth )
    end

    def value_lines(kind, head, indent, depth)
      case kind
      when :scalar         then ["#{head} #{word}#{trailing}"]
      when :null           then ["#{head}#{trailing}"]
      when :flow_seq       then ["#{head} [#{flow_items.join( ', ' )}]#{trailing}"]
      when :flow_map       then ["#{head} {k: #{FLOW_WORDS.sample( random: @random )}, n: 1}#{trailing}"]
      when :multiline_flow then ["#{head} [#{flow_items.first},", "#{' ' * (indent + 2)}last]#{trailing}"]
      when :block_scalar   then ["#{head} |", "#{' ' * (indent + 2)}text # not a comment", "#{' ' * (indent + 2)}more"]
      when :block_seq      then [head + trailing] + block_items( indent + @sequence_indent )
      else [head + trailing] + mapping( indent + @width, depth + 1 )
      end
    end

    def flow_items
      return Array.new( @random.rand( 1..3 ) ) { FLOW_WORDS.sample( random: @random ) }
    end

    def block_items(indent)
      return Array.new( @random.rand( 1..3 ) ).flat_map do
        (chance( 0.2 ) ? [comment_line( indent )] : []) + ["#{' ' * indent}- #{word}#{trailing}"]
      end
    end
  end

  def seed
    return Integer( ENV.fetch( 'MIGRATION_FUZZ_SEED', '20261217' ) )
  end

  def iterations
    return Integer( ENV.fetch( 'MIGRATION_FUZZ_ITERATIONS', '100' ) )
  end

  let(:random) { Random.new( seed ) }

  # Editing a file without a final newline is a known gap (pending in change_set_spec), so the edit
  # example passes `final_newline: true`
  def bytes_for(lines, final_newline: random.rand < 0.9)
    eol = ["\n", "\r\n"].sample( random: random )
    text = lines.join( eol ) + (final_newline ? eol : '')
    bom = random.rand < 0.1 ? "\xEF\xBB\xBF".b : ''.b
    return bom + text.encode( Encoding::UTF_8 ).b
  end

  def fuzz_value
    return [
      'value', 'with space', '123', 'true', ':text', "it's", 'a: b', '', nil, true, false, 42, :sym,
      [], ['a', 'b'], [:x, 'y'], { k: 1 }, { 'plain' => ['z'] }, { k: { nested: :deep } }
    ].sample( random: random )
  end

  def comment_tokens(text)
    return text.scan( /\bc\d+z\b/ ).uniq
  end

  # One random operation on `doc`, or nil when the chosen target does not suit it
  def operation(doc, serial)
    entries = doc.index.entries.values
    return nil if entries.empty?

    entry = entries.sample( random: random )
    operations = Migration::Operations.new( doc )
    description, call = operation_call( doc, operations, entry, serial )
    return [description, call]
  end

  def in_flow?(doc, entry)
    parent = doc.index.entries[entry.parent_path]
    return !parent.nil? && parent.flow?
  end

  # The ancestors of `path` that removing it leaves empty, and so removes too
  def emptied_ancestors(doc, path)
    emptied = []
    parent = path[0...-1]
    while !parent.empty? && doc.children( parent ).length == 1
      emptied << parent
      parent = parent[0...-1]
    end
    return emptied
  end

  # True when removing `path` would leave the document with no entries
  def empties_document?(doc, path)
    top = emptied_ancestors( doc, path ).last || path
    return top.length == 1 && doc.children( [] ).length == 1
  end

  def null_item?(doc, path)
    entry = doc.index.entries[path]
    return !entry.nil? && entry.sequence_item? && entry.null?
  end

  # True when a move to `target` lands in a flow collection
  def flow_target?(doc, target)
    parent = doc.index.entries[target[0...-1]]
    return !parent.nil? && parent.flow?
  end

  # True when `entry` holds an anchor or an alias, which a move can put out of order
  def alias_moved?(doc, entry)
    return doc.lines[(entry.first_line)..(entry.last_line)].any? { |line| line.match?( /[&*]anchor/ ) }
  end

  # True when `path`, or a mapping above it, is anchored text an alias refers to
  def aliased?(doc, path)
    return (1..path.length).any? do |length|
      entry = doc.index.entries[path[0...length]]
      !entry.nil? && doc.index.protected?( entry.first_line, entry.last_line )
    end
  end

  def operation_call(doc, operations, entry, serial)
    path = entry.path
    value = fuzz_value
    # A Symbol or null written into a flow collection is a known gap (pending in operations_spec)
    flow = in_flow?( doc, entry )
    value = 'value' if flow && (value.nil? || value.is_a?( Symbol ))
    key = flow ? "r#{serial}" : :"r#{serial}"
    case random.rand( 6 )
    when 0 then ["rename_key #{path} #{key.inspect}", -> { operations.rename_key( path, key ) }]
    when 1 then ["replace_value #{path} #{value.inspect}", -> { operations.replace_value( path, value ) }]
    when 2
      # Removing every entry from a file that ends with `...` is a known gap (pending in removal_spec)
      return [nil, nil] if empties_document?( doc, path )

      ["remove #{path}", -> { operations.remove( path ) }]
    when 3
      parent = [[], entry.parent_path, path, [:"new#{serial}"]].sample( random: random )
      # Adding to the end of aliased text, or under a null sequence item, are known gaps (pending in
      # operations_spec and effects_spec)
      return [nil, nil] if aliased?( doc, parent ) || null_item?( doc, parent )

      ["insert #{parent} :i#{serial} #{value.inspect}", -> { operations.insert( parent, :"i#{serial}", value ) }]
    when 4
      sections = doc.children( [] ).map { |section| [section.key] }
      target = ([[]] + sections).sample( random: random ) + [:"m#{serial}"]
      # Moving an entry into itself, into a parent its removal empties, into aliased text, into a flow
      # mapping, or an alias above its anchor are known gaps (pending in operations_spec)
      return [nil, nil] if target[0...path.length] == path
      return [nil, nil] if emptied_ancestors( doc, path ).include?( target[0...-1] )
      return [nil, nil] if aliased?( doc, target[0...-1] ) || flow_target?( doc, target ) || alias_moved?( doc, entry )

      ["move #{path} #{target}", -> { operations.move( path, target ) }]
    else
      key = entry.sequence_item? ? entry.key : :"w#{serial}"
      ["rewrite #{path} #{key.inspect} #{value.inspect}", -> { operations.rewrite( path, key, value ) }]
    end
  end

  # Applies one operation's result: the new document, or nil when the change set refused it
  def apply(doc, result)
    set = Migration::ChangeSet.new( protected_spans: doc.index.protected_spans )
    return nil unless set.add( result.change )

    lines, = set.apply( doc.lines, (1..doc.lines.length).to_a )
    after = doc.with_lines( lines, loader: migration_loader )
    Migration::Verifier.check!( before: doc.data, effects: set.effects, after: after.data, rule: 'fuzz' )
    return after
  end

  def check_comments(before, after, result)
    dropped = result.dropped.flat_map { |_line, text| comment_tokens( text ) }
    missing = comment_tokens( before.source.text ) - dropped - comment_tokens( after.source.text )
    raise "comments lost without being reported dropped: #{missing.join( ', ' )}" unless missing.empty?
  end

  def run_operations(doc, log)
    random.rand( 1..4 ).times do |serial|
      description, call = operation( doc, serial )
      break if description.nil?

      log << description
      @current = doc.source.text
      begin
        result = call.call
      rescue Migration::Unsupported
        next
      end
      after = apply( doc, result )
      next if after.nil?

      check_comments( doc, after, result )
      doc = after
    end
  end

  def failure(iteration, bytes, log, error)
    return "Fuzz seed #{seed}, iteration #{iteration}: #{error.class}: #{error.message}\n" \
           "Operations: #{log.join( ' | ' )}\nText before the last operation:\n#{@current}\n" \
           "Input:\n#{bytes.dup.force_encoding( Encoding::UTF_8 )}"
  end

  it 'reads and writes back every file byte for byte' do
    iterations.times do |iteration|
      bytes = bytes_for( FuzzYaml.new( random ).lines )
      written = Migration::TextWriter.render( Migration::SourceText.read( bytes ) )
      expect( written ).to eq( bytes ), "Fuzz seed #{seed}, iteration #{iteration}: round trip changed the file"
    end
  end

  it 'edits only as declared, refusing what it cannot do safely and losing no comment silently' do
    iterations.times do |iteration|
      bytes = bytes_for( FuzzYaml.new( random ).lines, final_newline: true )
      log = []
      begin
        @current = nil
        doc = Migration::ConfigDocument.build( source: Migration::SourceText.read( bytes ), filename: 'fuzz.yml', loader: migration_loader )
        run_operations( doc, log )
      rescue StandardError => e
        raise RSpec::Expectations::ExpectationNotMetError, failure( iteration, bytes, log, e )
      end
    end
  end
end
