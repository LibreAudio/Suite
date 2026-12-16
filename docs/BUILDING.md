# Building

This document describes how to build the Suite from source.

Before you begin, make sure you have the needed tools installed to build code, such as gcc or clang, and CMake.  
How to install those for your system is a bit outside the scope of this document.  
It is expected you generally know how to build software by yourself.

Worth noting that, if cloning the Suite from git, use of submodules is required.  
So either clone with `--recursive` or use `git submodule update --init --recursive` after cloning.  
If you are building from a release tarball you do not need to care about git.

Also, in case you are not used to CMake, your starting point can be:

```sh
cd /path/to/LibreAudio/Suite
cmake -S . -B build -DCMAKE_BUILD_TYPE=Release
cmake --build build
```

## Dependencies

The Suite has 2 main dependencies:

 - [faust](https://faust.grame.fr/)
 - [faustdoctor](https://spotlightkid.github.io/faustdoctor/)

These need to be installed and available under `$PATH` so that the build succeeds.  
The configuration step will fail unless both `faust` and `faustdr` programs are available.

There might be other OS-specific dependencies.

### Freedesktop.org

For Freedesktop systems using X11 or Wayland, such as Linux or BSDs, the following libraries are required (if building with UI enabled, which is default)

 - dbus
 - libgl
 - libx11
 - libxcursor
 - libxext
 - libxrandr

#### ArchLinux

```sh
sudo pacman -S cmake dbus libgl libx11 libxcursor libxext libxrandr
```

#### Debian / Ubuntu

```sh
sudo apt install cmake faust g++ libdbus-1-dev libgl1-mesa-dev libx11-dev libxcursor-dev libxext-dev libxrandr-dev pipx
pipx install faustdoctor
```

### Fedora

```sh
sudo dnf install cmake dbus mesa-libGL libX11 libXcursor libXext libXrandr
```

### macOS

Installing Xcode and the "Command-Line utilities" add-on is required.  
If you do not have "faust" installed yet you can use Homebrew, and "faustdoctor" can be installed through `pipx` (also available on Homebrew).

For macOS universal builds similar to the ones officially published by us, setup the environment like this:

```sh
export CFLAGS="-DMAC_OS_X_VERSION_MAX_ALLOWED=MAC_OS_X_VERSION_10_12 -DMAC_OS_X_VERSION_MIN_REQUIRED=MAC_OS_X_VERSION_10_12 -mmacosx-version-min=10.12 -arch x86_64 -arch arm64 -mtune=generic -msse -msse2"
export CXXFLAGS="${CFLAGS}"
export LDFLAGS="-arch x86_64 -arch arm64 -mmacosx-version-min=10.12"
cmake \
    -DCMAKE_C_FLAGS="${CFLAGS}" \
    -DCMAKE_CXX_FLAGS="${CXXFLAGS}" \
    -DCMAKE_EXE_LINKER_FLAGS="${LDFLAGS}" \
    -DCMAKE_MODULE_LINKER_FLAGS="${LDFLAGS}" \
    -DCMAKE_SHARED_LINKER_FLAGS="${LDFLAGS}" \
    -DCMAKE_OSX_ARCHITECTURES='arm64;x86_64' \
    -DCMAKE_OSX_DEPLOYMENT_TARGET='10.12' \
    -DCMAKE_OSX_SYSROOT="macosx"
```

### Windows

The Suite does not support msvc, using clang (GCC frontend) or mingw is required.  

Example CMake setup using mingw under a Linux host:

```sh
cmake \
    -DCMAKE_CROSSCOMPILING=ON \
    -DCMAKE_CROSSCOMPILING_EMULATOR=wine \
    -DCMAKE_SYSTEM_NAME=Windows \
    -DCMAKE_SYSTEM_PROCESSOR=x86_64 \
    -DCMAKE_AR=/usr/bin/x86_64-w64-mingw32-ar \
    -DCMAKE_C_COMPILER_AR=/usr/bin/x86_64-w64-mingw32-ar \
    -DCMAKE_CXX_COMPILER_AR=/usr/bin/x86_64-w64-mingw32-ar \
    -DCMAKE_RANLIB=/usr/bin/x86_64-w64-mingw32-ranlib \
    -DCMAKE_C_COMPILER_RANLIB=/usr/bin/x86_64-w64-mingw32-ranlib \
    -DCMAKE_CXX_COMPILER_RANLIB=/usr/bin/x86_64-w64-mingw32-ranlib \
    -DCMAKE_RC_COMPILER=/usr/bin/x86_64-w64-mingw32-windres \
    -DCMAKE_C_FLAGS="${CFLAGS}" \
    -DCMAKE_CXX_FLAGS="${CXXFLAGS}" \
    -DCMAKE_EXE_LINKER_FLAGS="${LDFLAGS}" \
    -DCMAKE_MODULE_LINKER_FLAGS="${LDFLAGS}" \
    -DCMAKE_SHARED_LINKER_FLAGS="${LDFLAGS}" \
    -DDPF_VST3_ARCHITECTURE=x86_64 .
```

# Build options

These extra CMake flags are available as a way to customize the build:

- `FAUSTDR`

Location to `faustdr` executable.

- `LIBREAUDIO_BLOCK_SIZE`

Sets the internal processing block size, which is used to keep UI elements active in case of large host block sizes.  
This is not related to latency, as any extra remaining samples not aligned to this block size are still processed as usual.

You can change this value if you are 100% sure of the target block size the plugins will run on, otherwise it is best to leave this alone.

The default value is `32`.

- `LIBREAUDIO_DESKTOP`

Whether to build regular desktop plugins, ON by default.

You can manually turn it off to build only the tests and stuff like that.

- `LIBREAUDIO_DESKTOP_UI`

Whether to enable desktop UIs, ON by default.

You can manually turn it off if the plugins are meant to run on headless systems.

- `LIBREAUDIO_PABLITO`

Whether to build Anagram (codenamed "pablito") specific plugins, OFF by default.

NOTE: turning ON this option will disable desktop plugins and UIs.

# Installing

After a successful build you will find the plugin binaries in `${builddir}/bin/` directory.  
You can create symbolic links on the respective plugin format folders.

If you are a packager you pretty much already know what to do at this point, otherwise regular users might want to do something like:

```
mkdir -p  ~/.clap ~/.lv2 ~/.vst3
ln -s $(pwd)/bin/*.clap ~/.clap/
ln -s $(pwd)/bin/*.lv2 ~/.lv2/
ln -s $(pwd)/bin/*.vst3 ~/.vst3/
```

## macOS

If running macOS, use this instead:

```
mkdir -p ~/Library/Audio/Plug-Ins/CLAP ~/Library/Audio/Plug-Ins/LV2 ~/Library/Audio/Plug-Ins/VST3
ln -s $(pwd)/bin/*.clap ~/Library/Audio/Plug-Ins/CLAP/
ln -s $(pwd)/bin/*.lv2 ~/Library/Audio/Plug-Ins/LV2/
ln -s $(pwd)/bin/*.vst3 ~/Library/Audio/Plug-Ins/VST3/
```

Note: Official macOS Suite builds install in the system-wide `/Library/Audio/Plug-Ins` location.  
Watch out for conflicts if switching between the two builds.

## Windows

Symbolic links are not supported on Windows, so this approach doesn't work there.  
On Windows you will have to copy or move the plugin bundles.  
If you are building from source, it is expected you know where they should go.
