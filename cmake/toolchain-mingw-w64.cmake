# Toolchain file for cross-compiling to Windows with MinGW-w64.
#
#   cmake -S . -B build/win32 -G Ninja \
#         -DCMAKE_TOOLCHAIN_FILE=cmake/toolchain-mingw-w64.cmake
#
# The sysroot layout differs between distributions: Arch and Ubuntu install the
# headers and libraries under /usr/x86_64-w64-mingw32/, Fedora under
# /usr/x86_64-w64-mingw32/sys-root/mingw/. Both are detected here; MINGW_SYSROOT
# overrides the guess.
#
# Set MINGW_TOOLCHAIN_PREFIX to use a differently named cross compiler
# (aarch64-w64-mingw32 and friends) - the rest of the file follows from it.

set(CMAKE_SYSTEM_NAME Windows)
set(CMAKE_SYSTEM_PROCESSOR x86_64)

set(MINGW_TOOLCHAIN_PREFIX "x86_64-w64-mingw32" CACHE STRING
    "Cross compiler prefix")

set(CMAKE_C_COMPILER   "${MINGW_TOOLCHAIN_PREFIX}-gcc")
set(CMAKE_CXX_COMPILER "${MINGW_TOOLCHAIN_PREFIX}-g++")
set(CMAKE_RC_COMPILER  "${MINGW_TOOLCHAIN_PREFIX}-windres")
set(CMAKE_AR           "${MINGW_TOOLCHAIN_PREFIX}-ar")
set(CMAKE_RANLIB       "${MINGW_TOOLCHAIN_PREFIX}-ranlib")
set(CMAKE_STRIP        "${MINGW_TOOLCHAIN_PREFIX}-strip")

if(NOT MINGW_SYSROOT)
  set(MINGW_SYSROOT "/usr/${MINGW_TOOLCHAIN_PREFIX}" CACHE PATH
      "MinGW sysroot (headers and libraries)")
  if(EXISTS "/usr/${MINGW_TOOLCHAIN_PREFIX}/sys-root/mingw")
    # Fedora's mingw64-* packages
    set(MINGW_SYSROOT "/usr/${MINGW_TOOLCHAIN_PREFIX}/sys-root/mingw"
        CACHE PATH "MinGW sysroot (headers and libraries)" FORCE)
  endif()
endif()

# The Windows headers and libraries come from the sysroot, the build tools
# (cmake, ninja, the host reswrap) from the host.
set(CMAKE_FIND_ROOT_PATH "${MINGW_SYSROOT}")
set(CMAKE_FIND_ROOT_PATH_MODE_PROGRAM NEVER)
set(CMAKE_FIND_ROOT_PATH_MODE_LIBRARY ONLY)
set(CMAKE_FIND_ROOT_PATH_MODE_INCLUDE ONLY)
set(CMAKE_FIND_ROOT_PATH_MODE_PACKAGE ONLY)

# Never try to run a Windows binary during the build.
set(CMAKE_CROSSCOMPILING_EMULATOR "")

# FOX's fxpty_win32.cpp uses the pseudo-console API, which mingw-w64 declares
# only at NTDDI_VERSION >= 0x0A000006 (Windows 10). Headers 14 and newer (Arch,
# Fedora rawhide) declare it unconditionally, headers 11 and 12 (Ubuntu 24.04,
# Fedora 41/42) do not - and then the build fails with "'HPCON' has not been
# declared". Setting the version here is cleaner than patching the source or
# pinning a distribution: the application targets Windows 10 anyway.
set(CMAKE_CXX_FLAGS_INIT "-DNTDDI_VERSION=0x0A000006")
set(CMAKE_C_FLAGS_INIT "-DNTDDI_VERSION=0x0A000006")
