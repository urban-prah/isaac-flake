"""Record Cartpole camera RGB and a third-person view without opening a window."""

import argparse
import sys
from pathlib import Path

import gymnasium as gym
import torch
import warp as wp

wp.config.enable_backward = False

from isaaclab.app import launch_simulation
from isaaclab.envs.utils.video_recorder_cfg import VideoRecorderCfg
from isaaclab.visualizers import VisualizerCfg, WindowCfg
from isaaclab_visualizers.kit import KitBackendCfg
from isaaclab_visualizers.newton import NewtonGLBackendCfg

import isaaclab_tasks  # noqa: F401
from isaaclab_tasks.utils import resolve_task_config, setup_preset_cli


parser = argparse.ArgumentParser(description=__doc__)
parser.add_argument("--output", type=Path, default=Path("videos/cartpole"))
parser.add_argument("--max_steps", type=int, default=125)
parser.add_argument("--video_length", type=int, default=120, help="Environment steps per clip.")
parser.add_argument("--frame_stride", type=int, default=2)
parser.add_argument("--fps", type=int, default=30, help="Playback rate, independent of simulation speed.")
parser.add_argument("--capture", choices=("newton_gl", "newton_rtx", "kit", "sensor"), default="newton_gl")
args, overrides = setup_preset_cli(parser)
if min(args.max_steps, args.video_length, args.frame_stride, args.fps) < 1:
    parser.error("Step counts, frame_stride, and fps must be positive.")
if args.video_length < args.frame_stride:
    parser.error("video_length must allow at least one captured frame.")
if args.max_steps < 5 + args.video_length:
    parser.error("max_steps must cover the 5-step warmup and the complete clip.")
# This example is always headless. Use renderer= and physics= presets, not --viz.
sys.argv = [sys.argv[0]]
task = "Isaac-Cartpole-Camera"
env_cfg, _ = resolve_task_config(task, "", overrides=overrides)
env_cfg.seed = 42
env_cfg.scene.num_envs = 1
env_cfg.scene.tiled_camera.width = 256
env_cfg.scene.tiled_camera.height = 256
sources = [("sensor:tiled_camera:rgb", "camera")]
env_cfg.sim.visualizer_cfgs = []
if args.capture != "sensor":
    backend = (
        KitBackendCfg() if args.capture == "kit"
        else NewtonGLBackendCfg(initial_renderer="rtx" if args.capture == "newton_rtx" else "opengl")
    )
    env_cfg.sim.visualizer_cfgs = [
        VisualizerCfg(
            backend=backend,
            headless=True,
            eye=(4.0, -6.0, 3.0),
            lookat=(0.0, 0.0, 1.0),
            window=WindowCfg(size=(640, 480)),
        )
    ]
    sources.append(("viz:kit" if args.capture == "kit" else "viz:newton", "third_person"))

env_cfg.video_recorders = [
    VideoRecorderCfg(
        source=source,
        output_dir=str(args.output.resolve()),
        output_filename_prefix=prefix,
        video_length=args.video_length,
        video_interval=0,
        step_offset=5,
        frame_stride=args.frame_stride,
        fps=args.fps,
        keep_last_n_clips=2,
    )
    for source, prefix in sources
]

with launch_simulation(env_cfg, {"headless": True}):
    print(f"Sensor renderer: {env_cfg.scene.tiled_camera.renderer_cfg.renderer_type}", flush=True)
    env = gym.make(task, cfg=env_cfg)
    try:
        env.reset(seed=42)
        actions = torch.zeros(env.action_space.shape, device=env.unwrapped.device)
        for _ in range(args.max_steps):
            with torch.inference_mode():
                env.step(actions)
        print(f"Completed {args.max_steps} steps; inspect MP4 files in {args.output.resolve()}", flush=True)
    finally:
        # Flush partial clips on exceptions too. The upstream writer logs encoding
        # errors instead of raising them, so a zero exit alone does not prove capture.
        env.close()
