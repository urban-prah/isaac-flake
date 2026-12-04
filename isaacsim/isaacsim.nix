{
  lib,
  stdenv,
  fetchurl,
  # nativeBuildInputs
  unzip,
  glibcLocalesUtf8,
  makeWrapper,
  addDriverRunpath,
  writeShellScriptBin,
  makeDesktopItem,
  copyDesktopItems,
  # Runtime dependencies
  libGL,
  libGLU,
  libx11,
  libxrandr,
  libxt,
  libxml2_13,
  libbsd,
  # propagatedBuildInputs
  xdg-terminal-exec,
  zenity,
  mpi,
  # Custom args
  terminalCmd ? ''xdg-terminal-exec "$@"'',
  patchExtra ? [],
  extraLibs ? [],
}: let
  pname = "isaacsim";
  version = "6.2.0";
  description = "NVIDIA Isaac Sim™ is a reference application built on NVIDIA Omniverse that enables developers to develop, simulate, and test AI-driven robots in physically-based virtual environments.";

  # NVIDIA publishes the SHA-256 of the ZIP. Unpack during the build so
  # the store does not have to keep a second fully extracted installation.
  src = fetchurl {
    url = "https://downloads.isaacsim.nvidia.com/isaac-sim-standalone-${version}-linux-x86_64.zip";
    hash = "sha256-qsT5Bl821W9WplI5MXEPrT6pw+XusGe3gfpTCY/PGfI=";
    meta = {
      license = lib.licenses.unfree;
      hydraPlatforms = [];
    };
  };
  patches = [./ros.patch];

  wrapBins = [
    "kit/kit"
    "kit/kit-gcov"
    "kit/python/python"
    "kit/python/python3"
    "kit/python/bin/python3"
    "kit/python/bin/python3.12"
  ];
  patchBins =
    wrapBins
    ++ [
      "exts/isaacsim.ros2.core/bin/isaacsim.ros2.core.check"
    ]
    ++ patchExtra;
