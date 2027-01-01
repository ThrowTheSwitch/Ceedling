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
require 'fixtures/c_fixtures'
require 'yaml'

describe 'Path scenarios (integration)' do
  include PathScenarioHarness

  # --- #1387: long roots shorten to a marker in build paths -------------------------------

  # A vendor's include root far outside the project, and a source root nested deep inside
  # it, add their whole locations to every build path below them. Each gives way to a short
  # marker, and everything below the root keeps its path.
  context '#1387: a long root outside the project and one deep inside it' do
    def files
      {
        **CFixtures.c_module( 'app/src/main', 'main', include_header: false ),
        **CFixtures.c_module( 'app/lib/vendor/acme/hal/hal', 'hal', include_header: false ),
        'app/test/test_m.c' => CFixtures.test_file( body: "void test_it(void) {}\n" )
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
      in_workspace( files, far: { 'inc/os/cmsis_os2.h' => CFixtures.mockable_header( 'os' ) } ) do |ws, app|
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
      in_workspace( files, far: { 'inc/os/cmsis_os2.h' => CFixtures.mockable_header( 'os' ) } ) do |ws, app|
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
        **CFixtures.c_module( 'app/src/a/util', 'a', include_header: false ),
        **CFixtures.c_module( 'app/src/b/util', 'b', include_header: false ),
        'app/test/test_u.c' => CFixtures.test_file( body: "void test_it(void) {}\n" )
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

  # --- G15: a root above the build root --------------------------------------------------

  context 'G15: a root that holds the build root' do
    # A release compiles every collected source, so generated mocks and runners broke it
    it 'collects nothing from an existing build directory through a `:files` glob' do
      files = {
        **CFixtures.c_module( 'app/src/main', 'main', include_header: false ),
        'app/test/test_m.c' => CFixtures.test_file( body: "void test_it(void) {}\n" ),
        'app/build/test/mocks/test/test_m/_t_/mock_main.c' => "int mock(void) { return 0; }\n",
        'app/build/vendor/unity/src/unity.c' => "int unity(void) { return 0; }\n"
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
      files = { **CFixtures.c_module( 'app/src/main', 'main', include_header: false ), 'app/test/test_m.c' => CFixtures.test_file( body: "void test_it(void) {}\n" ) }
      in_workspace( files, symlink: true ) do |ws, app|
        scene = scenario( scenario_yaml( ws: ws, app: app, paths: { test: ['test/**'], source: ['src/**', '%{ws}/link/src/**'], include: ['src/**'] } ) )

        expect_one_spelling_each( scene[:configurator] )
      end
    end
  end

  # --- Names that tools leave behind ------------------------------------------------------

  # Version control systems name such directories, and editors and crashes such files
  context 'files whose names tools use for copies and dumps' do
    it 'are collected as any other, each once' do
      files = {
        'app/src/a.c'       => "int a(void) { return 0; }\n",
        'app/src/CVS/b.c'   => "int b(void) { return 0; }\n",
        'app/src/core'      => "int core(void) { return 0; }\n",
        'app/src/c.bak'     => "int c(void) { return 0; }\n",
        'app/inc/CVS/w.h'   => CFixtures.mockable_header( 'w' ),
        'app/sup/CVS/s.c'   => "int s(void) { return 0; }\n",
        'app/test/test_m.c' => CFixtures.test_file( body: "void test_it(void) {}\n" )
      }
      in_workspace( files ) do |ws, app|
        paths        = { test: ['test/**'], source: ['src/**'], include: ['inc/**'], support: ['sup/**'] }
        scene        = scenario( scenario_yaml( ws: ws, app: app, paths: paths, files: { source: ['+:src/core', '+:src/c.bak', '+:src/CVS/b.c'] } ) )
        configurator = scene[:configurator]

        expect(configurator.collection_all_source.to_a).to eq( ['src/a.c', 'src/CVS/b.c', 'src/core', 'src/c.bak'] )
        expect(configurator.collection_all_headers.to_a).to eq( ['inc/CVS/w.h'] )
        expect(configurator.collection_all_support.to_a).to eq( ['sup/CVS/s.c'] )
      end
    end
  end

  # --- Names that read as patterns ------------------------------------------------------

  # Sources are gathered again without the tests beside them, and a bracket in a source's
  # own name must survive that
  context 'tests and sources in one directory' do
    it 'keeps a source whose name holds brackets' do
      files = {
        'app/src/b[1].c'   => "int b(void) { return 0; }\n",
        'app/src/test_b.c' => CFixtures.test_file( body: "void test_it(void) {}\n" )
      }
      in_workspace( files ) do |ws, app|
        scene = scenario( scenario_yaml( ws: ws, app: app, paths: { test: ['src/**'], source: ['src/**'], include: ['src/**'] } ) )

        expect(scene[:configurator].collection_all_source.to_a).to eq( ['src/b[1].c'] )
      end
    end
  end
end
