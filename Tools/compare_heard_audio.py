"""Set what the recogniser heard in the lesson recordings against the text the voice was asked to read.

    python Tools/compare_heard_audio.py heard.jsonl                 # the clips heard differently
    python Tools/compare_heard_audio.py heard.jsonl --written       # also those that differ only in how it is written
    python Tools/compare_heard_audio.py heard.jsonl --library LessonAudio.sqlite    # only what that library holds now

heard.jsonl comes from hear_lesson_audio.py. An English clip counts as read as written when the words
agree once numbers, spacing and spelling habits are put aside ("sixty" and "60", "all right" and
"alright"). A Mandarin clip does when the recogniser wrote the same characters, or other characters
with the syllables and tones the voice was asked for: the readings of mandarin_readings.py, table
included. English inside a Mandarin line is not compared.

The differences are places to look, not verdicts. The recogniser guesses from context: it drops a
final "-ed" before a consonant, hears "this" as "the", and writes the character that fits the
sentence even when the tone was wrong. A word that one clip gets wrong and others get right is the
kind of finding to act on.

English needs nothing beyond Python. Mandarin needs the packages of the recording tools (misaki,
cn2an, jieba, pypinyin) and opencc.
"""
import argparse
import difflib
import hashlib
import json
import re
import sqlite3
import sys
import unicodedata
from functools import lru_cache
from pathlib import Path

HERE = Path(__file__).resolve().parent
MANDARIN = "zf_xiaoxiao"
UNITS = {word: value for value, word in enumerate(
    "zero one two three four five six seven eight nine ten eleven twelve thirteen fourteen fifteen sixteen "
    "seventeen eighteen nineteen".split())}
TENS = {word: (index + 2) * 10 for index, word in enumerate("twenty thirty forty fifty sixty seventy eighty ninety".split())}
# "second" is left out: it is a stretch of time far more often than a place in a row.
ORDINALS = {"first": 1, "third": 3, "fourth": 4, "fifth": 5, "sixth": 6, "seventh": 7, "eighth": 8,
            "ninth": 9, "tenth": 10, "eleventh": 11, "twelfth": 12, "twentieth": 20, "thirtieth": 30}
SCALES = {"hundred": 100, "thousand": 1_000, "million": 1_000_000, "billion": 1_000_000_000}
MONEY = re.compile(r"\$\s?(\d+)(?:\.(\d+))?(?:\s(hundred|thousand|million|billion)\b)?")
# Stands where the sentence has a comma or a stop, so that "two, three" does not become 23.
BREAK = "|"
# Words the recogniser writes in more than one way.
SPELLINGS = {"alright": "all right", "okay": "ok", "doctor": "dr", "mister": "mr", "missus": "mrs",
             "cannot": "can not", "dollar": "dollars", "cancelled": "canceled", "travelled": "traveled",
             "colour": "color", "favourite": "favorite", "centre": "center", "grey": "gray",
             "neighbour": "neighbor", "theatre": "theater", "programme": "program"}
HAN_RUN = re.compile(r"[\u4e00-\u9fff]+")


def unaccented(text: str) -> str:
    """café as cafe: the recogniser writes the accent whether or not the lesson does."""
    return "".join(mark for mark in unicodedata.normalize("NFD", text) if not unicodedata.combining(mark))


def plain_words(text: str) -> list[str]:
    return re.sub(r"[^a-z0-9' ]", " ", unaccented(text).lower().replace("’", "'")).split()


def money(amount: re.Match) -> str:
    whole, part, scale = amount.groups()
    if scale:
        return f"{whole}{'.' + part if part else ''} {scale} dollars"       # $2 million is 2 million dollars
    if part and len(part) == 2:
        return f"{whole} dollars and {int(part)} cents"                     # $3.50, which is not 350 dollars
    return f"{whole}{'.' + part if part else ''} dollars"


