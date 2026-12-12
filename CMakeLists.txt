################################################################################
#                                                                              #
#   G R A Z W O R T R A E T S E L   -   R i p p e r                             #
#                                                                              #
#   Application build. The two dependencies are consumed, not built:           #
#                                                                              #
#     -DGRZ_DEPS=system      use the distribution's MuPDF and FOX               #
#     -DGRZ_DEPS=vendored    use extern/mupdf and extern/fox-toolkit-phase2     #
#                            build trees (scripts/build-mupdf-linux.sh and      #
#                            extern/fox-toolkit-phase2/scripts/                 #
#                            build-fox2-wayland.sh), never the network          #
#                                                                              #
#   The FOX toolkit shares its library name across platforms, so exactly one    #
#   FOX_PLATFORM is built per configure run; "x11" needs an X11 build tree.     #
#                                                                              #
#   Windows: add -DCMAKE_TOOLCHAIN_FILE=cmake/toolchain-mingw-w64.cmake and    #
#   -DGRZ_PLATFORMS=win32; the result is the portable directory the zip has.   #
#                                                                              #
################################################################################
cmake_minimum_required(VERSION 3.20)

# ---- version: VERSION.txt is the single source of truth ----------------------
file(READ "${CMAKE_CURRENT_SOURCE_DIR}/VERSION.txt" _version_file)
string(REGEX MATCH "[0-9]+\\.[0-9]+\\.[0-9]+" GRZ_VERSION "${_version_file}")
if(NOT GRZ_VERSION)
  message(FATAL_ERROR "VERSION.txt must contain MAJOR.MINOR.PATCH")
endif()

project(grazraetsel VERSION ${GRZ_VERSION} LANGUAGES CXX)

if(WIN32)
  # resources/grazraetsel.rc, compiled by the toolchain's windres.
  enable_language(RC)
endif()

include(GNUInstallDirs)

set(CMAKE_CXX_STANDARD 17)
set(CMAKE_CXX_STANDARD_REQUIRED ON)
set(CMAKE_CXX_EXTENSIONS OFF)
set(CMAKE_CXX_VISIBILITY_PRESET hidden)

# ---- options ----------------------------------------------------------------
set(GRZ_DEPS "auto" CACHE STRING
    "Where MuPDF and FOX come from: auto, system or vendored")
set_property(CACHE GRZ_DEPS PROPERTY STRINGS auto system vendored)
if(NOT GRZ_DEPS MATCHES "^(auto|system|vendored)$")
  message(FATAL_ERROR "GRZ_DEPS must be auto, system or vendored (got '${GRZ_DEPS}')")
endif()

set(GRZ_PLATFORMS "wayland;x11" CACHE STRING
    "FOX windowing platforms to build, separated by ';' (wayland, x11, win32)")
foreach(_platform IN LISTS GRZ_PLATFORMS)
  if(NOT _platform MATCHES "^(wayland|x11|win32)$")
    message(FATAL_ERROR
      "GRZ_PLATFORMS may only contain wayland, x11 and win32 "
      "(got '${_platform}')")
  endif()
endforeach()
if("win32" IN_LIST GRZ_PLATFORMS AND NOT WIN32)
  message(FATAL_ERROR
    "GRZ_PLATFORMS contains win32, but this is not a Windows target.\n"
    "  configure with -DCMAKE_TOOLCHAIN_FILE=cmake/toolchain-mingw-w64.cmake\n"
    "  and -DGRZ_PLATFORMS=win32")
endif()
if(WIN32 AND NOT GRZ_PLATFORMS STREQUAL "win32")
  message(FATAL_ERROR
    "a Windows target builds exactly GRZ_PLATFORMS=win32 (got "
    "'${GRZ_PLATFORMS}')")
endif()

option(GRZ_STRIP "Strip shipped binaries and the FOX library" ON)
option(GRZ_WARNINGS "Build with -Wall -Wextra" ON)

list(APPEND CMAKE_MODULE_PATH "${CMAKE_CURRENT_SOURCE_DIR}/cmake")

