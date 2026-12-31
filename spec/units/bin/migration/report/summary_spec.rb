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
require 'ceedling/interview/interview'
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

  it 'gives a banner block of counts, the action list, then the verdict on the result' do
    described_class.new( log: log, verbosity: Verbosity::NORMAL ).report( report( events ) )
    expect( loginator.text ).to eq( <<~TEXT.chomp )
      --------------------
      🟠 MIGRATION SUMMARY
      --------------------
      CHANGES:  2
      NOTICES:  1
      WARNINGS: 0
      ERRORS:   0

      Action required (2):
       • Line 9  unmigrated :a. Fix it by hand.
       • Line 14  unmigrated :a. Look again.
      🟠 project.1.2.3.yml probably needs manual work before use. Some configuration could not be migrated or may be rejected; the 2 items above are yours to finish.
    TEXT
  end

  it 'keeps the same four counts at OBNOXIOUS, right-aligned' do
    many = Array.new( 10 ) { |i| event( 'RENAMED', i + 1 ) } + [event( 'NOTICE', 20 )]
    described_class.new( log: log, verbosity: Verbosity::OBNOXIOUS ).report( report( many ) )
    expect( loginator.text( Verbosity::OBNOXIOUS ) ).to include( "CHANGES:  10\nNOTICES:   1\nWARNINGS:  0\nERRORS:    0\n" )
  end

  it 'counts a notice logged only with --verbose only at OBNOXIOUS' do
    quiet = [event( 'NOTICE', nil, verbose: true ), event( 'NOTICE', 3 )]
    described_class.new( log: log, verbosity: Verbosity::NORMAL ).report( report( quiet ) )
    expect( loginator.text ).to include( 'NOTICES:  1' )

    verbose = MigrationHelper::CapturingLoginator.new
    described_class.new( log: Migration::ReportLog.new( loginator: verbose ), verbosity: Verbosity::OBNOXIOUS ).report( report( quiet ) )
    expect( verbose.text( Verbosity::OBNOXIOUS ) ).to include( 'NOTICES:  2' )
  end

  it 'leaves the reference out of an action item on added text' do
    added = event( 'ADDED', nil, action: 'Check it.' )
    described_class.new( log: log, verbosity: Verbosity::NORMAL ).report( report( [added] ) )
    expect( loginator.text ).to include( ' • added :a. Check it.' )
  end

  it 'reads <none> with nothing to do, and green' do
    described_class.new( log: log, verbosity: Verbosity::NORMAL ).report( report( [event( 'RENAMED', 3 )] ) )
    expect( loginator.text ).to start_with( "--------------------\n🟢 MIGRATION SUMMARY\n" )
    expect( loginator.text ).to include( "Action required: <none>\n🟢 project.1.2.3.yml is very likely ready to use as is." )
  end

  it 'reports a failure as red and the result unwritten' do
    failed = report( [event( 'ERROR', 2 )], failure: 'Bad YAML.', migrated: nil, check: nil, written: false )
    described_class.new( log: log, verbosity: Verbosity::NORMAL ).report( failed )
    expect( loginator.text ).to include( "🔴 MIGRATION SUMMARY\n", 'ERRORS:   1', '🔴 project.1.2.3.yml was not written. Bad YAML.' )
  end

  it 'names the input when no result was planned' do
    failed = report( [event( 'ERROR', nil )], output: nil, failure: 'No such file.', migrated: nil, check: nil, written: false )
    described_class.new( log: log, verbosity: Verbosity::NORMAL ).report( failed )
    expect( loginator.text ).to end_with( '🔴 project.yml could not be migrated. No such file.' )
  end

  it 'puts a dry run in the conditional' do
    described_class.new( log: log, verbosity: Verbosity::NORMAL ).report( report( [], dry_run: true, written: false ) )
    expect( loginator.text ).to end_with( '🟢 project.1.2.3.yml would very likely be ready to use as is. All changes were automatic or answered, ' \
                                          'and Ceedling accepted the result. (dry run: nothing written)' )
  end

  it 'closes --follow with a block of one line per file under the worst tier, then a verdict on each' do
    child = report( [event( 'RENAMED', 3 )], input: 'm.yml', output: 'm.1.2.3.yml' )
    described_class.new( log: log, verbosity: Verbosity::NORMAL ).combined( [report( events ), child] )
    expect( loginator.text ).to eq( <<~TEXT.chomp )
      ----------------------------
      🟠 OVERALL MIGRATION SUMMARY
      ----------------------------
      🟠 project.1.2.3.yml CHANGES 2  NOTICES 1  WARNINGS 0  ERRORS 0
      🟢 m.1.2.3.yml       CHANGES 1  NOTICES 0  WARNINGS 0  ERRORS 0

      🟠 project.1.2.3.yml probably needs manual work before use. Some configuration could not be migrated or may be rejected; the 2 items above are yours to finish.
      🟢 m.1.2.3.yml is very likely ready to use as is. All changes were automatic or answered, and Ceedling accepted the result.
    TEXT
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
  let( :wrapper ) { Interview::Renderer.new( output: StringIO.new, width: 40 ) }

  it 'wraps a line on the console under its hang, keeping the record whole' do
    loginator = MigrationHelper::CapturingLoginator.new
    log = described_class.new( loginator: loginator, wrapper: wrapper )
    text = 'Line 3   NOTICE one two three four five six seven eight nine'
    log.line( text, hang: 16 )
    expect( loginator.text ).to eq( "Line 3   NOTICE one two three four five\n                six seven eight nine" )
    expect( log.entries.last.text ).to eq( text )
  end

  it 'hangs a line with leading spaces from the margin, not from its own indent' do
    loginator = MigrationHelper::CapturingLoginator.new
    described_class.new( loginator: loginator, wrapper: wrapper ).line( '         ADDED one two three four five six seven', hang: 15 )
    expect( loginator.text ).to eq( "         ADDED one two three four five\n               six seven" )
  end

  it 'hangs under the text after the first word for :lead, and wraps list items under their text' do
    loginator = MigrationHelper::CapturingLoginator.new
    log = described_class.new( loginator: loginator, wrapper: wrapper )
    log.line( '🟢 a.yml is very likely ready to use as is, all of it', hang: :lead )
    log.list( ['Line 2  alpha beta gamma delta epsilon zeta eta'], 'Action required (1):' )
    expect( loginator.text ).to eq( "🟢 a.yml is very likely ready to use as\n   is, all of it\n" \
                                    "Action required (1):\n • Line 2  alpha beta gamma delta\n   epsilon zeta eta" )
  end

  it 'wraps on a terminal only' do
    terminal = double( 'terminal', tty?: true, winsize: [24, 30] )
    loginator = MigrationHelper::CapturingLoginator.new
    described_class.for_console( loginator: loginator, output: terminal ).line( 'word ' * 10, hang: 2 )
    described_class.for_console( loginator: loginator, output: StringIO.new ).line( 'word ' * 10, hang: 2 )
    expect( loginator.text.lines.length ).to eq( 3 )
  end

  it 'wraps nothing without a wrapper, without a hang, or in too little room' do
    loginator = MigrationHelper::CapturingLoginator.new
    long = 'word ' * 20
    described_class.new( loginator: loginator ).line( long, hang: 4 )
    described_class.new( loginator: loginator, wrapper: wrapper ).line( long )
    described_class.new( loginator: loginator, wrapper: wrapper ).line( long, hang: 25 )
    expect( loginator.text.lines.length ).to eq( 3 )
  end

  it 'draws a banner as wide as its title, its glyph left out of the record and an undecorated console' do
    loginator = MigrationHelper::CapturingLoginator.new
    log = described_class.new( loginator: loginator )
    log.banner( '🟢 MIGRATION SUMMARY' )
    expect( loginator.text ).to eq( "--------------------\n🟢 MIGRATION SUMMARY\n--------------------" )
    expect( log.entries.last.text ).to eq( "-----------------\nMIGRATION SUMMARY\n-----------------" )

    plain = MigrationHelper::CapturingLoginator.new( decorators: false )
    described_class.new( loginator: plain ).banner( '🟢 MIGRATION SUMMARY' )
    expect( plain.text ).to eq( "-----------------\nMIGRATION SUMMARY\n-----------------" )
  end

  it 'leaves glyphs out of the console when decorations are off, but keeps them for the report file' do
    loginator = MigrationHelper::CapturingLoginator.new( decorators: false )
    log = described_class.new( loginator: loginator )
    log.line( '  ✏️  Changes:  2' )
    log.line( 'Line 3  RENAMED  :a ↳ :b ➡️ :c' )
    log.list( ['re-parse ✅', 'set :a ↳ :b ⇒ TRUE'], 'Action required (1):' )
    expect( loginator.text ).to eq( "  Changes:  2\nLine 3  RENAMED  :a ↳ :b -> :c\nAction required (1):\n • re-parse ok\n • set :a ↳ :b => TRUE" )
    expect( log.entries.first.text ).to eq( '  ✏️  Changes:  2' )
  end

  it 'keeps glyphs when decorations are on' do
    loginator = MigrationHelper::CapturingLoginator.new
    described_class.new( loginator: loginator ).line( '🟢 Very likely' )
    expect( loginator.text ).to eq( '🟢 Very likely' )
  end
end
