# =========================================================================
#   Ceedling - Test-Centered Build System for C
#   ThrowTheSwitch.org
#   Copyright (c) 2010-26 Mike Karlesky, Mark VanderVoord, & Greg Williams
#   SPDX-License-Identifier: MIT
# =========================================================================


require 'spec_helper'
require 'migration_helper'
require 'migration/report/file_report'
require 'migration/report/report_log'
require 'migration/report/summary'
require 'migration/report/report_file'
require 'migration/verify/config_checker'
require 'migration/version_detector'
require 'in_memory_file_wrapper'

describe Migration::Summary do
  include MigrationHelper

  let( :loginator ) { MigrationHelper::CapturingLoginator.new }
  let( :log ) { Migration::ReportLog.new( loginator: loginator ) }

  def event(label, line, **fields)
    return Migration::Event.new( label: label, changed: Migration::Labels::CHANGES.include?( label ), lines: line && [line, line],
                                 path: [:project, :a], change: "#{label.downcase} :a", dropped: [], relocated: [], **fields )
  end

  def report(events, **fields)
    era = Migration::SourceEra.new( era: '0.31', source: :fingerprints, evidence: [], hint: '0.31' )
    check = Migration::CheckResult.new( status: :passed, problems: [], ruby_replacement: false )
    return Migration::FileReport.new( input: 'project.yml', output: 'project.1.2.3.yml', era: era, target_version: '1.2.3',
                                      events: events, migrated: migration_document( ":project:\n" ), check: check, written: true, **fields )
  end

  let( :events ) do
    [event( 'RENAMED', 3 ), event( 'REMOVED', 4, dropped: [[2, '# x']] ), event( 'UNMIGRATED', 9, action: 'Fix it by hand.' ),
     event( 'NOTICE', 12 ), event( 'UNMIGRATED', 14, decision: :defaulted, action: 'Look again.' )]
  end

  it 'gives the brief figures, the action list and the verdict at NORMAL' do
    described_class.new( log: log, verbosity: Verbosity::NORMAL ).report( report( events ) )
    expect( loginator.text ).to eq( <<~TEXT.chomp )
      Migration summary ⏩️ project.yml ➡️ project.1.2.3.yml

        ✏️  Changes:  2
        ℹ️  Notices:  1
        ⚠️  Warnings: 0
        ❌ Errors:   0

      Action required (2):
       • Line 9 — unmigrated :a. Fix it by hand.
       • Line 14 — unmigrated :a. Look again.
      🟠 Probably needs manual work before use. Some configuration could not be migrated or may be rejected; the 2 items above are yours to finish.
    TEXT
  end

  it 'expands the figures at OBNOXIOUS' do
    described_class.new( log: log, verbosity: Verbosity::OBNOXIOUS ).report( report( events ) )
    text = loginator.text( Verbosity::OBNOXIOUS )
    expect( text ).to include( '🧭 Source era:    Ceedling 0.31.x (fingerprints; :ceedling_version agrees)   Target: 1.2.3' )
    expect( text ).to include( '📂 Sections:      :project (1)' )
    expect( text ).to include( '✏️  Changes:       2 — 1 renamed · 1 removed' )
    expect( text ).to include( '🗳️  Decisions:     0 answered · 1 defaulted' )
    expect( text ).to include( '💬 Comments:      0 relocated · 1 dropped (line 2)' )
    expect( text ).to include( '🚧 Unmigrated:    2 (lines 9, 14)' )
    expect( text ).to include( '🔬 Verification:  re-parse ✅ · structure ✅ · ceedling check ✅ (tool executables not checked)' )
    expect( text ).to include( '💾 Output:        written ⏩️ project.1.2.3.yml' )
  end

  it 'reads <none> with nothing to do, and green' do
    described_class.new( log: log, verbosity: Verbosity::NORMAL ).report( report( [event( 'RENAMED', 3 )] ) )
    expect( loginator.text ).to include( "Action required: <none>\n🟢 Very likely ready to use as is." )
  end

  it 'reports a failure as red and unwritten' do
    failed = report( [event( 'ERROR', 2 )], failure: 'Bad YAML.', migrated: nil, check: nil, written: false )
    described_class.new( log: log, verbosity: Verbosity::OBNOXIOUS ).report( failed )
    text = loginator.text( Verbosity::OBNOXIOUS )
    expect( text ).to include( '🔬 Verification:  not reached', '💾 Output:        not written', '🔴 Not ready to use. Nothing was written. Bad YAML.' )
  end

  it 'shows check problems and --ruby-replacement' do
    check = Migration::CheckResult.new( status: :problems, problems: [['ERROR', 'x']], ruby_replacement: true )
    described_class.new( log: log, verbosity: Verbosity::OBNOXIOUS ).report( report( [], check: check, dry_run: true, written: false ) )
    text = loginator.text( Verbosity::OBNOXIOUS )
    expect( text ).to include( 'ceedling check ⚠️ (1 problem) (tool executables not checked, with --ruby-replacement)' )
    expect( text ).to include( 'not written (dry run)' )
  end

  it 'picks the worst tier of several' do
    expect( described_class.worst( %i[green orange yellow] ) ).to eq( :orange )
    expect( described_class.worst( [] ) ).to eq( :green )
  end
