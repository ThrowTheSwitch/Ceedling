# =========================================================================
#   Ceedling - Test-Centered Build System for C
#   ThrowTheSwitch.org
#   Copyright (c) 2010-26 Mike Karlesky, Mark VanderVoord, & Greg Williams
#   SPDX-License-Identifier: MIT
# =========================================================================

require 'cmock'
require 'ceedling/framework_logging'

# CMock prints with its own `puts` in these classes. Until it takes the logging hook, their
# messages reach Ceedling's logger this way. Plugins load later, so CMock is still the real
# class here, and a plugin such as FFF that puts its own class under CMock's name leaves the
# real one routed.
[CMock, CMockConfig, CMockHeaderParser].each do |klass|
  FrameworkLogging.route( klass )
end

class GeneratorMocks

  constructor :configurator

  # The class under CMock's name, with the build's logging hook added to its options
  def manufacture(config)
    return CMock.new( config.merge( logger: FrameworkLogging.build_hook ) )
  end

  # The class that writes each mock. A plugin such as FFF puts its own in CMock's place.
  def generator_name
    return CMock.name
  end

  def build_configuration( output_path, overrides: {} )
    config = @configurator.get_cmock_config
    config[:mock_path] = output_path

    # A project sets one overall verbosity; CMock's own scale is coarser (errors
    # only, warnings and errors, normal, verbose), so this maps the finer scale
    # down onto CMock's four levels. CMock's normal messages announce each mock,
    # which Ceedling's own progress line already does, so they print only at
    # DEBUG. Middling verbosity levels settle on CMock's "warnings and errors".
    # Every message CMock prints reaches Ceedling's logger (see FrameworkLogging).
    verbosity = @configurator.project_verbosity

    config[:verbosity] = 1

    if    (verbosity <= Verbosity::ERRORS)
      # CMock's quietest level -- errors only, since it has no true silent mode.
      config[:verbosity] = 0
    elsif (verbosity == Verbosity::DEBUG)
      config[:verbosity] = 3
    end

    # A caller with a reason to run this one mock through CMock differently than
    # the project's own defaults hands in exactly the settings that differ; those
    # win over whatever was computed above.
    config.merge!( overrides )

    return config
  end
  
end
