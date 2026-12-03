# Record headless Cartpole video

Use the packaged launcher and `VideoRecorderCfg`, not Gymnasium `RecordVideo`.
The pinned manager-based environment returns `None` from `render()` in `rgb_array` mode.
This example records sensor RGB and a separate third-person view during zero-action
simulation. It does not train a policy or record the model's normalized observations.

## Run the example

Run these commands from the flake checkout. Each run takes the shared runtime lock
and has a ten-minute wall-clock limit. Check RAM, GPU memory, and existing simulator
processes before each run. Do not run alongside a human-launched simulator.

```sh
nix develop --command flock -x "$XDG_RUNTIME_DIR/isaac-runtime-verification.lock" \
	timeout --signal=INT --kill-after=30s 600s \
	isaaclab -p isaaclab/record_video.py --output /tmp/isaac-video-warp
```

The default uses Newton MuJoCo Warp physics, Newton Warp sensor rendering, and a
headless Newton OpenGL third-person view. No native window opens. It runs 125
environment steps, skips five warmup steps, and records the next 120 steps.
With `--frame_stride 2 --fps 30`, expect 60 frames and two seconds per file:

- `camera_0000.mp4`: environment 0's RGB sensor image, 256 × 256.
- `third_person_0000.mp4`: Newton perspective view, requested at 640 × 480.

Select OptiX for the sensor without changing the third-person OpenGL view:

```sh
nix develop --command flock -x "$XDG_RUNTIME_DIR/isaac-runtime-verification.lock" \
	timeout --signal=INT --kill-after=30s 600s \
	isaaclab -p isaaclab/record_video.py renderer=newton_optix \
	--output /tmp/isaac-video-optix
```

Select Kit capture and the Isaac Sim RTX sensor renderer explicitly:

```sh
nix develop --command flock -x "$XDG_RUNTIME_DIR/isaac-runtime-verification.lock" \
	timeout --signal=INT --kill-after=30s 600s \
	isaaclab -p isaaclab/record_video.py --capture kit \
	physics=isaacsim_physx renderer=isaacsim_rtx --output /tmp/isaac-video-kit
```

Use `--capture sensor` to omit the third-person view. `--capture newton_rtx`
selects an OVRTX third-person camera, not an OptiX sensor renderer. That mode needs
the packaged `ovrtx` extra and a kitless physics backend. It is not equivalent to
`renderer=newton_optix` and does not prove that the OpenGL or Kit paths work.
The script always runs headlessly; do not add `--headless`, `--viz`, or `--enable_cameras`.

Change the clip budget with `--max_steps`, `--video_length`, `--frame_stride`, and
`--fps`. `max_steps` must cover the five warmup steps and the full clip.
Playback duration is captured frames divided by `fps`, not wall-clock run time.
Each rerun increments the filename index. The recorder retains two clips per
prefix and deletes older matching clips in the selected directory. Use a fresh
output directory when comparing runs.

## Configure a training environment

The example uses these upstream settings before `launch_simulation` and `gym.make`:

```python
from isaaclab.envs.utils.video_recorder_cfg import VideoRecorderCfg

env_cfg.video_recorders = [
	VideoRecorderCfg(
		source=source,
		output_dir="videos/cartpole",
		output_filename_prefix=prefix,
		video_length=120,
		video_interval=0,
		step_offset=5,
		frame_stride=2,
		fps=30,
		keep_last_n_clips=2,
	)
	for source, prefix in [
		("sensor:tiled_camera:rgb", "camera"),
		("viz:newton", "third_person"),
	]
]
```

The sensor must exist in `env.scene.sensors` and supply `rgb`. Sensor recording
selects environment 0 by default. Use `ImageViewCfg(envs=...)` for a tiled view.
Configure the perspective pose and dimensions on `sim.visualizer_cfgs`, not on
the recorder. The example creates an explicitly headless `VisualizerCfg`.

For recurring training clips, set `video_interval=1000`. Keep separate prefixes
for simultaneous streams. Call `env.close()` in a `finally` block to flush buffered
frames. Frames remain in RAM until a clip closes; short clips limit memory use.
`fps=None` derives playback speed from simulation rate and frame stride. Explicit
`fps=30` sets playback speed even when it differs from simulation time.

For a single stream, the official CLI needs no custom script:

```sh
nix develop --command flock -x "$XDG_RUNTIME_DIR/isaac-runtime-verification.lock" \
	timeout --signal=INT --kill-after=30s 600s \
	isaaclab zero_agent --task Isaac-Cartpole-Camera --num_envs 1 --max_steps 120 \
	--viz none --video sensor:tiled_camera:rgb --video_length 120 --video_interval 0
```

The CLI writes under `logs/zero_agent/Isaac-Cartpole-Camera/videos/play`.
For third-person capture instead, use `--video viz:newton` or `--video viz:kit`.
For bounded training, the same video flags apply to `isaaclab train`; use its
`--max_iterations` budget. A zero-action recording does not verify training.

## Validate each MP4

