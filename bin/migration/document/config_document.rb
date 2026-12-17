# =========================================================================
#   Ceedling - Test-Centered Build System for C
#   ThrowTheSwitch.org
#   Copyright (c) 2010-26 Mike Karlesky, Mark VanderVoord, & Greg Williams
#   SPDX-License-Identifier: MIT
# =========================================================================

require 'migration/errors'
require 'migration/document/psych_compat'
require 'migration/document/node_index'
require 'migration/document/comment_map'
require 'migration/document/style_profile'

module Migration

  # One immutable snapshot of a configuration file, seen three ways at once: as text lines,
  # as a key-path index of YAML nodes with positions, and as the data Ceedling would load.
  # Rules read all three; edits change only the text; and a new snapshot is built from the
  # edited text after every version step, so each step sees what the one before produced.
  class ConfigDocument
    attr_reader :source, :filename, :index, :comments, :style, :data

    # `loader` turns text into data the way Ceedling loads a project file
    def self.build(source:, filename:, loader:)
      stream = PsychCompat.parse( source.text, filename )
      index = NodeIndex.new( stream, source.lines )
      return new( source: source, filename: filename, index: index, data: load_data( source, loader ) )
    end

    def self.load_data(source, loader)
      data = loader.call( source.text )
      return data.nil? ? {} : data
    end

    private_class_method :load_data

    def initialize(source:, filename:, index:, data:)
      @source = source
      @filename = filename
      @index = index
      @comments = CommentMap.new( source.lines, index.scalar_spans )
      @style = StyleProfile.new( index, source.lines )
      @data = data
      freeze
    end

    def lines
      return @source.lines
    end

    def entry(path)
      return @index.entry( path )
    end

    def children(path)
      return @index.children( path )
    end

    def present?(path)
      return !entry( path ).nil?
    end

    # The loaded value at `path`, or `default` when the path does not exist in the data
    def value(path, default = nil)
      found, value = dig( path )
      return found ? value : default
    end

    # True when the data holds `path` but the text has no entry for it: the key arrives
    # through a `<<:` merge or lives inside an aliased node, so it cannot be edited where
    # it is used
    def indirect?(path)
      return dig( path ).first && !present?( path )
    end

    # A new snapshot of edited lines, re-parsed and re-indexed
    def with_lines(lines, loader:)
      return self.class.build( source: @source.with_lines( lines ), filename: @filename, loader: loader )
    end

    private

    def dig(path)
      path.reduce( [true, @data] ) do |(found, node), part|
        return [false, nil] unless found && contains?( node, part )

        [true, node[part]]
      end
    end

    def contains?(node, part)
      return node.key?( part ) if node.is_a?( Hash )
      return part.is_a?( Integer ) && part >= 0 && part < node.length if node.is_a?( Array )

      return false
    end
  end
end
