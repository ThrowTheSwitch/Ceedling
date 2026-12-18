# =========================================================================
#   Ceedling - Test-Centered Build System for C
#   ThrowTheSwitch.org
#   Copyright (c) 2010-26 Mike Karlesky, Mark VanderVoord, & Greg Williams
#   SPDX-License-Identifier: MIT
# =========================================================================

require 'ceedling/interview/errors'
require 'ceedling/interview/answer'

module Interview

  # Answer sources decide who answers a question; the questions never know.
  #
  # Every source responds to `answer( question, renderer )`, returning an Answer, and to
  # `interactive?`. Swapping the source is how one interview runs at a terminal, in CI, or
  # from a test script without the consumer changing a line.

  # Takes every question's safe default. Used when nobody can answer: no terminal, a run
  # told to assume answers, or after a person asked for defaults for the rest.
  class DefaultsSource

    def interactive?() = false

    def answer( question, _renderer )
      return Answer.new( question_id: question.id, value: question.safe_default, defaulted: true, source: :default )
    end

  end

  # Answers from a Hash of question id to value, for tests and for answers given ahead of
  # time. Values are held to the same rules as a person's reply, so a script cannot hand a
  # consumer a value the interactive path would have refused.
  class ScriptedSource

    FALLBACKS = %i[safe_default raise].freeze

    def initialize( answers:, fallback: :safe_default )
      raise ArgumentError, "Unknown scripted answer fallback #{fallback.inspect}" unless FALLBACKS.include?( fallback )

      @answers  = answers.to_h { |id, value| [id.to_s, value] }.freeze
      @fallback = fallback
      @defaults = DefaultsSource.new
    end

    def interactive?() = false

    def answer( question, renderer )
      key = question.id.to_s
      return missing( question, renderer ) unless @answers.key?( key )

      return Answer.new( question_id: question.id, value: coerce( question, key ), defaulted: false, source: :scripted )
    end

    private

    def coerce( question, key )
      return question.coerce( @answers[key] )
    rescue InvalidInput => e
      raise ArgumentError, "Scripted answer for '#{key}' is invalid: #{e.message}"
    end

    # A missing answer either falls back like an unattended run, reported as a default since
    # the script did not choose it, or stops the run so an incomplete script is noticed
    def missing( question, renderer )
      raise KeyError, "No scripted answer for '#{question.id}'" if @fallback == :raise

      return @defaults.answer( question, renderer )
    end

  end

  # Asks a person at a terminal, one line of input per reply.
  #
  # Line-based reading works the same in every terminal Ceedling runs in, Windows consoles
  # included, and needs no raw mode. Controls are typed like any other reply: `?` for help,
  # `d` for safe defaults from here on, and `q` to quit. A person who gives too many invalid
  # replies in a row is stopped rather than left looping, which also bounds a misbehaving
  # input stream.
  class ConsoleSource

    MAX_INVALID = 5

    CONTROLS = { '?' => :help, 'd' => :defaults, 'q' => :quit }.freeze

    def initialize( input:, output: )
      @input  = input
      @output = output
      @legend = false
    end

    def interactive?() = true

    # The legend comes before the first question only, and a blank line after every
    # question however it ends
    def answer( question, renderer )
      legend( renderer )
      renderer.question( question )
      return reply( question, renderer )
    ensure
      renderer.answered
    end

    private

    def legend( renderer )
      return if @legend

      renderer.legend
      @legend = true
    end

    def reply( question, renderer )
      invalid = 0
      loop do
        answer = attempt( question, renderer )
        return answer unless answer.nil?
      rescue InvalidInput => e
        invalid += 1
        renderer.problem( e.message )
        raise Aborted.new( :invalid_input, question_id: question.id ) if invalid >= MAX_INVALID
      end
    end

    # One prompt and reply. Returns nil when the reply was a request for help.
    def attempt( question, renderer )
      reply = read_reply( question, renderer )
      control = CONTROLS[reply.downcase]
      return Answer.new( question_id: question.id, value: question.parse( reply ), defaulted: false, source: :user ) if control.nil?

      return control!( control, question, renderer )
    end

    def control!( control, question, renderer )
      raise DefaultsRequested if control == :defaults
      raise Aborted.new( :quit, question_id: question.id ) if control == :quit

      renderer.help( question )
      return nil
    end

    # Chomp removes "\r\n" as well as "\n", so Windows line endings never reach a question
    def read_reply( question, renderer )
      renderer.prompt( question )
      line = @input.gets
      return line.chomp.strip unless line.nil?

      stop( :eof, question )
    rescue Interrupt
      stop( :interrupt, question )
    end

    # Ends the dangling prompt line so whatever the consumer prints next starts cleanly
    def stop( reason, question )
      @output.puts
      raise Aborted.new( reason, question_id: question.id )
    end

  end

end
