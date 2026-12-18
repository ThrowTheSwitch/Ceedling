# =========================================================================
#   Ceedling - Test-Centered Build System for C
#   ThrowTheSwitch.org
#   Copyright (c) 2010-26 Mike Karlesky, Mark VanderVoord, & Greg Williams
#   SPDX-License-Identifier: MIT
# =========================================================================

require 'set'
require 'migration/errors'
require 'migration/document/entry'
require 'migration/document/key_path'
require 'migration/document/psych_compat'
require 'migration/document/spans'

module Migration

  # The one mapping a configuration file holds, or nil for a file with no data
  module DocumentRoot
    def self.of(stream)
      documents = stream.children
      raise ParseError.new( 'The file holds several YAML documents. A Ceedling project configuration is a single document.' ) if documents.length > 1
      return nil if documents.empty?

      root = documents.first.root
      return nil if root.nil? || (root.is_a?( Psych::Nodes::Scalar ) && root.value.empty?)

      ensure_mapping!( root )
      return root
    end

    def self.ensure_mapping!(root)
      return if root.is_a?( Psych::Nodes::Mapping )

      raise ParseError.new( 'The top level of the file is not a mapping of configuration sections (such as :project:).', line: root.start_line + 1 )
    end

    private_class_method :ensure_mapping!
  end

  # Every mapping entry and sequence item in a configuration, by key path, with the text
  # positions edits need. Built from Psych's node tree, which carries positions but no
  # comments; comments are recovered separately from the text (CommentMap).
  #
  # Alongside entries the index records what makes text editing unsafe: anchors that an
  # alias refers to (editing one changes every place it is used) and mappings that pull
  # keys in through a `<<:` merge (those keys have no text of their own to edit).
  class NodeIndex
    MERGE_KEY = '<<'

    attr_reader :entries, :merges, :scalar_spans

    def initialize(stream, lines)
      @lines = lines
      @entries = {}
      @children = Hash.new { |hash, key| hash[key] = [] }
      @merges = Set.new
      @scalar_spans = []
      @anchored = {}
      @aliased = Set.new
      @alias_lines = []
      index( stream )
    end

    def index(stream)
      index_root( DocumentRoot.of( stream ) )
      @children.default_proc = nil
      freeze
    end
    private :index

    def entry(path)
      return @entries[path]
    end

    def children(path)
      return @children.fetch( path, [] )
    end

    # Spans (first line, last line) of anchored nodes that at least one alias refers to
    def protected_spans
      return @aliased.filter_map { |name| @anchored[name] }
    end

    def protected?(first_line, last_line)
      return protected_spans.any? { |first, last| first <= last_line && last >= first_line }
    end

    # True when lines first..last hold an alias, or an anchor an alias refers to
    def aliasing?(first_line, last_line)
      return true if @alias_lines.any? { |line| line.between?( first_line, last_line ) }

      return protected_spans.any? { |first, _last| first.between?( first_line, last_line ) }
    end

    private

    def index_root(root)
      return if root.nil?

      record_node( root )
      index_mapping( root, [] )
    end

    def index_mapping(mapping, path)
      mapping.children.each_slice( 2 ) do |key_node, value_node|
        next index_merge( key_node, value_node, path ) if merge_key?( key_node )

        index_pair( key_node, value_node, path )
      end
    end

    def merge_key?(key_node)
      return key_node.is_a?( Psych::Nodes::Scalar ) && key_node.value == MERGE_KEY && key_node.plain
    end

    def index_merge(key_node, value_node, path)
      @merges << path
      record_scalar( key_node )
      record_node( value_node )
    end

    def index_pair(key_node, value_node, path)
      # A complex (non-scalar) key never appears in a Ceedling configuration. Its contents
      # are still recorded so comment scanning treats them as data.
      return record_node( key_node ) unless key_node.is_a?( Psych::Nodes::Scalar )

      record_scalar( key_node )
      child = path + [KeyPath.key_for( key_node )]
      add_entry( Entry.new( path: child, key_node: key_node, value_node: value_node, first_line: key_node.start_line,
                            indent: key_node.start_column, content_end: content_end( value_node ) ) )
      index_value( value_node, child )
    end

    def index_sequence(sequence, path)
      sequence.children.each_with_index do |item, i|
        first_line, indent = dash_position( item, sequence )
        add_entry( Entry.new( path: path + [i], key_node: nil, value_node: item, first_line: first_line,
                              indent: indent, content_end: content_end( item ) ) )
        index_value( item, path + [i] )
      end
    end

    def index_value(node, path)
      record_node( node )
      case node
      when Psych::Nodes::Mapping  then index_mapping( node, path )
      when Psych::Nodes::Sequence then index_sequence( node, path )
      end
    end

    def add_entry(entry)
      @entries[entry.path] = entry
      @children[entry.parent_path] << entry
    end

    # Anchors, aliases, and scalar positions. An Alias also answers #anchor, naming what
    # it refers to, so it must be told apart from the anchored node itself.
    def record_node(node)
      if node.is_a?( Psych::Nodes::Alias )
        @alias_lines << node.start_line
        return @aliased << node.anchor
      end

      @anchored[node.anchor] = [node.start_line, content_end( node ).first] if node.respond_to?( :anchor ) && node.anchor
      record_scalar( node ) if node.is_a?( Psych::Nodes::Scalar )
    end

    def record_scalar(node)
      last_line, last_column = content_end( node )
      @scalar_spans << [node.start_line, node.start_column, last_line, last_column]
    end

    def content_end(node)
      return Spans.content_end( node, @lines )
    end

    def dash_position(item, sequence)
      return Spans.dash_position( item, sequence, @lines )
    end
  end
end
