# =========================================================================
#   Ceedling - Test-Centered Build System for C
#   ThrowTheSwitch.org
#   Copyright (c) 2010-26 Mike Karlesky, Mark VanderVoord, & Greg Williams
#   SPDX-License-Identifier: MIT
# =========================================================================

require 'spec_helper'
require 'ceedling/preprocess/preprocessinator_code_finder'
require 'fuzz'

describe PreprocessinatorCodeFinder do

  before(:each) do
    @file_wrapper = double('file_wrapper')
    @finder = described_class.new({ file_wrapper: @file_wrapper })
  end

  context "#find_in_preprocessed_string" do

    # -----------------------------------------------------------------------
    # nil cases
    # -----------------------------------------------------------------------

    it "returns nil for empty content" do
      expect( @finder.find_in_preprocessed_string( "", "int foo(void);" ) ).to be_nil
    end

    it "returns nil when the search string is not present in the content" do
      content = <<~PREPROCESSED
        # 1 "source.c"
        int foo(void) { return 0; }
      PREPROCESSED

      expect( @finder.find_in_preprocessed_string( content, "int bar(void);" ) ).to be_nil
    end

    it "returns nil when no line marker precedes the match" do
      # A marker exists but only after the match — it must not be used
      content = <<~PREPROCESSED
        int foo(void) { return 0; }
        # 5 "source.c"
        int bar(void) { return 1; }
      PREPROCESSED

      expect( @finder.find_in_preprocessed_string( content, "int foo(void) { return 0; }" ) ).to be_nil
    end

    # -----------------------------------------------------------------------
    # Single line marker
    # -----------------------------------------------------------------------

    it "returns the marker line number when code immediately follows the marker" do
      content = <<~PREPROCESSED
        # 5 "source.c"
        int foo(void) { return 0; }
      PREPROCESSED

      expect( @finder.find_in_preprocessed_string( content, "int foo(void) { return 0; }" ) ).to eq 5
    end

    it "returns the marker line number when code immediately follows the marker" do
      content = <<~PREPROCESSED
        # 5 "source.c"
        int foo(void) { return 0; }
      PREPROCESSED

      expect( @finder.find_in_preprocessed_string( content, "int foo(void) { return 0; }" ) ).to eq 5
    end

    it "handles a line marker carrying a single flag" do
      content = <<~PREPROCESSED
        # 7 "source.c" 2
        void process(void);
      PREPROCESSED

      expect( @finder.find_in_preprocessed_string( content, "void process(void);" ) ).to eq 7
    end

    it "handles a line marker carrying multiple flags" do
      content = <<~PREPROCESSED
        # 13 "system/types.h" 3 4
        typedef unsigned int uint32_t;
        # 4 "source.c"
        void init(uint32_t value);
      PREPROCESSED

      expect( @finder.find_in_preprocessed_string( content, "void init(uint32_t value);" ) ).to eq 4
    end

    # -----------------------------------------------------------------------
    # Whitespace-insensitive match
    # -----------------------------------------------------------------------

    it "returns marker linenum plus line offset when whitespace expanded code follows after other lines" do
      # Marker says line 10; two lines of other declarations precede the match,
      # placing the target at source line 12.
      content = <<~PREPROCESSED
        # 10 "source.c"
        void setup(void);
        void teardown(void);
        int   compute(int x)
        {

          return x * 2;
        }
      PREPROCESSED

      expect( @finder.find_in_preprocessed_string( content, "int compute(int x) { return x * 2; }" ) ).to eq 12
    end

    # -----------------------------------------------------------------------
    # Multiple line markers
    # -----------------------------------------------------------------------

    it "uses the closest preceding marker when multiple markers exist before the match" do
      content = <<~PREPROCESSED
        # 1 "header.h" 1
        extern int global_var;
        # 20 "source.c" 2
        int foo(void) { return 0; }
      PREPROCESSED

      # The second marker (line 20) is the last one before the match
      expect( @finder.find_in_preprocessed_string( content, "int foo(void) { return 0; }" ) ).to eq 20
    end

    it "ignores line markers that appear after the match position" do
      content = <<~PREPROCESSED
        # 3 "source.c"
        int found_here(void);
        # 10 "source.c"
        int not_here(void);
      PREPROCESSED

      # The # 10 marker follows the match and must not influence the result
      expect( @finder.find_in_preprocessed_string( content, "int found_here(void);" ) ).to eq 3
    end

    it "handles large line numbers correctly" do
      content = <<~PREPROCESSED
        # 1 "source.c"
        /* file preamble */
        # 247 "source.c"
        static void internal_helper(void) {}
      PREPROCESSED

      expect( @finder.find_in_preprocessed_string( content, "static void internal_helper(void) {}" ) ).to eq 247
    end

    # -----------------------------------------------------------------------
    # Multiline search string
    # -----------------------------------------------------------------------

    it "finds a multiline function body and reports the line of its opening signature" do
      content = <<~PREPROCESSED
        # 15 "module.c"
        int add(int a, int b)
        {
          return a + b;
        }
      PREPROCESSED

      func = <<~FUNCTION
        int add(int a, int b)
        {
          return a + b;
        }
      FUNCTION

      expect( @finder.find_in_preprocessed_string( content, func ) ).to eq 15
    end

    it "reports the correct offset for a multiline match several lines after the marker" do
      # Marker at line 30; two preceding declarations push the function to line 32.
      content = <<~PREPROCESSED
        # 30 "driver.c"
        #define ENABLE  1
        #define DISABLE 0
        void driver_init(int mode)
        {
          if (mode == ENABLE) { setup(); }
        }
      PREPROCESSED

      func = <<~FUNCTION
        void driver_init(int mode)
        {
          if (mode == ENABLE) { setup(); }
        }
      FUNCTION

      expect( @finder.find_in_preprocessed_string( content, func ) ).to eq 32
    end

    # -----------------------------------------------------------------------
    # Realistic preprocessor output
    # -----------------------------------------------------------------------

    it "correctly identifies the source line amid interspersed system header content" do
      # Models real GCC -E output: built-in markers, a system include expansion,
      # a return marker, and then the actual source file content.
      content = <<~PREPROCESSED
        # 1 "source.c"
        # 1 "<built-in>" 1
        # 1 "<command-line>" 1
        # 1 "source.c"
        # 1 "/usr/include/stdint.h" 1 3
        typedef unsigned int uint32_t;
        typedef unsigned char uint8_t;
        # 5 "source.c" 2
        #include <stdint.h>
        uint32_t counter;
        void increment(uint32_t *p) { (*p)++; }
      PREPROCESSED

      # After "# 5 "source.c" 2": line 5 = #include, line 6 = counter, line 7 = increment
      expect( @finder.find_in_preprocessed_string( content, "void increment(uint32_t *p) { (*p)++; }" ) ).to eq 7
    end

  end


  # The code a caller looks for holds no markers, and preprocessor output can hold one inside a
  # function, in place of lines that hold no code
  context 'when a line marker lies within the code' do
    let(:code) { "int f(int v)\n{\n  int r = v;\n  return r;\n}" }

    it 'reports the line of the opening signature' do
      content = %(# 3 "f.c"\nint a;\nint f(int v)\n{\n  int r = v;\n# 15 "f.c"\n  return r;\n}\n)

      expect( @finder.find_in_preprocessed_string( content, code ) ).to eq 4
    end

    it 'reads past a marker with flags, one that is indented and several in a row' do
      content = %(# 3 "f.c"\nint f(int v)\n# 12 "f.c" 3 4\n{\n  int r = v;\n\n  # 20 "f.c"\n# 25 "f.c"\n\n  return r;\n}\n)

      expect( @finder.find_in_preprocessed_string( content, code ) ).to eq 3
    end

    it 'reads past no other line that starts with #' do
      content = %(# 3 "f.c"\nint f(int v)\n{\n  int r = v;\n#pragma once\n  return r;\n}\n)

      expect( @finder.find_in_preprocessed_string( content, code ) ).to be_nil
    end

    it 'reads past no code between two markers' do
      content = %(# 3 "f.c"\nint f(int v)\n{\n  int r = v;\n# 9 "f.c"\n  r++;\n# 15 "f.c"\n  return r;\n}\n)

      expect( @finder.find_in_preprocessed_string( content, code ) ).to be_nil
    end

    context 'at random places' do
      let(:fuzz)   { Fuzz.new( seed_var: 'CODE_FINDER_FUZZ_SEED', seed: 1472, runs_var: 'CODE_FINDER_FUZZ_RUNS', runs: 300 ) }
      let(:random) { fuzz.random }

      it 'finds each function at its own line' do
        fuzz.each_run do |run|
          at, content, starts, codes = random.rand( 1..50 ), +'', [], []
          content << "# #{at} \"f.c\"\n"

          random.rand( 1..4 ).times do |index|
            body = Array.new( random.rand( 0..5 ) ) { |line| "  v += #{run + index + line};" }
            text = ["int f#{index}(int v)", '{', *body, '}']
            starts << at
            codes  << text.join( "\n" )

            text.each do |line|
              content << line << "\n"
              at += 1
              next unless random.rand( 3 ).zero?

              at += random.rand( 1..40 )
              content << "# #{at} \"f.c\"#{' 3' if random.rand( 4 ).zero?}\n"
            end
          end

          expect( codes.map { |text| @finder.find_in_preprocessed_string( content, text ) } ).to eq starts
        end
      end
    end
  end

  context "#find_in_c_string" do

    # -----------------------------------------------------------------------
    # nil cases
    # -----------------------------------------------------------------------

    it "returns nil for empty content" do
      expect( @finder.find_in_c_string( "", "int foo(void);" ) ).to be_nil
    end

    it "returns nil when the search string is not present in the content" do
      content = "int foo(void);\nint bar(void);\n"
      expect( @finder.find_in_c_string( content, "int baz(void);" ) ).to be_nil
    end

    it "does not match code starting in the middle of a longer word" do
      content = "uint tick(void);\nint tick(void);\n"
      expect( @finder.find_in_c_string( content, "int tick(void);" ) ).to eq 2
    end

    it "returns nil when the code appears only inside a longer word" do
      expect( @finder.find_in_c_string( "uint tick(void);\n", "int tick(void);" ) ).to be_nil
    end

    # -----------------------------------------------------------------------
    # Line number arithmetic — no GCC markers, pure newline count
    # -----------------------------------------------------------------------

    it "returns 1 when the match is at the very start of the content" do
      content = "uint32_t sensor_val;\nint x;\n"
      expect( @finder.find_in_c_string( content, "uint32_t sensor_val;" ) ).to eq 1
    end

    it "returns the correct 1-indexed line number for a match on a later line" do
      content = "int a;\nint b;\nint c;\n"
      expect( @finder.find_in_c_string( content, "int c;" ) ).to eq 3
    end

    it "returns the correct line number for a match on the last line with no trailing newline" do
      content = "void foo(void);\nvoid bar(void);\nvoid baz(void);"
      expect( @finder.find_in_c_string( content, "void baz(void);" ) ).to eq 3
    end

    it "locates a declaration several lines into a realistic C header block" do
      content = <<~C
        #include <stdint.h>
        #include <stdbool.h>
        #define MAX_CHANNELS 16
        typedef struct { uint32_t count; } Buffer;
        void buffer_init(Buffer *b);
        bool buffer_full(const Buffer *b);
      C

      expect( @finder.find_in_c_string( content, "void buffer_init(Buffer *b);" ) ).to eq 5
      expect( @finder.find_in_c_string( content, "bool buffer_full(const Buffer *b);" ) ).to eq 6
    end

    # -----------------------------------------------------------------------
    # Multiline search string
    # -----------------------------------------------------------------------

    it "finds a multiline function body and reports the line of its opening signature" do
      content = <<~C
        void setup(void);
        void teardown(void);
        int add(int a, int b)
        {
          return a + b;
        }
      C

      func = <<~FUNCTION
        int add(int a, int b)
        {
          return a + b;
        }
      FUNCTION

      expect( @finder.find_in_c_string( content, func ) ).to eq 3
    end

    it "reports the correct line for a multiline match preceded by declarations and macros" do
      content = <<~C
        #include <stdint.h>
        #define ENABLE  1
        #define DISABLE 0
        void driver_init(int mode)
        {
          if (mode == ENABLE) { setup(); }
        }
      C

      func = <<~FUNCTION
        void driver_init(int mode)
        {
          if (mode == ENABLE) { setup(); }
        }
      FUNCTION

      expect( @finder.find_in_c_string( content, func ) ).to eq 4
    end

    # -----------------------------------------------------------------------
    # Whitespace-insensitive match
    # -----------------------------------------------------------------------

    it "finds a multiline whitespace expanded function body and reports the line of its opening signature" do
      content = <<~C
        void setup(void);
        void teardown(void);
        int add(int a, int b)
        {
            return  a  +  b;


        }
      C

      func = <<~FUNCTION
        int add(int a, int b)
        {
          return a + b;
        }
      FUNCTION

      expect( @finder.find_in_c_string( content, func ) ).to eq 3
    end

    # -----------------------------------------------------------------------
    # Realistic C source
    # -----------------------------------------------------------------------

    it "correctly locates multiple functions in a realistic stripped C source file" do
      content = <<~C
        #include <stdint.h>
        static uint32_t counter = 0;
        void increment(void) { counter++; }
        uint32_t get_count(void) { return counter; }
        void reset(void) { counter = 0; }
      C

      expect( @finder.find_in_c_string( content, "void increment(void) { counter++; }" ) ).to eq 3
      expect( @finder.find_in_c_string( content, "uint32_t get_count(void) { return counter; }" ) ).to eq 4
      expect( @finder.find_in_c_string( content, "void reset(void) { counter = 0; }" ) ).to eq 5
    end

  end

  context "#find_all_in_preprocessed_file" do
    # Built-in markers, a system header, a return marker, then the file's own lines
    let(:content) do
      <<~PREPROCESSED
        # 1 "source.c"
        # 1 "<built-in>" 1
        # 1 "/usr/include/stdint.h" 1 3
        typedef unsigned int uint32_t;
        # 5 "source.c" 2
        uint32_t counter;
        void increment(uint32_t *p) { (*p)++; }
        void reset(uint32_t *p)
        {
          *p = 0;
        }
        # 20 "source.c"
        int done(void) { return 1; }
      PREPROCESSED
    end

    # The file is read once however many functions it holds
    it "opens the file once and returns each code block's source line, in order" do
      expect(@file_wrapper).to receive(:open_with_retry).with('source.c', 'r').once.and_yield(StringIO.new(content))

      lines = @finder.find_all_in_preprocessed_file(
        'source.c', ["int done(void) { return 1; }", "void reset(uint32_t *p)\n{\n  *p = 0;\n}", "void increment(uint32_t *p) { (*p)++; }"]
      )

      expect( lines ).to eq [20, 7, 6]
    end

    it "returns nil for a code block the file does not hold" do
      allow(@file_wrapper).to receive(:open_with_retry).and_yield(StringIO.new(content))

      expect( @finder.find_all_in_preprocessed_file( 'source.c', ["int missing(void) {}", "uint32_t counter;"] ) ).to eq [nil, 5]
    end

    it "returns nil for a code block no line marker precedes" do
      allow(@file_wrapper).to receive(:open_with_retry).and_yield(StringIO.new("int early(void) {}\n#{content}"))

      expect( @finder.find_all_in_preprocessed_file( 'source.c', ["int early(void) {}", "uint32_t counter;"] ) ).to eq [nil, 5]
    end

    it "returns nil for every code block in an empty file" do
      allow(@file_wrapper).to receive(:open_with_retry).and_yield(StringIO.new(''))

      expect( @finder.find_all_in_preprocessed_file( 'source.c', ["int a(void) {}", "int b(void) {}"] ) ).to eq [nil, nil]
    end

    # Opening a file that isn't there yet waits out several retries
    it "opens no file when there is no code to find" do
      expect(@file_wrapper).not_to receive(:open_with_retry)

      expect( @finder.find_all_in_preprocessed_file( 'source.c', [] ) ).to eq []
    end
  end

  context "#find_all_in_c_file" do
    it "opens the source once and returns each code block's line, in order" do
      content = "#include <stdint.h>\nvoid foo(void) {}\nvoid bar(void) {}\n"
      expect(@file_wrapper).to receive(:open).with('source.c', 'r').once.and_yield(StringIO.new(content))

      expect( @finder.find_all_in_c_file( 'source.c', ['void bar(void) {}', 'void foo(void) {}', 'void baz(void) {}'] ) ).to eq [3, 2, nil]
    end

    it "opens no file when there is no code to find" do
      expect(@file_wrapper).not_to receive(:open)

      expect( @finder.find_all_in_c_file( 'source.c', [] ) ).to eq []
    end
  end

end
