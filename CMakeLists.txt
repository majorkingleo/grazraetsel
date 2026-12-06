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
set(GRZ_DEPS "vendored" CACHE STRING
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
if(GRZ_DEPS STREQUAL "system")
  find_package(MuPDF REQUIRED)
elseif(GRZ_DEPS STREQUAL "auto")
  find_package(MuPDF QUIET)
endif()

if(NOT MuPDF_FOUND)
  # Vendored static archives; the two-step Makefile build is documented in
  # scripts/build-mupdf-linux.sh and needs the network on the first run.
  if(GRZ_DEPS STREQUAL "system")
    message(FATAL_ERROR
      "GRZ_DEPS=system, but no MuPDF was found.\n"
      "  install the MuPDF development package, or configure with "
      "-DGRZ_DEPS=vendored")
  endif()
  if(NOT EXISTS "${MUPDF_BUILD_DIR}/libmupdf.a")
    message(FATAL_ERROR
      "MuPDF is not built yet: ${MUPDF_BUILD_DIR}/libmupdf.a is missing.\n"
      "  run: scripts/build-mupdf-linux.sh\n"
      "  or configure with -DGRZ_DEPS=system")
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
endif()
message(STATUS "MuPDF ${MuPDF_VERSION}: ${MuPDF_LIBRARY}")

# ---- FOX --------------------------------------------------------------------
if(GRZ_DEPS STREQUAL "system")
  find_package(PkgConfig REQUIRED)
  pkg_check_modules(FOX REQUIRED IMPORTED_TARGET fox-2.0)
  set(FOX_LINK_TARGET PkgConfig::FOX)
  message(STATUS "FOX ${FOX_VERSION}: system (${FOX_LIBRARIES})")
else()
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
install(FILES resources/icons/Uhrturm_Graz.png
        DESTINATION "${CMAKE_INSTALL_DATADIR}/icons/hicolor/256x256/apps"
        RENAME grazraetsel.png)
install(FILES README.md LICENCE.txt NOTICE.md VERSION.txt
        DESTINATION "${CMAKE_INSTALL_DOCDIR}")
