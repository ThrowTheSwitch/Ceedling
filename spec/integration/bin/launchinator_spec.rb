# =========================================================================
#   Ceedling - Test-Centered Build System for C
#   ThrowTheSwitch.org
#   Copyright (c) 2010-26 Mike Karlesky, Mark VanderVoord, & Greg Williams
#   SPDX-License-Identifier: MIT
# =========================================================================

# Launchinator decides whether another installation can run on its own from what
# Installation finds on disk. Its unit spec stands in for those findings; these build real
# installation trees. Replacing this process is the one step left out: Handoff's seam to
# the operating system records the command instead.

require 'spec_helper'
require 'file_tree_helper'
require 'ceedling/constants'
require 'launchinator'
require 'app_cfg'

describe 'Launchinator handing off to an installation on disk (integration)' do
  include FileTreeHelper

  around(:each) do |example|
    with_tree_root do |root|
      @root = root
      example.run
    end
  end

  before(:each) do
    @app_cfg = CeedlingAppConfig.new( argv: ['test:all'] )
    @target = Installation.new( @root )
    @replaced = nil
    allow(Handoff).to receive(:replace_process) { |env, *command| @replaced = [env, command] }

    selector = double( 'installation_selector' )
    allow(selector).to receive(:select).and_return( @target )
    @launchinator = Launchinator.new( {:installation_selector => selector, :loginator => double( 'loginator' ).as_null_object} )
  end

  def launch
    return @launchinator.launch( env: {}, app_cfg: @app_cfg )
  end

  # A launcher that validates the built-in mixins, as from 1.1.0
  def write_launcher
    write( @target.bin_path, '' )
    write( File.join( @root, 'bin', 'mixins.rb' ), "BUILTIN_MIXIN_LOAD_PATHS = []\n" )
  end

  it 'hands off to an installation holding its launcher and built-in mixins, naming both installations' do
    write_launcher()
    FileUtils.mkdir_p( File.join( @root, Installation::BUILTIN_MIXINS_DIR ) )

    launch()

    env, command = @replaced
    expect(env).to eq( {Handoff::LAUNCHER_VAR => @app_cfg[:launcher_root_path], Handoff::TARGET_VAR => @target.root} )
    expect(command.drop( 1 )).to eq( [@target.bin_path, 'test:all'] )
  end

  it 'refuses an installation with no launcher' do
    expect { launch() }.to raise_error( CeedlingException, /no launcher at #{Regexp.escape( @target.bin_path )}/ )
    expect(@replaced).to be_nil
  end

  # GH #1365: `--local` vendoring left the built-in mixins out from 1.1.0 through 1.2.1
  it 'refuses a copy vendored without the built-in mixins its launcher validates' do
    write_launcher()

    expect { launch() }.to raise_error( CeedlingException, /cannot run on its own.*ceedling upgrade/m )
    expect(@replaced).to be_nil
  end
end
