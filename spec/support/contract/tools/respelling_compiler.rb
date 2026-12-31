# =========================================================================
#   Ceedling - Test-Centered Build System for C
#   ThrowTheSwitch.org
#   Copyright (c) 2010-26 Mike Karlesky, Mark VanderVoord, & Greg Williams
#   SPDX-License-Identifier: MIT
# =========================================================================

# Runs a real compiler and prints its messages with each path's directories in upper case.
#
# usage: ruby respelling_compiler.rb <compiler> <arguments...>
#
# Some Windows compilers print paths in a letter case of their own. GCC spells a path as its
# -I option does, so it can't show what Ceedling does with such output. The files written
# and the exit status are the real compiler's.
require 'open3'

# A path to a C file or header where a message names one, ahead of a line number or a comma.
# File names keep their case, and so do line markers, which put a path in quotes.
MESSAGE_PATH = %r{((?:[\w.\-]+[/\\])+)([\w.\-]+\.[ch])(?=[:,])}n

# Bytes pass through untouched, since a compiler's quotes may not be text in this process's
# encoding and Windows would double its line endings
out, err, status = Open3.capture3( *ARGV, binmode: true )

{ $stdout => out, $stderr => err }.each do |stream, text|
  stream.binmode
  stream.write( text.gsub( MESSAGE_PATH ) { "#{$1.upcase}#{$2}" } )
end

exit( status.exitstatus || 1 )
