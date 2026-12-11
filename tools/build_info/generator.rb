# =========================================================================
#   Ceedling - Test-Centered Build System for C
#   ThrowTheSwitch.org
#   Copyright (c) 2010-26 Mike Karlesky, Mark VanderVoord, & Greg Williams
#   SPDX-License-Identifier: MIT
# =========================================================================

require 'digest'
require 'open3'
require 'time'
require 'yaml'
require_relative '../../bin/build_info'
require_relative '../../lib/ceedling/installation'

# Writes the build record for a Ceedling checkout: one product, Ceedling, and how the
# build was made. BuildInfo, which ships in the gem, owns the schema and reads it back.
#
# Everything comes from the checkout except the ref's name and the facts below. The
# record must be the same whichever pipeline generates it, so there is no way to pass in
# another product. A build that packages Ceedling inside its own gem reads this record
# and adds its entry ahead of Ceedling's.
class BuildInfoGenerator

  class Error < RuntimeError; end

  NAME = 'Ceedling'
  REPOSITORY = 'https://github.com/ThrowTheSwitch/Ceedling'

  # Ceedling's license in brief, which covers the plugins it ships. The SBOM is the full
  # record, down to each vendored project and gem. A spec holds the identifier to the gemspec.
  LICENSE = { 'id' => 'MIT', 'summary' => 'MIT License' }.freeze

  # What Ceedling is tested on, which is the claim the record makes. CI covers every Ruby and
  # every platform here, though not every pairing of the two. A spec holds the Ruby list to the
  # test matrices in .github/workflows/ci.yml.
  SUPPORTED = {
    'ruby'      => ['3.0', '3.1', '3.2', '3.3', '3.4', '3.5'],
    'platforms' => ['linux', 'macos', 'windows']
  }.freeze

  def initialize(root, ref:, time: Time.now)
    @root = root
    @ref = ref
    @time = time
  end

  # Returns the path written. Validates first, so a broken record never reaches a gem.
  def write
    content = record()
    BuildInfo.new( content ).validate!

    filepath = File.join( @root, BuildInfo::FILENAME )
    File.write( filepath, YAML.dump( content ), encoding: 'UTF-8' )
    return filepath
  end

  def record
    return {
      'format_revision' => BuildInfo::FORMAT_REVISION,
      'products'        => [product],
      'build'           => {
        # Where each input to a repackaging build came from. A Ceedling release has none.
        'inputs'          => { 'ceedling_ref' => '', 'plugin_source' => '' },
        'at'              => @time.getutc.iso8601,
        'ruby'            => RUBY_VERSION,
        'lockfile_sha256' => Digest::SHA256.file( File.join( @root, 'Gemfile.lock' ) ).hexdigest
      }
    }
  end

  private

  def product
    return {
      'name'       => NAME,
      'version'    => version,
      'repository' => REPOSITORY,
      'ref'        => @ref,
      'commit'     => git( 'rev-parse', 'HEAD' ).strip,
      'license'    => LICENSE,
      'supported'  => SUPPORTED,
      'plugins'    => plugins
    }
  end

  # As stamped, when the release pipeline has stamped lib/version.rb, and otherwise the
  # development version
  def version
    @version ||= Installation.new( @root ).version or raise Error, "Could not read a version from #{@root}"
  end

  # Stock plugins are released with Ceedling, so they share its version, and they have no
  # source or commit of their own.
  #
  # Git's list rather than the directory's. A build that adds plugins to plugins/ would
  # otherwise have them recorded as Ceedling's.
  def plugins
    directories = git( 'ls-tree', '-d', '--name-only', 'HEAD', 'plugins/' ).lines.map { |line| File.basename( line.strip ) }
    raise Error, "Found no plugins in #{@root}" if directories.empty?

    return directories.sort.map { |name| { 'name' => name, 'version' => version, 'source' => '', 'commit' => '' } }
  end

  def git(*arguments)
    output, errors, status = Open3.capture3( 'git', '-C', @root, *arguments )
    raise Error, "`git #{arguments.join( ' ' )}` failed: #{errors.strip}" unless status.success?

    return output
  end

end
