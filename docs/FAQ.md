# Frequently Asked Questions

This document contains a few frequently asked questions (known as "FAQ") regarding the LibreAudio Suite project.

## Why does LibreAudio Suite exist?

TODO: Ask Klaus to write here

## Scaling/High-DPI not working properly, how to fix it?

The Suite uses [DPF](https://github.com/DISTRHO/DPF) as the plugin framework and will try to automatically detect the system scaling and adjust to that.  
On cases where that does not work you can set `DPF_SCALE_FACTOR` environment variable to a value of your choosing in order to force a custom scale factor.

Note that this applies to all DPF-based plugins and not just the Suite.  
This also will not apply if the DAW/Host provides a scale factor hint, DPF will prefer to always use scale factor hint from the host.
