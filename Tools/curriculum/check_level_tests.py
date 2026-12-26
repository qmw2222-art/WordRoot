"""Check the level tests: WordRoot/Content/level-tests.json.

One test a level. The words are drawn from the level's lessons when the test is taken; this file
holds the parts that have to be written: grammar gaps, a talk to listen to and a passage to read.
None of it appears in the lessons, so the test asks about English the learner has not seen.

  level                 "B1" or "B2", in that order
  grammar               twelve sentences with one gap, written ____
    lesson              the grammar lesson the gap belongs to; every lesson of the level is asked once
    text, translation   the sentence with its gap, and the whole sentence in Chinese
    options, answer     three ways to fill the gap and the index of the right one
  listening             kind, sentences (6-10, each recorded on its own), three questions
  reading               title, titleTranslation, sentences (8-14), three questions

The vocabulary rule is the one of the passages and talks: a B1 test uses only words taught by the
end of the B1 words, a B2 test may use every word of the course. The wrong ways to fill a gap are
held to the same words, so a gap is never answered by spotting the word that was not taught.

  python3 Tools/curriculum/check_level_tests.py            check the bundled file
  python3 Tools/curriculum/check_level_tests.py --file F   check a draft
"""
import argparse
import json
import sys
from pathlib import Path

HERE = Path(__file__).resolve().parent
sys.path.insert(0, str(HERE))
sys.path.insert(0, str(HERE / "stage2"))

from build_stage2 import CONTENT  # noqa: E402
from check_grammar import HAN, check_english  # noqa: E402
from check_reading import MAX_TITLE, check_questions, check_sentences, tokens, vocabulary  # noqa: E402

FILE = CONTENT / "level-tests.json"
GAP = "____"
GAPS, OPTIONS, MAX_KIND = 12, 3, 8
LISTENING = {"sentences": (6, 10), "sentence_words": 20, "words": {"B1": (70, 110), "B2": (90, 130)}}
READING = {"sentences": (8, 14), "sentence_words": 26, "words": {"B1": (110, 160), "B2": (140, 200)}}


def grammar_lessons(level):
    """The numbers and the bundled sentences of the level's grammar lessons."""
    lessons = json.loads((CONTENT / f"grammar-{level.lower()}.json").read_text())
    taught = {s["text"] for lesson in lessons for s in lesson["examples"]}
    taught |= {d["answer"] for lesson in lessons for d in lesson["drills"]}
    return [lesson["day"] - 30000 for lesson in lessons], taught


def check_grammar(items, level, known, where, problems, seen):
    numbers, taught = grammar_lessons(level)
    if len(items) != GAPS:
        problems.append(f"{where}: {GAPS} grammar gaps are needed, found {len(items)}")
    asked = [item.get("lesson") for item in items]
    for number in numbers:
        if number not in asked:
            problems.append(f"{where}: no gap asks about grammar lesson {number}")
    answers = []
    for index, item in enumerate(items, 1):
        spot = f"{where} gap {index}"
        text, options, answer = str(item.get("text", "")), item.get("options", []), item.get("answer")
        if item.get("lesson") not in numbers:
            problems.append(f"{spot}: lesson must be one of {numbers[0]}-{numbers[-1]}")
        if text.count(GAP) != 1 or "_" in text.replace(GAP, ""):
            problems.append(f"{spot}: the sentence needs exactly one gap written {GAP}")
            continue
        if not HAN.search(str(item.get("translation", ""))):
            problems.append(f"{spot}: translation must be Chinese")
        if len(options) != OPTIONS or len({str(o).strip().lower() for o in options}) != OPTIONS:
            problems.append(f"{spot}: {OPTIONS} different options are needed")
            continue
        if answer not in range(OPTIONS):
            problems.append(f"{spot}: answer must be the index of the right option")
            continue
        answers.append(answer)
        for number, option in enumerate(options):
            check_english(text.replace(GAP, str(option)), known, f"{spot} option {number + 1}", problems)
        whole = " ".join(text.replace(GAP, str(options[answer])).split())
        if whole in taught:
            problems.append(f"{spot}: \"{whole}\" is a sentence of the grammar lessons; the test needs a new one")
        seen.setdefault(whole, []).append(spot)
    if len(answers) == GAPS and max(answers.count(n) for n in range(OPTIONS)) > GAPS // 2:
        problems.append(f"{where}: the right option sits in the same place too often: {answers}")


