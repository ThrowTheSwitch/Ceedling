# =========================================================================
#   Ceedling - Test-Centered Build System for C
#   ThrowTheSwitch.org
#   Copyright (c) 2010-26 Mike Karlesky, Mark VanderVoord, & Greg Williams
#   SPDX-License-Identifier: MIT
# =========================================================================

require 'spec_helper'
require 'in_memory_file_wrapper'
require 'ceedling/filesystem/file_wrapper'
require 'stringio'
require 'ceedling/interview/interview'
require 'migration/options'
require 'migration/output_planner'

describe Migration::OutputPlanner do
  before( :each ) do
    @dir = File.expand_path( '/w' )
    @input = File.join( @dir, 'project.yml' )
    @files = InMemoryFileWrapper.new( { @input => ":project:\n" } )
  end

  def options(**flags)
    return Migration::Options.new( input: @input, in_place: false, force: false, dry_run: false, follow: false, yes: false, **flags )
  end

  def planner(release: '1.2.3', session: Interview::Session.new( source: Interview::DefaultsSource.new ), **flags)
    return described_class.new( options: options( **flags ), release_version: release, session: session, file_wrapper: @files )
  end

  # A source that answers as a person at the console would
  class AnsweringSource
    def initialize(value)
      @value = value
    end

    def interactive? = true

    def answer(question, _renderer)
      return Interview::Answer.new( question_id: question.id, value: @value, defaulted: false, source: :user )
    end
  end

  def answering(value)
    return Interview::Session.new( source: AnsweringSource.new( value ), renderer: Interview::Renderer.new( output: StringIO.new ) )
  end

  describe 'naming' do
    it 'names the output for the release beside the input' do
      expect( planner.output_path ).to eq( File.join( @dir, 'project.1.2.3.yml' ) )
    end

    it 'names the output migration without a release version' do
      expect( planner( release: nil ).output_path ).to eq( File.join( @dir, 'project.migration.yml' ) )
    end

    it 'keeps a bare file name bare' do
      expect( described_class.default_name( 'project.yml', '1.2.0-rc1' ) ).to eq( 'project.1.2.0-rc1.yml' )
      expect( described_class.default_name( 'cfg', nil ) ).to eq( 'cfg.migration' )
    end

    it 'makes an unusual version safe for a file name' do
      expect( described_class.default_name( 'a/p.yml', '1.2/3 x' ) ).to eq( 'a/p.1.2_3_x.yml' )
    end

    it 'honors --output and --in-place' do
      expect( planner( output: 'out.yml' ).output_path ).to eq( 'out.yml' )
      expect( planner( in_place: true ).output_path ).to eq( @input )
    end

    it 'names the report after the output unless given a path' do
      expect( planner.report_path ).to be_nil
      expect( planner( report: '' ).report_path ).to eq( File.join( @dir, 'project.1.2.3.yml.migration.log' ) )
      expect( planner( report: 'r.log' ).report_path ).to eq( 'r.log' )
    end
  end

  describe 'permit!' do
    it 'allows a new file' do
      expect { planner.permit! }.not_to raise_error
    end

    it 'refuses an existing file when no one can be asked' do
      @files.add( planner.output_path, 'old' )
      expect { planner.permit! }.to raise_error( Migration::OutputError, /--force/ )
    end

    it 'explains --in-place needs --force when no one can be asked' do
      expect { planner( in_place: true ).permit! }.to raise_error( Migration::OutputError, /--in-place/ )
    end

    it 'allows an existing file with --force or --dry-run' do
      @files.add( planner.output_path, 'old' )
      expect { planner( force: true ).permit! }.not_to raise_error
      expect { planner( dry_run: true ).permit! }.not_to raise_error
    end

    it 'asks when someone can answer, and stops on no' do
      @files.add( planner.output_path, 'old' )
      expect { planner( session: answering( true ) ).permit! }.not_to raise_error
      expect { planner( session: answering( false ) ).permit! }.to raise_error( described_class::Declined )
    end
  end

  describe 'reading and writing' do
    it 'reads bytes and refuses a file too large to be configuration' do
      expect( described_class.read( @input, @files ) ).to eq( ":project:\n".b )
      big = instance_double( 'FileWrapper', stat: InMemoryFileWrapper::Stat.new( described_class::MAX_INPUT_BYTES + 1 ) )
      expect { described_class.read( @input, big ) }.to raise_error( Migration::UsageError, /larger than 5 MB/ )
    end

    it 'reports an unreadable input as a usage error' do
      expect { described_class.read( File.join( @dir, 'none.yml' ), @files ) }.to raise_error( Migration::UsageError, /none\.yml could not be read/ )
      allow( @files ).to receive( :read_binary ).and_raise( Errno::EACCES )
      expect { described_class.read( @input, @files ) }.to raise_error( Migration::UsageError, /could not be read: Permission denied/ )
    end

    it 'writes the output, keeping the original as .bak in place' do
      plan = planner( in_place: true, force: true )
      plan.write( "new\n".b )
      expect( @files[@input] ).to eq( "new\n" )
      expect( @files["#{@input}.bak"] ).to eq( ":project:\n" )
    end

    it 'reports a failed write as an output error' do
      plan = planner( output: File.join( @dir, 'missing', 'out.yml' ) )
      expect { plan.write( 'x' ) }.to raise_error( Migration::OutputError, /could not be written/ )
    end
  end
end
