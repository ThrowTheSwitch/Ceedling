# =========================================================================
#   Ceedling - Test-Centered Build System for C
#   ThrowTheSwitch.org
#   Copyright (c) 2010-26 Mike Karlesky, Mark VanderVoord, & Greg Williams
#   SPDX-License-Identifier: MIT
# =========================================================================

# Where `ceedling help` sends a reader for Ceedling's documentation: the published site, and
# a copy on this machine when the installation has one.
#
# The site keeps one version of the documentation per minor release, at <major>.<minor>.0.
# Every release of the minor replaces it, as does an x.y.0 pre-release before the minor's
# first release. A later pre-release publishes nothing, so a released minor's documentation
# is always the release's. The tag workflows apply the same rule (.github/workflows/docs_deployment.sh).
class DocsReference

  SITE_URL = 'https://docs.throwtheswitch.org/Ceedling'

  # How Ceedling's release workflows write a version, from tags such as v1.2.3 and
  # v1.3.0-pre.1. Anything else, a development build's `.dev` included, is matched to no
  # published documentation.
  RELEASE    = /\A(\d+)\.(\d+)\.(\d+)\z/
  PRERELEASE = /\A(\d+)\.(\d+)\.(\d+)\.(pre|beta|alpha)\.\d+\z/

  EXPORT_COMMAND = '`ceedling docs [DEST]`'

  # version:     Ceedling's own version, which differs from the installation's when another
  #              product packages Ceedling and stamps its own
  # bundle:      whether the installation carries the HTML bundle `ceedling docs` exports
  # source_path: the documentation's Markdown source, which only a repository checkout has
  def initialize(version:, bundle:, source_path: nil)
    @version = version.to_s
    @bundle = bundle
    @source_path = source_path

    match = RELEASE.match( @version ) || PRERELEASE.match( @version )
    @minor = match.nil? ? nil : "#{match[1]}.#{match[2]}"
    @patch = match.nil? ? nil : match[3].to_i
    @kind = if RELEASE.match?( @version ) then :release
            elsif PRERELEASE.match?( @version ) then :prerelease
            else :other
            end
  end

  def label
    return 'latest release' if @minor.nil?

    # The first pre-release of a minor publishes that minor's documentation for the first time
    return "v#{@minor}.x pre-release" if @kind == :prerelease && @patch == 0

    return "v#{@minor}.x"
  end

  def url
    return "#{SITE_URL}/latest/" if @minor.nil?

    return "#{SITE_URL}/#{@minor}.0/"
  end

  # The line pointing to documentation on this machine, or nil when there is none
  def offline
    # A release or pre-release names its version in the link's label. Any other build does not.
    version = @kind == :other ? "[#{@version}]" : nil

    # A checkout's source is always current. A bundle built in one may not be.
    return line( version, "Offline manual: '#{@source_path}'", '(Markdown source)' ) unless @source_path.nil?

    return nil unless @bundle

    return line( version, "Offline manual: #{EXPORT_COMMAND}", bundle_note() )
  end

  private

  # How the copy on this machine compares with the published documentation it links to
  def bundle_note
    return nil if @kind == :release
    return nil if @kind == :prerelease && @patch == 0
    return '(newer than the online manual)' if @kind == :prerelease

    return '(may differ from the online manual)'
  end

  def line(*parts)
    return parts.compact.join( ' ' )
  end

end
