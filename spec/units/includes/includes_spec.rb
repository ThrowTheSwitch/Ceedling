# =========================================================================
#   Ceedling - Test-Centered Build System for C
#   ThrowTheSwitch.org
#   Copyright (c) 2010-26 Mike Karlesky, Mark VanderVoord, & Greg Williams
#   SPDX-License-Identifier: MIT
# =========================================================================

require 'set'
require 'spec_helper'
require 'ceedling/includes/includes'
require 'fuzz'
require 'ceedling/exceptions'

describe "Includes serialization" do
  it "produces valid hash structure" do
    original = [
      UserInclude.new("header.h"),
      SystemInclude.new("stdio.h"),
      MockInclude.new("mock_module.h")
    ]
    
    hashes = Includes.to_hashes(original)
    
    expect(hashes.length).to eq(3)
    
    expect(hashes[0]).to have_key('type')
    expect(hashes[0]).to have_key('filepath')
    expect(hashes[0]['type']).to eq('user')
    expect(hashes[0]['filepath']).to eq('header.h')
    
    expect(hashes[1]['type']).to eq('system')
    expect(hashes[1]['filepath']).to eq('stdio.h')
    
    expect(hashes[2]['type']).to eq('mock')
    expect(hashes[2]['filepath']).to eq('mock_module.h')
  end

  describe "round-trip serialization" do
    it "serializes and deserializes a single UserInclude" do
      original = [UserInclude.new("header.h")]
      
      hashes = Includes.to_hashes(original)
      restored = Includes.from_hashes(hashes)
      
      expect(restored.length).to eq(1)
      expect(restored[0]).to eq(original[0])
      expect(restored[0].filename).to eq(original[0].filename)
      expect(restored[0].filepath).to eq(original[0].filepath)
      expect("#{restored[0]}").to eq("#{original[0]}")
    end

    it "serializes and deserializes a single SystemInclude" do
      original = [SystemInclude.new("stdio.h")]
      
      hashes = Includes.to_hashes(original)
      restored = Includes.from_hashes(hashes)
      
      expect(restored.length).to eq(1)
      expect(restored[0]).to eq(original[0])
      expect(restored[0].filename).to eq(original[0].filename)
      expect(restored[0].filepath).to eq(original[0].filepath)
      expect("#{restored[0]}").to eq("#{original[0]}")
    end

    it "serializes and deserializes a single MockInclude" do
      original = [MockInclude.new("mock_module.h")]
      
      hashes = Includes.to_hashes(original)
      restored = Includes.from_hashes(hashes)
      
      expect(restored.length).to eq(1)
      expect(restored[0]).to eq(original[0])
      expect(restored[0].filename).to eq(original[0].filename)
      expect(restored[0].filepath).to eq(original[0].filepath)
      expect("#{restored[0]}").to eq("#{original[0]}")
    end

    it "serializes and deserializes a single bare Include (undifferentiated user vs. system)" do
      original = [Include.new("header.h")]

      hashes = Includes.to_hashes(original)
      restored = Includes.from_hashes(hashes)

      expect(hashes[0]['type']).to eq('bare')
      expect(restored.length).to eq(1)
      expect(restored[0].class).to eq(Include)
      expect(restored[0]).to eq(original[0])
      expect(restored[0].filename).to eq(original[0].filename)
      expect(restored[0].filepath).to eq(original[0].filepath)
    end

    it "serializes and deserializes mixed include types" do
      original = [
        SystemInclude.new("stdio.h"),
        UserInclude.new("header.h"),
        MockInclude.new("mock_module.h"),
        SystemInclude.new("stdlib.h"),
        UserInclude.new("config.h")
      ]
      
      hashes = Includes.to_hashes(original)
      restored = Includes.from_hashes(hashes)
      
      expect(restored.length).to eq(5)
      
      # Verify each include matches original
      original.each_with_index do |orig, idx|
        expect(restored[idx]).to eq(orig)
        expect(restored[idx].class).to eq(orig.class)
        expect(restored[idx].filename).to eq(orig.filename)
        expect(restored[idx].filepath).to eq(orig.filepath)
        expect("#{restored[idx]}").to eq("#{orig}")
      end
    end

    it "preserves order during serialization round-trip" do
      original = [
        UserInclude.new("first.h"),
        SystemInclude.new("second.h"),
        MockInclude.new("third.h"),
        UserInclude.new("fourth.h")
      ]
      
      hashes = Includes.to_hashes(original)
      restored = Includes.from_hashes(hashes)
      
      expect(restored.map(&:filename)).to eq(["first.h", "second.h", "third.h", "fourth.h"])
    end

    it "handles includes with an include_path override during serialization" do
      original = [
        UserInclude.new("path/to/header.h", include_path: "path/to/header.h"),
        SystemInclude.new("sys/stdio.h", include_path: "sys/stdio.h"),
        MockInclude.new("mocks/mock_module.h")
      ]

      hashes = Includes.to_hashes(original)
      restored = Includes.from_hashes(hashes)

      expect(restored.length).to eq(3)
      expect(restored[0].filepath).to eq("path/to/header.h")
      expect(restored[1].filepath).to eq("sys/stdio.h")
      expect(restored[2].filepath).to eq("mocks/mock_module.h")
      # `include_path` must itself round-trip, not merely `filepath` -- otherwise a cached
      # build silently reverts to filename-only rendering on its next, cache-hit run.
      expect("#{restored[0]}").to eq('#include "path/to/header.h"')
      expect("#{restored[1]}").to eq('#include <sys/stdio.h>')
    end

    it "round-trips include_path, and has it take rendering precedence over filepath/filename" do
      original = [
        SystemInclude.new("/usr/include/x86_64-linux-gnu/sys/stat.h", include_path: "sys/stat.h")
      ]

      hashes = Includes.to_hashes(original)
      restored = Includes.from_hashes(hashes)

      expect(restored.length).to eq(1)
      expect(restored[0].filepath).to eq("/usr/include/x86_64-linux-gnu/sys/stat.h")
      expect(restored[0].include_path).to eq("sys/stat.h")
      expect("#{restored[0]}").to eq("#include <sys/stat.h>")
    end

    it "handles empty array" do
      original = []
      
      hashes = Includes.to_hashes(original)
      restored = Includes.from_hashes(hashes)
      
      expect(hashes).to eq([])
      expect(restored).to eq([])
    end
  end

  describe "error handling" do
    it "raises error for invalid include type in to_hashes" do
      invalid_include = Object.new
      
      expect {
        Includes.to_hashes([invalid_include])
      }.to raise_error(ArgumentError, /Unknown Include type/)
    end

    it "raises error for hash missing type key in from_hashes" do
      invalid_hash = [{ 'filepath' => 'header.h' }]
      
      expect {
        Includes.from_hashes(invalid_hash)
      }.to raise_error(ArgumentError, /Hash missing 'type' key/)
    end

    it "raises error for hash missing filepath key in from_hashes" do
      invalid_hash = [{ 'type' => 'user' }]
      
      expect {
        Includes.from_hashes(invalid_hash)
      }.to raise_error(ArgumentError, /Hash missing 'filepath' key/)
    end

    it "raises error for invalid type value in from_hashes" do
      invalid_hash = [{ 'type' => 'invalid', 'filepath' => 'header.h' }]
      
      expect {
        Includes.from_hashes(invalid_hash)
      }.to raise_error(ArgumentError, /Invalid include type: invalid/)
    end
  end
end