in
  stdenv.mkDerivation {
    inherit pname;
    inherit version;
    inherit src;

    propagatedBuildInputs = [
      xdg-terminal-exec
      zenity
      mpi
    ];
    nativeBuildInputs = [
      unzip
      glibcLocalesUtf8 # unzip’s setup hook needs UTF-8 for archive filenames.
      makeWrapper
      addDriverRunpath
      copyDesktopItems
    ];

    sourceRoot = "."; # NVIDIA’s ZIP has no enclosing directory.
    dontConfigure = true;
    dontBuild = true;
    dontPatchELF = true;
    dontStrip = true;

    inherit patches;

    postPatch = let
      esc = "\${";
    in
      # bash
      ''
        # Prefix BASH_SOURCE with realpath to make $out/bin symlinks work
        # WARN: brittle approach
        find . -type f -name "*.sh" -print0 | while IFS= read -r -d "" script; do
          substituteInPlace "$script" \
            --replace-quiet 'dirname ${esc}BASH_SOURCE}' 'dirname $(realpath ${esc}BASH_SOURCE})' \
            --replace-quiet '"${esc}BASH_SOURCE[0]}"' '$(realpath "${esc}BASH_SOURCE[0]}")' \
            --replace-quiet '"${esc}BASH_SOURCE[1]}"' '$(realpath "${esc}BASH_SOURCE[1]}")'
        done

        # Don't install .desktop file into `$XDG_DATA_HOME/applications` as we handle
        # installation via `makeDesktopItem`
        substituteInPlace \
          exts/isaacsim.app.setup/isaacsim/app/setup/extension.py \
          --replace-fail "app_utils.create_desktop_icon(self._app, self._ext_manager, ext_id)" 'carb.log_warn(f"Skipping isaacsim.desktop installation on NixOS")'
      '';

    installPhase = let
      isaacsimEnv =
        # bash
        ''
          export LD_LIBRARY_PATH="${
            lib.makeLibraryPath (
              [
                stdenv.cc.cc.lib
                addDriverRunpath.driverLink
                libGL
                libGLU
                libx11
                libxrandr
                libxt
                libxml2_13
                libbsd
              ]
              ++ extraLibs
            )
          }:$LD_LIBRARY_PATH"
          export PATH="${
            lib.makeBinPath [(writeShellScriptBin "x-terminal-emulator" "${terminalCmd}")]
          }:${placeholder "out"}/libexec/isaacsim:$PATH"
          export VK_ICD_FILENAMES="${addDriverRunpath.driverLink}/share/vulkan/icd.d/nvidia_icd.json"
          ISAACSIM="${placeholder "out"}/${pname}"
          export ISAAC_PATH="$ISAACSIM"
          export ISAAC_SIM_DIR="$ISAACSIM"
          export CARB_APP_PATH="$ISAACSIM/kit"
          export EXP_PATH="$ISAACSIM/apps"
          source "$ISAACSIM/setup_ros_env.sh"
          source "$ISAACSIM/setup_python_env.sh"
          # Keep caller/Lab paths ahead of the common startup hook.
          export PYTHONPATH="$PYTHONPATH:${placeholder "out"}/lib/python3.12/site-packages"
        '';
    in
      # bash
      ''
        runHook preInstall

        ISAAC="$out/$pname"

        # Binaries
        mkdir -p "$ISAAC"
        mkdir -p "$out/bin"
        install -Dm644 ${./runtime/sitecustomize.py} "$out/lib/python3.12/site-packages/sitecustomize.py"
        mkdir -p $out/share/applications
        # Keep Kit dialogs independent of the bundled ROS/OpenSSL libraries.
        makeWrapper ${lib.getExe zenity} "$out/libexec/isaacsim/zenity" \
          --unset LD_LIBRARY_PATH --unset LD_PRELOAD
        # Preserve the upstream guide and complete skills tree from the pinned archive.
        cp -r . "$ISAAC"
        test -f "$ISAAC/AGENTS.md"
        test -f "$ISAAC/skills/SKILLS.md"
        ln -s "$ISAAC/isaac-sim.sh" "$out/bin/$pname"
        ln -s "$ISAAC/kit/kit" "$out/bin/$pname-kit"
        ln -s "$ISAAC/python.sh" "$out/bin/$pname-python"
        install -Dm755 /dev/stdin "$out/bin/$pname-env" << 'EOF'
          ${isaacsimEnv}
        EOF

        # Emulate post_install.sh
        ln -s $out/$pname/exts/isaacsim.examples.interactive/isaacsim/examples/interactive $out/$pname/extension_examples
        install -Dm644 data/icon/omni.isaac.sim.png $out/share/icons/hicolor/64x64/apps/$pname.png
        runHook postInstall
      '';

    postFixup = ''
      ISAAC="$out/$pname"

      # Patch pre-built binaries
      for exe in ${lib.concatStringsSep " " patchBins}; do
        patchelf --set-interpreter "$(cat $NIX_CC/nix-support/dynamic-linker)" "$ISAAC/$exe"
      done

      # Wrap kit and python binaries
      for exe in ${lib.concatStringsSep " " wrapBins}; do
        wrapProgram "$ISAAC/$exe" --run "source $out/bin/isaacsim-env"
      done

      wrapProgram "$ISAAC/python.sh" --prefix LD_LIBRARY_PATH : ${
        lib.makeLibraryPath [stdenv.cc.cc.lib]
      }
    '';

    desktopItems = [
      (makeDesktopItem {
        name = pname;
        desktopName = "Isaac Sim";
        comment = description;
        icon = pname;
        terminal = false;
        type = "Application";
        startupWMClass = "IsaacSim";
        exec = "${pname}";
      })
    ];

    meta = {
      inherit description;
      homepage = "https://developer.nvidia.com/isaac-sim";
      downloadPage = "https://docs.isaacsim.omniverse.nvidia.com/${version}/installation/download.html";
      changelog = "https://docs.isaacsim.omniverse.nvidia.com/${version}/overview/release_notes.html";
      sourceProvenance = with lib.sourceTypes; [binaryNativeCode];
      # The standalone archive also contains separately licensed Kit components.
      license = with lib.licenses; [asl20 unfree];
      hydraPlatforms = [];
      maintainers = [];
      platforms = ["x86_64-linux"];
      mainProgram = pname;
    };
  }
