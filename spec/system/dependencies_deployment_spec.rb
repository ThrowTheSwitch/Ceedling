# =========================================================================
#   Ceedling - Test-Centered Build System for C
#   ThrowTheSwitch.org
#   Copyright (c) 2010-26 Mike Karlesky, Mark VanderVoord, & Greg Williams
#   SPDX-License-Identifier: MIT
# =========================================================================

require 'spec_system_helper'
require 'fileutils'

##
## The Dependencies Plugin in a Real Build
## =======================================
##
## A dependency's headers and C files reach real test and release builds here, each from a
## clean checkout, where nothing of the dependency is on disk until the build fetches it.
##
## The fetch is a small Ruby script that writes the dependency, so no example needs a
## network, an archive tool, or a version control tool.
##

DEPENDENCIES_SYSTEM_FILES = {
  'src/app.h'       => "int app(void);\n",
  'src/app.c'       => "#include \"app.h\"\n#include \"sensor.h\"\nint app(void) { return sensor_read(); }\n",
  'src/main.c'      => "#include \"app.h\"\n#ifndef TEST\nint main(void) { return app() == 7 ? 0 : 1; }\n#endif\n",
  'test/test_app.c' => <<~C,
    #include "unity.h"
    #include "app.h"
    #include "sensor.h"
    void setUp(void) {}
    void tearDown(void) {}
    void test_app_reads_the_sensor(void) { TEST_ASSERT_EQUAL_INT(7, app()); }
  C
  'fetch.rb'        => <<~RUBY
    require 'fileutils'
    FileUtils.mkdir_p( %w[include/driver src] )
    File.write( 'include/driver/sensor.h', "int sensor_read(void);\\n" )
    File.write( 'src/sensor.c', "#include \\"sensor.h\\"\\nint sensor_read(void) { return 7; }\\n" )
  RUBY
}.freeze

ceedling_system_tests do
  include_context "a fresh ceedling gem project", "dependencies_plugin"

  describe "Deployed as a gem" do

    def configure(release:)
      DEPENDENCIES_SYSTEM_FILES.each do |path, content|
        FileUtils.mkdir_p( File.dirname( path ) )
        File.write( path, content )
      end

      @c.merge_project_yml_for_test(
        project:      { release_build: release },
        plugins:      { enabled: ['report_tests_pretty_stdout', 'dependencies'] },
        dependencies: { deps: [{
          name:      'Sensor',
          paths:     { fetch: 'third_party/sensor', artifact: 'third_party/sensor' },
          fetch:     { method: :custom, executable: ['ruby ../../fetch.rb'] },
          artifacts: { includes: ['include/**'], source: ['src'] }
        }] }
      )
    end

    # A project of tests alone names no release target, and a dependency serves its tests
    # all the same
    it "fetches a dependency and tests with its headers and C files, with no release build" do
      in_project do
        configure( release: false )

        output = @c.ceedling_build_exec("test:all")

        expect(output).to match(/PASSED:\s+1/)
        expect(File.exist?('third_party/sensor/src/sensor.c')).to be true
      end
    end

    it "compiles a dependency's C files into a release" do
      in_project do
        configure( release: true )

        output = @c.ceedling_build_exec("release")

        expect(output).to match(/Compiling sensor\.c/)
      end
    end
  end
end
