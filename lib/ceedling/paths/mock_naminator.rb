# =========================================================================
#   Ceedling - Test-Centered Build System for C
#   ThrowTheSwitch.org
#   Copyright (c) 2010-26 Mike Karlesky, Mark VanderVoord, & Greg Williams
#   SPDX-License-Identifier: MIT
# =========================================================================

# How a mock is named: `:mock_prefix`, then the mocked header's stem, then `:mock_suffix`.
#
# CMock names the files it writes, and the FFF plugin its fakes, by this one rule. Code that
# forms a mock's name, tells a mock by its name, or finds the header a mock stands in for
# asks here, so every place agrees with the files on disk.
#
# Both settings are required keywords, since a name read without either is misread. They are
# literal text, never patterns. Pure functions over strings that read no disk and depend on
# no DIY object or configuration, so plugins share them.
module MockNaminator

  # The name of the mock of the header `header_text` names, in the same directory
  def self.mock_name(header_text, prefix:, suffix:)
    dir, stem, ext = split( header_text )
    return "#{dir}#{prefix}#{stem}#{suffix}#{ext}"
  end

  # The header a mock's name stands for, in the same directory, or nil when the filename
  # lacks the prefix or the suffix
  def self.mocked_header_text(include_text, prefix:, suffix:)
    dir, stem, ext = split( include_text )
    length = stem.length - prefix.length - suffix.length

    # A stem shorter than the two together can start with one and end with the other only by
    # sharing characters between them, as `mocock` does with `moc` and `cock`
    return nil if length.negative? || !stem.start_with?( prefix ) || !stem.end_with?( suffix )

    return "#{dir}#{stem[prefix.length, length]}#{ext}"
  end

  # Whether a filename has the form of a mock's name. A hand-written file may have it too.
  def self.mock_name?(text, prefix:, suffix:)
    return !mocked_header_text( text, prefix: prefix, suffix: suffix ).nil?
  end

  # A path's directory text with its trailing `/`, its filename's stem, and its extension.
  # The directory is cut from the text rather than read by File.dirname, which drops a `./`.
  # As in CMock, only the last extension counts, so `foo.x.h` has the stem `foo.x`.
  def self.split(text)
    filename = File.basename( text )
    ext      = File.extname( filename )
    return text.delete_suffix( filename ), filename.delete_suffix( ext ), ext
  end
  private_class_method :split

end
