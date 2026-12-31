# =========================================================================
#   Ceedling - Test-Centered Build System for C
#   ThrowTheSwitch.org
#   Copyright (c) 2010-26 Mike Karlesky, Mark VanderVoord, & Greg Williams
#   SPDX-License-Identifier: MIT
# =========================================================================

require 'spec_helper'
require 'ceedling/filesystem/file_system_wrapper'
require 'ceedling/filesystem/working_dir'

# The directory change itself is in spec/integration/filesystem/file_system_wrapper_spec.rb
describe FileSystemWrapper do
  it 'changes directory through WorkingDir.chdir, giving it the block' do
    allow(WorkingDir).to receive(:chdir) { |path, &block| block.call( path ) }

    expect(described_class.new.cd( 'dep' ) { |path| "inside #{path}" }).to eq( 'inside dep' )
    expect(WorkingDir).to have_received(:chdir).with( 'dep' )
  end
end