# ---- development dependencies (never downloaded here) ----------------------
set(FOX_REPO "${CMAKE_CURRENT_SOURCE_DIR}/extern/fox-toolkit-phase2")
set(FOX_BUILD_ROOT "${FOX_REPO}/tmp" CACHE PATH
    "Directory holding the per-platform FOX build trees (GRZ_DEPS=vendored)")
set(MUPDF_SRC "${CMAKE_CURRENT_SOURCE_DIR}/extern/mupdf" CACHE PATH
    "MuPDF source tree (GRZ_DEPS=vendored)")
# The default follows the target: scripts/build-mupdf-linux.sh writes
# build/linux, scripts/build-mupdf-mingw.sh writes build/mingw. A cross build
# that silently took the ELF archives would fail much later, at link time.
if(WIN32)
  set(_mupdf_build_default "${MUPDF_SRC}/build/mingw")
else()
  set(_mupdf_build_default "${MUPDF_SRC}/build/linux")
endif()
set(MUPDF_BUILD_DIR "${_mupdf_build_default}" CACHE PATH
    "MuPDF build tree to link against (GRZ_DEPS=vendored)")

# ---- MuPDF ------------------------------------------------------------------
# GRZ_DEPS=auto prefers the distribution package, but only when it can actually
# be linked: a package can be installed and unusable at the same time (Arch's
# libmupdf.so after a libcmark-gfm upgrade left cmark_* undefined), and that
# must not surface as a link error in the middle of the application build.
set(GRZ_MUPDF_SOURCE "")
if(NOT GRZ_DEPS STREQUAL "vendored")
  find_package(MuPDF QUIET)
  if(MuPDF_FOUND)
    include(CheckCXXSourceCompiles)
    include(CMakePushCheckState)
    # Re-probe on every configure: the result belongs to one particular
    # library, and a cached "it works" (or "it does not") outlives a package
    # upgrade or a switch between system and vendored.
    unset(GRZ_MUPDF_LINKS CACHE)
    cmake_push_check_state(RESET)
    set(CMAKE_REQUIRED_INCLUDES "${MuPDF_INCLUDE_DIRS}")
    # m mirrors the application's own link line; the archives need it.
    set(CMAKE_REQUIRED_LIBRARIES "${MuPDF_LIBRARIES};m")
    check_cxx_source_compiles("
      #include <mupdf/fitz.h>
      int main(void) {
        fz_context *ctx = fz_new_context(NULL, NULL, FZ_STORE_DEFAULT);
        if (!ctx) return 1;
        fz_drop_context(ctx);
        return 0;
      }" GRZ_MUPDF_LINKS)
    cmake_pop_check_state()
    if(GRZ_MUPDF_LINKS)
      set(GRZ_MUPDF_SOURCE "system")
      message(STATUS "MuPDF ${MuPDF_VERSION}: system ${MuPDF_LIBRARY}")
    elseif(GRZ_DEPS STREQUAL "system")
      message(FATAL_ERROR
        "GRZ_DEPS=system, but ${MuPDF_LIBRARY} does not link.\n"
        "  the installed library is incomplete or was built against other\n"
        "  library versions; reconfigure with -DGRZ_DEPS=vendored to build\n"
        "  MuPDF from extern/mupdf instead")
    else()
      message(WARNING
        "${MuPDF_LIBRARY} does not link (undefined symbols); using the "
        "vendored MuPDF instead. Install a matching MuPDF or pass "
        "-DGRZ_DEPS=system to make this an error.")
      # Drop the system result so the vendored search below is not skipped by
      # a cache hit on a library that does not link.
      unset(MuPDF_INCLUDE_DIR CACHE)
      unset(MuPDF_LIBRARY CACHE)
      unset(MuPDF_THIRD_LIBRARY CACHE)
    endif()
  endif()
endif()

if(GRZ_MUPDF_SOURCE STREQUAL "")
  # Vendored static archives; the two-step Makefile build is documented in
  # scripts/build-mupdf-linux.sh and needs the network on the first run.
  if(GRZ_DEPS STREQUAL "system")
    message(FATAL_ERROR
      "GRZ_DEPS=system, but no MuPDF was found.\n"
      "  install the MuPDF development package (libmupdf-dev), or configure\n"
      "  with -DGRZ_DEPS=vendored")
  endif()
  if(NOT EXISTS "${MUPDF_BUILD_DIR}/libmupdf.a")
    if(WIN32)
      set(_mupdf_script "scripts/build-mupdf-mingw.sh")
    else()
      set(_mupdf_script "scripts/build-mupdf-linux.sh")
    endif()
    message(FATAL_ERROR
      "MuPDF is not built yet: ${MUPDF_BUILD_DIR}/libmupdf.a is missing.\n"
      "  run: ${_mupdf_script}\n"
      "  or scripts/build-win32.sh --deps / scripts/build-linux.sh --deps\n"
      "  (or install the MuPDF development package and use -DGRZ_DEPS=system)")
  endif()
  # Preset the module's cache entries: the archives live next to the build
  # tree's OUT directory, which no PATH_SUFFIX guess would find.
  set(MuPDF_INCLUDE_DIR "${MUPDF_SRC}/include" CACHE PATH
      "MuPDF include directory")
  set(MuPDF_LIBRARY "${MUPDF_BUILD_DIR}/libmupdf.a" CACHE FILEPATH
      "MuPDF library")
  set(MuPDF_THIRD_LIBRARY "${MUPDF_BUILD_DIR}/libmupdf-third.a" CACHE FILEPATH
      "MuPDF third-party archive")
  find_package(MuPDF REQUIRED)
  # The system probe may already have created the imported target.
  if(TARGET MuPDF::MuPDF)
    set_target_properties(MuPDF::MuPDF PROPERTIES
      IMPORTED_LOCATION "${MuPDF_LIBRARY}"
      INTERFACE_INCLUDE_DIRECTORIES "${MuPDF_INCLUDE_DIR}"
      INTERFACE_LINK_LIBRARIES "${MuPDF_LIBRARIES}")
  endif()
  set(GRZ_MUPDF_SOURCE "vendored")
  message(STATUS "MuPDF ${MuPDF_VERSION}: vendored ${MuPDF_LIBRARY}")
endif()

# ---- FOX --------------------------------------------------------------------
# One FOX library per platform: FOX_PLATFORM is compile time, and a Wayland
# client cannot talk to Xwayland, so a single library cannot serve both
# session types.
if(NOT GRZ_DEPS STREQUAL "vendored")
  find_package(PkgConfig QUIET)
  if(PkgConfig_FOUND)
    pkg_check_modules(FOX QUIET IMPORTED_TARGET fox-2.0)
  endif()
endif()

if(TARGET PkgConfig::FOX)
  list(LENGTH GRZ_PLATFORMS _platform_count)
  if(_platform_count GREATER 1)
    message(FATAL_ERROR
      "a system FOX 2 serves exactly one platform (it is built with a single\n"
      "  FOX_PLATFORM), but GRZ_PLATFORMS=${GRZ_PLATFORMS} asks for "
      "${_platform_count}.\n"
      "  configure one platform, or -DGRZ_DEPS=vendored to build both from\n"
      "  extern/fox-toolkit-phase2")
  endif()
  set(GRZ_FOX_SOURCE "system")
  message(STATUS "FOX ${FOX_VERSION}: system (${FOX_LIBRARIES})")
else()
  if(GRZ_DEPS STREQUAL "system")
    message(FATAL_ERROR
      "GRZ_DEPS=system, but no FOX 2 was found (pkg-config fox-2.0).\n"
      "  FOX 2 is packaged by no distribution yet; use -DGRZ_DEPS=auto or\n"
      "  -DGRZ_DEPS=vendored and build it with scripts/build-fox2.sh")
  endif()
  set(GRZ_FOX_SOURCE "vendored")
  set(FOX_INCLUDE_DIR "${FOX_REPO}/fox2/include")
  foreach(platform IN LISTS GRZ_PLATFORMS)
    set(fox_build "${FOX_BUILD_ROOT}/build-fox2-${platform}")
    if(platform STREQUAL "win32")
      # The DLL lives in bin/, its import library in lib/.
      set(fox_library "${fox_build}/lib/libFOX-2.0.dll.a")
      set(fox_runtime_dll "${fox_build}/bin/libFOX-2.0.dll")
    else()
      set(fox_library "${fox_build}/lib/libFOX-2.0.so")
    endif()
    if(NOT EXISTS "${fox_library}")
      message(FATAL_ERROR
        "FOX is not built for ${platform}: ${fox_library} is missing.\n"
        "  run: scripts/build-fox2.sh --platform ${platform}\n"
        "  or configure with -DGRZ_DEPS=system against a packaged FOX 2")
    endif()
    # A tree configured for the other platform would silently produce the
    # wrong library.
    if(EXISTS "${fox_build}/CMakeCache.txt")
      file(STRINGS "${fox_build}/CMakeCache.txt" _fox_platform_line
           REGEX "^FOX_PLATFORM:.*=")
      if(NOT _fox_platform_line MATCHES "=${platform}$")
        message(FATAL_ERROR
          "${fox_build} was configured for a different platform:\n"
          "  ${_fox_platform_line}\n"
          "  expected FOX_PLATFORM=${platform}")
      endif()
    endif()
    set(FOX_BUILD_DIR_${platform} "${fox_build}")
    set(FOX_LIBRARY_${platform} "${fox_library}")
    set(FOX_RUNTIME_DLL_${platform} "${fox_runtime_dll}")
    set(FOX_GENERATED_INCLUDE_DIR_${platform} "${fox_build}/include")
    message(STATUS "FOX ${platform}: vendored ${fox_library}")
  endforeach()
endif()

# ---- version header ---------------------------------------------------------
# The about box names the exact build, so the header carries the commit and its
# date. It is checked on every build: a commit changes neither VERSION.txt nor
# the script, so a timestamp-based dependency would keep a stale "-dirty" id
# forever. gen-version.sh rewrites the file only when the content differs, so
# this costs a git call and no recompilation.
set(GRZ_VERSION_HEADER "${CMAKE_BINARY_DIR}/version.h")
if(EXISTS "${CMAKE_BINARY_DIR}/CMakeCache.txt")
  # exists already for the sources below
else()
  execute_process(
    COMMAND "${CMAKE_CURRENT_SOURCE_DIR}/scripts/gen-version.sh"
            "${GRZ_VERSION_HEADER}"
    OUTPUT_QUIET)
endif()
add_custom_target(grz_version_header
  COMMAND "${CMAKE_CURRENT_SOURCE_DIR}/scripts/gen-version.sh"
          "${GRZ_VERSION_HEADER}"
  BYPRODUCTS "${GRZ_VERSION_HEADER}"
  COMMENT "Checking version.h"
  VERBATIM)

# ---- sources ----------------------------------------------------------------
# pdfengine/pdfrip/diag/paths: no FOX types, shared with the console driver.
set(GRZ_CONSOLE_SOURCES
    src/pdfengine.cpp
    src/pdfrip.cpp
    src/diag.cpp
    src/paths.cpp)
set(GRZ_GUI_SOURCES
    src/main.cpp
    src/mainwindow.cpp
    src/pdfengine.cpp
    src/diag.cpp
    src/paths.cpp
    src/appicon.cpp
    src/desktopicon.cpp)

set(GRZ_WARNING_FLAGS "")
if(GRZ_WARNINGS)
  set(GRZ_WARNING_FLAGS -Wall -Wextra)
endif()
set(GRZ_STRIP_FLAG "")
if(GRZ_STRIP AND CMAKE_BUILD_TYPE STREQUAL "Release")
  set(GRZ_STRIP_FLAG -s)
endif()

# ---- console driver ---------------------------------------------------------
add_executable(pdfrip ${GRZ_CONSOLE_SOURCES})
target_include_directories(pdfrip PRIVATE src)
if(WIN32)
  # MinGW defines _WIN32 in C++, but not WIN32 - and this code base (like FOX
  # itself) tests WIN32. scripts/build-win32.sh passed -D WIN32 for the same
  # reason.
  target_compile_definitions(pdfrip PRIVATE WIN32)
endif()
target_link_libraries(pdfrip PRIVATE MuPDF::MuPDF m)
target_compile_options(pdfrip PRIVATE ${GRZ_WARNING_FLAGS})
target_link_options(pdfrip PRIVATE -Wl,--gc-sections ${GRZ_STRIP_FLAG})

# ---- GUI, one binary per platform -------------------------------------------
# The two binaries have the same name on purpose: each sits in its own
# directory, so $ORIGIN resolves the FOX library next to it.
foreach(platform IN LISTS GRZ_PLATFORMS)
  set(target "grazraetsel_${platform}")
  add_executable(${target} ${GRZ_GUI_SOURCES})
  add_dependencies(${target} grz_version_header)
  # Both binaries are called grazraetsel, so they need separate output dirs.
  set_target_properties(${target} PROPERTIES
    OUTPUT_NAME grazraetsel
    RUNTIME_OUTPUT_DIRECTORY "${CMAKE_BINARY_DIR}/${platform}")
  target_include_directories(${target} PRIVATE "${CMAKE_BINARY_DIR}" src)
  if(FOX_LINK_TARGET)
    target_link_libraries(${target} PRIVATE ${FOX_LINK_TARGET})
  else()
    target_include_directories(${target} PRIVATE
      "${FOX_INCLUDE_DIR}" "${FOX_GENERATED_INCLUDE_DIR_${platform}}")
    # The FOX library carries its platform libraries (wayland-client,
    # xkbcommon, fontconfig, freetype, Xft, X11) as DT_NEEDED entries, so they
    # do not have to be linked here as well.
    target_link_libraries(${target} PRIVATE "${FOX_LIBRARY_${platform}}")
  endif()
  target_link_libraries(${target} PRIVATE MuPDF::MuPDF m)
  target_compile_options(${target} PRIVATE ${GRZ_WARNING_FLAGS})
  target_link_options(${target} PRIVATE -Wl,--gc-sections ${GRZ_STRIP_FLAG})
  if(platform STREQUAL "win32")
    # MinGW-w64 with GCC 16 does not declare ::exp10/::exp10f, which fxmath.h
    # calls. FOX's own escape hatches fall back to Math::pow(10.0,x), which is
    # the same value, so the definition is the fix rather than a patch.
    target_compile_definitions(${target} PRIVATE WIN32 NO_EXP10 NO_EXP10F)
    # Explorer icon for the exe and for shortcuts that do not set their own.
    target_sources(${target} PRIVATE resources/grazraetsel.rc)
    # GUI subsystem: no console window. The FOX import library does not carry
    # FOX's platform libraries, so they are linked here (the same list
    # scripts/build-win32.sh used), plus ole32/uuid for the shortcut writer.
    target_link_options(${target} PRIVATE -mwindows)
    target_link_libraries(${target} PRIVATE
      comctl32 wsock32 winspool mpr gdi32 imm32 msimg32 gdiplus
      shell32 user32 ole32 uuid)
  endif()
  # $ORIGIN only: the library is installed next to the binary, so a DESTDIR
  # staging tree, a --prefix install and a packager's layout all resolve.
  set_target_properties(${target} PROPERTIES
    INSTALL_RPATH "$ORIGIN"
    BUILD_WITH_INSTALL_RPATH FALSE
    INSTALL_RPATH_USE_LINK_PATH FALSE)
endforeach()

set_target_properties(pdfrip PROPERTIES
  BUILD_WITH_INSTALL_RPATH FALSE
  INSTALL_RPATH_USE_LINK_PATH FALSE)

# ---- install ----------------------------------------------------------------
if(WIN32)
  # The zip is a portable directory: everything flat, no paths to resolve. The
  # desktop shortcut writer points at files next to the exe, which is why the
  # icon is installed there as well.
  foreach(platform IN LISTS GRZ_PLATFORMS)
    install(TARGETS "grazraetsel_${platform}" RUNTIME DESTINATION ".")
    # libFOX-2.0.dll and anything FOX linked against it (codec DLLs, if the
    # MinGW sysroot has them) - globbed rather than listed, so a build with
    # zlib/libjpeg does not silently ship an exe that cannot start.
    file(GLOB _fox_dlls CONFIGURE_DEPENDS
         "${FOX_BUILD_DIR_${platform}}/bin/*.dll")
    install(FILES ${_fox_dlls} DESTINATION ".")
  endforeach()
  install(TARGETS pdfrip RUNTIME DESTINATION ".")

  # The MinGW runtime DLLs the binaries import are *not* listed here: which of
  # them a build needs depends on how the distribution's MinGW links (Arch
  # links libstdc++ dynamically, Fedora statically), so scripts/build-win32.sh
  # derives the set from the built binaries after the install and copies what
  # is missing. A hardcoded list is wrong on one of the two.
  install(FILES resources/icons/Uhrturm_Graz.ico DESTINATION ".")
  install(FILES README.md LICENCE.txt NOTICE.md VERSION.txt DESTINATION ".")
else()
  # The launcher in bin/ picks the variant; the variants live in
  # <libdir>/grazraetsel/<platform>/, each in its own directory together with the
  # FOX library it links to. libdir rather than libexec because Arch treats
  # /usr/libexec as a non-standard path and its namcap rejects ELF files there,
  # while Debian, Fedora and Arch all accept private libraries under
  # /usr/lib/<package>.
  install(TARGETS pdfrip RUNTIME DESTINATION "${CMAKE_INSTALL_BINDIR}")
  foreach(platform IN LISTS GRZ_PLATFORMS)
    install(TARGETS "grazraetsel_${platform}"
            RUNTIME DESTINATION
              "${CMAKE_INSTALL_LIBDIR}/grazraetsel/${platform}")
  endforeach()

  # FOX is packaged by no distribution, so it is shipped beside the binary.
  # install(DIRECTORY) keeps the symlink chain (.so.N -> .so.N.M.K) as symlinks
  # and PATTERN "*.so.*" leaves the unversioned development symlink behind; the
  # three EXCLUDE patterns are FOX's build-tree scratch directories, which
  # FILES_MATCHING alone would still create as empty directories.
  if(NOT FOX_LINK_TARGET)
    foreach(platform IN LISTS GRZ_PLATFORMS)
      # FILE_PERMISSIONS has to come before the PATTERNs: FOX builds the
      # library 0755, and a shared object is data (lintian's
      # shared-library-is-executable is right about it).
      install(DIRECTORY "${FOX_BUILD_DIR_${platform}}/lib/"
              DESTINATION
                "${CMAKE_INSTALL_LIBDIR}/grazraetsel/${platform}"
              FILE_PERMISSIONS OWNER_READ OWNER_WRITE GROUP_READ WORLD_READ
              FILES_MATCHING PATTERN "libFOX-2.0.so.*"
              PATTERN "CMakeFiles" EXCLUDE
              PATTERN "generated" EXCLUDE
              PATTERN "protocols" EXCLUDE)
    endforeach()
  endif()

  # The launcher is generated because it needs the relative path to the variant
  # directories, so that an installed tree stays relocatable.
  file(RELATIVE_PATH GRZ_VARIANTDIR_REL
       "/${CMAKE_INSTALL_BINDIR}" "/${CMAKE_INSTALL_LIBDIR}/grazraetsel")
  set(GRZ_VARIANTDIR "${CMAKE_INSTALL_LIBDIR}/grazraetsel")
  configure_file(packaging/grazraetsel.sh.in
                 "${CMAKE_BINARY_DIR}/grazraetsel" @ONLY)
  # configure_file writes a plain file; the build tree copy is meant to be
  # runnable too (install(PROGRAMS) fixes it up for the install tree).
  file(CHMOD "${CMAKE_BINARY_DIR}/grazraetsel"
       PERMISSIONS OWNER_READ OWNER_WRITE OWNER_EXECUTE
                   GROUP_READ GROUP_EXECUTE WORLD_READ WORLD_EXECUTE)
  install(PROGRAMS "${CMAKE_BINARY_DIR}/grazraetsel"
          DESTINATION "${CMAKE_INSTALL_BINDIR}")

  install(FILES packaging/grazraetsel.desktop
          DESTINATION "${CMAKE_INSTALL_DATADIR}/applications")
  # The whole hicolor tree, so a menu that asks for a 16, 22, 32 or 48 px icon
  # gets one instead of a 256 px image scaled down by the toolkit.
  install(DIRECTORY resources/icons/hicolor/
          DESTINATION "${CMAKE_INSTALL_DATADIR}/icons/hicolor")
  install(FILES README.md LICENCE.txt NOTICE.md VERSION.txt
          DESTINATION "${CMAKE_INSTALL_DOCDIR}")
endif()
