# =========================================================================
#   Ceedling - Test-Centered Build System for C
#   ThrowTheSwitch.org
#   Copyright (c) 2010-26 Mike Karlesky, Mark VanderVoord, & Greg Williams
#   SPDX-License-Identifier: MIT
# =========================================================================

# Installation on a real disk. Its unit spec stands in for the disk with stubs of File;
# this holds that a symlink really resolves.

require 'spec_helper'
require 'tmpdir'
require 'fileutils'
require 'ceedling/installation'

describe 'Installation (integration)' do
  describe '#==' do
    it 'treats a symlinked path and a trailing slash as the same installation' do
      Dir.mktmpdir do |dir|
        real = File.join( dir, 'real' )
        link = File.join( dir, 'link' )
        FileUtils.mkdir_p( real )
        File.symlink( real, link )

        expect(Installation.new( link )).to eq( Installation.new( real + '/' ) )
      end
    end
  end
end
