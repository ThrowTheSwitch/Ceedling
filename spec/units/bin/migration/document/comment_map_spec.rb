# =========================================================================
#   Ceedling - Test-Centered Build System for C
#   ThrowTheSwitch.org
#   Copyright (c) 2010-26 Mike Karlesky, Mark VanderVoord, & Greg Williams
#   SPDX-License-Identifier: MIT
# =========================================================================


require 'spec_helper'
require 'migration_helper'

describe Migration::CommentMap do
  include MigrationHelper

  def comments(yaml)
    return migration_document( yaml ).comments
  end

  let(:map) do
    comments( <<~YAML )
      ---
      # heading
      :a: 1   # trailing
        # indented comment
      :b: "x # y"
      :c: |
        # inside a block scalar
      :d: x#y

      :e: [1, 2]  # flow
      ...
    YAML
  end

  it 'classifies each line' do
    expect( (0..10).map { |line| map.kind( line ) } ).to eq(
      [:directive, :comment, :content, :comment, :content, :content, :content, :content, :blank, :content, :directive]
    )
  end

  it 'finds comments, but not # inside scalars or without whitespace before it' do
    expect( map.comment( 1 ) ).to eq( '# heading' )
    expect( map.comment( 2 ) ).to eq( '# trailing' )
    expect( map.comment_column( 2 ) ).to eq( 8 )
    expect( map.comment( 4 ) ).to be_nil
    expect( map.comment( 6 ) ).to be_nil
    expect( map.comment( 7 ) ).to be_nil
    expect( map.comment( 9 ) ).to eq( '# flow' )
  end

  it 'tells trailing comments from comment-only lines' do
    expect( map.trailing_comment?( 2 ) ).to be( true )
    expect( map.trailing_comment?( 1 ) ).to be( false )
    expect( map.trailing_comment?( 4 ) ).to be( false )
  end

  it 'lists comments within a range as [line, comment] pairs' do
    expect( map.comments_within( 0, 4 ) ).to eq( [[1, '# heading'], [2, '# trailing'], [3, '# indented comment']] )
  end

  describe '#leading_lines' do
    let(:map) { comments( "# far\n\n# one\n# two\n:a: 1\n  # deep\n:b: 2\n" ) }

    it 'takes the comment lines directly above, stopping at a blank line' do
      expect( map.leading_lines( 4 ) ).to eq( [2, 3] )
    end

    it 'takes only comments indented at least as far as the entry' do
      expect( map.leading_lines( 6, 0 ) ).to eq( [5] )
      expect( map.leading_lines( 6, 4 ) ).to eq( [] )
    end

    it 'is empty without comments above' do
      expect( map.leading_lines( 0 ) ).to eq( [] )
    end
  end

  it 'treats a # following a tab as a comment' do
    expect( comments( ":a: 1\t# tab\n" ).comment( 0 ) ).to eq( '# tab' )
  end
end
