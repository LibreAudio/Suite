# Libre Audio Suite
# Copyright (C) 2026 Filipe Coelho <falktx@falktx.com>
# SPDX-License-Identifier: GPL-3.0-or-later

dpf_add_executable(la-ui-test-number-box
  NO_SHARED_RESOURCES
  USE_FILE_BROWSER
)

# target_compile_definitions(la-ui-test-number-box
#   PRIVATE
#     LIBREAUDIO_SRC_DIR="${CMAKE_CURRENT_SOURCE_DIR}"
# )

target_include_directories(la-ui-test-number-box
  PUBLIC
    .
    ..
    ../../deps
    ../ui
    ${CMAKE_BINARY_DIR}/src
)

target_link_libraries(la-ui-test-number-box
  PUBLIC
    las-resources
)

target_sources(la-ui-test-number-box
  PUBLIC
    number-box.cpp
    # ${CMAKE_BINARY_DIR}/src/las-resources.h
)
