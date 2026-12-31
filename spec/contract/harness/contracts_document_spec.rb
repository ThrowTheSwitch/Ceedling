# =========================================================================
#   Ceedling - Test-Centered Build System for C
#   ThrowTheSwitch.org
#   Copyright (c) 2010-26 Mike Karlesky, Mark VanderVoord, & Greg Williams
#   SPDX-License-Identifier: MIT
# =========================================================================

require 'spec_helper'
require 'fuzz'
require 'contract/loader'
require 'contract/document'

# lib/ceedling/CONTRACTS.md states what each row promises. These examples keep it
# complete: the shipped document against the shipped rows, then each check on a small
# document with one fault.
describe Contract::Document do

  # A row with nothing the document check reads but its ID and its target
  def row(id, target: nil)
    return Contract::Row.new( id: id, target: target )
  end

  def problems(text, *rows)
    return described_class.problems( text, rows )
  end

  let( :target ) { { 'none' => [{ 'outcome' => { 'status' => 'pass' } }] } }

  describe 'the shipped document' do
    it 'states each row once, in its own section, and marks each unmet target' do
      text  = File.read( described_class::PATH, encoding: 'UTF-8' )
      found = described_class.problems( text, Contract::Loader.all )

      expect( found ).to be_empty, "lib/ceedling/CONTRACTS.md disagrees with spec/contract/rows/:\n  #{found.join( "\n  " )}"
    end

    it 'has one section for each area' do
      text = File.read( described_class::PATH, encoding: 'UTF-8' )

      expect( described_class.sections( text ).map( &:first ).compact ).to match_array( Contract::Loader::AREAS )
    end
  end

  describe '.sections' do
    it 'pairs each area code with its lines, and nil with the lines of any other section' do
      text = "# Title\n## `RES`: Include resolution\n### Theme\nrule\n## Other\nlast\n"

      expect( described_class.sections( text ) ).to eq( [
        [nil, ["# Title\n"]],
        ['RES', ["## `RES`: Include resolution\n", "### Theme\n", "rule\n"]],
        [nil, ["## Other\n", "last\n"]]
      ] )
    end
  end

  describe '.problems' do
    let( :text ) do
      <<~TEXT
        # Contracts

        ## `RES`: Include resolution

        ### Theme

        - Ceedling keeps a rule. `RES-001`, `RES-002`
        - Ceedling does one thing. The target is another. `RES-003` **(target)**

        ## `ISO`: Header isolation

        - Ceedling keeps a rule. `ISO-001`
      TEXT
    end

    let( :rows ) { [row( 'RES-001' ), row( 'RES-002' ), row( 'RES-003', target: target ), row( 'ISO-001' )] }

    it 'finds none when the document and the rows agree' do
      expect( problems( text, *rows ) ).to eq( [] )
    end

    it 'names a row the document leaves out' do
      expect( problems( text, *rows, row( 'ISO-002' ) ) ).to eq( ['ISO-002 is a row the document does not state'] )
    end

    # A range names only its ends, so each row is written out
    it 'names the rows inside a range' do
      ranged = text.sub( '`RES-001`, `RES-002`', '`RES-001` to `RES-004`' )

      expect( problems( ranged, *rows, row( 'RES-004' ) ) ).to eq( ['RES-002 is a row the document does not state'] )
    end

    it 'names a row stated twice, in one section or in two' do
      expect( problems( "#{text}- Again. `ISO-001`\n", *rows ) ).to eq( ['ISO-001 is stated 2 times'] )
      expect( problems( text.sub( '# Contracts', '# Contracts such as ISO-001' ), *rows ) ).to include( 'ISO-001 is stated 2 times' )
    end

    it 'names an ID that has no row' do
      expect( problems( text, *rows.reject { |each| each.id == 'RES-002' } ) ).to eq( ['RES-002 has no row'] )
    end

    # A mistyped area code is an ID without a row, whatever its letters
    it 'names an ID whose area code is no area' do
      expect( problems( "#{text}- Mistyped. `IOS-002`\n", *rows ) ).to include( 'IOS-002 has no row' )
    end

    it "names a row stated in another area's section" do
      moved = text.sub( ', `RES-002`', '' ) + "- Moved. `RES-002`\n"

      expect( problems( moved, *rows ) ).to eq( ["RES-002 is stated in ISO's section"] )
    end

    it 'names a row stated outside every area' do
      moved = text.sub( ', `RES-002`', '' ).sub( '# Contracts', "# Contracts\n\nSee `RES-002`." )

      expect( problems( moved, *rows ) ).to eq( ["RES-002 is stated in no area's section"] )
    end

    it 'names a row whose target is not marked' do
      expect( problems( text.sub( ' **(target)**', '' ), *rows ) ).to eq( ['RES-003 has a target, which the document does not mark'] )
    end

    # The mark belongs to the ID before it, and to no other ID of its statement
    it 'reads a mark for the one row it follows' do
      expect( problems( text.sub( '`RES-001`, ', '`RES-001`, `RES-004`, ' ).sub( '`RES-002`', '`RES-002` **(target)**' ), *rows, row( 'RES-004', target: target ) ) )
        .to contain_exactly( 'RES-004 has a target, which the document does not mark', 'RES-002 is marked, but has no target' )
    end

    it 'names a marked row that has no target' do
      expect( problems( text, row( 'RES-001' ), row( 'RES-002' ), row( 'RES-003' ), row( 'ISO-001' ) ) ).to eq( ['RES-003 is marked, but has no target'] )
    end

    it 'names each problem of each row' do
      faulty = text.sub( '`RES-001`, `RES-002`', '`RES-002`' ).sub( ' **(target)**', '' )

      expect( problems( faulty, *rows ) ).to contain_exactly(
        'RES-001 is a row the document does not state', 'RES-003 has a target, which the document does not mark'
      )
    end
  end

  # Random rows laid out in a faultless document, then given random faults. The faults
  # themselves say what the check must report, so nothing here reads the document back.
  describe 'fuzz' do
    let( :fuzz )   { Fuzz.new( seed_var: 'CONTRACTS_DOCUMENT_FUZZ_SEED', seed: 1476, runs_var: 'CONTRACTS_DOCUMENT_FUZZ_RUNS', runs: 300 ) }
    let( :random ) { fuzz.random }

    # The expected problem for one row, and what the document says of it: a list of the
    # section and mark of each mention
    def faulted(id, area, other, targeted, fault)
      return case fault
             when :missing    then [["#{id} is a row the document does not state"], []]
             when :twice      then [["#{id} is stated 2 times"], [[area, targeted], [area, targeted]]]
             when :elsewhere  then [["#{id} is stated in #{other}'s section"], [[other, targeted]]]
             when :mark       then [[targeted ? "#{id} has a target, which the document does not mark" : "#{id} is marked, but has no target"], [[area, !targeted]]]
             when :no_row     then [["#{id} has no row"], [[area, false]]]
             else [[], [[area, targeted]]]
             end
    end

    it 'reports exactly the faults a document holds' do
      fuzz.each_run do
        areas    = Contract::Loader::AREAS.sample( random.rand( 2..4 ), random: random )
        expected = []
        mentions = areas.to_h { |area| [area, []] }
        rows     = []

        areas.each do |area|
          (1..random.rand( 0..6 )).each do |number|
            id       = format( '%s-%03d', area, number )
            targeted = random.rand( 3 ).zero?
            fault    = random.rand( 4 ).zero? ? %i[missing twice elsewhere mark no_row].sample( random: random ) : nil
            found, stated = faulted( id, area, (areas - [area]).sample( random: random ), targeted, fault )

            expected.concat( found )
            stated.each { |section, marked| mentions[section] << "`#{id}`#{' **(target)**' if marked}" }
            rows << row( id, target: targeted ? { 'none' => [{}] } : nil ) unless fault == :no_row
          end
        end

        text = mentions.map do |area, ids|
          bullets = ids.shuffle( random: random ).each_slice( random.rand( 1..3 ) ).map { |slice| "- A rule. #{slice.join( ', ' )}\n" }
          "## `#{area}`: Title\n\nPurpose.\n\n### Theme\n\n#{bullets.join}\n"
        end

        expect( problems( "# Contracts\n\nIntroduction.\n\n#{text.join}", *rows ) ).to match_array( expected )
      end
    end
  end

end
