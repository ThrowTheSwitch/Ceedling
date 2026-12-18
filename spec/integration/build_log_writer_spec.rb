# =========================================================================
#   Ceedling - Test-Centered Build System for C
#   ThrowTheSwitch.org
#   Copyright (c) 2010-26 Mike Karlesky, Mark VanderVoord, & Greg Williams
#   SPDX-License-Identifier: MIT
# =========================================================================

require 'spec_helper'
require 'tmpdir'
require 'ceedling/build_log_writer'
require 'ceedling/filesystem/file_wrapper'

# BuildLogWriter with a real FileWrapper: what build threads sharing one writer leave in a
# log on disk. Its unit spec holds the calls it makes.
describe 'BuildLogWriter (integration)' do
  it 'keeps every entry when build threads write one log at once' do
    Dir.mktmpdir do |dir|
      loginator = double( 'loginator', log: nil )
      real      = BuildLogWriter.new( file_wrapper: FileWrapper.new( loginator: loginator, verbosinator: double( 'verbosinator', should_output?: false ) ) )
      log       = File.join( dir, 'test', 'unit', 'test_foo.log' )

      threads = Array.new( 8 ) { |index| Thread.new { real.write( log, "entry #{index}\n" ) } }
      threads.each( &:join )

      expect( File.readlines( log ).map( &:chomp ) ).to match_array( Array.new( 8 ) { |index| "entry #{index}" } )
    end
  end
end
