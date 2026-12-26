"""Check the reading passages: WordRoot/Content/reading.json.

A passage is read (and heard), then three questions are answered about it, then the learner talks
about a topic from it and compares with a sample answer.

  number            1, 2, 3 ... in order; the B1 passages come before the B2 ones
  level             "B1" or "B2"
  title             the English title, with titleTranslation in Chinese
  paragraphs        three or four paragraphs, each a list of sentences with a translation
  questions         three questions in English, each with three options and the index of the right one
  topic.prompt      what to talk about, in Chinese
  topic.hints       three to five English openings that help, such as "At first, I …"
  topic.sample      a sample answer of four to six sentences, each with a translation

A B1 passage uses only words taught by the end of the B1 words (stage 1 and lessons 1-121 of the
second stage) and at least eight different B1 words; a B2 passage may use every word of the course
and has at least eight different B2 words. So a passage is reading practice for words already met.

  python3 Tools/curriculum/check_reading.py            check the bundled file
  python3 Tools/curriculum/check_reading.py --file F   check a draft: a list of consecutive passages
"""
import argparse
import json
import re
import sys
from pathlib import Path

HERE = Path(__file__).resolve().parent
sys.path.insert(0, str(HERE))
sys.path.insert(0, str(HERE / "stage2"))

from build_stage2 import CONTENT, NAMES, first_stage, read_plan, spelled, stems  # noqa: E402
from check_grammar import HAN, check_english  # noqa: E402
from validate_content import ALWAYS_KNOWN  # noqa: E402

FILE = CONTENT / "reading.json"
LEVELS = {"B1": {"parts": ("a", "b1"), "own": "b1", "words": (120, 170)},
          "B2": {"parts": ("a", "b1", "b2"), "own": "b2", "words": (160, 220)}}
PARAGRAPHS, SENTENCE_WORDS, QUESTIONS, OPTIONS = (3, 4), 25, 3, 3
HINTS, SAMPLE, OWN_WORDS = (3, 5), (4, 6), 8
MAX_TITLE, MAX_PROMPT, MAX_HINT, MAX_OPTION = 44, 40, 40, 70
WORD = re.compile(r"[a-z]+(?:'[a-z]+)?")


def vocabulary():
    """For each level: the words a passage may use, and the single-word headwords of the level itself."""
    base = set(ALWAYS_KNOWN) | NAMES
    for word in first_stage():
        base.update(spelled(word["word"]))
    plan = read_plan()
    result = {}
    for level, rule in LEVELS.items():
        known, own = set(base), set()
        for lesson in plan:
            if lesson["part"] in rule["parts"]:
                for word in lesson["words"]:
                    known.update(spelled(word))
                    if lesson["part"] == rule["own"] and len(spelled(word)) == 1:
                        own.add(word.lower())
        result[level] = (known, own)
    return result


def tokens(text):
    return WORD.findall(text.lower())


def check_sentences(items, known, spot, problems, seen, limit=SENTENCE_WORDS):
    """A list of {text, translation}. Returns the English texts."""
    texts = []
    for index, item in enumerate(items if isinstance(items, list) else [], 1):
        text = str(item.get("text", "")) if isinstance(item, dict) else ""
        here = f"{spot} sentence {index}"
        check_english(text, known, here, problems)
        if len(tokens(text)) > limit:
            problems.append(f"{here}: more than {limit} words")
        if not isinstance(item, dict) or not HAN.search(str(item.get("translation", ""))):
            problems.append(f"{here}: a Chinese translation is required")
        seen.setdefault(text, []).append(here)
        texts.append(text)
    return texts


def check_passage(passage, levels, problems, seen):
    where = f"passage {passage.get('number')}"
    level = passage.get("level")
    if level not in LEVELS:
        problems.append(f"{where}: level must be B1 or B2")
        return
    known, own = levels[level]
    title = str(passage.get("title", ""))
    check_english(title, known, f"{where} title", problems)
    if len(title) > MAX_TITLE:
        problems.append(f"{where}: the title is longer than {MAX_TITLE} characters")
    if not HAN.search(str(passage.get("titleTranslation", ""))):
        problems.append(f"{where}: titleTranslation must be Chinese")

    paragraphs = passage.get("paragraphs", [])
    if not PARAGRAPHS[0] <= len(paragraphs) <= PARAGRAPHS[1]:
        problems.append(f"{where}: {PARAGRAPHS[0]}-{PARAGRAPHS[1]} paragraphs are needed, found {len(paragraphs)}")
    body = []
    for index, paragraph in enumerate(paragraphs, 1):
        texts = check_sentences(paragraph, known, f"{where} paragraph {index}", problems, seen)
        if not 2 <= len(texts) <= 6:
            problems.append(f"{where} paragraph {index}: 2-6 sentences are needed, found {len(texts)}")
        body += texts
    count = sum(len(tokens(text)) for text in body)
    low, high = LEVELS[level]["words"]
    if not low <= count <= high:
        problems.append(f"{where}: a {level} passage has {low}-{high} words, this one has {count}")
    used = {stem for text in body for token in tokens(text) for stem in stems(token)} & own
    if len(used) < OWN_WORDS:
        problems.append(f"{where}: at least {OWN_WORDS} different {level} words are needed, found {len(used)}: {sorted(used)}")

    check_questions(passage.get("questions", []), known, where, problems)
    check_topic(passage.get("topic", {}), "topic", SAMPLE, known, where, problems, seen)


