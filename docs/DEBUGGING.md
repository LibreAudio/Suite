# Building

This document describes a few possible ideas to help debug Suite issues.  
It requires a recent build of Carla, that being >= v2.4.2, in order to work correctly.

The Suite must be built from source with `CMAKE_BUILD_TYPE=Debug` for any useful information to be available with these steps.

## Plugin scanning

We can use command-line carla-discovery tools together with valgrind to quickly check for memory errors and leaks.  
By default carla-discovery will do 1 audio processing/run block for testing, which is handy for us here.

```
valgrind --leak-check=full --track-origins=yes --suppressions=./deps/DPF/utils/valgrind-dpf.supp \
/usr/lib/carla/carla-discovery-native vst3 ./bin/la-vocalDoubler.vst3
```

## Plugin usage

For regular plugin usage we can use carla-bridge tools, set as dummy mode so audio does not need to run in realtime.  
We set dummy=30 in order to only trigger audio processing every 30s,
otherwise the audio thread would take all of valgrind's time and it would appear as if it was halted.

```
env CARLA_BRIDGE_DUMMY=30 \
valgrind --leak-check=full --track-origins=yes --suppressions=./deps/DPF/utils/valgrind-dpf.supp \
/usr/lib/carla/carla-bridge-native vst3 ./bin/la-vocalDoubler.vst3 ""
```