def english_words(text: str) -> list[str]:
    """The words of a sentence with numbers as digits and the recogniser's spelling habits removed."""
    text = unaccented(text).lower().replace("’", "'").replace("−", "-")
    text = re.sub(r"(?<=\d),(?=\d{3}\b)", "", text)                  # 4,000 is 4000
    text = MONEY.sub(money, text)
    text = re.sub(r"(?<![\w.])-(?=\d)", " minus ", text)              # -5 is minus five
    text = re.sub(r"(?<=\d)\s?%", " percent", text)
    text = re.sub(r"\b(\d{1,2})\.(\d{2})\b", r"\1 \2", text)         # 7.45 is the time 7:45
    text = re.sub(r"(?<=\d)\.(?=\d)", " point ", text)               # 2.5 is two point five
    text = re.sub(r"(?<=\b[a-z])\.(?=[a-z]\b)", "", text)           # a.m. is am
    text = re.sub(r"\b2nd\b", "second", text)
    text = re.sub(r"(?<=\d)(st|nd|rd|th)\b", "th", text)            # 3rd is 3th, as "third" will be
    text = re.sub(r"[,;!?]|\.(?=\s|$)", f" {BREAK} ", text)
    words = " ".join(SPELLINGS.get(word, word) for word in re.sub(r"[^a-z0-9'| ]", " ", text).split()).split()
    result: list[str] = []
    number: int | None = None      # the number being built from words
    total = 0                      # its part above the last "thousand"

    def close(ending: str = "") -> None:
        nonlocal number, total
        if number is not None:
            result.append(str(total + number) + ending)
        number, total = None, 0

    for index, word in enumerate(words):
        value = UNITS.get(word, TENS.get(word, ORDINALS.get(word)))
        if value == 0:
            close()
            result.append("0")
        elif value is not None:
            fits = number is not None and (
                number % 100 == 0 if value >= 10 else number % 10 == 0 and number % 100 != 10)
            if not fits:
                close()
                number = 0
            number += value
            if word in ORDINALS:
                close("th")
        elif word in SCALES:
            if number is None and result and result[-1] in ("a", "an"):
                result.pop()
            elif number is None and result and result[-1].isdigit():
                number = int(result.pop())                          # "2 million"
            amount = number or 1
            if word == "hundred":
                number = amount * 100
            else:
                total, number = total + amount * SCALES[word], 0
        elif word == "and" and number is not None and number % 100 == 0 and (number or total) and (
                index + 1 < len(words) and (words[index + 1] in UNITS or words[index + 1] in TENS)):
            continue
        else:
            close()
            result.append(word)
    close()
    joined: list[str] = []
    for word in result:            # 8:20 and "eight twenty" are both 820
        if word.isdigit() and joined and joined[-1].isdigit():
            joined[-1] += word
        else:
            joined.append(word)
    return [word for word in joined if word != BREAK]


def english_differences(text: str, heard: str) -> list[str]:
    asked, sounds = english_words(text), english_words(heard)
    found = []
    for tag, a1, a2, b1, b2 in difflib.SequenceMatcher(a=asked, b=sounds, autojunk=False).get_opcodes():
        glued = "".join(asked[a1:a2]) == "".join(sounds[b1:b2])                    # "short list" is "shortlist"
        figures = any(word.isdigit() for word in asked[a1:a2] + sounds[b1:b2])     # but "2, 3" is not 23
        if tag != "equal" and (figures or not glued):
            found.append(f"{' '.join(asked[a1:a2]) or '∅'} → {' '.join(sounds[b1:b2]) or '∅'}")
    return found


@lru_cache(maxsize=1)
def coach(content: Path) -> "Callable[[str], list[tuple[str, str]]]":
    """line → (character, syllable asked for) for the Chinese characters the Mandarin voice reads in it."""
    sys.dont_write_bytecode = True
    sys.path.insert(0, str(HERE))
    import render_lesson_audio as r
    from mandarin_readings import Frontend
    frontend = Frontend()
    hints = r.coach_readings(content)

    def asked(line: str) -> list[tuple[str, str]]:
        return [(character, syllable)
                for span in r.mandarin_spans(line, hints)
                for word, syllables, _ in frontend.reading(span)
                for character, syllable in zip(word, syllables)]
    return asked


@lru_cache(maxsize=1)
def simplifier() -> "OpenCC":
    from opencc import OpenCC
    return OpenCC("t2s")


