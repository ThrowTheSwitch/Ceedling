# =========================================================================
#   Ceedling - Test-Centered Build System for C
#   ThrowTheSwitch.org
#   Copyright (c) 2010-26 Mike Karlesky, Mark VanderVoord, & Greg Williams
#   SPDX-License-Identifier: MIT
# =========================================================================

require 'ceedling/constants'
require 'ceedling/exceptions'
require 'ceedling/yaml_wrapper'
require 'ceedling/interview/interview'
require 'migration/source/source_text'
require 'migration/source/text_writer'
require 'migration/document/config_document'
require 'migration/file_migrator'
require 'migration/rules/rule'

# Runs migration rules over YAML text the way the migrate command does, minus files and
# logging, so rule specs state an input, an expected output, and expected events.
module MigrationHelper
  Context = Struct.new( :era, :target_version, keyword_init: true )

  def migration_loader
    yaml_wrapper = YamlWrapper.new( { file_wrapper: nil } )
    return ->(text) { yaml_wrapper.load_string( text ) }
  end

  def migration_document(yaml)
    return Migration::ConfigDocument.build( source: Migration::SourceText.read( yaml.b ), filename: 'project.yml', loader: migration_loader )
  end

  # Runs `rules` (an Array of Rule classes, or one) over `yaml` and returns the outcome.
  # `answers` scripts interview questions by id; unanswered questions take their safe
  # default, as an unattended run does.
  def migrate_yaml(yaml, rules, answers: nil, era: '0.31', target_version: '1.2.3')
    session = answers.nil? ? nil : Interview::Session.new( source: Interview::ScriptedSource.new( answers: answers ),
                                                           renderer: Interview::Renderer.new( output: StringIO.new ) )
    context = Context.new( era: era, target_version: target_version )
    migrator = Migration::FileMigrator.new( loader: migration_loader, context: context, session: session )
    return migrator.run( migration_document( yaml ), [Migration::Step.new( 'test', Array( rules ) )] )
  end

  # The migrated text, exactly as it would be written
  def migrated_text(outcome)
    return Migration::TextWriter.render( outcome.document.source ).force_encoding( Encoding::UTF_8 )
  end

  # [display label, first original line, change] for each event, for compact expectations
  def event_summary(outcome)
    return outcome.events.map { |event| [event.display_label, event.first_line, event.change] }
  end
end
