# =========================================================================
#   Ceedling - Test-Centered Build System for C
#   ThrowTheSwitch.org
#   Copyright (c) 2010-26 Mike Karlesky, Mark VanderVoord, & Greg Williams
#   SPDX-License-Identifier: MIT
# =========================================================================

require 'spec_helper'
require 'pathname'
require 'contract/normalizer'
require 'contract/tree_writer'

describe Contract::Normalizer do

  let( :workspace ) { Contract::Workspace.new( root: '/tmp/ws', app: '/tmp/ws/app', far: '/var/far/deep/sdk' ) }
  let( :normalizer ) { described_class.new( workspace ) }

  it 'makes a project path relative, with forward slashes and no dot segments' do
    expect( normalizer.path( '/tmp/ws/app/src/drivers/foo.h' ) ).to eq( 'src/drivers/foo.h' )
    expect( normalizer.path( './src/drivers/foo.h' ) ).to eq( 'src/drivers/foo.h' )
    expect( normalizer.path( 'src/./drivers//foo.h' ) ).to eq( 'src/drivers/foo.h' )
    expect( normalizer.path( 'src\\drivers\\foo.h' ) ).to eq( 'src/drivers/foo.h' )
    expect( normalizer.path( '"build/test/out/a.o"' ) ).to eq( 'build/test/out/a.o' )
  end

  # Ceedling run from another directory writes its relative paths from there
  context 'for a build run from the directory above the project' do
    let( :workspace ) do
      root = File.expand_path( '/tmp/ws' )
      Contract::Workspace.new( root: root, app: File.join( root, 'app' ), far: File.expand_path( '/var/far/deep/sdk' ) )
    end
    let( :normalizer ) { described_class.new( workspace, base: workspace.root ) }

    it 'makes a relative path relative to the project root' do
      expect( normalizer.path( 'app/build/test/out/a.o' ) ).to eq( 'build/test/out/a.o' )
      expect( normalizer.path( './app/src/a.c' ) ).to eq( 'src/a.c' )
      expect( normalizer.path( 'shared/b.h' ) ).to eq( '../shared/b.h' )
    end

    it 'leaves an absolute path as it was' do
      expect( normalizer.path( File.join( workspace.app, 'src', 'a.c' ) ) ).to eq( 'src/a.c' )
    end

    it 'reads a path as relative to the project root when the build ran there' do
      expect( described_class.new( workspace ).path( 'app/build/a.o' ) ).to eq( 'app/build/a.o' )
    end
  end

  it 'names a sibling by its climb, a far file by %{far}, and anything else as a system file' do
    expect( normalizer.path( '/tmp/ws/shared/b.h' ) ).to eq( '../shared/b.h' )
    expect( normalizer.path( '/var/far/deep/sdk/c.h' ) ).to eq( '%{far}/c.h' )
    expect( normalizer.path( '/usr/include/stdint.h' ) ).to eq( '<system>' )
    expect( normalizer.path( File.join( Contract::CHECKOUT, 'vendor', 'unity', 'src', 'unity.h' ) ) ).to eq( '%{ceedling}/vendor/unity/src/unity.h' )
  end

  # The workspace sits beside the checkout, so a climb between them exists on every
  # platform, Windows drive letters included
  it 'names a relative climb into this checkout by %{ceedling}, as it does an absolute path' do
    root   = File.join( File.dirname( Contract::CHECKOUT ), 'ws' )
    beside = described_class.new( Contract::Workspace.new( root: root, app: File.join( root, 'app' ), far: '/var/far/deep/sdk' ) )
    climb  = Pathname.new( File.join( Contract::CHECKOUT, 'plugins', 'fff', 'src' ) ).relative_path_from( Pathname.new( File.join( root, 'app' ) ) ).to_s

    expect( climb ).to start_with( '../' )
    expect( beside.path( climb ) ).to eq( '%{ceedling}/plugins/fff/src' )
    expect( beside.path( '../shared/b.h' ) ).to eq( '../shared/b.h' )
  end

  # Ceedling may pass a directory of this checkout as a climb from the project, through the
  # file system's root when the two share no directory. The whole climb stands for the
  # checkout, so a raw spelling keeps none of it, however deep either one sits.
  it 'names a raw climb into this checkout by %{ceedling}, however deep the workspace sits' do
    [File.expand_path( '/tmp/ws' ), File.join( File.dirname( Contract::CHECKOUT ), 'ws' )].each do |root|
      normalizer = described_class.new( Contract::Workspace.new( root: root, app: File.join( root, 'app' ), far: File.expand_path( '/var/far/deep/sdk' ) ) )
      climb      = Pathname.new( File.join( Contract::CHECKOUT, 'plugins', 'fff', 'vendor', 'fff', 'fff.h' ) ).relative_path_from( Pathname.new( File.join( root, 'app' ) ) ).to_s

      expect( normalizer.raw( climb ) ).to eq( '%{ceedling}/plugins/fff/vendor/fff/fff.h' ), "from #{root}"
    end
  end

  # A climb expands to an absolute path, which on Windows carries a drive, so the workspace
  # is expanded too, as a real one is
  it 'names a climb that returns to the project from its root, as an absolute path would be' do
    root     = File.expand_path( '/tmp/ws' )
    expanded = described_class.new( Contract::Workspace.new( root: root, app: File.join( root, 'app' ), far: File.expand_path( '/var/far/deep/sdk' ) ) )

    expect( expanded.path( '../app/src/main.h' ) ).to eq( 'src/main.h' )
    expect( expanded.path( '../app' ) ).to eq( '.' )
  end

  it 'names a raw climb into the far directory by %{far}, as an absolute path would be' do
    root   = File.join( Dir.tmpdir, 'ws' )
    beside = described_class.new( Contract::Workspace.new( root: root, app: File.join( root, 'app' ), far: File.join( Dir.tmpdir, 'far-x', 'deep', 'sdk' ) ) )

    expect( beside.raw( '../../far-x/deep/sdk/inc/sdk.h' ) ).to eq( '%{far}/inc/sdk.h' )
    expect( beside.raw( "#{Dir.tmpdir}/far-x/deep/sdk/inc/sdk.h" ) ).to eq( '%{far}/inc/sdk.h' )
  end

  # The digits hash the root's spelling, and a far root's spelling holds a temporary name
  it "masks the digits of a shortened root's marker, and no other directory name" do
    expect( normalizer.path( 'build/test/out/test/test_a/_t_/_inc_3F2A91C0/os/x.o' ) ).to eq( 'build/test/out/test/test_a/_t_/_inc_<hash>/os/x.o' )
    expect( normalizer.path( '/tmp/ws/app/build/release/out/_hal_00AB12CD/hal.o' ) ).to eq( 'build/release/out/_hal_<hash>/hal.o' )
    expect( normalizer.raw( '_inc_3F2A91C0/os/x.h' ) ).to eq( '_inc_<hash>/os/x.h' )
    expect( normalizer.path( 'src/_up_/x.c' ) ).to eq( 'src/_up_/x.c' )
    expect( normalizer.path( 'src/_x_3F2A91C0z/x.c' ) ).to eq( 'src/_x_3F2A91C0z/x.c' )
    expect( normalizer.path( 'build/_t_/__t_/_ceedling_/a.c' ) ).to eq( 'build/_t_/__t_/_ceedling_/a.c' )
  end

  it 'writes typographic quotes in free text as plain ones, since the compiler picks them by locale' do
    expect( normalizer.text( "src/a.c:2:33: error: ‘y’ undeclared" ) ).to eq( "src/a.c:2:33: error: 'y' undeclared" )
    expect( normalizer.text( "note: in expansion of macro “X”" ) ).to eq( 'note: in expansion of macro "X"' )
  end

  it "drops a diagnostic's trailing option tag, which GCC versions spell differently" do
    gcc13 = "test/t.c:5:7: error: implicit declaration of function 'f' [-Werror=implicit-function-declaration]"
    gcc14 = "test/t.c:5:7: error: implicit declaration of function 'f' [-Wimplicit-function-declaration]"
    expect( normalizer.text( gcc13 ) ).to eq( "test/t.c:5:7: error: implicit declaration of function 'f'" )
    expect( normalizer.text( gcc14 ) ).to eq( normalizer.text( gcc13 ) )
  end

  it "writes Apple's undefined-symbols headline one way, since it varies by linker version and architecture" do
    expect( normalizer.text( 'ld: Undefined symbols:' ) ).to eq( 'Undefined symbols:' )
    expect( normalizer.text( 'Undefined symbols for architecture arm64:' ) ).to eq( 'Undefined symbols:' )
    expect( normalizer.text( 'Undefined symbols for architecture x86_64:' ) ).to eq( 'Undefined symbols:' )
  end

  it 'writes a temporary directory a build makes as <tmp>' do
    expect( normalizer.path( 'build/test/out/t/d20261124-522-t6kvro/helper.h' ) ).to eq( 'build/test/out/t/<tmp>/helper.h' )
  end

  it 'compares a Windows drive path without letter case' do
    windows = described_class.new( Contract::Workspace.new( root: 'C:/Temp/ws', app: 'C:/Temp/ws/app', far: 'D:/far' ) )
    expect( windows.path( 'c:\\temp\\ws\\app\\src\\a.h' ) ).to eq( 'src/a.h' )
  end

  it 'keeps a raw spelling as written, less the workspace prefix' do
    expect( normalizer.raw( './src/drivers/foo.h' ) ).to eq( './src/drivers/foo.h' )
    expect( normalizer.raw( '/tmp/ws/app/src/foo.h' ) ).to eq( 'src/foo.h' )
    expect( normalizer.text( 'In file /tmp/ws/app/src/a.c, done in 12 milliseconds' ) ).to eq( 'In file src/a.c, done in <time>' )
    expect( normalizer.text( 'test/t.c:6:(.text+0x1f): undefined reference' ) ).to eq( 'test/t.c:6:(.text+<offset>): undefined reference' )
  end

  describe '.parse_d' do
    it 'lists every prerequisite as written, across continued lines and phony rules' do
      text = "build/a.o: test/test_a.c src/a.h \\\n  src/sub\\ dir/b.h\nsrc/a.h:\n"
      expect( described_class.parse_d( text ) ).to eq( ['test/test_a.c', 'src/a.h', 'src/sub dir/b.h'] )
    end

    it 'keeps a drive letter colon inside a name' do
      text = "C:\\b\\a.o: C:\\w\\test\\t.c C:\\w\\src\\a.h\r\n"
      expect( described_class.parse_d( text ) ).to eq( ['C:\\w\\test\\t.c', 'C:\\w\\src\\a.h'] )
    end
  end

  describe '.parse_markers' do
    it 'lists each file the line markers name, once, without <built-in> names' do
      text = "# 0 \"test/t.c\"\n# 0 \"<built-in>\"\n# 1 \"./src/a.h\" 1\nint a;\n# 2 \"test/t.c\" 2\n"
      expect( described_class.parse_markers( text ) ).to eq( ['test/t.c', './src/a.h'] )
    end
  end

  # Fixture text copied from a Windows CI probe compiling test/t_dot.c, which includes
  # "src/drivers/bar.h", which includes "foo.h", with -I . Both compilers must normalize
  # to the Linux GCC answer.
  context 'with Windows compiler output' do
    let( :linux_answer ) { ['test/t_dot.c', 'src/drivers/bar.h', 'src/drivers/foo.h'] }

    let( :clang_d ) { "dot.o: test\\t_dot.c src\\drivers\\bar.h src\\drivers\\foo.h\r\n" }
    let( :clang_markers ) do
      [
        '# 1 "test/t_dot.c"',
        '# 1 "test/t_dot.c" 2',
        '# 1 ".\\\\src/drivers/bar.h" 1',
        '# 1 ".\\\\src/drivers\\\\foo.h" 1',
        '# 4 ".\\\\src/drivers/bar.h" 2',
        '# 2 "test/t_dot.c" 2'
      ].join( "\n" ) + "\n"
    end

    let( :mingw_d ) { "dot.o: test/t_dot.c src/drivers/bar.h src/drivers/foo.h\r\n" }
    let( :mingw_markers ) do
      [
        '# 0 "test/t_dot.c"',
        '# 1 "test/t_dot.c"',
        '# 1 "./src/drivers/bar.h" 1',
        '# 1 "./src/drivers/foo.h" 1',
        '# 4 "./src/drivers/bar.h" 2',
        '# 2 "test/t_dot.c" 2'
      ].join( "\n" ) + "\n"
    end

    def from_d( text )
      return described_class.parse_d( text ).map { |token| normalizer.path( token ) }
    end

    def from_markers( text )
      return described_class.parse_markers( text ).map { |literal| normalizer.path( described_class.unescape_c( literal ) ) }
    end

    it 'reads the fixture bytes as the probe printed them' do
      expect( clang_d ).to include( 'src\\drivers\\bar.h' )
      expect( clang_markers.lines[2] ).to eq( "# 1 \".\\\\src/drivers/bar.h\" 1\n" )
      expect( clang_markers.lines[2].count( '\\' ) ).to eq( 2 )
    end

    it 'normalizes clang backslashes in the .d file to the Linux answer' do
      expect( from_d( clang_d ) ).to eq( linux_answer )
    end

    it 'unescapes doubled marker backslashes from clang to the Linux answer' do
      expect( from_markers( clang_markers ) ).to eq( linux_answer )
    end

    it 'normalizes MinGW GCC output, which spells as Linux GCC does, to the Linux answer' do
      expect( from_d( mingw_d ) ).to eq( linux_answer )
      expect( from_markers( mingw_markers ) ).to eq( linux_answer )
    end
  end

end
