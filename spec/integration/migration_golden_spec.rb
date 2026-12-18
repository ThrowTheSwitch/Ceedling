# =========================================================================
#   Ceedling - Test-Centered Build System for C
#   ThrowTheSwitch.org
#   Copyright (c) 2010-26 Mike Karlesky, Mark VanderVoord, & Greg Williams
#   SPDX-License-Identifier: MIT
# =========================================================================

# Golden transformations for `ceedling migrate`.
#
# Each directory under spec/support/fixtures/migration/ is one realistic configuration:
# input.yml (plus any files it imports or enables as mixins) and expected.yml, the migrated
# file byte for byte. A case run with --follow also holds expected/<path>, the migrated
# copy of each file it references, at the path the migration writes it.
#
# Every case runs the whole migration with its real version steps: era detection, every
# rule, verification, and the written output. Only the interview and the final `ceedling
# check` are stand-ins: questions take their safe defaults, as with --yes, and the check
# passes. Each expected.yml was reviewed line by line against the release notes, the
# breaking changes, and the rule's intent; it is not merely a captured output.
#
# A second migration of expected.yml checks that the migrator recognizes its own output and
# changes nothing: Final::Provenance keeps the header, which already names the same file,
# release and date. The exception is a case whose first pass was blocked by an alias, which
# a second pass can finish once the alias is gone; it is listed below.

require 'spec_helper'
require 'migration_helper'
require 'tmpdir'
require 'fileutils'
require 'stringio'
require 'spec_integration_helper'
require 'migration/run'