describe "Includes filtering" do
  describe "system()" do
    it "extracts only SystemInclude objects from mixed list" do
      includes = [
        UserInclude.new("header.h"),
        SystemInclude.new("stdio.h"),
        MockInclude.new("mock_module.h"),
        SystemInclude.new("stdlib.h"),
        UserInclude.new("config.h")
      ]
      
      system_includes = Includes.system(includes)
      
      expect(system_includes.length).to eq(2)
      expect(system_includes[0]).to be_a(SystemInclude)
      expect(system_includes[0].filename).to eq("stdio.h")
      expect(system_includes[1]).to be_a(SystemInclude)
      expect(system_includes[1].filename).to eq("stdlib.h")
    end

    it "returns empty array when no SystemInclude objects present" do
      includes = [
        UserInclude.new("header.h"),
        MockInclude.new("mock_module.h"),
        UserInclude.new("config.h")
      ]
      
      system_includes = Includes.system(includes)
      
      expect(system_includes).to eq([])
    end

    it "returns all includes when all are SystemInclude objects" do
      includes = [
        SystemInclude.new("stdio.h"),
        SystemInclude.new("stdlib.h"),
        SystemInclude.new("string.h")
      ]
      
      system_includes = Includes.system(includes)
      
      expect(system_includes.length).to eq(3)
      expect(system_includes).to eq(includes)
    end

    it "handles empty array" do
      includes = []
      
      system_includes = Includes.system(includes)
      
      expect(system_includes).to eq([])
    end
  end

  describe "user()" do
    it "extracts only UserInclude objects from mixed list" do
      includes = [
        UserInclude.new("header.h"),
        SystemInclude.new("stdio.h"),
        MockInclude.new("mock_module.h"),
        SystemInclude.new("stdlib.h"),
        UserInclude.new("config.h")
      ]
      
      user_includes = Includes.user(includes)
      
      expect(user_includes.length).to eq(3)
      expect(user_includes[0]).to be_a(UserInclude)
      expect(user_includes[0].filename).to eq("header.h")
      expect(user_includes[1]).to be_a(MockInclude)
      expect(user_includes[1].filename).to eq("mock_module.h")
      expect(user_includes[2]).to be_a(UserInclude)
      expect(user_includes[2].filename).to eq("config.h")
    end

    it "includes MockInclude objects as they are subclass of UserInclude" do
      includes = [
        UserInclude.new("header.h"),
        SystemInclude.new("stdio.h"),
        MockInclude.new("mock_module.h"),
        UserInclude.new("config.h")
      ]
      
      user_includes = Includes.user(includes)
      
      expect(user_includes.length).to eq(3)
      expect(user_includes[0]).to be_a(UserInclude)
      expect(user_includes[0].filename).to eq("header.h")
      expect(user_includes[1]).to be_a(MockInclude)
      expect(user_includes[1].filename).to eq("mock_module.h")
      expect(user_includes[2]).to be_a(UserInclude)
      expect(user_includes[2].filename).to eq("config.h")
    end

    it "returns empty array when no UserInclude objects present" do
      includes = [
        SystemInclude.new("stdio.h"),
        SystemInclude.new("stdlib.h")
      ]
      
      user_includes = Includes.user(includes)
      
      expect(user_includes).to eq([])
    end

    it "returns all includes when all are UserInclude or MockInclude objects" do
      includes = [
        UserInclude.new("header.h"),
        MockInclude.new("mock_module.h"),
        UserInclude.new("config.h")
      ]
      
      user_includes = Includes.user(includes)
      
      expect(user_includes.length).to eq(3)
      expect(user_includes).to eq(includes)
    end

    it "handles empty array" do
      includes = []
      
      user_includes = Includes.user(includes)
      
      expect(user_includes).to eq([])
    end
  end

  describe "system() and user() together" do
    it "partition includes into system and user groups" do
      includes = [
        UserInclude.new("header.h"),
        SystemInclude.new("stdio.h"),
        MockInclude.new("mock_module.h"),
        SystemInclude.new("stdlib.h"),
        UserInclude.new("config.h")
      ]
      
      system_includes = Includes.system(includes)
      user_includes = Includes.user(includes)
      
      expect(system_includes.length).to eq(2)
      expect(user_includes.length).to eq(3)
      expect(system_includes.length + user_includes.length).to eq(includes.length)
    end

    it "ensures no overlap between system and user results" do
      includes = [
        UserInclude.new("header.h"),
        SystemInclude.new("stdio.h"),
        MockInclude.new("mock_module.h")
      ]
      
      system_includes = Includes.system(includes)
      user_includes = Includes.user(includes)
      
      system_filenames = system_includes.map(&:filename)
      user_filenames = user_includes.map(&:filename)
      
      expect(system_filenames & user_filenames).to eq([])
    end
  end
end

describe "Includes sorting" do
  describe "sort!()" do
    it "moves SystemInclude objects to the beginning" do
      includes = [
        UserInclude.new("header.h"),
        SystemInclude.new("stdio.h"),
        MockInclude.new("mock_module.h"),
        SystemInclude.new("stdlib.h"),
        UserInclude.new("config.h")
      ]
      
      result = Includes.sort!(includes)
      
      expect(result.length).to eq(5)
      expect(result[0]).to be_a(SystemInclude)
      expect(result[1]).to be_a(SystemInclude)
      expect(result[2]).not_to be_a(SystemInclude)
      expect(result[3]).not_to be_a(SystemInclude)
      expect(result[4]).not_to be_a(SystemInclude)
    end

    it "mutates the original array" do
      includes = [
        UserInclude.new("header.h"),
        SystemInclude.new("stdio.h"),
        UserInclude.new("config.h")
      ]
      
      original_object_id = includes.object_id
      result = Includes.sort!(includes)
      
      expect(result.object_id).to eq(original_object_id)
      expect(includes[0]).to be_a(SystemInclude)
      expect(includes[1]).not_to be_a(SystemInclude)
      expect(includes[2]).not_to be_a(SystemInclude)
    end

    it "handles array with only SystemInclude objects" do
      includes = [
        SystemInclude.new("stdio.h"),
        SystemInclude.new("stdlib.h"),
        SystemInclude.new("string.h")
      ]
      
      Includes.sort!(includes)
      
      expect(includes.length).to eq(3)
      expect(includes[0]).to be_a(SystemInclude)
      expect(includes[1]).to be_a(SystemInclude)
      expect(includes[2]).to be_a(SystemInclude)
    end

    it "handles array with only UserInclude objects" do
      includes = [
        UserInclude.new("header.h"),
        MockInclude.new("mock_module.h"),
        UserInclude.new("config.h")
      ]

      Includes.sort!(includes)

      expect(includes.length).to eq(3)
      expect(includes[0]).to be_a(UserInclude)
      expect(includes[1]).to be_a(UserInclude)
      expect(includes[2]).to be_a(UserInclude)
    end

    # Ruby's sort/sort_by family does not guarantee a stable sort -- every UserInclude
    # here ties on the same comparator value, so a comparator-sort-based implementation
    # is free to reorder them unpredictably across Ruby versions/platforms even with no
    # actual duplicates present. This is the shape that exposed that gap in practice.
    it "preserves each group's own original relative order exactly, not just which group it ends up in" do
      header1 = UserInclude.new("header1.h")
      header2 = UserInclude.new("header2.h")
      header3 = UserInclude.new("header3.h")
      stdio   = SystemInclude.new("stdio.h")
      stdlib  = SystemInclude.new("stdlib.h")

      includes = [header1, stdio, header2, stdlib, header3]

      result = Includes.sort!(includes)

      expect(result).to eq([stdio, stdlib, header1, header2, header3])
    end

    it "handles empty array" do
      includes = []
      
      result = Includes.sort!(includes)
      
      expect(result).to eq([])
      expect(includes).to eq([])
    end

    it "handles single element array" do
      includes = [UserInclude.new("header.h")]
      
      Includes.sort!(includes)
      
      expect(includes.length).to eq(1)
      expect(includes[0].filename).to eq("header.h")
    end

    it "returns the modified array" do
      includes = [
        UserInclude.new("header.h"),
        SystemInclude.new("stdio.h")
      ]
      
      result = Includes.sort!(includes)
      
      expect(result).to be(includes)
      expect(result[0]).to be_a(SystemInclude)
    end

    it "treats UserInclude derivative as UserInclude for sorting" do
      includes = [
        MockInclude.new("mock_first.h"),
        SystemInclude.new("stdio.h"),
        UserInclude.new("header.h"),
        MockInclude.new("mock_second.h")
      ]
      
      Includes.sort!(includes)
      
      expect(includes[0]).to be_a(SystemInclude)
      expect(includes[1]).to be_a(UserInclude)
      expect(includes[2]).to be_a(UserInclude)
      expect(includes[3]).to be_a(UserInclude)
    end
  end

  describe "sort()" do
    it "returns a new sorted array without mutating original" do
      includes = [
        UserInclude.new("header.h"),
        SystemInclude.new("stdio.h"),
        UserInclude.new("config.h")
      ]
      
      original_order = includes.map(&:filename)
      result = Includes.sort(includes)
      
      expect(result.object_id).not_to eq(includes.object_id)
      expect(includes.map(&:filename)).to eq(original_order)
      expect(result[0]).to be_a(SystemInclude)
      expect(result[1]).to be_a(UserInclude)
      expect(result[2]).to be_a(UserInclude)
    end

    it "handles empty array" do
      includes = []
      
      result = Includes.sort(includes)
      
      expect(result).to eq([])
      expect(result.object_id).not_to eq(includes.object_id)
    end
  end
