"""Mandarin readings for the coaching voice, with a table of corrections.

The stock frontend cuts a line into words with jieba and reads each word with pypinyin. A word the
dictionary does not hold is read character by character with each character's first reading, so
「脏的」 came out as zàng, 「教你做饭」 as jiào, 「不可数」 as shù, 「清楚地」 as dì and 「读得很轻」 as dé.

mandarin_readings.txt lists the words to read differently. An entry applies where its text is one
word of the cut line or several whole words in a row; the longest entry wins. It never applies inside
a word, so 「地」 → de leaves 地方 and 本地 alone. A line that uses no entry gets exactly the phonemes
of the stock frontend, and its recording stays as it is.

    python Tools/mandarin_readings.py            # check the table, count the lines each entry changes
    python Tools/mandarin_readings.py --lines    # every changed line with the entries it uses
    python Tools/mandarin_readings.py --words    # every word with a character that has two readings
    python Tools/mandarin_readings.py --keys     # library keys of the changed lines, for a re-render
    python Tools/mandarin_readings.py --keys --since OLD   # only what changed since an earlier copy of the table

After an entry is taken out or altered, use --since with the table as it was when the library was
recorded (git show REVISION:Tools/mandarin_readings.txt). Without it the lines that went back to the
stock reading are not listed, and their recordings would keep the reading that was taken out.
"""
import argparse
import json
import re
import sys
from collections import Counter
from functools import lru_cache
from pathlib import Path

HERE = Path(__file__).resolve().parent
TABLE = HERE / "mandarin_readings.txt"
HAN_RUN = re.compile("[\u4E00-\u9FFF]+|[^\u4E00-\u9FFF]+")
HAN = re.compile("[\u4E00-\u9FFF]")
SYLLABLE = re.compile(r"[a-z]+[1-5]")
# In an entry: read this character as the stock frontend does.
KEEP = "="
# ^字$ in the table: the entry holds when the voice is handed these characters and nothing else.
ALONE = re.compile(r"\^(.+)\$")
# Longest entry, counted in jieba words.
MAX_WORDS = 6


def load_table(path: Path = TABLE) -> dict[str, tuple[str, ...]]:
    """word → syllables such as ("zang1", "de5"). One entry per line: the word, then a syllable per character."""
    table: dict[str, tuple[str, ...]] = {}
    for number, line in enumerate(path.read_text().splitlines(), start=1):
        entry = line.split("#", 1)[0].split()
        if not entry:
            continue
        word, syllables = entry[0], tuple(entry[1:])
        where = f"{path.name}:{number}"
        alone = ALONE.fullmatch(word)
        if not all(HAN.fullmatch(character) for character in (alone.group(1) if alone else word)):
            raise ValueError(f"{where}: {word!r} is not written in Chinese characters only")
        if len(syllables) != len(alone.group(1) if alone else word):
            raise ValueError(f"{where}: {word} does not have one syllable per character")
        for syllable in syllables:
            if syllable != KEEP and not SYLLABLE.fullmatch(syllable):
                raise ValueError(f"{where}: {syllable!r} is not a pinyin syllable with a tone number 1 to 5")
        if all(syllable == KEEP for syllable in syllables):
            raise ValueError(f"{where}: {word} changes nothing")
        if word in table:
            raise ValueError(f"{where}: {word} is listed twice")
        table[word] = syllables
    return table


