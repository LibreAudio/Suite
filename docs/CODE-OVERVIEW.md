# CODE OVERVIEW

This document describes how the LibreAudio Studio project source code is structured,
so developers and interested third-parties can have an easier time contributing code and resources.

On the root folder the following directories can be seen;

 * [deps](#deps)
 * [docs](#docs)
 * [resources](#resources)
 * [src](#src)
 * [utils](#utils)

Going through one by one in alphebetical order we have...

## deps

3rd-party libraries and their build setup.

No LibreAudio-specific code here, it is either:
 - dependencies locally hosted on this repo (but not specific to LibreAudio) in case of single files
 - external dependencies via git submodules
 - build related files

## docs

Here you find several files (like this one you are reading now) describing the LibreAudio suite project.  
It is intentionally not using something like GitHub Wiki so that rehosting does not lose any information.  
Also allows for offline hosting and reading.

You can also find an `assets` subfolder, which is used to store images and other assets related to documentation.

## resources

This directory contains images and fonts that get built into LibreAudio Suite plugins.

Our CMake build is setup to glob-scan the contents of this folder and automatically generate:

- `${builddir}/src/las-resources.h`
- `${builddir}/src/las-resources.cpp`

Note that shader files (stored in `src/ui/shaders/`) are also added to the resource files above.

## src

The main code for LibreAudio Suite, where the magic happens.

### src/bot

LLM-generated code meant for DSP side, to be replaced soon.

### src/cmake

TODO move this to utils

### src/custom

Custom UI specific code.

TODO move this to a more appropriate dir.

### src/dpf

TODO move to deps

### src/dpf-widgets

TODO move to deps

### src/dsp-cpp

DSP code in C++ form.

### src/dsp-faust

DSP code in Faust form.

### src/dsp-faust-nobuild

DSP code in Faust form, not meant to be part of the build.

### src/template

Template files for Faustdoctor.

The files on dsp-faust all pass through these templates and generate C and C++ under `${builddir}/src/`.

### src/ui

Source code for UIs and widgets.

### src/ui/_lab

WIP mini UI toolkit used for all LibreAudio widgets.

Kept in-tree for now but the plan is to move this into DPF-Widgets later on.

### src/ui/bot

LLM-generated code meant for UI side, to be replaced soon.

### src/ui/containers

UI containers, as in, widgets that are only meant to contain other widgets and do no user interaction themselves.

### src/ui/pages

UI pages, one of:

- about
- easy
- expert
- presets
- settings

Only easy and expert pages actually exist for now.

### src/ui/reference

Generic UI widgets that have event handling but need a "reference" (definitions of size, colors, etc).

These are intermediary widgets sitting between the "_lab" toolkit and the final Suite widgets.

TODO move more widget code in here.

### src/ui/shaders

GLSL shaders that get added to the plugin resources, not compiled at build-time but at run-time by the GPU.

Some files are partially LLM generated, and thus meant to be replaced soon.

### src/ui/widgets

Final widgets used in the plugins.

These widgets do not use a "reference" and thus cannot be customized.

## utils

Extra code for utilities not used for building the project.

Stuff like packaging or any file-generator helpers that are not needed for regular development.
