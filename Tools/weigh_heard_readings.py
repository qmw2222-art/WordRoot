"""Weigh two written forms of a word against a recording: which one does the sound support? Nothing is played.

    python Tools/weigh_heard_readings.py --before old.sqlite --after WordRoot/Content/LessonAudio.sqlite

A corrected homograph cannot be checked by transcription: the recogniser writes "read" for /rid/ and
for /rɛd/ alike, and in Mandarin it writes the character that fits the sentence whatever the tone
was. So this check asks another question. For each pair in heard_reading_pairs.json it scores the
sentence twice against the recording, once with a spelling that can only be the reading asked for
("reed") and once with one that can only be the other ("red"), and takes the difference. That
difference also holds the recogniser's taste for the likelier sentence, so it is taken on two
recordings of the same sentence: the one from before the reading was corrected and the one after.
The taste is the same in both and drops out. What is left is how far the sound moved towards the
reading asked for.

Two recordings of the same speech at another level differ by about 0.3. The corrections of
27 December 2026 moved by 1.7 to 9.5. A pair that moves by less than 1 is reported as a problem.

A change of stress alone (the verb "export") has no spelling of its own and cannot be weighed here.

Needs mlx-whisper (Apple silicon) and ffmpeg. The model is read from the local Hugging Face cache.
"""
import argparse
import json
import os
import re
import sqlite3
import sys
import unicodedata
from pathlib import Path
from typing import Any

from hear_lesson_audio import MANDARIN, SEPARATOR, decode

HERE = Path(__file__).resolve().parent
# Below this the move is too close to the difference between two recordings of the same speech.
CLEAR_MOVE = 1.0
WINDOW_SECONDS = 30
RATE = 16_000


def place(pair: dict[str, str]) -> re.Pattern[str]:
    """Where the word stands in its sentence: as a whole word in English ("read", not the start of "ready")."""
    word = re.escape(pair["word"])
    return re.compile(word if pair["voice"] == MANDARIN else rf"(?<![\w'’]){word}(?![\w'’])")


def written(pair: dict[str, str], form: str) -> str:
    """The sentence with the word spelled as `form` (toward or away) says."""
    return place(pair).sub(lambda _: pair[form], pair["text"])


def pairs(path: Path) -> list[dict[str, str]]:
    """The pairs to weigh; each names a sentence, the word in it and the two spellings."""
    listed = json.loads(path.read_text())
    if not listed:
        raise SystemExit(f"{path} lists no pairs")
    for pair in listed:
        absent = [field for field in ("voice", "text", "word", "toward", "away") if not pair.get(field)]
        if absent:
            raise SystemExit(f"A pair in {path} lacks {absent}: {pair!r}")
        if len(place(pair).findall(pair["text"])) != 1:
            raise SystemExit(f"{pair['word']!r} must stand exactly once in {pair['text']!r}")
        if pair["toward"] == pair["away"]:
            raise SystemExit(f"The two spellings of {pair['word']!r} are the same")
    return listed


def recording(library: sqlite3.Connection, pair: dict[str, str]) -> bytes:
    key = unicodedata.normalize("NFC", SEPARATOR.join((pair["voice"], "", pair["text"])))
    row = library.execute("SELECT mp3 FROM clips WHERE key=?", (key,)).fetchone()
    if row is None:
        raise SystemExit(f"A library has no recording of {pair['text']!r} by {pair['voice']}")
    return row[0]


class Recogniser:
    """Whisper, asked how likely a given text is for a recording rather than what it hears."""

    def __init__(self, name: str) -> None:
        import mlx.core as mx
        from mlx_whisper.load_models import load_model
        self.mx = mx
        self.model = load_model(name, dtype=mx.float16)

    def heard(self, blob: bytes) -> Any:
        from mlx_whisper.audio import N_FRAMES, N_SAMPLES, log_mel_spectrogram, pad_or_trim
        audio = decode(blob)
        if len(audio) > WINDOW_SECONDS * RATE:
            raise SystemExit(f"A recording of {len(audio) / RATE:.0f} s does not fit the recogniser's {WINDOW_SECONDS} s window")
        mel = log_mel_spectrogram(audio, n_mels=self.model.dims.n_mels, padding=N_SAMPLES)
        return self.model.embed_audio(pad_or_trim(mel, N_FRAMES, axis=-2).astype(self.mx.float16)[None])

    def score(self, heard: Any, text: str, mandarin: bool) -> float:
        """log P(text | recording), every token given the ones before it."""
        from mlx_whisper.tokenizer import get_tokenizer
        tokenizer = get_tokenizer(self.model.is_multilingual, num_languages=self.model.num_languages,
                                  language="zh" if mandarin else "en", task="transcribe")
        start = list(tokenizer.sot_sequence_including_notimestamps)
        tokens = tokenizer.encode(text.strip() if mandarin else " " + text.strip()) + [tokenizer.eot]
        logits = self.model.logits(self.mx.array([start + tokens[:-1]]), heard).astype(self.mx.float32)
        likelihood = logits - self.mx.logsumexp(logits, axis=-1, keepdims=True)
        return sum(float(likelihood[0, len(start) - 1 + index, token]) for index, token in enumerate(tokens))

    def lean(self, blob: bytes, pair: dict[str, str]) -> float:
        """How much more the recording supports the spelling asked for than the other one."""
        heard, mandarin = self.heard(blob), pair["voice"] == MANDARIN
        return self.score(heard, written(pair, "toward"), mandarin) - self.score(heard, written(pair, "away"), mandarin)


def main() -> int:
    parser = argparse.ArgumentParser(description=__doc__, formatter_class=argparse.RawDescriptionHelpFormatter)
    parser.add_argument("--before", type=Path, required=True, help="the library from before the readings were corrected")
    parser.add_argument("--after", type=Path, default=HERE.parent / "WordRoot" / "Content" / "LessonAudio.sqlite")
    parser.add_argument("--pairs", type=Path, default=HERE / "heard_reading_pairs.json")
    parser.add_argument("--model", default="mlx-community/whisper-large-v3-turbo")
    args = parser.parse_args()

    listed = pairs(args.pairs)
    os.environ.setdefault("HF_HUB_OFFLINE", "1")
    recogniser = Recogniser(args.model)
    problems = 0
    with sqlite3.connect(f"file:{args.before}?mode=ro", uri=True) as before, \
            sqlite3.connect(f"file:{args.after}?mode=ro", uri=True) as after:
        for pair in listed:
            old, new = recording(before, pair), recording(after, pair)
            moved = recogniser.lean(new, pair) - recogniser.lean(old, pair)
            unclear = moved < CLEAR_MOVE
            problems += unclear
            note = "the same recording in both libraries" if old == new else "moved too little" if unclear else ""
            print(f"{moved:+6.2f}  {pair['word']} → {pair['toward']}, not {pair['away']} | {pair['text'][:60]}"
                  + (f"  ← {note}" if unclear else ""), flush=True)
    print(f"weigh: {len(listed)} pairs, {len(listed) - problems} moved towards the reading asked for, {problems} problems")
    return 1 if problems else 0


if __name__ == "__main__":
    sys.exit(main())
