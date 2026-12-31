# =========================================================================
#   Ceedling - Test-Centered Build System for C
#   ThrowTheSwitch.org
#   Copyright (c) 2010-26 Mike Karlesky, Mark VanderVoord, & Greg Williams
#   SPDX-License-Identifier: MIT
# =========================================================================

# What Ceedling takes for a comment, held against the compiler's own reading.
#
# spec/units/c_comments_spec.rb holds the rules one by one. Here random runs of comment markers,
# quotes and line joins go to both, with no thought to what they mean, and the text left over
# must be the same.

require 'spec_helper'
require 'spec_integration_helper'
require 'support/fuzz'
require 'ceedling/preprocess/c_comment_scanner'

describe 'Comments beside the compiler' do

  include_context 'requires gcc'

  let(:fuzz) { Fuzz.new( seed_var: 'COMPILER_COMMENTS_FUZZ_SEED', seed: 20_318, runs_var: 'COMPILER_COMMENTS_FUZZ_RUNS', runs: 500 ) }

  # The quote in a #pragma has no partner on its line. With one, a comment after it could carry
  # the directive onto the next line, which Ceedling gives as a line of its own.
  let(:pieces) do
    ['/*', '*/', '//', '/', '*', '/*/', '**/', '/**', '//*', "\n", "\n", "\\\n", "\\ \n", ' ', 'x1', '"', "'", '\\"',
     '"/*"', '"//"', %("\\\\\nt//"), %("a\\"b"), %('"'), "'/'", %(L'"'), "u'/*'", "\n#pragma it's /*\n", "\n#pragma it's //\n", "\n#if 0\n don't /*\n#endif\n"]
  end

  # One file for one compiler run. The `*/` ends a comment that a text leaves open, and the name
  # after it shows where the next text starts.
  let(:texts) do
    random = fuzz.random
    Array.new( fuzz.runs ) { |i| "#{Array.new( random.rand( 1..12 ) ) { pieces.sample( random: random ) }.join}\n*/\nEND_#{i}\n" }
  end

  # What is left of each text once its directives are gone, without its blanks
  def tokens(text)
    code = text.lines.reject { |line| line.match?( /^\s*#/ ) }.join
    return code.gsub( /\s+/, '' ).scan( /(.*?)END_(\d+)/ ).to_h { |rest, index| [index.to_i, rest] }
  end

  def compiled(text)
    out, = Open3.capture3( 'gcc -E -P -w -x c -', stdin_data: text )
    return tokens( out )
  end

  def expect_same(read)
    seen = compiled( texts.join )
    expect( seen.size ).to eq( texts.size ), fuzz.label

    differing = texts.each_index.reject { |i| read[i] == seen[i] }
    expect( differing.map { |i| [texts[i], read[i], seen[i]] } ).to eq( [] ), "#{fuzz.label}\n#{differing.first( 3 ).map { |i| [texts[i], read[i], seen[i]].inspect }.join( "\n" )}"
  end

  # The condition is off in every text, and the compiler leaves out what it holds
  def without_skipped(text)
    return text.gsub( /^#if 0\n.*?\n#endif\n/m, '' )
  end

  it 'leaves the same code in the lines given to a search' do
    lines = []
    ParsingParcels.new.code_lines( texts.join ) { |line| lines << line }

    expect_same( tokens( without_skipped( lines.join ) ) )
  end

  it 'leaves the same code in the text of a preprocessed file' do
    scanner = CCommentScanner.new
    text    = texts.join
    code    = scanner.remove( text, scanner.scan( io: StringIO.new( text ) ), mode: CCommentScanner::PRESERVE_LINES )

    expect_same( tokens( without_skipped( code.gsub( /\\[ \t]*\n/, '' ) ) ) )
  end
end
