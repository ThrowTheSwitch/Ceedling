# =========================================================================
#   Ceedling - Test-Centered Build System for C
#   ThrowTheSwitch.org
#   Copyright (c) 2010-26 Mike Karlesky, Mark VanderVoord, & Greg Williams
#   SPDX-License-Identifier: MIT
# =========================================================================


require 'spec_helper'
require 'migration/verify/config_checker'

describe Migration::ConfigChecker do
  Status = Struct.new( :success ) do
    def success? = success
  end

  def checker(output, success: true)
    @calls = []
    runner = lambda do |env, *command, chdir:|
      @calls << [env, command, chdir]
      [output, Status.new( success )]
    end
    return described_class.new( launcher: ['ruby', 'ceedling'], runner: runner )
  end

  it 'runs check on the file from its directory, without decorations or tool lookups' do
    result = checker( "Project configuration processed.\n" ).check( '/a/b/project.yml', ruby_replacement: false )
    env, command, chdir = @calls.first
    expect( env ).to eq( { 'CEEDLING_DECORATORS' => '0' } )
    expect( command ).to eq( ['ruby', 'ceedling', 'check', '--skip-tool-checks', '--project', 'project.yml'] )
    expect( chdir ).to eq( File.dirname( File.expand_path( '/a/b/project.yml' ) ) )
    expect( result.passed? ).to be( true )
    expect( result.problems ).to be_empty
  end

  it 'adds --ruby-replacement when asked' do
    result = checker( '' ).check( 'p.yml', ruby_replacement: true )
    expect( @calls.first[1].last ).to eq( '--ruby-replacement' )
    expect( result.ruby_replacement ).to be( true )
  end

  it 'collects the errors and warnings check printed, without its closing exception' do
    output = "NOTICE: fine\nERROR: Config path :paths >> :test => 'test' does not exist\nWARNING: odd\n" \
             "EXCEPTION: Ceedling configuration failed validation\n"
    result = checker( output, success: false ).check( 'p.yml', ruby_replacement: false )
    expect( result.status ).to eq( :problems )
    expect( result.problems ).to eq( [['ERROR', "Config path :paths >> :test => 'test' does not exist"], ['WARNING', 'odd']] )
  end

  it 'keeps the exception when it is all check said' do
    result = checker( "EXCEPTION: boom\n", success: false ).check( 'p.yml', ruby_replacement: false )
    expect( result.problems ).to eq( [['ERROR', 'boom']] )
  end

  it 'reports a silent failure as a problem' do
    result = checker( '', success: false ).check( 'p.yml', ruby_replacement: false )
    expect( result.problems ).to eq( [['ERROR', 'it failed without saying why']] )
  end

  it 'passes with only warnings' do
    expect( checker( "WARNING: odd\n" ).check( 'p.yml', ruby_replacement: false ).status ).to eq( :passed )
  end

  it 'reports a check that could not start as not run' do
    failing = described_class.new( launcher: ['x'], runner: ->( *_args, **_opts ) { raise Errno::ENOENT, 'x' } )
    result = failing.check( 'p.yml', ruby_replacement: false )
    expect( result.status ).to eq( :not_run )
    expect( result.reason ).to match( /No such file/ )
  end

  it 'launches this Ceedling with this Ruby' do
    expect( described_class.launcher( '/c' ) ).to eq( [RbConfig.ruby, '/c/bin/ceedling'] )
  end
end
