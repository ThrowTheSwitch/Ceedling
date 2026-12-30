# =========================================================================
#   Ceedling - Test-Centered Build System for C
#   ThrowTheSwitch.org
#   Copyright (c) 2010-26 Mike Karlesky, Mark VanderVoord, & Greg Williams
#   SPDX-License-Identifier: MIT
# =========================================================================

require 'rbconfig'
require 'ceedling/filesystem/file_wrapper'
require 'ceedling/yaml_wrapper'

module CommonSystemTestCases
  def yaml_wrapper_for_test
    file_wrapper = FileWrapper.new({
      :loginator    => double('loginator').as_null_object,
      :verbosinator => double('verbosinator').as_null_object
    })
    YamlWrapper.new({ file_wrapper: file_wrapper })
  end

  # A gem holding a product of another name ahead of Ceedling
  BUILD_RECORD = <<~YAML
    format_revision: "1"
    products:
      - { name: "Outer Product", version: "2.0.0", commit: "0123456789abcdef", license: { id: "", summary: "Commercial license" } }
      - { name: "Ceedling", version: "1.2.0", commit: "fedcba9876543210", license: { id: "MIT", summary: "MIT License" } }
  YAML

  # Runs the block with this build record in the root of the Ceedling under test, or with
  # none for nil, then puts back what was there. These specs also run from an installed
  # release, whose own record must neither sway them nor be lost to them.
  def with_build_record(content)
    filepath = File.join( SystemContext::REPO_ROOT, 'build_info.yml' )
    original = File.exist?( filepath ) ? File.binread( filepath ) : nil

    FileUtils.rm_f( filepath )
    File.binwrite( filepath, content ) unless content.nil?
    yield
  ensure
    FileUtils.rm_f( filepath )
    File.binwrite( filepath, original ) unless original.nil?
  end

  # VERSION_SUFFIX is not optional decoration. lib/version.rb appends `.dev` to every
  # build the release pipeline did not produce, and these specs deploy the in-tree gem, so
  # the suite normally sees it. The suite also runs from installed gems, where a release
  # has no suffix and a prerelease has one such as `.pre.1`.
  VERSION_SUFFIX = /(\.[0-9a-z]+)*/

  def can_report_version_no_git_commit_sha
    with_build_record( nil ) do
      @c.with_context do
        # Version without Git commit short SHA file in project
        output = @c.ceedling_appcmd_exec("version")
        expect(@c.last_exit_status).to eq(0)
        expect(output).to match(/Ceedling => \d+\.\d+\.\d+#{VERSION_SUFFIX}\n/)
        expect(output).not_to include("Licenses")
      end
    end
  end

  def can_report_version_with_git_commit_sha
    # Version with Git commit short SHA file in root of project
    # Creating the commit file before building + installing the gem simulates the CI process
    File.open('GIT_COMMIT_SHA', 'w') do |f|
      f << '---{-@'
    end

    with_build_record( nil ) do
      @c.with_context do
        output = @c.ceedling_appcmd_exec("version")
        expect(@c.last_exit_status).to eq(0)
        expect(output).to match(/Ceedling => \d+\.\d+\.\d+#{VERSION_SUFFIX}----{-@\n/)
      end
    end
  end

  def can_report_version_from_build_record
    with_build_record( BUILD_RECORD ) do
      @c.with_context do
        output = @c.ceedling_appcmd_exec("version")
        expect(@c.last_exit_status).to eq(0)
        expect(output).to include("Welcome to Outer Product!")
        expect(output).to match(/Outer Product => 2\.0\.0-01234567\n\s+Ceedling => 1\.2\.0-fedcba98\n/)
        expect(output).to match(/Outer Product => Commercial license\n\s+Ceedling => MIT License\n\s+The SBOM for this release/)

        output = @c.ceedling_appcmd_exec("help")
        expect(@c.last_exit_status).to eq(0)
        expect(output).to include("Outer Product application")
        # Linked by Ceedling's own version, never the packaging product's
        # Without a terminal the arrow is plain text, or gone
        expect(output).to match(%r{Ceedling Packet \(v1\.2\.x\)\W+https://docs\.throwtheswitch\.org/Ceedling/1\.2\.0/})
      end
    end
  end

  def can_report_version_despite_unknown_build_record
    with_build_record( BUILD_RECORD.sub( '"1"', '"999"' ) ) do
      @c.with_context do
        output = @c.ceedling_appcmd_exec("version")
        expect(@c.last_exit_status).to eq(0)
        expect(output).to include("Welcome to Ceedling!")
        expect(output).to match(/build_info\.yml' out of this report\. It uses format revision '999'/)
      end
    end
  end

  # A vendored copy stands in for the release it came from, so it carries the same record
  def vendored_copy_carries_build_record
    with_build_record( BUILD_RECORD ) do
      @c.with_context do
        @c.ceedling_appcmd_exec("new --local #{@proj_name}_record")
        expect(@c.last_exit_status).to eq(0)

        Dir.chdir "#{@proj_name}_record" do
          expect(File.read("vendor/ceedling/build_info.yml")).to eq(BUILD_RECORD)

          output = @c.ceedling_appcmd_exec("version")
          expect(@c.last_exit_status).to eq(0)
          expect(output).to match(/Outer Product App => 2\.0\.0-01234567\n\s+Ceedling => 1\.2\.0-fedcba98\n/)
        end
      end
    end
  end

  def can_create_projects
    @c.with_context do
      Dir.chdir @proj_name do
        expect(File.exist?("project.yml")).to eq true
        expect(File.exist?("src")).to eq true
        expect(File.exist?("test")).to eq true
        expect(File.exist?("test/support")).to eq true
      end
    end
  end

  def has_git_support
    @c.with_context do
      Dir.chdir @proj_name do
        expect(File.exist?(".gitignore")).to eq true
        expect(File.exist?("test/support/.gitkeep")).to eq true
      end
    end
  end

  def can_upgrade_projects
    @c.with_context do
      output = @c.ceedling_appcmd_exec("upgrade #{@proj_name}")
      expect(@c.last_exit_status).to eq(0)
      expect(output).to match(/Upgraded/i)
      Dir.chdir @proj_name do
        expect(File.exist?("project.yml")).to eq true
        expect(File.exist?("src")).to eq true
        expect(File.exist?("test")).to eq true
      end
    end
  end

  def can_upgrade_projects_with_no_test_support_folder
    @c.with_context do
      output = @c.ceedling_appcmd_exec("upgrade #{@proj_name}")
      FileUtils.rm_rf("#{@proj_name}/test/support")

      updated_prj_yml = []
      read_spec_file("#{@proj_name}/project.yml").split("\n").each do |line|
        updated_prj_yml.append(line) unless /support/.match?(line)
      end
      File.write("#{@proj_name}/project.yml", updated_prj_yml.join("\n"), mode: 'w')

      expect(@c.last_exit_status).to eq(0)
      expect(output).to match(/Upgraded/i)
      Dir.chdir @proj_name do
        expect(File.exist?("project.yml")).to eq true
        expect(File.exist?("src")).to eq true
        expect(File.exist?("test")).to eq true
      end
    end
  end

  def cannot_upgrade_non_existing_project
    @c.with_context do
      output = @c.ceedling_appcmd_exec("upgrade #{@proj_name}")
      expect(@c.last_exit_status).to eq(1)
      expect(output).to match(/Could not find an existing project/i)
    end
  end

  def contains_a_vendor_directory
    @c.with_context do
      Dir.chdir @proj_name do
        expect(File.exist?("vendor/ceedling")).to eq true
      end
    end
  end

  # A vendored project carries third-party source, so it must carry that source's
  # licenses. Each is asserted by exact filename because capitalization is what breaks
  # this: a glob for `license.txt` finds `LICENSE.txt` only where the filesystem is
  # case insensitive, so Unity's, CMock's, and DIY's licenses reached macOS projects and
  # not Linux ones. fff's arrives by a different route, the whole plugins/ tree being
  # copied rather than selected subdirectories of it.
  def contains_vendored_licenses
    @c.with_context do
      Dir.chdir @proj_name do
        [
          'vendor/ceedling/license.txt',
          'vendor/ceedling/vendor/unity/LICENSE.txt',
          'vendor/ceedling/vendor/cmock/LICENSE.txt',
          'vendor/ceedling/vendor/c_exception/license.txt',
          'vendor/ceedling/vendor/diy/LICENSE.txt',
          'vendor/ceedling/plugins/fff/vendor/fff/LICENSE'
        ].each do |license|
          expect(File.exist?(license)).to eq(true), "expected vendored license #{license}"
        end
      end
    end
  end

  def does_not_contain_a_vendor_directory
    @c.with_context do
      Dir.chdir @proj_name do
        expect(File.exist?("vendor/ceedling")).to eq false
      end
    end
  end

  def contains_documentation
    @c.with_context do
      Dir.chdir @proj_name do
        all_docs = Dir["docs/*"]
        # docs/ceedling only exists when this repo's own local HTML docs bundle
        # (site-local/) was available to copy in -- see html_docs_bundle_available?.
        expected = ['docs/unity', 'docs/cmock', 'docs/c_exception', 'docs/license.txt']
        expected << 'docs/ceedling' if html_docs_bundle_available?
        expect(all_docs).to contain_exactly(*expected)
      end
    end
  end

  def does_not_contain_documentation
    @c.with_context do
      Dir.chdir @proj_name do
        expect(Dir.exist?("docs/")).to eq false
      end
    end
  end

  def test_project_success
    windows = /mingw|win32/.match?(RUBY_PLATFORM.downcase)

    @c.with_context do
      Dir.chdir @proj_name do
        FileUtils.cp test_asset_path("example_file.h"), 'src/'
        FileUtils.cp test_asset_path("example_file.c"), 'src/'
        FileUtils.cp test_asset_path("test_example_file_success.c"), 'test/'

        # The starter project names test executables `.out`. Without it, Windows' own `.exe` applies.
        @c.remove_project_yml_option_for_test( :extension, :executable ) if windows

        output = @c.ceedling_build_exec("test:all")
        expect(@c.last_exit_status).to eq(0) # Since a test either pass or are ignored, we return success here
        expect(output).to match(/TESTED:\s+\d/)
        expect(output).to match(/PASSED:\s+\d/)
        expect(output).to match(/FAILED:\s+\d/)
        expect(output).to match(/IGNORED:\s+\d/)

        # Windows' Installer Detection reads a manifest beside each test executable
        if windows
          manifests = Dir.glob('build/test/out/test/test_example_file_success/_t_/*.manifest')
          expect(manifests).to eq(['build/test/out/test/test_example_file_success/_t_/test_example_file_success.exe.manifest'])
        end
      end
    end
  end

  def test_project_with_test_all_alias
    @c.with_context do
      Dir.chdir @proj_name do
        FileUtils.cp test_asset_path("example_file.h"), 'src/'
        FileUtils.cp test_asset_path("example_file.c"), 'src/'
        FileUtils.cp test_asset_path("test_example_file_success.c"), 'test/'

        output = @c.ceedling_build_exec("test")
        expect(@c.last_exit_status).to eq(0) # Since a test either pass or are ignored, we return success here
        expect(output).to match(/TESTED:\s+\d/)
        expect(output).to match(/PASSED:\s+\d/)
        expect(output).to match(/FAILED:\s+\d/)
        expect(output).to match(/IGNORED:\s+\d/)
      end
    end
  end

  def test_project_success_default_task
    @c.with_context do
      Dir.chdir @proj_name do
        FileUtils.cp test_asset_path("example_file.h"), 'src/'
        FileUtils.cp test_asset_path("example_file.c"), 'src/'
        FileUtils.cp test_asset_path("test_example_file_success.c"), 'test/'

        output = @c.ceedling_build_exec
        expect(@c.last_exit_status).to eq(0) # Since a test either pass or are ignored, we return success here
        expect(output).to match(/TESTED:\s+\d/)
        expect(output).to match(/PASSED:\s+\d/)
        expect(output).to match(/FAILED:\s+\d/)
        expect(output).to match(/IGNORED:\s+\d/)
      end
    end
  end

  def test_project_with_named_verbosity
    @c.with_context do
      Dir.chdir @proj_name do
        FileUtils.cp test_asset_path("example_file.h"), 'src/'
        FileUtils.cp test_asset_path("example_file.c"), 'src/'
        FileUtils.cp test_asset_path("test_example_file_success.c"), 'test/'

        output = @c.ceedling_build_exec("--verbosity=obnoxious")
        expect(@c.last_exit_status).to eq(0) # Since a test either pass or are ignored, we return success here
        expect(output).to match(/TESTED:\s+\d/)
        expect(output).to match(/PASSED:\s+\d/)
        expect(output).to match(/FAILED:\s+\d/)
        expect(output).to match(/IGNORED:\s+\d/)

        expect(output).to match(/:post_test_fixture_execute/)
      end
    end
  end

  # The Overall Test Summary must still print at :warnings verbosity
  # (`--verbosity=warnings`, Verbosity::COMPLAIN) on an all-passing run, not just
  # when verbosity is :normal or higher, or when a test fails.
  def test_project_with_warnings_verbosity_prints_overall_summary
    @c.with_context do
      Dir.chdir @proj_name do
        FileUtils.cp test_asset_path("example_file.h"), 'src/'
        FileUtils.cp test_asset_path("example_file.c"), 'src/'
        FileUtils.cp test_asset_path("test_example_file_success.c"), 'test/'

        output = @c.ceedling_build_exec("--verbosity=warnings")
        expect(@c.last_exit_status).to eq(0)
        expect(output).to match(/OVERALL TEST SUMMARY/)
        expect(output).to match(/TESTED:\s+\d/)
        expect(output).to match(/PASSED:\s+\d/)
        expect(output).to match(/FAILED:\s+\d/)
        expect(output).to match(/IGNORED:\s+\d/)
      end
    end
  end

  # ERRORS is the true floor for the Overall Test Summary -- a build's own
  # test results are core information, visible even at the most restrictive
  # verbosity short of :silent, whether the run passed or failed.
  def test_project_with_errors_verbosity_prints_overall_summary_on_passing_run
    @c.with_context do
      Dir.chdir @proj_name do
        FileUtils.cp test_asset_path("example_file.h"), 'src/'
        FileUtils.cp test_asset_path("example_file.c"), 'src/'
        FileUtils.cp test_asset_path("test_example_file_success.c"), 'test/'

        output = @c.ceedling_build_exec("--verbosity=errors")
        expect(@c.last_exit_status).to eq(0)
        expect(output).to match(/OVERALL TEST SUMMARY/)
        expect(output).to match(/TESTED:\s+\d/)
        expect(output).to match(/PASSED:\s+\d/)
        expect(output).to match(/FAILED:\s+\d/)
        expect(output).to match(/IGNORED:\s+\d/)
      end
    end
  end

  def test_project_with_numerical_verbosity
    @c.with_context do
      Dir.chdir @proj_name do
        FileUtils.cp test_asset_path("example_file.h"), 'src/'
        FileUtils.cp test_asset_path("example_file.c"), 'src/'
        FileUtils.cp test_asset_path("test_example_file_success.c"), 'test/'

        output = @c.ceedling_build_exec("-v=4")
        expect(@c.last_exit_status).to eq(0) # Since a test either pass or are ignored, we return success here
        expect(output).to match(/TESTED:\s+\d/)
        expect(output).to match(/PASSED:\s+\d/)
        expect(output).to match(/FAILED:\s+\d/)
        expect(output).to match(/IGNORED:\s+\d/)

        expect(output).to match(/:post_test_fixture_execute/)
      end
    end
  end

  def test_project_with_unity_exec_time
    @c.with_context do
      Dir.chdir @proj_name do
        FileUtils.cp test_asset_path("example_file.h"), 'src/'
        FileUtils.cp test_asset_path("example_file.c"), 'src/'
        FileUtils.cp test_asset_path("test_example_file_success.c"), 'test/'
        settings = { :unity => { :defines => [ "UNITY_INCLUDE_EXEC_TIME" ] } }
        @c.merge_project_yml_for_test(settings)

        output = @c.ceedling_build_exec
        expect(@c.last_exit_status).to eq(0) # Since a test either pass or are ignored, we return success here
        expect(output).to match(/TESTED:\s+\d/)
        expect(output).to match(/PASSED:\s+\d/)
        expect(output).to match(/FAILED:\s+\d/)
        expect(output).to match(/IGNORED:\s+\d/)
      end
    end
  end

  def test_project_with_test_and_vendor_defines
    @c.with_context do
      Dir.chdir @proj_name do
        FileUtils.cp test_asset_path("example_file.h"), 'src/'
        FileUtils.cp test_asset_path("example_file.c"), 'src/'
        FileUtils.cp test_asset_path("test_example_file_unity_printf.c"), 'test/'
        settings = { :unity => { :defines => [ "UNITY_INCLUDE_PRINT_FORMATTED" ] },
                     :defines => { :test => { :example_file_unity_printf => [ "TEST" ] } }
                   }
        @c.merge_project_yml_for_test(settings)

        output = @c.ceedling_build_exec
        expect(@c.last_exit_status).to eq(0) # Since a test either pass or are ignored, we return success here
        expect(output).to match(/TESTED:\s+\d/)
        expect(output).to match(/PASSED:\s+\d/)
        expect(output).to match(/FAILED:\s+\d/)
        expect(output).to match(/IGNORED:\s+\d/)
      end
    end
  end

  def test_project_with_per_file_defines
    @c.with_context do
      Dir.chdir @proj_name do
        FileUtils.copy_entry test_asset_path("tests_with_defines/src/"), 'src/'
        FileUtils.cp_r test_asset_path("tests_with_defines/test/."), 'test/'
        settings = { 
          :defines => { 
            :test => {
              '*' => [ "TEST", "STANDARD_CONFIG" ],
              'test_adc_hardware_special.c' => [ "TEST", "SPECIFIC_CONFIG" ],
            }
          }
        }
        @c.merge_project_yml_for_test(settings)

        output = @c.ceedling_build_exec
        expect(@c.last_exit_status).to eq(0) # Since a test either passes or is ignored, we return success here
        expect(output).to match(/TESTED:\s+\d/)
        expect(output).to match(/PASSED:\s+\d/)
        expect(output).to match(/FAILED:\s+\d/)
        expect(output).to match(/IGNORED:\s+\d/)
      end
    end
  end

  # Ceedling :use_test_preprocessor is disabled
  def test_project_unity_parameterized_test_cases
    @c.with_context do
      Dir.chdir @proj_name do
        FileUtils.cp test_asset_path("test_example_with_parameterized_tests.c"), 'test/'
        settings = { :project => { :use_test_preprocessor => :none },
                     :unity => { :use_param_tests => true }
                   }
        @c.merge_project_yml_for_test(settings)

        output = @c.ceedling_build_exec
        expect(@c.last_exit_status).to eq(0) # Since a test either pass or are ignored, we return success here
        expect(output).to match(/TESTED:\s+\d/)
        expect(output).to match(/PASSED:\s+\d/)
        expect(output).to match(/FAILED:\s+\d/)
        expect(output).to match(/IGNORED:\s+\d/)
      end
    end
  end

  # assets/test_example_with_parameterized_tests.c declares 3 TEST_CASE values,
  # TEST_RANGE([5,100,5]) (20 values), and TEST_RANGE([10,100,10],[5,10,5]) (10*2=20 values)
  # for a total of 43 expanded test invocations. Asserting the exact counts (rather than
  # the file's usual loose `\d` match) matters here specifically. A broken positional
  # association would silently degrade to 3 un-parameterized tests (one per declared
  # function) and a loose digit match would still pass.
  def test_project_preprocessed_unity_parameterized_test_cases
    @c.with_context do
      Dir.chdir @proj_name do
        # Short destination filename: Ceedling's directives-only preprocessing path
        # repeats the test module name twice (.../preprocess/files/<name>/directives_only/raw/<name>.c).
        # Combined with an already-deep Windows CI temp project path, the asset's original
        # long filename pushed the full absolute path past Windows' 260-char MAX_PATH limit,
        # causing gcc.exe to fail opening its own output file with a spurious
        # "No such file or directory". Keeping the copied filename short avoids that.
        FileUtils.cp test_asset_path("test_example_with_parameterized_tests.c"), 'test/test_ptc.c'
        settings = { :project => { :use_test_preprocessor => :all },
                     :unity => { :use_param_tests => true }
                   }
        @c.merge_project_yml_for_test(settings)

        output = @c.ceedling_build_exec
        expect(@c.last_exit_status).to eq(0)
        expect(output).to match(/TESTED:\s+43/)
        expect(output).to match(/PASSED:\s+43/)
        expect(output).to match(/FAILED:\s+0/)
        expect(output).to match(/IGNORED:\s+0/)
      end
    end
  end

  def test_project_preprocessing_undefined_symbols
    @c.with_context do
      Dir.chdir @proj_name do
        FileUtils.cp test_asset_path("tests_with_preprocessing/test/test_adc_hardwareA.c"), 'test/'
        FileUtils.cp test_asset_path("tests_with_preprocessing/src/adc_hardwareA.c"), 'src/'
        FileUtils.cp test_asset_path("tests_with_preprocessing/src/adc_hardwareA.h"), 'src/'
        FileUtils.cp test_asset_path("tests_with_preprocessing/src/adc_hardware_configuratorA.h"), 'src/'
        # Rely on undefined symbols in our C files
        # 2 enabled intentionally failing test cases (no mocks generated)
        settings = { :project => { :use_test_preprocessor => :tests },
                   }
        @c.merge_project_yml_for_test(settings)

        output = @c.ceedling_build_exec("test:adc_hardwareA")
        expect(@c.last_exit_status).to eq(1) # Intentional test failure in successful build
        expect(output).to match(/TESTED:\s+2/)
        expect(output).to match(/PASSED:\s+0/)
        expect(output).to match(/FAILED:\s+2/)
      end
    end
  end

  def test_project_preprocessing_defined_symbols
    @c.with_context do
      Dir.chdir @proj_name do
        FileUtils.cp test_asset_path("tests_with_preprocessing/test/test_adc_hardwareA.c"), 'test/'
        FileUtils.cp test_asset_path("tests_with_preprocessing/src/adc_hardwareA.c"), 'src/'
        FileUtils.cp test_asset_path("tests_with_preprocessing/src/adc_hardwareA.h"), 'src/'
        FileUtils.cp test_asset_path("tests_with_preprocessing/src/adc_hardware_configuratorA.h"), 'src/'
        # 1 enabled passing test case with 1 mock used
        settings = { :project => { :use_test_preprocessor => :tests },
                     :defines => { :test => ['PREPROCESSING_TESTS'] }
                   }
        @c.merge_project_yml_for_test(settings)

        output = @c.ceedling_build_exec("test:adc_hardwareA")
        expect(@c.last_exit_status).to eq(0) # Successful build and tests
        expect(output).to match(/TESTED:\s+1/)
        expect(output).to match(/PASSED:\s+1/)
        expect(output).to match(/FAILED:\s+0/)
      end
    end
  end

  def test_project_with_preprocessing_for_mocks
    @c.with_context do
      Dir.chdir @proj_name do
        FileUtils.cp test_asset_path("tests_with_preprocessing/test/test_adc_hardwareB.c"), 'test/'
        FileUtils.cp test_asset_path("tests_with_preprocessing/src/adc_hardwareB.c"), 'src/'
        FileUtils.cp test_asset_path("tests_with_preprocessing/src/adc_hardwareB.h"), 'src/'
        FileUtils.cp test_asset_path("tests_with_preprocessing/src/adc_hardware_configuratorB.h"), 'src/'
        # 1 test case with 1 mocked function
        settings = { :project => { :use_test_preprocessor => :mocks },
                     :defines => { :test => ['PREPROCESSING_MOCKS'] }
                   }
        @c.merge_project_yml_for_test(settings)

        output = @c.ceedling_build_exec("test:adc_hardwareB")
        expect(@c.last_exit_status).to eq(0) # Successful build and tests
        expect(output).to match(/TESTED:\s+1/)
        expect(output).to match(/PASSED:\s+1/)
        expect(output).to match(/FAILED:\s+0/)
      end
    end
  end

  def test_project_with_preprocessing_for_missing_mock
    @c.with_context do
      Dir.chdir @proj_name do
        FileUtils.cp test_asset_path("tests_with_preprocessing/test/test_adc_hardwareB.c"), 'test/'
        FileUtils.cp test_asset_path("tests_with_preprocessing/src/adc_hardwareB.c"), 'src/'
        FileUtils.cp test_asset_path("tests_with_preprocessing/src/adc_hardwareB.h"), 'src/'
        FileUtils.cp test_asset_path("tests_with_preprocessing/src/adc_hardware_configuratorB.h"), 'src/'
        # 1 test case with a missing mocked function
        settings = { :project => { :use_test_preprocessor => :mocks }
                   }
        @c.merge_project_yml_for_test(settings)

        output = @c.ceedling_build_exec("test:adc_hardwareB")
        expect(@c.last_exit_status).to eq(1) # Failing build because of missing mock
        expect(output).to match(/(undeclared|undefined|implicit).+Adc_Reset/)
      end
    end
  end

  def test_project_with_preprocessing_all
    @c.with_context do
      Dir.chdir @proj_name do
        FileUtils.cp test_asset_path("tests_with_preprocessing/test/test_adc_hardwareC.c"), 'test/'
        FileUtils.cp test_asset_path("tests_with_preprocessing/src/adc_hardwareC.c"), 'src/'
        FileUtils.cp test_asset_path("tests_with_preprocessing/src/adc_hardwareC.h"), 'src/'
        FileUtils.cp test_asset_path("tests_with_preprocessing/src/adc_hardware_configuratorC.h"), 'src/'
        # 1 test case using 1 mock
        settings = { :project => { :use_test_preprocessor => :all },
                     :defines => { :test => ['PREPROCESSING_TESTS', 'PREPROCESSING_MOCKS'] }
                   }
        @c.merge_project_yml_for_test(settings)

        output = @c.ceedling_build_exec("test:adc_hardwareC")
        expect(@c.last_exit_status).to eq(0) # Successful build and tests
        expect(output).to match(/TESTED:\s+1/)
        expect(output).to match(/PASSED:\s+1/)
        expect(output).to match(/FAILED:\s+0/)
      end
    end
  end

  # A module splits its function declarations (same_dir_pairing_module_func.h, mocked by
  # this test) from its type declarations (same_dir_pairing_module.h, reached only
  # transitively via same_dir_pairing_other.h, never included directly by the test). All
  # of these files are colocated in the test's own directory, which is what exercises
  # GCC's same-directory quoted #include resolution during bare-includes extraction.
  # Auto source-pairing must not pull the real source implementing the type header's
  # like-named stem into this build alongside its mock of the differently-named header.
  def test_project_preprocessing_same_dir_mock_pairing
    @c.with_context do
      Dir.chdir @proj_name do
        FileUtils.cp test_asset_path("same_dir_pairing_module.h"), 'test/'
        FileUtils.cp test_asset_path("same_dir_pairing_module_func.h"), 'test/'
        FileUtils.cp test_asset_path("same_dir_pairing_module.c"), 'test/'
        FileUtils.cp test_asset_path("same_dir_pairing_other.h"), 'test/'
        FileUtils.cp test_asset_path("same_dir_pairing_other.c"), 'test/'
        FileUtils.cp test_asset_path("test_same_dir_pairing.c"), 'test/'

        settings = {
          :project => { :use_test_preprocessor => :all },
          :paths => {
            :source  => ['src/**', 'test/**'],
            :include => ['src/**', 'test/**']
          }
        }
        @c.merge_project_yml_for_test(settings)

        output = @c.ceedling_build_exec("test:same_dir_pairing")
        expect(@c.last_exit_status).to eq(0) # Successful build and tests
        expect(output).to match(/TESTED:\s+1/)
        expect(output).to match(/PASSED:\s+1/)
        expect(output).to match(/FAILED:\s+0/)
        expect(output).not_to match(/multiple definition|duplicate symbol/)
      end
    end
  end

  # A module header with both a plain (non-inline) function prototype and a `static
  # inline` function, with no paired .c source providing a body for the plain prototype
  # (so it exists only as a bare declaration, never a definition). MOCK_PARTIAL_ALL_MODULE()
  # must mock both functions, not just the one with a body.
  def test_project_partial_all_module_mocks_declaration_only_function
    @c.with_context do
      Dir.chdir @proj_name do
        FileUtils.cp test_asset_path("partial_all_module.h"), 'src/'
        FileUtils.cp test_asset_path("test_partial_all_module.c"), 'test/'

        settings = {
          :project => {
            :use_partials          => true,
            :use_test_preprocessor => :all
          }
        }
        @c.merge_project_yml_for_test(settings)

        output = @c.ceedling_build_exec("test:partial_all_module")
        expect(@c.last_exit_status).to eq(0) # Successful build and tests
        expect(output).to match(/TESTED:\s+1/)
        expect(output).to match(/PASSED:\s+1/)
        expect(output).to match(/FAILED:\s+0/)
      end
    end
  end

  # A project can use Partials for some modules while other, unrelated tests keep
  # mocking a plain `static inline` function through CMock's own :treat_inlines
  # option -- the two mechanisms don't need to agree project-wide, since each
  # mock's own configuration is independent of what any other test in the project
  # is doing.
  def test_project_partials_enabled_still_allows_plain_treat_inlines_mocking
    @c.with_context do
      Dir.chdir @proj_name do
        FileUtils.cp test_asset_path("partial_all_module.h"), 'src/'
        FileUtils.cp test_asset_path("test_partial_all_module.c"), 'test/'
        FileUtils.cp test_asset_path("plain_inline_module.h"), 'src/'
        FileUtils.cp test_asset_path("test_plain_inline_module.c"), 'test/'

        settings = {
          :project => {
            :use_partials          => true,
            :use_test_preprocessor => :all
          },
          :cmock => {
            :treat_inlines => :include
          }
        }
        @c.merge_project_yml_for_test(settings)

        output = @c.ceedling_build_exec("test:all")
        expect(@c.last_exit_status).to eq(0) # Successful build and tests
        expect(output).to match(/TESTED:\s+2/)
        expect(output).to match(/PASSED:\s+2/)
        expect(output).to match(/FAILED:\s+0/)
      end
    end
  end

  def test_project_fail
    @c.with_context do
      Dir.chdir @proj_name do
        FileUtils.cp test_asset_path("example_file.h"), 'src/'
        FileUtils.cp test_asset_path("example_file.c"), 'src/'
        FileUtils.cp test_asset_path("test_example_file.c"), 'test/'

        output = @c.ceedling_build_exec("test:all")
        expect(@c.last_exit_status).to eq(1) # Since a test fails, we return error here
        expect(output).to match(/TESTED:\s+\d/)
        expect(output).to match(/PASSED:\s+\d/)
        expect(output).to match(/FAILED:\s+\d/)
        expect(output).to match(/IGNORED:\s+\d/)
      end
    end
  end

  def test_project_fail_alias
    @c.with_context do
      Dir.chdir @proj_name do
        FileUtils.cp test_asset_path("example_file.h"), 'src/'
        FileUtils.cp test_asset_path("example_file.c"), 'src/'
        FileUtils.cp test_asset_path("test_example_file.c"), 'test/'

        output = @c.ceedling_build_exec("test")
        expect(@c.last_exit_status).to eq(1) # Since a test fails, we return error here
        expect(output).to match(/TESTED:\s+\d/)
        expect(output).to match(/PASSED:\s+\d/)
        expect(output).to match(/FAILED:\s+\d/)
        expect(output).to match(/IGNORED:\s+\d/)
      end
    end
  end

  def test_project_fail_default
    @c.with_context do
      Dir.chdir @proj_name do
        FileUtils.cp test_asset_path("example_file.h"), 'src/'
        FileUtils.cp test_asset_path("example_file.c"), 'src/'
        FileUtils.cp test_asset_path("test_example_file.c"), 'test/'

        output = @c.ceedling_build_exec
        expect(@c.last_exit_status).to eq(1) # Since a test fails, we return error here
        expect(output).to match(/TESTED:\s+\d/)
        expect(output).to match(/PASSED:\s+\d/)
        expect(output).to match(/FAILED:\s+\d/)
        expect(output).to match(/IGNORED:\s+\d/)
      end
    end
  end

  def test_project_with_compile_error
    @c.with_context do
      Dir.chdir @proj_name do
        FileUtils.cp test_asset_path("example_file.h"), 'src/'
        FileUtils.cp test_asset_path("example_file.c"), 'src/'
        FileUtils.cp test_asset_path("test_nosanitize_boom.c"), 'test/'

        output = @c.ceedling_build_exec("test:all")
        expect(@c.last_exit_status).to eq(1) # Since a test explodes, we return error here
        expect(output).to match(/(?:ERROR: Ceedling Failed)|(?:Ceedling could not complete operations because of errors)/)
      end
    end
  end

  def test_project_with_both_mock_and_real_header
    @c.with_context do
      Dir.chdir @proj_name do
        FileUtils.cp test_asset_path("example_file.h"), 'src/'
        FileUtils.cp test_asset_path("example_file.c"), 'src/'
        FileUtils.cp test_asset_path("example_file_call.h"), 'src/'
        FileUtils.cp test_asset_path("example_file_call.c"), 'src/'
        FileUtils.cp test_asset_path("test_example_file_with_mock.c"), 'test/'

        output = @c.ceedling_build_exec
        expect(@c.last_exit_status).to eq(0) # Since a test either passed or was ignored, we return success here
        expect(output).to match(/TESTED:\s+\d/)
        expect(output).to match(/PASSED:\s+\d/)
        expect(output).to match(/FAILED:\s+\d/)
        expect(output).to match(/IGNORED:\s+\d/)
      end
    end
  end

  def report_tests_raw_output_log_plugin
    @c.with_context do
      Dir.chdir @proj_name do
        FileUtils.cp test_asset_path("example_file.h"), 'src/'
        FileUtils.cp test_asset_path("example_file.c"), 'src/'
        FileUtils.cp test_asset_path("test_example_file_verbose.c"), 'test/'

        @c.uncomment_project_yml_option_for_test('- report_tests_raw_output_log')

        output = @c.ceedling_build_exec("test:all")
        expect(@c.last_exit_status).to eq(0) # Since a test either pass or are ignored, we return success here
        expect(output).to match(/TESTED:\s+\d/)
        expect(output).to match(/PASSED:\s+\d/)
        expect(output).to match(/FAILED:\s+\d/)
        expect(output).to match(/IGNORED:\s+\d/)
        expect(File.exist?("build/artifacts/test/test/test_example_file_verbose.raw.log")).to eq true
      end
    end
  end

  def application_commands_help
    @c.with_context do
      # notice we don't change directory into the project
      output = @c.ceedling_appcmd_exec("help")
      expect(@c.last_exit_status).to eq(0)
      expect(output).to match(/ceedling example/i)
      expect(output).to match(/ceedling new/i)
      expect(output).to match(/ceedling upgrade/i)
      expect(output).to match(/ceedling version/i)
    end
  end

  def project_build_tasks_plugins_help
    @c.with_context do
      Dir.chdir @proj_name do
        output = @c.ceedling_appcmd_exec("help")
        expect(@c.last_exit_status).to eq(0)
        expect(output).to match(/ceedling clean/i)
        expect(output).to match(/ceedling clobber/i)
        expect(output).to match(/ceedling module:create/i)
        expect(output).to match(/ceedling module:destroy/i)
        expect(output).to match(/ceedling summary/i)
        expect(output).to match(/ceedling test:\*/i)
        expect(output).to match(/ceedling test:all/i)
        expect(output).to match(/ceedling version/i)
      end
    end
  end

  def run_single_test_with_full_name_filter
    @c.with_context do
      Dir.chdir @proj_name do
        FileUtils.cp test_asset_path("example_file.h"), 'src/'
        FileUtils.cp test_asset_path("example_file.c"), 'src/'
        FileUtils.cp test_asset_path("test_example_file_success.c"), 'test/'

        output = @c.ceedling_build_exec("test:test_example_file_success --test_case=test_add_numbers_adds_numbers")

        expect(@c.last_exit_status).to eq(0) # Since a test either pass or are ignored, we return success here
        expect(output).to match(/TESTED:\s+1/)
        expect(output).to match(/PASSED:\s+1/)
        expect(output).to match(/FAILED:\s+0/)
        expect(output).to match(/IGNORED:\s+0/)
      end
    end
  end

  def run_single_test_with_partial_name_filter
    @c.with_context do
      Dir.chdir @proj_name do
        FileUtils.cp test_asset_path("example_file.h"), 'src/'
        FileUtils.cp test_asset_path("example_file.c"), 'src/'
        FileUtils.cp test_asset_path("test_example_file_success.c"), 'test/'

        output = @c.ceedling_build_exec("test:test_example_file_success --test_case=_adds_numbers")

        expect(@c.last_exit_status).to eq(0) # Since a test either pass or are ignored, we return success here
        expect(output).to match(/TESTED:\s+1/)
        expect(output).to match(/PASSED:\s+1/)
        expect(output).to match(/FAILED:\s+0/)
        expect(output).to match(/IGNORED:\s+0/)
      end
    end
  end

  def no_tests_run_when_filter_matches_nothing
    @c.with_context do
      Dir.chdir @proj_name do
        FileUtils.cp test_asset_path("example_file.h"), 'src/'
        FileUtils.cp test_asset_path("example_file.c"), 'src/'
        FileUtils.cp test_asset_path("test_example_file_success.c"), 'test/'

        output = @c.ceedling_build_exec("test:test_example_file_success --test_case=zumzum")

        expect(@c.last_exit_status).to eq(0) # Since a test either pass or are ignored, we return success here
        expect(output).to match(/No tests executed./)
      end
    end
  end

  def no_tests_run_when_filter_and_exclusion_cancel
    @c.with_context do
      Dir.chdir @proj_name do
        FileUtils.cp test_asset_path("example_file.h"), 'src/'
        FileUtils.cp test_asset_path("example_file.c"), 'src/'
        FileUtils.cp test_asset_path("test_example_file_success.c"), 'test/'

        output = @c.ceedling_build_exec("test:test_example_file_success --test_case=_adds_numbers --exclude_test_case=_adds_numbers")

        expect(@c.last_exit_status).to eq(0) # Since a test either pass or are ignored, we return success here
        expect(output).to match(/No tests executed./)
      end
    end
  end

  def exclusion_filter_leaves_one_test_case
    @c.with_context do
      Dir.chdir @proj_name do
        FileUtils.cp test_asset_path("example_file.h"), 'src/'
        FileUtils.cp test_asset_path("example_file.c"), 'src/'
        FileUtils.cp test_asset_path("test_example_file_success.c"), 'test/'

        output = @c.ceedling_build_exec("test:all --exclude_test_case=test_add_numbers_adds_numbers")

        expect(@c.last_exit_status).to eq(0) # Since a test either pass or are ignored, we return success here
        expect(output).to match(/TESTED:\s+1/)
        expect(output).to match(/PASSED:\s+0/)
        expect(output).to match(/FAILED:\s+0/)
        expect(output).to match(/IGNORED:\s+1/)
      end
    end
  end

  def run_one_test_case_with_name_filter
    @c.with_context do
      Dir.chdir @proj_name do
        FileUtils.cp test_asset_path("example_file.h"), 'src/'
        FileUtils.cp test_asset_path("example_file.c"), 'src/'
        FileUtils.cp test_asset_path("test_example_file_success.c"), 'test/'

        output = @c.ceedling_build_exec("test:test_example_file_success --test_case=_adds_numbers")

        expect(@c.last_exit_status).to eq(0) # Since a test either pass or are ignored, we return success here
        expect(output).to match(/TESTED:\s+1/)
        expect(output).to match(/PASSED:\s+1/)
        expect(output).to match(/FAILED:\s+0/)
        expect(output).to match(/IGNORED:\s+0/)
      end
    end
  end


  # Validates that a crash with :use_backtrace => :none reports "Test Executable Crashed"
  # in Ceedling output and returns a failing exit code.
  # Uses a SIGSEGV (null-pointer dereference) crash.
  def crash_none_reports_executable_crashed
    @c.with_context do
      Dir.chdir @proj_name do
        FileUtils.cp test_asset_path("example_file.h"), 'src/'
        FileUtils.cp test_asset_path("example_file.c"), 'src/'
        FileUtils.cp test_asset_path("test_nosanitize_crash_sigsegv.c"), 'test/'

        @c.merge_project_yml_for_test({:project => { :use_backtrace => :none }})

        output = @c.ceedling_build_exec("test:all")
        expect(@c.last_exit_status).to eq(1) # Test should fail because of crash
        expect(output).to match(/Test Executable Crashed/i)
        expect(output).to match(/Unit test failures/)
      end
    end
  end

  # Validates that a crash with :use_backtrace => :none writes a .fail results file
  # containing the crashed test case name and crash location.
  # Uses a SIGSEGV (null-pointer dereference) crash.
  def crash_none_writes_fail_results_file
    @c.with_context do
      Dir.chdir @proj_name do
        FileUtils.cp test_asset_path("example_file.h"), 'src/'
        FileUtils.cp test_asset_path("example_file.c"), 'src/'
        FileUtils.cp test_asset_path("test_nosanitize_crash_sigsegv.c"), 'test/'

        @c.merge_project_yml_for_test({:project => { :use_backtrace => :none }})

        output = @c.ceedling_build_exec("test:all")
        expect(@c.last_exit_status).to eq(1) # Test should fail because of crash
        expect(output).to match(/Test Executable Crashed/i)
        expect(output).to match(/Unit test failures/)
        expect(File.exist?('./build/test/results/test/test_nosanitize_crash_sigsegv.fail')).to be(true)
        # Without backtraces the whole executable crashed, so every case fails as a crash at its own line
        results = yaml_wrapper_for_test.load('./build/test/results/test/test_nosanitize_crash_sigsegv.fail')
        crashed = results[:failures].find { |failure| failure[:test] == 'test_add_numbers_will_fail' }
        expect(crashed).to include(message: 'Test executable crashed')
        expect(crashed[:line]).to be > 0
      end
    end
  end

  # Validates that :use_backtrace => :gdb runs all test cases, identifies the crashing
  # one (SIGSEGV from null-pointer dereference), writes a gdb log file, and includes
  # a log path reference in Ceedling output.
  def crash_gdb_sigsegv_all_test_cases
    @c.with_context do
      Dir.chdir @proj_name do
        FileUtils.cp test_asset_path("example_file.h"), 'src/'
        FileUtils.cp test_asset_path("example_file.c"), 'src/'
        FileUtils.cp test_asset_path("test_nosanitize_crash_sigsegv.c"), 'test/'

        @c.merge_project_yml_for_test({:project => { :use_backtrace => :gdb }})

        output = @c.ceedling_build_exec("test:all")
        expect(@c.last_exit_status).to eq(1) # Test should fail because of crash
        expect(output).to match(/Test Case Crashed/i)
        expect(output).to match(/Unit test failures/)
        expect(File.exist?('./build/test/results/test/test_nosanitize_crash_sigsegv.fail')).to be(true)
        output_rd = read_spec_file('./build/test/results/test/test_nosanitize_crash_sigsegv.fail')
        expect(output_rd).to match(/Test case crashed/)
        expect(output_rd).to match(/SIGSEGV/i)
        expect(output).to match(/TESTED:\s+2/)
        expect(output).to match(/PASSED:\s+(?:0|1)/)
        expect(output).to match(/FAILED:\s+(?:1|2)/)
        expect(output).to match(/IGNORED:\s+0/)
        log_path = './build/logs/test/test/test_nosanitize_crash_sigsegv/test_add_numbers_will_fail.gdb.log'
        expect(File.exist?(log_path)).to be(true)
        expect(read_spec_file(log_path)).to match(/SIGSEGV|Segmentation fault/i)
        expect(output).to match(/test_add_numbers_will_fail\.gdb\.log/)
      end
    end
  end

  # Validates that :use_backtrace => :gdb respects --test_case filter, running only
  # the named crashing test case (SIGSEGV) and writing a gdb log for it.
  def crash_gdb_sigsegv_targets_test_case_filter
    @c.with_context do
      Dir.chdir @proj_name do
        FileUtils.cp test_asset_path("example_file.h"), 'src/'
        FileUtils.cp test_asset_path("example_file.c"), 'src/'
        FileUtils.cp test_asset_path("test_nosanitize_crash_sigsegv.c"), 'test/'

        @c.merge_project_yml_for_test({:project => { :use_backtrace => :gdb }})

        output = @c.ceedling_build_exec("test:all --test_case=test_add_numbers_will_fail")
        expect(@c.last_exit_status).to eq(1) # Test should fail because of crash
        expect(output).to match(/Test Case Crashed/i)
        expect(output).to match(/Unit test failures/)
        expect(File.exist?('./build/test/results/test/test_nosanitize_crash_sigsegv.fail')).to be(true)
        output_rd = read_spec_file('./build/test/results/test/test_nosanitize_crash_sigsegv.fail')
        expect(output_rd).to match(/Test case crashed/)
        expect(output_rd).to match(/SIGSEGV/i)
        expect(output).to match(/TESTED:\s+1/)
        expect(output).to match(/PASSED:\s+(?:0|1)/)
        expect(output).to match(/FAILED:\s+(?:1|2)/)
        expect(output).to match(/IGNORED:\s+0/)
        log_path = './build/logs/test/test/test_nosanitize_crash_sigsegv/test_add_numbers_will_fail.gdb.log'
        expect(File.exist?(log_path)).to be(true)
        expect(read_spec_file(log_path)).to match(/SIGSEGV|Segmentation fault/i)
        expect(output).to match(/test_add_numbers_will_fail\.gdb\.log/)
      end
    end
  end

  # Validates that :use_backtrace => :gdb respects --exclude_test_case filter, running
  # only the crashing test case (SIGSEGV) after the passing one is excluded, and writing a gdb log.
  def crash_gdb_sigsegv_excludes_test_case_filter
    @c.with_context do
      Dir.chdir @proj_name do
        FileUtils.cp test_asset_path("example_file.h"), 'src/'
        FileUtils.cp test_asset_path("example_file.c"), 'src/'
        FileUtils.cp test_asset_path("test_nosanitize_crash_sigsegv.c"), 'test/'

        @c.merge_project_yml_for_test({:project => { :use_backtrace => :gdb }})

        output = @c.ceedling_build_exec("test:all --exclude_test_case=add_numbers_adds_numbers")
        expect(@c.last_exit_status).to eq(1) # Test should fail because of crash
        expect(output).to match(/Test Case Crashed/i)
        expect(output).to match(/Unit test failures/)
        expect(File.exist?('./build/test/results/test/test_nosanitize_crash_sigsegv.fail')).to be(true)
        output_rd = read_spec_file('./build/test/results/test/test_nosanitize_crash_sigsegv.fail')
        expect(output_rd).to match(/Test case crashed/)
        expect(output_rd).to match(/SIGSEGV/i)
        expect(output).to match(/TESTED:\s+1/)
        expect(output).to match(/PASSED:\s+(?:0|1)/)
        expect(output).to match(/FAILED:\s+(?:1|2)/)
        expect(output).to match(/IGNORED:\s+0/)
        log_path = './build/logs/test/test/test_nosanitize_crash_sigsegv/test_add_numbers_will_fail.gdb.log'
        expect(File.exist?(log_path)).to be(true)
        expect(read_spec_file(log_path)).to match(/SIGSEGV|Segmentation fault/i)
        expect(output).to match(/test_add_numbers_will_fail\.gdb\.log/)
      end
    end
  end

  # Validates that :use_backtrace => :gdb handles a SIGABRT crash from assert(0),
  # surfacing the assertion expression (not bare "Aborted") in the crash summary,
  # writing a gdb log containing the raw gdb output, and including a log path reference
  # in Ceedling output. This is the core gdb-mode regression test for issue #1038.
  def crash_gdb_sigabrt_assert_failure
    @c.with_context do
      Dir.chdir @proj_name do
        FileUtils.cp test_asset_path("example_file.h"), 'src/'
        FileUtils.cp test_asset_path("example_file.c"), 'src/'
        FileUtils.cp test_asset_path("test_nosanitize_crash_assert.c"), 'test/'

        @c.merge_project_yml_for_test({:project => { :use_backtrace => :gdb }})

        output = @c.ceedling_build_exec("test:all")
        expect(@c.last_exit_status).to eq(1)
        expect(output).to match(/Test Case Crashed/i)
        expect(output).to match(/Unit test failures/)
        expect(output).to match(/SIGABRT/i)
        expect(output).to match(/Assertion/i)
        log_path = './build/logs/test/test/test_nosanitize_crash_assert/test_add_numbers_triggers_assert.gdb.log'
        expect(File.exist?(log_path)).to be(true)
        # Windwos gdb output for an assertion failure can be quite different from Linux.
        # Windows gdb reports do not seem to cite the signal "SIGABRT" and may be quite brief,
        # only citing an assertion failure.
        #
        # A bare "assert" alternative here is a false-positive trap: this test case's own
        # name is `test_add_numbers_triggers_assert`, and do_gdb writes that name into the
        # log's own header line regardless of whether gdb produced anything useful. A gdb
        # that cannot attach at all (e.g. lost macOS codesigning trust) writes a log whose
        # only "assert" is that header -- matching a bare substring and passing this
        # assertion despite gdb reporting nothing real. Requiring "fail" near "Assertion"
        # anchors the match to an actual assertion-failure report instead.
        expect(read_spec_file(log_path)).to match(/SIGABRT|Aborted|Assertion.{0,100}fail/i)
        expect(output).to match(/test_add_numbers_triggers_assert\.gdb\.log/)
        expect(output).to match(/TESTED:\s+2/)
        expect(output).to match(/FAILED:\s+(?:1|2)/)
        expect(output).to match(/IGNORED:\s+0/)
      end
    end
  end

  # Validates that :use_backtrace => :simple runs each test case individually,
  # identifies the crashing one (SIGSEGV from null-pointer dereference), and reports
  # it as a per-test-case failure rather than a whole-executable crash.
  def crash_simple_sigsegv_all_test_cases
    @c.with_context do
      Dir.chdir @proj_name do
        FileUtils.cp test_asset_path("example_file.h"), 'src/'
        FileUtils.cp test_asset_path("example_file.c"), 'src/'
        FileUtils.cp test_asset_path("test_nosanitize_crash_sigsegv.c"), 'test/'

        @c.merge_project_yml_for_test({:project => { :use_backtrace => :simple }})

        output = @c.ceedling_build_exec("test:all")
        expect(@c.last_exit_status).to eq(1)
        expect(output).to match(/Test Case Crashed/i)
        expect(output).to match(/Unit test failures/)
        expect(output).to match(/TESTED:\s+2/)
        expect(output).to match(/FAILED:\s+(?:1|2)/)
        expect(output).to match(/IGNORED:\s+0/)
      end
    end
  end

  # Validates that :use_backtrace => :simple captures the glibc assertion message written
  # to stderr before SIGABRT and includes it in the Ceedling crash report output.
  # This is the core simple-mode regression test for issue #1038.
  def crash_simple_sigabrt_assert_failure
    @c.with_context do
      Dir.chdir @proj_name do
        FileUtils.cp test_asset_path("example_file.h"), 'src/'
        FileUtils.cp test_asset_path("example_file.c"), 'src/'
        FileUtils.cp test_asset_path("test_nosanitize_crash_assert.c"), 'test/'

        @c.merge_project_yml_for_test({:project => { :use_backtrace => :simple }})

        output = @c.ceedling_build_exec("test:all")
        expect(@c.last_exit_status).to eq(1)
        expect(output).to match(/Test Case Crashed/i)
        expect(output).to match(/Unit test failures/)
        # glibc assertion diagnostic written to stderr must appear in Ceedling output
        expect(output).to match(/Assertion.*failed/i)
        expect(output).to match(/TESTED:\s+2/)
        expect(output).to match(/FAILED:\s+(?:1|2)/)
        expect(output).to match(/IGNORED:\s+0/)
      end
    end
  end

  # Regression test for issue #1185: a parameterized test (TEST_CASE) defined after a
  # crashing test in the same file must still report its own real PASS results instead
  # of being swept up as "crashed" alongside the actual crash. Uses :use_backtrace => :simple
  # (Ceedling's default), which is the mode in which the bug was reported.
  def crash_simple_sigsegv_with_parameterized_test
    @c.with_context do
      Dir.chdir @proj_name do
        FileUtils.cp test_asset_path("example_file.h"), 'src/'
        FileUtils.cp test_asset_path("example_file.c"), 'src/'
        FileUtils.cp test_asset_path("test_nosanitize_crash_sigsegv_with_param.c"), 'test/'

        @c.merge_project_yml_for_test({
          :project => { :use_backtrace => :simple },
          :unity   => { :use_param_tests => true }
        })

        output = @c.ceedling_build_exec("test:all")
        expect(@c.last_exit_status).to eq(1) # Test should fail because of crash
        expect(output).to match(/Unit test failures/)
        # 1 crashing test + 3 parameterized cases
        expect(output).to match(/TESTED:\s+4/)
        expect(output).to match(/PASSED:\s+3/)
        expect(output).to match(/FAILED:\s+1/)
        expect(output).to match(/IGNORED:\s+0/)

        result_file = './build/test/results/test/test_nosanitize_crash_sigsegv_with_param.fail'
        expect(File.exist?(result_file)).to be(true)
        results = yaml_wrapper_for_test.load(result_file)

        # Only the truly crashing test is reported as a failure/crash
        expect(results[:failures].map { |f| f[:test] }).to eq(['test_add_numbers_will_fail'])
        expect(results[:failures].first[:message]).to match(/Test case crashed/)

        # Each parameterized case reports its own real (passing) result, by name, not a crash
        expect(results[:successes].map { |s| s[:test] }).to contain_exactly(
          'test_difference_between_numbers_is_correct(5, 3, 2)',
          'test_difference_between_numbers_is_correct(10, 4, 6)',
          'test_difference_between_numbers_is_correct(0, 0, 0)'
        )
      end
    end
  end

  # Same regression coverage as `crash_simple_sigsegv_with_parameterized_test`, but for
  # :use_backtrace => :gdb: confirms gdb-based isolation also correctly distinguishes the
  # crashing test from the unrelated parameterized test, and still attributes the crash to
  # the correct source line (exercising the gdb crash-frame symbol matching fix).
  def crash_gdb_sigsegv_with_parameterized_test
    @c.with_context do
      Dir.chdir @proj_name do
        FileUtils.cp test_asset_path("example_file.h"), 'src/'
        FileUtils.cp test_asset_path("example_file.c"), 'src/'
        FileUtils.cp test_asset_path("test_nosanitize_crash_sigsegv_with_param.c"), 'test/'

        @c.merge_project_yml_for_test({
          :project => { :use_backtrace => :gdb },
          :unity   => { :use_param_tests => true }
        })

        output = @c.ceedling_build_exec("test:all")
        expect(@c.last_exit_status).to eq(1) # Test should fail because of crash
        expect(output).to match(/Unit test failures/)
        expect(output).to match(/TESTED:\s+4/)
        expect(output).to match(/PASSED:\s+3/)
        expect(output).to match(/FAILED:\s+1/)
        expect(output).to match(/IGNORED:\s+0/)

        result_file = './build/test/results/test/test_nosanitize_crash_sigsegv_with_param.fail'
        expect(File.exist?(result_file)).to be(true)
        results = yaml_wrapper_for_test.load(result_file)

        # Only the truly crashing test is reported as a failure/crash
        expect(results[:failures].map { |f| f[:test] }).to eq(['test_add_numbers_will_fail'])
        expect(results[:failures].first[:message]).to match(/Test case crashed/)
        expect(results[:failures].first[:message]).to match(/SIGSEGV/i)

        # Each parameterized case reports its own real (passing) result, by name, not a crash
        expect(results[:successes].map { |s| s[:test] }).to contain_exactly(
          'test_difference_between_numbers_is_correct(5, 3, 2)',
          'test_difference_between_numbers_is_correct(10, 4, 6)',
          'test_difference_between_numbers_is_correct(0, 0, 0)'
        )

        log_path = './build/logs/test/test/test_nosanitize_crash_sigsegv_with_param/test_add_numbers_will_fail.gdb.log'
        expect(File.exist?(log_path)).to be(true)
        expect(read_spec_file(log_path)).to match(/SIGSEGV|Segmentation fault/i)
      end
    end
  end

  # Validates the inverse of the other five gdb system tests: when gdb is
  # installed but cannot actually attach to a process (the exact macOS
  # codesigning-trust-loss scenario those five tests gate around and skip on),
  # Ceedling detects this at build startup and automatically falls back to
  # :simple backtraces rather than leaving :use_backtrace: :gdb configured but
  # non-functional. See ConfiguratorSetup#validate_gdb_attach_capability.
  def crash_gdb_hobbled_falls_back_to_simple
    @c.with_context do
      Dir.chdir @proj_name do
        FileUtils.cp test_asset_path("example_file.h"), 'src/'
        FileUtils.cp test_asset_path("example_file.c"), 'src/'
        FileUtils.cp test_asset_path("test_nosanitize_crash_sigsegv.c"), 'test/'

        @c.merge_project_yml_for_test({:project => { :use_backtrace => :gdb }})

        output = @c.ceedling_build_exec("test:all")
        expect(@c.last_exit_status).to eq(1) # Test should fail because of crash

        # Ceedling detected the hobbled gdb and downgraded automatically
        expect(output).to match(/:use_backtrace.*is `:gdb`/)
        expect(output).to match(/could not attach to a probe process/i)
        expect(output).to match(/Ceedling uses `:simple` for this run/)

        # The crash is reported the :simple way, not the :gdb way
        expect(output).to match(/Test Case Crashed/i)
        expect(output).to match(/Unit test failures/)
        expect(output).to match(/TESTED:\s+2/)
        expect(output).to match(/FAILED:\s+(?:1|2)/)
        expect(output).to match(/IGNORED:\s+0/)

        # do_gdb never ran, so no .gdb.log was ever written
        expect(Dir.glob('./build/logs/**/*.gdb.log')).to be_empty
      end
    end
  end

  # Regression test for issue #1198: a custom :test_fixture tool (e.g. a wrapper
  # enabling a sanitizer's halt-on-error) can correctly detect a crash on the main run,
  # only for that crash to be silently overwritten by a :simple backtrace diagnostic
  # retry that runs through a *different*, independently-configured tool
  # (test_fixture_simple_backtrace) and behaves differently there -- legitimately
  # passing in that other environment. fake_crash_test_fixture.rb reproduces the
  # mismatch without needing a real sanitizer: it always exits nonzero without ever
  # running the real, bug-free test executable it's given, while the unmodified default
  # backtrace retry tool runs that same executable directly and passes.
  def crash_simple_diagnostic_retry_disagrees_with_main_fixture
    @c.with_context do
      Dir.chdir @proj_name do
        FileUtils.cp test_asset_path("example_file.h"), 'src/'
        FileUtils.cp test_asset_path("example_file.c"), 'src/'
        FileUtils.cp test_asset_path("test_example_file_success.c"), 'test/'
        FileUtils.cp test_asset_path("fake_crash_test_fixture.rb"), 'test/'

        @c.merge_project_yml_for_test({
          :project => { :use_backtrace => :simple },
          :tools   => {
            :test_fixture => {
              :executable => RbConfig.ruby,
              :arguments  => ['test/fake_crash_test_fixture.rb']
            }
          }
        })

        output = @c.ceedling_build_exec("test:all")
        expect(@c.last_exit_status).not_to eq(0)
        expect(output).to match(/Unit test failures/)
        expect(output).not_to match(/PASSED:\s+1/)
      end
    end
  end

  # Same regression coverage as crash_simple_diagnostic_retry_disagrees_with_main_fixture
  # above, but with a real UBSan-triggered crash (matching issue #1198's own
  # reproduction exactly) instead of the portable simulated fixture. UBSan doesn't
  # produce an OS-level crash signal the way a segfault does -- run_with_ubsan.rb's
  # halt_on_error setting is what turns the undefined behavior into a hard stop, and
  # only the main :test_fixture invocation goes through that wrapper. Requires a Linux
  # gcc toolchain with -fsanitize=undefined support -- see "requires gcc with UBSan".
  def crash_simple_ubsan_diagnostic_retry_disagrees_with_main_fixture
    @c.with_context do
      Dir.chdir @proj_name do
        FileUtils.cp test_asset_path("test_nosanitize_ub_shift_overflow.c"), 'test/'
        FileUtils.cp test_asset_path("run_with_ubsan.rb"), 'test/'

        @c.merge_project_yml_for_test({
          :project => { :use_backtrace => :simple },
          :flags   => {
            :test => {
              :compile => { '*' => ['-fsanitize=undefined'] },
              :link    => { '*' => ['-fsanitize=undefined'] }
            }
          },
          :tools => {
            :test_fixture => {
              :executable => RbConfig.ruby,
              :arguments  => ['test/run_with_ubsan.rb', '${1}']
            }
          }
        })

        output = @c.ceedling_build_exec("test:all")
        expect(@c.last_exit_status).not_to eq(0)
        expect(output).to match(/Unit test failures/)
        expect(output).not_to match(/PASSED:\s+1/)
      end
    end
  end

  def project_with_test_file_directly_including_source_file
    @c.with_context do
      Dir.chdir @proj_name do
        FileUtils.cp test_asset_path("example_file_with_statics.c"), 'src/'
        FileUtils.cp test_asset_path("test_example_file_source_include.c"), 'test/'

        output = @c.ceedling_build_exec
        expect(@c.last_exit_status).to eq(0)
        expect(output).to match(/TESTED:\s+\d/)
        expect(output).to match(/PASSED:\s+\d/)
        expect(output).to match(/FAILED:\s+\d/)
        expect(output).to match(/IGNORED:\s+\d/)
      end
    end
  end

  def space_between_hash_and_include_is_valid
    # test case cover issue described in https://github.com/ThrowTheSwitch/Ceedling/issues/588
    @c.with_context do
      Dir.chdir @proj_name do
        FileUtils.cp test_asset_path("example_file.h"), 'src/'
        FileUtils.cp test_asset_path("example_file.c"), 'src/'
        FileUtils.cp test_asset_path('test_example_file_success.c'), 'test/'

        add_line = false
        updated_test_file = []
        read_spec_file(File.join('test','test_example_file_success.c')).split("\n").each do |line|
          if /#include "unity.h"/.match?(line)
            add_line = true
            updated_test_file.append(line)
          else
            if add_line
              updated_test_file.append('# include "unity.h"')
              add_line = false
            end
            updated_test_file.append(line)
          end
        end

        File.write(File.join('test','test_example_file_success.c'), updated_test_file.join("\n"), mode: 'w')

        output = @c.ceedling_build_exec
        expect(@c.last_exit_status).to eq(0) # Since a test either pass or are ignored, we return success here
        expect(output).to match(/TESTED:\s+\d/)
        expect(output).to match(/PASSED:\s+\d/)
        expect(output).to match(/FAILED:\s+\d/)
        expect(output).to match(/IGNORED:\s+\d/)
      end
    end
  end
end
