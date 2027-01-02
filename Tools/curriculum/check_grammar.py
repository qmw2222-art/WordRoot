"""Check the grammar lessons: WordRoot/Content/grammar-b1.json and grammar-b2.json.

A grammar lesson has the shape of a daily sentence pattern (patterns.json), so the app studies it
in the same view:

  day       30000 + the lesson number (the key of its log in the study journal)
  pattern   the form in a few words, such as "have / has + 过去分词"
  meaning   the Chinese name of the point, such as "现在完成时"
  explain   when to use it and how to build it, in plain Chinese, read aloud in the lesson
  examples  eight sentences to hear, each with a translation
  drills    ten Chinese sentences to say in English, each with the expected answer and other
            answers that count as right

The sentences of a B1 lesson use only words taught by the end of the B1 words (stage 1 and lessons
1-121 of the second stage); a B2 lesson may use every word of the second stage. So a lesson
practices the grammar and not new vocabulary. The B2 lessons are numbered on from the B1 lessons.

An answer writes "had" and "has" in full. The app compares what the learner said with the answers
after spelling contractions out (SpokenText in WordRoot/Plan/DailyContent.swift), and in an answer it
reads "I'd" as "I would" and "she's" as "she is". "I'd never been there" in an answer would therefore
count "I would never been there" as right. What the learner says is read both ways, so "I'd never
been there" is still right when the answer says "I had never been there".

  python3 Tools/curriculum/check_grammar.py                       check the bundled files
  python3 Tools/curriculum/check_grammar.py --file F              check a B1 draft: consecutive lessons
  python3 Tools/curriculum/check_grammar.py --level b2 --file F   check a B2 draft
"""
import argparse
import json
import re
import sys
from pathlib import Path

HERE = Path(__file__).resolve().parent
sys.path.insert(0, str(HERE))
sys.path.insert(0, str(HERE / "stage2"))

from build_stage2 import CONTENT, NAMES, first_stage, read_plan, spelled, unknown  # noqa: E402
from validate_content import ALWAYS_KNOWN  # noqa: E402

LEVELS = {"b1": ("a", "b1"), "b2": ("a", "b1", "b2")}
OFFSET = 30000
EXAMPLES, DRILLS = 8, 10
MAX_EXPLAIN, MAX_PATTERN, MAX_MEANING = 160, 40, 14
HAN = re.compile(r"[一-鿿]")
# Past forms the general check does not know. One is fine when its verb has been taught.
IRREGULAR = {"became": "become", "began": "begin", "begun": "begin", "bitten": "bite", "broke": "break",
             "broken": "break", "built": "build", "caught": "catch", "chosen": "choose", "drawn": "draw",
             "drew": "draw", "driven": "drive", "fallen": "fall", "fed": "feed", "fell": "fall",
             "flew": "fly", "flown": "fly", "forgotten": "forget", "fought": "fight", "froze": "freeze",
             "frozen": "freeze", "gotten": "get", "grew": "grow", "grown": "grow", "held": "hold",
             "hidden": "hide", "hung": "hang", "known": "know", "led": "lead", "lent": "lend",
             "lost": "lose", "meant": "mean", "ridden": "ride", "risen": "rise", "rode": "ride",
             "rose": "rise", "sang": "sing", "shot": "shoot", "shown": "show", "sold": "sell",
             "spent": "spend", "spoken": "speak", "stole": "steal", "stolen": "steal", "sung": "sing",
             "swam": "swim", "swum": "swim", "threw": "throw", "thrown": "throw", "woke": "wake",
             "woken": "wake", "won": "win", "worn": "wear"}


# Words after which the app reads 's as "is" (the list of SpokenText.subjects).
SUBJECTS = {"he", "she", "it", "that", "there", "here", "what", "where", "who", "when", "how", "why"}
ADVERBS = {"already", "also", "always", "ever", "even", "just", "never", "not", "only", "really", "still"}
# Past participles that are not also the plain verb: after "I'd" one of them means "I had".
AFTER_HAD = (set(IRREGULAR) | {"been", "brought", "done", "eaten", "felt", "given", "gone", "got", "had",
                               "heard", "kept", "left", "made", "met", "paid", "said", "sat", "seen",
                               "sent", "taken", "told", "written"})
# After "she's" most participles can follow "is" as well ("it's made of wood"). These follow "has".
AFTER_HAS = {"been", "got", "gotten", "had"}
# Words in -ed that are not a past participle, or that follow "is" as a describing word.
NOT_PAST = {"bleed", "breed", "exceed", "feed", "need", "proceed", "speed", "succeed"}
DESCRIBING = {"allowed", "bored", "called", "closed", "crowded", "excited", "interested", "located", "married",
              "pleased", "relaxed", "retired", "scared", "supposed", "surprised", "tired", "used", "worried"}


