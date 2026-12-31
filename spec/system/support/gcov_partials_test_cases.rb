# =========================================================================
#   Ceedling - Test-Centered Build System for C
#   ThrowTheSwitch.org
#   Copyright (c) 2010-26 Mike Karlesky, Mark VanderVoord, & Greg Williams
#   SPDX-License-Identifier: MIT
# =========================================================================

require 'rexml/document'
require_relative 'gcov_helpers'

module GcovPartialsTestCases
  include GcovHelpers

  # Runs `ceedling gcov:all` with Partials + Cobertura XML reporting enabled, then
  # returns { line_number => hits } for `source_relpath` (e.g. 'src/blanks.c').
  def partials_cobertura_hits_by_line(source_relpath)
    @c.merge_project_yml_for_test({
      :project => { :use_partials => true },
      :gcov    => { :reports => ['Cobertura'] }
    })

    @c.ceedling_build_exec("gcov:all")
    expect(@c.last_exit_status).to eq(0)

    cobertura_path = File.join('build', 'artifacts', 'gcov', 'gcovr', 'GcovCoverageCobertura.xml')
    doc = REXML::Document.new(read_spec_file(cobertura_path))

    doc.elements.to_a("//class[@filename='#{source_relpath}']/lines/line").each_with_object({}) do |el, h|
      h[el.attributes['number'].to_i] = el.attributes['hits'].to_i
    end
  end

  def gcov_partials_coverage_blank_lines_in_function_body
    @c.with_context do
      Dir.chdir @proj_name do
        prep_project_yml_for_coverage

        # Multiple consecutive blank lines inside a function body -- the same
        # shape a stripped multi-line comment leaves behind -- sit between the
        # opening brace and the one executed statement. Each function in a
        # generated Partial gets exactly one #line directive, at its own first
        # line; every line after that is trusted to match the original source
        # 1:1. If any lines partway through the body go missing during
        # reconstruction, gcov's line attribution for everything after that
        # point in the function shifts up by the deficit.
        asset_base = test_asset_path("tests_with_partials_coverage")
        FileUtils.cp "#{asset_base}/src/blanks.h",       'src/'
        FileUtils.cp "#{asset_base}/src/blanks.c",       'src/'
        FileUtils.cp "#{asset_base}/test/test_blanks.c", 'test/'

        hits = partials_cobertura_hits_by_line('src/blanks.c')

        # `return;` is on source line 5 -- it must show as hit.
        expect(hits[5]).to be > 0
        # The blank lines (3-4) must not appear as executable/hit lines at all.
        expect(hits[3]).to be_nil
        expect(hits[4]).to be_nil
      end
    end
  end

  def gcov_partials_coverage_decorators_on_own_lines
    @c.with_context do
      Dir.chdir @proj_name do
        prep_project_yml_for_coverage

        # `static` and `inline` each occupy their own line ahead of the return
        # type. Partials strips both keywords from the front of the extracted
        # function text (per the docs, functions are stripped of `static` and
        # `inline`) and must bump the emitted #line directive forward by
        # exactly the number of lines that stripping removed -- otherwise the
        # whole body, including the blank line below, reports coverage against
        # the wrong original source lines.
        asset_base = test_asset_path("tests_with_partials_coverage")
        FileUtils.cp "#{asset_base}/src/decorators.h",       'src/'
        FileUtils.cp "#{asset_base}/src/decorators.c",       'src/'
        FileUtils.cp "#{asset_base}/test/test_decorators.c", 'test/'

        hits = partials_cobertura_hits_by_line('src/decorators.c')

        # `return;` is on source line 7 -- it must show as hit.
        expect(hits[7]).to be > 0
        # The blank line (6) must not appear as an executable/hit line.
        expect(hits[6]).to be_nil
      end
    end
  end

  def gcov_partials_coverage_macro_hidden_static
    @c.with_context do
      Dir.chdir @proj_name do
        prep_project_yml_for_coverage

        # `static` comes from PRIVATE, a macro the module header defines, and the head spans
        # two lines. The Partial writes that head from its expanded signature, so the selected
        # function links from the test, and every body line keeps its original line.
        asset_base = test_asset_path("tests_with_partials_coverage")
        FileUtils.cp "#{asset_base}/src/private_macro.h",       'src/'
        FileUtils.cp "#{asset_base}/src/private_macro.c",       'src/'
        FileUtils.cp "#{asset_base}/test/test_private_macro.c", 'test/'

        hits = partials_cobertura_hits_by_line('src/private_macro.c')

        # The function's line is its name's line (3), not the line `PRIVATE int` starts (2).
        expect(hits[3]).to be > 0
        expect(hits[2]).to be_nil
        # `return` is on source line 6 -- it must show as hit.
        expect(hits[6]).to be > 0
        # The blank line (5) must not appear as an executable/hit line.
        expect(hits[5]).to be_nil
      end
    end
  end

  def gcov_partials_coverage_function_scope_static_promotion
    @c.with_context do
      Dir.chdir @proj_name do
        prep_project_yml_for_coverage

        # A function-scope `static` variable is replaced with a no-op and
        # promoted to module scope so the Partial's testable copy of the
        # function keeps the original's persistence semantics (per the docs'
        # Partials creation steps). Confirms that substitution doesn't shift
        # the lines after it out of alignment with their original source line
        # numbers.
        asset_base = test_asset_path("tests_with_partials_coverage")
        FileUtils.cp "#{asset_base}/src/counter.h",       'src/'
        FileUtils.cp "#{asset_base}/src/counter.c",       'src/'
        FileUtils.cp "#{asset_base}/test/test_counter.c", 'test/'

        hits = partials_cobertura_hits_by_line('src/counter.c')

        # `count++;` (line 5) and `return count;` (line 7) must both show as
        # hit, correctly separated by the blank lines around them (4 and 6).
        expect(hits[5]).to be > 0
        expect(hits[7]).to be > 0
        expect(hits[4]).to be_nil
        expect(hits[6]).to be_nil
      end
    end
  end

  # A promoted static that defines its type spans three lines, which its no-ops keep, so the
  # lines after it stay aligned with their original line numbers
  def gcov_partials_coverage_promoted_type
    @c.with_context do
      Dir.chdir @proj_name do
        prep_project_yml_for_coverage

        asset_base = test_asset_path("tests_with_partials_coverage")
        FileUtils.cp "#{asset_base}/src/tally.h",       'src/'
        FileUtils.cp "#{asset_base}/src/tally.c",       'src/'
        FileUtils.cp "#{asset_base}/test/test_tally.c", 'test/'

        hits = partials_cobertura_hits_by_line('src/tally.c')

        expect(hits[7]).to be > 0
        expect(hits[9]).to be > 0
        expect(hits[6]).to be_nil
        expect(hits[8]).to be_nil
      end
    end
  end

  # A preprocessor writes one line marker in place of a longer run of lines that hold no code. Here
  # the runs are an #ifdef block that is off, a comment and blank lines, and which of them a marker
  # replaces depends on the compiler. An #include of a header without code leaves only markers too.
  # Every statement after a run keeps its original line number.
  def gcov_partials_coverage_skipped_lines
    @c.with_context do
      Dir.chdir @proj_name do
        prep_project_yml_for_coverage

        asset_base = test_asset_path("tests_with_partials_coverage")
        FileUtils.cp "#{asset_base}/src/skips.h",       'src/'
        FileUtils.cp "#{asset_base}/src/skips.c",       'src/'
        FileUtils.cp "#{asset_base}/src/skips_trace.h", 'src/'
        FileUtils.cp "#{asset_base}/test/test_skips.c", 'test/'

        hits = partials_cobertura_hits_by_line('src/skips.c')

        # The statements, in order, and nothing within a run
        [5, 14, 23, 33].each { |line| expect(hits[line]).to be > 0 }
        expect(hits.keys.grep(6..13) + hits.keys.grep(15..22) + hits.keys.grep(24..32)).to be_empty
      end
    end
  end

  # Coverage reporting has to tell two same-basename modules apart. A Partial replaces one
  # module, so the other keeps reporting its own coverage. Matching on basename alone drops
  # both, and the module nobody Partialized disappears from the report.
  def gcov_partials_coverage_same_named_modules
    @c.with_context do
      Dir.chdir @proj_name do
        prep_project_yml_for_coverage

        asset_base = test_asset_path("same_named_modules")
        ['uart', 'spi'].each do |driver|
          FileUtils.mkdir_p "include/drivers/#{driver}"
          FileUtils.mkdir_p "src/drivers/#{driver}"
          FileUtils.cp "#{asset_base}/include/drivers/#{driver}/config.h", "include/drivers/#{driver}/"
          FileUtils.cp "#{asset_base}/src/drivers/#{driver}/config.c",     "src/drivers/#{driver}/"
        end
        FileUtils.cp "#{asset_base}/test/test_uart_config_partial_only.c", 'test/'

        @c.merge_project_yml_for_test({
          :project => { :use_partials => true },
          :paths   => { :include => ['include/**'] }
        })

        # The console summary is what remapping feeds. Only the uart module is Partialized,
        # so the spi module keeps reporting against its own source. Both must appear.
        output = @c.ceedling_build_exec("gcov:all")
        expect(@c.last_exit_status).to eq(0)

        # Two same-named modules carry enough trailing path in the summary to tell them
        # apart -- one directory here, which is all it takes.
        #
        # The figures identify each module. The spi module runs through its own public
        # function, which reaches all three of its lines. The uart module is reached only
        # through its Partial, which carries that module's two private functions, and the
        # test calls one of them.
        #
        # Deduplicated: some gcov versions repeat a file's own statistic line after its
        # per-file block.
        reported = output.to_s.scan(%r{^(\S*config\.c) \| Lines executed:([\d.]+)% of (\d+)}).uniq

        expect( reported ).to include(['spi/config.c', '100.00', '3'])
        expect( reported ).to include(['uart/config.c', '50.00', '2'])
        expect( reported.length ).to eq(2)
      end
    end
  end
end
