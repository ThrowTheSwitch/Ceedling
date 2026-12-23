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
    require 'bundler'
    require 'rspec'
    require 'spec_helper'
    require 'system_context'

    seen    = "print ENV.keys.grep( /TEST_ENV|PARALLEL_/ ).sort.join( ',' )"
    context = SystemContext.new
    puts "child: #{context.with_context { IO.popen( [RbConfig.ruby, '-e', seen], &:read ) }}"
    puts "after: #{ENV.keys.grep( /TEST_ENV|PARALLEL_/ ).sort.join( ',' )}"
    context.done!
  RUBY

  # Installs the gem the specs share, with every command replaced by one that only succeeds.
  # Prints the cache `bundle install` would use, with the install's own directory as `<dir>`.
  installer = <<~'RUBY'
    require 'bundler'
    require 'rspec'
    require 'spec_system_helper'

    cache = 'never installed'
    SystemContext.define_singleton_method( :` ) do |command|
      cache = ENV['BUNDLE_USER_CACHE'].to_s.sub( Dir.pwd, '<dir>' ) if command.include?( 'bundle install' )
      IO.popen( [RbConfig.ruby, '-e', ''], &:read )
    end
    SystemContext.setup_shared_gem!
    SystemContext.cleanup_shared_gem!
    puts "install: #{cache}"
    puts "after: #{ENV['BUNDLE_USER_CACHE']}"
  RUBY

  # A process of its own, since the harness restores the environment its process began with
  run = lambda do |env, script = harness|
    unset = [*WorkerEnvironment::NAMES, 'BUNDLE_USER_CACHE'].to_h { |name| [name, nil] }
    command = [RbConfig.ruby, '-I', 'spec/support', '-I', 'spec/support/system', '-e', script]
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

  it 'gives each parallel worker its own Bundler cache while it installs the shared gem' do
    expect( run.call( workers, installer ) ).to eq( ['install: <dir>/.bundle/cache', 'after: '] )
  end

  it "installs the shared gem with the user's Bundler cache when no worker runs the specs" do
    expect( run.call( {}, installer ) ).to eq( ['install: ', 'after: '] )
  end

  it 'unsets only the variables that are set' do
    expect( WorkerEnvironment.removals( 'TEST_ENV_NUMBER' => '', 'PATH' => '/bin' ) ).to eq( 'TEST_ENV_NUMBER' => nil )
    expect( WorkerEnvironment.removals( workers ).keys ).to eq( workers.keys )
    expect( WorkerEnvironment.removals( {} ) ).to eq( {} )
  end
end