def check_questions(questions, known, where, problems):
    """Three questions in English with three options each; the right answers sit at three positions."""
    if len(questions) != QUESTIONS:
        problems.append(f"{where}: {QUESTIONS} questions are needed, found {len(questions)}")
    for index, question in enumerate(questions, 1):
        spot = f"{where} question {index}"
        check_english(str(question.get("question", "")), known, spot, problems)
        options = question.get("options", [])
        if len(options) != OPTIONS or len(set(options)) != OPTIONS:
            problems.append(f"{spot}: {OPTIONS} different options are needed")
        for option in options:
            check_english(str(option), known, spot, problems)
            if len(str(option)) > MAX_OPTION:
                problems.append(f"{spot}: an option is longer than {MAX_OPTION} characters")
        if question.get("answer") not in range(len(options)):
            problems.append(f"{spot}: answer must be the index of the right option")
    answers = [q.get("answer") for q in questions]
    if len(questions) == QUESTIONS and len(set(answers)) != QUESTIONS:
        problems.append(f"{where}: the three right answers must sit at three different positions, found {answers}")


def check_topic(topic, name, sample_range, known, where, problems, seen):
    """What to say or write after the text: a Chinese prompt, English openings and a sample answer."""
    prompt = str(topic.get("prompt", ""))
    if not HAN.search(prompt) or len(prompt) > MAX_PROMPT or "\n" in prompt:
        problems.append(f"{where}: {name}.prompt must be one Chinese line of at most {MAX_PROMPT} characters")
    hints = topic.get("hints", [])
    if not HINTS[0] <= len(hints) <= HINTS[1] or len(set(hints)) != len(hints):
        problems.append(f"{where}: {HINTS[0]}-{HINTS[1]} different hints are needed, found {len(hints)}")
    for hint in hints:
        check_english(str(hint).replace("…", " "), known, f"{where} hint", problems)
        if len(str(hint)) > MAX_HINT or "..." in str(hint):
            problems.append(f"{where}: hint \"{hint}\" must be at most {MAX_HINT} characters, with … for the open part")
    sample = check_sentences(topic.get("sample", []), known, f"{where} sample", problems, seen)
    if not sample_range[0] <= len(sample) <= sample_range[1]:
        problems.append(f"{where}: the sample answer has {sample_range[0]}-{sample_range[1]} sentences, found {len(sample)}")


def main():
    parser = argparse.ArgumentParser(description=__doc__, formatter_class=argparse.RawDescriptionHelpFormatter)
    parser.add_argument("--file", type=Path, help="a draft to check in place of the bundled file")
    args = parser.parse_args()
    file = args.file or FILE
    if not file.is_file():
        print(f"reading: {file.name} is missing")
        return 1
    passages = json.loads(file.read_text())
    problems = []
    numbers = [p.get("number") for p in passages]
    first = numbers[0] if args.file and numbers else 1
    if not isinstance(first, int) or first < 1 or numbers != list(range(first, first + len(passages))):
        problems.append("the numbers must run in order without a gap")
    order = [p.get("level") for p in passages]
    if order != sorted(order):
        problems.append("the B1 passages must come before the B2 ones")
    levels, seen = vocabulary(), {}
    for passage in passages:
        check_passage(passage, levels, problems, seen)
    for text, spots in sorted(seen.items()):
        if text and len(spots) > 1:
            problems.append(f"\"{text}\" appears more than once: {', '.join(spots)}")
    print(f"reading: {len(passages)} passages, {len(problems)} problems")
    for line in problems:
        print(" -", line)
    return 1 if problems else 0


if __name__ == "__main__":
    sys.exit(main())
