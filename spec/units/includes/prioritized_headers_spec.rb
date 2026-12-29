# =========================================================================
#   Ceedling - Test-Centered Build System for C
#   ThrowTheSwitch.org
#   Copyright (c) 2010-26 Mike Karlesky, Mark VanderVoord, & Greg Williams
#   SPDX-License-Identifier: MIT
# =========================================================================

require 'spec_helper'
require 'fuzz'
require 'ceedling/constants'
require 'ceedling/exceptions'
require 'ceedling/filesystem/file_finder_helper'
require 'ceedling/includes/prioritized_headers'
require 'ceedling/paths/collection_index'
require 'ceedling/paths/path_list'

# The rank here is the spec's own, by first directory. IncludePathinator's rank by search
# path has its examples in include_pathinator_spec.rb.
describe PrioritizedHeaders do
  let(:ranked) { [] }

  # Headers ranked by the place of their first directory in `order`, the rest last. Every
  # list ranked is recorded.
  def prioritized(headers, order)
    index = CollectionIndex.new( PathList.new( headers ) )
    return described_class.new( index ) do |files|
      ranked << files
      files.sort_by.with_index { |file, position| [order.index( file.split( '/' ).first ) || order.length, position] }
    end
  end

  describe '#header_candidates' do
    it 'gives the headers a query names, by rank' do
      headers = prioritized( ['a/x.h', 'b/x.h', 'b/y.h', 'c/x.h'], %w[c b] )

      expect(headers.header_candidates( 'x.h' )).to eq( ['c/x.h', 'b/x.h', 'a/x.h'] )
      expect(headers.header_candidates( 'b/x.h' )).to eq( ['b/x.h'] )
      expect(headers.header_candidates( 'nope.h' )).to eq( [] )
    end

    it 'keeps the order of the collection within one rank' do
      expect(prioritized( ['b/z/x.h', 'a/x.h', 'b/a/x.h'], %w[b] ).header_candidates( 'x.h' )).to eq( ['b/z/x.h', 'b/a/x.h', 'a/x.h'] )
    end

    it 'ranks only the headers it matched' do
      prioritized( ['a/x.h', 'b/x.h', 'b/y.h'], %w[b] ).header_candidates( 'x.h' )

      expect(ranked).to eq( [['a/x.h', 'b/x.h']] )
    end
  end

  describe '#all' do
    it 'gives every header by rank, ranking them once' do
      headers = prioritized( ['a/x.h', 'b/y.h'], %w[b] )

      2.times { expect(headers.all).to eq( ['b/y.h', 'a/x.h'] ) }
      expect(ranked.length).to eq( 1 )
    end
  end

  # The error for a missing header names the first one found in another letter case
  describe 'as FileFinderHelper searches it' do
    let(:helper) { FileFinderHelper.new( { loginator: double( 'Loginator' ) } ) }

    it 'names the letter-case slip below the earliest search path' do
      headers = prioritized( ['a/Foo.h', 'b/FOO.h'], %w[b] )

      expect { helper.resolve_file_in_collection( 'foo.h', headers, :error ) }.to raise_error( CeedlingException, %r{found: 'b/FOO\.h'} )
    end
  end

  # Matching and then ranking must give what ranking and then matching does, for any headers
  # and any order of search.
  #
  # The inputs repeat. Set PRIORITIZED_HEADERS_FUZZ_SEED to try others, and
  # PRIORITIZED_HEADERS_FUZZ_RUNS for more of them.
  describe 'fuzzed headers' do
    let(:fuzz) { Fuzz.new( seed_var: 'PRIORITIZED_HEADERS_FUZZ_SEED', seed: 1050, runs_var: 'PRIORITIZED_HEADERS_FUZZ_RUNS', runs: 500 ) }

    it 'finds the headers a search of the whole ranked list finds, in its order' do
      random = fuzz.random
      dirs   = %w[qa qb qc qd]
      names  = %w[qx.h qy.h qz.h]

      fuzz.each_run do
        files   = Array.new( random.rand( 0..12 ) ) { [dirs, dirs, names].map { |parts| parts.sample( random: random ) }.join( '/' ) }.uniq
        order   = dirs.sample( random.rand( 0..4 ), random: random )
        headers = prioritized( files, order )
        whole   = order.flat_map { |dir| files.select { |file| file.start_with?( "#{dir}/" ) } }
        whole  += files - whole
        query   = [dirs.sample( random: random ), names.sample( random: random )].last( random.rand( 1..2 ) ).join( '/' )

        expect(headers.header_candidates( query )).to eq( whole.select { |file| file.end_with?( "/#{query}" ) } )
        expect(headers.all).to eq( whole )
      end
    end
  end
end
