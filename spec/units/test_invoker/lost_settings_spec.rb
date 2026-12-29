# =========================================================================
#   Ceedling - Test-Centered Build System for C
#   ThrowTheSwitch.org
#   Copyright (c) 2010-26 Mike Karlesky, Mark VanderVoord, & Greg Williams
#   SPDX-License-Identifier: MIT
# =========================================================================

require 'spec_helper'
require 'fuzz'
require 'ceedling/test_invoker/lost_settings'

describe LostSettings do
  before(:each) do
    @files = {
      'src/foo.h'   => "#ifndef BUF\n#define BUF 16\n#endif\n",
      'mocks/foo.h' => "#define BUF 16\n",
      'src/conf.h'  => "#define BUF 128\n"
    }
    @file_wrapper = double( 'file_wrapper' )
    allow( @file_wrapper ).to receive( :exist? ) { |path| @files.key?( path ) }
    allow( @file_wrapper ).to receive( :read_binary ) { |path| @files.fetch( path ).b }
    @copies = { 'src/foo.h' => 'mocks/foo.h' }
  end

  # What a compile that read `paths` lost. Its test file includes each header that no other does.
  def losses(*paths)
    @files.delete( 'test/a_test.c' )
    named = @files.each_value.flat_map { |text| text.b.scan( /include "(?:.*\/)?(.*)"/n ).flatten }
    @files['test/a_test.c'] = paths.reject { |path| named.include?( File.basename( path ) ) }.map { |path| "#include \"#{File.basename( path )}\"\n" }.join
    paths = ['test/a_test.c', *paths] unless paths.include?( 'test/a_test.c' )

    defaults = ->( header, copy ) { SettledDefaults.in( *@files.values_at( header, copy ) ) }
    return described_class.new( @file_wrapper, @copies, &defaults ).among( paths ).map( &:to_h )
  end

  let(:loss) { { macro: 'BUF', header: 'src/foo.h', kept: '16', setter: 'src/conf.h', value: '128' } }

  it 'finds a macro set ahead of the copy that holds its default' do
    expect( losses( 'test/a_test.c', 'src/conf.h', 'mocks/foo.h' ) ).to eq( [loss] )
  end

  it 'finds none where the copy comes first, or was not read' do
    expect( losses( 'mocks/foo.h', 'src/conf.h' ) ).to eq( [] )
    expect( losses( 'src/conf.h' ) ).to eq( [] )
  end

  # Most defaults are never set elsewhere
  it 'finds none where no file ahead of the copy sets the macro' do
    @files['src/other.h'] = "#define OTHER 128\n"
    expect( losses( 'src/other.h', 'mocks/foo.h' ) ).to eq( [] )
  end

  # The include guard that they share empties the copy
  it 'finds none where the real header came first' do
    expect( losses( 'src/conf.h', './src/foo.h', 'mocks/foo.h' ) ).to eq( [] )
    expect( losses( 'src/conf.h', 'mocks/foo.h', 'src/foo.h' ) ).to eq( [loss] )
  end

  it 'finds none where the values are the same but for blanks' do
    @files['mocks/foo.h'] = "#define BUF (8+8)\n"
    @files['src/conf.h']  = "#define BUF ( 8 + 8 )\n"
    expect( losses( 'src/conf.h', 'mocks/foo.h' ) ).to eq( [] )
  end

  it 'gives each value as text for a message, whatever its bytes' do
    @files['src/conf.h'] = %(#define BUF "\u00B0F"\n)
    expect( losses( 'src/conf.h', 'mocks/foo.h' ).first[:value] ).to eq( %("\u00B0F") ).and( have_attributes( encoding: Encoding::UTF_8 ) )

    @files['src/conf.h'] = %(#define BUF "\xB0F"\n)
    expect( losses( 'src/conf.h', 'mocks/foo.h' ).first[:value] ).to be_valid_encoding
  end

  it 'forgets a macro that a file undefines again' do
    @files['src/off.h'] = "#undef BUF\n"
    @files['src/new.h'] = "#undef BUF\n#define BUF 64\n"

    expect( losses( 'src/conf.h', 'src/off.h', 'mocks/foo.h' ) ).to eq( [] )
    expect( losses( 'src/conf.h', 'src/new.h', 'mocks/foo.h' ) ).to eq( [loss.merge( setter: 'src/new.h', value: '64' )] )
  end

  # A file that leads to the header was opened first, and its later lines come too late
  it 'takes only what a file sets ahead of its way to the header' do
    @files['src/all.h']  = "#include \"near.h\"\n#ifndef BUF\n#define BUF 32\n#endif\n"
    @files['src/near.h'] = "#include \"hal/foo.h\"\n#define BUF 64\n"
    expect( losses( 'src/all.h', 'src/near.h', 'mocks/foo.h' ) ).to eq( [] )

    @files['src/all.h'] = "#define BUF 32\n#include \"near.h\"\n"
    expect( losses( 'src/all.h', 'src/near.h', 'mocks/foo.h' ) ).to eq( [loss.merge( setter: 'src/all.h', value: '32' )] )
  end

  # The files that a compile read tell which one it was
  it 'finds what a file that a macro names sets, on its way to the header and not after it' do
    @files['src/hal.h'] = "#include CONFIG\n#include \"foo.h\"\n"
    @files['a.c']       = "#include \"hal.h\"\n"
    lost = ->( *paths ) { described_class.new( @file_wrapper, @copies ) { { 'BUF' => '16' } }.among( paths ).map( &:to_h ) }
    expect( lost.call( 'a.c', 'src/hal.h', 'src/conf.h', 'mocks/foo.h' ) ).to eq( [loss] )

    @files['src/hal.h'] = "#include \"foo.h\"\n#include CONFIG\n"
    expect( lost.call( 'a.c', 'src/hal.h', 'mocks/foo.h', 'src/conf.h' ) ).to eq( [] )
  end

  # A file that a compiler flag brings in comes ahead of all, so the #undef would undo what it sets
  it 'reads a file that a macro names where the #include with the macro stands' do
    @files['a.c'] = "#undef BUF\n#include CONFIG\n#include \"foo.h\"\n"
    finder = described_class.new( @file_wrapper, @copies ) { { 'BUF' => '16' } }
    expect( finder.among( %w[a.c src/conf.h mocks/foo.h] ).map( &:to_h ) ).to eq( [loss] )
  end

  # A compiler lists the source first, and reads such a file ahead of it
  it 'finds what a file that a compiler flag brings in sets, and what that includes' do
    @files['src/force.h'] = "#include \"conf.h\"\n"
    @files['a.c']         = "#include \"foo.h\"\n"
    lost = ->( *paths ) { described_class.new( @file_wrapper, @copies ) { { 'BUF' => '16' } }.among( paths ).map( &:to_h ) }
    expect( lost.call( 'a.c', 'src/force.h', 'src/conf.h', 'mocks/foo.h' ) ).to eq( [loss] )

    @files['a.c'] = "#undef BUF\n#include \"foo.h\"\n"
    expect( lost.call( 'a.c', 'src/force.h', 'src/conf.h', 'mocks/foo.h' ) ).to eq( [] )
  end

  # Each compile of a build may ask of many macros
  it 'reads a file once' do
    @files['src/foo.h'] = "#ifndef BUF\n#define BUF 16\n#endif\n#ifndef LEN\n#define LEN 1\n#endif\n"
    @files['mocks/foo.h'] = "#define BUF 16\n#define LEN 1\n"
    losses( 'src/conf.h', 'mocks/foo.h' )

    expect( @file_wrapper ).to have_received( :read_binary ).with( 'src/conf.h' ).once
  end

  it 'takes the first file that sets the macro' do
    @files['src/late.h'] = "#ifndef BUF\n#define BUF 64\n#endif\n"
    expect( losses( 'src/conf.h', 'src/late.h', 'mocks/foo.h' ) ).to eq( [loss] )
  end

  it 'gives no value where the file sets several, and nothing where the default is one of them' do
    @files['src/conf.h'] = "#ifdef A\n#define BUF 32\n#else\n#define BUF 64\n#endif\n"
    expect( losses( 'src/conf.h', 'mocks/foo.h' ) ).to eq( [loss.merge( value: nil )] )

    @files['src/conf.h'] = "#ifdef A\n#define BUF 32\n#else\n#define BUF 16\n#endif\n"
    expect( losses( 'src/conf.h', 'mocks/foo.h' ) ).to eq( [] )
  end

  it 'names the header of another mock whose copy sets the macro' do
    @files['mocks/conf.h'] = "#define BUF 128\n"
    @copies['src/conf.h']  = 'mocks/conf.h'
    expect( losses( 'mocks/conf.h', 'mocks/foo.h' ) ).to eq( [loss] )
  end

  it 'gives paths without a leading ./' do
    @files.transform_keys! { |path| "./#{path}" }
    @copies = { './src/foo.h' => './mocks/foo.h' }
    expect( losses( './src/conf.h', './mocks/foo.h' ) ).to eq( [loss] )
  end

  it 'passes over a file that is gone' do
    expect( losses( 'src/gone.h', 'src/conf.h', 'mocks/foo.h' ) ).to eq( [loss] )
  end

  # The compile opened no fast.h, and came to the header by the last #include of it
  it 'passes over an #include in a branch that is off, and takes the last way to the header' do
    @files['src/off.h'] = "#undef BUF\n"
    @files['src/all.h'] = "#ifdef FAST\n#include \"foo.h\"\n#include \"fast.h\"\n#endif\n#define BUF 128\n#include \"off.h\"\n" \
                          "#ifdef FAST\n#include \"fast.h\"\n#endif\n#define BUF 32\n#include \"foo.h\"\n"
    expect( losses( 'src/all.h', 'src/off.h', 'mocks/foo.h' ) ).to eq( [loss.merge( setter: 'src/all.h', value: '32' )] )
  end

  # A compiler flag can bring in the header, and no text tells what came ahead of it
  it 'finds none where no #include leads to the header' do
    @files['test/a_test.c'] = "#include \"conf.h\"\n"
    finder = described_class.new( @file_wrapper, @copies ) { { 'BUF' => '16' } }
    expect( finder.among( %w[test/a_test.c src/conf.h mocks/foo.h] ) ).to eq( [] )
  end

  it 'passes over a definition in a comment' do
    @files['src/conf.h'] = "/*\n#define BUF 128\n*/\n"
    expect( losses( 'src/conf.h', 'mocks/foo.h' ) ).to eq( [] )
  end

  it 'follows filenames that are not ASCII' do
    @files["src/ma\u00DF.h"]   = @files['src/conf.h']
    @files["src/gr\u00F6.h"]   = @files['src/foo.h']
    @files["mocks/gr\u00F6.h"] = @files['mocks/foo.h']
    @copies = { "src/gr\u00F6.h" => "mocks/gr\u00F6.h" }
    expect( losses( "src/ma\u00DF.h", "mocks/gr\u00F6.h" ) ).to eq( [loss.merge( header: "src/gr\u00F6.h", setter: "src/ma\u00DF.h" )] )
  end

  # The sources of a test share the defaults that were found once
  it 'gives a default as text for a message, and still compares its bytes for the next compile' do
    defaults = { 'BUF' => "\"\u00B0F\"".b }
    among    = ->( *paths ) { described_class.new( @file_wrapper, @copies ) { defaults }.among( paths ) }
    @files['test/a_test.c'] = "#include \"conf.h\"\n#include \"foo.h\"\n"
    @files['src/b.c']       = "#define BUF \"\u00B0F\"\n#include \"foo.h\"\n"

    expect( among.call( 'test/a_test.c', 'src/conf.h', 'mocks/foo.h' ).map( &:kept ) ).to match( [eq( "\"\u00B0F\"" ).and( have_attributes( encoding: Encoding::UTF_8 ) )] )
    expect( among.call( 'src/b.c', 'mocks/foo.h' ) ).to eq( [] )
  end

  # Trees of headers that set, undefine and give defaults to a macro ahead of the mocked header, on
  # the way to it and after it. Reading them line by line, as a preprocessor does, gives the answer.
  describe 'over random headers' do
    let(:fuzz) { Fuzz.new( seed_var: 'LOST_SETTINGS_FUZZ_SEED', seed: 1228, runs_var: 'LOST_SETTINGS_FUZZ_RUNS', runs: 300 ) }
    let(:random) { fuzz.random }

    def setting = [16, 32, 64].sample( random: random )

    def lines
      return [
        [], [], ["#define OTHER #{setting}"], ['#ifndef BUF', "#define BUF #{setting}", '#endif'], ['#undef BUF'], ['#undef BUF', "#define BUF #{setting}"]
      ].sample( random: random )
    end

    # A new header that includes others between its lines, `depth` deep at most
    def header(depth)
      name = "src/h#{@files.size}.h"
      @files[name] = ''

      included = Array.new( depth.zero? ? 0 : random.rand( 3 ) ) { ["#include \"#{File.basename( header( depth - 1 ) )}\""] }
      included << ['#include "foo.h"'] if random.rand( 3 ).zero?

      @files[name] = [*included.shuffle( random: random ), lines].rotate( random.rand( 4 ) ).flatten.join( "\n" )
      return name
    end

    # Reads a file up to the mocked header. Gives whether it got there.
    def preprocess(name, opened, state)
      opened << ( name == 'src/foo.h' ? 'mocks/foo.h' : name )
      return true if name == 'src/foo.h'

      skipping = false
      return @files[name].split( "\n" ).any? do |line|
        case line
        when /include "(.*)"/ then preprocess( "src/#{Regexp.last_match( 1 )}", opened, state )
        when '#ifndef BUF'    then ( skipping = state.key?( :buf ) ) && false
        when '#endif'         then skipping = false
        when '#undef BUF'     then state.delete( :buf ) && false
        when /define BUF (.*)/ then ( state[:buf] = Regexp.last_match( 1 ) unless skipping ) && false
        end
      end
    end

    it 'finds the value that a preprocessor holds at the mocked header, where it is not the default' do
      fuzz.each_run do
        @files = @files.slice( 'src/foo.h', 'mocks/foo.h' )
        root   = header( 3 )
        next unless preprocess( root, opened = [], state = {} )

        expect( losses( *opened ).map { |found| found[:value] } ).to eq( [state[:buf]].compact - ['16'] )
      end
    end
  end
end
