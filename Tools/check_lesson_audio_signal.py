"""Measure every lesson recording without playing it: is something there, how loud, how much silence around it.

    python Tools/check_lesson_audio_signal.py                       # the library the app ships
    python Tools/check_lesson_audio_signal.py --report signal.jsonl # also write the measurements, one clip a line

check_lesson_audio.py says whether a recording exists. This says whether it can be listened to: it
decodes, it holds speech, it is not clipped, it is about as loud as the others, and the learner does
not wait through silence before it starts. It cannot tell whether the words are right. For that see
hear_lesson_audio.py.

Needs numpy and ffmpeg. The whole library takes a few minutes.
"""
import argparse
import json
import sqlite3
import subprocess
import sys
from concurrent.futures import ProcessPoolExecutor
from pathlib import Path
from statistics import median
from typing import Iterator

HERE = Path(__file__).resolve().parent
SEPARATOR = "\x1f"
RATE = 24_000
# Below this a sample counts as silence.
AUDIBLE = 0.004
# The voices are levelled to about -20.4 dB. Citation words recorded on their own run up to 7 dB above.
QUIETEST_DB = -24.0
LOUDEST_DB = -13.0
# The renderer holds 0.86. MP3 coding adds a little overshoot.
PEAK_LIMIT = 0.98
SHORTEST_SECONDS = 0.12
LONGEST_LEAD_SECONDS = 0.6
LONGEST_TRAIL_SECONDS = 0.8


def measure(row: tuple[str, bytes]) -> dict:
    """The measurements of one clip, with the "problems" they amount to."""
    import numpy as np
    key, blob = row
    result: dict = {"key": key, "problems": []}
    decoded = subprocess.run(
        ["ffmpeg", "-v", "error", "-i", "pipe:0", "-f", "f32le", "-ar", str(RATE), "-ac", "1", "pipe:1"],
        input=blob, capture_output=True)
    if decoded.returncode != 0:
        return result | {"problems": ["does not decode: " + decoded.stderr.decode(errors="replace").strip()[:120]]}
    samples = np.frombuffer(decoded.stdout, dtype="<f4")
    magnitude = np.abs(samples)
    audible = np.flatnonzero(magnitude > AUDIBLE)
    result["seconds"] = round(len(samples) / RATE, 3)
    if len(audible) == 0:
        return result | {"problems": ["holds no sound"]}
    first, last = int(audible[0]), int(audible[-1])
    speech = samples[first:last + 1]
    result |= {
        "speech_seconds": round(len(speech) / RATE, 3),
        "level_db": round(float(20 * np.log10(np.sqrt(np.mean(np.square(speech))) + 1e-12)), 2),
        "peak": round(float(magnitude.max()), 4),
        "lead": round(first / RATE, 3),
        "trail": round((len(samples) - 1 - last) / RATE, 3),
    }
    checks = [
        (result["speech_seconds"] < SHORTEST_SECONDS, f"holds {result['speech_seconds']} s of sound"),
        (result["level_db"] < QUIETEST_DB, f"is quiet: {result['level_db']} dB"),
        (result["level_db"] > LOUDEST_DB, f"is loud: {result['level_db']} dB"),
        (result["peak"] > PEAK_LIMIT, f"is clipped: peak {result['peak']}"),
        (result["lead"] > LONGEST_LEAD_SECONDS, f"starts after {result['lead']} s of silence"),
        (result["trail"] > LONGEST_TRAIL_SECONDS, f"ends with {result['trail']} s of silence"),
    ]
    return result | {"problems": [message for failed, message in checks if failed]}


def clips(library: Path) -> Iterator[tuple[str, bytes]]:
    with sqlite3.connect(f"file:{library}?mode=ro", uri=True) as database:
        yield from database.execute("SELECT key, mp3 FROM clips ORDER BY key")


def main() -> int:
    parser = argparse.ArgumentParser(description=__doc__, formatter_class=argparse.RawDescriptionHelpFormatter)
    parser.add_argument("--library", type=Path, default=HERE.parent / "WordRoot" / "Content" / "LessonAudio.sqlite")
    parser.add_argument("--report", type=Path, help="write the measurements here, one JSON object a line")
    parser.add_argument("--workers", type=int, default=8)
    args = parser.parse_args()

    with ProcessPoolExecutor(max_workers=args.workers) as pool:
        measured = list(pool.map(measure, clips(args.library), chunksize=40))
    if args.report:
        args.report.write_text("".join(json.dumps(clip, ensure_ascii=False) + "\n" for clip in measured))
    voices = sorted({clip["key"].split(SEPARATOR)[0] for clip in measured})
    for voice in voices:
        levels = [clip["level_db"] for clip in measured if clip["key"].split(SEPARATOR)[0] == voice and "level_db" in clip]
        if levels:
            print(f"signal: {voice} {len(levels)} clips, level {min(levels)} to {max(levels)} dB, median {median(levels):.2f} dB")
    problems = [(clip["key"], problem) for clip in measured for problem in clip["problems"]]
    print(f"signal: {len(measured)} clips measured, {len(problems)} problems")
    for key, problem in problems:
        print(f"  - {key.replace(SEPARATOR, ' | ')}: {problem}")
    return 1 if problems else 0


if __name__ == "__main__":
    sys.exit(main())
