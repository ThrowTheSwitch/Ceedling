# =========================================================================
#   Ceedling - Test-Centered Build System for C
#   ThrowTheSwitch.org
#   Copyright (c) 2010-26 Mike Karlesky, Mark VanderVoord, & Greg Williams
#   SPDX-License-Identifier: MIT
# =========================================================================

require 'ceedling/constants'
require 'ceedling/exceptions'
require 'benchmark'

class ToolExecutor

  # Populate a tool config hash's :name key from `default` if the user did not set one explicitly.
  def self.default_name!(tool, default)
    tool[:name] = default if tool[:name].nil?
  end

  constructor :tool_executor_helper, :loginator, :verbosinator, :system_wrapper, :ruby_expandinator

  # build up a command line from yaml provided config

  # @param extra_params is an array of parameters to append to executable (prepend to rest of command line)
  # @param trailing is an array of parameters to append after the tool's own arguments
  def build_command_line(tool_config, extra_params, *args, trailing: [])
    command = {}

    command[:name] = tool_config[:name]
    command[:executable] = tool_config[:executable]

    command[:options] = {} # Blank to hold options set before `exec()` processes

    # Basic premise is to iterate top to bottom through arguments using '$' as
    # a string replacement indicator to expand globals or inline yaml arrays
    # into command line arguments via substitution strings.
    executable = @tool_executor_helper.osify_path_separators(
      expandify_element(tool_config[:name], tool_config[:executable], *args)
    )

    command[:line] = [
      executable,
      extra_params.join(' ').strip,
      build_arguments(tool_config[:name], tool_config[:arguments], *args),
      trailing.join(' ').strip,
      ].reject{|s| s.nil? || s.empty?}.join(' ').strip

    # Log command as is
    @loginator.lazy( Verbosity::DEBUG ) { "> Command: #{command}\n\n" }

    # Update executable after any expansion
    command[:executable] = executable

    return command
  end

  # shell out, execute command, and return response
  def exec(command, args=[])
    options = command[:options]

    options[:boom] = true if (options[:boom].nil?)
    options[:stderr_redirect] = StdErrRedirect::NONE if (options[:stderr_redirect].nil?)

    # Build command line
    command_line = [
      command[:line].strip,
      args,
      @tool_executor_helper.stderr_redirect_cmdline_append( options ),
      ].flatten.compact.join(' ')

    shell_result = {
      :output => '',
      :stdout => '',
      :stderr => '',
      :exit_code => 0
    }

    # Wrap system level tool execution in exception handling
    begin
      time = Benchmark.realtime do 
        shell_result = @system_wrapper.shell_capture3( command:command_line, boom:options[:boom] )
      end

      relay_exit_code( shell_result, options )
      shell_result[:time] = time

    # Ultimately, re-raise the exception as ShellException populated with the exception message
    rescue => error
      raise ShellException.new( name:pretty_tool_name( command ), message: "#{command_line}\n#{error.message}" )

    # Be sure to log what we can
    ensure
      # Scrub the string for illegal output
      unless shell_result[:output].nil?
        shell_result[:output] = shell_result[:output].scrub if "".respond_to?(:scrub)
        shell_result[:output].gsub!(/\033\[[\d;]*m/,'')
      end

      @tool_executor_helper.log_results( command_line, shell_result )
    end

    # Go boom if exit code is not 0 and that code means a fatal error
    # (Sometimes we don't want a non-0 exit code to cause an exception as the exit code may not mean a build-ending failure)
    if ((shell_result[:exit_code] != 0) and options[:boom])
      raise failure( command, shell_result, command_line: command_line )
    end

    return shell_result
  end

  # Reports whether an executed command failed, whatever its `:boom` setting.
  #
  # A command run with `:boom` false always reports an `:exit_code` of 0 (see
  # SystemWrapper#shell_capture3). Callers handling a failure themselves need the process
  # status instead. A process killed by a signal has no exit status and counts as failed.
  # A result without a status, such as a test double, falls back to its `:exit_code`.
  def failed?(shell_result)
    status = shell_result[:status]

    return !status.success? unless status.nil?

    return shell_result[:exit_code] != 0
  end

  # The exception for a command that ran and failed, worded alike whether `exec` raises it or
  # a caller that ran the command with `:boom` false does.
  def failure(command, shell_result, command_line: command[:line].strip)
    return ShellException.new( shell_result: shell_result, name: pretty_tool_name( command ), message: "Executed Command: #{command_line}" )
  end

  private #############################

  # A command run with `:boom` false reads as a success. A caller that raises the failure
  # itself asks for the process's own exit code, so the log and the failure both report it.
  def relay_exit_code(shell_result, options)
    return unless options[:relay_exit_code] && shell_result[:status]

    shell_result[:exit_code] = shell_result[:status].exitstatus
  end

  def build_arguments(tool_name, config, *args)
    build_string = ''

    return nil if (config.nil?)

    # Iterate through each argument

    # The yaml blob array needs to be flattened so that yaml alias substitution is handled
    # correctly as it creates a nested array when an anchor is dereferenced
    config.flatten.each do |element|
      argument = ''

      case(element)
        # If we find a simple string then look for string replacement operators
        #  and expand with the parameters in this method's argument list
        when String then argument = expandify_element(tool_name, element, *args)
        # If we find a hash, then we grab the key as a substitution string and expand the
        #  hash's value(s) within that substitution string
        when Hash   then argument = dehashify_argument_elements(tool_name, element)
      end

      build_string.concat("#{argument} ") if (argument.length > 0)
    end

    build_string.strip!
    return build_string if (build_string.length > 0)
    return nil
  end


  # Handle simple text string argument & argument array string replacement operators
  def expandify_element(tool_name, element, *args)
    match = //
    to_process = nil

    # Handle ${#} input replacement, unless the operator itself is escaped (`\${#}`) --
    # an escaped token is left for the unconditional `\$` unescape below to turn into
    # literal '${#}' text instead of triggering substitution.
    match_data = element.match(PATTERNS::TOOL_EXECUTOR_ARGUMENT_REPLACEMENT)
    if match_data && !match_data.pre_match.end_with?('\\')
      # Convert argument numbering from configuration 1-indexed to array 0-indexed
      args_index = (match_data[2].to_i - 1)

      args_size = args.nil? ? 0 : args.size()

      if (args_size == 0)
        error = "Command building for tool '#{tool_name}' expects argument data but was provided none."
        raise CeedlingException.new( error )
      end

      if (args_index >= args_size)
        error = "Command building for tool '#{tool_name}' was provided only #{args_size} arguments but references a replacement operator #{match_data[1]}."
        raise CeedlingException.new( error )
      end

      match = /#{Regexp.escape(match_data[1])}/
      to_process = args[args_index]
    end

    # Simple string argument: replace escaped '\$' and strip
    element.sub!(/\\\$/, '$')
    element.strip!

    build_string = ''

    # Handle array or anything else passed into method to be expanded in place of replacement operators
    case (to_process)
      when Array then to_process.each {|value| build_string.concat( "#{substitute( element, match, value )} " ) } if (to_process.size > 0)
      else build_string.concat( substitute( element, match, to_process ) )
    end

    # Handle inline ruby string substitution
    build_string.replace(@ruby_expandinator.expand(build_string, source: "tool '#{tool_name}'"))

    return build_string.strip
  end


  # handle argument hash: keys are substitution strings, values are data to be expanded within substitution strings
  def dehashify_argument_elements(tool_name, hash)
    build_string = ''
    elements = []

    # grab the substitution string (hash key)
    substitution = hash.keys[0].to_s
    # grab the string(s) to squirt into the substitution string (hash value)
    expand = hash[hash.keys[0]]

    if (expand.nil?)
      error = "Tool '#{tool_name}' could not expand nil elements for substitution string '#{substitution}'."
      raise CeedlingException.new( error )
    end

    # array-ify expansion input if only a single string
    expansion = ((expand.class == String) ? [expand] : expand)

    expansion.each do |item|
      # `item.class == String` guards every check that calls `=~` on `item` below --
      # Ruby 3.2 removed the default Object#=~, so calling it on a non-String item
      # (an Array, an Integer, ...) raises NoMethodError instead of returning nil the
      # way it harmlessly used to. Checking the class first, before ever calling `=~`,
      # keeps a non-String item flowing to the Array/literal/unsupported-type checks
      # below instead of crashing here.
      #
      # String eval substitution
      if (item.class == String) && (item =~ PATTERNS::RUBY_STRING_REPLACEMENT)
        elements << @ruby_expandinator.expand(item, source: "tool '#{tool_name}'")
      # Global constants
      elsif (item.class == String) && @system_wrapper.constants_include?(item)
        const = Object.const_get(item)
        if (const.nil?)
          error = "Tool '#{tool_name}' found constant '#{item}' to be nil."
          raise CeedlingException.new( error )
        else
          elements << const
        end
      elsif (item.class == Array)
        elements << item
      elsif (item.class == String)
        # Neither a Ruby-replacement pattern nor a recognized global constant -- use the
        # literal text as-is. The array-substitution shortcut documented in tools.md
        # (`-l$-lib:` with a YAML array of plain library names) depends on this: each
        # name is a literal value to drop into the substitution string, not a reference
        # to anything else.
        elements << item
      else
        error = "Tool '#{tool_name}' cannot expand value having type '#{item.class}' for substitution string '#{substitution}'."
        raise CeedlingException.new( error )
      end
    end

    # expand elements (whether string or array) into substitution string & replace escaped '\$'
    elements.flatten!
    elements.each do |element|
      build_string.concat( substitute( substitution, /(?<!\\)\$/, element ) ) # don't replace escaped '\$' but allow us to replace just a lonesome '$'
      build_string.gsub!(/\\\$/, '$')
      build_string.concat(' ')
    end

    return build_string.strip
  end

  # Replaces the first match of pattern in template with value, taken literally. A
  # replacement string would read a path's `\0`, `\1` or `\\` as a back-reference.
  def substitute(template, pattern, value)
    return template.sub( pattern ) { value.to_s }
  end

  def pretty_tool_name(command)
    # Titleize command's name -- each word capitalized plus underscores replaced with spaces
    name = "#{command[:name].split(/ |\_/).map(&:capitalize).join(" ")}"

    executable = command[:executable].empty? ? '<no executable>' : command[:executable]

    # 'Name' (executable) 
    return "'#{name}' " + "(#{executable})"
  end

end
