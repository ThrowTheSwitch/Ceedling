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
    # behind what it did up to then
    def run(document, steps, events: [])
      outcome = FileOutcome.new( document: document, origins: (1..document.lines.length).to_a, events: events )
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

    def commit(plan, rule, outcome)
      lines, origins = plan.change_set.apply( outcome.document.lines, outcome.origins )
      migrated = outcome.document.with_lines( lines, loader: @loader )
      Verifier.check!( before: outcome.document.data, effects: plan.change_set.effects, after: migrated.data, rule: rule.id )
      outcome.document = migrated
      outcome.origins = origins
    end

    def debug(message)
      @logger&.call( message )
    end
  end
end