end

describe "Includes sanitization" do
  # A list that mixes an unresolved text with resolved headers, as a Partial's does
  describe "drop_shadowed!()" do
    # An unresolved include carries only the text as written, so its filepath has no
    # directory of its own. Beside a resolved entry for the same basename it can only
    # ever reach a file by search-path accident, and which file that is depends on
    # search order rather than on anything the test author wrote.
    #
    # A header that genuinely sits at an include root is the case this must not touch.
    # It renders bare too, but its filepath is resolved and carries a directory.
    it "drops an unresolved include shadowed by a resolved entry for the same basename" do
      includes = [
        UserInclude.new('"config.h"'),
        UserInclude.new('include/drivers/uart/config.h', include_path: 'uart/config.h'),
        UserInclude.new('include/drivers/spi/config.h', include_path: 'spi/config.h')
      ]

      result = Includes.drop_shadowed!(includes)

      expect( result.map(&:filepath) )
        .to eq(['include/drivers/uart/config.h', 'include/drivers/spi/config.h'])
    end

    it "keeps a resolved root-level header beside a resolved nested sibling" do
      includes = [
        UserInclude.new('include/config.h'),
        UserInclude.new('include/drivers/uart/config.h', include_path: 'uart/config.h')
      ]

      result = Includes.drop_shadowed!(includes)

      expect( result.map(&:filepath) )
        .to eq(['include/config.h', 'include/drivers/uart/config.h'])
    end

    it "keeps a lone unresolved include, nothing resolved shadowing it" do
      includes = [
        UserInclude.new('"config.h"'),
        UserInclude.new('include/drivers/uart/other.h', include_path: 'uart/other.h')
      ]

      result = Includes.drop_shadowed!(includes)

      expect( result.map(&:filepath) ).to include('config.h')
    end
  end

  describe "sanitize!()" do
    # Every entry of a bare or scanned list is an #include as written, and a pathless one
    # can name a different header than a same-named one with a folder
    it "keeps a pathless #include beside a same-named one with a folder" do
      includes = [Include.new('config.h'), Include.new('app/config.h')]

      expect( Includes.sanitize!(includes).map(&:filepath) ).to eq(['config.h', 'app/config.h'])
    end

    it "keeps a pathless mock beside a same-named mock with a folder" do
      includes = [MockInclude.new('mock_task.h'), MockInclude.new('other/mock_task.h')]

      expect( Includes.sanitize!(includes).map(&:filepath) ).to eq(['mock_task.h', 'other/mock_task.h'])
    end

    it "keeps a user #include beside a same-named system #include" do
      includes = [SystemInclude.new('sys/types.h'), UserInclude.new('types.h')]

      expect( Includes.sanitize!(includes).map(&:filepath) ).to eq(['sys/types.h', 'types.h'])
    end

    it "removes duplicate includes" do
      includes = [
        UserInclude.new("header.h"),
        SystemInclude.new("stdio.h"),
        UserInclude.new("header.h"),
        SystemInclude.new("stdio.h")
      ]
      
      result = Includes.sanitize!(includes)
      
      expect(result.length).to eq(2)
      expect(result[0]).to be_a(SystemInclude)
      expect(result[0].filename).to eq("stdio.h")
      expect(result[1]).to be_a(UserInclude)
      expect(result[1].filename).to eq("header.h")
    end

    it "mutates the original array" do
      includes = [
        UserInclude.new("header.h"),
        UserInclude.new("header.h")
      ]
      
      original_object_id = includes.object_id
      result = Includes.sanitize!(includes)
      
      expect(result.object_id).to eq(original_object_id)
      expect(includes.length).to eq(1)
    end

    # `sort()` test cases thoroughly cover this handling
    it "moves system includes to the beginning" do
      includes = [
        UserInclude.new("header.h"),
        SystemInclude.new("stdio.h"),
        MockInclude.new("mock_module.h"),
        SystemInclude.new("stdlib.h")
      ]
      
      Includes.sanitize!(includes)
      
      expect(includes[0]).to be_a(SystemInclude)
      expect(includes[1]).to be_a(SystemInclude)
      expect(includes[2]).to be_a(UserInclude)
      expect(includes[3]).to be_a(UserInclude)
    end

    it "handles empty array" do
      includes = []
      
      result = Includes.sanitize!(includes)
      
      expect(result).to eq([])
    end

    it "handles array with single element" do
      includes = [UserInclude.new("header.h")]
      
      result = Includes.sanitize!(includes)
      
      expect(result.length).to eq(1)
      expect(result[0].filename).to eq("header.h")
    end

    it "preserves MockInclude as UserInclude subclass" do
      includes = [
        MockInclude.new("mock_first.h"),
        SystemInclude.new("stdio.h"),
        MockInclude.new("mock_first.h")
      ]
      
      Includes.sanitize!(includes)
      
      expect(includes.length).to eq(2)
      expect(includes[0]).to be_a(SystemInclude)
      expect(includes[1]).to be_a(MockInclude)
    end

    it "applies custom rejection block" do
      includes = [
        UserInclude.new("header.h"),
        SystemInclude.new("stdio.h"),
        UserInclude.new("config.h"),
        SystemInclude.new("stdlib.h")
      ]
      
      # Reject all includes with 'std' in the filename
      result = Includes.sanitize!(includes) do |include, _all|
        include.filename.include?('std')
      end
      
      expect(result.length).to eq(2)
      expect(includes[0]).to be_a(UserInclude)
      expect(includes[1]).to be_a(UserInclude)
    end

    it "handles duplicates and custom rejection together" do
      includes = [
        UserInclude.new("header.h"),
        SystemInclude.new("stdio.h"),
        UserInclude.new("header.h"),
        UserInclude.new("test.h"),
        SystemInclude.new("stdio.h")
      ]
      
      result = Includes.sanitize!(includes) do |include, _all|
        include.filename.include?('test')
      end
      
      expect(result.length).to eq(2)
      expect(result[0]).to be_a(SystemInclude)
      expect(result[0].filename).to eq("stdio.h")
      expect(result[1]).to be_a(UserInclude)
      expect(result[1].filename).to eq("header.h")
    end

    it "returns the modified array" do
      includes = [
        UserInclude.new("header.h"),
        SystemInclude.new("stdio.h")
      ]
      
      result = Includes.sanitize!(includes)
      
      expect(result).to be(includes)
    end

    it "handles all duplicates scenario" do
      includes = [
        UserInclude.new("header.h"),
        UserInclude.new("header.h"),
        UserInclude.new("header.h")
      ]
      
      result = Includes.sanitize!(includes)
      
      expect(result.length).to eq(1)
      expect(result[0].filename).to eq("header.h")
    end

    it "handles custom rejection that removes all includes" do
      includes = [
        UserInclude.new("header.h"),
        SystemInclude.new("stdio.h")
      ]
      
      result = Includes.sanitize!(includes) { |_include, _all| true }
      
      expect(result).to eq([])
    end

    it "handles custom rejection that removes no includes" do
      includes = [
        UserInclude.new("header.h"),
        SystemInclude.new("stdio.h"),
        UserInclude.new("config.h")
      ]

      result = Includes.sanitize!(includes) { |_include, _all| false }

      expect(result.length).to eq(3)
      expect(result[0]).to be_a(SystemInclude)
    end

    it "keeps two different same-basename includes distinct, rather than deduping them as if identical" do
      includes = [
        UserInclude.new("foo/bar.h"),
        UserInclude.new("baz/bar.h")
      ]

      result = Includes.sanitize!(includes)

      expect(result.length).to eq(2)
      expect(result.map(&:filepath)).to include("foo/bar.h", "baz/bar.h")
    end

    it "still dedupes a genuine literal duplicate include of the same path" do
      includes = [
        UserInclude.new("foo/bar.h"),
        UserInclude.new("foo/bar.h")
      ]

      result = Includes.sanitize!(includes)

      expect(result.length).to eq(1)
    end
  end

  # Simple validation of sanitize() as a variant of sanitize!()
  describe "sanitize()" do
    it "returns a new array without mutating original" do
      includes = [
        UserInclude.new("header.h"),
        SystemInclude.new("stdio.h"),
        UserInclude.new("header.h")
      ]
      
      original_order = includes.map(&:filename)
      original_length = includes.length
      result = Includes.sanitize(includes)
      
      expect(result.object_id).not_to eq(includes.object_id)
      expect(includes.length).to eq(original_length)
      expect(includes.map(&:filename)).to eq(original_order)
      expect(result.length).to eq(2)
    end
  end
