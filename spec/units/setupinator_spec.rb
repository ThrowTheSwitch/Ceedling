# =========================================================================
#   Ceedling - Test-Centered Build System for C
#   ThrowTheSwitch.org
#   Copyright (c) 2010-26 Mike Karlesky, Mark VanderVoord, & Greg Williams
#   SPDX-License-Identifier: MIT
# =========================================================================

require 'spec_helper'
require 'ceedling/setupinator'
require 'ceedling/constants'

describe Setupinator do
  # FileWrapper is built before any configuration exists, so setup hands it the Windows
  # path limit, and the prober that decides it, once the configuration is built
  describe 'Windows path limit' do
    it 'gives FileWrapper the configured mode and the prober once the configuration is built' do
      configurator = double( 'configurator', project_win_path_limit: :auto, build: nil )
      file_wrapper = double( 'file_wrapper' )
      objects      = Setupinator::COLLABORATORS.to_h { |name| [name, double( name.to_s )] }
      objects      = objects.merge( configurator: configurator, file_wrapper: file_wrapper,
                                    file_path_utils: double( 'file_path_utils', publish_build_roots: [], build_roots: [] ) )

      setupinator = described_class.new
      setupinator.ceedling = objects

      expect(configurator).to receive(:build).ordered
      expect(file_wrapper).to receive(:configure_win_path_limit).with( mode: :auto, prober: objects[:win_path_prober] ).ordered

      setupinator.send( :build_configuration, { ceedling_lib_path: 'lib', logging_path: 'logs' } )
    end
  end

  # A build path below a long configured root carries the root's marker instead
  describe 'shortened roots' do
    let(:configurator)    { double( 'configurator', project_win_path_limit: :classic, build: nil ) }
    let(:roots)           { [['../sdk/include', '_include_3F2A91C0']] }
    let(:file_path_utils) { double( 'file_path_utils', build_roots: double( 'table', entries: roots ), publish_build_roots: roots ) }
    let(:loginator)       { double( 'loginator', log: nil ) }

    # Setup's step that builds the configuration, for a command that does or doesn't build
    def build_configuration(build_tasks:)
      objects     = Setupinator::COLLABORATORS.to_h { |name| [name, double( name.to_s ).as_null_object] }
      setupinator = described_class.new
      setupinator.ceedling = objects.merge( configurator: configurator, file_path_utils: file_path_utils, loginator: loginator )

      setupinator.send( :build_configuration, { ceedling_lib_path: 'lib', logging_path: 'logs', build_tasks?: build_tasks } )
    end

    it 'publishes the roots table once the configuration is built, and logs each marker at DEBUG' do
      expect(configurator).to receive(:build).ordered
      expect(file_path_utils).to receive(:publish_build_roots).ordered.and_return( roots )
      expect(loginator).to receive(:log).with( '_include_3F2A91C0 ➡️ ../sdk/include', Verbosity::DEBUG )

      build_configuration( build_tasks: true )
    end

    # A tool may list files or read the configuration while a build runs
    it 'writes nothing to the build root for a command that builds nothing, and still logs each marker', pending: 'publishes for every command' do
      expect(file_path_utils).to_not receive(:publish_build_roots)
      expect(loginator).to receive(:log).with( '_include_3F2A91C0 ➡️ ../sdk/include', Verbosity::DEBUG )

      build_configuration( build_tasks: false )
    end
  end
end
