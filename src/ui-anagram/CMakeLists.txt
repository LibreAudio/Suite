# Libre Audio Suite
# Copyright (C) 2026 Filipe Coelho <falktx@falktx.com>
# SPDX-License-Identifier: GPL-3.0-or-later

dpf_add_executable(la-anagram-reverb-ui
  NO_SHARED_RESOURCES
  USE_FILE_BROWSER
)

target_compile_definitions(la-anagram-reverb-ui
  PRIVATE
    LIBREAUDIO_SRC_DIR="${CMAKE_CURRENT_SOURCE_DIR}"
)

target_include_directories(la-anagram-reverb-ui
  PUBLIC
    .
    ..
    ../../deps
    ../ui
    ${CMAKE_CURRENT_BINARY_DIR}/..
    ${CMAKE_CURRENT_BINARY_DIR}/../reverb
)

target_link_libraries(la-anagram-reverb-ui
  PUBLIC
    la-reverb-dsp
    las-resources
)

target_sources(la-anagram-reverb-ui
  PUBLIC
    reverb.cpp
    ${CMAKE_BINARY_DIR}/src/reverb-parameters.hpp
    ${CMAKE_BINARY_DIR}/src/reverb/config.h
    # ${CMAKE_BINARY_DIR}/src/las-resources.h
)
