# =========================================================================
#   Ceedling - Test-Centered Build System for C
#   ThrowTheSwitch.org
#   Copyright (c) 2010-26 Mike Karlesky, Mark VanderVoord, & Greg Williams
#   SPDX-License-Identifier: MIT
# =========================================================================

require 'spec_helper'
require 'ceedling/c_extractor/c_extractor_code_text'
require 'ceedling/c_extractor/c_extractor_functions'
require 'ceedling/c_extractor/c_extractor_types'
require 'stringio'

describe CExtractorFunctions do

  ###
  ### extract_function_signature()
  ###

  describe "#extract_function_signature (private method testing)" do
    # Helper to access private method
    let(:extract_signature) do
      ->(content, type) do
        scanner = StringScanner.new(content)
        functions = CExtractorFunctions.new({ c_extractor_code_text: CExtractorCodeText.new() })
        functions.setup()
        signature = functions.send( :extract_function_signature, scanner, type )
        return [signature, scanner.pos, scanner.rest]
      end
    end

    context "simple signatures from function definitions" do
      it "extracts void function signature with void parameters" do
        content = "void foo(void){"
        signature, pos, rest = extract_signature.call(content, :definition)
        
        expect(signature).to eq("void foo(void)")
        expect(pos).to eq(14)
        expect(rest).to eq("{")
      end

      it "extracts void function signature with no parameters" do
        content = "void foo(){"
        signature, pos, rest = extract_signature.call(content, :definition)
        
        expect(signature).to eq("void foo()")
        expect(pos).to eq(10)
        expect(rest).to eq("{")
      end

      it "extracts void function signature with no parameters and brace after newline" do
        content = "void foo()\n{"
        signature, pos, rest = extract_signature.call(content, :definition)
        
        expect(signature).to eq("void foo()")
        expect(pos).to eq(11)
        expect(rest).to eq("{")
      end

      it "extracts int function signature with no parameters and whitespace between signature and function body brace" do
        content = "int bar(void)    {"
        signature, pos, rest = extract_signature.call(content, :definition)
        
        expect(signature).to eq("int bar(void)")
        expect(pos).to eq(17)
        expect(rest).to eq("{")
      end

      it "extracts signature followed by line comment" do
        content = "void foo(void) // comment\n{"
        signature, pos, rest = extract_signature.call(content, :definition)
        
        expect(signature).to eq("void foo(void)")
        expect(pos).to eq(26)
        expect(rest).to eq("{")
      end
      
      it "extracts function signature with single parameter and comment between signature and function body brace" do
        content = "int add(int x)/* */{ int a;"
        signature, pos, rest = extract_signature.call(content, :definition)
        
        expect(signature).to eq("int add(int x)")
        expect(pos).to eq(19)
        expect(rest).to eq("{ int a;")
      end

      it "extracts function signature with multiple parameters" do
        content = "int multiply(int a, int b){"
        signature, pos, rest = extract_signature.call(content, :definition)
        
        expect(signature).to eq("int multiply(int a, int b)")
        expect(pos).to eq(26)
        expect(rest).to eq("{")
      end

      it "extracts function signature returning pointer" do
        content = "char* getString(void){"
        signature, pos, rest = extract_signature.call(content, :definition)
        
        expect(signature).to eq("char* getString(void)")
        expect(pos).to eq(21)
        expect(rest).to eq("{")
      end

      it "extracts function signature with pointer parameter" do
        content = "void process(int* ptr){"
        signature, pos, rest = extract_signature.call(content, :definition)
        
        expect(signature).to eq("void process(int* ptr)")
        expect(pos).to eq(22)
        expect(rest).to eq("{")
      end
    end

    context "function declarations" do
      it "does not extract signature from declaration" do
        content = "void process(int* ptr);"
        signature, pos, rest = extract_signature.call(content, :definition)
        
        expect(signature).to be_nil
        expect(pos).to eq(0)
        expect(rest).to eq("void process(int* ptr);")
      end

      it "does not extract signature from declaration with whitespace" do
        content = "void process(int* ptr)     ;"
        signature, pos, rest = extract_signature.call(content, :definition)
        
        expect(signature).to be_nil
        expect(pos).to eq(0)
        expect(rest).to eq("void process(int* ptr)     ;")
      end

      it "does not extract signature from declaration with comment" do
        content = "void process(int* ptr)/***/;"
        signature, pos, rest = extract_signature.call(content, :definition)
        
        expect(signature).to be_nil
        expect(pos).to eq(0)
        expect(rest).to eq("void process(int* ptr)/***/;")
      end

      it "does not extract signature from declaration with newline" do
        content = "void process(int* ptr)\n;"
        signature, pos, rest = extract_signature.call(content, :definition)
        
        expect(signature).to be_nil
        expect(pos).to eq(0)
        expect(rest).to eq("void process(int* ptr)\n;")
      end

      it "does extract declaration" do
        content = "void process(int* ptr);"
        signature, pos, rest = extract_signature.call(content, :declaration)
        
        expect(signature).to eq("void process(int* ptr);")
        expect(pos).to eq(23)
        expect(rest).to eq("")
      end

      it "does extract declaration with whitespace" do
        content = "void process(int* ptr)     ;"
        signature, pos, rest = extract_signature.call(content, :declaration)
        
        expect(signature).to eq("void process(int* ptr);")
        expect(pos).to eq(28)
        expect(rest).to eq("")
      end

      it "does extract declaration with comment" do
        content = "void process(int* ptr)/***/;"
        signature, pos, rest = extract_signature.call(content, :declaration)
        
        expect(signature).to eq("void process(int* ptr);")
        expect(pos).to eq(28)
        expect(rest).to eq("")
      end

      it "does extract declaration with newline" do
        content = "void process(int* ptr)\n;"
        signature, pos, rest = extract_signature.call(content, :declaration)
        
        expect(signature).to eq("void process(int* ptr);")
        expect(pos).to eq(24)
        expect(rest).to eq("")
      end
    end

    context "rejecting variable declarations when extracting function declarations" do
      it "rejects simple variable declaration" do
        content = "int x;"
        signature, pos, rest = extract_signature.call(content, :declaration)
        
        expect(signature).to be_nil
        expect(pos).to eq(0)
        expect(rest).to eq("int x;")
      end

      it "rejects pointer variable declaration" do
        content = "int* ptr;"
        signature, pos, rest = extract_signature.call(content, :declaration)
        
        expect(signature).to be_nil
        expect(pos).to eq(0)
        expect(rest).to eq("int* ptr;")
      end

      it "rejects array variable declaration" do
        content = "int arr[10];"
        signature, pos, rest = extract_signature.call(content, :declaration)
        
        expect(signature).to be_nil
        expect(pos).to eq(0)
        expect(rest).to eq("int arr[10];")
      end

      it "rejects function pointer variable declaration" do
        content = "int (*func_ptr)(int, int);"
        signature, pos, rest = extract_signature.call(content, :declaration)
        
        expect(signature).to be_nil
        expect(pos).to eq(0)
        expect(rest).to eq("int (*func_ptr)(int, int);")
      end

      it "rejects const variable declaration" do
        content = "const int MAX_VALUE;"
        signature, pos, rest = extract_signature.call(content, :declaration)
        
        expect(signature).to be_nil
        expect(pos).to eq(0)
        expect(rest).to eq("const int MAX_VALUE;")
      end

      it "rejects static variable declaration" do
        content = "static int counter;"
        signature, pos, rest = extract_signature.call(content, :declaration)
        
        expect(signature).to be_nil
        expect(pos).to eq(0)
        expect(rest).to eq("static int counter;")
      end

      it "rejects struct variable declaration" do
        content = "struct point p;"
        signature, pos, rest = extract_signature.call(content, :declaration)
        
        expect(signature).to be_nil
        expect(pos).to eq(0)
        expect(rest).to eq("struct point p;")
      end

      it "rejects variable with initializer" do
        content = "int value = 42;"
        signature, pos, rest = extract_signature.call(content, :declaration)
        
        expect(signature).to be_nil
        expect(pos).to eq(0)
        expect(rest).to eq("int value = 42;")
      end

      it "rejects array with initializer" do
        content = "int arr[] = {1, 2, 3};"
        signature, pos, rest = extract_signature.call(content, :declaration)
        
        expect(signature).to be_nil
        expect(pos).to eq(0)
        expect(rest).to eq("int arr[] = {1, 2, 3};")
      end

      it "rejects string variable declaration" do
        content = 'char str[] = "hello";'
        signature, pos, rest = extract_signature.call(content, :declaration)
        
        expect(signature).to be_nil
        expect(pos).to eq(0)
        expect(rest).to eq('char str[] = "hello";')
      end

      it "rejects extern variable declaration" do
        content = "extern int global_var;"
        signature, pos, rest = extract_signature.call(content, :declaration)
        
        expect(signature).to be_nil
        expect(pos).to eq(0)
        expect(rest).to eq("extern int global_var;")
      end

      it "rejects volatile variable declaration" do
        content = "volatile int flag;"
        signature, pos, rest = extract_signature.call(content, :declaration)
        
        expect(signature).to be_nil
        expect(pos).to eq(0)
        expect(rest).to eq("volatile int flag;")
      end

      it "rejects typedef'd type variable declaration" do
        content = "size_t length;"
        signature, pos, rest = extract_signature.call(content, :declaration)
        
        expect(signature).to be_nil
        expect(pos).to eq(0)
        expect(rest).to eq("size_t length;")
      end

      it "rejects multi-dimensional array declaration" do
        content = "int matrix[3][4];"
        signature, pos, rest = extract_signature.call(content, :declaration)
        
        expect(signature).to be_nil
        expect(pos).to eq(0)
        expect(rest).to eq("int matrix[3][4];")
      end

      it "rejects pointer to array declaration" do
        content = "int (*ptr)[10];"
        signature, pos, rest = extract_signature.call(content, :declaration)

        expect(signature).to be_nil
        expect(pos).to eq(0)
        expect(rest).to eq("int (*ptr)[10];")
      end

      # A label's ')' ends the declaration, but it closes no parameter list. A basic asm statement
      # at file scope is a label alone.
      it "rejects a variable declaration with an asm label, and a basic asm statement" do
        ['int g asm("g_sym");', 'int g __asm ("g_sym");', 'int g[2] __asm__("g_sym");', 'int (*fp)(int) asm("fp_sym");', 'asm(".globl top_sym");'].each do |content|
          signature, pos, _rest = extract_signature.call(content, :declaration)

          expect(signature).to be_nil, content
          expect(pos).to eq(0)
        end
      end

      it "accepts a function declaration with an asm label" do
        signature, pos, rest = extract_signature.call('int f(void) asm("f_sym"); int g;', :declaration)

        expect(signature).to eq('int f(void) asm("f_sym");')
        expect(pos).to eq(25)
        expect(rest).to eq(' int g;')
      end

      # Unexpanded macros may sit around the label. A function's text holds a parameter list, which
      # is empty or opens with a word, an ellipsis or a C23 attribute. A macro's argument such as
      # `(4)` and a specifier's argument are no parameter list.
      it "accepts a function declaration with a macro ahead of its asm label" do
        ['int f(void) MY_API asm("f_sym");', 'int h(int) DEPRECATED __asm("h_sym");', 'int k(void) MY_API __asm__("k_sym");',
         'int f(int a, char *b) API asm("f_sym");', 'int f(...) API asm("f_sym");', 'int f() API asm("f_sym");',
         'int f(typeof(int) *p) API asm("f_sym");', 'int f([[maybe_unused]] int x) API asm("f_sym");',
         'int f(void) MY_DEPRECATED("use g") API asm("f_sym");', 'int f(void) asm("f_sym") MY_TRAIL;'].each do |content|
          signature, _pos, _rest = extract_signature.call(content, :declaration)

          expect(signature).to eq(content)
        end

        # A line splice, or a directive fallback preprocessing leaves in place, may open the list
        ["int f(\\\n  int x) __asm__(\"f_sym\");", "int f(\n#if WIDE\n  long x\n#else\n  int x\n#endif\n) asm(\"f_sym\");"].each do |content|
          signature, _pos, _rest = extract_signature.call(content, :declaration)

          expect(signature).to start_with('int f('), content
        end

        ['typeof(int) g MY asm("g_sym");', '_Alignas(8) int g asm("g_sym");', 'int MY_ALIGN(4) g __asm__("g_sym");',
         'int SECTION(".data") g __asm__("g_sym");', 'int __attribute((aligned(4))) g asm("g_sym");', 'int g asm("g"), *h asm("h");',
         'int g MY_SECTION(".x") asm("g_sym");'].each do |content|
          signature, _pos, _rest = extract_signature.call(content, :declaration)

          expect(signature).to be_nil, content
        end
      end
    end

    context "function signatures with whitespace variations" do
      it "extracts signature with extra spaces" do
        content = "int    foo   (  int   x  ){"
        signature, pos, rest = extract_signature.call(content, :definition)
        
        expect(signature).to eq("int foo ( int x )")
        expect(pos).to eq(26)
        expect(rest).to eq("{")
      end

      it "extracts clean signature from one with tabs" do
        content = "int\tfoo\t(\tint\tx\t){"
        signature, pos, rest = extract_signature.call(content, :definition)
        
        expect(signature).to eq("int foo ( int x )")
        expect(pos).to eq(17)
        expect(rest).to eq("{")
      end

      it "extracts clean signature from one with newlines" do
        content = "int\nfoo\n(\nint x\n){"
        signature, pos, rest = extract_signature.call(content, :definition)
        
        expect(signature).to eq("int foo ( int x )")
        expect(pos).to eq(17)
        expect(rest).to eq("{")
      end

      it "extracts clean signature from one with mixed whitespace" do
        content = "int \t\n foo \t\n ( \t\n int x \t\n ){"
        signature, pos, rest = extract_signature.call(content, :definition)
        
        expect(signature).to eq("int foo ( int x )")
        expect(pos).to eq(29)
        expect(rest).to eq("{")
      end
    end

    context "complex return types" do
      it "extracts function returning struct" do
        content = "struct point getPoint(void){"
        signature, pos, rest = extract_signature.call(content, :definition)
        
        expect(signature).to eq("struct point getPoint(void)")
        expect(pos).to eq(27)
        expect(rest).to eq("{")
      end

      it "extracts function returning pointer to struct" do
        content = "struct node* getNode(void){"
        signature, pos, rest = extract_signature.call(content, :definition)
        
        expect(signature).to eq("struct node* getNode(void)")
        expect(pos).to eq(26)
        expect(rest).to eq("{")
      end

      it "extracts function returning const pointer" do
        content = "const char* getMessage(void){"
        signature, pos, rest = extract_signature.call(content, :definition)
        
        expect(signature).to eq("const char* getMessage(void)")
        expect(pos).to eq(28)
        expect(rest).to eq("{")
      end

      it "extracts function returning pointer to const" do
        content = "char* const getBuffer(void){"
        signature, pos, rest = extract_signature.call(content, :definition)
        
        expect(signature).to eq("char* const getBuffer(void)")
        expect(pos).to eq(27)
        expect(rest).to eq("{")
      end

      it "extracts function returning unsigned type" do
        content = "unsigned int getValue(void){"
        signature, pos, rest = extract_signature.call(content, :definition)
        
        expect(signature).to eq("unsigned int getValue(void)")
        expect(pos).to eq(27)
        expect(rest).to eq("{")
      end

      it "extracts function returning long long" do
        content = "long long getBigValue(void){"
        signature, pos, rest = extract_signature.call(content, :definition)
        
        expect(signature).to eq("long long getBigValue(void)")
        expect(pos).to eq(27)
        expect(rest).to eq("{")
      end

      it "extracts function returning enum" do
        content = "enum status getStatus(void){"
        signature, pos, rest = extract_signature.call(content, :definition)
        
        expect(signature).to eq("enum status getStatus(void)")
        expect(pos).to eq(27)
        expect(rest).to eq("{")
      end

      it "extracts function returning typedef'd type" do
        content = "size_t getSize(void){"
        signature, pos, rest = extract_signature.call(content, :definition)
        
        expect(signature).to eq("size_t getSize(void)")
        expect(pos).to eq(20)
        expect(rest).to eq("{")
      end

      it "extracts function returning double pointer" do
        content = "char** getStringArray(void){"
        signature, pos, rest = extract_signature.call(content, :definition)
        
        expect(signature).to eq("char** getStringArray(void)")
        expect(pos).to eq(27)
        expect(rest).to eq("{")
      end
    end

    context "complex parameter types" do
      it "extracts function with array parameter" do
        content = "void process(int arr[]){"
        signature, pos, rest = extract_signature.call(content, :definition)
        
        expect(signature).to eq("void process(int arr[])")
        expect(pos).to eq(23)
        expect(rest).to eq("{")
      end

      it "extracts function with sized array parameter" do
        content = "void process(int arr[10]){"
        signature, pos, rest = extract_signature.call(content, :definition)
        
        expect(signature).to eq("void process(int arr[10])")
        expect(pos).to eq(25)
        expect(rest).to eq("{")
      end

      it "extracts function with const parameter" do
        content = "void print(const char* str){"
        signature, pos, rest = extract_signature.call(content, :definition)
        
        expect(signature).to eq("void print(const char* str)")
        expect(pos).to eq(27)
        expect(rest).to eq("{")
      end

      it "extracts function with struct parameter" do
        content = "void update(struct data d){"
        signature, pos, rest = extract_signature.call(content, :definition)
        
        expect(signature).to eq("void update(struct data d)")
        expect(pos).to eq(26)
        expect(rest).to eq("{")
      end

      it "extracts function with pointer to struct parameter" do
        content = "void modify(struct node* n){"
        signature, pos, rest = extract_signature.call(content, :definition)
        
        expect(signature).to eq("void modify(struct node* n)")
        expect(pos).to eq(27)
        expect(rest).to eq("{")
      end

      it "extracts function with multiple complex parameters" do
        content = "int compare(const char* s1, const char* s2, size_t len){"
        signature, pos, rest = extract_signature.call(content, :definition)
        
        expect(signature).to eq("int compare(const char* s1, const char* s2, size_t len)")
        expect(pos).to eq(55)
        expect(rest).to eq("{")
      end

      it "extracts function with function pointer parameter" do
        content = "void callback(void (*func)(int)){"
        signature, pos, rest = extract_signature.call(content, :definition)
        
        expect(signature).to eq("void callback(void (*func)(int))")
        expect(pos).to eq(32)
        expect(rest).to eq("{")
      end

      it "extracts function with complex function pointer parameter" do
        content = "void register(int (*compare)(const void*, const void*)){"
        signature, pos, rest = extract_signature.call(content, :definition)
        
        expect(signature).to eq("void register(int (*compare)(const void*, const void*))")
        expect(pos).to eq(55)
        expect(rest).to eq("{")
      end

      it "extracts function with double pointer parameter" do
        content = "void allocate(char** buffer){"
        signature, pos, rest = extract_signature.call(content, :definition)
        
        expect(signature).to eq("void allocate(char** buffer)")
        expect(pos).to eq(28)
        expect(rest).to eq("{")
      end

      it "extracts function with enum parameter" do
        content = "void setState(enum state s){"
        signature, pos, rest = extract_signature.call(content, :definition)
        
        expect(signature).to eq("void setState(enum state s)")
        expect(pos).to eq(27)
        expect(rest).to eq("{")
      end
    end

    context "function signatures with storage class specifiers" do
      it "extracts static function" do
        content = "static int helper(void){"
        signature, pos, rest = extract_signature.call(content, :definition)
        
        expect(signature).to eq("static int helper(void)")
        expect(pos).to eq(23)
        expect(rest).to eq("{")
      end

      it "extracts inline function" do
        content = "inline int fast(void){"
        signature, pos, rest = extract_signature.call(content, :definition)
        
        expect(signature).to eq("inline int fast(void)")
        expect(pos).to eq(21)
        expect(rest).to eq("{")
      end

      it "extracts extern function" do
        content = "extern void external(void){"
        signature, pos, rest = extract_signature.call(content, :definition)
        
        expect(signature).to eq("extern void external(void)")
        expect(pos).to eq(26)
        expect(rest).to eq("{")
      end

      it "extracts static inline function" do
        content = "static inline int optimize(void){"
        signature, pos, rest = extract_signature.call(content, :definition)
        
        expect(signature).to eq("static inline int optimize(void)")
        expect(pos).to eq(32)
        expect(rest).to eq("{")
      end
    end

    context "function signatures with qualifiers" do
      it "extracts function with const qualifier" do
        content = "const int getValue(void){"
        signature, pos, rest = extract_signature.call(content, :definition)
        
        expect(signature).to eq("const int getValue(void)")
        expect(pos).to eq(24)
        expect(rest).to eq("{")
      end

      it "extracts function with volatile qualifier" do
        content = "volatile int getRegister(void){"
        signature, pos, rest = extract_signature.call(content, :definition)
        
        expect(signature).to eq("volatile int getRegister(void)")
        expect(pos).to eq(30)
        expect(rest).to eq("{")
      end

      it "extracts function with restrict qualifier" do
        content = "void copy(char* restrict dest, const char* restrict src){"
        signature, pos, rest = extract_signature.call(content, :definition)
        
        expect(signature).to eq("void copy(char* restrict dest, const char* restrict src)")
        expect(pos).to eq(56)
        expect(rest).to eq("{")
      end

      it "extracts function with multiple qualifiers" do
        content = "static const volatile int getSpecial(void){"
        signature, pos, rest = extract_signature.call(content, :definition)
        
        expect(signature).to eq("static const volatile int getSpecial(void)")
        expect(pos).to eq(42)
        expect(rest).to eq("{")
      end
    end

    context "function signatures with variadic parameters" do
      it "extracts function with variadic parameters" do
        content = "int printf(const char* format, ...){"
        signature, pos, rest = extract_signature.call(content, :definition)
        
        expect(signature).to eq("int printf(const char* format, ...)")
        expect(pos).to eq(35)
        expect(rest).to eq("{")
      end

      it "extracts function with only variadic parameters" do
        content = "void log(...){"
        signature, pos, rest = extract_signature.call(content, :definition)
        
        expect(signature).to eq("void log(...)")
        expect(pos).to eq(13)
        expect(rest).to eq("{")
      end

      it "extracts function with multiple parameters and variadic" do
        content = "int sprintf(char* buffer, const char* format, ...){"
        signature, pos, rest = extract_signature.call(content, :definition)
        
        expect(signature).to eq("int sprintf(char* buffer, const char* format, ...)")
        expect(pos).to eq(50)
        expect(rest).to eq("{")
      end
    end

    context "function signatures with nested parentheses" do
      it "extracts signature with function pointer return type" do
        content = "int (*getFunction(void))(int, int){"
        signature, pos, rest = extract_signature.call(content, :definition)
        
        expect(signature).to eq("int (*getFunction(void))(int, int)")
        expect(pos).to eq(34)
        expect(rest).to eq("{")
      end

      it "extracts signature with complex function pointer parameter" do
        content = "void sort(int* array, int (*compare)(int, int)){"
        signature, pos, rest = extract_signature.call(content, :definition)
        
        expect(signature).to eq("void sort(int* array, int (*compare)(int, int))")
        expect(pos).to eq(47)
        expect(rest).to eq("{")
      end

      it "extracts signature with multiple function pointer parameters" do
        content = "void process(void (*init)(void), void (*cleanup)(void)){"
        signature, pos, rest = extract_signature.call(content, :definition)
        
        expect(signature).to eq("void process(void (*init)(void), void (*cleanup)(void))")
        expect(pos).to eq(55)
        expect(rest).to eq("{")
      end

      it "extracts signature with nested function pointers" do
        content = "void register(void (*callback)(int (*)(void))){"
        signature, pos, rest = extract_signature.call(content, :definition)
        
        expect(signature).to eq("void register(void (*callback)(int (*)(void)))")
        expect(pos).to eq(46)
        expect(rest).to eq("{")
      end

      it "extracts signature with array of function pointers" do
        content = "void dispatch(void (*handlers[])(int)){"
        signature, pos, rest = extract_signature.call(content, :definition)
        
        expect(signature).to eq("void dispatch(void (*handlers[])(int))")
        expect(pos).to eq(38)
        expect(rest).to eq("{")
      end
    end

    context "function signatures with strings and comments" do
      it "extracts signature with string in default parameter (C++ style, but testing robustness)" do
        content = 'void log(const char* msg = "default"){'
        signature, pos, rest = extract_signature.call(content, :definition)
        
        expect(signature).to eq('void log(const char* msg = "default")')
        expect(pos).to eq(37)
        expect(rest).to eq("{")
      end

      it "extracts signature with parentheses in string" do
        content = 'void print(const char* format = "value: (%d)"){'
        signature, pos, rest = extract_signature.call(content, :definition)
        
        expect(signature).to eq('void print(const char* format = "value: (%d)")')
        expect(pos).to eq(46)
        expect(rest).to eq("{")
      end

      it "extracts signature with character literal containing parenthesis" do
        content = "void process(char c = ')'){"
        signature, pos, rest = extract_signature.call(content, :definition)
        
        expect(signature).to eq("void process(char c = ')')")
        expect(pos).to eq(26)
        expect(rest).to eq("{")
      end
    end

    context "edge cases and boundary conditions" do
      it "extracts very long signature" do
        params = (1..50).map { |i| "int param#{i}" }.join(", ")
        content = "void longFunction(#{params})"
        signature, pos, rest = extract_signature.call(content + '{}', :definition)
        
        expect(signature).to eq(content)
        expect(pos).to eq(content.length)
        expect(rest).to eq("{}")
      end

      it "extracts signature with deeply nested parentheses" do
        content = "void complex(int (*(*(*f)(int))(int))(int)){"
        signature, pos, rest = extract_signature.call(content, :definition)

        expect(signature).to eq("void complex(int (*(*(*f)(int))(int))(int))")
        expect(pos).to eq(43)
        expect(rest).to eq("{")
      end
    end

    context "malformed and unusual signature scanning" do
      it "scans past a lone '/' that doesn't start a comment" do
        content = "void foo(int a/b){"
        signature, pos, rest = extract_signature.call(content, :definition)

        expect(signature).to eq("void foo(int a/b)")
        expect(pos).to eq(17)
        expect(rest).to eq("{")
      end

      it "scans past an escaped quote inside a string literal in the signature" do
        content = 'void foo(char* s = "a\"b"){'
        signature, pos, rest = extract_signature.call(content, :definition)

        expect(signature).to eq('void foo(char* s = "a\"b")')
        expect(pos).to eq(26)
        expect(rest).to eq("{")
      end

      it "rejects an unbalanced extra closing paren" do
        content = "void foo(int a)) {"
        signature, pos, rest = extract_signature.call(content, :definition)

        expect(signature).to be_nil
        expect(pos).to eq(0)
        expect(rest).to eq(content)
      end

      it "rejects a brace reached with no balanced parens seen yet, in :definition mode" do
        content = "void foo{"
        signature, pos, rest = extract_signature.call(content, :definition)

        expect(signature).to be_nil
        expect(pos).to eq(0)
        expect(rest).to eq(content)
      end

      it "rejects a :declaration signature that, after stripping a trailing compiler attribute, doesn't end in a closing paren" do
        # Exactly the shape the surrounding production code's own comment names: without
        # stripping the attribute first, the attribute's own trailing ')' would fool this
        # check into misreading a variable declaration as a function declaration.
        content = "int flag __attribute__((unused));"
        signature, pos, rest = extract_signature.call(content, :declaration)

        expect(signature).to be_nil
        expect(pos).to eq(0)
        expect(rest).to eq(content)
      end

      it "reaches EOF with no terminating ')'/'{'/';' and returns nil" do
        content = "void foo(int a"
        signature, pos, rest = extract_signature.call(content, :definition)

        expect(signature).to be_nil
        expect(pos).to eq(0)
        expect(rest).to eq(content)
      end
    end

    context "real-world C function patterns" do
      it "extracts main function signature" do
        content = "int main(int argc, char* argv[]){"
        signature, pos, rest = extract_signature.call(content, :definition)
        
        expect(signature).to eq("int main(int argc, char* argv[])")
        expect(pos).to eq(32)
        expect(rest).to eq("{")
      end

      it "extracts signal handler signature" do
        content = "void signal_handler(int signum){"
        signature, pos, rest = extract_signature.call(content, :definition)
        
        expect(signature).to eq("void signal_handler(int signum)")
        expect(pos).to eq(31)
        expect(rest).to eq("{")
      end

      it "extracts qsort compare function signature" do
        content = "int compare(const void* a, const void* b){"
        signature, pos, rest = extract_signature.call(content, :definition)
        
        expect(signature).to eq("int compare(const void* a, const void* b)")
        expect(pos).to eq(41)
        expect(rest).to eq("{")
      end

      it "extracts pthread function signature" do
        content = "void* thread_function(void* arg){"
        signature, pos, rest = extract_signature.call(content, :definition)
        
        expect(signature).to eq("void* thread_function(void* arg)")
        expect(pos).to eq(32)
        expect(rest).to eq("{")
      end

      it "extracts interrupt handler signature" do
        content = "void __attribute__((interrupt)) ISR_Handler(void){"
        signature, pos, rest = extract_signature.call(content, :definition)
        
        expect(signature).to eq("void __attribute__((interrupt)) ISR_Handler(void)")
        expect(pos).to eq(49)
        expect(rest).to eq("{")
      end
    end
  end

  ###
  ### extract_function_name()
  ###

  describe "#extract_function_name (private method testing)" do
    # Helper to access private method
    let(:parse_name) do
      ->(signature) do
        functions = CExtractorFunctions.new({ c_extractor_code_text: CExtractorCodeText.new() })
        functions.setup()
        name = functions.send( :extract_function_name, signature )
        return name
      end
    end

    context "simple function names" do
      it "extracts name from void function with void parameters" do
        signature = "void foo(void)"
        name = parse_name.call(signature)
        
        expect(name).to eq("foo")
      end

      it "extracts name from int function with no parameters" do
        signature = "int bar()"
        name = parse_name.call(signature)
        
        expect(name).to eq("bar")
      end

      it "extracts name from function with single parameter" do
        signature = "int add(int x)"
        name = parse_name.call(signature)
        
        expect(name).to eq("add")
      end

      it "extracts name from function with multiple parameters" do
        signature = "int multiply(int a, int b)"
        name = parse_name.call(signature)
        
        expect(name).to eq("multiply")
      end

      it "extracts name from function returning pointer" do
        signature = "char* getString(void)"
        name = parse_name.call(signature)
        
        expect(name).to eq("getString")
      end

      it "extracts name from function with pointer parameter" do
        signature = "void process(int* ptr)"
        name = parse_name.call(signature)
        
        expect(name).to eq("process")
      end
    end

    context "function names with whitespace variations" do
      it "extracts name with extra spaces before parenthesis" do
        signature = "int foo   (int x)"
        name = parse_name.call(signature)
        
        expect(name).to eq("foo")
      end

      it "extracts name with tabs before parenthesis" do
        signature = "int\tfoo\t(int x)"
        name = parse_name.call(signature)
        
        expect(name).to eq("foo")
      end

      it "extracts name with newlines before parenthesis" do
        signature = "int\nfoo\n(int x)"
        name = parse_name.call(signature)
        
        expect(name).to eq("foo")
      end

      it "extracts name with mixed whitespace" do
        signature = "int \t\n foo \t\n (int x)"
        name = parse_name.call(signature)
        
        expect(name).to eq("foo")
      end
    end

    context "complex return types" do
      it "extracts name from function returning struct" do
        signature = "struct point getPoint(void)"
        name = parse_name.call(signature)
        
        expect(name).to eq("getPoint")
      end

      it "extracts name from function returning pointer to struct" do
        signature = "struct node* getNode(void)"
        name = parse_name.call(signature)
        
        expect(name).to eq("getNode")
      end

      it "extracts name from function returning const pointer" do
        signature = "const char* getMessage(void)"
        name = parse_name.call(signature)
        
        expect(name).to eq("getMessage")
      end

      it "extracts name from function returning pointer to const" do
        signature = "char* const getBuffer(void)"
        name = parse_name.call(signature)
        
        expect(name).to eq("getBuffer")
      end

      it "extracts name from function returning unsigned type" do
        signature = "unsigned int getValue(void)"
        name = parse_name.call(signature)
        
        expect(name).to eq("getValue")
      end

      it "extracts name from function returning long long" do
        signature = "long long getBigValue(void)"
        name = parse_name.call(signature)
        
        expect(name).to eq("getBigValue")
      end

      it "extracts name from function returning enum" do
        signature = "enum status getStatus(void)"
        name = parse_name.call(signature)
        
        expect(name).to eq("getStatus")
      end

      it "extracts name from function returning typedef'd type" do
        signature = "size_t getSize(void)"
        name = parse_name.call(signature)
        
        expect(name).to eq("getSize")
      end

      it "extracts name from function returning double pointer" do
        signature = "char** getStringArray(void)"
        name = parse_name.call(signature)
        
        expect(name).to eq("getStringArray")
      end
    end

    context "function names with storage class specifiers" do
      it "extracts name from static function" do
        signature = "static int helper(void)"
        name = parse_name.call(signature)
        
        expect(name).to eq("helper")
      end

      it "extracts name from inline function" do
        signature = "inline int fast(void)"
        name = parse_name.call(signature)
        
        expect(name).to eq("fast")
      end

      it "extracts name from extern function" do
        signature = "extern void external(void)"
        name = parse_name.call(signature)
        
        expect(name).to eq("external")
      end

      it "extracts name from static inline function" do
        signature = "static inline int optimize(void)"
        name = parse_name.call(signature)
        
        expect(name).to eq("optimize")
      end
    end

    context "function names with qualifiers" do
      it "extracts name from function with const qualifier" do
        signature = "const int getValue(void)"
        name = parse_name.call(signature)
        
        expect(name).to eq("getValue")
      end

      it "extracts name from function with volatile qualifier" do
        signature = "volatile int getRegister(void)"
        name = parse_name.call(signature)
        
        expect(name).to eq("getRegister")
      end

      it "extracts name from function with multiple qualifiers" do
        signature = "static const volatile int getSpecial(void)"
        name = parse_name.call(signature)
        
        expect(name).to eq("getSpecial")
      end
    end

    context "function names with nested parentheses" do
      it "extracts name from function pointer return type" do
        signature = "int (*getFunction(void))(int, int)"
        name = parse_name.call(signature)
        
        expect(name).to eq("getFunction")
      end

      it "extracts name from function with function pointer parameter" do
        signature = "void sort(int* array, int (*compare)(int, int))"
        name = parse_name.call(signature)
        
        expect(name).to eq("sort")
      end

      it "extracts name from function with multiple function pointer parameters" do
        signature = "void process(void (*init)(void), void (*cleanup)(void))"
        name = parse_name.call(signature)
        
        expect(name).to eq("process")
      end

      it "extracts name from function with nested function pointers" do
        signature = "void register(void (*callback)(int (*)(void)))"
        name = parse_name.call(signature)
        
        expect(name).to eq("register")
      end

      it "extracts name from function with array of function pointers" do
        signature = "void dispatch(void (*handlers[])(int))"
        name = parse_name.call(signature)

        expect(name).to eq("dispatch")
      end

      # Qualifiers, calling conventions and attributes may sit among the stars ahead of the name
      it "extracts name from function returning a function pointer through decorated stars" do
        expect(parse_name.call("int (* const getConst(void))(int)")).to eq("getConst")
        expect(parse_name.call("int (__cdecl *getCdecl(void))(int)")).to eq("getCdecl")
        expect(parse_name.call("int (* __attribute__((unused)) getUnused(void))(int)")).to eq("getUnused")
      end

      it "extracts name from function returning a function pointer with its name in parentheses" do
        expect(parse_name.call("int (*(getWrapped)(void))(int)")).to eq("getWrapped")
      end

      it "extracts name from function returning a pointer to an array" do
        signature = "int (*getRow(void))[4]"
        name = parse_name.call(signature)

        expect(name).to eq("getRow")
      end
    end

    context "function names with underscores and naming conventions" do
      it "extracts name with leading underscore" do
        signature = "void _internal(void)"
        name = parse_name.call(signature)
        
        expect(name).to eq("_internal")
      end

      it "extracts name with double leading underscore" do
        signature = "void __private(void)"
        name = parse_name.call(signature)
        
        expect(name).to eq("__private")
      end

      it "extracts name with trailing underscore" do
        signature = "void function_(void)"
        name = parse_name.call(signature)
        
        expect(name).to eq("function_")
      end

      it "extracts name with multiple underscores" do
        signature = "void my_long_function_name(void)"
        name = parse_name.call(signature)
        
        expect(name).to eq("my_long_function_name")
      end

      it "extracts camelCase name" do
        signature = "void myFunctionName(void)"
        name = parse_name.call(signature)
        
        expect(name).to eq("myFunctionName")
      end

      it "extracts PascalCase name" do
        signature = "void MyFunctionName(void)"
        name = parse_name.call(signature)
        
        expect(name).to eq("MyFunctionName")
      end

      it "extracts UPPER_CASE name" do
        signature = "void MY_FUNCTION(void)"
        name = parse_name.call(signature)
        
        expect(name).to eq("MY_FUNCTION")
      end
    end

    context "function names with numbers" do
      it "extracts name with trailing number" do
        signature = "void function1(void)"
        name = parse_name.call(signature)
        
        expect(name).to eq("function1")
      end

      it "extracts name with embedded numbers" do
        signature = "void func2tion3(void)"
        name = parse_name.call(signature)
        
        expect(name).to eq("func2tion3")
      end

      it "extracts name with multiple numbers" do
        signature = "void test123(void)"
        name = parse_name.call(signature)
        
        expect(name).to eq("test123")
      end
    end

    context "real-world C function patterns" do
      it "extracts name from main function" do
        signature = "int main(int argc, char* argv[])"
        name = parse_name.call(signature)
        
        expect(name).to eq("main")
      end

      it "extracts name from signal handler" do
        signature = "void signal_handler(int signum)"
        name = parse_name.call(signature)
        
        expect(name).to eq("signal_handler")
      end

      it "extracts name from qsort compare function" do
        signature = "int compare(const void* a, const void* b)"
        name = parse_name.call(signature)
        
        expect(name).to eq("compare")
      end

      it "extracts name from pthread function" do
        signature = "void* thread_function(void* arg)"
        name = parse_name.call(signature)
        
        expect(name).to eq("thread_function")
      end

      it "extracts name from interrupt handler with attributes" do
        signature = "void __attribute__((interrupt)) ISR_Handler(void)"
        name = parse_name.call(signature)
        
        expect(name).to eq("ISR_Handler")
      end

      it "extracts name from constructor function" do
        signature = "void __attribute__((constructor)) init_module(void)"
        name = parse_name.call(signature)
        
        expect(name).to eq("init_module")
      end

      it "extracts name from destructor function" do
        signature = "void __attribute__((destructor)) cleanup_module(void)"
        name = parse_name.call(signature)
        
        expect(name).to eq("cleanup_module")
      end
    end

    context "edge cases" do
      it "extracts name from very long signature" do
        params = (1..50).map { |i| "int param#{i}" }.join(", ")
        signature = "void longFunctionName(#{params})"
        name = parse_name.call(signature)
        
        expect(name).to eq("longFunctionName")
      end

      it "extracts name with deeply nested parentheses in parameters" do
        signature = "void complex(int (*(*f)(int (*)(void)))(void))"
        name = parse_name.call(signature)
        
        expect(name).to eq("complex")
      end

      it "extracts name from function with array parameters with sizes" do
        signature = "void matrix(int arr[10][20][30])"
        name = parse_name.call(signature)
        
        expect(name).to eq("matrix")
      end

      it "extracts name from function with variadic parameters" do
        signature = "int printf(const char* format, ...)"
        name = parse_name.call(signature)
        
        expect(name).to eq("printf")
      end

      it "extracts name from function with restrict qualifier" do
        signature = "void copy(char* restrict dest, const char* restrict src)"
        name = parse_name.call(signature)
        
        expect(name).to eq("copy")
      end

      it "extracts name from function with _Noreturn specifier" do
        signature = "_Noreturn void exit_program(int code)"
        name = parse_name.call(signature)
        
        expect(name).to eq("exit_program")
      end

      it "extracts name from function with __declspec" do
        signature = "__declspec(dllexport) void exported_function(void)"
        name = parse_name.call(signature)
        
        expect(name).to eq("exported_function")
      end

      it "extracts name from function with multiple pointer levels" do
        signature = "void*** getTriplePointer(void)"
        name = parse_name.call(signature)
        
        expect(name).to eq("getTriplePointer")
      end

      it "extracts name from function with const pointer to const" do
        signature = "const char* const getConstString(void)"
        name = parse_name.call(signature)
        
        expect(name).to eq("getConstString")
      end

      it "extracts name from function with volatile pointer" do
        signature = "volatile int* getVolatilePtr(void)"
        name = parse_name.call(signature)
        
        expect(name).to eq("getVolatilePtr")
      end

      it "extracts name from function with struct tag and pointer" do
        signature = "struct my_struct* create_struct(void)"
        name = parse_name.call(signature)
        
        expect(name).to eq("create_struct")
      end

      it "extracts name from function with union return type" do
        signature = "union data getData(void)"
        name = parse_name.call(signature)
        
        expect(name).to eq("getData")
      end

      it "extracts name from function with typedef'd struct" do
        signature = "MyStruct_t createMyStruct(void)"
        name = parse_name.call(signature)
        
        expect(name).to eq("createMyStruct")
      end

      it "extracts name from function with anonymous struct parameter" do
        signature = "void process(struct { int x; int y; } point)"
        name = parse_name.call(signature)
        
        expect(name).to eq("process")
      end

      it "extracts name from function with bit field in struct parameter" do
        signature = "void setBits(struct flags { unsigned int a:1; unsigned int b:1; } f)"
        name = parse_name.call(signature)
        
        expect(name).to eq("setBits")
      end

      it "extracts name from function with complex spacing around asterisks" do
        signature = "char * * * getMultiPointer(void)"
        name = parse_name.call(signature)
        
        expect(name).to eq("getMultiPointer")
      end

      it "extracts name from function with register storage class" do
        signature = "register int fastFunction(void)"
        name = parse_name.call(signature)
        
        expect(name).to eq("fastFunction")
      end

      it "extracts name from function with auto storage class" do
        signature = "auto void localFunction(void)"
        name = parse_name.call(signature)
        
        expect(name).to eq("localFunction")
      end

      it "extracts name from function with _Thread_local specifier" do
        signature = "_Thread_local int getThreadLocal(void)"
        name = parse_name.call(signature)
        
        expect(name).to eq("getThreadLocal")
      end

      it "extracts name from function with _Atomic qualifier" do
        signature = "_Atomic int getAtomic(void)"
        name = parse_name.call(signature)
        
        expect(name).to eq("getAtomic")
      end

      it "extracts name from function with _Bool return type" do
        signature = "_Bool isValid(void)"
        name = parse_name.call(signature)
        
        expect(name).to eq("isValid")
      end

      it "extracts name from function with _Complex type" do
        signature = "double _Complex getComplex(void)"
        name = parse_name.call(signature)
        
        expect(name).to eq("getComplex")
      end

      it "extracts name from function with _Imaginary type" do
        signature = "double _Imaginary getImaginary(void)"
        name = parse_name.call(signature)
        
        expect(name).to eq("getImaginary")
      end

      it "extracts name from function with GCC __attribute__ before name" do
        signature = "void __attribute__((always_inline)) inlineFunc(void)"
        name = parse_name.call(signature)
        
        expect(name).to eq("inlineFunc")
      end

      it "extracts name from function with multiple __attribute__ specifiers" do
        signature = "void __attribute__((noreturn)) __attribute__((cold)) exitFunc(void)"
        name = parse_name.call(signature)
        
        expect(name).to eq("exitFunc")
      end

      it "extracts name from function with __asm__ label" do
        signature = "void myFunction(void) __asm__(\"_myFunction\")"
        name = parse_name.call(signature)
        
        expect(name).to eq("myFunction")
      end

      it "extracts name from function with Windows calling convention" do
        signature = "void __stdcall WindowsFunc(void)"
        name = parse_name.call(signature)
        
        expect(name).to eq("WindowsFunc")
      end

      it "extracts name from function with __cdecl calling convention" do
        signature = "void __cdecl CFunc(void)"
        name = parse_name.call(signature)
        
        expect(name).to eq("CFunc")
      end

      it "extracts name from function with __fastcall calling convention" do
        signature = "void __fastcall FastFunc(void)"
        name = parse_name.call(signature)
        
        expect(name).to eq("FastFunc")
      end

      it "extracts name from function with mixed qualifiers and specifiers" do
        signature = "static inline const volatile unsigned long long int complexFunc(void)"
        name = parse_name.call(signature)
        
        expect(name).to eq("complexFunc")
      end

      it "extracts name from function with array of pointers parameter" do
        signature = "void processArray(int* arr[10])"
        name = parse_name.call(signature)
        
        expect(name).to eq("processArray")
      end

      it "extracts name from function with pointer to array parameter" do
        signature = "void processPointerToArray(int (*arr)[10])"
        name = parse_name.call(signature)
        
        expect(name).to eq("processPointerToArray")
      end

      it "extracts name from function with array of function pointers" do
        signature = "void dispatch(void (*handlers[10])(int))"
        name = parse_name.call(signature)
        
        expect(name).to eq("dispatch")
      end

      it "extracts name from function returning pointer to array" do
        signature = "int (*getArray(void))[10]"
        name = parse_name.call(signature)
        
        expect(name).to eq("getArray")
      end

      it "extracts name from function with VLA parameter" do
        signature = "void processVLA(int n, int arr[n])"
        name = parse_name.call(signature)
        
        expect(name).to eq("processVLA")
      end

      it "extracts name from function with static array parameter" do
        signature = "void processStatic(int arr[static 10])"
        name = parse_name.call(signature)
        
        expect(name).to eq("processStatic")
      end

      it "extracts name from function with restrict and const" do
        signature = "void copy(char* restrict const dest, const char* restrict src)"
        name = parse_name.call(signature)
        
        expect(name).to eq("copy")
      end
    end

    context "malformed or unusual signatures" do
      it "returns nil for empty signature" do
        signature = ""
        name = parse_name.call(signature)
        
        expect(name).to be_nil
      end

      it "returns nil for signature with no parentheses" do
        signature = "void foo"
        name = parse_name.call(signature)
        
        expect(name).to be_nil
      end

      it "returns nil for signature with only return type" do
        signature = "int"
        name = parse_name.call(signature)
        
        expect(name).to be_nil
      end

      it "returns nil for signature with only opening parenthesis" do
        signature = "void foo("
        name = parse_name.call(signature)
        
        expect(name).to be_nil
      end

      it "return nil for signature with unbalanced parentheses" do
        signature = "void foo(int x"
        name = parse_name.call(signature)

        expect(name).to be_nil
      end
    end

    context "MSVC __forceinline specifier" do
      it "extracts name from __forceinline prefixed function" do
        name = parse_name.call("__forceinline void foo(void)")
        expect(name).to eq("foo")
      end

      it "extracts name from static __forceinline function" do
        name = parse_name.call("static __forceinline int compute(int x)")
        expect(name).to eq("compute")
      end

      it "extracts name from __forceinline with pointer return type" do
        name = parse_name.call("__forceinline char* getStr(void)")
        expect(name).to eq("getStr")
      end
    end
  end

  ###
  ### try_extract_function_definition()
  ###

  describe "#try_extract_function_definition" do
    # Helper to access private method and extract function from content
    let(:try_extract) do
      ->(content, filepath='/path/to/source.c') do
        scanner = StringScanner.new(content)
        functions = CExtractorFunctions.new({ c_extractor_code_text: CExtractorCodeText.new() })
        functions.setup()
        success, func = functions.try_extract_function_definition( scanner, filepath )
        return [success, func, scanner.pos, scanner.rest]
      end
    end

    context "successful function extraction" do
      it "extracts simple void function" do
        content = "void foo(void) { int a = 1; }"
        success, func, pos, rest = try_extract.call(content)

        expect(success).to be true
        expect(func.name).to eq("foo")
        expect(func.signature).to eq("void foo(void)")
        expect(func.body).to eq("{ int a = 1; }")
        expect(func.code_block).to eq(content)
        expect(func.line_count).to eq(1)
        expect(func.source_filepath).to eq('/path/to/source.c')
        expect(pos).to eq(content.length)
        expect(rest).to eq("")
      end

      it "assigns source_filepath from filepath argument" do
        content = "void foo(void) { return; }"
        success, func, _, _ = try_extract.call(content, '/custom/path/module.c')

        expect(success).to be true
        expect(func.source_filepath).to eq('/custom/path/module.c')
      end

      it "extracts function with return value" do
        content = "int add(int a, int b) { return a + b; }"
        success, func, _, _ = try_extract.call(content)
        
        expect(success).to be true
        expect(func.name).to eq("add")
        expect(func.signature).to eq("int add(int a, int b)")
        expect(func.body).to eq("{ return a + b; }")
        expect(func.code_block).to eq(content)
        expect(func.line_count).to eq(1)
      end

      it "extracts multi-line function" do
        content = <<~CONTENT
        void process(void) {
          int x = 1;
          int y = 2;
          return x + y;
        }
        CONTENT
        
        success, func, _, _ = try_extract.call(content)
        
        expect(success).to be true
        expect(func.name).to eq("process")
        expect(func.signature).to eq("void process(void)")
        expect(func.body).to eq("{\n  int x = 1;\n  int y = 2;\n  return x + y;\n}")
        expect(func.code_block).to eq(content.strip())
        expect(func.line_count).to eq(5)
      end

      it "extracts function with nested braces" do
        content = "void nested(void) { if (x) { do_something(); } }"
        success, func, _, _ = try_extract.call(content)
        
        expect(success).to be true
        expect(func.name).to eq("nested")
        expect(func.signature).to eq("void nested(void)")
        expect(func.code_block).to eq(content)
        expect(func.body).to eq("{ if (x) { do_something(); } }")
      end

      it "extracts function with complex parameters" do
        content = "void callback(void (*func)(int), int* data) { func(*data); }"
        success, func, _, _ = try_extract.call(content)
        
        expect(success).to be true
        expect(func.name).to eq("callback")
        expect(func.signature).to eq("void callback(void (*func)(int), int* data)")
        expect(func.body).to eq("{ func(*data); }")
        expect(func.code_block).to eq(content)
      end

      it "extracts function with pointer return type" do
        content = "char* getString(void) { return \"hello\"; }"
        success, func, _, _ = try_extract.call(content)
        
        expect(success).to be true
        expect(func.name).to eq("getString")
        expect(func.signature).to eq("char* getString(void)")
        expect(func.body).to eq("{ return \"hello\"; }")
        expect(func.code_block).to eq(content)
      end

      it "extracts function with struct return type" do
        content = "struct point getPoint(void) { struct point p = {0, 0}; return p; }"
        success, func, _, _ = try_extract.call(content)
        
        expect(success).to be true
        expect(func.name).to eq("getPoint")
        expect(func.signature).to eq("struct point getPoint(void)")
        expect(func.body).to eq("{ struct point p = {0, 0}; return p; }")
        expect(func.code_block).to eq(content)
      end

      it "extracts static function" do
        content = "static int helper(void) { return 42; }"
        success, func, _, _ = try_extract.call(content)
        
        expect(success).to be true
        expect(func.name).to eq("helper")
        expect(func.signature).to eq("static int helper(void)")
        expect(func.body).to eq("{ return 42; }")
        expect(func.code_block).to eq(content)
      end

      it "extracts inline function" do
        content = "inline int fast(void) { return 1; }"
        success, func, _, _ = try_extract.call(content)
        
        expect(success).to be true
        expect(func.name).to eq("fast")
        expect(func.signature).to eq("inline int fast(void)")
        expect(func.body).to eq("{ return 1; }")
        expect(func.code_block).to eq(content)
      end

      it "extracts function with attributes" do
        content = "void __attribute__((interrupt)) ISR(void) { handle_interrupt(); }"
        success, func, _, _ = try_extract.call(content)
        
        expect(success).to be true
        expect(func.name).to eq("ISR")
        expect(func.signature).to eq("void __attribute__((interrupt)) ISR(void)")
        expect(func.body).to eq("{ handle_interrupt(); }")
        expect(func.code_block).to eq(content)
      end

      it "extracts function with whitespace before opening brace" do
        content = "void foo(void)   \n\t  { return; }"
        success, func, _, _ = try_extract.call(content)
        
        expect(success).to be true
        expect(func.name).to eq("foo")
        expect(func.signature).to eq("void foo(void)")
        expect(func.body).to eq("{ return; }")
        expect(func.code_block).to eq(content)
      end

      it "extracts function with array parameters" do
        content = "void process(int arr[10]) { arr[0] = 1; }"
        success, func, _, _ = try_extract.call(content)
        
        expect(success).to be true
        expect(func.name).to eq("process")
        expect(func.signature).to eq("void process(int arr[10])")
        expect(func.body).to eq("{ arr[0] = 1; }")
        expect(func.code_block).to eq(content)
      end

      it "extracts function with variadic parameters" do
        content = "int printf(const char* fmt, ...) { return 0; }"
        success, func, _, _ = try_extract.call(content)
        
        expect(success).to be true
        expect(func.name).to eq("printf")
        expect(func.signature).to eq("int printf(const char* fmt, ...)")
        expect(func.body).to eq("{ return 0; }")
        expect(func.code_block).to eq(content)
      end

      it "extracts function with const parameters" do
        content = "void print(const char* str) { puts(str); }"
        success, func, _, _ = try_extract.call(content)
        
        expect(success).to be true
        expect(func.name).to eq("print")
        expect(func.signature).to eq("void print(const char* str)")
        expect(func.body).to eq("{ puts(str); }")
        expect(func.code_block).to eq(content)
      end

      it "extracts function with volatile parameters" do
        content = "int read(volatile int* reg) { return *reg; }"
        success, func, _, _ = try_extract.call(content)
        
        expect(success).to be true
        expect(func.name).to eq("read")
        expect(func.signature).to eq("int read(volatile int* reg)")
        expect(func.body).to eq("{ return *reg; }")
        expect(func.code_block).to eq(content)
      end

      it "extracts function with restrict qualifier" do
        content = "void copy(char* restrict dst, const char* restrict src) { strcpy(dst, src); }"
        success, func, _, _ = try_extract.call(content)
        
        expect(success).to be true
        expect(func.name).to eq("copy")
        expect(func.signature).to eq("void copy(char* restrict dst, const char* restrict src)")
        expect(func.body).to eq("{ strcpy(dst, src); }")
        expect(func.code_block).to eq(content)
      end

      it "extracts function with deeply nested braces" do
        content = "void deep(void) { if (a) { while (b) { for (;;) { break; } } } }"
        success, func, _, _ = try_extract.call(content)
        
        expect(success).to be true
        expect(func.name).to eq("deep")
        expect(func.body).to eq("{ if (a) { while (b) { for (;;) { break; } } } }")
      end

      it "extracts function with string literals containing braces" do
        content = 'void print(void) { printf("{ } braces"); }'
        success, func, _, _ = try_extract.call(content)
        
        expect(success).to be true
        expect(func.name).to eq("print")
        expect(func.body).to eq('{ printf("{ } braces"); }')
      end

      it "extracts function with character literals containing braces" do
        content = "void check(void) { char c = '{'; }"
        success, func, _, _ = try_extract.call(content)
        
        expect(success).to be true
        expect(func.name).to eq("check")
        expect(func.body).to eq("{ char c = '{'; }")
      end

      it "extracts function with comments containing braces (block comment replaced with space)" do
        content = "void func(void) { /* { comment } */ int x = 1; }"
        success, func, _, _ = try_extract.call(content)

        expect(success).to be true
        expect(func.name).to eq("func")
        expect(func.body).to eq("{   int x = 1; }")  # space + comment→space + space after comment
      end

      it "extracts function with line comments containing braces (line comment replaced with space)" do
        content = "void func(void) { // { comment }\nint x = 1; }"
        success, func, _, _ = try_extract.call(content)

        expect(success).to be true
        expect(func.name).to eq("func")
        expect(func.body).to eq("{  int x = 1; }")  # space + comment+newline→space; no leading space on next line
      end

      it "extracts function with struct initialization" do
        content = "void init(void) { struct point p = {1, 2}; }"
        success, func, _, _ = try_extract.call(content)
        
        expect(success).to be true
        expect(func.name).to eq("init")
        expect(func.body).to eq("{ struct point p = {1, 2}; }")
      end

      it "extracts function with array initialization" do
        content = "void setup(void) { int arr[] = {1, 2, 3}; }"
        success, func, _, _ = try_extract.call(content)
        
        expect(success).to be true
        expect(func.name).to eq("setup")
        expect(func.body).to eq("{ int arr[] = {1, 2, 3}; }")
      end

      it "extracts function with compound literal" do
        content = "void use(void) { process((struct point){1, 2}); }"
        success, func, _, _ = try_extract.call(content)
        
        expect(success).to be true
        expect(func.name).to eq("use")
        expect(func.body).to eq("{ process((struct point){1, 2}); }")
      end

      it "extracts function with designated initializers" do
        content = "void init(void) { struct point p = {.x = 1, .y = 2}; }"
        success, func, _, _ = try_extract.call(content)
        
        expect(success).to be true
        expect(func.name).to eq("init")
        expect(func.body).to eq("{ struct point p = {.x = 1, .y = 2}; }")
      end
    end

    # A C23 attribute may lead a definition, ahead of its storage class. The signature keeps it
    # in place, and the storage class is a decorator.
    context "C23 attributes" do
      [
        ['[[nodiscard]] static int f(void) { return 0; }',          ['static'], '[[nodiscard]] int f(void)'],
        ['[[deprecated("a]]b")]] int f(void) { return 0; }',        [],         '[[deprecated("a]]b")]] int f(void)'],
        ['[[maybe_unused]] [[nodiscard]] static int f(int x[2]) { return x[0]; }', ['static'], '[[maybe_unused]] [[nodiscard]] int f(int x[2])']
      ].each do |content, decorators, signature_stripped|
        it "extracts `#{content}`" do
          success, func, _pos, rest = try_extract.call( content )

          expect( success ).to be true
          expect( [func.name, func.decorators, func.signature_stripped, rest] ).to eq ['f', decorators, signature_stripped, '']
        end
      end
    end

    context "function extraction with various body styles" do
      it "extracts function with empty body" do
        content = "void empty(void) {}"
        success, func, _, _ = try_extract.call(content)
        
        expect(success).to be true
        expect(func.name).to eq("empty")
        expect(func.body).to eq("{}")
        expect(func.line_count).to eq(1)
      end

      it "extracts function with only whitespace in body" do
        content = "void whitespace(void) {   \n\t  }"
        success, func, _, _ = try_extract.call(content)
        
        expect(success).to be true
        expect(func.name).to eq("whitespace")
        expect(func.body).to eq("{   \n\t  }")
      end

      it "extracts function with single statement" do
        content = "void single(void) { return; }"
        success, func, _, _ = try_extract.call(content)
        
        expect(success).to be true
        expect(func.name).to eq("single")
        expect(func.body).to eq("{ return; }")
      end

      it "extracts function with multiple statements" do
        content = "void multi(void) { int a = 1; int b = 2; return; }"
        success, func, _, _ = try_extract.call(content)
        
        expect(success).to be true
        expect(func.name).to eq("multi")
        expect(func.body).to eq("{ int a = 1; int b = 2; return; }")
      end

      it "extracts function with switch statement" do
        content = "void switcher(int x) { switch(x) { case 1: break; default: break; } }"
        success, func, _, _ = try_extract.call(content)
        
        expect(success).to be true
        expect(func.name).to eq("switcher")
        expect(func.body).to eq("{ switch(x) { case 1: break; default: break; } }")
      end

      it "extracts function with do-while loop" do
        content = "void loop(void) { do { work(); } while(condition); }"
        success, func, _, _ = try_extract.call(content)
        
        expect(success).to be true
        expect(func.name).to eq("loop")
        expect(func.body).to eq("{ do { work(); } while(condition); }")
      end

      it "extracts function with for loop" do
        content = "void iterate(void) { for(int i = 0; i < 10; i++) { process(i); } }"
        success, func, _, _ = try_extract.call(content)
        
        expect(success).to be true
        expect(func.name).to eq("iterate")
        expect(func.body).to eq("{ for(int i = 0; i < 10; i++) { process(i); } }")
      end

      it "extracts function with while loop" do
        content = "void wait(void) { while(ready()) { check(); } }"
        success, func, _, _ = try_extract.call(content)
        
        expect(success).to be true
        expect(func.name).to eq("wait")
        expect(func.body).to eq("{ while(ready()) { check(); } }")
      end

      it "extracts function with if-else chain" do
        content = "void decide(int x) { if(x > 0) { pos(); } else if(x < 0) { neg(); } else { zero(); } }"
        success, func, _, _ = try_extract.call(content)
        
        expect(success).to be true
        expect(func.name).to eq("decide")
        expect(func.body).to eq("{ if(x > 0) { pos(); } else if(x < 0) { neg(); } else { zero(); } }")
      end

      it "extracts function with ternary operator" do
        content = "int max(int a, int b) { return a > b ? a : b; }"
        success, func, _, _ = try_extract.call(content)
        
        expect(success).to be true
        expect(func.name).to eq("max")
        expect(func.body).to eq("{ return a > b ? a : b; }")
      end

      it "extracts function with goto statement" do
        content = "void jump(void) { goto label; label: return; }"
        success, func, _, _ = try_extract.call(content)
        
        expect(success).to be true
        expect(func.name).to eq("jump")
        expect(func.body).to eq("{ goto label; label: return; }")
      end

      it "extracts function with labeled statement" do
        content = "void labeled(void) { start: process(); goto start; }"
        success, func, _, _ = try_extract.call(content)
        
        expect(success).to be true
        expect(func.name).to eq("labeled")
        expect(func.body).to eq("{ start: process(); goto start; }")
      end
    end

    context "function extraction with preprocessor directives in body" do
      it "extracts function with #ifdef in body" do
        content = "void conditional(void) { #ifdef DEBUG\nlog();\n#endif\n }"
        success, func, _, _ = try_extract.call(content)
        
        expect(success).to be true
        expect(func.name).to eq("conditional")
        expect(func.body).to eq("{ #ifdef DEBUG\nlog();\n#endif\n }")
      end

      it "extracts function with #define in body" do
        content = "void macro(void) { #define LOCAL 1\nint x = LOCAL; }"
        success, func, _, _ = try_extract.call(content)
        
        expect(success).to be true
        expect(func.name).to eq("macro")
        expect(func.body).to eq("{ #define LOCAL 1\nint x = LOCAL; }")
      end

      it "extracts function with #include in body" do
        content = "void include(void) { #include \"local.h\"\nuse_local(); }"
        success, func, _, _ = try_extract.call(content)
        
        expect(success).to be true
        expect(func.name).to eq("include")
        expect(func.body).to eq("{ #include \"local.h\"\nuse_local(); }")
      end

      it "extracts function with #pragma in body" do
        content = "void pragma(void) { #pragma pack(1)\nstruct s { int x; }; }"
        success, func, _, _ = try_extract.call(content)
        
        expect(success).to be true
        expect(func.name).to eq("pragma")
        expect(func.body).to eq("{ #pragma pack(1)\nstruct s { int x; }; }")
      end

      it "extracts function with #error in body" do
        content = "void error(void) { #error \"Not implemented\"\n }"
        success, func, _, _ = try_extract.call(content)
        
        expect(success).to be true
        expect(func.name).to eq("error")
        expect(func.body).to eq("{ #error \"Not implemented\"\n }")
      end

      it "extracts function with #warning in body" do
        content = "void warning(void) { #warning \"Deprecated\"\nold_api(); }"
        success, func, _, _ = try_extract.call(content)
        
        expect(success).to be true
        expect(func.name).to eq("warning")
        expect(func.body).to eq("{ #warning \"Deprecated\"\nold_api(); }")
      end

      it "extracts function with multi-line macro in body" do
        content = "void multiline(void) { #define MACRO(x) \\\n  do { \\\n    work(x); \\\n  } while(0)\nMACRO(1); }"
        success, func, _, _ = try_extract.call(content)
        
        expect(success).to be true
        expect(func.name).to eq("multiline")
      end
    end

    context "function extraction with special characters and literals" do
      it "extracts function with escaped quotes in string" do
        content = 'void quotes(void) { printf("He said \"hello\""); }'
        success, func, _, _ = try_extract.call(content)
        
        expect(success).to be true
        expect(func.name).to eq("quotes")
        expect(func.body).to eq('{ printf("He said \"hello\""); }')
      end

      it "extracts function with escaped backslash in string" do
        content = 'void backslash(void) { printf("path\\\\file"); }'
        success, func, _, _ = try_extract.call(content)
        
        expect(success).to be true
        expect(func.name).to eq("backslash")
        expect(func.body).to eq('{ printf("path\\\\file"); }')
      end

      it "extracts function with newline in string" do
        content = 'void newline(void) { printf("line1\\nline2"); }'
        success, func, _, _ = try_extract.call(content)
        
        expect(success).to be true
        expect(func.name).to eq("newline")
        expect(func.body).to eq('{ printf("line1\\nline2"); }')
      end

      it "extracts function with tab in string" do
        content = 'void tab(void) { printf("col1\\tcol2"); }'
        success, func, _, _ = try_extract.call(content)
        
        expect(success).to be true
        expect(func.name).to eq("tab")
        expect(func.body).to eq('{ printf("col1\\tcol2"); }')
      end

      it "extracts function with hex escape in string" do
        content = 'void hex(void) { char c = "\\x41"; }'
        success, func, _, _ = try_extract.call(content)
        
        expect(success).to be true
        expect(func.name).to eq("hex")
        expect(func.body).to eq('{ char c = "\\x41"; }')
      end

      it "extracts function with octal escape in string" do
        content = 'void octal(void) { char c = "\\101"; }'
        success, func, _, _ = try_extract.call(content)
        
        expect(success).to be true
        expect(func.name).to eq("octal")
        expect(func.body).to eq('{ char c = "\\101"; }')
      end

      it "extracts function with raw string literal (C++11)" do
        content = 'void raw(void) { const char* s = R"(raw { } string)"; }'
        success, func, _, _ = try_extract.call(content)
        
        expect(success).to be true
        expect(func.name).to eq("raw")
        expect(func.body).to eq('{ const char* s = R"(raw { } string)"; }')
      end

      it "extracts function with multi-line string literal" do
        content = "void multiline(void) { printf(\"line1\"\n\"line2\"); }"
        success, func, _, _ = try_extract.call(content)
        
        expect(success).to be true
        expect(func.name).to eq("multiline")
        expect(func.body).to eq("{ printf(\"line1\"\n\"line2\"); }")
      end

      it "extracts function with character literal" do
        content = "void character(void) { char c = 'A'; }"
        success, func, _, _ = try_extract.call(content)
        
        expect(success).to be true
        expect(func.name).to eq("character")
        expect(func.body).to eq("{ char c = 'A'; }")
      end
    end

    context "extracting multiple functions from same content" do
      it "extracts two simple functions in sequence" do
        content = "void first(void) { int a = 1; }\nvoid second(void) { int b = 2; }"
        filepath = '/path/to/source.c'
        scanner = StringScanner.new(content)
        functions = CExtractorFunctions.new({ c_extractor_code_text: CExtractorCodeText.new() })
        functions.setup()

        success1, func1 = functions.try_extract_function_definition(scanner, filepath)
        expect(success1).to be true
        expect(func1.name).to eq("first")
        expect(func1.body).to eq("{ int a = 1; }")
        expect(func1.source_filepath).to eq(filepath)

        success2, func2 = functions.try_extract_function_definition(scanner, filepath)
        expect(success2).to be true
        expect(func2.name).to eq("second")
        expect(func2.body).to eq("{ int b = 2; }")
        expect(func2.source_filepath).to eq(filepath)

        expect(scanner.eos?).to be true
      end

      it "extracts three functions with different signatures" do
        content = <<~CONTENT
        int add(int a, int b) { return a + b; }

        void print(const char* msg) { printf("%s", msg); }

        static inline bool check(void) { return true; }

        CONTENT
        filepath = '/path/to/source.c'
        scanner = StringScanner.new(content)
        code_text = CExtractorCodeText.new()
        functions = CExtractorFunctions.new({ c_extractor_code_text: code_text })
        functions.setup()

        success1, func1 = functions.try_extract_function_definition(scanner, filepath)
        expect(success1).to be true
        expect(func1.name).to eq("add")
        expect(func1.signature).to eq("int add(int a, int b)")
        expect(func1.source_filepath).to eq(filepath)

        success2, func2 = functions.try_extract_function_definition(scanner, filepath)
        expect(success2).to be true
        expect(func2.name).to eq("print")
        expect(func2.signature).to eq("void print(const char* msg)")
        expect(func2.source_filepath).to eq(filepath)

        success3, func3 = functions.try_extract_function_definition(scanner, filepath)
        expect(success3).to be true
        expect(func3.name).to eq("check")
        expect(func3.signature).to eq("static inline bool check(void)")
        expect(func3.source_filepath).to eq(filepath)

        code_text.skip_deadspace(scanner)

        expect(scanner.eos?).to be true
      end

      it "extracts functions separated by comments" do
        content = <<~CONTENT
        void first(void) { work(); }
        // Comment between functions
        void second(void) { more_work(); }
        /* Multi-line comment
         * between functions
         */
        void third(void) { final_work(); }
        CONTENT
        filepath = '/path/to/source.c'
        scanner = StringScanner.new(content)
        functions = CExtractorFunctions.new({ c_extractor_code_text: CExtractorCodeText.new() })
        functions.setup()

        success1, func1 = functions.try_extract_function_definition(scanner, filepath)
        expect(success1).to be true
        expect(func1.name).to eq("first")
        expect(func1.source_filepath).to eq(filepath)

        success2, func2 = functions.try_extract_function_definition(scanner, filepath)
        expect(success2).to be true
        expect(func2.name).to eq("second")
        expect(func2.source_filepath).to eq(filepath)

        success3, func3 = functions.try_extract_function_definition(scanner, filepath)
        expect(success3).to be true
        expect(func3.name).to eq("third")
        expect(func3.source_filepath).to eq(filepath)
      end
    end

    context "partial result when the function body's braces never balance" do
      it "returns false with a partial CFunctionDefinition, not a bare failure" do
        content = "void foo(int a) { int x = 1;"
        success, func, pos, rest = try_extract.call(content)

        expect(success).to be false
        expect(func.name).to eq("foo")
        expect(func.signature).to eq("void foo(int a)")
        expect(func.code_block).to eq(content)
        expect(func.body).to be_nil
        expect(pos).to eq(content.length)
        expect(rest).to eq("")
      end
    end
  end

  describe "#clean_signature" do
    let(:functions) do
      f = CExtractorFunctions.new({ c_extractor_code_text: CExtractorCodeText.new() })
      f.setup()
      f
    end

    it "removes carriage return and newline" do
      signature = "void foo(int a,\r\nint b)"
      result = functions.send(:clean_signature, signature)
      expect(result).to eq("void foo(int a, int b)")
    end

    it "removes standalone carriage return" do
      signature = "void foo(int a,\rint b)"
      result = functions.send(:clean_signature, signature)
      expect(result).to eq("void foo(int a, int b)")
    end

    it "removes standalone newline" do
      signature = "void foo(int a,\nint b)"
      result = functions.send(:clean_signature, signature)
      expect(result).to eq("void foo(int a, int b)")
    end

    it "removes tabs" do
      signature = "void\tfoo(int\ta,\tint\tb)"
      result = functions.send(:clean_signature, signature)
      expect(result).to eq("void foo(int a, int b)")
    end

    it "collapses multiple spaces into single space" do
      signature = "void    foo(int     a,   int    b)"
      result = functions.send(:clean_signature, signature)
      expect(result).to eq("void foo(int a, int b)")
    end

    it "removes C-style block comments" do
      signature = "void /* comment */ foo(int a)"
      result = functions.send(:clean_signature, signature)
      expect(result).to eq("void foo(int a)")
    end

    it "removes multi-line C-style block comments" do
      signature = "void /* multi\nline\ncomment */ foo(int a)"
      result = functions.send(:clean_signature, signature)
      expect(result).to eq("void foo(int a)")
    end

    it "keeps the signature after a line-comment marker inside a block comment" do
      signature = "int f(int a /* see http://x */, int b)"
      result = functions.send(:clean_signature, signature)
      expect(result).to eq("int f(int a , int b)")
    end

    it "keeps comment markers inside a string literal" do
      signature = 'void f(char *url) __attribute__((annotate("http://example.com/*not a comment*/")))'
      result = functions.send(:clean_signature, signature)
      expect(result).to eq(signature)
    end

    it "removes multiple C-style block comments" do
      signature = "void /* comment1 */ foo /* comment2 */ (int a)"
      result = functions.send(:clean_signature, signature)
      expect(result).to eq("void foo (int a)")
    end

    it "strips leading whitespace" do
      signature = "   void foo(int a)"
      result = functions.send(:clean_signature, signature)
      expect(result).to eq("void foo(int a)")
    end

    it "strips trailing whitespace" do
      signature = "void foo(int a)   "
      result = functions.send(:clean_signature, signature)
      expect(result).to eq("void foo(int a)")
    end

    it "strips leading and trailing whitespace" do
      signature = "   void foo(int a)   "
      result = functions.send(:clean_signature, signature)
      expect(result).to eq("void foo(int a)")
    end

    it "handles empty signature" do
      signature = ""
      result = functions.send(:clean_signature, signature)
      expect(result).to eq("")
    end

    it "handles signature with only whitespace" do
      signature = "   \t\n\r\n   "
      result = functions.send(:clean_signature, signature)
      expect(result).to eq("")
    end

    it "handles signature with only comments" do
      signature = "/* comment */"
      result = functions.send(:clean_signature, signature)
      expect(result).to eq("")
    end

    it "preserves single spaces between tokens" do
      signature = "void foo(int a, int b)"
      result = functions.send(:clean_signature, signature)
      expect(result).to eq("void foo(int a, int b)")
    end

    it "handles complex signature with all whitespace types" do
      signature = "void\t\r\nfoo(\nint\ta,\r\nint   b\t)"
      result = functions.send(:clean_signature, signature)
      expect(result).to eq("void foo( int a, int b )")
    end

    it "handles signature with nested comments" do
      signature = "void /* outer /* inner */ outer */ foo(int a)"
      result = functions.send(:clean_signature, signature)
      expect(result).to eq("void outer */ foo(int a)")
    end

    it "handles signature with comment containing special characters" do
      signature = "void /* comment with {braces} and (parens) */ foo(int a)"
      result = functions.send(:clean_signature, signature)
      expect(result).to eq("void foo(int a)")
    end

    it "handles signature with pointer types" do
      signature = "void  *  foo(int  *  a,  char  **  b)"
      result = functions.send(:clean_signature, signature)
      expect(result).to eq("void * foo(int * a, char ** b)")
    end

    it "handles signature with const qualifiers" do
      signature = "const  void  *  foo(const  int  *  a)"
      result = functions.send(:clean_signature, signature)
      expect(result).to eq("const void * foo(const int * a)")
    end

    it "handles signature with function pointer parameters" do
      signature = "void  foo(void  (*callback)(int),  int  *  data)"
      result = functions.send(:clean_signature, signature)
      expect(result).to eq("void foo(void (*callback)(int), int * data)")
    end

    it "handles signature with array parameters" do
      signature = "void  foo(int  arr[10],  char  matrix[5][5])"
      result = functions.send(:clean_signature, signature)
      expect(result).to eq("void foo(int arr[10], char matrix[5][5])")
    end

    it "handles signature with variadic parameters" do
      signature = "int  printf(const  char  *  fmt,  ...)"
      result = functions.send(:clean_signature, signature)
      expect(result).to eq("int printf(const char * fmt, ...)")
    end

    it "handles signature with struct parameters" do
      signature = "void  foo(struct  point  p,  struct  rect  *  r)"
      result = functions.send(:clean_signature, signature)
      expect(result).to eq("void foo(struct point p, struct rect * r)")
    end

    it "handles signature with enum parameters" do
      signature = "void  foo(enum  color  c,  enum  size  *  s)"
      result = functions.send(:clean_signature, signature)
      expect(result).to eq("void foo(enum color c, enum size * s)")
    end

    it "handles signature with union parameters" do
      signature = "void  foo(union  data  d,  union  value  *  v)"
      result = functions.send(:clean_signature, signature)
      expect(result).to eq("void foo(union data d, union value * v)")
    end

    it "handles signature with typedef'd types" do
      signature = "void  foo(uint32_t  value,  size_t  *  size)"
      result = functions.send(:clean_signature, signature)
      expect(result).to eq("void foo(uint32_t value, size_t * size)")
    end

    it "handles signature with storage class specifiers" do
      signature = "static  inline  void  foo(register  int  x)"
      result = functions.send(:clean_signature, signature)
      expect(result).to eq("static inline void foo(register int x)")
    end

    it "handles signature with attributes" do
      signature = "void  __attribute__((interrupt))  ISR(void)"
      result = functions.send(:clean_signature, signature)
      expect(result).to eq("void __attribute__((interrupt)) ISR(void)")
    end

    it "handles signature with multiple attributes" do
      signature = "__attribute__((noreturn))  void  __attribute__((cold))  fatal(void)"
      result = functions.send(:clean_signature, signature)
      expect(result).to eq("__attribute__((noreturn)) void __attribute__((cold)) fatal(void)")
    end

    it "handles signature with restrict qualifier" do
      signature = "void  memcpy(void  *  restrict  dst,  const  void  *  restrict  src)"
      result = functions.send(:clean_signature, signature)
      expect(result).to eq("void memcpy(void * restrict dst, const void * restrict src)")
    end

    it "handles signature with volatile qualifier" do
      signature = "int  read(volatile  int  *  reg)"
      result = functions.send(:clean_signature, signature)
      expect(result).to eq("int read(volatile int * reg)")
    end

    it "handles signature with _Atomic qualifier" do
      signature = "void  atomic_store(_Atomic  int  *  ptr,  int  value)"
      result = functions.send(:clean_signature, signature)
      expect(result).to eq("void atomic_store(_Atomic int * ptr, int value)")
    end

    it "handles signature with complex return type" do
      signature = "const  struct  point  *  get_point(void)"
      result = functions.send(:clean_signature, signature)
      expect(result).to eq("const struct point * get_point(void)")
    end

    it "handles signature with function pointer return type" do
      signature = "void  (*get_callback(void))(int)"
      result = functions.send(:clean_signature, signature)
      expect(result).to eq("void (*get_callback(void))(int)")
    end

    it "handles real-world complex signature" do
      signature = <<~SIG.chomp
        static inline const struct device *
        /* Get device pointer */
        get_device(
          const char * name, // Device name
          size_t len
        )
      SIG
      result = functions.send(:clean_signature, signature)
      expect(result).to eq("static inline const struct device * get_device( const char * name, size_t len )")
    end
  end

  describe "#clean_declaration" do
    # NOTE: These test cases do not duplicate `clean_signature()` test coverage.
    #       `clean_declaration()` calls `clean_signature()` internally.
    let(:functions) do
      f = CExtractorFunctions.new({ c_extractor_code_text: CExtractorCodeText.new() })
      f.setup()
      f
    end

    context "whitespace handling before final semicolon" do
      it "removes single space before semicolon" do
        declaration = "void foo(void) ;"
        result = functions.send(:clean_declaration, declaration)
        expect(result).to eq("void foo(void);")
      end

      it "removes multiple spaces before semicolon" do
        declaration = "void foo(void)     ;"
        result = functions.send(:clean_declaration, declaration)
        expect(result).to eq("void foo(void);")
      end

      it "removes tab before semicolon" do
        declaration = "void foo(void)\t;"
        result = functions.send(:clean_declaration, declaration)
        expect(result).to eq("void foo(void);")
      end

      it "removes newline before semicolon" do
        declaration = "void foo(void)\n;"
        result = functions.send(:clean_declaration, declaration)
        expect(result).to eq("void foo(void);")
      end

      it "removes carriage return and newline before semicolon" do
        declaration = "void foo(void)\r\n;"
        result = functions.send(:clean_declaration, declaration)
        expect(result).to eq("void foo(void);")
      end

      it "removes mixed whitespace before semicolon" do
        declaration = "void foo(void) \t\n\r\n  ;"
        result = functions.send(:clean_declaration, declaration)
        expect(result).to eq("void foo(void);")
      end

      it "preserves declaration with no space before semicolon" do
        declaration = "void foo(void);"
        result = functions.send(:clean_declaration, declaration)
        expect(result).to eq("void foo(void);")
      end

      it "handles declaration with parameters and whitespace before semicolon" do
        declaration = "int add(int a, int b)   ;"
        result = functions.send(:clean_declaration, declaration)
        expect(result).to eq("int add(int a, int b);")
      end
    end

    context "combined cleaning operations" do
      it "cleans internal whitespace and removes space before semicolon" do
        declaration = "void   foo(int    a,   int   b)  ;"
        result = functions.send(:clean_declaration, declaration)
        expect(result).to eq("void foo(int a, int b);")
      end

      it "removes comments and whitespace before semicolon" do
        declaration = "void foo(void) /* comment */  ;"
        result = functions.send(:clean_declaration, declaration)
        expect(result).to eq("void foo(void);")
      end

      it "handles multiline declaration with whitespace before semicolon" do
        declaration = "void foo(\n  int a,\n  int b\n)  ;"
        result = functions.send(:clean_declaration, declaration)
        expect(result).to eq("void foo( int a, int b );")
      end

      it "handles declaration with tabs, newlines, and space before semicolon" do
        declaration = "void\tfoo(\nint\ta\n)\t\n ;"
        result = functions.send(:clean_declaration, declaration)
        expect(result).to eq("void foo( int a );")
      end

      it "handles complex real-world declaration" do
        declaration = <<~DECL.chomp
          extern const struct device *
          /* Get device */
          get_device(
            const char * name,
            size_t len
          )   ;
        DECL
        result = functions.send(:clean_declaration, declaration)
        expect(result).to eq("extern const struct device * get_device( const char * name, size_t len );")
      end
    end

    context "edge cases" do
      it "handles empty declaration" do
        declaration = ""
        result = functions.send(:clean_declaration, declaration)
        expect(result).to eq("")
      end

      it "preserves semicolons within string literals in parameters" do
        declaration = 'void log(const char* msg = "error ;")  ;'
        result = functions.send(:clean_declaration, declaration)
        expect(result).to eq('void log(const char* msg = "error ;");')
      end
    end
  end

  ###
  ### try_extract_function_declaration()
  ###

  describe "#try_extract_function_declaration" do
    let(:try_extract_decl) do
      ->(content) do
        scanner = StringScanner.new(content)
        functions = CExtractorFunctions.new({ c_extractor_code_text: CExtractorCodeText.new() })
        functions.setup()
        success, decl = functions.try_extract_function_declaration(scanner)
        return [success, decl, scanner.pos, scanner.rest]
      end
    end

    # A declaration is a function's when a parameter list follows its name. A pointer to a
    # function inside the parameters declares a parameter.
    context "declarations involving function pointers" do
      [
        ['void ticker_register(int (*cb)(int));',                'ticker_register'],
        ['void ticker_register_any(int (*)(int));',              'ticker_register_any'],
        ['int board_apply(int (*fn)(int), int n);',              'board_apply'],
        ['int (*ticker_get(void))(int);',                        'ticker_get'],
        ['int (* const ticker_const(void))(int);',               'ticker_const'],
        ['int (__cdecl *ticker_cdecl(void))(int);',              'ticker_cdecl'],
        ['int (*ticker_row(void))[4];',                          'ticker_row'],
        ['int (*f(int (*g)(int)))(int);',                        'f'],
        ['void (*signal(int sig, void (*func)(int)))(int);',     'signal'],
        ['void (* _Nullable sigset(int, void (* _Nullable)(int)))(int);', 'sigset'],
        ['int (*(ticker_paren(void)))(int);',                    'ticker_paren'],
        ['int (*(ticker_wrap)(void))(int);',                     'ticker_wrap'],
        ['DECLARE_THING(*p, b);',                                'DECLARE_THING']
      ].each do |content, name|
        it "reads `#{content}` as a declaration of #{name}()" do
          success, decl, pos, _ = try_extract_decl.call(content)

          expect(success).to be true
          expect(decl.name).to eq(name)
          expect(decl.signature).to eq(content)
          expect(pos).to eq(content.length)
        end
      end

      [
        'int (*g_hook)(int);',
        'int (*const k_hook)(int);',
        'int (* volatile v_hook)(int);',
        'int (__cdecl *on_tick)(int);',
        'int (* __attribute__((unused)) u_hook)(int);',
        'int (* _Nullable n_hook)(int);',
        'int (*(r_hook))(int);',
        'char (*(r_row))[4];',
        'int (*hook$x)(int);',
        'void (__attribute__((stdcall)) *s_hook)(int);',
        'handler_t (*table[4])(void);',
        'int (*g_row)[4];'
      ].each do |content|
        it "leaves the variable `#{content}` to the declaration extractors" do
          success, decl, pos, _ = try_extract_decl.call(content)

          expect(success).to be false
          expect(decl).to be_nil
          expect(pos).to eq(0)
        end
      end

      it "separates the decorators of a declaration taking a function pointer" do
        success, decl, _, _ = try_extract_decl.call('extern void ticker_on(void (*cb)(void));')

        expect(success).to be true
        expect(decl.name).to eq('ticker_on')
        expect(decl.decorators).to eq(['extern'])
        expect(decl.signature_stripped).to eq('void ticker_on(void (*cb)(void));')
      end
    end

    context "successful extraction returns CFunctionDeclaration struct" do
      it "extracts simple function declaration" do
        content = "int foo(void);"
        success, decl, pos, rest = try_extract_decl.call(content)

        expect(success).to be true
        expect(decl).to be_a(CExtractorTypes::CFunctionDeclaration)
        expect(decl.name).to eq("foo")
        expect(decl.signature).to eq("int foo(void);")
        expect(decl.decorators).to eq([])
        expect(decl.signature_stripped).to eq("int foo(void);")
        expect(pos).to eq(content.length)
        expect(rest).to eq("")
      end

      it "extracts void function declaration" do
        content = "void process(int x, int y);"
        success, decl, _, _ = try_extract_decl.call(content)

        expect(success).to be true
        expect(decl.name).to eq("process")
        expect(decl.signature).to eq("void process(int x, int y);")
        expect(decl.decorators).to eq([])
        expect(decl.signature_stripped).to eq("void process(int x, int y);")
      end

      it "extracts static function declaration and populates decorators" do
        content = "static int foo(void);"
        success, decl, _, _ = try_extract_decl.call(content)

        expect(success).to be true
        expect(decl.name).to eq("foo")
        expect(decl.decorators).to eq(["static"])
        expect(decl.signature_stripped).to eq("int foo(void);")
      end

      it "extracts static inline function declaration" do
        content = "static inline int foo(void);"
        success, decl, _, _ = try_extract_decl.call(content)

        expect(success).to be true
        expect(decl.name).to eq("foo")
        expect(decl.decorators).to eq(["static", "inline"])
        expect(decl.signature_stripped).to eq("int foo(void);")
      end

      it "extracts extern function declaration" do
        content = "extern void bar(int x);"
        success, decl, _, _ = try_extract_decl.call(content)

        expect(success).to be true
        expect(decl.name).to eq("bar")
        expect(decl.decorators).to eq(["extern"])
        expect(decl.signature_stripped).to eq("void bar(int x);")
      end

      it "keeps an unsigned long return type in a declaration" do
        content = "unsigned long big(void);"
        success, decl, _, _ = try_extract_decl.call(content)

        expect(success).to be true
        expect(decl.decorators).to eq([])
        expect(decl.signature_stripped).to eq("unsigned long big(void);")
      end
    end

    context "failed extraction" do
      it "returns false for variable declaration" do
        content = "int x;"
        success, decl, _, _ = try_extract_decl.call(content)

        expect(success).to be false
        expect(decl).to be_nil
      end

      it "returns false for function definition" do
        content = "void foo(void) { return; }"
        success, decl, _, _ = try_extract_decl.call(content)

        expect(success).to be false
        expect(decl).to be_nil
      end
    end
  end

  ###
  ### parse_decorators_and_strip() (private)
  ###

  describe "#parse_decorators_and_strip (private method)" do
    let(:functions) do
      f = CExtractorFunctions.new({ c_extractor_code_text: CExtractorCodeText.new() })
      f.setup()
      f
    end

    it "returns empty decorators and original for simple function" do
      decorators, stripped = functions.send(:parse_decorators_and_strip, "int foo(void)", "foo")
      expect(decorators).to eq([])
      expect(stripped).to eq("int foo(void)")
    end

    it "returns empty decorators and original for void function" do
      decorators, stripped = functions.send(:parse_decorators_and_strip, "void foo(void)", "foo")
      expect(decorators).to eq([])
      expect(stripped).to eq("void foo(void)")
    end

    it "extracts static decorator" do
      decorators, stripped = functions.send(:parse_decorators_and_strip, "static int foo(void)", "foo")
      expect(decorators).to eq(["static"])
      expect(stripped).to eq("int foo(void)")
    end

    it "extracts inline decorator" do
      decorators, stripped = functions.send(:parse_decorators_and_strip, "inline int foo(void)", "foo")
      expect(decorators).to eq(["inline"])
      expect(stripped).to eq("int foo(void)")
    end

    it "extracts static inline decorators" do
      decorators, stripped = functions.send(:parse_decorators_and_strip, "static inline int foo(void)", "foo")
      expect(decorators).to eq(["static", "inline"])
      expect(stripped).to eq("int foo(void)")
    end

    it "extracts extern decorator" do
      decorators, stripped = functions.send(:parse_decorators_and_strip, "extern int foo(void)", "foo")
      expect(decorators).to eq(["extern"])
      expect(stripped).to eq("int foo(void)")
    end

    # A qualifier before the return type belongs to that type, so stripping it would change it
    it "keeps a const qualifier as part of the return type" do
      decorators, stripped = functions.send(:parse_decorators_and_strip, "const int* foo(void)", "foo")
      expect(decorators).to eq([])
      expect(stripped).to eq("const int* foo(void)")
    end

    it "keeps every keyword of an unsigned int return type" do
      decorators, stripped = functions.send(:parse_decorators_and_strip, "unsigned int foo(void)", "foo")
      expect(decorators).to eq([])
      expect(stripped).to eq("unsigned int foo(void)")
    end

    it "keeps a struct return type whole" do
      decorators, stripped = functions.send(:parse_decorators_and_strip, "struct Point* foo(void)", "foo")
      expect(decorators).to eq([])
      expect(stripped).to eq("struct Point* foo(void)")
    end

    it "keeps every keyword of a long int return type" do
      decorators, stripped = functions.send(:parse_decorators_and_strip, "long int foo(void)", "foo")
      expect(decorators).to eq([])
      expect(stripped).to eq("long int foo(void)")
    end

    it "keeps a typedef name before a spaced pointer" do
      decorators, stripped = functions.send(:parse_decorators_and_strip, "uint8_t *get_buf(void)", "get_buf")
      expect(decorators).to eq([])
      expect(stripped).to eq("uint8_t *get_buf(void)")
    end

    it "keeps an enum return type whole" do
      decorators, stripped = functions.send(:parse_decorators_and_strip, "enum mode get_mode(void)", "get_mode")
      expect(decorators).to eq([])
      expect(stripped).to eq("enum mode get_mode(void)")
    end

    it "keeps both words of a long long return type" do
      decorators, stripped = functions.send(:parse_decorators_and_strip, "long long foo(void)", "foo")
      expect(decorators).to eq([])
      expect(stripped).to eq("long long foo(void)")
    end

    it "keeps a calling convention between the return type and the name" do
      decorators, stripped = functions.send(:parse_decorators_and_strip, "int __cdecl foo(void)", "foo")
      expect(decorators).to eq([])
      expect(stripped).to eq("int __cdecl foo(void)")
    end

    # Macros are resolved by reconciling with the fully expanded copy, not by guessing here
    it "keeps an unexpanded macro before the return type" do
      decorators, stripped = functions.send(:parse_decorators_and_strip, "PRIVATE int foo(void)", "foo")
      expect(decorators).to eq([])
      expect(stripped).to eq("PRIVATE int foo(void)")
    end

    it "strips a storage class written after a qualifier and keeps the qualifier" do
      decorators, stripped = functions.send(:parse_decorators_and_strip, "const static int *t(void)", "t")
      expect(decorators).to eq(["static"])
      expect(stripped).to eq("const int *t(void)")
    end

    it "strips a storage class written after the return type" do
      decorators, stripped = functions.send(:parse_decorators_and_strip, "int static foo(void)", "foo")
      expect(decorators).to eq(["static"])
      expect(stripped).to eq("int foo(void)")
    end

    # The name must be found as a whole word, not inside a return type such as "float"
    it "finds a short name that also appears inside the return type" do
      decorators, stripped = functions.send(:parse_decorators_and_strip, "static float f(void)", "f")
      expect(decorators).to eq(["static"])
      expect(stripped).to eq("float f(void)")
    end

    # A selected function needs it, or a caller's missing return reads as a warning
    it "keeps the _Noreturn function specifier" do
      decorators, stripped = functions.send(:parse_decorators_and_strip, "_Noreturn void die(void)", "die")
      expect(decorators).to eq([])
      expect(stripped).to eq("_Noreturn void die(void)")
    end

    it "strips static and keeps _Noreturn" do
      decorators, stripped = functions.send(:parse_decorators_and_strip, "static _Noreturn void fatal(void)", "fatal")
      expect(decorators).to eq(["static"])
      expect(stripped).to eq("_Noreturn void fatal(void)")
    end

    # Only whole words separated by whitespace are decorators, never text inside an attribute
    it "leaves a decorator word inside an attribute string alone" do
      signature = 'static int __attribute__((section(".text.static"))) g(void)'
      decorators, stripped = functions.send(:parse_decorators_and_strip, signature, "g")
      expect(decorators).to eq(["static"])
      expect(stripped).to eq('int __attribute__((section(".text.static"))) g(void)')
    end

    it "strips the decorator itself when an attribute string ahead of it holds the same word" do
      signature = '__attribute__((section(".text.static"))) static int g(void)'
      decorators, stripped = functions.send(:parse_decorators_and_strip, signature, "g")
      expect(decorators).to eq(["static"])
      expect(stripped).to eq('__attribute__((section(".text.static"))) int g(void)')
    end

    it "strips extern inline from a prototype and keeps its semicolon" do
      decorators, stripped = functions.send(:parse_decorators_and_strip, "extern inline int twice(void);", "twice")
      expect(decorators).to eq(["extern", "inline"])
      expect(stripped).to eq("int twice(void);")
    end

    it "returns empty decorators and original signature when name is nil" do
      decorators, stripped = functions.send(:parse_decorators_and_strip, "int foo(void)", nil)
      expect(decorators).to eq([])
      expect(stripped).to eq("int foo(void)")
    end

    it "returns empty decorators and original signature when name not found" do
      decorators, stripped = functions.send(:parse_decorators_and_strip, "int foo(void)", "bar")
      expect(decorators).to eq([])
      expect(stripped).to eq("int foo(void)")
    end

    it "returns empty decorators and original signature for single-token prefix" do
      decorators, stripped = functions.send(:parse_decorators_and_strip, "int foo(void)", "foo")
      expect(decorators).to eq([])
      expect(stripped).to eq("int foo(void)")
    end

    it "handles __inline decorator" do
      decorators, stripped = functions.send(:parse_decorators_and_strip, "__inline int foo(void)", "foo")
      expect(decorators).to eq(["__inline"])
      expect(stripped).to eq("int foo(void)")
    end

    it "handles static with pointer return type" do
      decorators, stripped = functions.send(:parse_decorators_and_strip, "static char* foo(void)", "foo")
      expect(decorators).to eq(["static"])
      expect(stripped).to eq("char* foo(void)")
    end

    it "strips static from a const pointer return and keeps const" do
      decorators, stripped = functions.send(:parse_decorators_and_strip, "static const char* foo(void)", "foo")
      expect(decorators).to eq(["static"])
      expect(stripped).to eq("const char* foo(void)")
    end

    it "handles function with parameters that include type keywords" do
      decorators, stripped = functions.send(:parse_decorators_and_strip, "static int foo(unsigned int x)", "foo")
      expect(decorators).to eq(["static"])
      expect(stripped).to eq("int foo(unsigned int x)")
    end

    it "handles extern with struct return type" do
      decorators, stripped = functions.send(:parse_decorators_and_strip, "extern struct Node* foo(void)", "foo")
      expect(decorators).to eq(["extern"])
      expect(stripped).to eq("struct Node* foo(void)")
    end

    it "recognizes __forceinline as a private decorator" do
      decorators, stripped = functions.send(:parse_decorators_and_strip, "__forceinline void foo(void)", "foo")
      expect(decorators).to eq(["__forceinline"])
      expect(stripped).to eq("void foo(void)")
    end

    it "recognizes static __forceinline combination" do
      decorators, stripped = functions.send(:parse_decorators_and_strip, "static __forceinline int foo(void)", "foo")
      expect(decorators).to eq(["static", "__forceinline"])
      expect(stripped).to eq("int foo(void)")
    end
  end

  ###
  ### try_extract_function_definition() -- decorator/signature_stripped fields
  ###

  describe "#try_extract_function_definition decorator fields" do
    let(:try_extract) do
      ->(content, filepath='/path/to/source.c') do
        scanner = StringScanner.new(content)
        functions = CExtractorFunctions.new({ c_extractor_code_text: CExtractorCodeText.new() })
        functions.setup()
        success, func = functions.try_extract_function_definition( scanner, filepath )
        return [success, func]
      end
    end

    it "sets empty decorators and signature_stripped matching signature for plain function" do
      success, func = try_extract.call("void foo(void) { }")
      expect(success).to be true
      expect(func.decorators).to eq([])
      expect(func.signature_stripped).to eq("void foo(void)")
    end

    it "populates decorators and signature_stripped for static function" do
      success, func = try_extract.call("static void foo(void) { }")
      expect(success).to be true
      expect(func.decorators).to eq(["static"])
      expect(func.signature_stripped).to eq("void foo(void)")
    end

    it "populates decorators and signature_stripped for static inline function" do
      success, func = try_extract.call("static inline int bar(int x) { return x; }")
      expect(success).to be true
      expect(func.decorators).to eq(["static", "inline"])
      expect(func.signature_stripped).to eq("int bar(int x)")
    end

    it "keeps a struct pointer return type when stripping static" do
      success, func = try_extract.call("static struct point *origin(void) { return 0; }")
      expect(success).to be true
      expect(func.decorators).to eq(["static"])
      expect(func.signature_stripped).to eq("struct point *origin(void)")
    end

    it "keeps a const return type on a function with no decorators" do
      success, func = try_extract.call("const char *name(void) { return \"n\"; }")
      expect(success).to be true
      expect(func.decorators).to eq([])
      expect(func.signature_stripped).to eq("const char *name(void)")
    end
  end

  describe ".remove_tokens" do
    def remove(text, tokens)
      described_class.remove_tokens( text, tokens )
    end

    it "removes a token with the spaces after it" do
      expect( remove( "static int f(void)", ['static'] ) ).to eq( "int f(void)" )
    end

    it "removes a token with the tab after it" do
      expect( remove( "static\tint f(void)", ['static'] ) ).to eq( "int f(void)" )
    end

    # A caller counts the lines a decorator occupied, so a newline after it stays
    it "keeps a newline after a token" do
      expect( remove( "static\nint f(void)", ['static'] ) ).to eq( "\nint f(void)" )
    end

    it "keeps whitespace after a token when it holds a newline" do
      expect( remove( "static \nint f(void)", ['static'] ) ).to eq( " \nint f(void)" )
    end

    it "removes each listed token once" do
      expect( remove( "static static int f(void)", ['static'] ) ).to eq( "static int f(void)" )
      expect( remove( "static static int f(void)", ['static', 'static'] ) ).to eq( "int f(void)" )
    end

    it "leaves a token that is only part of a longer word" do
      expect( remove( "int is_static(void)", ['static'] ) ).to eq( "int is_static(void)" )
    end

    it "leaves the text alone when a token is absent" do
      expect( remove( "int f(void)", ['inline'] ) ).to eq( "int f(void)" )
    end
  end

  describe ".name_position" do
    it "finds the name ahead of its parameter list" do
      expect( described_class.name_position( "static int f(void)", 'f' ) ).to eq( 11 )
    end

    it "finds the name with space before its parameter list" do
      expect( described_class.name_position( "int f (void)", 'f' ) ).to eq( 4 )
    end

    it "does not find a name inside a longer one" do
      expect( described_class.name_position( "int buf(void)", 'f' ) ).to be_nil
    end

    it "does not find a name without a parameter list after it" do
      expect( described_class.name_position( "int f;", 'f' ) ).to be_nil
    end

    it "finds a name at the very start of the text" do
      expect( described_class.name_position( "f(void)", 'f' ) ).to eq( 0 )
    end

    it "does not find a name at the start of a longer one" do
      expect( described_class.name_position( "int fx(void)", 'f' ) ).to be_nil
    end

    it "finds the name with a newline and a tab before its parameter list" do
      expect( described_class.name_position( "int f\n\t(void)", 'f' ) ).to eq( 4 )
    end

    it "finds the name right after a pointer star" do
      expect( described_class.name_position( "int *f(void)", 'f' ) ).to eq( 5 )
    end

    # A struct tag may share the function's name
    it "passes over an earlier occurrence with no parameter list after it" do
      expect( described_class.name_position( "struct f f(void)", 'f' ) ).to eq( 9 )
    end

    it "passes over the name inside a longer word to find it whole later" do
      expect( described_class.name_position( "int buf; int f(void)", 'f' ) ).to eq( 13 )
    end

    it "does not find a name that only overlaps a longer run of its letters" do
      expect( described_class.name_position( "int fff(void)", 'ff' ) ).to be_nil
    end

    it "counts the position in characters" do
      expect( described_class.name_position( "/* é */ int f(void)", 'f' ) ).to eq( 12 )
    end
  end

  # GCC and Clang accept '$' in an identifier
  describe "names holding '$'" do
    let(:functions) { CExtractorFunctions.new({ c_extractor_code_text: CExtractorCodeText.new() }).tap(&:setup) }

    it "does not find a name inside a longer one that holds a '$'" do
      expect( described_class.name_position( "int x$f(void); int f(void)", 'f' ) ).to eq( 19 )
    end

    [
      ['int f$1(void);',        'f$1'],
      ['int $g(int $a);',       '$g'],
      ['static int h$(void);',  'h$'],
      ['int f$__inline(void);', 'f$__inline']
    ].each do |signature, name|
      it "reads the declaration `#{signature}` as `#{name}`" do
        success, declaration = functions.try_extract_function_declaration( StringScanner.new( signature ) )

        expect( success ).to be true
        expect( declaration.name ).to eq( name )
      end
    end

    it "reads a definition's name holding '$'" do
      success, definition = functions.try_extract_function_definition( StringScanner.new( "int f$1(void) { return 1; }" ), nil )

      expect( success ).to be true
      expect( [definition.name, definition.signature_stripped] ).to eq ['f$1', 'int f$1(void)']
    end
  end


  # A return type a specifier spells keeps its parentheses, which hold no name
  describe "return types a specifier spells" do
    let(:functions) { CExtractorFunctions.new({ c_extractor_code_text: CExtractorCodeText.new() }).tap(&:setup) }

    [
      ['typeof(int) tf(void);',      'tf', 'typeof(int) tf(void);'],
      ['_Atomic(int) af(void);',     'af', '_Atomic(int) af(void);'],
      ['typeof(*p) pf(int n);',      'pf', 'typeof(*p) pf(int n);'],
      ['__typeof__( helper(1) ) tq(void);', 'tq', '__typeof__( helper(1) ) tq(void);'],
      ['typeof(unsigned int (*)(void)) getfp(void);', 'getfp', 'typeof(unsigned int (*)(void)) getfp(void);']
    ].each do |signature, name, stripped|
      it "reads the declaration `#{signature}` as `#{name}`" do
        success, declaration = functions.try_extract_function_declaration( StringScanner.new( signature ) )

        expect( success ).to be true
        expect( [declaration.name, declaration.signature_stripped] ).to eq [name, stripped]
      end
    end

    it "reads a definition whose return type `__typeof__` spells" do
      success, definition = functions.try_extract_function_definition( StringScanner.new( "__typeof__(int) uf(void) { return 0; }" ), nil )

      expect( success ).to be true
      expect( definition.name ).to eq( 'uf' )
    end
  end

  describe ".body_start" do
    it "gives the byte of the brace that opens the body" do
      expect( described_class.body_start( "int f(void) { return 0; }" ) ).to eq( 12 )
    end

    # An attribute string or a comment in the head may hold a brace
    it "passes over braces in a literal or a comment" do
      code = "__attribute__((section(\"{s}\"))) int f(void) /* { */ { return 0; }"
      expect( code.byteslice( described_class.body_start( code ), 1 ) ).to eq( "{" )
      expect( code.byteslice( described_class.body_start( code ) - 8, 8 ) ).to eq( "/* { */ " )
    end
  end

  describe ".signature_end" do
    def tail(code)
      code.byteslice( described_class.signature_end( code )..)
    end

    it "gives the byte just past the parameter list" do
      expect( tail( "int f(int a, int b) { return a; }" ) ).to eq( " { return a; }" )
    end

    it "passes over parentheses nested in the parameter list" do
      expect( tail( "int f(int (*cb)(int)) { return cb( 1 ); }" ) ).to eq( " { return cb( 1 ); }" )
    end

    # A C23 attribute or a comment after the list belongs to what follows it
    it "ends before a comment after the list" do
      expect( tail( "int f(void) /* x( */ { return 0; }" ) ).to eq( " /* x( */ { return 0; }" )
    end

    # A GNU attribute after the list closes at the top level too, so the declarator ends after it
    it "ends after a GNU attribute that follows the list" do
      expect( tail( "int f(void) __attribute__((cold)) { return 0; }" ) ).to eq( " { return 0; }" )
    end

    it "ends after the declarator of a function returning a function pointer" do
      expect( tail( "int (*get(int a))(int) { return 0; }" ) ).to eq( " { return 0; }" )
    end

    it "reads a parenthesis in a literal or a comment as text" do
      expect( tail( "int f(const char *s /* ) */) { return s[0] == ')'; }" ) ).to eq( " { return s[0] == ')'; }" )
    end

    it "gives nil for a head with no parameter list" do
      expect( described_class.signature_end( "{ return 0; }" ) ).to be_nil
    end
  end

end