def heard_syllables(heard: str) -> list[tuple[str, str]]:
    """(character, usual syllable) for the Chinese characters the recogniser wrote, its figures spelled out."""
    import cn2an
    from pypinyin import Style, lazy_pinyin
    simplified = simplifier().convert(heard)
    try:
        simplified = cn2an.transform(simplified, "an2cn")     # as the voice's frontend does with the text
    except ValueError:
        pass                                                  # a figure it cannot spell stays out of the comparison
    return [pair for run in HAN_RUN.findall(simplified)
            for pair in zip(run, lazy_pinyin(run, style=Style.TONE3, neutral_tone_with_five=True))]


def mandarin_differences(text: str, heard: str, content: Path) -> tuple[bool, list[str]]:
    """(the recogniser wrote the same characters, the places where it heard other syllables)."""
    asked = coach(content)(text)
    sounds = heard_syllables(heard)
    characters = lambda pairs: [character for character, _ in pairs]
    syllables = lambda pairs: [syllable for _, syllable in pairs]
    found = []
    matcher = difflib.SequenceMatcher(a=characters(asked), b=characters(sounds), autojunk=False)
    for tag, a1, a2, b1, b2 in matcher.get_opcodes():
        if tag != "equal" and syllables(asked[a1:a2]) != syllables(sounds[b1:b2]):
            show = lambda pairs: " ".join(character + syllable for character, syllable in pairs) or "∅"
            found.append(f"{show(asked[a1:a2])} → {show(sounds[b1:b2])}")
    return characters(asked) == characters(sounds), found


def compare(voice: str, text: str, heard: str, content: Path) -> tuple[str, list[str]]:
    """("same" | "written" | "differs", the differences) for one clip."""
    if voice == MANDARIN:
        same, found = mandarin_differences(text, heard, content)
    else:
        same, found = plain_words(text) == plain_words(heard), english_differences(text, heard)
    return ("same" if same else "differs" if found else "written"), found


def heard_clips(report: Path, library: Path | None) -> tuple[list[dict], int]:
    """(one line a clip, the lines left out). A report that was continued after a re-recording holds a clip twice.

    With a library, the line that heard the recording the library holds now. Without one, the last line."""
    rows = [line for line in report.read_text().splitlines() if line.strip()]
    clips = []
    for number, line in enumerate(rows, start=1):
        try:
            clips.append(json.loads(line))
        except json.JSONDecodeError:
            if number < len(rows):
                raise
    if library is None:
        last = {clip["key"]: clip for clip in clips}
        return list(last.values()), len(clips) - len(last)
    with sqlite3.connect(f"file:{library.resolve()}?mode=ro", uri=True) as source:
        def held(key: str) -> str | None:
            row = source.execute("SELECT mp3 FROM clips WHERE key = ?", (key,)).fetchone()
            return hashlib.sha256(row[0]).hexdigest() if row else None
        now = {clip["key"]: clip for clip in clips if clip.get("audio") and clip["audio"] == held(clip["key"])}
    return list(now.values()), len(clips) - len(now)


def main() -> int:
    parser = argparse.ArgumentParser(description=__doc__, formatter_class=argparse.RawDescriptionHelpFormatter)
    parser.add_argument("report", type=Path, help="JSON lines written by hear_lesson_audio.py")
    parser.add_argument("--written", action="store_true", help="also list the clips that differ only in how it is written")
    parser.add_argument("--content", type=Path, default=HERE.parent / "WordRoot" / "Content")
    parser.add_argument("--library", type=Path,
                        help="count only the lines that heard the recording this library holds now")
    args = parser.parse_args()

    counts = {"same": 0, "written": 0, "differs": 0}
    lines = []
    clips, left_out = heard_clips(args.report, args.library)
    if left_out:
        print(f"heard: {left_out} lines left out: " + (
            "they heard a recording the library no longer holds, or carry no audio digest" if args.library
            else "an earlier hearing of a clip that was heard again"))
    for clip in clips:
        verdict, found = compare(clip["voice"], clip["text"], clip["heard"], args.content)
        counts[verdict] += 1
        if verdict == "differs":
            lines.append(f"  {' ; '.join(found)}\t{clip['text']}")
        elif verdict == "written" and args.written:
            lines.append(f"  (written) {clip['heard']}\t{clip['text']}")
    print(f"heard: {sum(counts.values())} clips, {counts['same']} as written, "
          f"{counts['written']} differ only in how it is written, {counts['differs']} heard differently")
    if lines:
        print("\n".join(sorted(lines)))
    return 0


if __name__ == "__main__":
    sys.exit(main())
