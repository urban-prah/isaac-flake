"""Check the packaged MoviePy/libx264 MP4 path without a simulator or GPU."""

import json
from pathlib import Path
import subprocess
import tempfile

import imageio_ffmpeg
from moviepy.config import get_setting
from moviepy.video.io.ImageSequenceClip import ImageSequenceClip
import numpy as np


with tempfile.TemporaryDirectory() as directory:
    output = Path(directory) / "encoding.mp4"
    frames = [np.full((48, 64, 3), index * 20, dtype=np.uint8) for index in range(12)]
    clip = ImageSequenceClip(frames, fps=6)
    try:
        clip.write_videofile(str(output), codec="libx264", audio=False, logger=None)
    finally:
        clip.close()
    result = json.loads(subprocess.check_output([
        "ffprobe", "-v", "error", "-select_streams", "v:0", "-count_frames",
        "-show_entries", "stream=codec_name,width,height,nb_read_frames,avg_frame_rate,duration",
        "-of", "json", str(output),
    ]))
    stream, = result["streams"]
    assert stream["codec_name"] == "h264", stream
    assert (stream["width"], stream["height"]) == (64, 48), stream
    assert int(stream["nb_read_frames"]) == 12, stream
    assert stream["avg_frame_rate"] == "6/1", stream
    assert abs(float(stream["duration"]) - 2.0) < 0.01, stream
    subprocess.run(["ffmpeg", "-v", "error", "-xerror", "-i", str(output), "-f", "null", "-"], check=True)
    print(json.dumps({
        "imageio_ffmpeg": imageio_ffmpeg.get_ffmpeg_exe(),
        "moviepy_ffmpeg": get_setting("FFMPEG_BINARY"),
        "ffmpeg_version": imageio_ffmpeg.get_ffmpeg_version(),
        "stream": stream,
    }, indent=2))
