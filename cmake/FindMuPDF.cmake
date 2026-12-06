# FindMuPDF.cmake - locate the MuPDF PDF library.
#
# MuPDF ships no CMake package config, so this module asks pkg-config first
# (Arch, Fedora and the Debian/Ubuntu libmupdf-dev packages ship a mupdf.pc)
# and falls back to a plain header/library search for the static archives that
# scripts/build-mupdf-linux.sh produces.
#
# Result variables:
#   MuPDF_FOUND          TRUE when headers and library were found
#   MuPDF_VERSION        version string from pkg-config or mupdf/fitz/version.h
#   MuPDF_INCLUDE_DIRS   include directories
#   MuPDF_LIBRARIES      libraries to link against
#
# Imported target:
#   MuPDF::MuPDF         what targets should link against
#
# Preset MuPDF_ROOT to the directory that holds include/ and lib/ to skip the
# search entirely (the vendored build does exactly that).

include(FindPackageHandleStandardArgs)

find_package(PkgConfig QUIET)
if(PkgConfig_FOUND)
  pkg_check_modules(PC_MUPDF QUIET mupdf)
endif()

set(_mupdf_path_hints "")
if(MuPDF_ROOT)
  list(APPEND _mupdf_path_hints "${MuPDF_ROOT}")
endif()
if(PC_MUPDF_FOUND)
  list(APPEND _mupdf_path_hints
       ${PC_MUPDF_INCLUDE_DIRS} ${PC_MUPDF_LIBRARY_DIRS})
endif()

find_path(MuPDF_INCLUDE_DIR
  NAMES mupdf/fitz.h
  HINTS ${_mupdf_path_hints}
  PATH_SUFFIXES include
  DOC "MuPDF include directory")

find_library(MuPDF_LIBRARY
  NAMES mupdf
  HINTS ${_mupdf_path_hints}
  DOC "MuPDF library")

# The third-party archive is only produced by MuPDF's own Makefile build; the
# system package folds the same code into libmupdf itself.
find_library(MuPDF_THIRD_LIBRARY
  NAMES mupdf-third
  HINTS ${_mupdf_path_hints}
  DOC "MuPDF third-party archive (vendored builds only)")

set(MuPDF_VERSION "unknown")
if(PC_MUPDF_VERSION)
  set(MuPDF_VERSION "${PC_MUPDF_VERSION}")
elseif(MuPDF_INCLUDE_DIR AND EXISTS
       "${MuPDF_INCLUDE_DIR}/mupdf/fitz/version.h")
  file(STRINGS "${MuPDF_INCLUDE_DIR}/mupdf/fitz/version.h" _fz_version
       REGEX "^#define[ \t]+FZ_VERSION[ \t]+\"")
  string(REGEX REPLACE "^#define[ \t]+FZ_VERSION[ \t]+\"([^\"]*)\".*$" "\\1"
         MuPDF_VERSION "${_fz_version}")
endif()

find_package_handle_standard_args(MuPDF
  REQUIRED_VARS MuPDF_LIBRARY MuPDF_INCLUDE_DIR
  VERSION_VAR MuPDF_VERSION)

if(MuPDF_FOUND)
  set(MuPDF_INCLUDE_DIRS "${MuPDF_INCLUDE_DIR}")
  set(MuPDF_LIBRARIES "${MuPDF_LIBRARY}")
  if(MuPDF_THIRD_LIBRARY)
    list(APPEND MuPDF_LIBRARIES "${MuPDF_THIRD_LIBRARY}")
  endif()

  if(NOT TARGET MuPDF::MuPDF)
    add_library(MuPDF::MuPDF UNKNOWN IMPORTED)
    set_target_properties(MuPDF::MuPDF PROPERTIES
      IMPORTED_LOCATION "${MuPDF_LIBRARY}"
      INTERFACE_INCLUDE_DIRECTORIES "${MuPDF_INCLUDE_DIR}"
      INTERFACE_LINK_LIBRARIES "${MuPDF_LIBRARIES}")
  endif()
endif()

mark_as_advanced(MuPDF_INCLUDE_DIR MuPDF_LIBRARY MuPDF_THIRD_LIBRARY)
