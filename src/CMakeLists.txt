# Libre Audio Suite
# Copyright (C) 2026 Filipe Coelho <falktx@falktx.com>
# SPDX-License-Identifier: GPL-3.0-or-later

if(${LIBREAUDIO_PLUGINS_ANAGRAM})
  set(DSP_FILE_PREFIX "anagram/")
elseif(${LIBREAUDIO_PLUGINS_STRATUS})
  set(DSP_FILE_PREFIX "stratus/")
else()
  set(DSP_FILE_PREFIX "")
endif()

# ---------------------------------------------------------------------------------------------------------------------
# function to generate $TARGET-dsp.{c,h}pp and $TARGET-parameters.{c,h}pp
# used for common code and DPF plugins

function(las_generate_faust_cpp TARGET)
  string(REPLACE "/" "_" OUTPUT ${TARGET})
  string(REPLACE "-" "_" CLASS ${OUTPUT})

  add_custom_command(
    OUTPUT
      ${CMAKE_CURRENT_BINARY_DIR}/${OUTPUT}-dsp.cpp
    COMMAND
      ${FAUSTDR}
      -a ${CMAKE_SOURCE_DIR}/src/templates/dsp.cpp.in
      -c ${TARGET}
      -o ${CMAKE_CURRENT_BINARY_DIR}/${OUTPUT}-dsp.cpp
      -Did=${OUTPUT}
      ${VEC_ARGS}
      -X--in-place
      -X--class-name -X${CLASS}
      -X--super-class-name -XFaustDSP
      ${CMAKE_SOURCE_DIR}/src/dsp-faust/${DSP_FILE_PREFIX}${TARGET}.dsp
    DEPENDS
      dsp-faust/${DSP_FILE_PREFIX}${TARGET}.dsp
      templates/dsp.cpp.in
    VERBATIM
  )

  add_custom_command(
    OUTPUT
      ${CMAKE_CURRENT_BINARY_DIR}/${OUTPUT}-dsp.hpp
    COMMAND
      ${FAUSTDR}
      -a ${CMAKE_SOURCE_DIR}/src/templates/dsp.hpp.in
      -c ${TARGET}
      -o ${CMAKE_CURRENT_BINARY_DIR}/${OUTPUT}-dsp.hpp
      -Did=${OUTPUT}
      ${CMAKE_SOURCE_DIR}/src/dsp-faust/${DSP_FILE_PREFIX}${TARGET}.dsp
    DEPENDS
      dsp-faust/${DSP_FILE_PREFIX}${TARGET}.dsp
      templates/dsp.hpp.in
    VERBATIM
  )

  add_custom_command(
    OUTPUT
      ${CMAKE_CURRENT_BINARY_DIR}/${OUTPUT}-parameters.hpp
    COMMAND
      ${FAUSTDR}
      -a ${CMAKE_SOURCE_DIR}/src/templates/parameters.hpp.in
      -c ${TARGET}
      -o ${CMAKE_CURRENT_BINARY_DIR}/${OUTPUT}-parameters.hpp
      -Did=${OUTPUT}
      ${CMAKE_SOURCE_DIR}/src/dsp-faust/${DSP_FILE_PREFIX}${TARGET}.dsp
    DEPENDS
      dsp-faust/${DSP_FILE_PREFIX}${TARGET}.dsp
      templates/parameters.hpp.in
    VERBATIM
  )
endfunction()

# ---------------------------------------------------------------------------------------------------------------------
# function to generate $TARGET/config.h
# used for DPF plugins

function(las_generate_faust_plugin TARGET)
  add_custom_command(
    OUTPUT
      ${CMAKE_CURRENT_BINARY_DIR}/${TARGET}
    COMMAND
      ${CMAKE_COMMAND}
      -E
      make_directory
      ${CMAKE_CURRENT_BINARY_DIR}/${TARGET}
    VERBATIM
  )
  add_custom_command(
    OUTPUT
      ${CMAKE_CURRENT_BINARY_DIR}/${TARGET}/config.h
    COMMAND
      ${FAUSTDR}
      -a ${CMAKE_SOURCE_DIR}/src/templates/config.h.in
      -c ${TARGET}
      -l c
      -o ${CMAKE_CURRENT_BINARY_DIR}/${TARGET}/config.h
      -Did=${TARGET}
      ${CMAKE_SOURCE_DIR}/src/dsp-faust/${DSP_FILE_PREFIX}${TARGET}.dsp
    DEPENDS
      ${CMAKE_CURRENT_BINARY_DIR}/${TARGET}
      dsp-faust/${DSP_FILE_PREFIX}${TARGET}.dsp
      templates/config.h.in
    VERBATIM
  )
endfunction()

