# =========================================================================
#   Ceedling - Test-Centered Build System for C
#   ThrowTheSwitch.org
#   Copyright (c) 2010-26 Mike Karlesky, Mark VanderVoord, & Greg Williams
#   SPDX-License-Identifier: MIT
# =========================================================================

require 'spec_helper'
require 'fuzz'
require 'rake'
require 'ceedling/paths/collection_indexes'

describe CollectionIndexes do
  let(:indexes) { described_class.new }

  describe '#of' do
    it 'indexes an Array or a Rake FileList' do
      files = Rake::FileList.new
      files << 'src/a.c' << 'src/b.c'

      expect(indexes.of( files ).files.to_a).to eq( ['src/a.c', 'src/b.c'] )
      expect(indexes.of( ['src/c.c'] ).files.to_a).to eq( ['src/c.c'] )
    end

    it 'gives the same index while a collection stays as it was' do
      files = ['src/a.c', 'src/b.c']
      first = indexes.of( files )

      3.times { expect(indexes.of( files )).to equal( first ) }
    end

    # Each edit is one that Ceedling or a plugin could make between two lookups
    {
      'an append'                 => ->(files) { files << 'src/z.c' },
      'a removal'                 => ->(files) { files.pop },
      'a reorder'                 => ->(files) { files.reverse! },
      'an edit that keeps a size' => ->(files) { files[0] = 'src/z.c' }
    }.each do |edit, change|
      it "indexes a collection again after #{edit}, leaving the earlier index alone" do
        files  = ['src/a.c', 'src/b.c']
        before = indexes.of( files )
        change.call( files )

        expect(indexes.of( files ).files.to_a).to eq( files )
        expect(indexes.of( files )).to equal( indexes.of( files ) )
        expect(before.files.to_a).to eq( ['src/a.c', 'src/b.c'] )
      end
    end

    it 'indexes the collection that replaces another' do
      indexes.of( ['src/a.c'] )

      expect(indexes.of( ['src/a.c', 'src/b.c'] ).files.to_a).to eq( ['src/a.c', 'src/b.c'] )
    end

    it 'keeps an index each for two collections holding equal files' do
      one, two = ['src/a.c'], ['src/a.c']
      first    = indexes.of( one )

      expect(indexes.of( two )).to_not equal( first )
      expect(indexes.of( one )).to equal( first )
    end
  end

  describe '#of on several threads' do
    # A thread reads the indexes with no lock, so the Hash it reads must never change
    it 'puts a new frozen Hash of indexes in place of the last' do
      indexes.of( ['src/a.c'] )
      before = indexes.instance_variable_get( :@entries )
      indexes.of( ['src/b.c'] )

      expect(before).to be_frozen
      expect(before.size).to eq( 1 )
      expect(indexes.instance_variable_get( :@entries )).to be_frozen
    end

    # Holds each build open until the other threads have had their chance to begin one
    it 'builds one index for threads that ask at once' do
      built = 0
      allow(CollectionIndex).to receive(:new).and_wrap_original do |original, list|
        built += 1
        sleep( 0.02 )
        original.call( list )
      end

      files = ['src/a.c']
      gate  = Queue.new
      found = Array.new( 8 ) { Thread.new { gate.pop && indexes.of( files ) } }
      8.times { gate << true }

      expect(found.map( &:value ).uniq( &:object_id ).length).to eq( 1 )
      expect(built).to eq( 1 )
    end

    it 'gives an index it has while another is being built' do
      ready    = ['src/a.c']
      expected = indexes.of( ready )
      answer   = nil
      allow(CollectionIndex).to receive(:new).and_wrap_original do |original, list|
        # Asked from inside the build. A lookup that waits for it never answers.
        answer = Thread.new { indexes.of( ready ) }.join( 2 )&.value
        original.call( list )
      end

      indexes.of( ['src/b.c'] )

      expect(answer).to equal( expected )
    end
  end

  # Random edits to a few collections, in place and by replacement, with lookups between
  # them. The reference reads the collection itself each time.
  #
  # The inputs repeat. Set COLLECTION_INDEXES_FUZZ_SEED to try others, and
  # COLLECTION_INDEXES_FUZZ_RUNS for more of them, each of 10 lookups.
  describe 'fuzzed edits' do
    let(:fuzz)   { Fuzz.new( seed_var: 'COLLECTION_INDEXES_FUZZ_SEED', seed: 1050, runs_var: 'COLLECTION_INDEXES_FUZZ_RUNS', runs: 300 ) }
    let(:random) { fuzz.random }

    def draw
      return "#{%w[qa qb qc].sample( random: random )}/#{%w[qx.c qy.c qz.c].sample( random: random )}"
    end

    def edit(files)
      case random.rand( 7 )
      when 0 then files << draw
      when 1 then files.unshift( draw )
      when 2 then files.pop
      when 3 then files.reverse!
      when 4 then files[0] = draw
      when 5 then return files.dup << draw
      end

      return files
    end

    it 'answers every lookup from the collection as it stands' do
      fuzz.each_run do
        indexes     = described_class.new
        collections = Array.new( 2 ) { Array.new( random.rand( 0..6 ) ) { draw } }

        10.times do
          which = random.rand( collections.length )
          files = collections[which] = edit( collections[which] )
          name  = %w[qx.c qy.c qz.c].sample( random: random )

          expect(indexes.of( files ).trailing( name )).to eq( files.uniq.select { |file| file.end_with?( "/#{name}" ) } )
        end
      end
    end
  end
end
