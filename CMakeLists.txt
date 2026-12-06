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
#   The Windows build still uses scripts/build-win32.sh.                        #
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

set(GRZ_PLATFORM "wayland" CACHE STRING "FOX windowing platform to build")
set_property(CACHE GRZ_PLATFORM PROPERTY STRINGS wayland x11)
if(NOT GRZ_PLATFORM MATCHES "^(wayland|x11)$")
  message(FATAL_ERROR "GRZ_PLATFORM must be wayland or x11 (got '${GRZ_PLATFORM}')")
endif()

option(GRZ_STRIP "Strip shipped binaries and the FOX library" ON)
option(GRZ_WARNINGS "Build with -Wall -Wextra" ON)

list(APPEND CMAKE_MODULE_PATH "${CMAKE_CURRENT_SOURCE_DIR}/cmake")

# ---- development dependencies (never downloaded here) ----------------------
set(FOX_REPO "${CMAKE_CURRENT_SOURCE_DIR}/extern/fox-toolkit-phase2")
set(FOX_BUILD_DIR
    "${FOX_REPO}/tmp/build-fox2-${GRZ_PLATFORM}" CACHE PATH
    "FOX build tree to link against (GRZ_DEPS=vendored)")
set(MUPDF_SRC "${CMAKE_CURRENT_SOURCE_DIR}/extern/mupdf" CACHE PATH
    "MuPDF source tree (GRZ_DEPS=vendored)")
