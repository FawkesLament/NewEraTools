# /// script
# requires-python = ">=3.10"
# dependencies = ["imageio-ffmpeg"]
# ///
"""Trim leading/trailing silence from countdown MP3s and encode as OGG Vorbis.

WoW's PlaySoundFile plays .ogg natively without MP3 encoder-delay padding.
Run with:
    uv run media/audio/raw/trim_countdown_audio.py
or pass explicit audio files to convert:
    uv run media/audio/raw/trim_countdown_audio.py media/audio/enUS_three.mp3
"""

from __future__ import annotations

import argparse
import os
import re
import shutil
import subprocess
import sys

DEFAULT_SOURCES = (
    "zhCN_five.mp3",
    "zhCN_four.mp3",
    "zhCN_three.mp3",
    "zhCN_two.mp3",
    "zhCN_one.mp3",
    "zhCN_go.mp3",
)

DEFAULT_THRESHOLD_DB = -40.0
DEFAULT_START_PAD_SEC = 0.01
DEFAULT_END_PAD_SEC = 0.03
DEFAULT_VORBIS_QUALITY = 5

DURATION_RE = re.compile(r"Duration:\s*(\d+):(\d+):(\d+(?:\.\d+)?)")
SILENCE_START_RE = re.compile(r"silence_start:\s*([0-9.]+)")
SILENCE_END_RE = re.compile(r"silence_end:\s*([0-9.]+)")


def find_ffmpeg() -> str:
    system_ffmpeg = shutil.which("ffmpeg")
    if system_ffmpeg:
        return system_ffmpeg
    try:
        import imageio_ffmpeg  # type: ignore[import-not-found]

        return imageio_ffmpeg.get_ffmpeg_exe()
    except ImportError as exc:
        raise RuntimeError(
            "ffmpeg not found on PATH and imageio-ffmpeg is not installed. "
            "Run with `uv run media/audio/raw/trim_countdown_audio.py`."
        ) from exc


def probe_duration_and_leading_silence(
    ffmpeg: str, path: str, threshold_db: float
) -> tuple[float | None, float]:
    cmd = [
        ffmpeg,
        "-hide_banner",
        "-i",
        path,
        "-af",
        f"silencedetect=noise={threshold_db}dB:d=0.01",
        "-f",
        "null",
        "-",
    ]
    result = subprocess.run(cmd, capture_output=True, text=True, check=False)
    stderr = result.stderr

    duration: float | None = None
    dur_match = DURATION_RE.search(stderr)
    if dur_match:
        hours, mins, secs = dur_match.groups()
        duration = int(hours) * 3600 + int(mins) * 60 + float(secs)

    # Check if silence starts at the very beginning (<= 0.01s).
    leading = 0.0
    starts = [float(m.group(1)) for m in SILENCE_START_RE.finditer(stderr)]
    ends = [float(m.group(1)) for m in SILENCE_END_RE.finditer(stderr)]
    if starts and starts[0] <= 0.01 and ends:
        leading = ends[0]
    return duration, leading


def convert_file(
    ffmpeg: str,
    src_path: str,
    threshold_db: float,
    start_pad: float,
    end_pad: float,
    quality: int,
) -> str:
    dest_path = os.path.splitext(src_path)[0] + ".ogg"
    before_dur, leading_silence = probe_duration_and_leading_silence(
        ffmpeg, src_path, threshold_db
    )

    # Trim leading silence, then reverse -> trim trailing silence -> reverse back.
    # Keep a tiny pad on both ends so attacks/decays are not clipped.
    trim_start = (
        f"silenceremove=start_periods=1:start_duration=0:"
        f"start_threshold={threshold_db}dB:start_silence={start_pad}"
    )
    trim_end = (
        f"areverse,"
        f"silenceremove=start_periods=1:start_duration=0:"
        f"start_threshold={threshold_db}dB:start_silence={end_pad},"
        f"areverse"
    )
    audio_filter = f"{trim_start},{trim_end}"

    cmd = [
        ffmpeg,
        "-hide_banner",
        "-loglevel",
        "error",
        "-y",
        "-i",
        src_path,
        "-af",
        audio_filter,
        "-c:a",
        "libvorbis",
        "-q:a",
        str(quality),
        dest_path,
    ]
    subprocess.run(cmd, check=True)

    after_dur, after_leading = probe_duration_and_leading_silence(
        ffmpeg, dest_path, threshold_db
    )
    before_str = f"{before_dur:.3f}s" if before_dur is not None else "?"
    after_str = f"{after_dur:.3f}s" if after_dur is not None else "?"
    print(
        f"{os.path.basename(src_path)} -> {os.path.basename(dest_path)} | "
        f"duration: {before_str} -> {after_str} | "
        f"leading silence: {leading_silence:.3f}s -> {after_leading:.3f}s"
    )
    return dest_path


def main() -> int:
    parser = argparse.ArgumentParser(
        description="Trim silence from countdown MP3s and convert to OGG Vorbis."
    )
    parser.add_argument(
        "files",
        nargs="*",
        help="Optional audio files to convert (defaults to zhCN countdown MP3s).",
    )
    parser.add_argument(
        "--threshold-db",
        type=float,
        default=DEFAULT_THRESHOLD_DB,
        help=f"Silence threshold in dB (default: {DEFAULT_THRESHOLD_DB}).",
    )
    parser.add_argument(
        "--start-pad",
        type=float,
        default=DEFAULT_START_PAD_SEC,
        help=f"Seconds of silence to keep before speech starts (default: {DEFAULT_START_PAD_SEC}).",
    )
    parser.add_argument(
        "--end-pad",
        type=float,
        default=DEFAULT_END_PAD_SEC,
        help=f"Seconds of silence to keep after speech ends (default: {DEFAULT_END_PAD_SEC}).",
    )
    parser.add_argument(
        "--quality",
        type=int,
        default=DEFAULT_VORBIS_QUALITY,
        help=f"Vorbis quality 0-10 (default: {DEFAULT_VORBIS_QUALITY}).",
    )
    args = parser.parse_args()

    ffmpeg = find_ffmpeg()
    raw_dir = os.path.dirname(os.path.abspath(__file__))
    audio_dir = os.path.normpath(os.path.join(raw_dir, ".."))

    targets = (
        args.files
        if args.files
        else [os.path.join(audio_dir, name) for name in DEFAULT_SOURCES]
    )

    for src in targets:
        if not os.path.exists(src):
            print(f"missing: {src}", file=sys.stderr)
            return 1
        convert_file(
            ffmpeg=ffmpeg,
            src_path=src,
            threshold_db=args.threshold_db,
            start_pad=args.start_pad,
            end_pad=args.end_pad,
            quality=args.quality,
        )
    return 0


if __name__ == "__main__":
    raise SystemExit(main())
