# Frequently Asked Questions

This document contains a few frequently asked questions (known as "FAQ") regarding the LibreAudio Suite project.

## Why does LibreAudio Suite exist?

TODO: Ask Klaus to write here

## Scaling/High-DPI not working properly, how to fix it?

The Suite uses [DPF](https://github.com/DISTRHO/DPF) as the plugin framework and will try to automatically detect the system scaling and adjust to that.  
On cases where that does not work you can set `DPF_SCALE_FACTOR` environment variable to a value of your choosing in order to force a custom scale factor.

Note that this applies to all DPF-based plugins and not just the Suite.  
This also will not apply if the DAW/Host provides a scale factor hint, DPF will prefer to always use scale factor hint from the host.

## Why does the Suite source code history start with a "reset history" commit?

When we initially started development on the Suite we didn't yet have a clear choice for how we would structure the UI.  
Not just in terms of source code organization, but the type of UI to use - Web vs natively-compiled code.

So our repository had a lot of experimental things including a [web server](https://github.com/falkTX/BittyHTTP) and many HTML + CSS + JS files that we ended up just not using.

Not just that but many files were constantly moved as a way to try to get a good structure, specially in regards to:

 - faustdoctor templates
 - faust dsp files
 - shader files (that are treated as resources but are stored close to UI code)
 - custom vs generic UI code

Particularly on the last point we started development on "modulation" effects all sharing a common UI that dynamically adapts according to faust parameters. The idea was that most plugin UIs could be made in a generic way but only a few would need to be fully custom. Turns out, we actually need/want to have more custom UIs than generic ones, so this part of the codebase is also changing.

For the sake of transparency we keep the git history from the moment we got rid of the Web related UI files.
