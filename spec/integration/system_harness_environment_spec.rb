# =========================================================================
#   Ceedling - Test-Centered Build System for C
#   ThrowTheSwitch.org
#   Copyright (c) 2010-26 Mike Karlesky, Mark VanderVoord, & Greg Williams
#   SPDX-License-Identifier: MIT
# =========================================================================

require 'spec_helper'
require 'open3'
require 'worker_environment'

# The environment the system test harness gives each Ceedling it runs, whether one process
# or a parallel worker runs the specs.
describe 'System test harness environment (integration)' do

  root    = File.expand_path( '../..', __dir__ )
  workers = { 'TEST_ENV_NUMBER' => '2', 'PARALLEL_TEST_GROUPS' => '4', 'PARALLEL_PID_FILE' => '/tmp/pids' }

  # Prints the workers' variables as a child of the harness sees them, then as the harness
  # itself does afterward
  harness = <<~'RUBY'
    require 'rspec'
    require 'spec_helper'
    require 'system_context'

    seen    = "print ENV.keys.grep( /TEST_ENV|PARALLEL_/ ).sort.join( ',' )"
    context = SystemContext.new
    puts "child: #{context.with_context { IO.popen( [RbConfig.ruby, '-e', seen], &:read ) }}"
    puts "after: #{ENV.keys.grep( /TEST_ENV|PARALLEL_/ ).sort.join( ',' )}"
    context.done!
  RUBY

  # A process of its own, since the harness restores the environment its process began with
  run = lambda do |env|
    unset = WorkerEnvironment::NAMES.to_h { |name| [name, nil] }
    command = [RbConfig.ruby, '-I', 'spec/support', '-I', 'spec/support/system', '-e', harness]
    out, status = Open3.capture2e( unset.merge( env ), *command, chdir: root )
    raise out unless status.success?

    return out.lines( chomp: true ).last( 2 )
  end

  it "hides a parallel worker's variables from Ceedling and puts them back afterward" do
    expect( run.call( workers ) ).to eq( ['child: ', "after: #{workers.keys.sort.join( ',' )}"] )
  end

  it 'changes nothing when no worker runs the specs' do
    expect( run.call( {} ) ).to eq( ['child: ', 'after: '] )
  end

  it 'unsets only the variables that are set' do
    expect( WorkerEnvironment.removals( 'TEST_ENV_NUMBER' => '', 'PATH' => '/bin' ) ).to eq( 'TEST_ENV_NUMBER' => nil )
    expect( WorkerEnvironment.removals( workers ).keys ).to eq( workers.keys )
    expect( WorkerEnvironment.removals( {} ) ).to eq( {} )
  end
end
