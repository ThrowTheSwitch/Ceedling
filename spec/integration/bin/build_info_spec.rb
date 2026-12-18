# =========================================================================
#   Ceedling - Test-Centered Build System for C
#   ThrowTheSwitch.org
#   Copyright (c) 2010-26 Mike Karlesky, Mark VanderVoord, & Greg Williams
#   SPDX-License-Identifier: MIT
# =========================================================================

# BuildInfo's unit spec stands in for the record's file. These read real bytes from disk.

require 'spec_helper'
require 'file_tree_helper'
require 'yaml'
require 'build_info'

describe 'BuildInfo reading a record on disk (integration)' do
  include FileTreeHelper

  around(:each) do |example|
    with_tree_root do |root|
      @root = root
      example.run
    end
  end

  def product(name, version, summary)
    return {
      'name' => name, 'version' => version, 'repository' => '', 'ref' => '', 'commit' => '',
      'license' => { 'id' => '', 'summary' => summary },
      'supported' => { 'ruby' => [], 'platforms' => [] }, 'plugins' => []
    }
  end

  it 'reads text that is not ASCII as UTF-8' do
    content = { 'format_revision' => '1', 'products' => [product( 'Outer', '2.0.0', 'Licence © Société' ), product( 'Ceedling', '1.2.4', 'MIT License' )] }
    write( File.join( @root, BuildInfo::FILENAME ), YAML.dump( content ).encode( 'UTF-8' ) )

    expect( BuildInfo.find( @root ).product_licenses.first ).to eq( ['Outer', 'Licence © Société'] )
  end
end
