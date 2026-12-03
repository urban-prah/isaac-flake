# IsaacLab

The uv2nix package follows NVIDIA's `release/3.1.0` branch, paired with Isaac Sim
6.2.0. This is a pre-release snapshot, not a final 3.1.0 tag. As of 2026-11-27,
the source input is locked to `968fb369b72b5b17d1d1fc7ad17c834d2bc23ef0`.
The snapshot includes the [SciPy/OpenBLAS fork fix](https://github.com/isaac-sim/IsaacLab/pull/8993).
NumPy uses the 2.4.6 wheel, which satisfies Numba 0.64's `<2.5` constraint
and bundles fixed OpenBLAS. The earlier 2.3.5 pin is no longer needed.

Upstream `uv.lock` supplies Python dependencies and fixed artifacts. Nix builds
an immutable dependency environment; there is no maintained wheel manifest or
runtime installer. The full upstream source and official agent resources are
stored in the derivation and copied automatically into a persistent writable
workspace. See [PACKAGING.md](PACKAGING.md) for the dependency and runtime design
and [known issues and limitations](#known-issues-and-limitations) below.

## Build and run

```bash
nix build .#isaaclab
result/bin/isaaclab --help
result/bin/isaaclab -p /absolute/path/to/your_script.py
result/bin/isaaclab -p ./relative/path/to/your_script.py

nix develop --command isaaclab --help
nix develop --command isaaclab -p isaaclab/smoke.py
```

The smoke test prints JSON and writes a unique result file in `/tmp` by default.
It needs the NVIDIA driver and exercises Kit startup, native dependencies,
framework imports, matrix multiplication and CuDNN convolution forward/backward
on each visible CUDA device. It is a manual runtime check;
`nix flake check` does not start the simulator or require a GPU.

[Record headless video](VIDEO.md) has a bounded Cartpole example for camera RGB
and third-person footage, renderer comparisons, and MP4 validation commands.
The GPU-free flake checks also test the packaged MoviePy H.264 encoder.

`isaaclab` invokes the official Python console CLI with Isaac Sim's bundled
Python 3.12. It exports `ISAAC_LAB_DIR` and `ISAAC_SIM_DIR`, clears external
virtual/Conda environment selection and preserves the caller's working directory.
Relative files opened by an absolute-path script still resolve from that directory
unless the script explicitly chooses another location. `isaaclab.sh` and
`isaaclab -i` are not needed for this packaged runtime.

## Teleoperation and viewers

Keyboard teleoperation needs an explicit task. For example:

```bash
nix develop --command isaaclab teleop run \
  --task IsaacContrib-Stack-Cube-Franka-IK-Rel \
  --viz kit --num_envs 1 --teleop_device keyboard
```

The default environment includes the upstream teleop and Mimic source modules
needed by that entry point and task configurations. The complete XR/CloudXR and
Mimic dataset-generation dependency extras are not selected or verified.

The H1 locomotion demo defaults to Newton MuJoCo Warp physics and the Newton RTX
viewer. The package includes the upstream `ovrtx` extra needed by that default:

```bash
cd "$(isaaclab-workspace)"
isaaclab -p examples/demos/h1_locomotion.py --num_envs 1 --max_steps 300
```

Select both physics and viewer to run the same demo with Isaac Sim PhysX and Kit:

```bash
isaaclab -p examples/demos/h1_locomotion.py \
  --physics isaacsim_physx --viz kit --num_envs 1 --max_steps 300
```

`--viz newton_gl` selects the OpenGL viewer instead of RTX. `--viz none` disables
the viewer for a headless run; this snapshot does not accept the old `--headless`
launcher flag.

Newton-compatible scripts can select `--viz newton_gl` (the Newton GL viewer).
For example, a bounded Cartpole run can select Newton physics explicitly:

```bash
cd "$(isaaclab-workspace)"
isaaclab zero_agent \
  --task Isaac-Cartpole-Direct --num_envs 1 --max_steps 300 \
  --viz newton_gl physics=newton_mjwarp
```

## Writable source and runtime state

`ISAAC_LAB_DIR` names a persistent source workspace, initialized automatically at:

```text
${XDG_DATA_HOME:-$HOME/.local/share}/isaaclab/workspaces/<source-derivation-name>
```

Set `ISAACLAB_WORKSPACE` to choose an exact alternative directory.
`isaaclab-workspace` initializes and prints the active path. Initialization is
locked and atomic, preserves existing edits, and rejects directories belonging
to another source identity. Only source is copied: Isaac Sim, Python and Python
dependencies remain in the Nix store. The upstream Python and `.kit` files stay
unpatched. The installed `AGENTS.md`, `skills/` and relative provider aliases are
available in both the derivation's `isaaclab/` tree and the writable workspace.

Kit configuration and logs default to
`${XDG_DATA_HOME:-$HOME/.local/share}/isaaclab`; extension caches default to
`${XDG_DATA_HOME:-$HOME/.local/share}/isaacsim/extscache`. The respective overrides
are `ISAACLAB_PORTABLE_ROOT` and `ISAACSIM_EXTSCACHE`.

Source-relative outputs land in the writable workspace. Caller-relative outputs,
including `.pretrained_checkpoints` and training logs, retain upstream behavior.
Run upstream demos from the workspace to keep these outputs outside a repository:

```bash
cd "$(isaaclab-workspace)"
isaaclab -p examples/sensors/cameras.py --viz none
```

An explicit script path into `/nix/store` still names an immutable file. Use the
workspace path for examples that write beside their own script. Project scripts
normally run from their project directory, preserving relative assets and logs.

## Known issues and limitations

- The bare `isaacsim-python isaacsim/smoke.py` run reported RTX initialization
  errors because its default cache was inside the read-only Nix store. Simulation
  time advanced, but that does not verify RTX rendering. The full `isaacsim` app
  started with an explicit writable `--portable-root`; the IsaacLab launcher
  already supplies one. The bare-cache failure remains unresolved.
- The full-app `--/app/quitAfter=120` setting did not stop the December 2 headless
  run before a controlled SIGINT at 370 seconds. Startup and exit succeeded;
  automatic shutdown at the requested limit was not verified.
- The legacy Gym `RecordVideo` / `rgb_array` path does not supply frames from
  this snapshot's `ManagerBasedRLEnv.render()`. Use `VideoRecorderCfg` instead;
  see [headless video recording](VIDEO.md). The upstream writer logs encoding
  failures rather than raising them, so validate the MP4 files even after exit 0.
- H1 reported unavailable CUDA/OpenGL interop and used its upstream copy
  fallback. Cold RTX shader compilation and asset loading can take several
  minutes. SDK `/usr/bin/lscpu`, extension and deprecation warnings remain.

The December 2 OptiX check used NixOS and driver 595.71.05. Cartpole-Camera
completed five training iterations with OptiX and separately with the default
Newton Warp renderer. Windowed launches and input were not tested in that check.
Theia downloaded model assets and code, so it was not an offline training test.
These bounded runs do not establish policy quality, distributed training or
warning-free operation.

### Video verification on December 3, 2026

The recording implementation was tested at
`55e7d07cab7c3d502a74523172d0c723cc8f44df` on NixOS with an RTX PRO 5000 Blackwell
and driver 595.71.05. [Commands and configuration](VIDEO.md) use the packaged
launcher, the shared runtime lock, and bounded headless runs. No package pins,
encoder overrides, or upstream sources changed.

| Sensor renderer | Third-person capture | Result |
| --- | --- | --- |
| Newton Warp, the default | Newton OpenGL | Both MP4 streams verified |
| Newton OptiX | Newton OpenGL | Both MP4 streams verified |
| Isaac Sim RTX with PhysX | Kit | Both MP4 streams verified |

Each example ran 125 environment steps and exited 0. `ffprobe` counted 60 H.264
frames at 30 fps and 2.0 seconds per stream. Sensor images were 256 × 256;
third-person images were 640 × 480. Full software decoding exited 0. Sampled
frames showed motion. Newton's sensor images had low-contrast, simplified shading;
Kit used different materials and lighting. This is not a pixel-parity or speed test.
Sensor-only capture and the default invocation in a fresh directory also passed.

The official recorder tutorial, example 2 with one environment and its default
RTX renderer, exited 0 and produced 100 frames at 256 × 256, 30 fps, and 3.333 seconds.
Official Cartpole-Camera `zero_agent` recording passed with default Warp and OptiX,
each producing 120 frames at 96 × 96, 60 fps, and 2.0 seconds. Both builds, the
GPU-free flake checks, and the Lab GPU smoke passed. The full headless Sim app
exited 0 after a temporary script posted quit after 120 updates, with
`--/app/file/ignoreUnsavedOnExit=true`; this does not verify `/app/quitAfter`.

The bare Sim smoke exited 0 and advanced time by two seconds, but still logged the
read-only-cache and RTX initialization failures listed above. This blocks an
unrestricted runtime-verification claim. An exploratory OVRTX third-person capture
encoded but was too dark to recommend, so the example does not expose that mode.
Windowed launches, input, cold/offline startup, training with recording, recurring
clip schedules, and retention deletion were not verified. Assets and shader caches
were warm. Kit is deprecated upstream in 3.1, with removal announced for 3.2.

## Consumer dependencies

The flake exports `lib.mkIsaacLab` to compose a project-specific environment:

```nix
projectIsaacLab = inputs.isaac-flake.lib.mkIsaacLab {
  inherit system;
  name = "my-project-isaaclab";
  pythonOverrides = [projectPythonOverlay];
  extraDependencies = { my-project = []; };
  constraintProjects = [{ manifest = ./pyproject.toml; extras = []; }];
};
```

`projectPythonOverlay` is a normal pyproject.nix overlay defining the project's
packages and dependencies. It may compose a consumer uv2nix overlay. The package
factory also accepts its arguments through `packages.${system}.isaaclab.override`.
Put `projectIsaacLab` in the consumer's development shell and provide any source
path required by its editable package. The consumer owns its package metadata,
editable source and any environment variables needed to locate that source.

Project dependencies belong in the consumer. Pinocchio's `pin` and `pin-pink`
belong in the base because the upstream IsaacLab manifest requires them. Packages built
for other Python versions belong in their matching environments; they cannot be
added to this Python 3.12 environment. Overlays compose package sets; they do not
reconcile conflicting versions automatically. Run the composed package's
`tests.dependencies` check and its real project workflow before accepting a new
dependency combination.