end

describe "Includes reconciliation" do
  describe "reconcile()" do
    it "returns intersection of bare and system includes" do
      bare = [
        Include.new("header.h"),
        Include.new("stdio.h"),
        Include.new("stdlib.h")
      ]
      
      user = []
      
      system = [
        SystemInclude.new("stdio.h"),
        SystemInclude.new("stdlib.h"),
        SystemInclude.new("string.h")
      ]
      
      result = Includes.reconcile(bare: bare, user: user, system: system)
      
      expect(result.length).to eq(2)
      expect(result[0]).to be_a(SystemInclude)
      expect(result[0].filename).to eq("stdio.h")
      expect(result[1]).to be_a(SystemInclude)
      expect(result[1].filename).to eq("stdlib.h")
    end

    it "returns intersection of bare and user includes" do
      bare = [
        Include.new("header.h"),
        Include.new("config.h"),
        Include.new("stdio.h")
      ]
      
      user = [
        UserInclude.new("header.h"),
        UserInclude.new("config.h"),
        UserInclude.new("extra.h")
      ]
      
      system = []
      
      result = Includes.reconcile(bare: bare, user: user, system: system)
      
      expect(result.length).to eq(2)
      expect(result[0]).to be_a(UserInclude)
      expect(result[0].filename).to eq("header.h")
      expect(result[1]).to be_a(UserInclude)
      expect(result[1].filename).to eq("config.h")
    end

    it "returns combined intersection of bare with both user and system includes" do
      bare = [
        Include.new("header.h"),
        Include.new("stdio.h"),
        Include.new("config.h"),
        Include.new("stdlib.h")
      ]
      
      user = [
        UserInclude.new("header.h"),
        UserInclude.new("config.h"),
        UserInclude.new("extra.h")
      ]
      
      system = [
        SystemInclude.new("stdio.h"),
        SystemInclude.new("stdlib.h"),
        SystemInclude.new("string.h")
      ]
      
      result = Includes.reconcile(bare: bare, user: user, system: system)
      
      expect(result.length).to eq(4)
      expect(result[0]).to be_a(SystemInclude)
      expect(result[0].filename).to eq("stdio.h")
      expect(result[1]).to be_a(SystemInclude)
      expect(result[1].filename).to eq("stdlib.h")
      expect(result[2]).to be_a(UserInclude)
      expect(result[2].filename).to eq("header.h")
      expect(result[3]).to be_a(UserInclude)
      expect(result[3].filename).to eq("config.h")
    end

    it "places system includes before user includes" do
      bare = [
        Include.new("header.h"),
        Include.new("stdio.h")
      ]
      
      user = [UserInclude.new("header.h")]
      system = [SystemInclude.new("stdio.h")]
      
      result = Includes.reconcile(bare: bare, user: user, system: system)
      
      expect(result[0]).to be_a(SystemInclude)
      expect(result[1]).to be_a(UserInclude)
    end

    it "handles MockInclude as UserInclude subclass" do
      bare = [
        Include.new("mock_module.h"),
        Include.new("stdio.h")
      ]
      
      user = [
        MockInclude.new("mock_module.h"),
        UserInclude.new("header.h")
      ]
      
      system = [SystemInclude.new("stdio.h")]
      
      result = Includes.reconcile(bare: bare, user: user, system: system)
      
      expect(result.length).to eq(2)
      expect(result[0]).to be_a(SystemInclude)
      expect(result[1]).to be_a(MockInclude)
      expect(result[1].filename).to eq("mock_module.h")
    end

    it "returns empty array when bare is empty" do
      bare = []
      user = [UserInclude.new("header.h")]
      system = [SystemInclude.new("stdio.h")]
      
      result = Includes.reconcile(bare: bare, user: user, system: system)
      
      expect(result).to eq([])
    end

    it "returns empty array when no intersections exist" do
      bare = [
        Include.new("header.h"),
        Include.new("stdio.h")
      ]
      
      user = [UserInclude.new("config.h")]
      system = [SystemInclude.new("stdlib.h")]
      
      result = Includes.reconcile(bare: bare, user: user, system: system)
      
      expect(result).to eq([])
    end

    it "handles empty user includes" do
      bare = [
        Include.new("stdio.h"),
        Include.new("stdlib.h")
      ]
      
      user = []
      
      system = [
        SystemInclude.new("stdio.h"),
        SystemInclude.new("stdlib.h")
      ]
      
      result = Includes.reconcile(bare: bare, user: user, system: system)
      
      expect(result.length).to eq(2)
      expect(result.all? { |inc| inc.is_a?(SystemInclude) }).to be true
    end

    it "handles empty system includes" do
      bare = [
        Include.new("header.h"),
        Include.new("config.h")
      ]
      
      user = [
        UserInclude.new("header.h"),
        UserInclude.new("config.h")
      ]
      
      system = []
      
      result = Includes.reconcile(bare: bare, user: user, system: system)
      
      expect(result.length).to eq(2)
      expect(result.all? { |inc| inc.is_a?(UserInclude) }).to be true
    end

    it "handles all empty arrays" do
      result = Includes.reconcile(bare: [], user: [], system: [])
      
      expect(result).to eq([])
    end

    it "filters out user includes not in bare list" do
      bare = [
        Include.new("header.h")
      ]
      
      user = [
        UserInclude.new("header.h"),
        UserInclude.new("config.h"),
        UserInclude.new("extra.h")
      ]
      
      system = []
      
      result = Includes.reconcile(bare: bare, user: user, system: system)
      
      expect(result.length).to eq(1)
      expect(result[0].filename).to eq("header.h")
    end

    it "filters out system includes not in bare list" do
      bare = [
        Include.new("stdio.h")
      ]
      
      user = []
      
      system = [
        SystemInclude.new("stdio.h"),
        SystemInclude.new("stdlib.h"),
        SystemInclude.new("string.h")
      ]
      
      result = Includes.reconcile(bare: bare, user: user, system: system)
      
      expect(result.length).to eq(1)
      expect(result[0].filename).to eq("stdio.h")
    end

    it "handles duplicate filenames in bare list" do
      bare = [
        Include.new("header.h"),
        Include.new("header.h"),
        Include.new("stdio.h")
      ]
      
      user = [UserInclude.new("header.h")]
      system = [SystemInclude.new("stdio.h")]
      
      result = Includes.reconcile(bare: bare, user: user, system: system)
      
      # Should still only return one of each
      expect(result.length).to eq(2)
      expect(result[0].filename).to eq("stdio.h")
      expect(result[1].filename).to eq("header.h")
    end

    it "raises ArgumentError when bare is not an array" do
      expect {
        Includes.reconcile(bare: "not an array", user: [], system: [])
      }.to raise_error(ArgumentError, "`bare` must be an Array of Include objects")
    end

    it "raises ArgumentError when bare contains non-Include objects" do
      expect {
        Includes.reconcile(bare: ["string"], user: [], system: [])
      }.to raise_error(ArgumentError, "`bare` must be an Array of Include objects")
    end

    it "raises ArgumentError when user is not an array" do
      expect {
        Includes.reconcile(bare: [], user: "not an array", system: [])
      }.to raise_error(ArgumentError, "`user` must be an Array of UserInclude objects")
    end

    it "raises ArgumentError when user contains non-UserInclude objects" do
      expect {
        Includes.reconcile(bare: [], user: [SystemInclude.new("stdio.h")], system: [])
      }.to raise_error(ArgumentError, "`user` must be an Array of UserInclude objects")
    end

    it "raises ArgumentError when system is not an array" do
      expect {
        Includes.reconcile(bare: [], user: [], system: "not an array")
      }.to raise_error(ArgumentError, "`system` must be an Array of SystemInclude objects")
    end

    it "raises ArgumentError when system contains non-SystemInclude objects" do
      expect {
        Includes.reconcile(bare: [], user: [], system: [UserInclude.new("header.h")])
      }.to raise_error(ArgumentError, "`system` must be an Array of SystemInclude objects")
    end

    it "accepts MockInclude objects in user array" do
      bare = [Include.new("mock_module.h")]
      user = [MockInclude.new("mock_module.h")]
      system = []
      
      expect {
        result = Includes.reconcile(bare: bare, user: user, system: system)
        expect(result.length).to eq(1)
        expect(result[0]).to be_a(MockInclude)
      }.not_to raise_error
    end

    it "handles complex mixed scenario with all include types" do
      bare = [
        Include.new("stdio.h"),
        Include.new("header.h"),
        Include.new("mock_module.h"),
        Include.new("stdlib.h"),
        Include.new("config.h"),
        Include.new("string.h"),
        Include.new("utils.h")
      ]
      
      user = [
        UserInclude.new("header.h"),
        MockInclude.new("mock_module.h"),
        UserInclude.new("config.h"),
        UserInclude.new("extra.h")
      ]
      
      system = [
        SystemInclude.new("stdio.h"),
        SystemInclude.new("stdlib.h"),
        SystemInclude.new("math.h")
      ]
      
      result = Includes.reconcile(bare: bare, user: user, system: system)
      
      expect(result.length).to eq(5)
      
      # Verify system includes come first
      expect(result[0]).to be_a(SystemInclude)
      expect(result[0].filename).to eq("stdio.h")
      expect(result[1]).to be_a(SystemInclude)
      expect(result[1].filename).to eq("stdlib.h")
      
      # Verify user includes come after
      expect(result[2]).to be_a(UserInclude)
      expect(result[2].filename).to eq("header.h")
      expect(result[3]).to be_a(MockInclude)
      expect(result[3].filename).to eq("mock_module.h")
      expect(result[4]).to be_a(UserInclude)
      expect(result[4].filename).to eq("config.h")
      
      # Verify excluded includes
      result_filenames = result.map(&:filename)
      expect(result_filenames).not_to include("string.h")
      expect(result_filenames).not_to include("utils.h")
      expect(result_filenames).not_to include("extra.h")
      expect(result_filenames).not_to include("math.h")
    end

    it "returns new array without mutating input arrays" do
      bare = [
        Include.new("header.h"),
        Include.new("stdio.h")
      ]
      
      user = [UserInclude.new("header.h")]
      system = [SystemInclude.new("stdio.h")]
      
      bare_original = bare.dup
      user_original = user.dup
      system_original = system.dup
      
      result = Includes.reconcile(bare: bare, user: user, system: system)
      
      expect(bare).to eq(bare_original)
      expect(user).to eq(user_original)
      expect(system).to eq(system_original)
      expect(result.object_id).not_to eq(bare.object_id)
    end

    it "handles large lists efficiently" do
      bare = (1..100).map { |i| Include.new("header#{i}.h") } +
             (1..100).map { |i| Include.new("sys#{i}.h") }
      
      user = (1..50).map { |i| UserInclude.new("header#{i}.h") }
      system = (1..50).map { |i| SystemInclude.new("sys#{i}.h") }
      
      result = Includes.reconcile(bare: bare, user: user, system: system)
      
      expect(result.length).to eq(100)
      
      # Verify system includes come first
      system_count = result.take_while { |inc| inc.is_a?(SystemInclude) }.count
      expect(system_count).to eq(50)
      
      # Verify user includes come after
      user_count = result.drop(50).count { |inc| inc.is_a?(UserInclude) }
      expect(user_count).to eq(50)
    end

    it "matches a bare entry against a candidate with more resolved path than the bare text carries" do
      # A bare, unqualified #include ("header.h") commonly resolves to a candidate
      # reported with a fuller, actual location by directives-only preprocessing --
      # a bare entry with less path than its candidate is the realistic case, not the
      # other way around, since the candidate reflects where the compiler actually found it.
      bare = [
        Include.new("header.h"),
        Include.new("types.h")
      ]

      user = [UserInclude.new("subdir/header.h")]
      system = [SystemInclude.new("sys/types.h")]

      result = Includes.reconcile(bare: bare, user: user, system: system)

      expect(result.length).to eq(2)
      expect(result[0].filepath).to eq("sys/types.h")
      expect(result[1].filepath).to eq("subdir/header.h")
    end

    it "matches a bare entry with more resolved path than its candidate carries" do
      # A module source's own bare-includes extraction can resolve a quoted #include
      # via the including file's own directory (real, standard C search behavior)
      # even when the candidate side -- text-scanned via fallback preprocessing --
      # only ever sees the literal, unresolved #include text.
      bare = [
        Include.new("src/conditional_module.h"),
        Include.new("src/optional_dep.h")
      ]

      user = [
        UserInclude.new("conditional_module.h"),
        UserInclude.new("optional_dep.h")
      ]

      system = []

      result = Includes.reconcile(bare: bare, user: user, system: system)

      expect(result.length).to eq(2)
      expect(result.map(&:filepath)).to include("conditional_module.h", "optional_dep.h")
    end

    it "keeps two genuinely different same-basename candidates distinct when each bare entry carries its own disambiguating path" do
      bare = [
        Include.new("foo/bar.h"),
        Include.new("baz/bar.h")
      ]

      user = [
        UserInclude.new("foo/bar.h"),
        UserInclude.new("baz/bar.h")
      ]

      system = []

      result = Includes.reconcile(bare: bare, user: user, system: system)

      expect(result.length).to eq(2)
      expect(result.map(&:filepath)).to include("foo/bar.h", "baz/bar.h")
    end

    it "never raises, resolving to the first candidate in user's own order, when a pathless bare entry could correspond to either of two same-named candidates" do
      bare = [Include.new("bar.h")]

      user = [
        UserInclude.new("foo/bar.h"),
        UserInclude.new("baz/bar.h")
      ]

      system = []

      result = Includes.reconcile(bare: bare, user: user, system: system)

      expect(result.length).to eq(1)
      expect(result.first.filepath).to eq("foo/bar.h")
    end

    it "calls on_ambiguous with the bare filepath, the chosen candidate, and every candidate passed over" do
      bare = [Include.new("bar.h")]

      user = [
        UserInclude.new("foo/bar.h"),
        UserInclude.new("baz/bar.h")
      ]

      system = []

      calls = []
      Includes.reconcile(bare: bare, user: user, system: system) do |bare_filepath, chosen, passed_over|
        calls << [bare_filepath, chosen, passed_over]
      end

      expect(calls).to eq([["bar.h", "foo/bar.h", ["baz/bar.h"]]])
    end

    it "does not call on_ambiguous when a bare entry resolves uniquely" do
      bare = [Include.new("bar.h")]
      user = [UserInclude.new("foo/bar.h")]
      system = []

      calls = []
      Includes.reconcile(bare: bare, user: user, system: system) { |*args| calls << args }

      expect(calls).to be_empty
    end

    # A pathless #include matches every same-named header. The #include naming a folder
    # takes its own header first, in whatever order the preprocessor entered them (#1426).
    [['src/hw/config.h', 'lib/app/config.h'], ['lib/app/config.h', 'src/hw/config.h']].each do |order|
      it "pairs a pathless #include with the same-named header a folder's #include leaves, with candidates #{order.join(', ')}" do
        bare = [Include.new("config.h"), Include.new("app/config.h")]
        user = order.map { |filepath| UserInclude.new(filepath) }

        result = Includes.reconcile(bare: bare, user: user, system: [])

        expect(result.map(&:filepath)).to eq(['src/hw/config.h', 'lib/app/config.h'])
      end
    end

    [['include/mock_task.h', 'other/mock_task.h'], ['other/mock_task.h', 'include/mock_task.h']].each do |order|
      it "keeps a pathless mock beside a same-named mock its folder names, with candidates #{order.join(', ')}" do
        bare = [Include.new("mock_task.h"), Include.new("other/mock_task.h")]
        user = order.map { |filepath| MockInclude.new(filepath) }

        result = Includes.reconcile(bare: bare, user: user, system: [])

        expect(result.map(&:filepath)).to eq(['mock_task.h', 'other/mock_task.h'])
      end
    end

    # GCC lists `./drivers/foo.h` as `drivers/foo.h`, and the text scan adds it as written
    it "pairs a repeat of an earlier #include's path with nothing, even beside another same-named header" do
      bare = [Include.new("config.h"), Include.new("./config.h")]
      user = [UserInclude.new("test/config.h"), UserInclude.new("src/config.h")]

      result = Includes.reconcile(bare: bare, user: user, system: [])

      expect(result.map(&:filepath)).to eq(['test/config.h'])
    end

    # A mock named by its #include's own place keeps that text, not a shorter candidate's
    it "pairs an #include with the candidate its whole path names before one it only ends" do
      bare = [Include.new("drivers/mock_task.h"), Include.new("src/drivers/mock_task.h")]
      user = [MockInclude.new("drivers/mock_task.h"), MockInclude.new("src/drivers/mock_task.h")]

      result = Includes.reconcile(bare: bare, user: user, system: [])

      expect(result.map(&:filepath)).to eq(['drivers/mock_task.h', 'src/drivers/mock_task.h'])
    end

    it "pairs one #include alone with the candidate its whole path names" do
      bare = [Include.new("src/drivers/mock_task.h")]
      user = [MockInclude.new("drivers/mock_task.h"), MockInclude.new("src/drivers/mock_task.h")]

      expect(Includes.reconcile(bare: bare, user: user, system: []).map(&:filepath)).to eq(['src/drivers/mock_task.h'])
    end

    # A preprocessor can name one file two ways, as `drivers/./mock_task.h`
    it "counts candidates naming one path once" do
      bare = [Include.new("drivers/mock_task.h")]
      user = [MockInclude.new("build/m/drivers/mock_task.h"), MockInclude.new("build/m/drivers/./mock_task.h")]

      calls = []
      Includes.reconcile(bare: bare, user: user, system: []) { |*args| calls << args }

      expect(calls).to be_empty
    end

    # A header another #include took was not passed over
    it "does not call on_ambiguous for a same-named header another #include took" do
      bare = [Include.new("config.h"), Include.new("app/config.h")]
      user = [UserInclude.new("src/hw/config.h"), UserInclude.new("lib/app/config.h")]

      calls = []
      Includes.reconcile(bare: bare, user: user, system: []) { |*args| calls << args }

      expect(calls).to be_empty
    end

    it "names only the candidates no #include took as passed over" do
      bare = [Include.new("config.h"), Include.new("app/config.h")]
      user = [UserInclude.new("src/hw/config.h"), UserInclude.new("lib/app/config.h"), UserInclude.new("vendor/config.h")]

      calls = []
      Includes.reconcile(bare: bare, user: user, system: []) { |*args| calls << args }

      expect(calls).to eq([["config.h", "src/hw/config.h", ["vendor/config.h"]]])
    end

    it "preserves a system include directive's original directory components instead of collapsing to its bare filename" do
      bare = [Include.new("sys/stat.h")]
      user = []
      system = [SystemInclude.new("/usr/include/x86_64-linux-gnu/sys/stat.h")]

      result = Includes.reconcile(bare: bare, user: user, system: system)

      expect(result.length).to eq(1)
      expect(result[0]).to be_a(SystemInclude)
      expect(result[0].filepath).to eq("/usr/include/x86_64-linux-gnu/sys/stat.h")
      expect("#{result[0]}").to eq("#include <sys/stat.h>")
      expect(Includes.from_hashes(Includes.to_hashes(result)).map(&:to_s)).to eq(["#include <sys/stat.h>"])
    end

    it "prefers the more specific bare entry when a system header's basename collides with an unrelated bare entry" do
      # A project's own quoted `#include "stat.h"` sitting alongside a system
      # `#include <sys/stat.h>` in the same file: both reach `bare` as plain, untyped
      # Include objects (bare extraction can't tell quoted from bracketed apart), and
      # the short entry trivially "corresponds" to any longer resolved path ending in
      # the same filename. The longer, genuinely-corresponding entry must still win,
      # regardless of which one happens to appear first in `bare`.
      bare = [
        Include.new("stat.h"),
        Include.new("sys/stat.h")
      ]
      user = []
      system = [SystemInclude.new("/usr/include/x86_64-linux-gnu/sys/stat.h")]

      result = Includes.reconcile(bare: bare, user: user, system: system)

      expect(result.length).to eq(1)
      expect("#{result[0]}").to eq("#include <sys/stat.h>")
    end

    # A `.` segment names no directory, so `./stat.h` carries no more path than `stat.h`
    it "prefers a system header's own path over a same-named header written with a leading ./" do
      bare   = [Include.new("./stat.h"), Include.new("sys/stat.h")]
      system = [SystemInclude.new("/usr/include/sys/stat.h")]

      result = Includes.reconcile(bare: bare, user: [], system: system)

      expect(result.map(&:to_s)).to eq(["#include <sys/stat.h>"])
    end

    it "falls back to a same-filename bare entry when nothing corresponds by path" do
      # The compiler's real search-path structure can diverge from a directive's own
      # literal spelling (a symlinked or vendored include root, for instance), so a
      # resolved system path may not share any trailing segment with its bare entry
      # beyond the filename itself. Rendering the bare entry's own spelling is still
      # strictly better than collapsing to the bare filename alone.
      bare = [Include.new("compat/stat.h")]
      user = []
      system = [SystemInclude.new("/usr/include/x86_64-linux-gnu/bits/stat.h")]

      result = Includes.reconcile(bare: bare, user: user, system: system)

      expect(result.length).to eq(1)
      expect("#{result[0]}").to eq("#include <compat/stat.h>")
    end

    it "renders a matched user include filename-only even when both bare and candidate carry the same subdirectory" do
      # Deliberately not preserving subdirectory qualification for an UNTAGGED bare
      # entry -- a bare quoted #include is resolved by GCC's own directory-relative
      # search even under -nostdinc, so an ordinary bare entry's own text can't be
      # trusted as "the literal, as-written spelling" the way a system include's can.
      # A bare entry carrying `include_path` (see the tests below) is a different,
      # known-literal case -- this one stays untagged. A file generated from the
      # reconciled list spells the header for itself (Include#spelled_by).
      bare = [Include.new("drivers/gpio.h")]
      user = [UserInclude.new("drivers/gpio.h")]
      system = []

      result = Includes.reconcile(bare: bare, user: user, system: system)

      expect(result.length).to eq(1)
      expect(result[0]).to be_a(UserInclude)
      expect("#{result[0]}").to eq('#include "gpio.h"')
    end

    it "disambiguates two matched user includes that collide on a basename, using each one's own real resolved path" do
      # Both bare entries genuinely differ (see the "keeps two genuinely different
      # same-basename candidates distinct" case above -- this proves what reconcile
      # then RENDERS for each, not merely that both survive as separate results).
      # Neither candidate's `filepath` is a literal/unresolved directive text --
      # these come from the accurate pass or the fallback text scan, always a real,
      # resolved location -- disambiguation works from that, not from `bare` at all.
      bare = [
        Include.new("hw/config.h"),
        Include.new("app/config.h")
      ]
      user = [
        UserInclude.new("hw/config.h"),
        UserInclude.new("app/config.h")
      ]
      system = []

      result = Includes.reconcile(bare: bare, user: user, system: system)

      expect(result.length).to eq(2)
      expect(result.map(&:to_s)).to contain_exactly('#include "hw/config.h"', '#include "app/config.h"')
    end

    it "grows the disambiguating suffix past 2 segments when a shorter one is still ambiguous" do
      # "sensors/adc/config.h" and "drivers/adc/config.h" still collide at 2
      # segments ("adc/config.h" both times) -- the 3rd segment (sensors vs drivers)
      # is where they first diverge.
      bare = [
        Include.new("sensors/adc/config.h"),
        Include.new("drivers/adc/config.h")
      ]
      user = [
        UserInclude.new("sensors/adc/config.h"),
        UserInclude.new("drivers/adc/config.h")
      ]
      system = []

      result = Includes.reconcile(bare: bare, user: user, system: system)

      expect(result.map(&:to_s)).to contain_exactly(
        '#include "sensors/adc/config.h"', '#include "drivers/adc/config.h"'
      )
    end

    it "distinguishes same-named headers by directories, never by a . segment" do
      bare = [Include.new("foo.h"), Include.new("sub/foo.h")]
      user = [UserInclude.new("test/./foo.h"), UserInclude.new("src/sub/foo.h")]

      result = Includes.reconcile(bare: bare, user: user, system: [])

      expect(result.map(&:to_s)).to contain_exactly('#include "test/foo.h"', '#include "sub/foo.h"')
    end

    it "disambiguates three colliding basenames at once, each needing only its own minimal suffix" do
      bare = [
        Include.new("drivers/config.h"),
        Include.new("app/config.h"),
        Include.new("shared/config.h")
      ]
      user = [
        UserInclude.new("src/module/drivers/config.h"),
        UserInclude.new("src/module/app/config.h"),
        UserInclude.new("src/shared/config.h")
      ]
      system = []

      result = Includes.reconcile(bare: bare, user: user, system: system)

      expect(result.map(&:to_s)).to contain_exactly(
        '#include "drivers/config.h"', '#include "app/config.h"', '#include "shared/config.h"'
      )
    end

    it "renders a bare, unqualified UserInclude bare even when its candidate resolves to a fuller path" do
      # A bare #include "Types.h" commonly resolves, via directives-only preprocessing, to a
      # fuller, project-root-relative candidate location like "src/Types.h" -- Ceedling adds
      # each source directory as its own search path, so rendering that fuller resolved path
      # verbatim breaks the build ("src/Types.h" isn't found via a "-Isrc" search path, only
      # "Types.h" is). The reconciled render must stay bare, matching what the user actually
      # wrote, regardless of how much extra path the candidate resolved to.
      bare = [Include.new("Types.h")]
      user = [UserInclude.new("src/Types.h")]
      system = []

      result = Includes.reconcile(bare: bare, user: user, system: system)

      expect(result.length).to eq(1)
      expect(result[0]).to be_a(UserInclude)
      expect("#{result[0]}").to eq('#include "Types.h"')
    end

    # A mock's #include names it for CMock and the runner. Its candidate holds its place below
    # its mirror root, which can carry folders the test never wrote.
    context "for a mock" do
      it "keeps the #include the test wrote, not the mock's place below its mirror root" do
        result = Includes.reconcile(bare: [Include.new("mock_task.h")], user: [MockInclude.new("include/mock_task.h")], system: [])

        expect(result.length).to eq(1)
        expect(result[0]).to be_a(MockInclude)
        expect("#{result[0]}").to eq('#include "mock_task.h"')
      end

      # As the text scan records it, so the mock keeps one name in every preprocessing mode
      it "keeps a climbing #include anchored to the test file's directory" do
        result = Includes.reconcile(
          bare: [Include.new("../x/mock_foo.h")], user: [MockInclude.new("_up_/x/mock_foo.h")], system: [], test_filepath: "test/test_c.c"
        )

        expect(result[0].filepath).to eq("x/mock_foo.h")
        expect(result[0]).to be_directory_relative
      end

      # A computed #include's bare entry is the path its line marker names, which carries the
      # mock root ahead of the mock's place
      it "keeps the mock's place for a computed #include, whose bare entry is its line-marker path" do
        result = Includes.reconcile(
          bare: [Include.new("build/test/mocks/test_t/include/mock_task.h")], user: [MockInclude.new("include/mock_task.h")], system: []
        )

        expect("#{result[0]}").to eq('#include "include/mock_task.h"')
      end

      it "keeps the #include the test wrote when a computed #include's line-marker path names the same mock" do
        bare = [Include.new("mock_task.h"), Include.new("build/test/mocks/test_t/include/mock_task.h")]
        result = Includes.reconcile(bare: bare, user: [MockInclude.new("include/mock_task.h")], system: [])

        expect(result.map(&:to_s)).to eq(['#include "mock_task.h"'])
      end

      it "keeps two same-named mocks apart by the folders the test wrote" do
        bare = [Include.new("a/mock_foo.h"), Include.new("b/mock_foo.h")]
        user = [MockInclude.new("x/a/mock_foo.h"), MockInclude.new("y/b/mock_foo.h")]

        result = Includes.reconcile(bare: bare, user: user, system: [])

        expect(result.map(&:to_s)).to contain_exactly('#include "a/mock_foo.h"', '#include "b/mock_foo.h"')
        expect(result).to all( be_a(MockInclude) )
      end
    end

    it "keeps one of two same-named system headers, a normal toolchain wrapper-chain pattern rather than a project-file conflict" do
      # e.g. a compiler-provided stdint.h #include_next-ing its libc counterpart --
      # both real, both legitimately entered, both sharing a basename, neither a
      # project file whose identity is actually in question. Both would be written
      # as the same #include line, so only the first, the one the file named, is kept.
      bare = [Include.new("stdint.h")]

      user = []
      system = [
        SystemInclude.new("/usr/lib/gcc/x86_64-linux-gnu/14/include/stdint.h"),
        SystemInclude.new("/usr/include/stdint.h")
      ]

      result = nil
      expect {
        result = Includes.reconcile(bare: bare, user: user, system: system)
      }.not_to raise_error

      expect(result.map(&:filepath)).to eq(["/usr/lib/gcc/x86_64-linux-gnu/14/include/stdint.h"])
      expect(result.map(&:to_s)).to eq(["#include <stdint.h>"])
    end

    it "keeps same-named system headers that are written as different #include lines" do
      bare = [Include.new("stat.h"), Include.new("sys/stat.h")]

      user = []
      system = [
        SystemInclude.new("/usr/include/sys/stat.h"),
        SystemInclude.new("/opt/compat/include/stat.h")
      ]

      result = Includes.reconcile(bare: bare, user: user, system: system)

      expect(result.map(&:to_s)).to contain_exactly("#include <sys/stat.h>", "#include <stat.h>")
    end

    it "resolves a .. in a bare entry's literal text against test_filepath's own directory to match a clean candidate" do
      # A fallback text scan sees a directory-relative #include exactly as written --
      # ".." and all -- while a candidate reported via directives-only preprocessing
      # is already a clean, project-root-relative path with no .. of its own.
      bare = [Include.new("../common/helper.h")]
      user = [UserInclude.new("test/common/helper.h")]
      system = []

      result = Includes.reconcile(bare: bare, user: user, system: system, test_filepath: "test/unit/test_dotdot.c")

      expect(result.length).to eq(1)
      expect(result[0].filepath).to eq("test/common/helper.h")
    end

    it "raises a CeedlingException when a bare entry's .. has no test_filepath to anchor against" do
      bare = [Include.new("../common/helper.h")]
      user = [UserInclude.new("test/common/helper.h")]
      system = []

      expect {
        Includes.reconcile(bare: bare, user: user, system: system)
      }.to raise_error(CeedlingException, /\.\.\/common\/helper\.h/)
    end

    context "with an accurate #include that already carries its include path" do
      it "takes a system header" do
        result = Includes.reconcile(bare: [Include.new('sys/stat.h')], user: [], system: [SystemInclude.new('/usr/include/sys/stat.h', include_path: 'sys/stat.h')])
        expect(result.map(&:to_s)).to eq(['#include <sys/stat.h>'])
      end

      it "takes a user header" do
        result = Includes.reconcile(bare: [Include.new('sys/foo.h')], user: [UserInclude.new('inc/sys/foo.h', include_path: 'sys/foo.h')], system: [])
        expect(result.map(&:filepath)).to eq(['inc/sys/foo.h'])
      end
    end

    # The preprocessor says which header an #include line entered, which its text alone can't
    context "with the header an #include's line entered" do
      let(:user) { [UserInclude.new('src/sub/config.h'), UserInclude.new('src/config.h')] }

      # The headers paired, and each call to on_ambiguous
      def reconciled(bare, user, entered)
        noted  = []
        result = Includes.reconcile(
          bare: bare.map { |text| Include.new( text ) }, user: user, system: [], test_filepath: 'test/unit/test_a.c', entered: entered
        ) { |*args| noted << args }
        return result.map( &:filepath ), noted
      end

      it "pairs the entry with that header, and calls no choice ambiguous" do
        expect( reconciled( ['config.h'], user, { 'config.h' => 'src/config.h' } ) ).to eq( [['src/config.h'], []] )
      end

      it "pairs any other entry by name" do
        paths, noted = reconciled( ['config.h', 'types.h'], user + [UserInclude.new('src/types.h')], { 'types.h' => 'src/types.h' } )

        expect( paths ).to eq( ['src/sub/config.h', 'src/types.h'] )
        expect( noted ).to eq( [['config.h', 'src/sub/config.h', ['src/config.h']]] )
      end

      it "never gives the entry a second header when another entry names the same one" do
        expect( reconciled( ['src/config.h', 'config.h'], user, { 'config.h' => 'src/config.h' } ) ).to eq( [['src/config.h'], []] )
      end

      it "matches the entry's text by the place it names, however it is spelled" do
        headers = [UserInclude.new('lib/test/common/a.h'), UserInclude.new('test/common/a.h'), *user]

        expect( reconciled( ['../common/a.h', './config.h'], headers, { '../common/a.h' => 'lib/test/common/a.h', 'config.h' => 'src/./config.h' } ).first )
          .to eq( ['lib/test/common/a.h', 'src/config.h'] )
      end

      # A stand-in header is passed over on purpose, so there is nothing to warn of
      it "pairs an entry given no header by name, and calls no choice ambiguous" do
        expect( reconciled( ['./config.h'], user, { 'config.h' => nil } ) ).to eq( [['src/sub/config.h'], []] )
      end

      it "pairs by name where the header entered is no candidate" do
        expect( reconciled( ['config.h'], user, { 'config.h' => 'vendor/config.h' } ).first ).to eq( ['src/sub/config.h'] )
      end

      # The line of a mock's #include enters its stand-in, which says nothing of the mock
      it "pairs a mock by name" do
        mocks = [MockInclude.new('a/mock_config.h'), MockInclude.new('b/mock_config.h')]
        _, noted = reconciled( ['mock_config.h'], mocks, { 'mock_config.h' => 'b/mock_config.h' } )

        expect( noted ).to eq( [['mock_config.h', 'a/mock_config.h', ['b/mock_config.h']]] )
      end
    end

    # A plain reading of the rules. An entry the map names has that one candidate, unless it is
    # a mock's. Any other has each header that its text and the header's path agree on, as far
    # as the shorter goes back. The text's own path comes first, and then the first read. The
    # entry with the fewest candidates picks first, and one with more path than any candidate
    # picks last. None picks a header already taken.
    describe "fuzz" do
      let(:fuzz)   { Fuzz.new( seed_var: 'RECONCILE_FUZZ_SEED', seed: 1225, runs_var: 'RECONCILE_FUZZ_RUNS', runs: 600 ) }
      let(:random) { fuzz.random }

      def header_paths
        dirs  = ['', 'src/', 'src/sub/', 'lib/', 'lib/sub/', '../shared/']
        names = ['config.h', 'types.h', 'mock_config.h']
        return dirs.product( names ).map( &:join ).sample( random.rand( 1..9 ), random: random )
      end

      # The last few directories and the name of a path the test read, or of one it didn't
      def text_of(path)
        parts = path.delete_prefix( '../' ).split( '/' )
        return parts.last( random.rand( 1..parts.length ) ).join( '/' )
      end

      def mock?(path)
        return File.basename( path ).start_with?( 'mock_' )
      end

      def agree?(path, text)
        return "/#{path}".end_with?( "/#{text}" ) || "/#{text}".end_with?( "/#{path}" )
      end

      def longer?(text, path)
        return text.count( '/' ) > path.count( '/' )
      end

      def candidates(text, paths, entered)
        header = entered[text]
        return [header] if paths.include?( header ) && agree?( header, text ) && !mock?( header )

        return paths.select { |path| agree?( path, text ) }.sort_by.with_index { |path, index| [path == text ? 0 : 1, index] }
      end

      # The header each text pairs with
      def plain_pairs(texts, paths, entered)
        options = texts.to_h { |text| [text, candidates( text, paths, entered )] }
        order   = texts.sort_by.with_index { |text, index| [options[text].all? { |path| longer?( text, path ) } ? 1 : 0, options[text].length, index] }
        return order.each_with_object( {} ) { |text, pairs| pairs[text] = options[text].find { |path| !pairs.value?( path ) } }
      end

      it "pairs an entry in the map with its header alone, and every other by name" do
        fuzz.each_run do
          paths   = header_paths
          texts   = Array.new( random.rand( 1..5 ) ) { text_of( random.rand < 0.9 ? paths.sample( random: random ) : 'other/types.h' ) }.uniq
          entered = texts.select { random.rand < 0.5 }.to_h { |text| [text, (paths + ['far/config.h']).sample( random: random )] }
          noted   = []

          result = Includes.reconcile(
            bare: texts.map { |text| Include.new( text ) }, user: paths.map { |path| (mock?( path ) ? MockInclude : UserInclude).new( path ) },
            system: [], test_filepath: 'test/test_a.c', entered: entered
          ) { |text, *| noted << text }

          pairs    = plain_pairs( texts, paths, entered )
          leftover = ->(text) { candidates( text, paths, entered ) - pairs.values }

          # A mock keeps its own text, unless that has more path than the mock
          written = texts.filter_map { |text| pairs[text] && mock?( text ) && !longer?( text, pairs[text] ) ? text : pairs[text] }
          expect( result.map( &:filepath ) ).to eq( written )
          expect( noted ).to eq( texts.select { |text| pairs[text] && leftover.( text ).any? } )
        end
      end
    end
  end
end
