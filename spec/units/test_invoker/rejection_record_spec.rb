# =========================================================================
#   Ceedling - Test-Centered Build System for C
#   ThrowTheSwitch.org
#   Copyright (c) 2010-26 Mike Karlesky, Mark VanderVoord, & Greg Williams
#   SPDX-License-Identifier: MIT
# =========================================================================

require 'spec_helper'
require 'ceedling/test_invoker/rejection_record'

describe RejectionRecord do
  let(:files)  { {} }
  let(:dirs)   { %w[src lib] }
  let(:record) { described_class.new( 'a.d.rejection', @disk ) { dirs } }
  let(:missed) { "src/a.h:3:10: fatal error: net.h: No such file or directory\n" }

  before(:each) do
    @disk = double( 'FileWrapper' )
    allow(@disk).to receive(:exist?) { |path| files.key?( path ) }
    allow(@disk).to receive(:read) { |path| files.fetch( path ) }
    allow(@disk).to receive(:write) { |path, text| files[path] = text }
    allow(@disk).to receive(:rm_f) { |path| files.delete( path ) }
  end

  describe '#repeated?' do
    it 'is true for the words of the last time alone' do
      expect( [missed, missed, 'no route', missed].map { |output| record.repeated?( [output] ) } ).to eq( [false, true, false, false] )
    end

    # The next build could reach the server, so each is a reason of its own to try again
    it 'weighs all the compiler said, past a warning and the source line that it echoes' do
      warned = "src/w.h:1:1: warning: w\n    1 | int w;\n      | ^\n%s"
      expect( ['timed out', 'no route', 'no route'].map { |words| record.repeated?( [format( warned, words )] ) } ).to eq( [false, false, true] )
    end

    it 'takes each word that holds a digit for any other' do
      expect( ['server[12] at /tmp/cc4Xa.o failed', 'server[345] at /tmp/ccB7q.o failed'].map { |output| record.repeated?( [output] ) } ).to eq( [false, true] )
    end

    it 'reads words in any encoding' do
      expect( Array.new( 2 ) { record.repeated?( ["\xB0C failed"] ) } ).to eq( [false, true] )
    end

    it 'takes a number that stands alone for any other, and no output for the same as none' do
      expect( ['job 1 failed', 'job 2 failed', nil, nil].map { |output| record.repeated?( [output] ) } ).to eq( [false, true, false, true] )
    end

    # The directories come from reading a whole .d file
    it 'never asks where to look for a failure that misses no file' do
      incurious = described_class.new( 'a.d.rejection', @disk ) { raise 'asked' }
      expect( Array.new( 2 ) { incurious.repeated?( ['no route'] ) } ).to eq( [false, true] )
    end

    it 'is false once the missing header is somewhere else' do
      record.repeated?( [missed] )
      files['lib/net.h'] = ''
      expect( record.repeated?( [missed] ) ).to be false
    end
  end

  describe '#outdated?' do
    it 'is false with nothing on record, and never asks where to look' do
      expect( described_class.new( 'a.d.rejection', @disk ) { raise 'asked' }.outdated? ).to be false
    end

    it 'is true once the missing header comes or goes, in any of the directories' do
      record.repeated?( [missed] )
      expect( record.outdated? ).to be false
      files['lib/net.h'] = ''
      expect( record.outdated? ).to be true

      record.repeated?( [missed] )
      expect( record.outdated? ).to be false
      files.delete( 'lib/net.h' )
      expect( record.outdated? ).to be true
    end

    # `inc/a.h` can be one that no .d file lists, as after a failure
    it 'looks beside the file that asked, for a file of any extension' do
      record.repeated?( ["inc/a.h:3:10: fatal error: net.inc: No such file or directory\n"] )
      files['inc/net.inc'] = ''
      expect( record.outdated? ).to be true
    end

    it 'does not depend on the order of the directories' do
      files.merge!( 'src/net.h' => '', 'lib/net.h' => '' )
      record.repeated?( [missed] )
      dirs.reverse!
      expect( record.outdated? ).to be false
    end

    # A .d file can list files in another order, or in further directories, with nothing missing found
    it 'weighs where the missing header is, whatever list of directories leads there' do
      dirs.replace( %w[lib inc] )
      files.merge!( 'lib/net.h' => '', 'inc/net.h' => '' )
      record.repeated?( [missed] )
      dirs.replace( %w[inc far lib inc] )
      expect( record.outdated? ).to be false
    end

    # Each step back can miss a file of its own
    it 'is true once any of the missing files comes, in a path that holds blanks too' do
      record.repeated?( [missed, "my src/b.h:1:10: fatal error: my net.h: No such file or directory\ncompilation terminated.\n"] )
      expect( record.outdated? ).to be false
      files['my src/my net.h'] = ''
      expect( record.outdated? ).to be true
    end

    it 'is false after a failure that misses no file' do
      record.repeated?( ['no route'] )
      expect( record.outdated? ).to be false
    end
  end

  it 'is gone once removed' do
    record.repeated?( [missed] )
    record.remove
    expect( files ).to be_empty
  end
end
