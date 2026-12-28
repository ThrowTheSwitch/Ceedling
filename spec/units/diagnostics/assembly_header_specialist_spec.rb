# =========================================================================
#   Ceedling - Test-Centered Build System for C
#   ThrowTheSwitch.org
#   Copyright (c) 2010-26 Mike Karlesky, Mark VanderVoord, & Greg Williams
#   SPDX-License-Identifier: MIT
# =========================================================================

require 'spec_helper'
require 'ceedling/constants'
require 'ceedling/diagnostics/build_step_doctor'
require 'ceedling/diagnostics/assembly_header_specialist'

describe AssemblyHeaderSpecialist do
  before(:each) do
    substitutions = double( 'test_substitutions', real_headers: { 'a' => 'src/net/link.h', 'b' => './src/hal/port.h', 'c' => 'src/hal/pin.h' } )
    @file_wrapper = double( 'file_wrapper' )
    allow( @file_wrapper ).to receive( :exist? ) { |path| path == 'src/hal/util.h' }
    @loginator = double( 'loginator', log: nil )

    nobody  = double( 'specialist', diagnoses: [] )
    @doctor = BuildStepDoctor.new(
      loginator: @loginator, header_collision_specialist: nobody, missing_symbol_specialist: nobody, duplicate_symbol_specialist: nobody,
      partial_name_specialist: nobody, include_depth_specialist: nobody, prerequisite_header_specialist: nobody,
      assembly_header_specialist: described_class.new( test_substitutions: substitutions, file_wrapper: @file_wrapper ),
      untested_source_specialist: nobody
    ).tap( &:setup )
  end

  def prescriptions(output, step: :assemble)
    return @doctor.diagnose( step: step, output: output, inputs: { testable: double( 'testable' ), source: 'src/asm/fast.S' } )
  end

  let(:guidance) do
    <<~TEXT
      'src/asm/fast.S' did not assemble. The output appears to report that 'src/asm/fast.S' has an #include of 'util.h' that finds no header. If so, it may mean 'src/hal/util.h'.

      HOW THIS HAPPENS: An #include finds a header beside the file that names it, or through this test's search paths.

      Add 'src/hal/' to :paths ↳ :include.
    TEXT
  end

  {
    'GCC'   => "src/asm/fast.S:1:10: fatal error: util.h: No such file or directory\n    1 | #include \"util.h\"\n",
    'Clang' => "src/asm/fast.S:1:10: fatal error: 'util.h' file not found\n#include \"util.h\"\n",
    'IAR'   => "\"src/asm/fast.S\",1  Fatal error[Pe1696]: cannot open source file \"util.h\"\n"
  }.each do |family, output|
    it "names the directory of a missing header that is beside a mocked one, for #{family}" do
      expect( prescriptions( output ) ).to eq( [guidance] )
    end
  end

  # A project's paths can start with ./, which messages leave out
  it 'looks beside the headers of the very test, and names a directory without a leading ./' do
    testable      = double( 'testable' )
    substitutions = double( 'test_substitutions' )
    allow( substitutions ).to receive( :real_headers ).with( testable ).and_return( { 'b' => './src/hal/port.h' } )

    examination = described_class.new( test_substitutions: substitutions, file_wrapper: @file_wrapper ).diagnoses.first.examination
    kase        = BuildStepDoctor::Case.new(
      output: "src/asm/fast.S:1:10: fatal error: util.h: No such file or directory\n", inputs: { testable: testable, source: 'src/asm/fast.S' }
    )
    expect( examination.call( kase ) ).to eq( guidance.delete_prefix( "'src/asm/fast.S' did not assemble. " ) )
  end

  it 'names a header that asks for the missing one' do
    expect( prescriptions( "./src/asm/regs.h:1:10: fatal error: util.h: No such file or directory\n" ) ).to eq( [guidance.sub( "that 'src/asm/fast.S' has", "that 'src/asm/regs.h' has" )] )
  end

  # The output gives no more than a filename
  it 'names each directory that holds one of that name' do
    allow( @file_wrapper ).to receive( :exist? ) { |path| %w[src/hal/util.h src/net/util.h].include?( path ) }
    expect( prescriptions( "src/asm/fast.S:1:10: fatal error: util.h: No such file or directory\n" ) ).to match(
      [include( "it may mean 'src/net/util.h' or 'src/hal/util.h'.", "1. Add 'src/net/' to :paths ↳ :include.\n2. Add 'src/hal/' to :paths ↳ :include." )]
    )
  end

  it 'draws nothing for a header that is beside no mocked one' do
    expect( prescriptions( "src/asm/fast.S:1:10: fatal error: other.h: No such file or directory\n" ) ).to eq( [] )
  end

  it 'draws nothing for another error' do
    expect( prescriptions( "src/asm/fast.S:3: Error: no such instruction: `movz'\n" ) ).to eq( [] )
    expect( prescriptions( "as: src/hal/util.h: No such file or directory\n" ) ).to eq( [] )
  end

  it 'covers assembly alone' do
    expect( prescriptions( "src/a.c:1:10: fatal error: util.h: No such file or directory\n", step: :compile ) ).to eq( [] )
  end
end
