# =========================================================================
#   Ceedling - Test-Centered Build System for C
#   ThrowTheSwitch.org
#   Copyright (c) 2010-26 Mike Karlesky, Mark VanderVoord, & Greg Williams
#   SPDX-License-Identifier: MIT
# =========================================================================

require 'migration/rules/plan'
require 'migration/verify/verifier'

module Migration

  # The outcome for one file: the migrated document, the original line each of its lines
  # came from (nil for added lines), and every event in the order rules produced them
  FileOutcome = Struct.new( :document, :origins, :events, keyword_init: true )

  # Runs version steps over one document, one rule at a time.
  #
  # Each rule plans against the document as the previous rule left it, and its changes are
  # applied, re-parsed, and verified before the next rule runs. Re-parsing per rule costs
  # little for files of configuration size, and buys two things: no rule ever has to
  # coordinate with another (a section one rule creates is simply there for the next), and
  # a verification failure names the one rule responsible.
  class FileMigrator

    def initialize(loader:, context:, session: nil, logger: nil)
      @loader = loader
      @context = context
      @session = session
      @logger = logger
    end

    # `events` collects events as rules produce them, so a run that fails part way leaves
    # behind what it did up to then. `origins` continues the line origins of a document an
    # earlier run produced.
    def run(document, steps, events: [], origins: nil)
      outcome = FileOutcome.new( document: document, origins: origins || (1..document.lines.length).to_a, events: events )
      steps.each do |step|
        step.rules.each { |rule| apply( rule, step, outcome ) }
      end
      return outcome
    end

    private

    def apply(rule, step, outcome)
      plan = plan_for( rule, step, outcome )
      rule.new.apply( plan )
      outcome.events.concat( plan.events )
      changes = plan.change_set
      debug( "Rule #{rule.id} (#{step.version}): #{plan.events.length} event(s), #{changes.changes.length} change(s)" )
      commit( plan, rule, outcome ) unless changes.empty?
    end

    def plan_for(rule, step, outcome)
      return Plan.new( doc: outcome.document, origins: outcome.origins, rule_id: rule.id, step: step.version, context: @context, session: @session )
    end

    # A rule's changes are applied and verified together. Should they fail together (two of
    # them each creating the same missing section, say), each is tried in turn and those
    # that cannot be made are reported as unmigrated, so one rule's collision never ends
    # the run and never reaches the output.
    def commit(plan, rule, outcome)
      install( trial( plan.change_set, rule, outcome ), outcome )
    rescue VerificationError, ParseError => e
      debug( "Rule #{rule.id}: its changes failed together (#{e.message}); trying them one at a time" )
      install( salvage( plan, rule, outcome ), outcome )
    end

    # The document and line origins `changes` produce, verified
    def trial(changes, rule, outcome)
      lines, origins = changes.apply( outcome.document.lines, outcome.origins )
      migrated = outcome.document.with_lines( lines, loader: @loader )
      Verifier.check!( before: outcome.document.data, effects: changes.effects, after: migrated.data, rule: rule.id )
      return [migrated, origins]
    end

    def salvage(plan, rule, outcome)
      kept = ChangeSet.new( protected_spans: outcome.document.index.protected_spans )
      result = [outcome.document, outcome.origins]
      plan.change_set.changes.each do |change|
        candidate = kept.with( change )
        result = trial( candidate, rule, outcome )
        kept = candidate
      rescue VerificationError, ParseError
        plan.revoke( change, 'it collides with another change the same rule makes' )
      end
      return result
    end

    def install(result, outcome)
      outcome.document, outcome.origins = result
    end

    def debug(message)
      @logger&.call( message )
    end
  end
end