set(MUPDF_BUILD_DIR
    "${MUPDF_SRC}/build/linux" CACHE PATH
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
      # The link test is cached; drop it and the system result so a later run
      # against a repaired package can succeed with -UGRZ_MUPDF_LINKS.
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
    message(FATAL_ERROR
      "MuPDF is not built yet: ${MUPDF_BUILD_DIR}/libmupdf.a is missing.\n"
      "  run: scripts/build-mupdf-linux.sh\n"
      "  or install the MuPDF development package and reconfigure with\n"
      "  -DGRZ_DEPS=system")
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
if(NOT GRZ_DEPS STREQUAL "vendored")
  find_package(PkgConfig QUIET)
  if(PkgConfig_FOUND)
    pkg_check_modules(FOX QUIET IMPORTED_TARGET fox-2.0)
  endif()
endif()

if(TARGET PkgConfig::FOX)
  set(FOX_LINK_TARGET PkgConfig::FOX)
  set(GRZ_FOX_SOURCE "system")
  message(STATUS "FOX ${FOX_VERSION}: system (${FOX_LIBRARIES})")
else()
  if(GRZ_DEPS STREQUAL "system")
    message(FATAL_ERROR
      "GRZ_DEPS=system, but no FOX 2 was found (pkg-config fox-2.0).\n"
      "  FOX 2 is packaged by no distribution yet; use -DGRZ_DEPS=auto or\n"
      "  -DGRZ_DEPS=vendored and build it from extern/fox-toolkit-phase2")
  endif()
  set(FOX_INCLUDE_DIR "${FOX_REPO}/fox2/include")
  set(FOX_GENERATED_INCLUDE_DIR "${FOX_BUILD_DIR}/include")
  set(FOX_LIBRARY "${FOX_BUILD_DIR}/lib/libFOX-2.0.so")
  if(NOT EXISTS "${FOX_LIBRARY}")
    message(FATAL_ERROR
      "FOX is not built for ${GRZ_PLATFORM}:\n"
      "  ${FOX_LIBRARY} is missing\n"
      "  run: ${FOX_REPO}/scripts/build-fox2-${GRZ_PLATFORM}.sh --release\n"
      "  (or configure with -DGRZ_DEPS=system against a packaged FOX 2)")
  endif()
  set(GRZ_FOX_SOURCE "vendored")
  if(NOT GRZ_PLATFORM STREQUAL "wayland" AND NOT GRZ_PLATFORM STREQUAL "x11")
    message(FATAL_ERROR "unsupported platform '${GRZ_PLATFORM}'")
  endif()
  if(EXISTS "${FOX_BUILD_DIR}/CMakeCache.txt")
    file(STRINGS "${FOX_BUILD_DIR}/CMakeCache.txt" _fox_platform_line
         REGEX "^FOX_PLATFORM:.*=")
    if(NOT _fox_platform_line MATCHES "=${GRZ_PLATFORM}$")
      message(FATAL_ERROR
        "${FOX_BUILD_DIR} was configured for a different platform:\n"
        "  ${_fox_platform_line}\n"
        "  expected FOX_PLATFORM=${GRZ_PLATFORM}")
    endif()
  endif()
  message(STATUS "FOX: vendored ${FOX_LIBRARY}")
endif()
if(NOT GRZ_FOX_SOURCE)
  message(FATAL_ERROR "internal: no FOX source selected")
endif()

# ---- version header ---------------------------------------------------------
set(GRZ_VERSION_HEADER "${CMAKE_BINARY_DIR}/version.h")
add_custom_command(
  OUTPUT "${GRZ_VERSION_HEADER}"
  COMMAND "${CMAKE_CURRENT_SOURCE_DIR}/scripts/gen-version.sh"
          "${GRZ_VERSION_HEADER}"
  DEPENDS "${CMAKE_CURRENT_SOURCE_DIR}/VERSION.txt"
          "${CMAKE_CURRENT_SOURCE_DIR}/scripts/gen-version.sh"
  COMMENT "Generating version.h"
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
target_link_libraries(pdfrip PRIVATE MuPDF::MuPDF m)
target_compile_options(pdfrip PRIVATE ${GRZ_WARNING_FLAGS})
target_link_options(pdfrip PRIVATE -Wl,--gc-sections ${GRZ_STRIP_FLAG})

# ---- GUI --------------------------------------------------------------------
add_executable(grazraetsel ${GRZ_GUI_SOURCES} "${GRZ_VERSION_HEADER}")
target_include_directories(grazraetsel PRIVATE
                           "${CMAKE_BINARY_DIR}" src)
if(FOX_LINK_TARGET)
  target_link_libraries(grazraetsel PRIVATE ${FOX_LINK_TARGET})
else()
  target_include_directories(grazraetsel PRIVATE
                             "${FOX_INCLUDE_DIR}" "${FOX_GENERATED_INCLUDE_DIR}")
  target_link_libraries(grazraetsel PRIVATE "${FOX_LIBRARY}")
endif()
# The FOX library already carries its platform libraries (wayland-client,
# xkbcommon, fontconfig, freetype, GL) as DT_NEEDED entries, so linking them
# here again - as scripts/build-linux-wayland.sh does for the static case - is
# not needed for a shared FOX.
target_link_libraries(grazraetsel PRIVATE MuPDF::MuPDF m)
target_compile_options(grazraetsel PRIVATE ${GRZ_WARNING_FLAGS})
target_link_options(grazraetsel PRIVATE -Wl,--gc-sections ${GRZ_STRIP_FLAG})

# ---- rpath ------------------------------------------------------------------
# $ORIGIN-relative, so a DESTDIR staging tree, a --prefix install and the
# packager's final layout all resolve without hard-coded paths.
if(FOX_LINK_TARGET)
  set_target_properties(grazraetsel PROPERTIES
    INSTALL_RPATH "$ORIGIN/../${CMAKE_INSTALL_LIBDIR}")
else()
  set_target_properties(grazraetsel PROPERTIES
    INSTALL_RPATH "$ORIGIN/../${CMAKE_INSTALL_LIBDIR}/grazraetsel")
endif()
set_target_properties(grazraetsel pdfrip PROPERTIES
  BUILD_WITH_INSTALL_RPATH FALSE
  INSTALL_RPATH_USE_LINK_PATH FALSE)

# ---- install ----------------------------------------------------------------
install(TARGETS grazraetsel pdfrip RUNTIME DESTINATION "${CMAKE_INSTALL_BINDIR}")

# The FOX library is not packaged by any distribution and there is no
# libFOX-2.0 in the soname space, so it is shipped in a private directory.
# install(DIRECTORY) keeps the symlink chain (.so.N -> .so.N.M.K) as symlinks
# and PATTERN "*.so.*" leaves the unversioned development symlink behind; the
# three EXCLUDE patterns are FOX's build-tree scratch directories, which
# FILES_MATCHING alone would still create as empty directories.
if(NOT FOX_LINK_TARGET)
  install(DIRECTORY "${FOX_BUILD_DIR}/lib/"
          DESTINATION "${CMAKE_INSTALL_LIBDIR}/grazraetsel"
          FILES_MATCHING PATTERN "libFOX-2.0.so.*"
          PATTERN "CMakeFiles" EXCLUDE
          PATTERN "generated" EXCLUDE
          PATTERN "protocols" EXCLUDE)
endif()

install(FILES packaging/grazraetsel.desktop
        DESTINATION "${CMAKE_INSTALL_DATADIR}/applications")
# The whole hicolor tree, so a menu that asks for a 16, 22, 32 or 48 px icon
# gets one instead of a 256 px image scaled down by the toolkit.
install(DIRECTORY resources/icons/hicolor/
        DESTINATION "${CMAKE_INSTALL_DATADIR}/icons/hicolor")
install(FILES README.md LICENCE.txt NOTICE.md VERSION.txt
        DESTINATION "${CMAKE_INSTALL_DOCDIR}")
