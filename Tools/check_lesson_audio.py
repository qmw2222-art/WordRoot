"""Check the recorded lesson audio against what the lessons ask the voices to say.

    python Tools/check_lesson_audio.py                 # is every requested clip in the two libraries?
    python Tools/check_lesson_audio.py --phonemize     # and can the voices read the missing ones?

A text Heart has no clip of stays silent, and a word another voice has no clip of is read by Heart. This lists
the clips the libraries lack and exits with status 1 when there are any, so a release cannot ship a silent lesson.
The sentences of the other voices are made on the phone: pack_sentence_sounds.py --check looks after those.

With --phonemize the missing texts also go through the render frontend, which needs misaki and
kokoro-onnx but not the model weights. A text the voices cannot read then shows up in seconds, before
a render of several thousand clips is started. Run it with the interpreter that has the build
dependencies of render_lesson_audio.py.
"""
import argparse
import sqlite3
import sys
from pathlib import Path

HERE = Path(__file__).resolve().parent
sys.dont_write_bytecode = True
sys.path.insert(0, str(HERE))
import render_lesson_audio as r  # noqa: E402

# One span of a clip is one pass through the model, which takes at most this many phoneme tokens.
MAX_SPAN_TOKENS = 500


def requested(content):
    """The (public key, voice, spoken text, ipa) list of render_lesson_audio.main()."""
    texts, readings = r.collect_texts(content, False)
    hints = r.coach_readings(content)
    jobs = [(r.clip_key(voice, text, ipa), voice, readings.get(text, text) if not ipa else text, ipa)
            for text, ipa in texts for voice in r.english_voices(text, ipa)]
    jobs += [(r.clip_key(r.MANDARIN, text, ""), r.MANDARIN, text, "") for text in r.coach_texts(content)]
    return jobs, hints


def recorded(library):
    if not library.is_file():
        raise SystemExit(f"{library} is missing")
    if library.stat().st_size < 4096:
        raise SystemExit(f"{library} is a Git LFS pointer, not the library: run `git lfs pull`")
    with sqlite3.connect(f"file:{library}?mode=ro", uri=True) as source:
        return {key for key, in source.execute("SELECT key FROM clips")}


def unreadable(jobs, hints):
    """Problems the render would stop on, found without rendering."""
    from kokoro_onnx.config import DEFAULT_VOCAB
    problems = []
    for key, _, reading in r.phonemize(jobs, hints):
        shown = key.replace("\x1f", " | ")
        for _, tokens, _ in reading:
            stray = sorted(set(tokens) - DEFAULT_VOCAB.keys())
            if not tokens or stray:
                problems.append(f"the voice cannot read {stray or 'an empty span'} in: {shown}")
            elif len(tokens) > MAX_SPAN_TOKENS:
                problems.append(f"a span of {len(tokens)} tokens is too long for one pass: {shown}")
    return problems


def main():
    parser = argparse.ArgumentParser(description=__doc__, formatter_class=argparse.RawDescriptionHelpFormatter)
    parser.add_argument("--content", type=Path, default=HERE.parent / "WordRoot" / "Content")
    parser.add_argument("--library", type=Path, action="append",
                        help="a library to look in, repeatable (default: LessonAudio and WordVoices.sqlite in --content)")
    parser.add_argument("--phonemize", action="store_true", help="run the missing texts through the render frontend")
    parser.add_argument("--list", action="store_true", help="print every missing clip, not only the first twenty")
    args = parser.parse_args()

    jobs, hints = requested(args.content.resolve())
    have = set().union(*map(recorded, args.library or [args.content / name for name in r.LIBRARIES]))
    missing = [job for job in jobs if job[0] not in have]
    print(f"audio: {len(jobs)} clips requested, {len(jobs) - len(missing)} recorded, {len(missing)} missing")
    for key, *_ in missing if args.list else missing[:20]:
        print("  - " + key.replace("\x1f", " | "))
    if len(missing) > 20 and not args.list:
        print(f"  … and {len(missing) - 20} more (--list shows all)")
    if args.phonemize and missing:
        problems = unreadable(missing, hints)
        print(f"audio: {len(problems)} of the missing texts cannot be rendered as written")
        for problem in problems:
            print("  - " + problem)
    return 1 if missing else 0


if __name__ == "__main__":
    sys.exit(main())
