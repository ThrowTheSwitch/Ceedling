# =========================================================================
#   Ceedling - Test-Centered Build System for C
#   ThrowTheSwitch.org
#   Copyright (c) 2010-26 Mike Karlesky, Mark VanderVoord, & Greg Williams
#   SPDX-License-Identifier: MIT
# =========================================================================

require 'spec_helper'
require 'ceedling/filesystem/path_spellings'

# The key is the case rule comparisons of paths share. The functions that read the disk are
# covered through collection, in spec/integration/filesystem/file_path_collection_utils_spec.rb.
describe PathSpellings do
  describe '.key' do
    it 'keeps letter case where file names that differ in it are different files' do
      stub_const( 'ProjectPaths::WINDOWS', false )

      expect(PathSpellings.key( 'C:/Proj/Src/A.h' )).to eq( 'C:/Proj/Src/A.h' )
    end

    it 'folds letter case on Windows and leaves separators alone' do
      stub_const( 'ProjectPaths::WINDOWS', true )

      expect(PathSpellings.key( 'C:/Proj\\Src/A.h' )).to eq( 'c:/proj\\src/a.h' )
    end
  end
end
