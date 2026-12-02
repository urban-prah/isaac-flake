{
  pkgs,
  isaaclab-src,
  pyproject-nix,
  uv2nix,
  pyproject-build-systems,
}: let
  lock = pkgs.lib.importTOML "${isaaclab-src}/uv.lock";
  workspace = uv2nix.lib.workspace.loadWorkspace {
    workspaceRoot = isaaclab-src;
    # PyPI locks only OVRTX's download-only stub. Supply NVIDIA's fixed wheel
    # to the normal uv2nix builder instead of running that network installer.
    uvLock =
      lock
      // {
        package = map (package:
          if package.name == "ovrtx"
          then
            package
            // {
              wheels = [
                {
                  url = "https://pypi.nvidia.com/ovrtx/ovrtx-${package.version}-py3-none-manylinux_2_35_x86_64.whl";
                  hash = "sha256-HjbC5tiSZQzcRu21jr/WaK3bW3/TsLFf6fMrG5sSwO4=";
                }
              ];
            }
          else package)
        lock.package;
      };
  };
  sourcePaths = (pkgs.lib.importTOML "${isaaclab-src}/pyproject.toml").tool.uv.sources;
  members =
    pkgs.lib.filter (name: name != "isaaclab-dev")
    (builtins.attrNames workspace.deps.default);
  sourceOverrides = final: prev:
    pkgs.lib.genAttrs members (name:
      (prev.${name}.override {
        editableRoot = "$ISAAC_LAB_DIR/${sourcePaths.${name}.path}";
      }).overrideAttrs (old: {
        # Regular package paths take precedence over same-named namespace
        # directories in the caller's CWD, including this repository.
        uvBuildFlags = (old.uvBuildFlags or []) ++ ["--config-setting" "editable_mode=compat"];
        nativeBuildInputs =
          (old.nativeBuildInputs or [])
          ++ final.resolveBuildSystem {
            setuptools = [];
            wheel = [];
          };
      }))
    // {
      rl-games = prev.rl-games.overrideAttrs (old: {
        nativeBuildInputs = (old.nativeBuildInputs or []) ++ final.resolveBuildSystem {poetry-core = [];};
      });
      gym = prev.gym.overrideAttrs (old: {
        nativeBuildInputs =
          (old.nativeBuildInputs or [])
          ++ final.resolveBuildSystem {
            setuptools = [];
            wheel = [];
          };
      });
      moviepy = prev.moviepy.overrideAttrs (old: {
        nativeBuildInputs =
          (old.nativeBuildInputs or [])
          ++ final.resolveBuildSystem {
            setuptools = [];
            wheel = [];
          };
      });
      sphinx-paramlinks = prev.sphinx-paramlinks.overrideAttrs (old: {
        nativeBuildInputs =
          (old.nativeBuildInputs or [])
          ++ final.resolveBuildSystem {
            setuptools = [];
            wheel = [];
          };
      });
      # CuDNN dlopens sibling components that do not appear in DT_NEEDED.
      nvidia-cudnn-cu13 = prev.nvidia-cudnn-cu13.overrideAttrs (old: {
        appendRunpaths = (old.appendRunpaths or []) ++ ["$ORIGIN"];
      });
      # Numba 0.64 requires NumPy <2.5, unlike the lock's 2.5.1. The latest
      # compatible wheel also replaces 2.3.5's fork-unsafe OpenBLAS.
      numpy = prev.numpy.overrideAttrs {
        version = "2.4.6";
        src = pkgs.fetchPypi {
          pname = "numpy";
          version = "2.4.6";
          format = "wheel";
          dist = "cp312";
          python = "cp312";
          abi = "cp312";
          platform = "manylinux_2_27_x86_64.manylinux_2_28_x86_64";
          hash = "sha256-kPmElnjHX+evotNIrIQsFosKTT1hkZaHIW38VHl22FM=";
        };
      };
    };
  nativeWheelOverrides = final: prev: let
    registryNames =
      pkgs.lib.unique (map (package: package.name)
        (pkgs.lib.filter (package: package.source ? registry) lock.package));
    availableNames = pkgs.lib.filter (name: prev ? ${name}) registryNames;
    nvshmemLibraries = [pkgs.openmpi pkgs.pmix pkgs.ucx pkgs.libfabric pkgs.rdma-core];
    systemLibraries = {
      nvidia-cufile = [pkgs.rdma-core];
      nvidia-cufile-cu12 = [pkgs.rdma-core];
      nvidia-nvshmem-cu12 = nvshmemLibraries;
      nvidia-nvshmem-cu13 = nvshmemLibraries;
      numba = [pkgs.tbb];
      # The bundled Torch ops still link CUDA 12 even with a CUDA 13 torch.
      open3d = [pkgs.udev pkgs.cudaPackages_12.cuda_cudart];
      ovstage = [pkgs.hwloc pkgs.libxt];
      ovrtx = [pkgs.hwloc];
    };
  in
    pkgs.lib.genAttrs availableNames (name:
      if (prev.${name}.format or "") != "wheel"
      then prev.${name}
      else let
        # These wheels ship Torch plugins without declaring their native edge.
        nativeDependencies =
          prev.${name}.dependencies
          // pkgs.lib.optionalAttrs (builtins.elem name ["torchaudio" "open3d"]) {torch = [];};
        nativePythonInputs = final.resolveVirtualEnv nativeDependencies;
      in
        prev.${name}.overrideAttrs (old: {
          # Shared libraries shipped by locked Python dependencies must be
          # visible to autoPatchelf, including the separate CUDA wheel family.
          buildInputs =
            (old.buildInputs or [])
            ++ [pkgs.python312]
            ++ nativePythonInputs
            ++ (systemLibraries.${name} or []);
          # CUDA and cmeel wheels keep native libraries below site-packages,
          # outside autoPatchelf's default $dependency/lib search directory.
          preFixup =
            (old.preFixup or "")
            + pkgs.lib.concatMapStrings (dependency: ''
              if [ -d "${dependency}/${pkgs.python312.sitePackages}" ]; then
                addAutoPatchelfSearchPath "${dependency}/${pkgs.python312.sitePackages}"
              fi
            '')
            nativePythonInputs;
          # The CUDA driver is supplied by the host's graphics-driver closure.
          autoPatchelfIgnoreMissingDeps = ["libcuda.so.1"];
        }));
  pythonBase = pkgs.callPackage pyproject-nix.build.packages {python = pkgs.python312;};
  pythonSet = pythonBase.overrideScope (pkgs.lib.composeManyExtensions [
    pyproject-build-systems.overlays.wheel
    (workspace.mkPyprojectOverlay {sourcePreference = "wheel";})
    sourceOverrides
    nativeWheelOverrides
  ]);
  selected = {
    isaaclab-dev = ["skrl" "sb3" "rl-games" "test" "video" "wandb" "ovrtx" "optix"];
    # Keyboard teleop and task configs need these workspace modules. Select their
    # metadata without the XR extras that also install a second Isaac Sim.
    isaaclab-teleop = [];
    isaaclab-mimic = [];
    # Open3D's wheel imports this despite the lock's missing edge.
    ipywidgets = [];
  };
in {
  inherit workspace pythonSet selected;
}
