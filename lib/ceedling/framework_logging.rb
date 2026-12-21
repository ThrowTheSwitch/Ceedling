# =========================================================================
#   Ceedling - Test-Centered Build System for C
#   ThrowTheSwitch.org
#   Copyright (c) 2010-26 Mike Karlesky, Mark VanderVoord, & Greg Williams
#   SPDX-License-Identifier: MIT
# =========================================================================

require 'ceedling/constants'

# Carries the messages of the frameworks Ceedling runs in its own process, CMock and Unity's
# test runner generator, to Ceedling's logger.
#
# Ceedling's logger queues each message, and one thread prints the queue in order. A
# framework that prints with its own `puts` bypasses the queue: its line can overtake lines
# queued before it, and on a pipe Ruby writes a `puts` as two writes, so another thread's
# line can land inside it. Every framework message therefore goes through the logger.
#
# Two paths lead there. The hook is the lasting one: a framework that takes a `:logger` in
# its options hands each message, with its level, to `FrameworkLogging.hook`. Until CMock
# and Unity take it, `route` prepends `Puts` into each class that prints, so its bare `puts`
# calls reach the same place. A framework given the hook prints nothing itself, so `route` can
# go once every framework takes the hook and every caller in Ceedling and its plugins hands
# it over.
#
# A routed `puts` can't tell a build from another task, so it logs at LEVELS. In a build,
# GeneratorMocks still sets CMock's verbosity so CMock prints its progress messages only at
# DEBUG, as BUILD_LEVELS would log them.
module FrameworkLogging

  # A framework's levels, named for CMock's verbosity scale (0 errors only, 1 warnings and
  # errors, 2 normal, 3 verbose), and the Ceedling verbosity each logs at
  LEVELS = {
    error:   Verbosity::ERRORS,
    warning: Verbosity::COMPLAIN,
    info:    Verbosity::NORMAL,
    debug:   Verbosity::OBNOXIOUS
  }.freeze

  # The levels in a build, where Ceedling's own progress line names each mock and runner. A
  # framework's normal and verbose messages repeat it, so they log at DEBUG. A task that runs
  # a framework alone, such as the module generator's stub, keeps LEVELS, so its progress shows.
  BUILD_LEVELS = LEVELS.merge( info: Verbosity::DEBUG, debug: Verbosity::DEBUG ).freeze

  # The label a framework prints at the start of a message, and the level it names.
  # Ceedling's logger labels ERRORS and COMPLAIN messages itself, so the framework's own
  # label goes.
  LABELS = { 'ERROR' => :error, 'WARNING' => :warning }.freeze

  LABELED = /\A(ERROR|WARNING):[ \t]*/

  # The hooks a framework calls with a level and a message, at LEVELS and at BUILD_LEVELS.
  # Each finds the logger when it logs, since a framework may keep it longer than any one logger.
  HOOK       = ->( level, message ) { FrameworkLogging.log( level, message ) }
  BUILD_HOOK = ->( level, message ) { FrameworkLogging.log( level, message, levels: BUILD_LEVELS ) }

  @loginator = nil

  class << self
    # The logger set for these messages, else Ceedling's global one
    attr_writer :loginator

    def loginator
      return @loginator || $loginator
    end
  end

  def self.hook
    return HOOK
  end

  def self.build_hook
    return BUILD_HOOK
  end

  # Logs a message at the Ceedling verbosity `levels` gives its level. A level this module
  # doesn't know logs at DEBUG. With no logger, it prints as the framework would.
  def self.log(level, message, levels: LEVELS)
    logger = loginator
    return Kernel.puts( labeled( level, message ) ) if logger.nil?

    logger.log( message, levels.fetch( level, Verbosity::DEBUG ) )
  end

  # A message's level and its text without the framework's label. An unlabeled message is
  # normal information.
  def self.parse(message)
    text  = message.to_s
    match = LABELED.match( text )
    return [:info, text] if match.nil?

    return [LABELS[match[1]], text[match.end( 0 )..]]
  end

  # The text a framework prints for a message of a level, its label restored
  def self.labeled(level, message)
    label = LABELS.key( level )
    return label.nil? ? message : "#{label}: #{message}"
  end

  # Prepends `Puts` into a class once, so its bare `puts` calls reach the logger. A write
  # through an IO, such as a generated file's `output.puts`, is the IO's own and stays.
  def self.route(klass)
    klass.prepend( Puts ) unless klass.ancestors.include?( Puts )
  end

  # A `puts` that logs each message it is given, in turn, as `Kernel#puts` would print
  # each, and with no logger hands them to the class's own `puts`
  module Puts
    private

    def puts(*messages)
      return super if FrameworkLogging.loginator.nil?

      messages = [''] if messages.empty?
      messages.flatten.each do |message|
        FrameworkLogging.log( *FrameworkLogging.parse( message ) )
      end
      return nil
    end
  end

end
