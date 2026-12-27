# =========================================================================
#   Ceedling - Test-Centered Build System for C
#   ThrowTheSwitch.org
#   Copyright (c) 2010-26 Mike Karlesky, Mark VanderVoord, & Greg Williams
#   SPDX-License-Identifier: MIT
# =========================================================================

require 'spec_helper'
require 'ceedling/filesystem/file_finder_helper'
require 'ceedling/includes/header_search'
require 'ceedling/constants'
require 'ceedling/loginator'

FILE_LIST = ['some/dir/a.c', 'some/dir/a.h', \
             'another/place/b.c','another/place/b.h',\
             'here/src/c.cpp', 'here/inc/c.hpp',\
             'copy/SRC/c.cpp', 'copy/inc/c.hpp'].freeze

describe FileFinderHelper do
  before(:each) do
    # this will always be mocked
    @loginator = Loginator.new({:verbosinator => nil, :system_wrapper => nil})
    allow(@loginator).to receive(:log)

    @ff_helper = described_class.new({:loginator => @loginator})
  end
  
  
  describe '#find_file_in_collection' do
    it 'returns the full path of the matching file' do
      expect(@ff_helper.find_file_in_collection('a.c', FILE_LIST, :ignore)).to eq(FILE_LIST[0])
      expect(@ff_helper.find_file_in_collection('b.h', FILE_LIST, :ignore)).to eq(FILE_LIST[3])
    end

    it 'raises a CeedlingException naming every candidate when a bare basename is ambiguous' do
      expect { @ff_helper.find_file_in_collection('c.hpp', FILE_LIST, :ignore) }.to raise_error(CeedlingException) do |error|
        expect(error.message).to include('here/inc/c.hpp')
        expect(error.message).to include('copy/inc/c.hpp')
      end

      expect { @ff_helper.find_file_in_collection('c.cpp', FILE_LIST, :ignore) }.to raise_error(CeedlingException) do |error|
        expect(error.message).to include('here/src/c.cpp')
        expect(error.message).to include('copy/SRC/c.cpp')
      end
    end

    it 'resolves an ambiguous basename when the query supplies enough path to disambiguate' do
      expect(@ff_helper.find_file_in_collection('here/inc/c.hpp', FILE_LIST, :ignore)).to eq(FILE_LIST[5])
      expect(@ff_helper.find_file_in_collection('copy/inc/c.hpp', FILE_LIST, :ignore)).to eq(FILE_LIST[7])

      expect(@ff_helper.find_file_in_collection('src/c.cpp', FILE_LIST, :ignore)).to eq(FILE_LIST[4])
      expect(@ff_helper.find_file_in_collection('here/src/c.cpp', FILE_LIST, :ignore)).to eq(FILE_LIST[4])
      expect(@ff_helper.find_file_in_collection('SRC/c.cpp', FILE_LIST, :ignore)).to eq(FILE_LIST[6])
      expect(@ff_helper.find_file_in_collection('copy/SRC/c.cpp', FILE_LIST, :ignore)).to eq(FILE_LIST[6])
    end

    context 'file not found' do
      it 'returns nil' do
        expect(@ff_helper.find_file_in_collection('unknown/d.c', FILE_LIST, :ignore)).to be_nil
      end

      it 'outputs nothing if complain is ignore' do
        @ff_helper.find_file_in_collection('unknown/d.c', FILE_LIST, :ignore)
      end

      it 'outputs a complaint if complain is warn' do
        msg = 'Found no file `d.c` in search paths.'
        expect(@loginator).to receive(:log).with(msg, Verbosity::COMPLAIN)
        @ff_helper.find_file_in_collection('d.c', FILE_LIST, :warn)
      end

      it 'outputs and raises an error if  complain is error' do
        msg = 'Found no file `d.c` in search paths.'
        allow(@loginator).to receive(:log).with(msg, Verbosity::ERRORS) do
          expect{@ff_helper.find_file_in_collection('d.c', FILE_LIST, :warn)}.to raise_error
        end
      end
    end

    # A name matching a file only by letter case is usually a typo, so even a caller
    # tolerating a miss hears about it
    context 'file found only with different capitalization' do
      it 'raises, naming the file found, even when complain is ignore' do
        expect { @ff_helper.find_file_in_collection('A.c', FILE_LIST, :ignore) }
          .to raise_error( CeedlingException, /different capitalization was found: 'some\/dir\/a\.c'/ )
      end

      it 'names the first such file in list order when there are several' do
        expect { @ff_helper.find_file_in_collection('foo.c', ['a/Foo.c', 'b/FOO.c'], :ignore) }.to raise_error(CeedlingException) do |error|
          expect(error.message).to include('a/Foo.c')
          expect(error.message).to_not include('b/FOO.c')
        end
      end

      # A caller that can't know whether the reference is even live, such as a scan of
      # #includes that ignores #if, asks for silence
      it 'returns nil without a word when complain is silent' do
        expect(@loginator).to_not receive(:log)

        expect(@ff_helper.find_file_in_collection('A.c', FILE_LIST, :silent)).to be_nil
        expect(@ff_helper.resolve_file_in_collection('A.c', FILE_LIST, :silent)).to be_nil
      end
    end

    it 'returns nil without a word for a missing file when complain is silent' do
      expect(@loginator).to_not receive(:log)

      expect(@ff_helper.find_file_in_collection('unknown/d.c', FILE_LIST, :silent)).to be_nil
    end

  end

  describe '#resolve_file_in_collection' do
    it 'returns the full path of the matching file, exactly as find_file_in_collection does' do
      expect(@ff_helper.resolve_file_in_collection('a.c', FILE_LIST, :ignore)).to eq(FILE_LIST[0])
      expect(@ff_helper.resolve_file_in_collection('b.h', FILE_LIST, :ignore)).to eq(FILE_LIST[3])
    end

    it 'never raises on an ambiguous bare basename -- resolves to the first candidate in collection order' do
      expect(@ff_helper.resolve_file_in_collection('c.hpp', FILE_LIST, :ignore)).to eq(FILE_LIST[5])
      expect(@ff_helper.resolve_file_in_collection('c.cpp', FILE_LIST, :ignore)).to eq(FILE_LIST[4])
    end

    it 'logs an ℹ️ NOTICE naming the chosen file and every candidate passed over, only when genuinely ambiguous' do
      expect(@loginator).to receive(:log) do |msg, verbosity, label|
        expect(msg).to include(FILE_LIST[4])
        expect(msg).to include(FILE_LIST[6])
        expect(verbosity).to eq(Verbosity::COMPLAIN)
        expect(label).to eq(LogLabels::NOTICE)
      end

      @ff_helper.resolve_file_in_collection('c.cpp', FILE_LIST, :ignore)
    end

    # Every test that names an ambiguous file looks it up, and each lookup makes the same choice
    it 'logs a given choice once, however many lookups make it' do
      expect(@loginator).to receive(:log).once

      3.times { @ff_helper.resolve_file_in_collection('c.cpp', FILE_LIST, :ignore) }
    end

    it 'logs each different choice' do
      expect(@loginator).to receive(:log).twice

      2.times do
        @ff_helper.resolve_file_in_collection('c.cpp', FILE_LIST, :ignore)
        @ff_helper.resolve_file_in_collection('c.hpp', FILE_LIST, :ignore)
      end
    end

    it 'logs nothing when a bare basename resolves uniquely' do
      expect(@loginator).to_not receive(:log)
      @ff_helper.resolve_file_in_collection('a.c', FILE_LIST, :ignore)
    end

    it 'still resolves an ambiguous basename when the query supplies enough path to disambiguate, logging nothing' do
      expect(@loginator).to_not receive(:log)
      expect(@ff_helper.resolve_file_in_collection('here/inc/c.hpp', FILE_LIST, :ignore)).to eq(FILE_LIST[5])
      expect(@ff_helper.resolve_file_in_collection('copy/inc/c.hpp', FILE_LIST, :ignore)).to eq(FILE_LIST[7])
    end

    context 'file not found' do
      it 'returns nil, exactly as find_file_in_collection does' do
        expect(@ff_helper.resolve_file_in_collection('unknown/d.c', FILE_LIST, :ignore)).to be_nil
      end

      it 'outputs a complaint if complain is warn' do
        msg = 'Found no file `d.c` in search paths.'
        expect(@loginator).to receive(:log).with(msg, Verbosity::COMPLAIN)
        @ff_helper.resolve_file_in_collection('d.c', FILE_LIST, :warn)
      end

      it 'outputs and raises an error if complain is error' do
        msg = 'Found no file `d.c` in search paths.'
        allow(@loginator).to receive(:log).with(msg, Verbosity::ERRORS) do
          expect{@ff_helper.resolve_file_in_collection('d.c', FILE_LIST, :error)}.to raise_error
        end
      end
    end
  end
  # A HeaderSearch finds a header as the compiler does
  describe '#resolve_file_in_collection with a HeaderSearch' do
    def search(paths, tree, refusals: {})
      return HeaderSearch.new( paths, ->(dir) { tree.select { |header| File.dirname( header ) == dir } }, refusals: refusals )
    end

    it 'resolves to the first search path joining to the header' do
      headers = search( ['src'], ['src/drivers/foo.h'] )

      expect(@ff_helper.resolve_file_in_collection('drivers/foo.h', headers, :error)).to eq('src/drivers/foo.h')
    end

    it 'logs the NOTICE once, naming the header the compiler finds later' do
      headers = search( ['a', 'b'], ['a/drivers/foo.h', 'b/drivers/foo.h'] )
      expect(@loginator).to receive(:log).once.with(
        "This build may use the wrong file for 'drivers/foo.h'. Ceedling chose 'a/drivers/foo.h', the first match in the order of the search paths.\n\n" \
        "ANOTHER FILE THAT MATCHES: 'b/drivers/foo.h'\n\n" \
        "To choose another, give more of its path where you name it, as in an #include, TEST_SOURCE_FILE() or a Partials macro that ends in _AT().\n",
        Verbosity::COMPLAIN, LogLabels::NOTICE
      )

      2.times { @ff_helper.resolve_file_in_collection('drivers/foo.h', headers, :error) }
    end

    it 'lists every other file that matches' do
      headers = search( ['a', 'b', 'c'], ['a/foo.h', 'b/foo.h', 'c/foo.h'] )
      expect(@loginator).to receive(:log).with(
        a_string_including( "\n\nOTHER FILES THAT MATCH:\n• 'b/foo.h'\n• 'c/foo.h'\n\n" ), Verbosity::COMPLAIN, LogLabels::NOTICE
      )

      @ff_helper.resolve_file_in_collection('foo.h', headers, :error)
    end

    it 'raises the same message for a header no search path reaches' do
      headers = search( ['src'], ['src/foo.h'] )

      expect { @ff_helper.resolve_file_in_collection('drivers/foo.h', headers, :error) }
        .to raise_error(CeedlingException, 'Found no file `drivers/foo.h` in search paths.')
    end

    it 'names a header in another letter case among those the search looked at' do
      headers = search( ['src'], ['src/drivers/Foo.h'] )

      expect { @ff_helper.resolve_file_in_collection('drivers/foo.h', headers, :error) }
        .to raise_error(CeedlingException, /different capitalization was found: 'src\/drivers\/Foo.h'/)
    end

    it 'gives nil without a word when told to be silent' do
      expect(@loginator).to_not receive(:log)

      expect(@ff_helper.resolve_file_in_collection('drivers/foo.h', search( ['src'], [] ), :silent)).to be_nil
    end

    # The search looks at the header the query names as a path, which no search path reaches
    it 'gives no letter case hint for a header spelled in the very same case' do
      headers = search( ['src'], ['other/foo.h'] )

      expect { @ff_helper.resolve_file_in_collection('other/foo.h', headers, :error) }
        .to raise_error(CeedlingException, 'Found no file `other/foo.h` in search paths.')
      expect(@ff_helper.resolve_file_in_collection('other/foo.h', headers, :ignore)).to be_nil
    end

    context 'for a header stage 2 refused a search path' do
      let(:headers) { search( ['inc'], ['inc/Socket.h'], refusals: { 'socket.h' => 'Reference the parent folder.' } ) }

      it 'raises with the refusal, which explains more than a letter case hint' do
        expect { @ff_helper.resolve_file_in_collection('socket.h', headers, :error) }
          .to raise_error(CeedlingException, 'Found no file `socket.h` in search paths. Reference the parent folder.')
      end

      it 'warns with the refusal when told to warn' do
        expect(@loginator).to receive(:log).with( 'Found no file `socket.h` in search paths. Reference the parent folder.', Verbosity::COMPLAIN )

        expect(@ff_helper.resolve_file_in_collection('socket.h', headers, :warn)).to be_nil
      end

      it 'gives nil without a word when told to be silent' do
        expect(@loginator).to_not receive(:log)

        expect(@ff_helper.resolve_file_in_collection('socket.h', headers, :silent)).to be_nil
      end

      it 'raises without it for another header' do
        expect { @ff_helper.resolve_file_in_collection('other.h', headers, :error) }
          .to raise_error(CeedlingException, 'Found no file `other.h` in search paths.')
      end
    end
  end

  # A module generator path hint is matched to the configured path it resembles most
  describe '#find_best_path_in_collection' do
    PATHS = ['src', 'src/lab', 'src/lab/x', 'test/lab'].freeze

    it 'gives a path the collection holds itself' do
      expect(@ff_helper.find_best_path_in_collection( 'src/lab/x', PATHS, :error, 'module' )).to eq( 'src/lab/x' )
    end

    it 'prefers the first path ending as the hint does over one merely holding its segments' do
      expect(@ff_helper.find_best_path_in_collection( 'lab', PATHS, :error, 'module' )).to eq( 'src/lab' )
      expect(@ff_helper.find_best_path_in_collection( 'test/lab', ['src/lab', 'test/lab/x', 'test/lab'], :error, 'module' )).to eq( 'test/lab' )
    end

    it 'raises for a hint matching nothing when told to' do
      expect { @ff_helper.find_best_path_in_collection( 'nowhere', PATHS, :error, 'module' ) }
        .to raise_error( CeedlingException, 'Found no path `nowhere` in module search paths.' )
    end

    it 'warns of a hint matching nothing, or keeps quiet, and gives the first path' do
      expect(@ff_helper.find_best_path_in_collection( 'nowhere', PATHS, :warn, 'module' )).to eq( 'src' )
      expect(@loginator).to have_received(:log).with( 'Found no path `nowhere` in module search paths.', Verbosity::COMPLAIN )

      expect(@ff_helper.find_best_path_in_collection( 'nowhere', PATHS, :ignore, 'module' )).to eq( 'src' )
    end

    it 'raises without a collection' do
      expect { @ff_helper.find_best_path_in_collection( 'lab', nil, :error, 'module' ) }.to raise_error( /No path list provided for module search/ )
    end
  end
end
