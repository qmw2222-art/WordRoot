"""English readings for the lesson voice, with a table of corrections.

The frontend picks one of a word's readings by the part of speech it guesses from the sentence, so
"Does this battery contain lead?" came out with the verb's vowel and "I read before bed." in the past
tense. english_readings.txt lists the words and the sentences to read differently. The sentence a
learner sees and the key of its recording stay as they are. Only what the voice is handed changes.

    python Tools/english_readings.py                    # check the table, list the sentences it changes
    python Tools/english_readings.py --keys             # library keys of those sentences, for a re-render
    python Tools/english_readings.py --keys --since OLD # only what changed since an earlier copy of the table
"""
import argparse
import json
import re
import sys
from pathlib import Path
from typing import Callable, Iterable

HERE = Path(__file__).resolve().parent
TABLE = HERE / "english_readings.txt"
# The frontend's own way of giving a word its phonemes: [word](/phonemes/).
MARK = re.compile(r"\[([^\]]+)\]\(/([^/)]+)/\)")
WORD = re.compile(r"[A-Za-z]+(?:['’\-][A-Za-z]+)*")
Table = tuple[dict[str, str], dict[str, str]]


def load_table(path: Path = TABLE) -> Table:
    """(word → phonemes wherever it stands, sentence → the sentence with its reading marked)."""
    words: dict[str, str] = {}
    sentences: dict[str, str] = {}
    for number, line in enumerate(path.read_text().splitlines(), start=1):
        entry = line.strip()
        if not entry or entry.startswith("#"):
            continue
        where = f"{path.name}:{number}"
        if MARK.search(entry):
            plain = MARK.sub(r"\1", entry)
            if plain in sentences:
                raise ValueError(f"{where}: the sentence is listed twice")
            sentences[plain] = entry
            continue
        fields = entry.split()
        if len(fields) != 2 or not WORD.fullmatch(fields[0]):
            raise ValueError(f"{where}: expected a word and its phonemes, or a sentence with [word](/phonemes/)")
        if fields[0].lower() in words:
            raise ValueError(f"{where}: {fields[0]} is listed twice")
        words[fields[0].lower()] = fields[1]
    return words, sentences


def outside_marks(text: str, change: Callable[[str], str]) -> str:
    """`text` with `change` applied to everything but the marks it already has."""
    pieces, at = [], 0
    for mark in MARK.finditer(text):
        pieces += [change(text[at:mark.start()]), mark.group(0)]
        at = mark.end()
    return "".join(pieces + [change(text[at:])])


def with_table(texts: Iterable[str], readings: dict[str, str], table: Table | None = None) -> tuple[dict[str, str], list[str]]:
    """(`readings` with the table's readings for `texts` added, the table entries no text uses)."""
    words, sentences = load_table() if table is None else table
    texts = set(texts)
    result = dict(readings)
    unused = [marked for plain, marked in sentences.items() if plain not in texts]
    for plain, marked in sentences.items():
        if plain in texts:
            if result.get(plain, marked) != marked:
                raise ValueError(f"The lesson and {TABLE.name} mark different readings in: {plain!r}")
            result[plain] = marked
    for word, phonemes in words.items():
        whole = re.compile(rf"(?<![\w'’\-])({re.escape(word)})(?![\w'’\-])", re.IGNORECASE)
        used = False
        for text in texts:
            current = result.get(text, text)
            marked = outside_marks(current, lambda piece: whole.sub(
                lambda match: f"[{match.group(1)}](/{phonemes}/)", piece))
            if marked != current:
                result[text] = marked
                used = True
        if not used:
            unused.append(word)
    return result, unused


def main() -> int:
    parser = argparse.ArgumentParser(description=__doc__, formatter_class=argparse.RawDescriptionHelpFormatter)
    parser.add_argument("--content", type=Path, default=HERE.parent / "WordRoot" / "Content")
    parser.add_argument("--keys", action="store_true", help="print the library key of every changed sentence, one JSON string a line")
    parser.add_argument("--since", type=Path, help="with --keys: an earlier copy of the table; list only what changed since")
    args = parser.parse_args()

    sys.dont_write_bytecode = True
    sys.path.insert(0, str(HERE))
    import render_lesson_audio as r

    phrases, lesson = r.content_texts(args.content, False)
    texts = [text for text, ipa in phrases if not ipa]
    words, sentences = load_table()
    now, unused = with_table(texts, lesson, (words, sentences))
    before, _ = with_table(texts, lesson, load_table(args.since)) if args.since else (lesson, [])
    changed = sorted(text for text in texts if now.get(text, text) != before.get(text, text))
    problems = [f"no lesson says: {entry}" for entry in unused]
    try:
        from kokoro_onnx.config import DEFAULT_VOCAB
    except ImportError:
        DEFAULT_VOCAB = None
    if DEFAULT_VOCAB is not None:
        for text in texts:
            for word, phonemes in MARK.findall(now.get(text, "")):
                if set(phonemes) - DEFAULT_VOCAB.keys():
                    problems.append(f"the voice has no sound for {sorted(set(phonemes) - DEFAULT_VOCAB.keys())} in {word} /{phonemes}/")

    if args.keys:
        if problems:
            raise SystemExit("\n".join(problems))
        for text in changed:
            print(json.dumps(r.clip_key(r.VOICES[0], text, ""), ensure_ascii=False))
        return 0
    from_table = sorted(text for text in texts if now.get(text, text) != lesson.get(text, text))
    print(f"english: {len(words)} words and {len(sentences)} sentences listed, {len(from_table)} sentences read differently")
    for text in from_table:
        print("  " + now[text])
    print(f"english: {len(problems)} problems")
    for problem in dict.fromkeys(problems):
        print("  - " + problem)
    return 1 if problems else 0


if __name__ == "__main__":
    sys.exit(main())