# ---------------------------------------------------------------------------------------------------------------------
# function to generate resources
# used for DPF plugins

function(las_generate_resources)
  file(GLOB
    LIBREAUDIO_RESOURCES
      CONFIGURE_DEPENDS
        ui/shaders/*.frag
        ui/shaders/*.vert
        ../resources/fonts/*.ttf
        ../resources/images/*.png
  )

  string(REPLACE ";" "\\;" LIBREAUDIO_RESOURCES_ESC "${LIBREAUDIO_RESOURCES}")

  add_custom_command(
    OUTPUT
      ${CMAKE_CURRENT_BINARY_DIR}/las-resources.cpp
      ${CMAKE_CURRENT_BINARY_DIR}/las-resources.h
    COMMAND ${CMAKE_COMMAND}
      -D INPUT_FILES=${LIBREAUDIO_RESOURCES_ESC}
      -D OUTPUT_DIR=${CMAKE_CURRENT_BINARY_DIR}
      -D VERSION=${CMAKE_PROJECT_VERSION}
      -P ${CMAKE_SOURCE_DIR}/src/cmake/res2c.cmake
    DEPENDS
      ${LIBREAUDIO_RESOURCES}
      ${CMAKE_SOURCE_DIR}/src/cmake/res2c.cmake
    VERBATIM
  )

  add_library(las-resources STATIC ${CMAKE_CURRENT_BINARY_DIR}/las-resources.cpp)
endfunction()

# ---------------------------------------------------------------------------------------------------------------------
# common definitions between all plugins

if (${LIBREAUDIO_PLUGINS_DESKTOP})
  las_generate_faust_cpp(common/input)
  las_generate_faust_cpp(common/output)
endif()

if (${LIBREAUDIO_OPENGL_UI})
  set(dpf__NO_SHARED_RESOURCES TRUE)
  set(dpf__USE_FILE_BROWSER TRUE)
  set(dpf__USE_WEB_VIEW FALSE)
  dpf__add_dgl_opengl(${dpf__NO_SHARED_RESOURCES} ${dpf__USE_FILE_BROWSER} ${dpf__USE_WEB_VIEW})
  las_generate_resources()
endif()

# ---------------------------------------------------------------------------------------------------------------------
# common las-dsp-common

if (${LIBREAUDIO_PLUGINS_DESKTOP})
  add_library(las-dsp-common STATIC)

  set_target_properties(las-dsp-common
    PROPERTIES
      INTERPROCEDURAL_OPTIMIZATION OFF
      POSITION_INDEPENDENT_CODE ON
  )

  target_include_directories(las-dsp-common
    PRIVATE
      .
      ../deps/DPF/distrho
  )

  target_sources(las-dsp-common
    PRIVATE
      ${CMAKE_CURRENT_BINARY_DIR}/common_input-dsp.cpp
      ${CMAKE_CURRENT_BINARY_DIR}/common_input-dsp.hpp
      ${CMAKE_CURRENT_BINARY_DIR}/common_output-dsp.cpp
      ${CMAKE_CURRENT_BINARY_DIR}/common_output-dsp.hpp
  )
endif()

# ---------------------------------------------------------------------------------------------------------------------
# common las-ui

if (${LIBREAUDIO_OPENGL_UI})
  add_library(las-ui STATIC)

  set_target_properties(las-ui
    PROPERTIES
      INTERPROCEDURAL_OPTIMIZATION OFF
      POSITION_INDEPENDENT_CODE ON
  )

  target_compile_definitions(las-ui
    INTERFACE
      IMGUI_DISABLE_DEBUG_TOOLS
      IMGUI_DISABLE_DEFAULT_SHELL_FUNCTIONS
      IMGUI_DISABLE_DEMO_WINDOWS
  )

  target_include_directories(las-ui
    PUBLIC
      ../deps/DPF-Widgets/opengl
    PRIVATE
      .
      ../deps/DPF/distrho
      ../deps/DPF-Widgets/generic
  )

  target_link_libraries(las-ui
    PUBLIC
      dgl-opengl
  )

  target_sources(las-ui
    PRIVATE
      LibreAudioSnapshots.cpp
      LibreAudioUndoRedo.cpp
      ../deps/DPF-Widgets/opengl/DearImGui.cpp
  )
endif()

# ---------------------------------------------------------------------------------------------------------------------
# function to setup a DPF plugin

function(las_add_plugin LABEL)
  set(TARGET "la-${LABEL}")

  file(READ dsp-faust/${DSP_FILE_PREFIX}${LABEL}.dsp DSP_FILE_CONTENTS)

  set(EXTRA_ARGS)
  if(CMAKE_BUILD_TYPE STREQUAL "Release" OR CMAKE_BUILD_TYPE STREQUAL "MinSizeRel")
  else()
    list(APPEND EXTRA_ARGS RUNTIME_TESTING)
  endif()

  set(EXTRA_DSP_LIBS)
  set(EXTRA_UI_LIBS)

  if("${DSP_FILE_CONTENTS}" MATCHES "\ndeclare graph \"analyzer\";\n")
    list(APPEND EXTRA_DSP_LIBS las-kiss-fft)
  endif()
  if("${DSP_FILE_CONTENTS}" MATCHES "\ndeclare graph \".*\";\n" AND CMAKE_SYSTEM_NAME STREQUAL "Linux")
    list(APPEND EXTRA_DSP_LIBS rt)
    list(APPEND EXTRA_UI_LIBS rt)
  endif()
  if("${LABEL}" STREQUAL "leveler")
    list(APPEND EXTRA_DSP_LIBS las-rnnoise)
  endif()

  set(DSP_CPP_FILE custom/${LABEL}-dsp.cpp)
  if(NOT EXISTS "${CMAKE_CURRENT_SOURCE_DIR}/${DSP_CPP_FILE}")
    set(DSP_CPP_FILE LibreAudioPlugin.cpp)
  endif()

  set(UI_CPP_FILE custom/${LABEL}-ui.cpp)
  if(NOT EXISTS "${CMAKE_CURRENT_SOURCE_DIR}/${UI_CPP_FILE}")
    set(UI_CPP_FILE LibreAudioUI.cpp)
  endif()

  set(EXTRA_COMMON_FILES)
  if (${LIBREAUDIO_PLUGINS_DESKTOP})
    # used for presets, all need to be present before build starts
    list(APPEND EXTRA_COMMON_FILES ${CMAKE_CURRENT_BINARY_DIR}/compressor-parameters.hpp)
    list(APPEND EXTRA_COMMON_FILES ${CMAKE_CURRENT_BINARY_DIR}/deesser-parameters.hpp)
    list(APPEND EXTRA_COMMON_FILES ${CMAKE_CURRENT_BINARY_DIR}/delay-parameters.hpp)
    list(APPEND EXTRA_COMMON_FILES ${CMAKE_CURRENT_BINARY_DIR}/djFilter-parameters.hpp)
    list(APPEND EXTRA_COMMON_FILES ${CMAKE_CURRENT_BINARY_DIR}/glueBus-parameters.hpp)
    list(APPEND EXTRA_COMMON_FILES ${CMAKE_CURRENT_BINARY_DIR}/limiter-parameters.hpp)
    list(APPEND EXTRA_COMMON_FILES ${CMAKE_CURRENT_BINARY_DIR}/mbComp5-parameters.hpp)
    list(APPEND EXTRA_COMMON_FILES ${CMAKE_CURRENT_BINARY_DIR}/reverb-parameters.hpp)
    list(APPEND EXTRA_COMMON_FILES ${CMAKE_CURRENT_BINARY_DIR}/springReverb-parameters.hpp)
    list(APPEND EXTRA_COMMON_FILES ${CMAKE_CURRENT_BINARY_DIR}/vocalDoubler-parameters.hpp)
    # common IO
    list(APPEND EXTRA_COMMON_FILES ${CMAKE_CURRENT_BINARY_DIR}/common_input-parameters.hpp)
    list(APPEND EXTRA_COMMON_FILES ${CMAKE_CURRENT_BINARY_DIR}/common_output-parameters.hpp)
    list(APPEND EXTRA_DSP_LIBS las-dsp-common)
  endif()

  if (${LIBREAUDIO_PLUGINS_DESKTOP} AND ${LIBREAUDIO_OPENGL_UI})
    dpf_add_plugin(${TARGET}
      TARGETS
        au clap lv2 vst3 jack
      FILES_COMMON
        empty.c
        ${CMAKE_CURRENT_BINARY_DIR}/${LABEL}-parameters.hpp
        ${CMAKE_CURRENT_BINARY_DIR}/${LABEL}/config.h
        ${EXTRA_COMMON_FILES}
      FILES_DSP
        ${DSP_CPP_FILE}
        ${CMAKE_CURRENT_BINARY_DIR}/${LABEL}-dsp.cpp
        ${CMAKE_CURRENT_BINARY_DIR}/${LABEL}-dsp.hpp
      FILES_UI
        ${UI_CPP_FILE}
        LibreAudioBaseUI.cpp
        ${CMAKE_CURRENT_BINARY_DIR}/las-resources.h
      NO_SHARED_RESOURCES
      USE_FILE_BROWSER
      ${EXTRA_ARGS}
    )

    target_link_libraries(${TARGET}-dsp
      PRIVATE
        nlohmann_json::nlohmann_json
        ${EXTRA_DSP_LIBS}
    )

    target_link_libraries(${TARGET}-ui
      PRIVATE
        las-resources
        las-ui
        nlohmann_json::nlohmann_json
        ${EXTRA_UI_LIBS}
    )

  elseif (${LIBREAUDIO_PLUGINS_DESKTOP})
    dpf_add_plugin(${TARGET}
      TARGETS
        au clap lv2 vst3 jack
      FILES_COMMON
        empty.c
        ${CMAKE_CURRENT_BINARY_DIR}/${LABEL}-parameters.hpp
        ${CMAKE_CURRENT_BINARY_DIR}/${LABEL}/config.h
        ${EXTRA_COMMON_FILES}
      FILES_DSP
        ${DSP_CPP_FILE}
        ${CMAKE_CURRENT_BINARY_DIR}/${LABEL}-dsp.cpp
        ${CMAKE_CURRENT_BINARY_DIR}/${LABEL}-dsp.hpp
      NO_SHARED_RESOURCES
      USE_FILE_BROWSER
      ${EXTRA_ARGS}
    )

    target_link_libraries(${TARGET}-dsp
      PRIVATE
        nlohmann_json::nlohmann_json
        ${EXTRA_DSP_LIBS}
    )

  else()
    dpf_add_plugin(${TARGET}
      TARGETS
        clap lv2
      FILES_COMMON
        empty.c
        ${CMAKE_CURRENT_BINARY_DIR}/${LABEL}-parameters.hpp
        ${CMAKE_CURRENT_BINARY_DIR}/${LABEL}/config.h
        ${EXTRA_COMMON_FILES}
      FILES_DSP
        ${DSP_CPP_FILE}
        ${CMAKE_CURRENT_BINARY_DIR}/${LABEL}-dsp.cpp
        ${CMAKE_CURRENT_BINARY_DIR}/${LABEL}-dsp.hpp
      ${EXTRA_ARGS}
    )
  endif()

  las_generate_faust_cpp(${LABEL})
  las_generate_faust_plugin(${LABEL})

  set_target_properties(${TARGET}
    PROPERTIES
      INTERPROCEDURAL_OPTIMIZATION OFF
      POSITION_INDEPENDENT_CODE ON
  )

  target_compile_definitions(${TARGET}
    PUBLIC
      JSON_NO_IO
      VERSION_MAJOR=${CMAKE_PROJECT_VERSION_MAJOR}
      VERSION_MINOR=${CMAKE_PROJECT_VERSION_MINOR}
      VERSION_PATCH=${CMAKE_PROJECT_VERSION_PATCH}
      $<$<BOOL:${LIBREAUDIO_BLOCK_SIZE}>:LIBREAUDIO_BLOCK_SIZE=${LIBREAUDIO_BLOCK_SIZE}>
      $<$<BOOL:${LIBREAUDIO_OPENGL_UI}>:LIBREAUDIO_OPENGL_UI>
      $<$<BOOL:${LIBREAUDIO_PLUGINS_ANAGRAM}>:LIBREAUDIO_PLUGINS_ANAGRAM>
      $<$<BOOL:${LIBREAUDIO_PLUGINS_DESKTOP}>:LIBREAUDIO_PLUGINS_DESKTOP>
      $<$<BOOL:${LIBREAUDIO_PLUGINS_STRATUS}>:LIBREAUDIO_PLUGINS_STRATUS>
  )

  target_include_directories(${TARGET}
    PUBLIC
      ${CMAKE_CURRENT_BINARY_DIR}
      ${CMAKE_CURRENT_BINARY_DIR}/${LABEL}
      ../deps
      custom/${LABEL}
      .
  )

  target_link_libraries(${TARGET}-dsp
    PRIVATE
      ${EXTRA_DSP_LIBS}
  )
endfunction()

# ---------------------------------------------------------------------------------------------------------------------
# setup all plugins

if(${LIBREAUDIO_PLUGINS_ANAGRAM} OR ${LIBREAUDIO_PLUGINS_DESKTOP} OR ${LIBREAUDIO_PLUGINS_STRATUS})
  file(GLOB
    LIBREAUDIO_PLUGINS
      CONFIGURE_DEPENDS
        dsp-faust/${DSP_FILE_PREFIX}*.dsp
  )
endif()

foreach(PLUGIN ${LIBREAUDIO_PLUGINS})
  string(REGEX REPLACE "^(.*)/(.*)\.dsp$" "\\2" PLUGIN "${PLUGIN}")
  las_add_plugin(${PLUGIN})
endforeach()

# ---------------------------------------------------------------------------------------------------------------------
