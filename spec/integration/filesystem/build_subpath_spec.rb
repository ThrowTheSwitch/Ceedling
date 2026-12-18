# =========================================================================
#   Ceedling - Test-Centered Build System for C
#   ThrowTheSwitch.org
#   Copyright (c) 2010-26 Mike Karlesky, Mark VanderVoord, & Greg Williams
#   SPDX-License-Identifier: MIT
# =========================================================================

require 'spec_helper'
require 'ceedling/filesystem/build_subpath'

# BuildSubpath places a file of the running Ceedling below `_ceedling_`. Its unit spec reads
# INSTALLATION_ROOT as given; this holds it to the installation on disk.
describe 'BuildSubpath (integration)' do
  it 'names the running installation, which holds what Ceedling ships' do
    expect(File.file?( File.join( BuildSubpath::INSTALLATION_ROOT, 'lib', 'ceedling', 'filesystem', 'build_subpath.rb' ) )).to be( true )
    BuildSubpath::INSTALLED_DIRS.each { |dir| expect(File.directory?( dir )).to be( true ), dir }
  end
end