class Frontend:
    """Callable like misaki's ZHG2P, returning the phoneme string alone."""

    def __init__(self, table: dict[str, tuple[str, ...]] | None = None) -> None:
        import cn2an
        import jieba
        from misaki.zh import ZHG2P
        from pypinyin import Style, lazy_pinyin
        self.table = load_table() if table is None else table
        self._digits = lambda text: cn2an.transform(text, "an2cn")
        self._cut = lambda run: jieba.lcut(run, cut_all=False)
        self._stock = lambda word: tuple(lazy_pinyin(word, style=Style.TONE3, neutral_tone_with_five=True))
        self._ipa = lru_cache(maxsize=None)(ZHG2P.py2ipa)
        self._punctuation = ZHG2P.map_punctuation
        for syllables in self.table.values():
            for syllable in syllables:
                if syllable != KEEP:
                    self._ipa(syllable)  # raises on a syllable the voice has no sounds for

    def words(self, run: str, alone: bool = False) -> list[tuple[str, tuple[str, ...], str | None]]:
        """(word, syllables, table entry used) for one run of Chinese characters."""
        if alone and f"^{run}$" in self.table:
            entry = f"^{run}$"
            stock = self._stock(run)
            return [(run, tuple(stock[position] if syllable == KEEP else syllable
                                for position, syllable in enumerate(self.table[entry])), entry)]
        cut = self._cut(run)
        read: list[tuple[str, tuple[str, ...], str | None]] = []
        index = 0
        while index < len(cut):
            for end in range(min(len(cut), index + MAX_WORDS), index, -1):
                entry = "".join(cut[index:end])
                if entry in self.table:
                    syllables = self.table[entry]
                    # Keep the word boundaries of the cut: the voice hears the same spacing as before.
                    for word in cut[index:end]:
                        stock = self._stock(word)
                        read.append((word, tuple(stock[position] if syllable == KEEP else syllable
                                                 for position, syllable in enumerate(syllables[:len(word)])), entry))
                        syllables = syllables[len(word):]
                    index = end
                    break
            else:
                read.append((cut[index], self._stock(cut[index]), None))
                index += 1
        return read

    def _runs(self, text: str) -> list[tuple[bool, str]]:
        if not text.strip():
            return []
        text = self._punctuation(self._digits(text))
        chinese = bool(HAN.match(text[0]))
        runs = []
        for run in HAN_RUN.findall(text):
            runs.append((chinese, run))
            chinese = not chinese
        return runs

    def __call__(self, text: str) -> str:
        runs = self._runs(text)
        alone = sum(chinese for chinese, _ in runs) == 1
        spoken = "".join(
            " ".join("".join(self._ipa(syllable) for syllable in syllables) for _, syllables, _ in self.words(run, alone))
            if chinese else run
            for chinese, run in runs)
        return spoken.replace(chr(815), "")

    def reading(self, text: str) -> list[tuple[str, tuple[str, ...], str | None]]:
        runs = self._runs(text)
        alone = sum(chinese for chinese, _ in runs) == 1
        return [word for chinese, run in runs if chinese for word in self.words(run, alone)]

    def applied(self, text: str) -> list[str]:
        """The table entries a line uses, as "word=pinyin", in order and without repeats."""
        used: dict[str, list[str]] = {}
        for word, syllables, entry in self.reading(text):
            if entry:
                used.setdefault(entry, [])
                if sum(len(part.split()) for part in used[entry]) < len(self.table[entry]):
                    used[entry].append(" ".join(syllables))
        return [entry + "=" + " ".join(parts) for entry, parts in used.items()]


def main() -> int:
    parser = argparse.ArgumentParser(description=__doc__, formatter_class=argparse.RawDescriptionHelpFormatter)
    parser.add_argument("--content", type=Path, default=HERE.parent / "WordRoot" / "Content")
    parser.add_argument("--words", action="store_true", help="list every word that holds a character with two readings")
    parser.add_argument("--lines", action="store_true", help="print every changed line, not only the count per entry")
    parser.add_argument("--keys", action="store_true", help="print the library key of every changed line, one JSON string a line")
    parser.add_argument("--since", type=Path, help="with --keys: an earlier copy of the table; list only what changed since")
    args = parser.parse_args()

    sys.dont_write_bytecode = True
    sys.path.insert(0, str(HERE))
    import render_lesson_audio as r
    from misaki.zh import ZHG2P
    from pypinyin import pinyin_dict

    frontend = Frontend()
    stock = ZHG2P()
    plain = Frontend({})
    earlier = Frontend(load_table(args.since)) if args.since else plain
    hints = r.coach_readings(args.content)
    lines = r.coach_texts(args.content)
    problems = []
    used: Counter[str] = Counter()
    changed = []
    redo: dict[str, None] = {}
    words: Counter[tuple[str, str]] = Counter()
    example: dict[tuple[str, str], str] = {}
    for line in lines:
        for span in r.mandarin_spans(line, hints):
            if plain(span) != stock(span)[0]:
                problems.append(f"without the table the phonemes differ from the stock frontend: {span}")
            reading = frontend.reading(span)
            entries = [entry for _, _, entry in reading if entry]
            used.update(set(entries))
            if frontend(span) != plain(span):
                changed.append((line, frontend.applied(span)))
            if frontend(span) != earlier(span):
                redo[line] = None
            for word, syllables, _ in reading:
                if any(len(pinyin_dict.pinyin_dict.get(ord(character), "").split(",")) > 1 for character in word):
                    words[word, " ".join(syllables)] += 1
                    example.setdefault((word, " ".join(syllables)), line)
    idle = sorted(set(frontend.table) - set(used))
    problems += [f"no coaching line uses the entry {word}" for word in idle]

    if args.keys:
        if problems:
            raise SystemExit("\n".join(problems))
        for line in redo:
            print(json.dumps(r.clip_key(r.MANDARIN, line, ""), ensure_ascii=False))
        return 0
    if args.words:
        for (word, reading), count in words.most_common():
            print(f"{word}\t{reading}\t{count}\t{example[word, reading]}")
        return 0
    lines_changed = len({line for line, _ in changed})
    print(f"mandarin: {len(frontend.table)} entries, {len(lines)} coaching lines, {lines_changed} read differently")
    if args.lines:
        for line, entries in changed:
            print(f"  {' · '.join(entries)}\t{line}")
    else:
        for word, count in used.most_common():
            print(f"  {word} {' '.join(frontend.table[word])}  ×{count}")
    print(f"mandarin: {len(problems)} problems")
    for problem in problems:
        print("  - " + problem)
    return 1 if problems else 0


if __name__ == "__main__":
    sys.exit(main())
