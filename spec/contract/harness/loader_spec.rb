# =========================================================================
#   Ceedling - Test-Centered Build System for C
#   ThrowTheSwitch.org
#   Copyright (c) 2010-26 Mike Karlesky, Mark VanderVoord, & Greg Williams
#   SPDX-License-Identifier: MIT
# =========================================================================

require 'spec_helper'
require 'contract/loader'
require 'contract/tree_writer'

describe Contract::Loader do

  let( :minimal ) do
    {
      'id'    => 'RES-901',
      'title' => 'A minimal row',
      'modes' => ['none'],
      'tree'  => { 'test/test_a.c' => "#include \"unity.h\"\n" }
    }
  end

  def parse( data )
    return Contract::Loader.parse( data, source: 'spec' )
  end

  # A misspelled variant key would leave its target unchecked, as a skip, forever
  it 'rejects a target keyed by no variant of the row' do
    target = { 'test' => [{ 'outcome' => { 'status' => 'pass' } }] }
    expect { parse( minimal.merge( 'target' => target ) ) }.to raise_error( Contract::RowError, /target names test, which is no variant of this row; its variants are none/ )
  end

  it 'rejects a target that promises no build' do
    expect { parse( minimal.merge( 'target' => { 'none' => [] } ) ) }.to raise_error( Contract::RowError, /target for none promises no build/ )
  end

  it "names a target's sections as a report holds them" do
    require 'contract/report'
    expect( Contract::Loader::TARGET_SECTIONS ).to eq( ['task'] + Contract::Report::SECTIONS + Contract::Report::OPTIONAL_SECTIONS )
  end

  it 'rejects a target section the report does not have' do
    target = { 'none' => [{ 'resolve' => {} }] }
    expect { parse( minimal.merge( 'target' => target ) ) }.to raise_error( Contract::RowError, /target for none names resolve, which no report holds/ )
  end

  # A target mapping promises only the keys it names, so an empty one promises nothing
  it 'rejects a target mapping that names no key, at any depth' do
    target = { 'none' => [{ 'outcome' => { 'status' => 'pass' } }, { 'placements' => { 'objects' => {} } }] }
    expect { parse( minimal.merge( 'target' => target ) ) }.to raise_error( Contract::RowError, /target for none build 2 promises nothing at placements > objects/ )
  end

  # A delta row's target may leave its first build as recorded
  it 'takes an empty build report beside one that promises' do
    steps = [{ 'build' => 'test:all' }, { 'build' => 'test:all' }]
    row = parse( minimal.merge( 'steps' => steps, 'target' => { 'none' => [{}, { 'outcome' => { 'status' => 'pass' } }] } ) )
    expect( row.target['none'].first ).to eq( {} )
  end

  it 'rejects a target whose every build promises nothing' do
    expect { parse( minimal.merge( 'target' => { 'none' => [{}, {}] } ) ) }.to raise_error( Contract::RowError, /target for none promises nothing in any build/ )
  end

  it 'fills each optional field with its default' do
    row = parse( minimal )

    expect( row.platforms ).to eq( %w[linux macos windows] )
    expect( row.plugins ).to eq( [] )
    expect( row.project ).to eq( {} )
    expect( row.steps.map( &:kind ) ).to eq( ['build'] )
    expect( row.steps.first.arg ).to eq( 'test:all' )
    expect( row.divergences ).to eq( [] )
    expect( row.target ).to be_nil
    expect( row.variants.map( &:key ) ).to eq( ['none'] )
  end

  it 'names a named leg in its variant key' do
    row = parse( minimal.merge( 'modes' => ['none', 'tests'], 'legs' => { 'gcov' => { 'plugins' => ['gcov'] } } ) )

    expect( row.variants.map( &:key ) ).to eq( ['none/gcov', 'tests/gcov'] )
    expect( row.variants.first.leg.plugins ).to eq( ['gcov'] )
  end

  it 'rejects an unknown row key, so a misspelled field fails loudly' do
    expect { parse( minimal.merge( 'divergence' => [] ) ) }.to raise_error( Contract::RowError, /unknown row key divergence/ )
  end

  # Each is a setting the oracle resolves an #include with
  it 'lets a leg that names mocks another way keep its own compiler column' do
    [{ mock_prefix: 'fake_' }, { mock_suffix: '_sfx' }].each do |cmock|
      leg = parse( minimal.merge( 'legs' => { 'named' => { 'project' => { cmock: cmock } } } ) ).legs.first

      expect( leg.oracle_inputs? ).to be( true ), "#{cmock} isn't among the oracle's settings"
    end
  end

  it 'rejects an unknown key in a leg, a step and a divergence' do
    expect { parse( minimal.merge( 'legs' => { 'a' => { 'plugin' => ['gcov'] } } ) ) }.to raise_error( Contract::RowError, /unknown leg a key plugin/ )
    expect { parse( minimal.merge( 'steps' => [{ 'biuld' => 'test:all' }] ) ) }.to raise_error( Contract::RowError, /unknown step key biuld/ )
    divergence = { 'at' => 'resolved test/test_a.c "a.h"', 'kind' => 'defect', 'note' => 'n', 'why' => 'x' }
    expect { parse( minimal.merge( 'divergences' => [divergence] ) ) }.to raise_error( Contract::RowError, /unknown divergence key why/ )
  end

  it 'accepts an ID of the collection area' do
    expect( parse( minimal.merge( 'id' => 'COL-001' ) ).id ).to eq( 'COL-001' )
  end

  it 'rejects an ID that names no behavior area' do
    expect { parse( minimal.merge( 'id' => 'AB-032' ) ) }.to raise_error( Contract::RowError, /not an area code/ )
    expect { parse( minimal.merge( 'id' => 'ISO-1' ) ) }.to raise_error( Contract::RowError, /not an area code/ )
  end

  it 'rejects a narrowed platform list without its reason' do
    expect { parse( minimal.merge( 'platforms' => ['linux'] ) ) }.to raise_error( Contract::RowError, /platform_note/ )
    expect( parse( minimal.merge( 'platforms' => ['linux'], 'platform_note' => 'GCC only' ) ).platforms ).to eq( ['linux'] )
  end

  it 'rejects a mode Ceedling does not have, and a row without modes' do
    expect { parse( minimal.merge( 'modes' => ['partials'] ) ) }.to raise_error( Contract::RowError, /modes names partials/ )
    expect { parse( minimal.reject { |key, _| key == 'modes' } ) }.to raise_error( Contract::RowError, /at least one/ )
  end

  it 'rejects a Partials row in any mode but all, since Partials force it' do
    project = { project: { use_partials: true } }
    expect { parse( minimal.merge( 'project' => project, 'modes' => ['tests'] ) ) }.to raise_error( Contract::RowError, /Partials force/ )
    expect( parse( minimal.merge( 'project' => project, 'modes' => ['all'] ) ).partials? ).to be( true )
  end

  it 'rejects a divergence that names no resolved entry, kind or note' do
    base = { 'at' => 'resolved test/test_a.c "a.h"', 'kind' => 'defect', 'note' => 'A note' }
    expect( parse( minimal.merge( 'divergences' => [base] ) ).divergences.first.at ).to eq( 'test/test_a.c "a.h"' )

    expect { parse( minimal.merge( 'divergences' => [base.merge( 'at' => 'test/test_a.c' )] ) ) }.to raise_error( Contract::RowError, /must name a resolved entry/ )
    expect { parse( minimal.merge( 'divergences' => [base.merge( 'kind' => 'accepted' )] ) ) }.to raise_error( Contract::RowError, /kind "accepted"/ )
    expect { parse( minimal.merge( 'divergences' => [base.merge( 'note' => ' ' )] ) ) }.to raise_error( Contract::RowError, /note/ )
  end

  it 'reads build, write, delete and clobber steps, and needs one build' do
    steps = [{ 'build' => 'test:all' }, { 'write' => { 'src/a.h' => "\n" } }, { 'delete' => ['src/b.h'] }, { 'clobber' => nil }, { 'build' => 'test:all' }]
    expect( parse( minimal.merge( 'steps' => steps ) ).steps.map( &:kind ) ).to eq( %w[build write delete clobber build] )

    expect { parse( minimal.merge( 'steps' => [{ 'write' => { 'a.h' => "\n" } }] ) ) }.to raise_error( Contract::RowError, /at least one build step/ )
  end

  context 'a build step beyond its task' do
    def build_step( options )
      return parse( minimal.merge( 'steps' => [{ 'build' => 'test:all' }.merge( options )] ) ).steps.first
    end

    it 'runs a plain task with no arguments, from the project root, and records no listing' do
      step = parse( minimal ).steps.first

      expect( step.arguments ).to eq( [] )
      expect( step.cwd ).to be_nil
      expect( step.listing? ).to be( false )
    end

    it 'reads the arguments that go before its task, the directory it runs from and its listing' do
      step = build_step( 'args' => ['--project', 'app/project.yml'], 'cwd' => '..', 'listing' => true )

      expect( step.arg ).to eq( 'test:all' )
      expect( step.arguments ).to eq( ['--project', 'app/project.yml'] )
      expect( step.cwd ).to eq( '..' )
      expect( step.listing? ).to be( true )
    end

    it 'rejects an argument list that is not a list of words, and a directory or listing of the wrong kind' do
      expect { build_step( 'args' => '--project x' ) }.to raise_error( Contract::RowError, /args is a list of arguments/ )
      expect { build_step( 'args' => [] ) }.to raise_error( Contract::RowError, /args is a list of arguments/ )
      expect { build_step( 'args' => ['--project', 3] ) }.to raise_error( Contract::RowError, /args is a list of arguments/ )
      expect { build_step( 'cwd' => ' ' ) }.to raise_error( Contract::RowError, /cwd names a directory/ )
      expect { build_step( 'cwd' => ['..'] ) }.to raise_error( Contract::RowError, /cwd names a directory/ )
      expect { build_step( 'listing' => 'yes' ) }.to raise_error( Contract::RowError, /listing is true or false/ )
    end

    it 'leaves them to a build step, and still rejects any other key' do
      write = { 'write' => { 'src/a.h' => "\n" }, 'cwd' => '..' }
      expect { parse( minimal.merge( 'steps' => [write, { 'build' => 'test:all' }] ) ) }.to raise_error( Contract::RowError, /only a build step takes args, cwd, listing, messages, results, directories/ )
      clobber = { 'clobber' => nil, 'messages' => true }
      expect { parse( minimal.merge( 'steps' => [clobber, { 'build' => 'test:all' }] ) ) }.to raise_error( Contract::RowError, /only a build step takes/ )
      expect { build_step( 'dir' => '..' ) }.to raise_error( Contract::RowError, /unknown step key dir/ )
    end

    it 'rejects a step that names two kinds, or none' do
      expect { parse( minimal.merge( 'steps' => [{ 'build' => 'test:all', 'clobber' => nil }] ) ) }.to raise_error( Contract::RowError, /mapping of one step kind/ )
      expect { parse( minimal.merge( 'steps' => [{ 'cwd' => '..' }] ) ) }.to raise_error( Contract::RowError, /mapping of one step kind/ )
    end

    it 'accepts a target that promises a build listing' do
      row = parse( minimal.merge( 'steps' => [{ 'build' => 'files:header', 'listing' => true }], 'target' => { 'none' => [{ 'listing' => ['Header files:'] }] } ) )
      expect( row.target['none'].first ).to eq( 'listing' => ['Header files:'] )
    end
  end

  # Sections a report holds only when its step asks, so no other row's recording changes
  context 'the sections a build step opts into' do
    def build_step( options )
      return parse( minimal.merge( 'steps' => [{ 'build' => 'test:all' }.merge( options )] ) ).steps.first
    end

    it 'records no messages, results or directories unless the step asks' do
      step = parse( minimal ).steps.first

      expect( step.messages? ).to be( false )
      expect( step.results? ).to be( false )
      expect( step.directories ).to eq( [] )
    end

    it 'reads the messages and results switches and the directories to list' do
      step = build_step( 'messages' => true, 'results' => true, 'directories' => ['build/test/mocks', '..'] )

      expect( step.messages? ).to be( true )
      expect( step.results? ).to be( true )
      expect( step.directories ).to eq( ['build/test/mocks', '..'] )
    end

    it 'takes false for a switch, as no section' do
      step = build_step( 'messages' => false, 'results' => false )

      expect( [step.messages?, step.results?] ).to eq( [false, false] )
    end

    it 'rejects a switch that is not true or false, and directories that are not a list of paths' do
      expect { build_step( 'messages' => 'yes' ) }.to raise_error( Contract::RowError, /messages is true or false/ )
      expect { build_step( 'results' => 1 ) }.to raise_error( Contract::RowError, /results is true or false/ )
      expect { build_step( 'directories' => 'build' ) }.to raise_error( Contract::RowError, /directories is a list of paths/ )
      expect { build_step( 'directories' => [] ) }.to raise_error( Contract::RowError, /directories is a list of paths/ )
      expect { build_step( 'directories' => ['build', ' '] ) }.to raise_error( Contract::RowError, /directories is a list of paths/ )
      expect { build_step( 'directories' => ['build', 'build'] ) }.to raise_error( Contract::RowError, /directories names build twice/ )
    end

    # Each directory is spelled one way, so two spellings of one place can't both be listed
    it 'writes each directory in one spelling, and finds two spellings of one place' do
      step = build_step( 'directories' => ['./build/', 'build/test/../out', '../shared/', '%{far}/inc/.', '%{app}/src', '../app/test'] )
      expect( step.directories ).to eq( ['build', 'build/out', '../shared', '%{far}/inc', 'src', 'test'] )

      expect { build_step( 'directories' => ['build', './build/'] ) }.to raise_error( Contract::RowError, /directories names build twice/ )
    end

    # Above the workspace lie other processes' files, which differ on every run
    it 'rejects a directory above the workspace or written absolutely' do
      ['../..', '../../tmp', 'build/../../..', '%{far}/..', '/etc', 'C:/Windows', '\\etc', '\\\\server\\share', 'C:foo', '~/x', '~',
       './~', '%{app}/~', 'build/../~', './~x', './C:/Windows'].each do |dir|
        expect { build_step( 'directories' => [dir] ) }.to raise_error( Contract::RowError, /directories names #{Regexp.escape( dir )}, which lies outside the workspace/ )
      end
    end

    # A placeholder stands alone as a path's first segment, as a tree path writes it
    it 'rejects a placeholder that is not a whole first segment' do
      ['%{far}x', '%{app}x', '%{app}..', 'build/%{far}/x', '%{farther}/x'].each do |dir|
        expect { build_step( 'directories' => [dir] ) }.to raise_error( Contract::RowError, /directories names #{Regexp.escape( dir )}, which uses %\{far\} or %\{app\} other than as its first segment/ )
      end
    end

    # macOS and Windows file systems ignore letter case, so these name one directory there
    it 'rejects two spellings of one directory that differ only in letter case' do
      expect { build_step( 'directories' => ['Build', 'build'] ) }.to raise_error( Contract::RowError, /directories names Build and build twice/ )
    end

    it 'rejects a target listing a directory its step does not list, or in another spelling' do
      steps = [{ 'build' => 'test:all', 'directories' => ['./build/'] }]
      expect( parse( minimal.merge( 'steps' => steps, 'target' => { 'none' => [{ 'directories' => { 'build' => [] } }] } ) ).steps.first.directories ).to eq( ['build'] )

      ['./build/', 'out'].each do |key|
        target = { 'none' => [{ 'directories' => { key => [] } }] }
        expect { parse( minimal.merge( 'steps' => steps, 'target' => target ) ) }.to raise_error( Contract::RowError, /target for none build 1 lists directory #{Regexp.escape( key )}, which its step does not; it lists build/ )
      end
    end

    # The section maps each directory to its files, so a list could never match it
    it 'rejects a target that promises directories as anything but a mapping' do
      steps  = [{ 'build' => 'test:all', 'directories' => ['build'] }]
      target = { 'none' => [{ 'directories' => ['build'] }] }
      expect { parse( minimal.merge( 'steps' => steps, 'target' => target ) ) }.to raise_error( Contract::RowError, /target for none build 1 promises directories as other than a mapping of each directory to its files/ )
    end

    # A build past the last step never runs, so its promise could never be met
    it 'rejects a target that promises more or fewer builds than its steps run' do
      expect { parse( minimal.merge( 'target' => { 'none' => [{}, { 'outcome' => { 'status' => 'pass' } }] } ) ) }.to raise_error( Contract::RowError, /target for none promises 2 builds, and its steps run 1/ )

      steps = [{ 'build' => 'test:all' }, { 'build' => 'test:all' }]
      expect { parse( minimal.merge( 'steps' => steps, 'target' => { 'none' => [{ 'outcome' => { 'status' => 'pass' } }] } ) ) }.to raise_error( Contract::RowError, /target for none promises 1 build, and its steps run 2/ )
    end

    # A target section the step doesn't ask for would never be in the report, so the
    # target would stay pending for good
    it 'rejects a target that promises a section its build step does not ask for' do
      steps  = [{ 'build' => 'test:all', 'results' => true }, { 'build' => 'test:all' }]
      target = { 'none' => [{}, { 'results' => { 'test/test_a' => { 'passed' => 1 } } }] }
      expect { parse( minimal.merge( 'steps' => steps, 'target' => target ) ) }.to raise_error( Contract::RowError, /target for none build 2 promises results, which its step does not ask for/ )

      %w[listing messages directories].each do |section|
        target = { 'none' => [{ section => ['x'] }] }
        expect { parse( minimal.merge( 'target' => target ) ) }.to raise_error( Contract::RowError, /promises #{section}, which its step does not ask for/ )
      end
    end

    it "reads a leg's own steps for the sections its target may promise" do
      legs   = { 'gcov' => { 'steps' => [{ 'build' => 'gcov:all', 'messages' => true }] } }
      target = { 'none/gcov' => [{ 'messages' => [] }] }

      expect( parse( minimal.merge( 'legs' => legs, 'target' => target ) ).target.keys ).to eq( ['none/gcov'] )
    end

    it 'accepts a target that promises messages, results or a directory listing' do
      steps  = [{ 'build' => 'test:all', 'messages' => true, 'results' => true, 'directories' => ['build/test/mocks'] }]
      target = { 'none' => [{ 'messages' => ['NOTICE: a'], 'results' => { 'test/test_a' => { 'passed' => 1 } }, 'directories' => { 'build/test/mocks' => [] } }] }

      expect( parse( minimal.merge( 'steps' => steps, 'target' => target ) ).target['none'].first.keys ).to eq( %w[messages results directories] )
    end
  end

  it 'adds the new area to the IDs a row may carry' do
    expect( parse( minimal.merge( 'id' => 'CLI-001' ) ).id ).to eq( 'CLI-001' )
  end

  it 'requires the ID to match the file name' do
    Dir.mktmpdir do |dir|
      path = File.join( dir, 'RES-902.yml' )
      File.write( path, YAML.dump( minimal ) )
      expect { Contract::Loader.load( path ) }.to raise_error( Contract::RowError, /does not match its filename/ )
    end
  end

  it 'loads every row file in the tier' do
    rows = Contract::Loader.all
    expect( rows ).not_to be_empty
    expect( rows.map( &:id ) ).to eq( rows.map( &:id ).uniq )
  end

end

describe Contract::TreeWriter do

  it 'writes project files, files beside the project and files far outside it' do
    Contract::Workspace.create do |workspace|
      Contract::TreeWriter.write( workspace, {
        'src/a.h'          => "int a;\n",
        '../shared/b.h'    => "int b;\n",
        '%{far}/c.h'       => "#include \"%{far}/d.h\"\n"
      } )

      expect( File.read( File.join( workspace.app, 'src', 'a.h' ) ) ).to eq( "int a;\n" )
      expect( File.read( File.join( workspace.root, 'shared', 'b.h' ) ) ).to eq( "int b;\n" )
      expect( File.read( File.join( workspace.far, 'c.h' ) ) ).to eq( "#include \"#{workspace.far}/d.h\"\n" )
      expect( workspace.far ).not_to start_with( workspace.root )
    end
  end

  it "expands %{tools} in a file's text as the harness's own tools directory" do
    Contract::Workspace.create do |workspace|
      Contract::TreeWriter.write( workspace, { 'mixin.yml' => "path: '%{tools}/x.rb'\n" } )

      tools = File.join( Contract::CHECKOUT, 'spec', 'support', 'contract', 'tools' )
      expect( File.read( File.join( workspace.app, 'mixin.yml' ) ) ).to eq( "path: '#{tools}/x.rb'\n" )
    end
  end

  # A row that could name the checkout by a tree path could write into it
  it 'keeps a tree path that names %{tools} inside the project' do
    Contract::Workspace.create do |workspace|
      expect( workspace.locate( '%{tools}/x.rb' ) ).to eq( File.join( workspace.app, '%{tools}', 'x.rb' ) )
    end
  end

  it 'applies a delete step to a directory and everything below it' do
    tree = { 'src/a/x.h' => '', 'src/a/y.h' => '', 'src/ab.h' => '' }
    step = Contract::Step.new( kind: 'delete', arg: ['src/a'] )
    expect( Contract::TreeWriter.apply( tree, step ).keys ).to eq( ['src/ab.h'] )
  end

end
