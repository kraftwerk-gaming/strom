# WORMHEAD: GPL-3.0 engine compatible with Worms Armageddon 3.8.1. Ships none
# of the game's files. Upstream has no Linux release, so build the tag.
# CPM.cmake cannot download in the sandbox; every dependency is handed to it
# at the version upstream pins, through CPM_<name>_SOURCE.
{
  lib,
  gcc16Stdenv,
  fetchFromGitHub,
  fetchurl,
  applyPatches,
  cmake,
  ninja,
  pkg-config,
  git,
  libx11,
  libxcb,
  libxext,
  libxrandr,
  libxcursor,
  libxfixes,
  libxi,
  libxscrnsaver,
  libxtst,
  libxkbcommon,
  wayland,
  wayland-scanner,
  libGL,
  libdecor,
  alsa-lib,
  libpulseaudio,
  pipewire,
  systemdLibs,
  dbus,
  vulkan-loader,
}:

let
  version = "0.2.0";

  src = fetchFromGitHub {
    owner = "wormhead-dev";
    repo = "wormhead";
    tag = "v${version}";
    hash = "sha256-fLU7oVnO+NaqhIJuElKkEgY07Bru/7DiUqhxyaZWKlQ=";
  };

  cpm = fetchurl {
    url = "https://github.com/cpm-cmake/CPM.cmake/releases/download/v0.43.2/CPM.cmake";
    hash = "sha256-SaO++RzrZbtm1XJV4S0f/SKrwvZAj6n+RTTFRKLyMqo=";
  };

  gh =
    owner: repo: tag: hash:
    fetchFromGitHub {
      inherit
        owner
        repo
        tag
        hash
        ;
    };

  deps = {
    SDL3 = gh "libsdl-org" "SDL" "release-3.4.18" "sha256-3dP4FJ5OvZI6UPykJpE3hTH6kdW+Nn7gUSf3yiPCobo=";
    SDL3_image =
      gh "libsdl-org" "SDL_image" "release-3.4.8"
        "sha256-knu9AXyCrO9WDcJwu3+1MmkJDYkli5bbwnqpMErIIzs=";
    freetype =
      gh "freetype" "freetype" "VER-2-15-0"
        "sha256-Mcmb67mYYs6c8yQv39iIq5gxUGBZmWQXkMGSOw6jt14=";
    # CPM skips PATCH_COMMAND for a source given to it, so patch it here.
    RmlUi = applyPatches {
      name = "rmlui-6.3-wormhead";
      src = gh "mikke89" "RmlUi" "6.3" "sha256-ZoK6H3ldrgHjCoMgDg+6XAD+ZaCwLuUgPq0fK+GdlCs=";
      patches = [ "${src}/cmake/patches/rmlui-sdl-gpu-msaa.patch" ];
    };
    spdlog = gh "gabime" "spdlog" "v1.17.0" "sha256-bL3hQmERXNwGmDoi7+wLv/TkppGhG6cO47k1iZvJGzY=";
    tomlplusplus =
      gh "marzer" "tomlplusplus" "v3.4.0"
        "sha256-h5tbO0Rv2tZezY58yUbyRVpsfRjY3i+5TPkkxr6La8M=";
    cxxopts = gh "jarro2783" "cxxopts" "v3.3.1" "sha256-baM6EX9D0yfrKxuPXyUUV9RqdrVLyygeG6x57xN8lc4=";
    zlib = gh "madler" "zlib" "v1.3.2" "sha256-Sthd9RsydSLaITNlBp6g1X35WKZdS4h7gr0QhRqdGoI=";
    Catch2 = gh "catchorg" "Catch2" "v3.7.1" "sha256-Zt53Qtry99RAheeh7V24Csg/aMW25DT/3CN/h+BaeoM=";
  };
in
gcc16Stdenv.mkDerivation {
  pname = "wormhead";
  inherit version src;

  strictDeps = true;
  nativeBuildInputs = [
    cmake
    ninja
    pkg-config
    git
    wayland-scanner
  ];
  # What SDL builds its window, sound and gamepad backends with.
  buildInputs = [
    alsa-lib
    dbus
    libGL
    libdecor
    libpulseaudio
    libx11
    libxcb
    libxcursor
    libxext
    libxfixes
    libxi
    libxkbcommon
    libxrandr
    libxscrnsaver
    libxtst
    pipewire
    systemdLibs
    wayland
  ];

  preConfigure = ''
    install -Dm644 ${cpm} build/cmake/CPM_0.43.2.cmake
  '';

  cmakeFlags = [
    (lib.cmakeFeature "WH_VERSION" version)
    (lib.cmakeFeature "WH_CCACHE" "OFF")
    (lib.cmakeBool "WH_WARNINGS_AS_ERRORS" false)
    (lib.cmakeBool "CMAKE_CXX_SCAN_FOR_MODULES" false)
    # Link the backends' libraries, so the run path finds them in the store.
    (lib.cmakeBool "SDL_DEPS_SHARED" false)
  ]
  ++ lib.mapAttrsToList (n: s: lib.cmakeFeature "CPM_${n}_SOURCE" "${s}") deps;

  ninjaFlags = [ "wormhead" ];

  # The app opens fonts/ and pages/ beside its executable.
  installPhase = ''
    runHook preInstall
    mkdir -p $out/bin $out/lib/wormhead
    cp -r code/app/core/{wormhead,fonts,pages} $out/lib/wormhead/
    ln -s ../lib/wormhead/wormhead $out/bin/wormhead
    install -Dm644 -t $out/share/doc/wormhead ../LICENSE ../NOTICE.md ../TRADEMARK.md
    for b in VIDEO_DRIVER_X11 VIDEO_DRIVER_WAYLAND AUDIO_DRIVER_PIPEWIRE AUDIO_DRIVER_PULSEAUDIO; do
      grep -rqE "define SDL_$b 1" --include=SDL_build_config.h . \
        || { echo "SDL was built without $b" >&2; exit 1; }
    done
    runHook postInstall
  '';

  # SDL opens the Vulkan loader by name at run time.
  postFixup = ''
    patchelf --add-rpath ${lib.makeLibraryPath [ vulkan-loader ]} $out/lib/wormhead/wormhead
  '';

  doInstallCheck = true;
  installCheckPhase = ''
    $out/bin/wormhead --version
  '';

  meta = {
    description = "Free engine compatible with Worms Armageddon 3.8.1";
    homepage = "https://github.com/wormhead-dev/wormhead";
    license = lib.licenses.gpl3Plus;
    platforms = [ "x86_64-linux" ];
    mainProgram = "wormhead";
  };
}
