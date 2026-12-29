# =========================================================================
#   Ceedling - Test-Centered Build System for C
#   ThrowTheSwitch.org
#   Copyright (c) 2010-26 Mike Karlesky, Mark VanderVoord, & Greg Williams
#   SPDX-License-Identifier: MIT
# =========================================================================

require 'spec_helper'
require 'contract/oracle'

describe Contract::Oracle do

  def oracle( include: ['src'], extra: {} )
    return described_class.new( project: { paths: { test: ['test/**'], include: include } }.merge( extra ) )
  end

  it 'answers a quoted include from its includer directory first, as the compiler does' do
    tree = {
      'src/a/foo.h'    => "int a;\n",
      'src/a/helper.h' => "#include \"foo.h\"\n",
      'src/foo.h'      => "int b;\n"
    }
    answers = oracle.resolve( tree )
    expect( answers['src/a/helper.h "foo.h"'] ).to eq( 'src/a/foo.h' )
  end

  # GCC prints the path as it joined it, and MinGW prints it collapsed, so the answer names
  # the file one way on every platform
  it 'answers an include that climbs out of its includer directory by the file it enters' do
    tree = {
      'src/common/foo.h' => "int a;\n",
      'src/a/helper.h'   => "#include \"../common/foo.h\"\n"
    }
    answers = oracle.resolve( tree )
    expect( answers['src/a/helper.h "../common/foo.h"'] ).to eq( 'src/common/foo.h' )
  end

  it 'skips the includer directory for an angle include' do
    tree = {
      'src/a/foo.h'    => "int a;\n",
      'src/a/helper.h' => "#include <foo.h>\n",
      'src/foo.h'      => "int b;\n"
    }
    answers = oracle.resolve( tree )
    expect( answers['src/a/helper.h <foo.h>'] ).to eq( 'src/foo.h' )
  end

  it 'answers missing where no file is found, and <system> for a system header' do
    tree = { 'test/test_a.c' => "#include \"nothing.h\"\n#include <stddef.h>\n#include \"unity.h\"\n" }
    answers = oracle.resolve( tree )
    expect( answers ).to eq( 'test/test_a.c "nothing.h"' => 'missing', 'test/test_a.c <stddef.h>' => '<system>' )
  end

  it "searches a test file's TEST_INCLUDE_PATH() directories ahead of the configured paths" do
    tree = {
      'other_inc/dup.h'  => "int a;\n",
      'src/dup.h'        => "int b;\n",
      'test/test_a.c'    => "TEST_INCLUDE_PATH( \"./other_inc/\" )\n#include \"dup.h\"\n",
      'test/test_b.c'    => "#include \"dup.h\"\n"
    }
    answers = oracle.resolve( tree )
    expect( answers['test/test_a.c "dup.h"'] ).to eq( 'other_inc/dup.h' )
    expect( answers['test/test_b.c "dup.h"'] ).to eq( 'src/dup.h' )
    expect( oracle.test_include_paths( tree ) ).to eq( 'test/test_a.c' => ['other_inc'] )
  end

  it 'reads a TEST_INCLUDE_PATH() directory written with backslashes and %{app}' do
    tree = { 'test/test_a.c' => "TEST_INCLUDE_PATH(\"a\\\\b\")\nTEST_INCLUDE_PATH(\"%{app}/c\")\n" }
    expect( oracle.test_include_paths( tree ) ).to eq( 'test/test_a.c' => ['a/b', 'c'] )
  end

  it 'normalizes the ./ a -I . search adds' do
    tree = {
      'src/drivers/bar.h' => "#include \"foo.h\"\n",
      'src/drivers/foo.h' => "int a;\n",
      'test/t_dot.c'      => "#include \"src/drivers/bar.h\"\n"
    }
    answers = oracle( include: ['.'] ).resolve( tree )
    expect( answers['test/t_dot.c "src/drivers/bar.h"'] ).to eq( 'src/drivers/bar.h' )
    expect( answers['src/drivers/bar.h "foo.h"'] ).to eq( 'src/drivers/foo.h' )
  end

  it 'reads a backslash in a configured path as a separator, and expands %{app} for its own workspace' do
    Contract::Workspace.create do |workspace|
      Contract::TreeWriter.write( workspace, { 'src/a/x.h' => '', 'inc/y.h' => '' } )
      order = oracle( include: ['src\\**', '%{app}/inc'] ).search_order( workspace )
      expect( order ).to eq( ['src', 'src/a', File.join( workspace.app, 'inc' )] )
    end
  end

  it 'yields no directory of the build root from a glob that starts outside it' do
    Contract::Workspace.create do |workspace|
      Contract::TreeWriter.write( workspace, { 'src/x.h' => '', 'build/test/mocks/mock_x.h' => '', 'build/gen/t.h' => '' } )
      outside = oracle( include: ['../**'], extra: { project: { build_root: 'build' } } ).search_order( workspace )
      inside  = oracle( include: ['build/**'], extra: { project: { build_root: 'build' } } ).search_order( workspace )

      expect( outside ).to include( '../app/src' )
      expect( outside ).to_not include( '../app/build', '../app/build/gen' )
      expect( inside ).to include( 'build/gen', 'build/test/mocks' )
    end
  end

  it 'reads a build root spelled with %{app} as the project spells it' do
    Contract::Workspace.create do |workspace|
      Contract::TreeWriter.write( workspace, { 'src/x.h' => '', 'build/gen/t.h' => '' } )
      outside = oracle( include: ['../**'], extra: { project: { build_root: '%{app}/build' } } ).search_order( workspace )

      expect( outside ).to include( '../app/src' )
      expect( outside ).to_not include( '../app/build', '../app/build/gen' )
    end
  end

  it 'searches the configured paths in order, a glob expanding to its base then every directory below' do
    Contract::Workspace.create do |workspace|
      Contract::TreeWriter.write( workspace, { 'src/b/x.h' => '', 'src/a/y/z.h' => '', 'lib/q.h' => '' } )
      order = oracle( include: ['lib', 'src/**', '-:src/a/y'] ).search_order( workspace )
      expect( order ).to eq( ['lib', 'src', 'src/a', 'src/b'] )
    end
  end

  # Ceedling lists each directory's parent ahead of the directories below it
  it 'lists the parent of each directory a recursive glob finds ahead of the directories below' do
    Contract::Workspace.create do |workspace|
      Contract::TreeWriter.write( workspace, { 'inc/x/a/f.h' => '', 'inc/y/b/g.h' => '', 'inc/z.h' => '' } )
      order = oracle( include: ['inc/**'] ).search_order( workspace )
      expect( order ).to eq( ['inc', 'inc/x', 'inc/y', 'inc/x/a', 'inc/y/b'] )
    end
  end

  # A nested directory sorts ahead of its parent's next sibling, as in Ceedling's own listing
  it 'lists a nested directory a recursive glob finds ahead of its parent directory next sibling' do
    Contract::Workspace.create do |workspace|
      Contract::TreeWriter.write( workspace, { 'inc/x/a/b/f.h' => '', 'inc/x/c/g.h' => '' } )
      order = oracle( include: ['inc/x/**'] ).search_order( workspace )
      expect( order ).to eq( ['inc/x', 'inc/x/a', 'inc/x/a/b', 'inc/x/c'] )
    end
  end

  # Ceedling collects a :test directory as a search path only where it holds a header itself
  it 'searches a test directory only where it holds a header' do
    Contract::Workspace.create do |workspace|
      Contract::TreeWriter.write( workspace, { 'test/sub/x.h' => '', 'test/test_a.c' => '', 'src/y.h' => '' } )
      expect( oracle.search_order( workspace ) ).to eq( ['test/sub', 'src'] )

      Contract::TreeWriter.write( workspace, { 'test/z.h' => '' } )
      expect( oracle.search_order( workspace ) ).to eq( ['test', 'test/sub', 'src'] )
    end
  end

  # Ceedling globs a :test directory for header names, and a glob skips a dotfile
  it 'searches no test directory whose only header is a dotfile' do
    Contract::Workspace.create do |workspace|
      Contract::TreeWriter.write( workspace, { 'test/.hidden.h' => '', 'test/test_a.c' => '', 'src/y.h' => '' } )
      expect( oracle.search_order( workspace ) ).to eq( ['src'] )
    end
  end

  it 'answers a Partials directive by the module header its expanded macro names' do
    tree = {
      'src/drivers/sensor.h' => "int s;\n",
      'test/test_s.c'        => "#include TEST_PARTIAL_MODULE_AT(src/drivers, sensor)\n#include MOCK_PARTIAL_PUBLIC_MODULE(sensor)\n"
    }
    answers = oracle( include: ['.', 'src/**'] ).resolve( tree )
    expect( answers['test/test_s.c TEST_PARTIAL_MODULE_AT(src/drivers, sensor)'] ).to eq( 'src/drivers/sensor.h' )
    expect( answers['test/test_s.c MOCK_PARTIAL_PUBLIC_MODULE(sensor)'] ).to eq( 'src/drivers/sensor.h' )
  end

  it 'answers a mocked Partial by its module header when the row sets a mock suffix' do
    tree = {
      'src/drivers/sensor.h' => "int s;\n",
      'test/test_s.c'        => "#include MOCK_PARTIAL_PUBLIC_MODULE(sensor)\n#include MOCK_PARTIAL_PUBLIC_MODULE_AT(drivers, sensor)\n"
    }
    answers = oracle( include: ['src', 'src/**'], extra: { cmock: { mock_prefix: 'mock_', mock_suffix: '_sfx' } } ).resolve( tree )
    expect( answers.values ).to eq( ['src/drivers/sensor.h', 'src/drivers/sensor.h'] )
  end

  it 'expands a Partials argument with the row test defines, as a build does' do
    tree = {
      'src/one/sensor.h' => "int s;\n",
      'test/test_s.c'    => "#include TEST_PARTIAL_MODULE_AT(src/MODDIR, sensor)\n"
    }
    answers = oracle( include: ['.'], extra: { defines: { test: ['MODDIR=one'] } } ).resolve( tree )
    expect( answers['test/test_s.c TEST_PARTIAL_MODULE_AT(src/MODDIR, sensor)'] ).to eq( 'src/one/sensor.h' )
  end

  # The oracle checks its own answers before any row trusts them
  context 'with a compiler that answers wrongly' do
    it 'fails an angle include answered from its includer directory' do
      tree = {
        'src/a/foo.h'    => "int a;\n",
        'src/a/helper.h' => "#include <foo.h>\n",
        'src/foo.h'      => "int b;\n"
      }
      subject = oracle
      allow( subject ).to receive( :run_compiler ).and_return( ". src/a/foo.h\n" )

      expect { subject.resolve( tree ) }.to raise_error( Contract::OracleError, /includer's own directory/ )
    end

    it 'accepts that same answer when a search path names the includer directory' do
      tree = { 'src/a/foo.h' => "int a;\n", 'src/a/helper.h' => "#include <foo.h>\n" }
      subject = oracle( include: ['src/a'] )
      allow( subject ).to receive( :run_compiler ).and_return( ". src/a/foo.h\n" )

      expect( subject.resolve( tree )['src/a/helper.h <foo.h>'] ).to eq( 'src/a/foo.h' )
    end

    it 'fails a probe that gives neither an entry nor a missing-file error' do
      subject = oracle
      allow( subject ).to receive( :run_compiler ).and_return( "internal compiler error\n" )

      expect { subject.resolve( { 'test/test_a.c' => "#include \"a.h\"\n" } ) }.to raise_error( Contract::OracleError, /no -H entry/ )
    end
  end

  # A build run from the directory above the project reads its configured paths from there.
  # The test directory holds a header, so it is searched, and that is read from there too.
  context 'a build run from another directory' do
    let( :tree ) do
      {
        'src/a/foo.h'   => "int a;\n",
        'src/foo.h'     => "int b;\n",
        'src/a/use.h'   => "#include \"foo.h\"\n",
        'test/test_a.c' => "#include \"foo.h\"\n",
        'test/helper.h' => "int c;\n"
      }
    end

    def from_above( include: ['app/src/a', 'app/src'], extra: {} )
      return oracle( include: include, extra: { project: { build_root: 'app/build' } }.merge( extra ) ).tap { |item| item.instance_variable_set( :@project, item.instance_variable_get( :@project ).merge( paths: { test: ['app/test/**'], include: include } ) ) }
    end

    it 'answers for the files its paths name from there, normalized to the project root' do
      answers = from_above.resolve( tree, cwd: '..' )

      expect( answers['test/test_a.c "foo.h"'] ).to eq( 'src/a/foo.h' )
      expect( answers['src/a/use.h "foo.h"'] ).to eq( 'src/a/foo.h' )
    end

    it 'gives its search order as the project root spells it' do
      expect( from_above.order( tree, cwd: '..' ) ).to eq( ['test', 'src/a', 'src'] )
    end

    it 'expands a glob from that directory, as Ceedling does' do
      order = from_above( include: ['app/src/**'] ).order( tree, cwd: '..' )

      expect( order ).to eq( ['test', 'src', 'src/a'] )
    end

    it 'finds nothing for a path written from the project root when it runs from above' do
      expect( from_above( include: ['src'] ).resolve( tree, cwd: '..' )['test/test_a.c "foo.h"'] ).to eq( 'missing' )
    end
  end

end
