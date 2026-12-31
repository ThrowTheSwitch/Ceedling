# =========================================================================
#   Ceedling - Test-Centered Build System for C
#   ThrowTheSwitch.org
#   Copyright (c) 2010-26 Mike Karlesky, Mark VanderVoord, & Greg Williams
#   SPDX-License-Identifier: MIT
# =========================================================================

require 'ceedling/interview/errors'
require 'ceedling/interview/answer_sources'
require 'ceedling/interview/renderer'

module Interview

  # One run of questions: asks each through the current source and keeps a transcript.
  #
  # The session owns the one piece of state an interview has beyond its answers, which
  # source is answering. A person's `d` switches it to safe defaults for the current and
  # every later question, so a consumer never handles that control itself.
  class Session

    attr_reader :renderer

    # A session for a terminal. Prompting needs a person on both ends, so anything other
    # than an interactive terminal for both input and output takes safe defaults instead
    # of waiting on input that will never come.
    def self.for_console( input: $stdin, output: $stdout, non_interactive: false )
      renderer = Renderer.new( output: output )
      return new( source: DefaultsSource.new, renderer: renderer ) if non_interactive || !terminal?( input, output )

      return new( source: ConsoleSource.new( input: input, output: output ), renderer: renderer )
    end

    def self.terminal?( input, output )
      return input.respond_to?( :tty? ) && input.tty? && output.respond_to?( :tty? ) && output.tty?
    end
    private_class_method :terminal?

    def initialize( source:, renderer: Renderer.new )
      @source     = source
      @renderer   = renderer
      @transcript = []
    end

    def interactive?() = @source.interactive?

    def ask( question )
      answer = ask_source( question )
      @transcript << entry( question, answer )
      return answer
    end

    # A copy, so the consumer can report from it without being able to rewrite history
    def transcript() = @transcript.dup.freeze

    private

    def ask_source( question )
      return @source.answer( question, @renderer )
    rescue DefaultsRequested
      @source = DefaultsSource.new
      @renderer.notice( 'Taking safe defaults for this and all remaining questions.' )
      return @source.answer( question, @renderer )
    end

    def entry( question, answer )
      return {
        id:        question.id,
        title:     question.title,
        answer:    answer.value,
        defaulted: answer.defaulted,
        source:    answer.source
      }.freeze
    end

  end

end
