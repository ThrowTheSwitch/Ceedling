# =========================================================================
#   Ceedling - Test-Centered Build System for C
#   ThrowTheSwitch.org
#   Copyright (c) 2010-26 Mike Karlesky, Mark VanderVoord, & Greg Williams
#   SPDX-License-Identifier: MIT
# =========================================================================

require 'spec_system_helper'

# End-to-end coverage of DependencyTracker's integration into the real test-build
# pipeline (content-hash-based rebuild staleness -- see lib/ceedling/dependencies/).
# Unlike the module-level specs in spec/integration/dependencies/, these exercise the
# actual `ceedling` CLI against a real example project on disk, asserting on the
# presence/absence of "Compiling"/"Linking"/"Running" activity in real build output
# across a *sequence* of invocations against the *same* project directory -- proving
# a target was genuinely skipped, not merely that the build succeeded.
#
# Assertions anchor "Compiling"/"Linking"/"Running" matches to the start of a line
# (`/^Compiling /` etc.): at --verbosity=debug Ceedling's own output is large enough
# that these words turn up incidentally elsewhere (vendor file comments, help text,
# unrelated progress messages) -- an unanchored substring match produces false
# positives having nothing to do with an actual build step running.
#
# Each scenario appends a real, compiled-byte-changing statement to a source file
# rather than just touching it or adding a comment: a compiler is free to produce
# byte-identical output for a whitespace- or comment-only edit, so asserting on
# those would make these tests flaky/compiler-dependent. A `volatile int`
# declaration inside a function body (or a new function prototype at file scope,
# for header-only scenarios) is used specifically because it reliably shows up in
# compiled output across toolchains.
ceedling_system_tests do
  include_context "a deployed ceedling gem"

  # Inserts a real statement as the first line of a test file's setUp() body --
  # a functional change guaranteed to alter that test's compiled object, unlike
  # a comment or whitespace-only edit. Works whether setUp()'s existing body is
  # empty (standard Ceedling/Unity boilerplate) or not.
  def probe_test_file!(relative_path)
    content = read_spec_file(relative_path)
    replaced = content.sub!(/(void setUp\(void\)\s*\{\n)/) { "#{Regexp.last_match(1)}  volatile int __ceedling_delta_probe = 1;\n" }
    raise "probe_test_file!: could not find setUp() in #{relative_path}" if replaced.nil?
    File.write(relative_path, content)
  end

  # Adds a new function prototype to a shared header, ahead of its include guard's
  # #endif -- a real content change to the header itself (affecting every source
  # file that #includes it) without needing a corresponding definition. Matches
  # both a trailing `// GUARD` and `/* GUARD */` comment on the #endif line.
  def probe_header!(relative_path)
    content = read_spec_file(relative_path)
    content.sub!(/#endif\s*(\/\/[^\n]*|\/\*.*?\*\/)?\s*\z/) { "void __ceedling_delta_probe(void);\n\n#{Regexp.last_match(0)}" }
    File.write(relative_path, content)
  end

  # Inserts a real statement as the first line of a named function's body in a
  # plain source file -- the same kind of functional, compiled-byte-changing
  # edit as probe_test_file!, but targeting an arbitrary function rather than
  # the fixed setUp() convention.
  def probe_source_file!(relative_path, function_name)
    content = read_spec_file(relative_path)
    replaced = content.sub!(/(#{Regexp.escape(function_name)}\([^)]*\)\s*\{\n)/) { "#{Regexp.last_match(1)}  volatile int __ceedling_delta_probe = 1;\n" }
    raise "probe_source_file!: could not find #{function_name}(...) in #{relative_path}" if replaced.nil?
    File.write(relative_path, content)
  end

  # Has `source` read a value from a header, then builds without the #include, which fails, and
  # with it again. Returns the output of the builds after that: one with nothing changed, and
  # one after a change to the header.
  def rebuild_after_missing_include(task, source)
    original = read_spec_file(source)
    with     = "#include \"delta_value.h\"\nint ceedling_delta_value = DELTA_VALUE;\n#{original}"
    header   = File.join(File.dirname(source), 'delta_value.h')

    File.write(header, "#define DELTA_VALUE 1\n")
    File.write(source, with)
    @c.ceedling_build_exec(task)
    expect(@c.last_exit_status).to eq(0)

    File.write(source, with.lines.drop(1).join)
    expect(@c.ceedling_build_exec(task)).to match(/DELTA_VALUE/)
    expect(@c.last_exit_status).to_not eq(0)

    File.write(source, with)
    @c.ceedling_build_exec(task)
    unchanged = @c.ceedling_build_exec(task)
    File.write(header, "#define DELTA_VALUE 2\n")
    return unchanged, @c.ceedling_build_exec(task)
  end

  describe "Delta builds: incremental rebuild staleness tracking (temp_sensor)" do
    before do
      @c.with_context do
        output = @c.ceedling_appcmd_exec("example temp_sensor")
        expect(output).to match(/created/)
      end
    end

    it "skips recompiling, relinking, and rerunning everything on an immediate rebuild with no changes, but still reports every test's cached result" do
      @c.with_context do
        Dir.chdir "temp_sensor" do
          baseline = @c.ceedling_build_exec("test:all")
          expect(baseline).to match(/TESTED:\s+86/)
          expect(baseline).to match(/PASSED:\s+86/)

          rebuild = @c.ceedling_build_exec("test:all")
          expect(rebuild).to_not match(/^Compiling /)
          expect(rebuild).to_not match(/^Linking /)
          expect(rebuild).to_not match(/^Running /)

          # Nothing needed rebuilding, but every test's cached result is still
          # reported in this same run's own summary -- Generator#generate_test_results
          # reports a skipped executable's cached .pass/.fail file rather than
          # silently omitting it from the count.
          expect(rebuild).to match(/TESTED:\s+86/)
          expect(rebuild).to match(/PASSED:\s+86/)

          # The separate on-demand summary task, which independently re-scans
          # all result files from disk, agrees.
          summary = @c.ceedling_build_exec("summary")
          expect(summary).to match(/TESTED:\s+86/)
          expect(summary).to match(/PASSED:\s+86/)
        end
      end
    end

    it "recompiles, relinks, and reruns only the changed test, without regenerating mocks that didn't actually change, leaving unrelated tests untouched" do
      @c.with_context do
        Dir.chdir "temp_sensor" do
          @c.ceedling_build_exec("test:all")

          probe_test_file!(File.join('test', 'adc', 'TestAdcModel.c'))

          rebuild = @c.ceedling_build_exec("test:all")

          # The test file's own bare-includes cache misses (its content changed),
          # which drives stage_collect_preprocessor_context's includes stand-in
          # generation for this test's mocked headers -- but that stand-in step
          # skips writing over an already-generated mock header rather than
          # blanking it out (see TestBuildSetup#generate_test_includes_standins),
          # so none of this test's mocks are considered stale purely from that
          # unrelated cache miss. Only a change to the header a mock actually
          # mocks, or to the mock's own config meta, can make it regenerate.
          expect(rebuild).to_not match(/Generating mock for test\/adc\/TestAdcModel::TaskScheduler\.h/)
          expect(rebuild).to_not match(/Generating mock for test\/adc\/TestAdcModel::TemperatureCalculator\.h/)
          expect(rebuild).to_not match(/Generating mock for test\/adc\/TestAdcModel::TemperatureFilter\.h/)

          expect(rebuild).to match(/^Compiling TestAdcModel\.c/)
          expect(rebuild).to match(/^Linking TestAdcModel\.out/)
          expect(rebuild).to match(/^Running TestAdcModel\.out/)

          # The full project total (86), not just the 3 belonging to the one
          # test that actually reran -- proving the other 83 tests' cached
          # results are correctly folded into this same run's summary
          # alongside the freshly-executed ones, not just the rebuilt subset.
          expect(rebuild).to match(/TESTED:\s+86/)
          expect(rebuild).to match(/PASSED:\s+86/)

          # Spot check: unrelated tests (no relationship to AdcModel or its mocks)
          # show no compile, link, or mock-generation activity at all. (Context
          # extraction -- "Parsing TestUsartModel.c for..." -- legitimately runs
          # for every test every time regardless of staleness, so it's excluded
          # from these checks by scoping to Compiling/Linking/mock-generation lines.)
          expect(rebuild).to_not match(/^Compiling .*UsartModel/)
          expect(rebuild).to_not match(/^Compiling .*TimerModel/)
          expect(rebuild).to_not match(/^Linking .*Usart/)
          expect(rebuild).to_not match(/^Linking .*Timer/)
          expect(rebuild).to_not match(/Generating mock for test\/TestUsartConductor/)
        end
      end
    end

    it "recompiles every test that includes a changed shared header, but leaves unrelated tests untouched" do
      @c.with_context do
        Dir.chdir "temp_sensor" do
          @c.ceedling_build_exec("test:all")

          # AdcModel.h is #included directly by AdcModel.c, AdcConductor.c, and
          # Main.c -- so TestAdcModel, TestAdcConductor, and TestMain each
          # recompile at least one object as a result, entirely independent of
          # any test file's own content.
          probe_header!(File.join('src', 'AdcModel.h'))

          rebuild = @c.ceedling_build_exec("test:all")

          expect(rebuild).to match(/^Compiling.*AdcModel\.c/)
          expect(rebuild).to match(/^Compiling.*AdcConductor\.c/)
          expect(rebuild).to match(/^Compiling.*Main\.c/)

          # Tests with no relationship to AdcModel.h are entirely unaffected.
          expect(rebuild).to_not match(/^Compiling.*UsartModel/)
          expect(rebuild).to_not match(/^Compiling.*TimerModel/)
          expect(rebuild).to_not match(/^Compiling.*TemperatureCalculator/)
        end
      end
    end

    # GCC writes a .d file for a compile that fails, which lacks a header whose #include is gone
    it "recompiles on a header change after a build that failed without the header's #include" do
      @c.with_context do
        Dir.chdir "temp_sensor" do
          unchanged, changed = rebuild_after_missing_include("test:TestAdcModel", File.join('src', 'AdcModel.c'))

          expect(unchanged).to_not match(/^Compiling /)
          expect(changed).to match(/^Compiling.*AdcModel\.c/)
        end
      end
    end

    it "a preprocess-only meta change (no test-file edit) triggers re-extraction without recompiling anything" do
      @c.with_context do
        Dir.chdir "temp_sensor" do
          @c.ceedling_build_exec("test:all")

          # A `:preprocess:`-scoped `:defines:` project.yml edit changes the
          # *effective* preprocess defines fed into stage 4's bare-includes
          # extraction meta, but only for the one file matching this new
          # matcher -- every other file falls back to its own compile-time
          # defines exactly as if the `:preprocess:` section didn't exist for
          # it (see ConfigMatchinator#matches?'s `no_match_default`), so only
          # TestTemperatureCalculator.c's meta actually changes here, without
          # touching any test file's own content or compile-time defines/flags.
          @c.merge_project_yml_for_test({
            :defines => {
              :preprocess => {
                'TestTemperatureCalculator.c' => ['CEEDLING_DELTA_PROBE']
              }
            }
          })

          rebuild = @c.ceedling_build_exec("test:all")

          expect(rebuild).to match(/^Extracting #includes from TestTemperatureCalculator\.c/)

          # Unrelated files' meta is untouched -- proving the no_match_default
          # fallback, not just the matched file's own re-extraction.
          expect(rebuild).to_not match(/^Extracting #includes from TestUsartModel/)
          expect(rebuild).to_not match(/^Extracting #includes from TestTimerModel/)
          expect(rebuild).to_not match(/^Extracting #includes from TestTemperatureFilter/)

          # Compilation is untouched -- only preprocess-time defines changed,
          # not compile-time defines/flags for any file.
          expect(rebuild).to_not match(/^Compiling /)
          expect(rebuild).to_not match(/^Linking /)
          expect(rebuild).to_not match(/^Running /)

          expect(rebuild).to match(/TESTED:\s+86/)
          expect(rebuild).to match(/PASSED:\s+86/)
        end
      end
    end

    # Every remaining object is unchanged, so only the list of objects shows the change. A
    # stale executable would still hold the source's code and report its cached pass.
    it "relinks a test whose source leaves the build, failing at link without it" do
      @c.with_context do
        Dir.chdir "temp_sensor" do
          @c.ceedling_build_exec("test:all")

          @c.merge_project_yml_for_test({ :files => { :source => ['-:src/TemperatureFilter.c'] } })
          rebuild = @c.ceedling_build_exec("test:TestTemperatureFilter.c")

          expect(@c.last_exit_status).to_not eq(0)
          expect(rebuild).to_not match(/^Compiling /)
          expect(rebuild).to match(/^Linking TestTemperatureFilter\.out/)
          expect(rebuild).to match(/undefined reference|Undefined symbols/)
        end
      end
    end

    it "clobber removes the dependency cache and forces a full rebuild afterward" do
      @c.with_context do
        Dir.chdir "temp_sensor" do
          @c.ceedling_build_exec("test:all")

          expect(Dir.glob('build/cache/.*.dep_cache.json')).not_to be_empty
          clobber = @c.ceedling_build_exec("clobber")
          expect(clobber).to_not match(/ERROR/)
          expect(Dir.glob('build/cache/.*.dep_cache.json')).to be_empty

          rebuild = @c.ceedling_build_exec("test:all")
          expect(rebuild).to match(/^Compiling /)
          expect(rebuild).to match(/^Linking /)
          expect(rebuild).to match(/^Running /)
          expect(rebuild).to match(/TESTED:\s+86/)
          expect(rebuild).to match(/PASSED:\s+86/)
        end
      end
    end

    it "a partial build (test:pattern) does not disturb the full-run cache for untouched tests" do
      @c.with_context do
        Dir.chdir "temp_sensor" do
          # Only `test:all` sets the :refresh_dependencies option that permits the
          # dependency cache to prune entries for targets it didn't see this run (see
          # Dependinator#flush) -- a partial invocation like test:pattern must
          # never trigger that pruning, or a subsequent full run would
          # incorrectly treat untouched targets as needing a rebuild.
          @c.ceedling_build_exec("test:all")

          # Give the partial run something real to do -- its targets are already
          # fresh from the baseline build above, so without a change here the
          # partial run would trivially skip everything and this test would prove
          # nothing about pruning safety specifically. Both files matching the
          # [Temp] pattern are probed so the partial run has real work across its
          # whole scope, not just a subset that's itself still fresh.
          probe_test_file!(File.join('test', 'TestTemperatureCalculator.c'))
          probe_test_file!(File.join('test', 'TestTemperatureFilter.c'))

          partial = @c.ceedling_build_exec("test:pattern[Temp]")
          expect(partial).to match(/^Compiling .*TemperatureCalculator/)
          expect(partial).to match(/^Compiling .*TemperatureFilter/)
          expect(partial).to match(/TESTED:\s+6/)
          expect(partial).to match(/PASSED:\s+6/)

          # The other 80 tests the partial run never touched must still be
          # considered fresh -- proving the partial run's flush(prune: false)
          # left their cache entries alone -- while still reporting all 86
          # cached results (including the 6 the partial run just refreshed).
          rebuild = @c.ceedling_build_exec("test:all")
          expect(rebuild).to_not match(/^Compiling /)
          expect(rebuild).to_not match(/^Linking /)
          expect(rebuild).to_not match(/^Running /)
          expect(rebuild).to match(/TESTED:\s+86/)
          expect(rebuild).to match(/PASSED:\s+86/)
        end
      end
    end
  end

  # Config-only changes -- no source, header, or test file edited at all -- that
  # should still invalidate a target because the *tool*, the preprocessing mode,
  # or the Partials config that produced it changed. Each `:tools` edit below adds
  # a key Ceedling itself never reads (`:ceedling_delta_probe`), so the resulting
  # rebuild is attributable purely to the dependency tracker's own meta-hash
  # comparison -- not to any real behavior change a different flag or executable
  # might otherwise cause.
  describe "Delta builds: config-only meta changes (temp_sensor)" do
    before do
      @c.with_context do
        output = @c.ceedling_appcmd_exec("example temp_sensor")
        expect(output).to match(/created/)
      end
    end

    # Verbosity changes only what CMock prints, so no mock is stale for it
    it "regenerates no mock when only the verbosity changes" do
      @c.with_context do
        Dir.chdir "temp_sensor" do
          @c.ceedling_build_exec("test:all")

          rebuild = @c.ceedling_build_exec("test:all", "--verbosity=normal")

          expect(@c.last_exit_status).to eq(0), rebuild
          expect(rebuild).not_to match(/Generating mock for/)
        end
      end
    end

    it "recompiles every object when the :tools ↳ :test_compiler configuration changes, with no source edits" do
      @c.with_context do
        Dir.chdir "temp_sensor" do
          @c.ceedling_build_exec("test:all")

          @c.merge_project_yml_for_test({ :tools => { :test_compiler => { :ceedling_delta_probe => true } } })

          rebuild = @c.ceedling_build_exec("test:all")

          # Only Compiling is asserted, not Linking: the inert probe key changes
          # no real compiler argument, so a deterministic toolchain can (and does
          # here) produce byte-identical objects, in which case linking is
          # correctly skipped on its own separate content-hash staleness check --
          # the same pattern already established elsewhere in this file for a
          # content change that doesn't alter compiled output.
          expect(rebuild).to match(/^Compiling /)
          expect(rebuild).to match(/TESTED:\s+86/)
          expect(rebuild).to match(/PASSED:\s+86/)
        end
      end
    end

    it "reruns every test when the :tools ↳ :test_fixture configuration changes, with the executable otherwise unchanged" do
      @c.with_context do
        Dir.chdir "temp_sensor" do
          @c.ceedling_build_exec("test:all")

          @c.merge_project_yml_for_test({ :tools => { :test_fixture => { :ceedling_delta_probe => true } } })

          rebuild = @c.ceedling_build_exec("test:all")

          # Nothing about the executable itself changed -- only the tool that runs
          # it -- so compiling and linking are correctly skipped; only execution
          # (stage 17's own new target) is invalidated.
          expect(rebuild).to_not match(/^Compiling /)
          expect(rebuild).to_not match(/^Linking /)
          expect(rebuild).to match(/^Running /)

          expect(rebuild).to match(/TESTED:\s+86/)
          expect(rebuild).to match(/PASSED:\s+86/)
        end
      end
    end

    it "re-extracts #includes for every test file when :test_build ↳ :preprocess_force_fallback toggles" do
      @c.with_context do
        Dir.chdir "temp_sensor" do
          @c.ceedling_build_exec("test:all")

          # Unlike the single-file :preprocess: ↳ :defines matcher scenario above,
          # this setting has no per-file scope at all -- toggling it changes every
          # preprocessing target's meta project-wide, so re-extraction isn't
          # limited to one matched file. Forcing fallback is also a real
          # procedural switch, not merely a meta-tracked value -- its best-effort
          # reconciliation can find a different #include set than directives-only
          # output does on a real project, so (unlike the :tools scenarios above)
          # compiling is deliberately left unasserted here rather than claimed to
          # be absent.
          @c.merge_project_yml_for_test({ :test_build => { :preprocess_force_fallback => true } })

          rebuild = @c.ceedling_build_exec("test:all")

          expect(rebuild).to match(/^Extracting #includes from TestAdcModel\.c/)
          expect(rebuild).to match(/^Extracting #includes from TestUsartModel\.c/)
          expect(rebuild).to match(/^Extracting #includes from TestTimerModel\.c/)
          expect(rebuild).to match(/WARNING: Reconciling #includes from best-effort fallback preprocessing for/)

          expect(rebuild).to match(/TESTED:\s+86/)
          expect(rebuild).to match(/PASSED:\s+86/)
        end
      end
    end
  end

  # Every other scenario in this file uses a project whose tests all pass -- stage
  # 17's own fixture-tool tracking (see the config-only meta changes above) targets
  # a dedicated marker file specifically because the test's outcome-dependent result
  # file (.pass on success, .fail on failure) is not guaranteed to exist either way,
  # and a persistently *failing* test is exactly the case that would have exposed a
  # target keyed on the wrong one of those two -- crashing outright if marked fresh
  # while genuinely missing, or reporting permanent, incorrect staleness if `stale?`
  # checked for a path that only exists on the *other* outcome.
  describe "Delta builds: repeated builds of a persistently failing test" do
    before { @proj_name = unique_proj_name("delta_fail") }

    def deploy_failing_test!
      @c.ceedling_appcmd_exec("new #{@proj_name}")

      Dir.chdir @proj_name do
        FileUtils.cp test_asset_path("example_file.h"), 'src/'
        FileUtils.cp test_asset_path("example_file.c"), 'src/'
        FileUtils.cp test_asset_path("test_example_file.c"), 'test/'
      end
    end

    it "does not crash, and correctly skips recompiling/relinking/rerunning, on a rebuild of a failing test left unchanged" do
      @c.with_context do
        deploy_failing_test!

        Dir.chdir @proj_name do
          baseline = @c.ceedling_build_exec("test:all")
          expect(baseline).to_not match(/EXCEPTION/)
          expect(baseline).to match(/FAILED:\s+[1-9]/)

          rebuild = @c.ceedling_build_exec("test:all")
          expect(rebuild).to_not match(/EXCEPTION/)
          expect(rebuild).to_not match(/^Compiling /)
          expect(rebuild).to_not match(/^Linking /)
          expect(rebuild).to_not match(/^Running /)
          expect(rebuild).to match(/FAILED:\s+[1-9]/)
        end
      end
    end

    it "reruns a persistently failing test's fixture when :tools ↳ :test_fixture configuration changes, with nothing else changed" do
      @c.with_context do
        deploy_failing_test!

        Dir.chdir @proj_name do
          @c.ceedling_build_exec("test:all")

          @c.merge_project_yml_for_test({ :tools => { :test_fixture => { :ceedling_delta_probe => true } } })

          rebuild = @c.ceedling_build_exec("test:all")
          expect(rebuild).to_not match(/EXCEPTION/)
          expect(rebuild).to_not match(/^Compiling /)
          expect(rebuild).to_not match(/^Linking /)
          expect(rebuild).to match(/^Running /)
          expect(rebuild).to match(/FAILED:\s+[1-9]/)
        end
      end
    end
  end

  # GH #1368: a link tracked its libraries only by their -l and -L arguments, so a library
  # rebuilt under the same name relinked nothing. A test kept its cached result against the
  # old library, and a release kept the old library's code. `m` is on no library path the
  # project configures, so it is never tracked, and never relinks an unchanged build.
  describe "Delta builds: linked libraries" do
    before { @proj_name = unique_proj_name("delta_libs") }

    def build_library!(value)
      FileUtils.mkdir_p( ['vendor/lib', 'vendor/obj'] )
      File.write( 'vendor/obj/x.c', "int lib_value(void) { return #{value}; }\n" )
      FileUtils.rm_f( 'vendor/lib/libx.a' )
      system( 'gcc', '-c', 'vendor/obj/x.c', '-o', 'vendor/obj/x.o' ) or raise 'Could not compile the library'
      system( 'ar', 'rcs', 'vendor/lib/libx.a', 'vendor/obj/x.o' ) or raise 'Could not archive the library'
    end

    def deploy_library_project!
      @c.ceedling_appcmd_exec("new #{@proj_name}")

      Dir.chdir @proj_name do
        build_library!( 1 )
        File.write( 'src/x.h', "int lib_value(void);\n" )
        File.write( 'src/main.c', "#include \"x.h\"\nint main(void) { return lib_value(); }\n" )
        File.write( 'test/test_lib.c', <<~C )
          #include "unity.h"
          #include "x.h"
          void setUp(void) {}
          void tearDown(void) {}
          void test_value(void) { TEST_ASSERT_EQUAL_INT(1, lib_value()); }
        C
        @c.merge_project_yml_for_test( {
          :project   => { :release_build => true },
          :paths     => { :libraries => ['vendor/lib'] },
          :libraries => { :test => ['x', 'm'], :release => ['x', 'm'] }
        } )
      end
    end

    it "relinks a test when a library it links is rebuilt under the same name" do
      @c.with_context do
        deploy_library_project!

        Dir.chdir @proj_name do
          baseline = @c.ceedling_build_exec("test:all")
          expect(baseline).to match(/PASSED:\s+1/)

          build_library!( 2 )
          rebuild = @c.ceedling_build_exec("test:all")

          expect(rebuild).to_not match(/^Compiling /)
          expect(rebuild).to match(/^Linking test_lib\.out/)
          expect(rebuild).to match(/FAILED:\s+1/)
        end
      end
    end

    it "relinks a release when a library it links is rebuilt under the same name" do
      @c.with_context do
        deploy_library_project!

        Dir.chdir @proj_name do
          @c.ceedling_build_exec("release")

          build_library!( 2 )
          rebuild = @c.ceedling_build_exec("release")

          expect(rebuild).to_not match(/^Compiling /)
          expect(rebuild).to match(/^Linking /)
        end
      end
    end

    it "relinks nothing when no library changed, whatever libraries it can't find" do
      @c.with_context do
        deploy_library_project!

        Dir.chdir @proj_name do
          @c.ceedling_build_exec("test:all")
          @c.ceedling_build_exec("release")

          tests = @c.ceedling_build_exec("test:all")
          release = @c.ceedling_build_exec("release")

          expect(tests).to_not match(/^Linking /)
          expect(release).to_not match(/^Linking /)
        end
      end
    end
  end

  # :unity ↳ :shuffle_tests decides test-case execution order at runtime, inside
  # the compiled executable's own main() -- not at compile or link time. So an
  # executable delta builds correctly judge unchanged (same source, same flags,
  # same generated runner) still needs to actually run again for shuffling to do
  # anything at all; otherwise the previous run's cached result is reported
  # forever and the shuffled order is never realized. --force-test-rerun is the
  # same override, available on demand independent of shuffling.
  describe "Delta builds: forcing test re-execution despite no changes (temp_sensor)" do
    before do
      @c.with_context do
        output = @c.ceedling_appcmd_exec("example temp_sensor")
        expect(output).to match(/created/)
      end
    end

    it "--force-test-rerun reruns test executables and reports fresh results on an otherwise-unchanged rebuild" do
      @c.with_context do
        Dir.chdir "temp_sensor" do
          @c.ceedling_build_exec("test:all")

          rebuild = @c.ceedling_build_exec("test:all", "--force-test-rerun")

          expect(rebuild).to_not match(/^Compiling /)
          expect(rebuild).to_not match(/^Linking /)
          expect(rebuild).to match(/^Running /)

          expect(rebuild).to match(/TESTED:\s+86/)
          expect(rebuild).to match(/PASSED:\s+86/)
        end
      end
    end

    it ":unity ↳ :shuffle_tests automatically reruns test executables on an otherwise-unchanged rebuild" do
      @c.with_context do
        Dir.chdir "temp_sensor" do
          settings = { :unity => { :shuffle_tests => true } }
          @c.merge_project_yml_for_test(settings)

          @c.ceedling_build_exec("test:all")

          rebuild = @c.ceedling_build_exec("test:all")

          expect(rebuild).to_not match(/^Compiling /)
          expect(rebuild).to_not match(/^Linking /)
          expect(rebuild).to match(/^Running /)

          expect(rebuild).to match(/TESTED:\s+86/)
          expect(rebuild).to match(/PASSED:\s+86/)
        end
      end
    end
  end

  # Partials preprocessing (stages 6-8) gates its directives-only/preserve-macros/
  # full-expansion passes on their own DependencyTracker targets, one per partial
  # header and one per partial source -- separate from (and in addition to) the
  # object-compile staleness every test already has. wondrous_forest exercises
  # both an implementation-only partial (SoilMoisture, no interface) and an
  # implementation+interface partial (ForestMonitor), so this project also proves
  # that distinction survives an untouched rebuild.
  describe "Delta builds: incremental rebuild staleness tracking (wondrous_forest, Partials)" do
    before do
      @c.with_context do
        output = @c.ceedling_appcmd_exec("example wondrous_forest")
        expect(output).to match(/created/)
      end
    end

    it "skips recompiling, relinking, rerunning, and regenerating any partial or mock on an immediate rebuild with no changes" do
      @c.with_context do
        Dir.chdir "wondrous_forest" do
          baseline = @c.ceedling_build_exec("test:all")
          expect(baseline).to match(/TESTED:\s+80/)
          expect(baseline).to match(/PASSED:\s+80/)

          rebuild = @c.ceedling_build_exec("test:all")
          expect(rebuild).to_not match(/^Compiling /)
          expect(rebuild).to_not match(/^Linking /)
          expect(rebuild).to_not match(/^Running /)
          expect(rebuild).to_not match(/Generating mock for/)
          expect(rebuild).to_not match(/Generating shared Partial types for/)
          expect(rebuild).to_not match(/Generating Partial implementation for/)
          expect(rebuild).to_not match(/Generating Partial mockable interface for/)

          expect(rebuild).to match(/TESTED:\s+80/)
          expect(rebuild).to match(/PASSED:\s+80/)
        end
      end
    end

    it "reprocesses only the changed partial's source, leaving its header, other partials, and unrelated tests untouched" do
      @c.with_context do
        Dir.chdir "wondrous_forest" do
          @c.ceedling_build_exec("test:all")

          probe_source_file!(File.join('src', 'SoilMoisture.c'), 'SoilMoisture_Init')

          rebuild = @c.ceedling_build_exec("test:all")

          # The Partial's own source recompiles. The original is never compiled in a test build.
          expect(rebuild).to match(/^Compiling test\/TestSoilMoisture::ceedling_partial_SoilMoisture_impl\.c/)
          expect(rebuild).to_not match(/^Compiling test\/TestSoilMoisture::SoilMoisture\.c/)
          expect(rebuild).to match(/^Linking TestSoilMoisture\.out/)
          expect(rebuild).to match(/^Running TestSoilMoisture\.out/)

          # Other partials -- implementation-only (EventQueue) and
          # implementation+interface (ForestMonitor) alike -- show no activity.
          expect(rebuild).to_not match(/^Compiling.*EventQueue/)
          expect(rebuild).to_not match(/^Compiling.*ForestMonitor/)
          expect(rebuild).to_not match(/^Linking TestEventQueue/)
          expect(rebuild).to_not match(/^Linking TestForestMonitor/)

          expect(rebuild).to match(/TESTED:\s+80/)
          expect(rebuild).to match(/PASSED:\s+80/)
        end
      end
    end

    it "reprocesses only the changed partial's header, leaving its source, other partials, and unrelated tests untouched" do
      @c.with_context do
        Dir.chdir "wondrous_forest" do
          @c.ceedling_build_exec("test:all")

          # Only the header's own Partial preprocessing runs. A bare added prototype leaves the
          # Partial's generated code as it was, so its object is fresh, and the original
          # ForestMonitor.c, which includes the header, is not compiled in a test build.
          probe_header!(File.join('src', 'ForestMonitor.h'))

          rebuild = @c.ceedling_build_exec("test:all")

          expect(rebuild).to match(/^Preprocessing partial header for test\/TestForestMonitor::ForestMonitor\.h/)
          expect(rebuild).to_not match(/^Compiling test\/TestForestMonitor::ForestMonitor\.c/)

          expect(rebuild).to_not match(/^Compiling.*SoilMoisture/)
          expect(rebuild).to_not match(/^Compiling.*TemperatureSensor/)
          expect(rebuild).to_not match(/^Linking TestSoilMoisture/)
          expect(rebuild).to_not match(/^Linking TestTemperatureSensor/)

          expect(rebuild).to match(/TESTED:\s+80/)
          expect(rebuild).to match(/PASSED:\s+80/)
        end
      end
    end

    it "a preprocess-only meta change (no file edit) triggers re-extraction across partials without recompiling anything" do
      @c.with_context do
        Dir.chdir "wondrous_forest" do
          @c.ceedling_build_exec("test:all")

          # As with the equivalent temp_sensor scenario above, introducing a
          # Hash-shaped :preprocess: defines section changes effective
          # preprocess defines meta only for the one file matching it -- every
          # other file falls back to its own compile-time defines (see
          # ConfigMatchinator#matches?'s `no_match_default`), so only
          # TestSoilMoisture.c's bare-includes extraction goes stale here.
          # Partials' own required macro symbol (CEEDLING_PARTIALS_PREFIX) is
          # delivered unconditionally by TestBuildSetup#framework_defines
          # regardless of this section, so it's unaffected either way.
          @c.merge_project_yml_for_test({
            :defines => {
              :preprocess => {
                'TestSoilMoisture.c' => ['CEEDLING_DELTA_PROBE']
              }
            }
          })

          rebuild = @c.ceedling_build_exec("test:all")

          expect(rebuild).to match(/^Extracting #includes from TestSoilMoisture\.c/)

          # Unrelated files' meta is untouched -- proving the no_match_default
          # fallback, not just the matched file's own re-extraction.
          expect(rebuild).to_not match(/^Extracting #includes from TestEventQueue/)
          expect(rebuild).to_not match(/^Extracting #includes from TestUartDriver/)

          expect(rebuild).to_not match(/^Compiling /)
          expect(rebuild).to_not match(/^Linking /)
          expect(rebuild).to_not match(/^Running /)

          expect(rebuild).to match(/TESTED:\s+80/)
          expect(rebuild).to match(/PASSED:\s+80/)
        end
      end
    end

    it "reprocesses and regenerates every partial when the :partials configuration changes, with no file edits" do
      @c.with_context do
        Dir.chdir "wondrous_forest" do
          @c.ceedling_build_exec("test:all")

          # Unlike the :preprocess: ↳ :defines matcher above, :partials has no
          # per-file scope -- it applies uniformly, so both the
          # implementation-only partial (SoilMoisture) and the
          # implementation+interface partial (ForestMonitor) reprocess and
          # regenerate.
          @c.merge_project_yml_for_test({ :partials => { :max_extraction_length => 6000 } })

          rebuild = @c.ceedling_build_exec("test:all")

          expect(rebuild).to match(/Preprocessing partial (header|source) for test\/TestSoilMoisture/)
          expect(rebuild).to match(/Preprocessing partial (header|source) for test\/TestForestMonitor/)
          expect(rebuild).to match(/Generating Partial implementation for test\/TestSoilMoisture/)
          expect(rebuild).to match(/Generating Partial implementation for test\/TestForestMonitor/)
          expect(rebuild).to match(/Generating Partial mockable interface for test\/TestForestMonitor/)

          expect(rebuild).to match(/TESTED:\s+80/)
          expect(rebuild).to match(/PASSED:\s+80/)
        end
      end
    end
  end

  # cipher_quest is the only example project with :release_build: TRUE. Its release
  # build normally needs a --mixin to supply :defines ↳ :release (feature symbols
  # main.c's conditional compilation requires) -- these scenarios instead merge
  # those defines directly into project.yml, matching this file's own established
  # pattern elsewhere, so they don't depend on mixin flags at all.
  describe "Delta builds: incremental rebuild staleness tracking (cipher_quest, Release)" do
    before do
      @c.with_context do
        output = @c.ceedling_appcmd_exec("example cipher_quest")
        expect(output).to match(/created/)
      end
    end

    # Merges :defines ↳ :release directly into cipher_quest's project.yml, standing
    # in for the --mixin flag the example otherwise expects -- must run inside the
    # project directory, so each `it` calls this itself rather than sharing a
    # `before` (project.yml doesn't exist until the project directory is entered).
    def enable_release_features!
      @c.merge_project_yml_for_test({
        :defines => {
          :release => ['CIPHER_ROT13', 'CIPHER_CAESAR', 'ANALYZER_ENABLED']
        }
      })
    end

    it "skips recompiling and relinking on an immediate rebuild with no changes" do
      @c.with_context do
        Dir.chdir "cipher_quest" do
          enable_release_features!

          baseline = @c.ceedling_build_exec("release")
          expect(baseline).to_not match(/ERROR/)

          rebuild = @c.ceedling_build_exec("release")
          expect(rebuild).to_not match(/^Compiling /)
          expect(rebuild).to_not match(/^Linking /)
        end
      end
    end

    it "recompiles and relinks only the object whose source changed" do
      @c.with_context do
        Dir.chdir "cipher_quest" do
          enable_release_features!
          @c.ceedling_build_exec("release")

          probe_source_file!(File.join('src', 'cipher.c'), 'cipher_rot13')

          rebuild = @c.ceedling_build_exec("release")

          expect(rebuild).to match(/^Compiling cipher\.c/)
          expect(rebuild).to match(/^Linking /)

          expect(rebuild).to_not match(/^Compiling analyzer\.c/)
          expect(rebuild).to_not match(/^Compiling text_utils\.c/)
          expect(rebuild).to_not match(/^Compiling main\.c/)
        end
      end
    end

    # main.c is unchanged, so only the list of objects shows the change. A stale artifact
    # would still hold the analyzer's code.
    it "relinks when a source leaves the build, failing at link without it" do
      @c.with_context do
        Dir.chdir "cipher_quest" do
          enable_release_features!
          @c.ceedling_build_exec("release")

          @c.merge_project_yml_for_test({ :files => { :source => ['-:src/analyzer.c'] } })
          rebuild = @c.ceedling_build_exec("release")

          expect(@c.last_exit_status).to_not eq(0)
          expect(rebuild).to_not match(/^Compiling main\.c/)
          expect(rebuild).to match(/^Linking /)
          expect(rebuild).to match(/undefined reference|Undefined symbols/)
        end
      end
    end

    it "recompiles every object whose source #includes a changed header, via .d-file-derived transitive tracking, leaving unrelated objects untouched" do
      @c.with_context do
        Dir.chdir "cipher_quest" do
          enable_release_features!
          @c.ceedling_build_exec("release")

          # analyzer.h is #included by both analyzer.c and main.c, so both
          # objects' registered dependencies -- populated from each object's own
          # `.d` file, discovered by gcc's -MMD -MF during its prior compile --
          # include analyzer.h; its content hash changing makes both objects
          # stale, independent of either .c file's own content. Only Compiling
          # is asserted (not Linking): a bare added prototype with no call site
          # can compile to an object identical to the prior one, in which case
          # linking is correctly skipped on its own separate content-hash
          # staleness check.
          probe_header!(File.join('src', 'analyzer.h'))

          rebuild = @c.ceedling_build_exec("release")

          expect(rebuild).to match(/^Compiling analyzer\.c/)
          expect(rebuild).to match(/^Compiling main\.c/)

          expect(rebuild).to_not match(/^Compiling cipher\.c/)
          expect(rebuild).to_not match(/^Compiling text_utils\.c/)
        end
      end
    end

    # GCC writes a .d file for a compile that fails, which lacks a header whose #include is gone
    it "recompiles on a header change after a build that failed without the header's #include" do
      @c.with_context do
        Dir.chdir "cipher_quest" do
          enable_release_features!
          unchanged, changed = rebuild_after_missing_include("release", File.join('src', 'cipher.c'))

          expect(unchanged).to_not match(/^Compiling /)
          expect(changed).to match(/^Compiling cipher\.c/)
        end
      end
    end

    it "release:compile:<file> rebuilds only that object and does not link" do
      @c.with_context do
        Dir.chdir "cipher_quest" do
          enable_release_features!
          @c.ceedling_build_exec("release")

          probe_source_file!(File.join('src', 'cipher.c'), 'cipher_rot13')

          rebuild = @c.ceedling_build_exec("release:compile:cipher.c")

          expect(rebuild).to match(/^Compiling cipher\.c/)
          expect(rebuild).to_not match(/^Linking /)
        end
      end
    end
  end
end
