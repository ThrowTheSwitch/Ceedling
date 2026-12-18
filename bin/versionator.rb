# =========================================================================
#   Ceedling - Test-Centered Build System for C
#   ThrowTheSwitch.org
#   Copyright (c) 2010-26 Mike Karlesky, Mark VanderVoord, & Greg Williams
#   SPDX-License-Identifier: MIT
# =========================================================================

require 'exceptions'
require 'constants'  # Filename constants
require 'ceedling/installation'
require 'build_info'

## Definitions
##  TAG: <#.#.#> version string used to package the software bundle
##  BUILD: TAG combined with git commit hash (<#.#.#>-<SHA>)
##  PRODUCTS: the name and BUILD of each product in the installation, the installed one first

class Versionator

  # Vendored framework headers and the prefix of their version macros
  FRAMEWORK_HEADERS = {
    'UNITY'      => File.join( 'unity', 'src', 'unity.h' ),
    'CMOCK'      => File.join( 'cmock', 'src', 'cmock.h' ),
    'CEXCEPTION' => File.join( 'c_exception', 'lib', 'CException.h' )
  }.freeze

  attr_reader :ceedling_tag, :ceedling_build, :ceedling_install_path
  attr_reader :unity_tag, :cmock_tag, :cexception_tag

  # [[name, build], ...] and [[name, license summary], ...]. Only a build record states a
  # license, so the second is empty without one.
  attr_reader :products, :licenses

  # Why a build record the installation carries went unused, if one did
  attr_reader :build_info_problem

  # Whether the installation carries a build record that could be read, as a release does
  def build_record?
    return @build_record
  end

  # Ceedling's own version. The tag is the installed product's, which differs when another
  # product packages Ceedling and stamps its own version.
  attr_reader :ceedling_version

  def initialize(ceedling_root_path, ceedling_vendor_path=nil)
    @ceedling_install_path = ceedling_root_path.clone()
    @ceedling_tag = read_tag( ceedling_root_path )
    @ceedling_build = read_build( ceedling_root_path )

    # A release carries a build record naming its products. Anything else, a checkout
    # included, is Ceedling alone.
    record = read_record( ceedling_root_path )
    @build_record = !record.nil?
    @products = record.nil? ? [[BuildInfo::DEFAULT_PRODUCT_NAME, @ceedling_build]] : record.product_builds
    @licenses = record.nil? ? [] : record.product_licenses
    @ceedling_version = read_ceedling_version( record )

    # Framework versions are gathered only when asked for
    read_framework_tags( ceedling_vendor_path ) unless ceedling_vendor_path.nil?
  end

  # What the installation calls itself at the top of its output
  def product_name
    return @products.first.first
  end

  private

  # The tag comes from the installation's own lib/version.rb, never from a loaded constant
  def read_tag(root_path)
    installation = Installation.new( root_path )
    tag = installation.version
    return tag unless tag.nil?

    raise CeedlingException.new( "Could not read a Ceedling version from #{File.join( installation.root, Installation::VERSION_FILE )}" )
  end

  # <TAG>-<SHA> when the installation carries a commit SHA file, otherwise <TAG>
  def read_build(root_path)
    sha_filepath = File.join( root_path, GIT_COMMIT_SHA_FILENAME )
    return @ceedling_tag unless File.exist?( sha_filepath )

    return "#{@ceedling_tag}-#{File.read( sha_filepath ).strip()}"
  end

  # Ceedling's entry is always the record's last, since each entry is built around the one
  # after it and Ceedling around nothing. Without a usable one, the tag is Ceedling's own.
  def read_ceedling_version(record)
    version = BuildInfo::Schema.printable( record.products.last['version'] ) unless record.nil?
    return version || @ceedling_tag
  end

  # Reporting a version must never fail over the build record, so one that cannot be read
  # leaves the same answer as none, and a reason for the caller
  def read_record(root_path)
    return BuildInfo.find( root_path )
  rescue BuildInfo::Error => e
    @build_info_problem = "Left the build details in '#{File.join( root_path, BuildInfo::FILENAME )}' out of this report. #{e.message}."
    return nil
  end

  # Sets @unity_tag, @cmock_tag and @cexception_tag from each header's version macros
  def read_framework_tags(vendor_path)
    FRAMEWORK_HEADERS.each_pair do |name, path|
      filepath = File.join( vendor_path, path )
      instance_variable_set( "@#{name.downcase}_tag", read_framework_tag( name, filepath ) )
    end
  end

  def read_framework_tag(name, filepath)
    lines = File.readlines( filepath )
  rescue StandardError
    raise CeedlingException.new( "Could not collect version information for vendor component ⏩️ #{filepath}" )
  else
    return framework_version( name, lines )
  end

  # MAJOR.MINOR.BUILD from the header's last definition of each macro, 0 for any missing
  def framework_version(name, lines)
    return ['VERSION_MAJOR', 'VERSION_MINOR', 'VERSION_BUILD'].map do |field|
      matches = lines.filter_map { |line| line.match( /#{name}_#{field}\s+(\d+)/ ) }
      matches.empty? ? '0' : matches.last[1]
    end.join( '.' )
  end
end
