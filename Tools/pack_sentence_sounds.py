"""Pack what the iPhone needs to read a lesson sentence itself: its sounds, and how each voice sounds.

    python Tools/pack_sentence_sounds.py --voices voices-v1.0.bin --output WordRoot/Content/SentenceSounds.sqlite

Heart's sentences are recorded. The other voices make theirs on the phone with the same Kokoro model, from
the phonemes this table holds: the phone has no pronunciation dictionary, so a sentence that is not in the
table is read by Heart's recording. Run it after any change to a lesson sentence or to its marked reading,
with the interpreter that has the build dependencies of render_lesson_audio.py.

    python Tools/pack_sentence_sounds.py --check     # does the packed table hold every sentence and voice?
"""
import argparse
import sqlite3
import sys
from pathlib import Path

HERE = Path(__file__).resolve().parent
CONTENT = HERE.parent / "WordRoot" / "Content"
sys.dont_write_bytecode = True
sys.path.insert(0, str(HERE))

STYLE_BYTES = 256 * 4  # one reference style: 256 little-endian floats


def sentences(content: Path) -> tuple[list[str], dict[str, str]]:
    """Every English text without an IPA of its own, and the marked reading of those that have one."""
    import render_lesson_audio as r
    texts, readings = r.collect_texts(content, False)
    return [text for text, ipa in texts if not ipa], readings


def sounds(texts: list[str], readings: dict[str, str]) -> dict[str, bytes]:
    """text → its Kokoro token numbers, one byte each, without the padding at both ends."""
    import unicodedata

    from kokoro_onnx.config import DEFAULT_VOCAB

    import render_lesson_audio as r
    prepared = r.phonemize([(text, r.VOICES[0], readings.get(text, text), "") for text in texts])
    table = {}
    for text, _, [(_, phones, _)] in prepared:
        stray = set(phones) - DEFAULT_VOCAB.keys()
        if not phones or stray:
            raise ValueError(f"The voices cannot read {sorted(stray) or 'an empty text'} in: {text}")
        table[unicodedata.normalize("NFC", text)] = bytes(DEFAULT_VOCAB[phone] for phone in phones)
    return table


def styles(path: Path, voices: tuple[str, ...], rows: int) -> dict[str, bytes]:
    """voice → its reference styles for texts of 0 … rows-1 sounds."""
    import numpy as np
    with np.load(path) as library:
        packed = {voice: library[voice][:rows].astype("<f4").tobytes() for voice in voices}
    if any(len(data) != rows * STYLE_BYTES for data in packed.values()):
        raise ValueError("The voice file has another shape than this Kokoro model expects")
    return packed


def pack(content: Path, voices_file: Path, output: Path) -> None:
    import render_lesson_audio as r
    table = sounds(*sentences(content))
    rows = max(map(len, table.values())) + 1
    partial = output.with_suffix(".partial")
    partial.unlink(missing_ok=True)
    try:
        with sqlite3.connect(partial) as out:
            out.execute("PRAGMA page_size=1024")
            out.execute("CREATE TABLE sentences (text TEXT PRIMARY KEY, sounds BLOB NOT NULL) WITHOUT ROWID")
            out.execute("CREATE TABLE styles (voice TEXT PRIMARY KEY, rows BLOB NOT NULL)")
            out.executemany("INSERT INTO sentences VALUES (?,?)", sorted(table.items()))
            out.executemany("INSERT INTO styles VALUES (?,?)", styles(voices_file, r.VOICES[1:], rows).items())
        partial.replace(output)
    finally:
        partial.unlink(missing_ok=True)
    print(f"{output}: {len(table)} sentences, longest {rows - 1} sounds, {len(r.VOICES) - 1} voices, "
          f"{output.stat().st_size / 1e6:.1f} MB")


def problems(content: Path, packed: Path) -> list[str]:
    """What the packed table lacks. This cannot see a changed reading, only a missing sentence or voice."""
    import unicodedata

    import render_lesson_audio as r
    with sqlite3.connect(f"file:{packed}?mode=ro", uri=True) as source:
        have = {text for text, in source.execute("SELECT text FROM sentences")}
        voices = {voice for voice, in source.execute("SELECT voice FROM styles")}
    missing = [text for text in sentences(content)[0] if unicodedata.normalize("NFC", text) not in have]
    return [f"no sounds for: {text}" for text in missing] + [f"no style of {voice}" for voice in r.VOICES[1:] if voice not in voices]


def main() -> int:
    parser = argparse.ArgumentParser(description=__doc__, formatter_class=argparse.RawDescriptionHelpFormatter)
    parser.add_argument("--content", type=Path, default=CONTENT)
    parser.add_argument("--voices", type=Path, help="Kokoro's voices-v1.0.bin")
    parser.add_argument("--output", type=Path, default=CONTENT / "SentenceSounds.sqlite")
    parser.add_argument("--check", action="store_true", help="only look for sentences and voices the table lacks")
    args = parser.parse_args()
    if not args.check:
        if not args.voices:
            parser.error("--voices is needed to pack the table")
        pack(args.content, args.voices, args.output)
    found = problems(args.content, args.output)
    for problem in found[:20]:
        print("  - " + problem)
    print(f"sentence sounds: {len(found)} problems")
    return 1 if found else 0


if __name__ == "__main__":
    sys.exit(main())
