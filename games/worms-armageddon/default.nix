{
  self,
  lib,
  pkgs,
  innoextract,
  fetchIpfs,
}:

# Worms Armageddon (Team17 1999), played through WORMHEAD, a GPL engine
# compatible with 3.8.1 that reads the original game's folder.
#
# The installer is the public GOG 3.8.1 offline setup (an archive.org dump),
# fetched from IPFS with the original archive.org URL as a fallback. Only the
# WORMHEAD engine is built here from public sources.
let
  wormhead = pkgs.callPackage ./wormhead.nix { };

  # SDL creates its Vulkan window backend by dlopen-ing libvulkan.so.1,
  # whose ICD scan loads mesa's libvulkan_radeon.so -> libLLVM.so.21.1.
  # The llvm build that resolves through the radeon ICD's RUNPATH needs
  # GLIBC_2.44 (sinh/cosh), but the process glibc here is 2.42, so the
  # scan fails with "found no drivers" and SDL aborts the backend. An
  # older x86_64 libLLVM.so.21.1 (same LLVM_21.1 soname/version, max
  # GLIBC_2.38) satisfies the ICD; LD_PRELOAD it so the loader binds the
  # ICD to that instead. Verified: vulkaninfo then enumerates
  # "AMD Radeon 890M Graphics (RADV STRIX1)".
  llvmShim = pkgs.runCommandLocal "worms-armageddon-llvm-shim" { } ''
    mkdir -p $out/lib
    cp ${pkgs.libllvm.lib}/lib/libLLVM.so.21.1 $out/lib/
  '';
in
self.lib.mkGame { inherit lib pkgs; } {
  name = "worms-armageddon";

  src = fetchIpfs {
    cid = "bafybeigphclaw7jy6ptca3mbrhafh3ejdb2vqh4gmgksh66k7mlf5jrvga";
    fallbackUrl = "https://archive.org/download/setup_worms_armageddon_gog-3.8.1_43454_202310/setup_worms_armageddon_gog-3.8.1_%2843454%29.exe";
    hash = "sha256-MS3hpVIqt8/YpVCZzLqNHocBmQPCbfnBxYlAYo/KyxU=";
    name = "setup_worms_armageddon_gog-3.8.1.exe";
  };

  nativeBuildInputs = [ innoextract ];

  buildScript = ''
    mkdir -p "$out"
    innoextract --gog -d "$TMPDIR/iss" "$src"
    # GOG installers place the game either at the extraction root or under
    # app/. Copy from whichever tree actually contains WA.exe. This installer
    # has the game at the root (its app/ only holds GOG launcher data), so an
    # app/-first heuristic copies the wrong tree and trips the WA.exe check.
    gsrc="$TMPDIR/iss"
    if [ ! -f "$gsrc/WA.exe" ] && [ -f "$gsrc/app/WA.exe" ]; then
      gsrc="$gsrc/app"
    fi
    cp -r "$gsrc/." "$out/"
    chmod -R u+w "$out"

    # GOG copies __support/{app,save} over the install root after unpacking.
    for root in "$TMPDIR/iss" "$out"; do
      for sub in app save; do
        if [ -d "$root/__support/$sub" ]; then
          cp -r "$root/__support/$sub/." "$out/"
          chmod -R u+w "$out"
        fi
      done
    done
    rm -rf "$out"/{__support,__redist,tmp,commonappdata,app} "$out"/goggame-*

    # Seed the default team file. The GOG dump ships none (its app/User/Teams
    # is empty and app/ is dropped above, the game being at the root), and
    # WORMHEAD never creates WG.WGT itself -- WA.exe writes its default team
    # file on first run, WORMHEAD only edits an existing one. Without the file
    # the Teams panel reports "no saved teams" and a team can't be saved. An
    # 11-byte empty team file: "WGT", missions won (s8), version (4), team
    # count (s8), five unlock bytes. WORMHEAD reads it as zero teams and can
    # save; the overlay's upper keeps any later edit across runs.
    mkdir -p "$out/User/Teams"
    printf 'WGT\000\004\000\000\000\000\000\000' > "$out/User/Teams/WG.WGT"

    # What WORMHEAD needs: the graphics, and WA.exe for the built-in schemes.
    for f in WA.exe DATA/Gfx/Gfx.dir; do
      if [ -z "$(find "$out" -ipath "$out/$f" -type f)" ]; then
        echo "worms-armageddon: $f is missing from the installer" >&2
        exit 1
      fi
    done
  '';

  runtime = "native";

  # Reach the game process so the Vulkan ICD scan binds the shimmed
  # libLLVM (see above). mkGame forwards env -> bwrap.env, which the
  # bwrap wrapper exports inside the sandbox. Host env vars do NOT
  # reach the sandbox, so everything the game needs must go here.
  env = {
    LD_PRELOAD = "${llvmShim}/lib/libLLVM.so.21.1";
  };

  # The game folder must be writable: teams, schemes and replays are saved in
  # it. $GAMEDIR is the overlay, whose upper layer is in ~/.strom. WORMHEAD's
  # settings go to $HOME, which is ~/.strom/worms-armageddon.
  #
  # SDL_VIDEO_DRIVER=wayland: gamescope's nested compositor lacks
  # fifo-v1/commit-timing-v1, so SDL3 otherwise falls back to XWayland,
  # whose Xorg has no DRI3 -> "No DRI3 support detected - required for
  # presentation" and a flickering window. Forcing the wayland driver
  # makes SDL present through gamescope's own compositor instead. It
  # has to be set HERE, not via env: gamescope's LaunchNestedChildren
  # unsets SDL_VIDEO_DRIVER/SDL_VIDEODRIVER before exec'ing this
  # runScript, so the runScript is the last point that can still force
  # it before wormhead starts.
  runScript = ''
    export SDL_VIDEO_DRIVER=wayland
    exec ${lib.getExe wormhead} --game-dir "$GAMEDIR" "$@"
  '';

  gamescope = {
    output-width = 1920;
    output-height = 1080;
    nested-width = 1920;
    nested-height = 1080;
    flags = {
      "-r" = "60";
      "--immediate-flips" = true;
      "--expose-wayland" = true;
    };
  };

  meta = {
    description = "Worms Armageddon (Team17 1999, GOG 3.8.1, via WORMHEAD)";
    platforms = [ "x86_64-linux" ];
    mainProgram = "worms-armageddon";
  };
}
