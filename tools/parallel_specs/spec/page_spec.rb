# =========================================================================
#   Ceedling - Test-Centered Build System for C
#   ThrowTheSwitch.org
#   Copyright (c) 2010-26 Mike Karlesky, Mark VanderVoord, & Greg Williams
#   SPDX-License-Identifier: MIT
# =========================================================================

# Specs for the page a run's report becomes.

require_relative '../page'

describe ParallelSpecs::Page do

  # Stands in for a report, with only what the page asks of one
  def report(pass:, problems: [], balance: 0.75, workers: [], slowest: [], failed: [])
    metrics = { 'suite' => 'system', 'wall' => 12.3, 'work' => 15.0, 'balance' => balance, 'workers' => workers, 'slowest' => slowest }
    return Struct.new( :pass?, :problems, :failed, :metrics, :summary_line ).new( pass, problems, failed, metrics, '3 examples, 0 failures, 1 pending' )
  end

  it 'shows a whole run in two tables' do
    workers = [{ 'name' => 'worker 1', 'seconds' => 10.0, 'examples' => 2 }, { 'name' => 'worker 2', 'seconds' => 5.0, 'examples' => 1 }]

    expect( described_class.render( report( pass: true, workers: workers, slowest: [{ 'unit' => 'a', 'seconds' => 8.0 }] ) ) ).to eq( <<~MARKDOWN )
      ### Parallel system specs: passed

      3 examples, 0 failures, 1 pending in 12.3 s, for 15.0 s of work. Balance 0.75.

      | Worker | Seconds | Examples |
      | --- | --- | --- |
      | worker 1 | 10.0 | 2 |
      | worker 2 | 5.0 | 1 |

      | Slowest | Seconds |
      | --- | --- |
      | a | 8.0 |
    MARKDOWN
  end

  it 'names what failed after the problems' do
    page = described_class.render( report( pass: false, problems: ['a never ran'], failed: ['./b_spec.rb[1:1] B works'] ) )
    expect( page ).to include( "- **a never ran**\n- **./b_spec.rb[1:1] B works**\n" )
  end

  it 'leads with the problems, and leaves out a table with no rows' do
    expect( described_class.render( report( pass: false, balance: nil, problems: ['worker 1 left no results', 'a never ran'] ) ) ).to eq( <<~MARKDOWN )
      ### Parallel system specs: failed

      3 examples, 0 failures, 1 pending in 12.3 s, for 15.0 s of work. Balance unknown.

      - **worker 1 left no results**
      - **a never ran**
    MARKDOWN
  end

end