def short_for_had_or_has(text):
    """The contractions of an answer that stand for "had" or "has": "I'd" or "she's" before a past participle."""
    words = re.findall(r"[a-z']+", text.lower().replace("’", "'"))
    found = []
    for index, word in enumerate(words):
        stem, mark, ending = word.rpartition("'")
        if not mark or not stem or ending not in ("d", "s") or (ending == "s" and stem not in SUBJECTS):
            continue
        after = next((w for w in words[index + 1:] if w not in ADVERBS), "")
        regular = after.endswith("ed") and after not in NOT_PAST
        if ending == "d" and (after in AFTER_HAD or regular):
            found.append(word)
        if ending == "s" and (after in AFTER_HAS or regular and after not in DESCRIBING):
            found.append(word)
    return found


def known_words(level):
    known = set(ALWAYS_KNOWN) | NAMES
    for word in first_stage():
        known.update(spelled(word["word"]))
    for lesson in read_plan():
        if lesson["part"] in LEVELS[level]:
            for word in lesson["words"]:
                known.update(spelled(word))
    return known


def check_english(text, known, spot, problems):
    if not text.strip() or HAN.search(text):
        problems.append(f"{spot}: an English sentence is required, got \"{text}\"")
        return
    if "’" in text or "‘" in text or re.search(r"\d", text):
        problems.append(f"{spot}: \"{text}\" needs straight apostrophes and numbers written as words")
    missing = sorted({token for token in unknown(text, known) if IRREGULAR.get(token) not in known})
    if missing:
        problems.append(f"{spot}: \"{text}\" uses words not yet taught: {missing}")


def check(lessons, level, first, seen, problems):
    """Check the lessons of one level. `first` is the day the first lesson must have, or None for a draft."""
    known = known_words(level)
    days = [l.get("day") for l in lessons]
    first = first or (days[0] if days else OFFSET + 1)
    if days != list(range(first, first + len(lessons))) or first <= OFFSET:
        problems.append(f"the days must run {first}...{first + len(lessons) - 1} in order")
    for lesson in lessons:
        where = f"lesson {lesson.get('day', 0) - OFFSET}"
        for field, limit in (("pattern", MAX_PATTERN), ("meaning", MAX_MEANING), ("explain", MAX_EXPLAIN)):
            value = str(lesson.get(field, ""))
            if not value.strip() or "\n" in value or len(value) > limit:
                problems.append(f"{where}: {field} must be one line of at most {limit} characters")
        if not HAN.search(lesson.get("meaning", "")) or not HAN.search(lesson.get("explain", "")):
            problems.append(f"{where}: meaning and explain must be Chinese")
        examples, drills = lesson.get("examples", []), lesson.get("drills", [])
        if len(examples) != EXAMPLES:
            problems.append(f"{where}: {EXAMPLES} examples are needed, found {len(examples)}")
        if len(drills) != DRILLS:
            problems.append(f"{where}: {DRILLS} drills are needed, found {len(drills)}")
        for index, example in enumerate(examples, 1):
            spot = f"{where} example {index}"
            check_english(example.get("text", ""), known, spot, problems)
            if not HAN.search(example.get("translation", "")):
                problems.append(f"{spot}: a Chinese translation is required")
            seen.setdefault(example.get("text", ""), []).append(spot)
        for index, drill in enumerate(drills, 1):
            spot = f"{where} drill {index}"
            if not HAN.search(drill.get("prompt", "")):
                problems.append(f"{spot}: a Chinese prompt is required")
            answer, accept = drill.get("answer", ""), drill.get("accept", [])
            check_english(answer, known, spot, problems)
            if not isinstance(accept, list) or len(set(accept + [answer])) != len(accept) + 1:
                problems.append(f"{spot}: accept must list other answers, each once")
                continue
            for other in accept:
                check_english(other, known, spot, problems)
            for text in [answer] + accept:
                for word in short_for_had_or_has(text):
                    problems.append(f"{spot}: \"{text}\" has {word} for had or has: write it in full, "
                                    "the app reads 'd as would and 's as is")
            seen.setdefault(answer, []).append(spot)


def main():
    parser = argparse.ArgumentParser(description=__doc__, formatter_class=argparse.RawDescriptionHelpFormatter)
    parser.add_argument("--file", type=Path, help="a draft to check in place of the bundled files")
    parser.add_argument("--level", choices=sorted(LEVELS), default="b1", help="the level of the draft")
    args = parser.parse_args()
    problems, seen, count = [], {}, 0
    if args.file:
        lessons = json.loads(args.file.read_text())
        check(lessons, args.level, None, seen, problems)
        count = len(lessons)
    else:
        for level in LEVELS:
            file = CONTENT / f"grammar-{level}.json"
            if not file.is_file():
                if level == "b1":
                    print(f"grammar: {file.name} is missing")
                    return 1
                continue
            lessons = json.loads(file.read_text())
            check(lessons, level, OFFSET + count + 1, seen, problems)
            count += len(lessons)
    for text, spots in sorted(seen.items()):
        if text and len(spots) > 1:
            problems.append(f"\"{text}\" appears more than once: {', '.join(spots)}")
    print(f"grammar: {count} lessons, {len(problems)} problems")
    for line in problems:
        print(" -", line)
    return 1 if problems else 0


if __name__ == "__main__":
    sys.exit(main())