A zero process exit is insufficient. The pinned recorder logs encoding exceptions
and can finish without a usable file. Probe every stream, then decode every frame:

```sh
nix shell --inputs-from . nixpkgs#ffmpeg-headless --command \
	ffprobe -v error -select_streams v:0 -count_frames \
	-show_entries stream=codec_name,width,height,avg_frame_rate,nb_read_frames,duration \
	-show_entries format=duration -of json /tmp/isaac-video-warp/camera_0000.mp4

nix shell --inputs-from . nixpkgs#ffmpeg-headless --command \
	ffmpeg -v error -xerror -i /tmp/isaac-video-warp/camera_0000.mp4 -f null -
```

Repeat for `third_person_0000.mp4` and each backend directory. Expect H.264, 30/1
frame rate, 60 decoded frames, and 2.0 seconds for the default example. Check the
actual dimensions rather than assuming a requested viewport size took effect.
Inspect extracted frames for a visible cartpole and motion; metadata alone cannot
exclude black, stale, or wrong-camera frames.

```sh
nix shell --inputs-from . nixpkgs#ffmpeg-headless --command \
	ffmpeg -v error -i /tmp/isaac-video-warp/third_person_0000.mp4 \
	-frames:v 1 /tmp/isaac-video-third-person.png
```

## Encoder dependencies

The flake already selects upstream's `video` extra. At the pinned lock this installs
MoviePy 1.0.3, imageio 2.37.2, and imageio-ffmpeg 0.6.0. `VideoRecorder` passes RGB
arrays to `ImageSequenceClip.write_videofile(codec="libx264", audio=False)`.
MoviePy selects imageio's FFmpeg by default. The wheel contains a static Linux
FFmpeg 7.0.2 executable, so it does not need a foreign `/lib64/ld-linux` loader.
It includes software H.264 encoding; NVENC and an audio encoder are not required.
No runtime download or system `ffmpeg` installation should be needed for encoding.

`FFMPEG_BINARY` overrides MoviePy's selection. `IMAGEIO_FFMPEG_EXE` overrides
imageio's selection. Unset both when testing the package default. A consumer that
requires nixpkgs FFmpeg can set either to an absolute Nix store executable path.
Do not add a different Python version's nixpkgs MoviePy into this uv2nix environment.
The pinned nixpkgs imageio-ffmpeg package uses a patched nixpkgs FFmpeg path instead
of the bundled wheel binary; that is a different packaging path, not this package's
current behavior.

The GPU-free `isaaclab-video-encoding` flake check encodes synthetic RGB frames with
the packaged MoviePy, probes the MP4, and decodes it using nixpkgs FFmpeg. This
checks NixOS encoder execution, not scene capture or GPU initialization.

## Verification process

Build `.#isaaclab` and `.#isaacsim` and run `nix flake check` first. Follow `AGENTS.md`
for the full packaged application, both smokes, and official-example runs. Serialize
all GPU commands with the same lock used above. Run the official recorder tutorial
through the packaged launcher as well as this smaller example. In the development
shell, run its sensor-only example without overriding its default RTX renderer:

```sh
flock -x "$XDG_RUNTIME_DIR/isaac-runtime-verification.lock" \
	timeout --signal=INT --kill-after=30s 600s \
	isaaclab -p "$ISAAC_LAB_DIR/scripts/tutorials/07_visualizers/run_video_recording.py" \
	--example 2 --num_envs 1
```

The tutorial runs 115 steps and records 100 steps at 30 fps. Test documented
alternative renderers separately; a successful Warp run cannot verify its RTX default.

Record the exact commit, commands, exit codes, log locations, and MP4 probe results.
Separate source compatibility, CPU encoding, GPU capture, and visual inspection.
A timeout or unresolved startup error is not a runtime-verification pass. Headless
results do not verify windowed launches or input.

## Pinned upstream references

These links cover `968fb369b72b5b17d1d1fc7ad17c834d2bc23ef0`, not current `develop`:

- [Recording guide](https://github.com/isaac-sim/IsaacLab/blob/968fb369b72b5b17d1d1fc7ad17c834d2bc23ef0/docs/source/how-to/record_video.rst)
- [Recorder configuration](https://github.com/isaac-sim/IsaacLab/blob/968fb369b72b5b17d1d1fc7ad17c834d2bc23ef0/source/isaaclab/isaaclab/envs/utils/video_recorder_cfg.py)
- [Recorder and encoder call](https://github.com/isaac-sim/IsaacLab/blob/968fb369b72b5b17d1d1fc7ad17c834d2bc23ef0/source/isaaclab/isaaclab/envs/utils/video_recorder.py)
- [Manager environment render implementation](https://github.com/isaac-sim/IsaacLab/blob/968fb369b72b5b17d1d1fc7ad17c834d2bc23ef0/source/isaaclab/isaaclab/envs/manager_based_rl_env.py)
- [Official bounded recorder tutorial](https://github.com/isaac-sim/IsaacLab/blob/968fb369b72b5b17d1d1fc7ad17c834d2bc23ef0/scripts/tutorials/07_visualizers/run_video_recording.py)
