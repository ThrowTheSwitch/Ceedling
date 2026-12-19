# =========================================================================
#   Ceedling - Test-Centered Build System for C
#   ThrowTheSwitch.org
#   Copyright (c) 2010-26 Mike Karlesky, Mark VanderVoord, & Greg Williams
#   SPDX-License-Identifier: MIT
# =========================================================================

# Path handling across project layouts and the spellings a project file may use for one
# place: through configuration, collection, build-path mapping, and the lookups that invert
# it. Every build file must land inside the build root, distinct inputs must stay distinct,
# and every spelling of one layout must place files alike.
#
# Each example names the gap it probes (GH #1370 and the path handling audit around it).

require 'spec_helper'
require 'path_scenario_harness'
require 'yaml'

describe 'Path scenarios (integration)' do
  include PathScenarioHarness

  TEST_C = "#include \"unity.h\"\nvoid setUp(void) {}\nvoid tearDown(void) {}\nvoid test_it(void) {}\n"

  def c(name)
    "int #{name}(void) { return 0; }\n"
  end

  def h(name)
    "int #{name}(void);\n"
  end

  # --- #1387: long roots shorten to a marker in build paths -------------------------------

  # A vendor's include root far outside the project, and a source root nested deep inside
  # it, add their whole locations to every build path below them. Each gives way to a short
  # marker, and everything below the root keeps its path.
  context '#1387: a long root outside the project and one deep inside it' do
    def files
      {
        'app/src/main.c' => c( 'main' ), 'app/src/main.h' => h( 'main' ),
        'app/lib/vendor/acme/hal/hal.c' => c( 'hal' ), 'app/lib/vendor/acme/hal/hal.h' => h( 'hal' ),
        'app/test/test_m.c' => TEST_C
      }
    end

    def paths
      {
        test:    ['test/**'],
        source:  ['src/**', 'lib/vendor/acme/hal/**'],
        include: ['src/**', 'lib/vendor/acme/hal/**', '%{far}/inc/**']
      }
    end

    def roots_of(scene)
      table = scene[:paths].build_roots
      far   = table.entries.map( &:first ).find { |root| root.end_with?( 'inc' ) }
      return [table, far, 'lib/vendor/acme/hal']
    end

    it 'places build files below each root\'s marker, and finds each source from them exactly' do
      in_workspace( files, far: { 'inc/os/cmsis_os2.h' => h( 'os' ) } ) do |ws, app|
        scene = scenario( scenario_yaml( ws: ws, app: app, paths: paths ) )
        table, far, hal = roots_of( scene )
        placed = placements( scene )

        expect(table.entries.map( &:first )).to contain_exactly( far, hal )
        expect(placed[:release_objects]).to include( "build/release/out/#{table.marker_for( hal )}/hal.o", 'build/release/out/src/main.o' )
        expect(placed[:preprocessed]).to include( end_with( "/#{table.marker_for( far )}/os/cmsis_os2.h" ) )
        placed.each_value { |kind| expect_inside_build( kind ) }
        expect_collections_outside_build( scene[:configurator] )

        object = "build/release/out/#{table.marker_for( hal )}/hal.o"
        expect(scene[:finder].find_build_input_file( filepath: object, complain: :error, context: RELEASE_SYM )).to eq( "#{hal}/hal.c" )
      end
    end

    it 'writes the roots it shortened to the build root, and removes the map once none is' do
      in_workspace( files, far: { 'inc/os/cmsis_os2.h' => h( 'os' ) } ) do |ws, app|
        scene = scenario( scenario_yaml( ws: ws, app: app, paths: paths ) )
        table, = roots_of( scene )

        scene[:paths].publish_build_roots
        expect(YAML.safe_load( File.read( 'build/build_roots.yml' ) )).to eq( table.entries.to_h { |root, marker| [marker, root] } )

        shallow = scenario( scenario_yaml( ws: ws, app: app, paths: { test: ['test/**'], source: ['src/**'], include: ['src/**'] } ) )
        shallow[:paths].publish_build_roots
        expect(File.exist?( 'build/build_roots.yml' )).to be( false )
      end
    end
  end

  # --- G2: equivalent spellings of one root ------------------------------------------------

  context 'G2: one layout under each spelling of its roots' do
    def files
      {
        'app/src/a/util.c' => c( 'a' ), 'app/src/b/util.c' => c( 'b' ),
        'app/src/a/util.h' => h( 'a' ), 'app/src/b/util.h' => h( 'b' ),
        'app/test/test_u.c' => TEST_C
      }
    end

    def placed_with(spelling, ws, app)
      spell = PathScenarioHarness::ROOT_SPELLINGS[spelling]
      roots = ->(root) { [spell.call( root, ws: ws, app: app )] }
      scene = scenario( scenario_yaml( ws: ws, app: app, paths: { test: roots.( 'test/**' ), source: roots.( 'src/**' ), include: roots.( 'src/**' ) } ) )
      return [scene, relative_placements( scene )]
    end

    (PathScenarioHarness::ROOT_SPELLINGS.keys - [:plain]).each do |spelling|
      it "places every build file as the plain spelling does, with #{spelling} roots" do
        in_workspace( files, symlink: spelling == :symlink ) do |ws, app|
          _, plain = placed_with( :plain, ws, app )
          scene, spelled = placed_with( spelling, ws, app )

          expect_one_spelling_each( scene[:configurator] )
          expect(spelled).to eq( plain )
        end
      end
    end
  end

  # --- G4: header-to-source correlation ---------------------------------------------------

  context 'G4: a header found beside its source by convention' do
    def files
      {
        'app/include/drv/x.h' => h( 'x' ), 'app/src/drv/x.c' => c( 'x' ),
        'app/components/foo/include/foo.h' => h( 'foo' ), 'app/components/foo/src/foo.c' => c( 'foo' ),
        'app/test/test_x.c' => TEST_C
      }
    end

    {
      'a plain include root'     => ['include/**'],
      'a `./` include root'      => ['./include/**'],
      'an absolute include root' => ['%{app}/include/**']
    }.each do |label, include|
      it "finds the source of a header below #{label}" do
        in_workspace( files ) do |ws, app|
          scene = scenario( scenario_yaml( ws: ws, app: app, paths: { test: ['test/**'], source: ['src/**'], include: include } ) )

          expect(scene[:finder].find_build_input_file( filepath: 'include/drv/x.h', complain: :ignore, context: :test )).to eq( 'src/drv/x.c' )
        end
      end
    end

    it 'finds the source of a header below a glob-middle include root' do
      in_workspace( files ) do |ws, app|
        scene = scenario( scenario_yaml( ws: ws, app: app, paths: { test: ['test/**'], source: ['components/*/src'], include: ['components/*/include'] } ) )

        expect(scene[:finder].find_build_input_file( filepath: 'components/foo/include/foo.h', complain: :ignore, context: :test )).to eq( 'components/foo/src/foo.c' )
      end
    end
  end

  # --- G15: a root above the build root --------------------------------------------------

  context 'G15: a root that holds the build root' do
    # A release compiles every collected source, so generated mocks and runners broke it
    it 'collects nothing from an existing build directory through a `:files` glob' do
      files = {
        'app/src/main.c' => c( 'main' ), 'app/src/main.h' => h( 'main' ), 'app/test/test_m.c' => TEST_C,
        'app/build/test/mocks/test/test_m/_t_/mock_main.c' => c( 'mock' ), 'app/build/vendor/unity/src/unity.c' => c( 'unity' )
      }
      in_workspace( files ) do |ws, app|
        yaml  = scenario_yaml( ws: ws, app: app, paths: { test: ['test/**'], source: ['src/**'], include: ['src/**'] }, files: { source: ['+:**/*.c'] } )
        scene = scenario( yaml )

        expect_collections_outside_build( scene[:configurator] )
        expect(scene[:configurator].collection_release_build_input.to_a.grep( %r{\Abuild/} )).to be_empty
        expect(scene[:configurator].collection_existing_test_build_input.to_a.grep( %r{\Abuild/test/} )).to be_empty
      end
    end
  end

  # --- G12: the working directory reached through a symlink -------------------------------

  context 'G12: absolute roots spelled through a symlink to the project' do
    it 'collects each file once' do
      files = { 'app/src/main.c' => c( 'main' ), 'app/src/main.h' => h( 'main' ), 'app/test/test_m.c' => TEST_C }
      in_workspace( files, symlink: true ) do |ws, app|
        scene = scenario( scenario_yaml( ws: ws, app: app, paths: { test: ['test/**'], source: ['src/**', '%{ws}/link/src/**'], include: ['src/**'] } ) )

        expect_one_spelling_each( scene[:configurator] )
      end
    end
  end
end
