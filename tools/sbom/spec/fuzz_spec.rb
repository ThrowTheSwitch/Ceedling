# =========================================================================
#   Ceedling - Test-Centered Build System for C
#   ThrowTheSwitch.org
#   Copyright (c) 2010-26 Mike Karlesky, Mark VanderVoord, & Greg Williams
#   SPDX-License-Identifier: MIT
# =========================================================================

# Fuzz specs for the parts of the generator whose inputs come from elsewhere: a profile
# another build writes, the components and build record it names, a lockfile and gemspec
# that change with every dependency update, and gem names and paths that become
# identifiers in two formats.
#
# Each case states a property that must hold for any input, not an expected output. A
# profile is accepted or refused with a profile error and nothing else. Categories split
# a lockfile without overlap or loss. Every identifier a document uses is valid in its
# format and points at something.
#
# The inputs are random but repeatable. Set SBOM_FUZZ_SEED to try others, and
# SBOM_FUZZ_RUNS for more of them. A failure names the seed that found it.

require 'json'

require_relative '../generator'
require_relative 'golden/fixture'

describe 'SBOM generation under fuzzed inputs' do

  def seed = Integer( ENV.fetch( 'SBOM_FUZZ_SEED', '1479' ) )
  def runs = Integer( ENV.fetch( 'SBOM_FUZZ_RUNS', '200' ) )

  let(:random) { Random.new( seed ) }

  def pick(list) = list.sample( random: random )

  # Text that YAML or a filename treats specially, and text that looks like a real value
  AWKWARD = [
    '', ' ', "\t", "a\nb", "\u0000", " ", "​", 'é', '😀', '/', '../x', 'a/b', 'a b', '.', '-', '_',
    '1.2', 'yes', 'null', '~', 'true', 'runtime', 'selftest', 'ceedling', 'ceedling.gemspec', 'x.gemspec',
    '/abs.gemspec', 'ceedling:scope', 'ceedling:plugin-tools', 'MIT', 'foo_bar', 'foo-bar', 'Foo.Bar'
  ].freeze

  def text
    case random.rand( 3 )
    when 0 then pick( AWKWARD )
    when 1 then Array.new( random.rand( 0..12 ) ) { random.rand( 0x20..0x7E ) }.pack( 'U*' )
    else Array.new( random.rand( 0..6 ) ) { pick( [random.rand( 0..0x1F ), random.rand( 0x20..0x7E ), random.rand( 0xA0..0x2FFF )] ) }.pack( 'U*' )
    end
  end

  # Anything YAML could produce, nested a little
  def value(depth = 0)
    case random.rand( depth > 1 ? 5 : 7 )
    when 0 then text
    when 1 then nil
    when 2 then random.rand( -5..5 )
    when 3 then pick( [true, false, 1.5] )
    when 4 then pick( %w[runtime selftest] )
    when 5 then Array.new( random.rand( 0..3 ) ) { value( depth + 1 ) }
    else Array.new( random.rand( 0..3 ) ) { [pick( [text, :sym, 1] ), value( depth + 1 )] }.to_h
    end
  end

  def profile_data
    keys = Sbom::Profile::KEYS + ['nmae', :name, :categories, 'extra']
    Array.new( random.rand( 0..5 ) ) { [pick( keys ), value] }.to_h
  end

  # A gem name of the characters RubyGems allows, leaning on the ones identifiers change
  def gem_name
    Array.new( random.rand( 1..8 ) ) { pick( [*'a'..'e', *'A'..'C', *'0'..'2', '_', '-', '.'] ) }.join
  end

  # A random acyclic-or-not dependency graph, as a lockfile and the reachability it implies
  def graph
    names = Array.new( random.rand( 1..14 ) ) { gem_name }.uniq
    edges = names.to_h { |name| [name, names.sample( random.rand( 0..3 ), random: random )] }
    versions = names.to_h { |name| [name, "#{random.rand( 0..9 )}.#{random.rand( 0..20 )}.#{random.rand( 0..9 )}"] }
    [names, edges, versions]
  end

  def lockfile_text(edges, versions)
    specs = edges.sort.map do |name, deps|
      (["    #{name} (#{versions[name]})"] + deps.uniq.sort.map { |d| "      #{d} (>= 0)" }).join( "\n" )
    end

    "GEM\n  remote: http://rubygems.org/\n  specs:\n#{specs.join( "\n" )}\n\nPLATFORMS\n  ruby\n\nDEPENDENCIES\n"
  end

  def reachable(edges, roots)
    found = []
    queue = roots.select { |r| edges.key?( r ) }
    until queue.empty?
      name = queue.shift
      next if found.include?( name )

      found << name
      queue.concat( edges[name] )
    end
    found.sort
  end

  it 'accepts or refuses any profile, and refuses only with a profile error' do
    runs.times do
      data = random.rand( 8 ).zero? ? value : profile_data

      begin
        profile = Sbom::Profile.new( data )
      rescue Sbom::Profile::Error
        next
      rescue StandardError => e
        raise "seed #{seed}: #{data.inspect} raised #{e.class}: #{e.message}"
      end

      expect( profile.categories ).to include('runtime'), "seed #{seed}: #{data.inspect}"
      expect( profile.categories - Sbom::CATEGORIES ).to be_empty, "seed #{seed}: #{data.inspect}"
      expect( [profile.name, profile.output] ).to all(match(/\A[A-Za-z0-9._-]+\z/)), "seed #{seed}: #{data.inspect}"
      expect( profile.gemspec ).to end_with('.gemspec').and(satisfy { |g| !g.start_with?( '/' ) })
    end
  end

  it 'splits any lockfile into disjoint categories that together reach what the roots reach' do
    runs.times do
      names, edges, versions = graph
      runtime_roots = names.sample( random.rand( 0..3 ), random: random )
      selftest_roots = names.sample( random.rand( 0..3 ), random: random )

      gemspec = Gem::Specification.new do |s|
        s.name = 'ceedling'
        s.version = '1.0.0'
        runtime_roots.each { |r| s.add_dependency r }
        (selftest_roots - runtime_roots).each { |r| s.add_development_dependency r }
      end

      lockfile = lockfile_text( edges, versions )
      sources = Class.new( SbomGoldenFixture::Sources ) do
        define_method( :gemspec ) { |*| gemspec }
        define_method( :lockfile_content ) { lockfile }
      end.new

      runtime = reachable( edges, runtime_roots )
      selftest = reachable( edges, selftest_roots - runtime_roots ) - runtime
      list = {
        'runtime' => runtime.to_h { |n| [n, { license: 'MIT', verified_for: versions[n], source: 'fuzz' }] },
        'selftest' => selftest.to_h { |n| [n, { license: 'MIT', verified_for: versions[n], source: 'fuzz' }] }
      }

      document = Sbom::Generator.new(
        '/nowhere', profile: Sbom::Profile.new( 'categories' => %w[runtime selftest] ),
                    sources: sources, license_list: list
      ).document

      gems = document.all_components.select { |c| c.kind == 'gem' }
      by_category = gems.group_by( &:category ).transform_values { |cs| cs.map( &:name ).sort }

      context = "seed #{seed}: roots #{runtime_roots.inspect} / #{selftest_roots.inspect}, graph #{edges.inspect}"
      expect( by_category.fetch( 'runtime', [] ) ).to eq(runtime), context
      expect( by_category.fetch( 'selftest', [] ) ).to eq(selftest), context
      expect( gems.map( &:name ).uniq.size ).to eq(gems.size), context
      expect( gems.map( &:version ) ).to eq(gems.map { |g| versions[g.name] }), context
    end
  end

  it 'gives every SPDX package a valid identifier that relationships can find, or refuses' do
    runs.times do
      names = Array.new( random.rand( 1..10 ) ) { gem_name }.uniq
      runtime = names.sample( random.rand( 1..names.size ), random: random )
      selftest = names - runtime

      document = Sbom::Inventory.new(
        name: pick( %w[ceedling example-repack Foo_Bar] ),
        version: '1.0.0', declared: {}, submodules: [], header_versions: {}, diy_version: '1',
        licenses: {}, excluded_gems: [],
        gems: { 'runtime' => runtime.to_h { |n| [n, '1.0'] }, 'selftest' => selftest.to_h { |n| [n, '1.0'] } }
      ).document

      begin
        spdx = JSON.parse( Sbom::SPDX.new( document, timestamp: 'T', serial_number: 'urn:uuid:x' ).render.string )
      rescue Sbom::SPDX::Error => e
        # Refusing is right only when two names really do become one identifier
        collapsed = names.map { |n| n.gsub( /[^A-Za-z0-9.-]/, '-' ) }
        expect( collapsed.uniq.size ).to be < collapsed.size, "seed #{seed}: #{names.inspect} -- #{e.message}"
        next
      end

      ids = spdx['packages'].map { |p| p['SPDXID'] }
      context = "seed #{seed}: #{names.inspect}"

      expect( ids ).to all(match(/\ASPDXRef-[A-Za-z0-9.-]+\z/)), context
      expect( ids.uniq.size ).to eq(ids.size), context

      spdx['relationships'].each do |r|
        expect( ids + ['SPDXRef-DOCUMENT'] ).to include(r['spdxElementId'], r['relatedSpdxElement']), context
      end

      tests = spdx['relationships'].count { |r| r['relationshipType'] == 'TEST_DEPENDENCY_OF' }
      expect( tests ).to eq(selftest.size), context
    end
  end

  it 'recognizes the MIT License however it is wrapped, and nothing missing a sentence of it' do
    grant = 'Permission is hereby granted, free of charge, to any person obtaining a copy'
    condition = 'The above copyright notice and this permission notice shall be included in all copies ' \
                'or substantial portions of the Software.'

    license_of = lambda do |text|
      sources = Class.new( SbomGoldenFixture::Sources ) do
        define_method( :license_text ) { |directory| directory == 'vendor/diy' ? text : nil }
      end.new

      Sbom::Generator.new( '/nowhere', sources: sources, license_list: SbomGoldenFixture::LICENSES )
        .document.all_components.find { |c| c.path == 'vendor/diy' }.license
    end

    runs.times do
      # Rewrap with random whitespace and case, around random filler that may say MIT.
      # The filler holds no word of either sentence, so it cannot mend a gap.
      words = ->(sentence) { sentence.split.map { |w| random.rand( 4 ).zero? ? w.upcase : w } }
      filler = -> { Array.new( random.rand( 0..6 ) ) { pick( %w[MIT LIMITED PERMITTED SUBMITTED License] ) } }
      join = ->(list) { list.map { |w| w + pick( [' ', "\n", "\t", '  ', " \n  "] ) }.join }

      whole = join.call( filler.call + words.call( grant ) + filler.call + words.call( condition ) + filler.call )
      dropped = (words.call( grant ) + words.call( condition )).tap { |all| all.delete_at( random.rand( all.size ) ) }
      partial = join.call( filler.call + dropped + filler.call )

      expect( license_of.call( whole ) ).to eq('MIT'), "seed #{seed}: #{whole.inspect}"
      expect( license_of.call( partial ) ).to be_nil, "seed #{seed}: #{partial.inspect}"
    end
  end

  it 'reports every way a license list and closures disagree, and nothing when they agree' do
    runs.times do
      names = Array.new( random.rand( 0..8 ) ) { gem_name }.uniq
      closures = Sbom::CATEGORIES.to_h { |c| [c, {}] }
      names.each { |n| closures[pick( Sbom::CATEGORIES )][n] = "1.#{random.rand( 3 )}" }

      list = closures.transform_values do |closure|
        closure.to_h { |n, v| [n, { license: 'MIT', verified_for: v, source: 'fuzz' }] }
      end

      expect( Sbom::GemLicenses.audit( closures, list ) ).to be_empty, "seed #{seed}: #{closures.inspect}"

      # Break it in one of three ways -- a gem arriving, leaving, or moving version -- and
      # the problem must name the gem. No generated name has an f in it, so this one is new.
      broken = Marshal.load( Marshal.dump( closures ) )
      category = pick( Sbom::CATEGORIES )
      way = broken[category].empty? ? :arrive : pick( %i[arrive leave move] )
      name = way == :arrive ? 'fuzz-arrival' : broken[category].keys.sample( random: random )

      case way
      when :arrive then broken[category][name] = '1.0'
      when :leave then broken[category].delete( name )
      else broken[category][name] = '9.9'
      end

      problems = Sbom::GemLicenses.audit( broken, list )
      expect( problems.join( "\n" ) ).to include(name), "seed #{seed}: #{broken.inspect} vs #{closures.inspect}"
    end
  end

  # A component tree as a plugin build might write one, often wrong somewhere
  def component_data(depth = 0)
    data = {
      'name' => pick( [gem_name, gem_name, text] ),
      'kind' => pick( Sbom::Extension::KINDS * 3 + ['gem', nil, text] ),
      'path' => pick( ["plugins/#{gem_name}", "plugins/#{gem_name}/bin##{gem_name}", 'plugins/fff', text, nil] ),
      'version' => pick( ['1.0.0', 'v3.0.1', nil, text] ),
      'purl' => pick( [nil, "pkg:generic/example/#{gem_name}@1.0.0", "pkg:golang/#{gem_name}@v1", text] ),
      'license' => pick( [nil, 'MIT', 'MIT AND Apache-2.0', 'LicenseRef-Outer-Commercial', 'LicenseRef-Unknown', text] )
    }

    if random.rand( 3 ).zero?
      data['binaries'] = Array.new( random.rand( 0..3 ) ) do
        [pick( ['linux-x64', 'macos-arm64', 'windows-x64', text] ),
         { 'file' => pick( [gem_name, gem_name, text] ), 'sha256' => pick( ['ab' * 32, 'cd' * 32, text] ) }]
      end.to_h
    end
    data['children'] = Array.new( random.rand( 0..3 ) ) { component_data( depth + 1 ) } if depth < 2 && random.rand( 2 ).zero?

    data.reject { random.rand( 10 ).zero? }
  end

  # The fixture's record with its plugins and versions shuffled about
  def record_data(plugins)
    products = Marshal.load( Marshal.dump( SbomGoldenFixture::BUILD_RECORD ) )
    products.first['plugins'] = plugins.sample( random.rand( 0..plugins.size ), random: random ).map do |name, version|
      { 'name' => name, 'version' => random.rand( 4 ).zero? ? '9.9.9' : version.to_s, 'source' => '', 'commit' => '' }
    end
    products.first['license']['id'] = pick( ['', 'MIT', 'LicenseRef-Outer-Commercial'] )
    random.rand( 6 ).zero? ? [products.last] : products
  end

  it 'turns any profile components and build record into valid documents, or refuses with a named error' do
    refusals = [Sbom::Profile::Error, Sbom::Generator::Error, Sbom::Record::Error, Sbom::SPDX::Error]

    runs.times do
      components = Array.new( random.rand( 0..3 ) ) { component_data }
      plugins = components.select { |c| c['kind'] == 'plugin' }.map { |c| [c['name'], c['version']] }
      record = record_data( plugins )
      sources = Class.new( SbomGoldenFixture::Sources ) { define_method( :build_record ) { |*| record } }.new
      profile = { 'components' => components }
      profile['build_record'] = 'build_info.yml' if random.rand( 2 ).zero?
      context = "seed #{seed}: #{profile.inspect} / #{record.map { |p| p['plugins'] }.inspect}"

      begin
        document = Sbom::Generator.new( '/nowhere', profile: Sbom::Profile.new( profile ), sources: sources,
                                                    license_list: SbomGoldenFixture::LICENSES ).document
        stamp = { timestamp: 'T', serial_number: 'urn:uuid:x' }
        cdx = JSON.parse( Sbom::CycloneDX.new( document, **stamp ).render.string )
        spdx = JSON.parse( Sbom::SPDX.new( document, **stamp ).render.string )
      rescue *refusals
        next
      rescue StandardError => e
        raise "#{context} raised #{e.class}: #{e.message}"
      end

      flatten = ->(list) { list.flat_map { |c| [c] + flatten.call( c['components'] || [] ) + flatten.call( c.dig( 'pedigree', 'ancestors' ) || [] ) } }
      everything = flatten.call( [cdx.dig( 'metadata', 'component' )] + cdx['components'] )
      refs = everything.map { |c| c['bom-ref'] }
      expect( refs.uniq.size ).to eq(refs.size), context

      ids = spdx['packages'].map { |p| p['SPDXID'] }
      expect( ids ).to all(match(/\ASPDXRef-[A-Za-z0-9.-]+\z/)), context
      expect( ids.uniq.size ).to eq(ids.size), context
      spdx['relationships'].each do |r|
        expect( ids + ['SPDXRef-DOCUMENT'] ).to include(r['spdxElementId'], r['relatedSpdxElement']), context
      end

      # Every package in one format is a component in the other, with the same identifier
      expect( spdx['packages'].size ).to eq(everything.size), context
      expect( spdx['packages'].map { |p| p.dig( 'externalRefs', 0, 'referenceLocator' ) }.compact.sort )
        .to eq(everything.map { |c| c['purl'] }.compact.sort), context

      files = everything.select { |c| c['type'] == 'file' }
      expect( files ).to all(satisfy { |f| f['hashes']&.first&.fetch( 'content' )&.match?( /\A\h{64}\z/ ) }), context
      expect( spdx['packages'].count { |p| p['checksums'] } ).to eq(files.size), context
    end
  end

  def expression(depth = 0)
    case random.rand( depth > 2 ? 1 : 4 )
    when 0 then pick( ['MIT', 'Apache-2.0', 'GPL-2.0+', 'LicenseRef-Outer-1', 'DocumentRef-d:LicenseRef-x'] )
    when 1 then "#{expression( depth + 1 )} #{pick( %w[AND OR] )} #{expression( depth + 1 )}"
    when 2 then "(#{expression( depth + 1 )})"
    else "#{pick( %w[MIT GPL-2.0-or-later] )} WITH Classpath-exception-2.0"
    end
  end

  it 'accepts any expression the grammar builds, and refuses it with any one token taken out' do
    runs.times do
      text = expression
      expect( Sbom::License.expression?( text ) ).to be(true), "seed #{seed}: #{text.inspect}"

      tokens = text.scan( Sbom::License::TOKEN )
      next if tokens.size < 2

      # An expression has one more operand than operators, and balanced parentheses. Taking
      # out any one token breaks one or the other.
      broken = tokens.dup.tap { |t| t.delete_at( random.rand( t.size ) ) }.join( ' ' )
      expect( Sbom::License.expression?( broken ) ).to be(false), "seed #{seed}: #{text.inspect} -> #{broken.inspect}"
    end
  end

  # Both formats are rendered from one model, so any document must say the same in each
  it 'renders any generated document with the same components and PURLs in both formats' do
    runs.times do
      profile = { 'categories' => pick( [%w[runtime], %w[runtime selftest]] ), 'name' => pick( %w[ceedling ex.ample a_b] ) }
      document = Sbom::Generator.new(
        '/nowhere', profile: Sbom::Profile.new( profile ), sources: SbomGoldenFixture::Sources.new,
                    license_list: SbomGoldenFixture::LICENSES
      ).document

      stamp = { timestamp: 'T', serial_number: 'urn:uuid:x' }
      cdx = JSON.parse( Sbom::CycloneDX.new( document, **stamp ).render.string )
      spdx = JSON.parse( Sbom::SPDX.new( document, **stamp ).render.string )

      flatten = ->(list) { list.flat_map { |c| [c] + flatten.call( c['components'] || [] ) } }
      cdx_components = flatten.call( cdx['components'] )
      ancestors = ([cdx.dig( 'metadata', 'component' )] + cdx_components).flat_map { |c| c.dig( 'pedigree', 'ancestors' ) || [] }

      cdx_purls = ([cdx.dig( 'metadata', 'component', 'purl' )] + (cdx_components + ancestors).map { |c| c['purl'] }).compact.sort
      spdx_purls = spdx['packages'].flat_map { |p| (p['externalRefs'] || []).map { |r| r['referenceLocator'] } }.sort

      expect( spdx_purls ).to eq(cdx_purls), "seed #{seed}: #{profile.inspect}"
      expect( spdx['packages'].size ).to eq(1 + cdx_components.size + ancestors.size), "seed #{seed}: #{profile.inspect}"
    end
  end

end
