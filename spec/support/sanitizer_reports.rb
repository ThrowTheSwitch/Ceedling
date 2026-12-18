# =========================================================================
#   Ceedling - Test-Centered Build System for C
#   ThrowTheSwitch.org
#   Copyright (c) 2010-26 Mike Karlesky, Mark VanderVoord, & Greg Williams
#   SPDX-License-Identifier: MIT
# =========================================================================

# Sanitizer reports for unit specs, held in memory. Each is real output (GCC 14 on Linux,
# Apple Clang 15 on macOS) from spec/support/fixtures/sanitizer_reports/, the AddressSanitizer
# reports without their shadow byte maps, which nothing reads. The integration specs parse
# the captured files whole.
module SanitizerReports

  REPORTS = {
    'gcc_heap' => <<~'REPORT',
      =================================================================
      ==13==ERROR: AddressSanitizer: heap-buffer-overflow on address 0x502000000020 at pc 0x55b290ecf267 bp 0x7fff4af6e260 sp 0x7fff4af6e258
      WRITE of size 4 at 0x502000000020 thread T0
          #0 0x55b290ecf266 in main /x/heap.c:3
          #1 0x7f608be90ca7 in __libc_start_call_main ../sysdeps/nptl/libc_start_call_main.h:58
          #2 0x7f608be90d64 in __libc_start_main_impl ../csu/libc-start.c:360
          #3 0x55b290ecf100 in _start (/x/heap.out+0x1100) (BuildId: 154354efc4ea5fd1903408c137d93f338aba841f)

      0x502000000020 is located 0 bytes after 16-byte region [0x502000000010,0x502000000020)
      allocated by thread T0 here:
          #0 0x7f608c762c57 in malloc ../../../../src/libsanitizer/asan/asan_malloc_linux.cpp:69
          #1 0x55b290ecf1da in main /x/heap.c:3
          #2 0x7f608be90ca7 in __libc_start_call_main ../sysdeps/nptl/libc_start_call_main.h:58

      SUMMARY: AddressSanitizer: heap-buffer-overflow /x/heap.c:3 in main
      ==13==ABORTING
    REPORT
    'clang_asan_heap' => <<~'REPORT',
      =================================================================
      ==34860==ERROR: AddressSanitizer: heap-buffer-overflow on address 0x6020000000a0 at pc 0x00010978ce5d bp 0x7ff7b6775f80 sp 0x7ff7b6775f78
      WRITE of size 4 at 0x6020000000a0 thread T0
          #0 0x10978ce5c in main heap.c:3
          #1 0x7ff80b4ac344 in start+0x774 (dyld:x86_64+0xfffffffffff5c344)

      0x6020000000a0 is located 0 bytes after 16-byte region [0x602000000090,0x6020000000a0)
      allocated by thread T0 here:
          #0 0x10a221e40 in wrap_malloc+0xa0 (libclang_rt.asan_osx_dynamic.dylib:x86_64h+0xdde40)
          #1 0x10978cd98 in main heap.c:3
          #2 0x7ff80b4ac344 in start+0x774 (dyld:x86_64+0xfffffffffff5c344)

      SUMMARY: AddressSanitizer: heap-buffer-overflow heap.c:3 in main
      ==34860==ABORTING
    REPORT
    'gcc_leak' => <<~'REPORT',

      =================================================================
      ==19==ERROR: LeakSanitizer: detected memory leaks

      Direct leak of 32 byte(s) in 1 object(s) allocated from:
          #0 0x7f2d14743c57 in malloc ../../../../src/libsanitizer/asan/asan_malloc_linux.cpp:69
          #1 0x55db1ae3219a in main /x/leak.c:4
          #2 0x7f2d13e71ca7 in __libc_start_call_main ../sysdeps/nptl/libc_start_call_main.h:58

      SUMMARY: AddressSanitizer: 32 byte(s) leaked in 1 allocation(s).
    REPORT
    'gcc_segv' => <<~'REPORT',
      segv.c:2:53: runtime error: load of null pointer of type 'uint32_t'
          #0 0x56319c1561c0 in main /x/segv.c:2
          #1 0x7f3d51844ca7 in __libc_start_call_main ../sysdeps/nptl/libc_start_call_main.h:58
          #2 0x7f3d51844d64 in __libc_start_main_impl ../csu/libc-start.c:360
          #3 0x56319c1560c0 in _start (/x/segv.out+0x10c0) (BuildId: a7358f4ca3e1903dd1bc22e16b15bdb46bb87a92)

    REPORT
    'gcc_ubsan_shift' => <<~'REPORT',
      ub.c:3:67: runtime error: left shift of 128 by 24 places cannot be represented in type 'int'
          #0 0x556361836270 in main /x/ub.c:3
          #1 0x7f83aa8e9ca7 in __libc_start_call_main ../sysdeps/nptl/libc_start_call_main.h:58
          #2 0x7f83aa8e9d64 in __libc_start_main_impl ../csu/libc-start.c:360
          #3 0x5563618360e0 in _start (/x/ub.out+0x10e0) (BuildId: a095f27d01a3014853980a08bf835d43e3b31098)

    REPORT
    'clang_ubsan_shift' => <<~'REPORT',
      ub.c:3:67: runtime error: left shift of 128 by 24 places cannot be represented in type 'int'
          #0 0x108be9ba9 in main ub.c:3
          #1 0x7ff80b4ac344 in start+0x774 (dyld:x86_64+0xfffffffffff5c344)

      SUMMARY: UndefinedBehaviorSanitizer: undefined-behavior ub.c:3:67 in 
    REPORT
  }.freeze

  def self.report(name)
    return REPORTS.fetch( name )
  end

end
