"""Write down what a speech recogniser hears in the lesson recordings. Nothing is played.

    python Tools/hear_lesson_audio.py --report heard.jsonl                     # every clip
    python Tools/hear_lesson_audio.py --report heard.jsonl --since old.sqlite   # what is new or recorded again
    python Tools/hear_lesson_audio.py --report heard.jsonl --keys keys.jsonl   # one key a line, as a JSON string

A recording nobody has listened to can still be checked: the recogniser writes down what it hears and
compare_heard_audio.py sets that against the text the voice was asked to read. The recogniser guesses
from context, so it forgives some real slips and invents a few of its own. Read the differences it
reports as places to look, not as verdicts.

The report gains one line per clip and a second run continues where the first one stopped. A clip
that was recorded again since is heard again: a line counts for the audio it was made from. One clip
takes one to two seconds on an M4, so the whole library is a job for a night.

Needs mlx-whisper (Apple silicon) and ffmpeg. The model is read from the local Hugging Face cache.
"""
import argparse
import hashlib
import json
import os
import sqlite3
import subprocess
import sys
from pathlib import Path

HERE = Path(__file__).resolve().parent
MANDARIN = "zf_xiaoxiao"
SEPARATOR = "\x1f"
RATE = 16_000


def decode(blob: bytes) -> "np.ndarray":
    import numpy as np
    raw = subprocess.run(
        ["ffmpeg", "-v", "error", "-i", "pipe:0", "-f", "f32le", "-ar", str(RATE), "-ac", "1", "pipe:1"],
        input=blob, capture_output=True, check=True).stdout
    return np.frombuffer(raw, dtype="<f4")


def digests(library: sqlite3.Connection) -> dict[str, str]:
    """key → SHA-256 of its audio, in key order."""
    return {key: hashlib.sha256(blob).hexdigest() for key, blob in library.execute("SELECT key, mp3 FROM clips ORDER BY key")}


def heard_before(report: Path) -> set[tuple[str, str]]:
    """(key, audio digest) of the clips a report already holds. A run that was stopped can leave half a line: it is cut off."""
    if not report.exists():
        return set()
    written = report.read_bytes()
    if written and not written.endswith(b"\n"):
        written = written[:written.rfind(b"\n") + 1]
        report.write_bytes(written)
    clips = [json.loads(line) for line in written.decode().splitlines() if line.strip()]
    return {(clip["key"], clip.get("audio", "")) for clip in clips}


def wanted(library: sqlite3.Connection, args: argparse.Namespace, done: set[tuple[str, str]]) -> list[tuple[str, str]]:
    """(key, audio digest) of the clips to hear."""
    audio = digests(library)
    keys = list(audio)
    if args.keys:
        listed = {json.loads(line) for line in args.keys.read_text().splitlines() if line.strip()}
        unknown = listed - set(keys)
        if unknown:
            raise SystemExit(f"{len(unknown)} listed keys are not in the library, for example {sorted(unknown)[0]!r}")
        keys = [key for key in keys if key in listed]
    if args.voice:
        keys = [key for key in keys if key.split(SEPARATOR)[0] == args.voice]
    if args.since:
        with sqlite3.connect(f"file:{args.since}?mode=ro", uri=True) as earlier:
            old = digests(earlier)
        keys = [key for key in keys if old.get(key) != audio[key]]
    if args.min_words:
        keys = [key for key in keys if len(key.split(SEPARATOR)[-1].split()) >= args.min_words]
    left = [(key, audio[key]) for key in keys if (key, audio[key]) not in done]
    return left[:args.limit] if args.limit else left


def main() -> int:
    parser = argparse.ArgumentParser(description=__doc__, formatter_class=argparse.RawDescriptionHelpFormatter)
    parser.add_argument("--library", type=Path, default=HERE.parent / "WordRoot" / "Content" / "LessonAudio.sqlite")
    parser.add_argument("--report", type=Path, required=True, help="JSON lines, one per clip; an existing report is continued")
    parser.add_argument("--voice", help="only this voice, for example af_heart or zf_xiaoxiao")
    parser.add_argument("--since", type=Path, help="only clips that this earlier library lacks or holds with other audio")
    parser.add_argument("--keys", type=Path, help="only the clips listed in this file")
    parser.add_argument("--min-words", type=int, default=0, help="skip texts with fewer space-separated words")
    parser.add_argument("--limit", type=int, default=0)
    parser.add_argument("--model", default="mlx-community/whisper-large-v3-turbo")
    args = parser.parse_args()

    os.environ.setdefault("HF_HUB_OFFLINE", "1")
    import mlx_whisper

    done = heard_before(args.report)
    with sqlite3.connect(f"file:{args.library}?mode=ro", uri=True) as library, args.report.open("a") as report:
        keys = wanted(library, args, done)
        print(f"hear: {len(keys)} clips to hear, {len(done)} already in the report", flush=True)
        for index, (key, audio) in enumerate(keys, start=1):
            voice, _, text = key.split(SEPARATOR)
            blob, = library.execute("SELECT mp3 FROM clips WHERE key=?", (key,)).fetchone()
            mandarin = voice == MANDARIN
            heard = mlx_whisper.transcribe(
                decode(blob), path_or_hf_repo=args.model, language="zh" if mandarin else "en",
                initial_prompt="以下是普通话朗读的句子。" if mandarin else None,
                temperature=0.0, condition_on_previous_text=False, verbose=None)["text"].strip()
            report.write(json.dumps({"key": key, "voice": voice, "text": text, "heard": heard, "audio": audio},
                                    ensure_ascii=False) + "\n")
            if index % 100 == 0:
                report.flush()
                print(f"{index}/{len(keys)}", flush=True)
    print("hear: done", flush=True)
    return 0


if __name__ == "__main__":
    sys.exit(main())
