# =========================================================================
#   Ceedling - Test-Centered Build System for C
#   ThrowTheSwitch.org
#   Copyright (c) 2010-26 Mike Karlesky, Mark VanderVoord, & Greg Williams
#   SPDX-License-Identifier: MIT
# =========================================================================

require 'yaml'
require 'contract/contract'

module Contract

  # One contract row, as its file states it. `legs` always holds at least one leg.
  Row = Struct.new(
    :id, :title, :platforms, :platform_note, :modes, :plugins, :tree, :project, :steps,
    :legs, :divergences, :target, :path,
    keyword_init: true
  ) do
    # Every mode and leg the row runs, as the names its recorded sections use
    def variants
      return modes.flat_map { |mode| legs.map { |leg| Variant.new( mode: mode, leg: leg ) } }
    end

    def partials?
      return project.dig( :project, :use_partials ) == true
    end
  end

  # One way to build a row. The default leg has no name. A named leg adds plugins and
  # configuration, may replace the steps, and may need a tool or another compiler.
  Leg = Struct.new( :name, :plugins, :project, :steps, :requires, :cc, :note, keyword_init: true ) do
    def default?
      return name.nil?
    end

    # Whether the leg changes what the oracle reads apart from the compiler: the files
    # its own steps write, or project settings the oracle resolves with. Such a leg may
    # resolve differently, so it may keep its own compiler column.
    def oracle_inputs?
      return true unless steps.nil?

      return ORACLE_SETTINGS.any? { |keys| !project.dig( *keys ).nil? }
    end
  end

  # The project settings the oracle reads
  ORACLE_SETTINGS = [[:paths], [:defines, :test], [:extension, :header], [:cmock, :mock_prefix], [:cmock, :mock_suffix]].freeze

  # One mode of one leg
  Variant = Struct.new( :mode, :leg, keyword_init: true ) do
    def key
      return leg.default? ? mode : "#{mode}/#{leg.name}"
    end
  end

  # One step of a row's build. `arg` is a task for `build`, files for `write`, paths for
  # `delete`, and nil for `clobber`. A `build` step may also give the Ceedling arguments
  # that go before its task and the directory it runs from. It may ask its report for the
  # task's own output lines, the build's messages, each test's results file and a listing
  # of named directories.
  Step = Struct.new( :kind, :arg, :args, :cwd, :listing, :messages, :results, :directories, keyword_init: true ) do
    def build?
      return kind == 'build'
    end

    def arguments
      return args || []
    end

    def listing?
      return listing == true
    end

    def messages?
      return messages == true
    end

    def results?
      return results == true
    end

    def directories
      return self[:directories] || []
    end
  end

  # A declared difference between Ceedling and the compiler at one resolved entry
  Divergence = Struct.new( :at, :kind, :note, keyword_init: true )

  # Reads row files and refuses any it cannot use exactly.
  #
  # Every key is checked, so a misspelled field fails loudly instead of being ignored.
  module Loader

    AREAS        = %w[RES MOCK PART LINK GEN COL ISO DELTA COV ORC CLI].freeze
    ROW_KEYS     = %w[id title platforms platform_note modes plugins tree project steps legs divergences target].freeze
    LEG_KEYS     = %w[plugins project steps requires cc note].freeze
    # The sections a build report holds, as Report::SECTIONS and Report::OPTIONAL_SECTIONS name them, plus its task
    TARGET_SECTIONS = %w[task outcome resolved search_paths placements link_set entered listing messages results directories].freeze
    STEP_KINDS   = %w[build write delete clobber].freeze
    # The keys a build step takes beside its task
    BUILD_OPTIONS = %w[args cwd listing messages results directories].freeze
    # The build step keys that switch a section on
    SWITCHES      = %w[listing messages results].freeze
    DIVERGENCE_KEYS  = %w[at kind note].freeze
    DIVERGENCE_KINDS = %w[defect convention].freeze
    DEFAULT_STEPS    = [Step.new( kind: 'build', arg: 'test:all' )].freeze

    # Every row in `dir`, in ID order
    def self.all(dir = ROWS_DIR)
      return Dir.glob( File.join( dir, '*.yml' ) ).sort.map { |path| load( path ) }
    end

    def self.load(path)
      data = YAML.safe_load( File.read( path ), permitted_classes: [Symbol], aliases: false )
      row  = parse( data, source: path )

      expected = File.basename( path, '.yml' )
      fail!( path, "id #{row.id} does not match its filename #{expected}" ) unless row.id == expected

      row.path = path
      return row
    end

    # A Row from a row file's parsed content
    def self.parse(data, source: 'row')
      fail!( source, 'a row is a mapping' ) unless data.is_a?( Hash )
      keys!( source, data, ROW_KEYS, 'row' )

      id = data['id']
      fail!( source, "id #{id.inspect} is not an area code and three digits, such as ISO-001" ) unless id.is_a?( String ) && id.match?( /\A(#{AREAS.join( '|' )})-\d{3}\z/ )

      title = data['title']
      fail!( source, 'title must be a non-empty string' ) unless title.is_a?( String ) && !title.strip.empty?

      platforms = list( source, data, 'platforms', PLATFORMS )
      note      = data['platform_note']
      if platforms.sort != PLATFORMS.sort
        fail!( source, 'a row that narrows its platforms gives the reason in platform_note' ) unless note.is_a?( String ) && !note.strip.empty?
      end

      modes = list( source, data, 'modes', MODES, default: nil )
      fail!( source, 'modes must name at least one :use_test_preprocessor value' ) if modes.nil? || modes.empty?

      project = data['project'] || {}
      fail!( source, 'project must be a mapping of project file sections' ) unless project.is_a?( Hash )

      row = Row.new(
        id:            id,
        title:         title,
        platforms:     platforms,
        platform_note: note,
        modes:         modes,
        plugins:       strings( source, data, 'plugins' ),
        tree:          tree( source, data['tree'], 'tree', required: true ),
        project:       project,
        steps:         steps( source, data['steps'] ) || DEFAULT_STEPS,
        legs:          legs( source, data['legs'] ),
        divergences:   divergences( source, data['divergences'] ),
        target:        data['target']
      )

      target!( source, data['target'], row )

      fail!( source, 'Partials force :use_test_preprocessor :all, so a Partials row lists only the all mode' ) if row.partials? && row.modes != ['all']

      return row
    end

    # A target maps variant keys to promised build reports. A key naming no variant, or a
    # section no report holds, would leave the target unchecked for good, so both fail. A
    # target mapping promises only the keys it names, so an empty one inside a section
    # promises nothing and fails too. An empty build report stands for a build the target
    # leaves as recorded, such as a delta row's first build, but one build must promise.
    def self.target!(source, target, row)
      return if target.nil?

      shape = target.is_a?( Hash ) && target.values.all? { |builds| builds.is_a?( Array ) && builds.all? { |build| build.is_a?( Hash ) } }
      fail!( source, 'target maps each variant key to its promised build reports' ) unless shape

      keys = row.variants.map( &:key )
      target.each do |key, builds|
        fail!( source, "target names #{key}, which is no variant of this row; its variants are #{keys.join( ', ' )}" ) unless keys.include?( key )
        fail!( source, "target for #{key} promises no build" ) if builds.empty?

        builds.flat_map( &:keys ).uniq.each do |section|
          fail!( source, "target for #{key} names #{section}, which no report holds" ) unless TARGET_SECTIONS.include?( section )
        end

        fail!( source, "target for #{key} promises nothing in any build" ) if builds.all?( &:empty? )

        builds.each_with_index do |build, index|
          empty = build.lazy.filter_map { |section, value| empty_mapping( value, [section] ) }.first
          fail!( source, "target for #{key} build #{index + 1} promises nothing at #{empty}" ) if empty
        end

        asked!( source, key, builds, row )
      end
    end

    # A target promises one build per build step, since a build past the last step never
    # runs. A section a build step asks for is in that build's report only when the step
    # asks, and a directory only when the step lists it, in its one spelling. A target
    # promising anything else could never be met, and would stay pending for good.
    def self.asked!(source, key, builds, row)
      variant = row.variants.find { |each| each.key == key }
      steps   = (variant.leg.steps || row.steps).select( &:build? )
      unless builds.size == steps.size
        fail!( source, "target for #{key} promises #{builds.size} build#{builds.size == 1 ? '' : 's'}, and its steps run #{steps.size}" )
      end

      builds.zip( steps ).each_with_index do |(build, step), index|
        build.each do |section, promise|
          next unless SECTION_ASKED.key?( section )

          fail!( source, "target for #{key} build #{index + 1} promises #{section}, which its step does not ask for" ) unless SECTION_ASKED[section].call( step )
          next unless section == 'directories'

          fail!( source, "target for #{key} build #{index + 1} promises directories as other than a mapping of each directory to its files" ) unless promise.is_a?( Hash )

          promise.each_key do |dir|
            next if step.directories.include?( dir )

            fail!( source, "target for #{key} build #{index + 1} lists directory #{dir}, which its step does not; it lists #{step.directories.join( ', ' )}" )
          end
        end
      end
    end

    # Whether a build step asks for each section a report holds only on request
    SECTION_ASKED = {
      'listing'     => ->( step ) { step.listing? },
      'messages'    => ->( step ) { step.messages? },
      'results'     => ->( step ) { step.results? },
      'directories' => ->( step ) { !step.directories.empty? }
    }.freeze

    # The path to the first mapping in `value` that names no key, as `a > b`, or nil
    def self.empty_mapping(value, at = [])
      return nil unless value.is_a?( Hash )
      return at.join( ' > ' ) if value.empty?

      value.each do |key, inner|
        found = empty_mapping( inner, at + [key] )
        return found if found
      end
      return nil
    end

    def self.fail!(source, message)
      raise RowError, "#{source}: #{message}"
    end

    def self.keys!(source, hash, allowed, what)
      unknown = hash.keys.map( &:to_s ) - allowed
      fail!( source, "unknown #{what} key#{unknown.size > 1 ? 's' : ''} #{unknown.join( ', ' )}" ) unless unknown.empty?
    end

    # A list of names, each one of `allowed`. Absent, it is `default`, every allowed name.
    def self.list(source, data, key, allowed, default: allowed)
      value = data[key]
      return default.nil? ? nil : default.dup if value.nil?

      fail!( source, "#{key} must be a list" ) unless value.is_a?( Array )
      value = value.map( &:to_s )
      unknown = value - allowed
      fail!( source, "#{key} names #{unknown.join( ', ' )}, not one of #{allowed.join( ', ' )}" ) unless unknown.empty?
      return value
    end

    def self.strings(source, data, key)
      value = data[key] || []
      fail!( source, "#{key} must be a list of names" ) unless value.is_a?( Array ) && value.all? { |item| item.is_a?( String ) }
      return value
    end

    # Files by path, each with its text
    def self.tree(source, value, what, required: false)
      return {} if value.nil? && !required

      fail!( source, "#{what} must map each file path to its content" ) unless value.is_a?( Hash ) && !value.empty?
      value.each do |path, content|
        fail!( source, "#{what} path #{path.inspect} must be a string" ) unless path.is_a?( String )
        fail!( source, "#{what} file #{path} needs text content" ) unless content.is_a?( String )
      end
      return value
    end

    def self.steps(source, value)
      return nil if value.nil?

      fail!( source, 'steps must be a list' ) unless value.is_a?( Array ) && !value.empty?
      steps = value.map do |step|
        fail!( source, 'each step is a mapping of one step kind' ) unless step.is_a?( Hash )
        keys!( source, step, STEP_KINDS + BUILD_OPTIONS, 'step' )
        kinds = step.keys.map( &:to_s ) & STEP_KINDS
        fail!( source, 'each step is a mapping of one step kind' ) unless kinds.size == 1

        kind    = kinds.first
        arg     = step[kind]
        options = step.reject { |key, _| key.to_s == kind }
        fail!( source, "only a build step takes #{BUILD_OPTIONS.join( ', ' )}" ) unless kind == 'build' || options.empty?

        case kind
        when 'build'
          fail!( source, 'a build step names a task' ) unless arg.is_a?( String ) && !arg.strip.empty?
        when 'write'
          tree( source, arg, 'write step', required: true )
        when 'delete'
          fail!( source, 'a delete step lists paths' ) unless arg.is_a?( Array ) && !arg.empty? && arg.all? { |path| path.is_a?( String ) }
        when 'clobber'
          fail!( source, 'a clobber step takes no argument' ) unless arg.nil? || arg == true
          arg = nil
        end

        Step.new( kind: kind, arg: arg, **build_options( source, options ) )
      end

      fail!( source, 'steps need at least one build step' ) unless steps.any?( &:build? )
      return steps
    end

    # The options of a build step, as Step holds them
    def self.build_options(source, options)
      args = options['args']
      fail!( source, 'a build step args is a list of arguments' ) unless args.nil? || (args.is_a?( Array ) && !args.empty? && args.all? { |arg| arg.is_a?( String ) && !arg.empty? })

      cwd = options['cwd']
      fail!( source, 'a build step cwd names a directory' ) unless cwd.nil? || (cwd.is_a?( String ) && !cwd.strip.empty?)

      switches = SWITCHES.to_h do |key|
        value = options[key]
        fail!( source, "a build step #{key} is true or false" ) unless value.nil? || value == true || value == false

        [key.to_sym, value == true]
      end

      directories = options['directories']
      paths = directories.is_a?( Array ) && !directories.empty? && directories.all? { |dir| dir.is_a?( String ) && !dir.strip.empty? }
      fail!( source, 'a build step directories is a list of paths' ) unless directories.nil? || paths

      # macOS and Windows file systems ignore letter case, so two spellings may name one place
      directories = Array( directories ).map { |dir| directory( source, dir ) }
      twice = directories.group_by( &:downcase ).find { |_, same| same.size > 1 }
      fail!( source, "a build step directories names #{twice.last.uniq.join( ' and ' )} twice" ) unless twice.nil?

      return { args: args || [], cwd: cwd, directories: directories, **switches }
    end

    # A directory to list in its one spelling: below the project, `..` and below it, or
    # `%{far}` and below it, without `.` segments or climbs. Above the workspace lie other
    # processes' files, which differ on every run, so a climb there fails, and so does a
    # path written from a root, a drive or the home directory. A placeholder stands alone as
    # the first segment, as a tree path writes it.
    def self.directory(source, dir)
      fail!( source, "a build step directories names #{dir}, which lies outside the workspace" ) if dir.match?( %r{\A([\\/~]|[A-Za-z]:)} )

      segments = dir.split( %r{[\\/]} )
      far      = segments.first == '%{far}'
      segments.shift if far || segments.first == '%{app}'
      if segments.any? { |segment| segment.include?( '%{' ) }
        fail!( source, "a build step directories names #{dir}, which uses %{far} or %{app} other than as its first segment" )
      end

      # Segments below the workspace root, or below the far directory
      place = far ? [] : ['app']
      segments.each do |segment|
        next if segment.empty? || segment == '.'

        if segment == '..'
          fail!( source, "a build step directories names #{dir}, which lies outside the workspace" ) if place.empty?
          place.pop
        else
          place << segment
        end
      end

      return File.join( '%{far}', *place ) if far

      spelled = place.first == 'app' ? File.join( '.', *place.drop( 1 ) ).delete_prefix( './' ) : File.join( '..', *place )
      # A path that starts as the home directory or a drive does once its `.` and climbs go
      # names a place outside the workspace too
      fail!( source, "a build step directories names #{dir}, which lies outside the workspace" ) if spelled.match?( /\A(~|[A-Za-z]:)/ )

      return spelled
    end

    def self.legs(source, value)
      return [Leg.new( plugins: [], project: {}, steps: nil, requires: [], cc: nil )] if value.nil?

      fail!( source, 'legs must map each leg name to its settings' ) unless value.is_a?( Hash ) && !value.empty?
      return value.map do |name, settings|
        settings ||= {}
        fail!( source, "leg #{name} must be a mapping" ) unless settings.is_a?( Hash )
        fail!( source, "leg name #{name.inspect} must be a word" ) unless name.is_a?( String ) && name.match?( /\A[a-z0-9_]+\z/ )
        keys!( source, settings, LEG_KEYS, "leg #{name}" )

        project = settings['project'] || {}
        fail!( source, "leg #{name} project must be a mapping" ) unless project.is_a?( Hash )
        cc = settings['cc']
        fail!( source, "leg #{name} cc must name a compiler" ) unless cc.nil? || (cc.is_a?( String ) && !cc.strip.empty?)

        Leg.new(
          name:     name,
          plugins:  strings( source, settings, 'plugins' ),
          project:  project,
          steps:    steps( source, settings['steps'] ),
          requires: strings( source, settings, 'requires' ),
          cc:       cc,
          note:     settings['note']
        )
      end
    end

    def self.divergences(source, value)
      return [] if value.nil?

      fail!( source, 'divergences must be a list' ) unless value.is_a?( Array )
      return value.map do |item|
        fail!( source, 'each divergence is a mapping' ) unless item.is_a?( Hash )
        keys!( source, item, DIVERGENCE_KEYS, 'divergence' )
        at, kind, note = item.values_at( 'at', 'kind', 'note' )
        fail!( source, "divergence at #{at.inspect} must name a resolved entry, as `resolved <includer> <directive>`" ) unless at.is_a?( String ) && at.start_with?( 'resolved ' )
        fail!( source, "divergence kind #{kind.inspect} is not one of #{DIVERGENCE_KINDS.join( ', ' )}" ) unless DIVERGENCE_KINDS.include?( kind )
        fail!( source, 'each divergence explains itself in a note' ) unless note.is_a?( String ) && !note.strip.empty?
        Divergence.new( at: at.delete_prefix( 'resolved ' ), kind: kind, note: note )
      end
    end

  end

end