describe 'ceedling migrate golden transformations (integration)' do
  GOLDEN_FIXTURES = File.expand_path( '../support/fixtures/migration', __dir__ )

  # tier: the confidence glyph the run ends with
  # labels: event labels the run must report
  # options: command line options beyond --yes
  # second_pass: false when a second migration is expected to change more (see above)
  GOLDEN_CASES = {
    'v031_temp_sensor_project'  => { tier: '🟡', labels: %w[REWRITTEN REMOVED RENAMED NOTICE DEFAULTED] },
    'v031_blinky_release_tools' => { tier: '🟡', labels: %w[REWRITTEN REMOVED RENAMED NOTICE] },
    'v031_report_plugins'       => { tier: '🟠', labels: %w[RENAMED REMOVED MOVED ADDED WARNING] },
    'v031_gcov'                 => { tier: '🟠', labels: %w[RESTRUCTURED REMOVED RENAMED WARNING] },
    'v031_flags_defines'        => { tier: '🟠', labels: %w[REWRITTEN DEFAULTED] },
    'v031_environment_runner'   => { tier: '🟠', labels: %w[REMOVED MOVED WARNING NOTICE] },
    'v031_tools_hooks'          => { tier: '🟠', labels: %w[MOVED REMOVED WARNING ADDED RENAMED] },
    'v031_crlf_bom_comments'    => { tier: '🟡', labels: %w[REWRITTEN RENAMED MOVED ADDED] },
    'v031_unmigratable'         => { tier: '🟠', labels: %w[UNMIGRATED WARNING NOTICE], second_pass: false },
    'v031_follow_imports'       => { tier: '🟡', labels: %w[RESTRUCTURED REWRITTEN], options: { follow: true } },
    'v1_0_project'              => { tier: '🟠', labels: %w[REMOVED RENAMED REWRITTEN WARNING NOTICE] },
    'v1_1_project'              => { tier: '🟠', labels: %w[REWRITTEN REMOVED NOTICE DEFAULTED] },
    'v1_2_paths_quotes'         => { tier: '🟠', labels: %w[NOTICE DEFAULTED REWRITTEN] }
  }.freeze

  let( :checker ) do
    Class.new do
      def check(_path, ruby_replacement:)
        return Migration::CheckResult.new( status: :passed, problems: [], ruby_replacement: ruby_replacement )
      end
    end.new
  end

  let( :file_wrapper ) { FileWrapper.new( loginator: IntegrationSpecHelpers::NULL, verbosinator: IntegrationSpecHelpers::NULL ) }

  let( :app ) { Migration::App.new( ceedling_root: '/c', target_version: '1.2.3', release_version: '1.2.3', date: '2026-12-17' ) }

  def migrate(input, loginator, **options)
    session = Interview::Session.new( source: Interview::DefaultsSource.new, renderer: Interview::Renderer.new( output: StringIO.new ) )
    run = Migration::Run.new( app: app, loginator: loginator, yaml_wrapper: YamlWrapper.new( { file_wrapper: nil } ), file_wrapper: file_wrapper,
                              session: session, checker: checker )
    return run.call( { verbosity: Verbosity::NORMAL, yes: true }.merge( options ), input )
  end

  # The case's input files in `dir`, without its expectations
  def stage(name, dir)
    source = File.join( GOLDEN_FIXTURES, name )
    Dir.children( source ).reject { |entry| entry.start_with?( 'expected' ) }.each do |entry|
      FileUtils.cp_r( File.join( source, entry ), dir )
    end
  end

  def bytes(path)
    return File.binread( path )
  end

  it 'has a fixture directory for every case and a case for every fixture directory' do
    expect( Dir.children( GOLDEN_FIXTURES ).select { |name| File.directory?( File.join( GOLDEN_FIXTURES, name ) ) }.sort ).to eq( GOLDEN_CASES.keys.sort )
  end

  GOLDEN_CASES.each do |name, golden|
    describe name do
      around( :each ) do |example|
        Dir.mktmpdir do |dir|
          @dir = dir
          stage( name, dir )
          example.run
        end
      end

      let( :expected ) { File.join( GOLDEN_FIXTURES, name, 'expected.yml' ) }

      it 'writes the expected migration and ends with the expected confidence' do
        loginator = MigrationHelper::CapturingLoginator.new
        code = migrate( File.join( @dir, 'input.yml' ), loginator, **golden.fetch( :options, {} ) )

        expect( code ).to eq( Migration::Run::EXIT_OK )
        expect( bytes( File.join( @dir, 'input.1.2.3.yml' ) ) ).to eq( bytes( expected ) )
        expect( loginator.text( Verbosity::NORMAL ).lines.last ).to start_with( golden[:tier] )
        golden[:labels].each { |label| expect( loginator.text( Verbosity::NORMAL ) ).to match( /\s#{label}\s/ ) }
      end

      next unless golden.fetch( :options, {} )[:follow]

      it 'writes the expected migration of each file it references' do
        migrate( File.join( @dir, 'input.yml' ), MigrationHelper::CapturingLoginator.new, **golden[:options] )

        expected_dir = File.join( GOLDEN_FIXTURES, name, 'expected' )
        Dir.glob( '**/*.yml', base: expected_dir ).each do |relative|
          expect( bytes( File.join( @dir, relative ) ) ).to eq( bytes( File.join( expected_dir, relative ) ) ), relative
        end
      end
    end

    next if golden[:second_pass] == false

    # The provenance header names the same file, release and date, so it is kept as it is
    it "#{name}: a second migration changes nothing" do
      Dir.mktmpdir do |dir|
        FileUtils.cp( File.join( GOLDEN_FIXTURES, name, 'expected.yml' ), File.join( dir, 'input.yml' ) )
        expect( migrate( File.join( dir, 'input.yml' ), MigrationHelper::CapturingLoginator.new ) ).to eq( Migration::Run::EXIT_OK )
        expect( bytes( File.join( dir, 'input.1.2.3.yml' ) ) ).to eq( bytes( File.join( GOLDEN_FIXTURES, name, 'expected.yml' ) ) )
      end
    end
  end

  it 'v031_unmigratable: a second migration finishes what the alias blocked' do
    Dir.mktmpdir do |dir|
      FileUtils.cp( File.join( GOLDEN_FIXTURES, 'v031_unmigratable', 'expected.yml' ), File.join( dir, 'input.yml' ) )
      migrate( File.join( dir, 'input.yml' ), MigrationHelper::CapturingLoginator.new )

      second = File.read( File.join( dir, 'input.1.2.3.yml' ), encoding: 'UTF-8' )
      expect( second ).to include( ":release:\n    :compile:\n      - -Wall\n      - -Wextra\n" )
      expect( second ).not_to include( '&warnings' )
    end
  end
end