end

describe Migration::ReportFile do
  it 'renders the log without glyphs, at the chosen verbosity, with the transcript' do
    entries = [Migration::ReportLog::Entry.new( Verbosity::NORMAL, 'Migration summary ⏩️ a.yml ➡️ b.yml' ),
               Migration::ReportLog::Entry.new( Verbosity::NORMAL, '' ),
               Migration::ReportLog::Entry.new( Verbosity::NORMAL, "  ✏️  Changes:  2\n  🔬 Verification:  re-parse ✅" ),
               Migration::ReportLog::Entry.new( Verbosity::OBNOXIOUS, 'Lines 1–3  UNCHANGED  :project' ),
               Migration::ReportLog::Entry.new( Verbosity::NORMAL, "Action required (1):\n • Line 2 — x ↳ y" ),
               Migration::ReportLog::Entry.new( Verbosity::NORMAL, '🟡 Likely ready to use' )]
    transcript = [{ id: 'q', title: 'Move it?', answer: :move, defaulted: false, source: :user }]
    expect( described_class.render( entries, verbosity: Verbosity::NORMAL, transcript: transcript ) ).to eq( <<~TEXT )
      Migration summary: a.yml -> b.yml

        Changes:  2
        Verification:  re-parse ok
      Action required (1):
       • Line 2 — x ↳ y
      Likely ready to use

      Interview transcript
       • q: Move it? -> :move (user)
    TEXT
  end

  it 'writes UTF-8 with LF endings' do
    files = InMemoryFileWrapper.new( directories: ['/w'] )
    described_class.write( '/w/r.log', "a ↳ b\n".encode( Encoding::UTF_16LE ), files )
    expect( files['/w/r.log'] ).to eq( "a ↳ b\n".b )
  end
end

describe Migration::ReportLog do
  it 'leaves glyphs out of the console when decorations are off, but keeps them for the report file' do
    loginator = MigrationHelper::CapturingLoginator.new( decorators: false )
    log = described_class.new( loginator: loginator )
    log.line( '  ✏️  Changes:  2' )
    log.line( 'Line 3  RENAMED  :a ↳ :b ➡️ :c' )
    log.list( ['re-parse ✅'], 'Action required (1):' )
    expect( loginator.text ).to eq( "  Changes:  2\nLine 3  RENAMED  :a ↳ :b -> :c\nAction required (1):\n • re-parse ok" )
    expect( log.entries.first.text ).to eq( '  ✏️  Changes:  2' )
  end

  it 'keeps glyphs when decorations are on' do
    loginator = MigrationHelper::CapturingLoginator.new
    described_class.new( loginator: loginator ).line( '🟢 Very likely' )
    expect( loginator.text ).to eq( '🟢 Very likely' )
  end
end
