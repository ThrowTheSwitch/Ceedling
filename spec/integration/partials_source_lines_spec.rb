# =========================================================================
#   Ceedling - Test-Centered Build System for C
#   ThrowTheSwitch.org
#   Copyright (c) 2010-26 Mike Karlesky, Mark VanderVoord, & Greg Williams
#   SPDX-License-Identifier: MIT
# =========================================================================

# The line numbers a Partial's functions carry, proven with a real preprocessor.
#
# Each function in a Partial opens with a #line directive, and the lines below it are counted from
# there. A coverage report and a debugger read those numbers as the original source's. A
# preprocessor can write one line marker in place of a run of lines that hold no code, and each
# compiler has its own idea of which runs are long enough and what holds no code.
#
# Generation runs through spec/support/integration/partials_generation_integration_helper.rb.

require 'spec_helper'
require 'spec_integration_helper'
require 'partials_generation_integration_helper'

describe 'Source lines in a Partial' do

  include_context 'requires gcc'
  before { skip 'directives-only preprocessing is unavailable' unless directives_only_supported? }

  after(:each) { cleanup_partial( @result ) }

  # Each statement of the form `v += N;` in the source, by its line
  def statements_in(source)
    return numbered( source.lines ).select { |_, text| text.match?( /\Av \+= \d+;\z/ ) }.to_h
  end

  # The same of the generated source, by the line its #line directives give it
  def statements_generated(impl_c)
    at = nil
    lines = impl_c.lines.filter_map do |line|
      directive = line.match( /^#line (\d+)/ )
      next ( at = directive[1].to_i - 1; nil ) if directive

      [at += 1, line.strip] unless at.nil?
    end
    return lines.select { |_, text| text.match?( /\Av \+= \d+;\z/ ) }.to_h
  end

  def numbered(lines)
    return lines.each_with_index.map { |line, index| [index + 1, line.strip] }
  end

  def expect_lines_kept(*runs, extra: {})
    body   = runs.each_with_index.map { |run, index| "  v += #{index};\n#{run}" }.join
    source = "#include \"ticker.h\"\n\nint ticker_step(int v)\n{\n#{body}  v += 99;\n  return v;\n}\n\n" \
             "int ticker_next(int v)\n{\n  v += 100;\n  return v;\n}\n"

    @result = generate_partial(
      module_name: 'ticker', source: source, source_includes: ['ticker.h'], extra: extra, tests_expose: PartializerConfig::PUBLIC,
      header: "#ifndef TICKER_H\n#define TICKER_H\nint ticker_step(int v);\nint ticker_next(int v);\n#endif\n"
    )

    expect( statements_generated( @result.impl_c ) ).to eq statements_in( source )
  end

  [1, 7, 8, 30].each do |count|
    it "keeps them past an #ifdef block that is off and holds #{count} lines" do
      expect_lines_kept( "#ifdef TICKER_OFF\n#{"  v -= 1;\n" * count}#endif\n" )
    end

    it "keeps them past a comment of #{count + 1} lines" do
      expect_lines_kept( "  /* one\n#{"     more\n" * (count - 1)}     end */\n" )
    end

    it "keeps them past #{count} line comments" do
      expect_lines_kept( "  // more\n" * count )
    end

    it "keeps them past #{count} blank lines" do
      expect_lines_kept( "\n" * count )
    end
  end

  # An #include leaves its line behind even where the header brings in no code
  {
    'is empty'                    => '',
    'holds a short block'         => "#ifdef HOOKS\nint hook;\n#endif\n",
    'holds a long block'          => "#ifdef HOOKS\n#{"int hook;\n" * 30}#endif\n",
    'holds a comment'             => "/*\n#{"  more\n" * 12}*/\n"
  }.each do |kind, text|
    it "keeps them past an #include of a header that #{kind}" do
      expect_lines_kept( "#include \"hooks.h\"\n", "#include \"hooks.h\"\n#include \"hooks.h\"\n", "\n\n#include \"hooks.h\"\n#{"\n" * 12}", extra: { 'hooks.h' => text } )
    end
  end

  it 'keeps them past several runs in one function' do
    expect_lines_kept( "#if 0\n#{"  off\n" * 12}#endif\n", "\n" * 20, "  /*\n#{"  more\n" * 9}  */\n\n\n", "#ifdef TICKER_OFF\n#{"\n" * 15}#else\n#endif\n" )
  end

end
