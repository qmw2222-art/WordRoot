"""Check the listening talks: WordRoot/Content/talks.json.

A talk is heard without its text, three questions are answered about it, then the text is shown.
After that the learner writes a few sentences about a topic from the talk and compares them with
a sample.

  number            1, 2, 3 ... in order; the B1 talks come before the B2 ones
  level             "B1" or "B2"
  title             the English title, with titleTranslation in Chinese
  kind              what the learner is listening to, in Chinese, such as "电话留言"
  sentences         the talk: 8-16 sentences with a translation, each recorded on its own
  questions         three questions in English, each with three options and the index of the right one
  writing.prompt    what to write, in Chinese
  writing.hints     three to five English openings that help, such as "I would like to …"
  writing.sample    a sample of three to five sentences, each with a translation

The vocabulary rule is the one of the reading passages: a B1 talk uses only words taught by the end
of the B1 words, a B2 talk may use every word of the course, and each has at least six different
words of its own level. A sentence has at most 20 words, because it is heard and not read.

  python3 Tools/curriculum/check_talks.py            check the bundled file
  python3 Tools/curriculum/check_talks.py --file F   check a draft: a list of consecutive talks
"""
import argparse
import json
import sys
from pathlib import Path

HERE = Path(__file__).resolve().parent
sys.path.insert(0, str(HERE))
sys.path.insert(0, str(HERE / "stage2"))

from build_stage2 import CONTENT, stems  # noqa: E402
from check_grammar import HAN, check_english  # noqa: E402
from check_reading import LEVELS, MAX_TITLE, check_questions, check_sentences, check_topic, tokens, vocabulary  # noqa: E402

FILE = CONTENT / "talks.json"
WORDS = {"B1": (100, 150), "B2": (140, 200)}
SENTENCES, SENTENCE_WORDS, OWN_WORDS, SAMPLE, MAX_KIND = (8, 16), 20, 6, (3, 5), 8


def check_talk(talk, levels, problems, seen):
    where = f"talk {talk.get('number')}"
    level = talk.get("level")
    if level not in LEVELS:
        problems.append(f"{where}: level must be B1 or B2")
        return
    known, own = levels[level]
    title = str(talk.get("title", ""))
    check_english(title, known, f"{where} title", problems)
    if len(title) > MAX_TITLE:
        problems.append(f"{where}: the title is longer than {MAX_TITLE} characters")
    if not HAN.search(str(talk.get("titleTranslation", ""))):
        problems.append(f"{where}: titleTranslation must be Chinese")
    kind = str(talk.get("kind", ""))
    if not HAN.search(kind) or len(kind) > MAX_KIND:
        problems.append(f"{where}: kind must be Chinese, at most {MAX_KIND} characters")

    body = check_sentences(talk.get("sentences", []), known, where, problems, seen, SENTENCE_WORDS)
    if not SENTENCES[0] <= len(body) <= SENTENCES[1]:
        problems.append(f"{where}: {SENTENCES[0]}-{SENTENCES[1]} sentences are needed, found {len(body)}")
    count = sum(len(tokens(text)) for text in body)
    low, high = WORDS[level]
    if not low <= count <= high:
        problems.append(f"{where}: a {level} talk has {low}-{high} words, this one has {count}")
    used = {stem for text in body for token in tokens(text) for stem in stems(token)} & own
    if len(used) < OWN_WORDS:
        problems.append(f"{where}: at least {OWN_WORDS} different {level} words are needed, found {len(used)}: {sorted(used)}")

    check_questions(talk.get("questions", []), known, where, problems)
    check_topic(talk.get("writing", {}), "writing", SAMPLE, known, where, problems, seen)


def main():
    parser = argparse.ArgumentParser(description=__doc__, formatter_class=argparse.RawDescriptionHelpFormatter)
    parser.add_argument("--file", type=Path, help="a draft to check in place of the bundled file")
    args = parser.parse_args()
    file = args.file or FILE
    if not file.is_file():
        print(f"talks: {file.name} is missing")
        return 1
    talks = json.loads(file.read_text())
    problems = []
    numbers = [t.get("number") for t in talks]
    first = numbers[0] if args.file and numbers else 1
    if not isinstance(first, int) or first < 1 or numbers != list(range(first, first + len(talks))):
        problems.append("the numbers must run in order without a gap")
    order = [t.get("level") for t in talks]
    if order != sorted(order):
        problems.append("the B1 talks must come before the B2 ones")
    levels, seen = vocabulary(), {}
    for talk in talks:
        check_talk(talk, levels, problems, seen)
    for text, spots in sorted(seen.items()):
        if text and len(spots) > 1:
            problems.append(f"\"{text}\" appears more than once: {', '.join(spots)}")
    print(f"talks: {len(talks)} talks, {len(problems)} problems")
    for line in problems:
        print(" -", line)
    return 1 if problems else 0


if __name__ == "__main__":
    sys.exit(main())