def check_text(part, name, rule, level, known, where, problems, seen):
    spot = f"{where} {name}"
    body = check_sentences(part.get("sentences", []), known, spot, problems, seen, rule["sentence_words"])
    low, high = rule["sentences"]
    if not low <= len(body) <= high:
        problems.append(f"{spot}: {low}-{high} sentences are needed, found {len(body)}")
    count = sum(len(tokens(text)) for text in body)
    low, high = rule["words"][level]
    if not low <= count <= high:
        problems.append(f"{spot}: {low}-{high} words are needed, found {count}")
    check_questions(part.get("questions", []), known, spot, problems)


def check_test(test, levels, problems, seen):
    level = test.get("level")
    where = f"{level} test"
    known, _ = levels[level]
    check_grammar(test.get("grammar", []), level, known, where, problems, seen)

    listening = test.get("listening", {})
    kind = str(listening.get("kind", ""))
    if not HAN.search(kind) or len(kind) > MAX_KIND:
        problems.append(f"{where} listening: kind must be Chinese, at most {MAX_KIND} characters")
    check_text(listening, "listening", LISTENING, level, known, where, problems, seen)

    reading = test.get("reading", {})
    title = str(reading.get("title", ""))
    check_english(title, known, f"{where} reading title", problems)
    if not title or len(title) > MAX_TITLE:
        problems.append(f"{where} reading: a title of at most {MAX_TITLE} characters is needed")
    if not HAN.search(str(reading.get("titleTranslation", ""))):
        problems.append(f"{where} reading: titleTranslation must be Chinese")
    check_text(reading, "reading", READING, level, known, where, problems, seen)


def lesson_sentences():
    """Every sentence the lessons already show, so the test cannot repeat one."""
    shown = set()
    for passage in json.loads((CONTENT / "reading.json").read_text()):
        shown |= {s["text"] for paragraph in passage["paragraphs"] for s in paragraph}
    for talk in json.loads((CONTENT / "talks.json").read_text()):
        shown |= {s["text"] for s in talk["sentences"]}
    return shown


def main():
    parser = argparse.ArgumentParser(description=__doc__, formatter_class=argparse.RawDescriptionHelpFormatter)
    parser.add_argument("--file", type=Path, help="a draft to check in place of the bundled file")
    args = parser.parse_args()
    file = args.file or FILE
    if not file.is_file():
        print(f"level tests: {file.name} is missing")
        return 1
    tests = json.loads(file.read_text())
    problems = []
    order = [test.get("level") for test in tests]
    if order != ["B1", "B2"][:len(order)] or not order:
        problems.append("the file holds the B1 test, then the B2 test")
        tests = [test for test in tests if test.get("level") in ("B1", "B2")]
    levels, seen = vocabulary(), {}
    for test in tests:
        check_test(test, levels, problems, seen)
    shown = lesson_sentences()
    for text, spots in sorted(seen.items()):
        if text and len(spots) > 1:
            problems.append(f"\"{text}\" appears more than once: {', '.join(spots)}")
        if text in shown:
            problems.append(f"\"{text}\" is a sentence of the lessons ({spots[0]}); the test needs a new one")
    print(f"level tests: {len(tests)} tests, {len(problems)} problems")
    for line in problems:
        print(" -", line)
    return 1 if problems else 0


if __name__ == "__main__":
    sys.exit(main())
