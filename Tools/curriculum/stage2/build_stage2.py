"""Build the course that follows the 100 days (the Oxford 3000 words the 100-day course does not teach).

The course comes in parts, one after another in the same list of lessons:
  a    A1–A2 words, lessons 1–74
  b1   B1 words, from lesson 75
  b2   B2 words, after the B1 lessons

Sources, all in this folder:
  oxford-a1-a2.tsv   the Oxford 3000 headwords at A1–A2
  oxford-b1-b2.tsv   the Oxford 3000 headwords at B1–B2
  plan.tsv           lesson number | title | the lesson's words, in teaching order; a line "@b1" starts a part
  lessons/NN.json    the authored entries and the dialogue of lesson NN

Output: WordRoot/Content/stage2-words.json (ids "stage2.<slug>") and stage2-course.json.

Usage: python3 Tools/curriculum/stage2/build_stage2.py            write the two files
       python3 Tools/curriculum/stage2/build_stage2.py --check    validate sources and that the files are current
       python3 Tools/curriculum/stage2/build_stage2.py --check --lesson 7   validate one lesson file only
       python3 Tools/curriculum/stage2/build_stage2.py --gap      print the gap computation

An example sentence may only use first-stage words, the words of earlier lessons of this course, and the
words of its own lesson up to and including the one it illustrates. A dialogue may use every word
of its own lesson. Nothing here edits basic-850.json, the 100-day path or the cut candidates.
"""
import argparse
import glob
import json
import re
import sys
from pathlib import Path

HERE = Path(__file__).resolve().parent
ROOT = HERE.parents[2]
CONTENT = ROOT / "WordRoot" / "Content"
sys.path.insert(0, str(HERE.parent))
from validate_content import ALWAYS_KNOWN, stems  # noqa: E402

# A part closes the gap at its levels. Lessons of a part with a title carry it, so the app can list the parts apart.
PARTS = {
    "a": {"title": None, "levels": ("A1", "A2"), "list": "oxford-a1-a2.tsv", "category": "第二阶段常用词",
          "lines": range(6, 9), "questions": 2},
    "b1": {"title": "B1 词汇", "levels": ("B1",), "list": "oxford-b1-b2.tsv", "category": "B1 词汇",
           "lines": range(8, 11), "questions": 3},
    "b2": {"title": "B2 词汇", "levels": ("B2",), "list": "oxford-b1-b2.tsv", "category": "B2 词汇",
           "lines": range(8, 11), "questions": 3},
}
# The same word under another spelling. The first stage already teaches the right-hand side,
# or (None) the gap itself keeps the other spelling.
ALIASES = {"OK": "okay", "colour": "color", "grey": "gray", "behaviour": "behavior", "traveller": "traveler",
           "programme": None, "practise": None, "enquiry": None, "disc": None}
# The course uses American pronunciation, so these headwords take their American spelling.
AMERICAN = {"centre": "center", "favourite": "favorite", "jewellery": "jewelry", "kilometre": "kilometer",
            "metre": "meter", "neighbour": "neighbor", "theatre": "theater", "maths": "math", "mum": "mom",
            "per cent": "percent",
            "analyse": "analyze", "coloured": "colored", "favour": "favor", "neighbourhood": "neighborhood",
            "tyre": "tire", "backwards": "backward",
            "defence": "defense", "honour": "honor", "humour": "humor", "labour": "labor", "licence": "license",
            "judgement": "judgment", "offence": "offense", "afterwards": "afterward", "downwards": "downward",
            "upwards": "upward"}
# British words in the Oxford list. The course teaches American English, so each one gives way to the
# American word, or (None) is left out because the gap already teaches the American word.
BRITISH = {"biscuit": "cookie", "cinema": "movie theater", "rubbish": "garbage", "bin": "trash",
           "trainer": "sneaker", "mobile": "cell phone", "term": "semester", "railway": "railroad",
           "underground": "subway", "towards": "toward", "any more": "anymore", "washing": "laundry",
           "lorry": None, "petrol": None, "pub": None, "queue": None}
# American words the Oxford list has no entry for.
AMERICAN_ONLY = ("fries",)
LESSON_SIZES = (11, 12)
MAX_CUE_LENGTH = 60
# The coach voice reads the cue and the meaning aloud. It reads Chinese, English words and plain
# punctuation, and nothing else: a phonetic symbol in a cue would be spoken as noise or stop the render.
NOT_READ_ALOUD = re.compile(r"[^一-鿿A-Za-z0-9 ,.'’!?\-。，、「」：；…（）！？]")
# Given names and place names a dialogue may use without teaching them.
NAMES = set("tom anna amy ben lucy sam mary john lily jack emma david china chinese english england london "
            "beijing shanghai america american paris france".split())
CUT_CANDIDATES = HERE.parent / "cut-candidates-v2.tsv"


def slug(word):
    return re.sub(r"[^a-z0-9]+", "-", word.lower()).strip("-")


def spelled(text):
    return re.findall(r"[a-z]+", text.lower())


def first_stage():
    """ids, lowercased spellings and the letters used in pronunciations of everything already taught."""
    words = json.loads((CONTENT / "basic-850.json").read_text())
    for file in sorted(glob.glob(str(CONTENT / "family-*.json"))):
        words += json.loads(Path(file).read_text())["words"]
    return words


def cut_candidates():
    """Spellings whose fate is still open. Returns None when the list is not in the repository."""
    if not CUT_CANDIDATES.is_file():
        return None
    rows = [line.split("\t")[0].strip() for line in CUT_CANDIDATES.read_text().splitlines()]
    return {row.lower() for row in rows if row and not row.startswith("#") and row.lower() not in ("word", "id")}


def gap_words(key="a", earlier=()):
    """The headwords at the part's levels that neither the first stage nor an earlier part teaches."""
    part = PARTS[key]
    taken = {w["word"].lower() for w in first_stage()} | {w.lower() for w in earlier}
    gap, dropped = [], []
    for line in (HERE / part["list"]).read_text().splitlines():
        if not line.strip() or line.startswith("#"):
            continue
        word, level = line.split("|")
        if level not in part["levels"]:
            continue
        if word.lower() in taken:
            continue
        if word in ALIASES:
            dropped.append(word)
            continue
        if word in BRITISH:
            if BRITISH[word] is None:
                dropped.append(word)
                continue
            word = BRITISH[word]
        word = AMERICAN.get(word, word)
        if word.lower() in taken:
            # The American spelling is already taught, as with humour and humor.
            dropped.append(word)
            continue
        gap.append(word)
    return gap + (list(AMERICAN_ONLY) if key == "a" else []), dropped


def read_plan():
    lessons, part = [], "a"
    for line in (HERE / "plan.tsv").read_text().splitlines():
        if not line.strip() or line.startswith("#"):
            continue
        if line.startswith("@"):
            part = line[1:].strip()
            if part not in PARTS:
                raise SystemExit(f"plan.tsv: unknown part {line!r}")
            continue
        number, title, words = line.split("|")
        lessons.append({"lesson": int(number), "title": title.strip(), "part": part,
                        "words": [w.strip() for w in words.split(",")]})
    return lessons


def target_pattern(word, form=None):
    if form:
        return re.compile(r"\b" + re.escape(form) + r"\b", re.I)
    lemma = re.escape(word)
    forms = [lemma, lemma + "(?:s|es|ed|d|ing|er|est|'s)"]
    if word.endswith("e"):
        forms.append(re.escape(word[:-1]) + "(?:ed|ing)")
    if word.endswith("y"):
        forms.append(re.escape(word[:-1]) + "(?:ies|ied|ier|iest)")
    if re.search(r"[^aeiou][aeiou][^aeiouwxy]$", word):
        forms.append(lemma + re.escape(word[-1]) + "(?:ed|ing|er)")
    return re.compile(r"\b(?:" + "|".join(forms) + r")\b", re.I)


def unknown(text, known):
    missing = []
    for token in re.findall(r"[a-z]+(?:'[a-z]+)?", text.lower().replace("’", "'")):
        parts = [token] + token.split("'")
        if not any(stem in known for part in parts for stem in stems(part)):
            missing.append(token)
    return missing


def load_lesson(number):
    file = HERE / "lessons" / f"{number:02d}.json"
    return json.loads(file.read_text()) if file.is_file() else None


def check_lesson(plan, source, known_before, ipa_letters, problems):
    where = f"lesson {plan['lesson']}"
    if source is None:
        problems.append(f"{where}: lessons/{plan['lesson']:02d}.json is missing")
        return
    if source.get("lesson") != plan["lesson"] or source.get("title") != plan["title"]:
        problems.append(f"{where}: lesson number or title differs from plan.tsv")
    entries = source.get("words", [])
    if [e.get("word") for e in entries] != plan["words"]:
        problems.append(f"{where}: the words differ from plan.tsv (same words, same order)")
    known = set(known_before)
    for entry in entries:
        word = entry.get("word", "")
        spot = f"{where} {word}"
        for field in ("word", "pos", "meaning", "ipa", "example", "translation", "cue"):
            if not str(entry.get(field, "")).strip():
                problems.append(f"{spot}: {field} is required")
        known.update(spelled(word))
        ipa = entry.get("ipa", "")
        if set(ipa) - ipa_letters:
            problems.append(f"{spot}: pronunciation uses symbols the voice cannot read: {sorted(set(ipa) - ipa_letters)}")
        example = entry.get("example", "")
        if not target_pattern(word, entry.get("form")).search(example):
            problems.append(f"{spot}: \"{example}\" does not use the word (set \"form\" for an irregular form)")
        missing = sorted(set(unknown(example, known)))
        if missing:
            problems.append(f"{spot}: \"{example}\" uses words not yet taught: {missing}")
        cue = entry.get("cue", "")
        if not re.search(r"[一-鿿]", cue) or len(cue) > MAX_CUE_LENGTH or "\n" in cue:
            problems.append(f"{spot}: the cue must be one Chinese sentence of at most {MAX_CUE_LENGTH} characters")
        stray = sorted(set(NOT_READ_ALOUD.findall(cue + entry.get("meaning", ""))))
        if stray:
            problems.append(f"{spot}: the cue and the meaning are read aloud, and the voice cannot read {stray}")
        if not re.search(r"[一-鿿]", entry.get("meaning", "")) or not re.search(r"[一-鿿]", entry.get("translation", "")):
            problems.append(f"{spot}: meaning and translation must be Chinese")
    dialogue = source.get("dialogue", {})
    lines, questions = dialogue.get("lines", []), dialogue.get("questions", [])
    part = PARTS[plan["part"]]
    if not dialogue.get("title") or not dialogue.get("scene"):
        problems.append(f"{where}: the dialogue needs a title and a scene")
    if len(lines) not in part["lines"]:
        problems.append(f"{where}: the dialogue needs {part['lines'][0]}-{part['lines'][-1]} lines, has {len(lines)}")
    if any(l.get("speaker") not in ("A", "B") or not l.get("text") or not l.get("translation") for l in lines):
        problems.append(f"{where}: every line needs speaker A/B, text and translation")
    if len(questions) != part["questions"]:
        problems.append(f"{where}: the dialogue needs {part['questions']} questions")
    for q in questions:
        options = q.get("options", [])
        if not q.get("question") or len(options) != 3 or len(set(options)) != 3 or q.get("answer") not in (0, 1, 2):
            problems.append(f"{where}: each question needs 3 distinct options and an answer index 0-2")
    spoken = " ".join(l.get("text", "") for l in lines)
    missing = sorted(set(unknown(spoken, known | NAMES)))
    if missing:
        problems.append(f"{where}: the dialogue uses words not yet taught: {missing}")
    if not any(target_pattern(w).search(spoken) for w in plan["words"]):
        problems.append(f"{where}: the dialogue uses none of the lesson's words")


def build(lessons_plan):
    words, course = [], []
    for plan in lessons_plan:
        source = load_lesson(plan["lesson"])
        ids = []
        for entry in source["words"]:
            senses = [s.strip() for s in re.split(r"[；;]", entry["meaning"]) if s.strip()]
            shown = "；".join(senses)
            answers = senses + [a for a in entry.get("answers", []) if a not in senses]
            item = {
                "id": "stage2." + slug(entry["word"]), "word": entry["word"], "meaning": shown,
                "pronunciation": entry["ipa"], "example": entry["example"], "translation": entry["translation"],
                "memoryCue": entry["cue"], "category": PARTS[plan["part"]]["category"], "lesson": plan["lesson"],
                "partOfSpeech": entry["pos"], "acceptedAnswers": answers + ([shown] if len(senses) > 1 else []),
                "formation": f"{entry['word']} · {shown}", "explanation": entry["cue"],
            }
            if entry.get("form"):
                item["exampleForm"] = entry["form"]
            words.append(item)
            ids.append(item["id"])
        dialogue = source["dialogue"]
        lesson = {"lesson": plan["lesson"], "title": plan["title"]}
        if PARTS[plan["part"]]["title"]:
            lesson["part"] = PARTS[plan["part"]]["title"]
        lesson.update({
            "wordIDs": ids,
            "dialogue": {"day": plan["lesson"], "title": dialogue["title"], "scene": dialogue["scene"],
                         "lines": dialogue["lines"], "questions": dialogue["questions"]},
        })
        course.append(lesson)
    return words, course


def dump(data):
    return json.dumps(data, ensure_ascii=False, indent=1) + "\n"


def main():
    parser = argparse.ArgumentParser(description=__doc__, formatter_class=argparse.RawDescriptionHelpFormatter)
    parser.add_argument("--check", action="store_true")
    parser.add_argument("--lesson", type=int, help="with --check: validate this lesson file only")
    parser.add_argument("--gap", action="store_true")
    parser.add_argument("--part", choices=sorted(PARTS), default="a", help="with --gap: the part to print")
    args = parser.parse_args()

    stage1 = first_stage()
    plan = read_plan()
    order = list(PARTS)
    if [order.index(lesson["part"]) for lesson in plan] != sorted(order.index(lesson["part"]) for lesson in plan):
        raise SystemExit("plan.tsv: the parts must follow one another in the order a, b1, b2")
    gaps, earlier = {}, []
    for key in order:
        gaps[key] = gap_words(key, earlier)
        # A part that is not planned yet leaves its words to be taught later.
        earlier += [w for lesson in plan if lesson["part"] == key for w in lesson["words"]]
    if args.gap:
        gap, dropped = gaps[args.part]
        print(f"{len(gap)} gap words, {len(dropped)} dropped as aliases or British words: {', '.join(dropped)}")
        print(", ".join(gap))
        return 0

    problems, notes = [], []
    taken_spellings = {w["word"].lower() for w in stage1}
    taken_ids = {w["id"] for w in stage1}
    ipa_letters = set("".join(w.get("pronunciation") or "" for w in stage1)) | {" "}
    planned = [w for lesson in plan for w in lesson["words"]]
    if [lesson["lesson"] for lesson in plan] != list(range(1, len(plan) + 1)):
        problems.append("plan.tsv: lesson numbers must run 1...N in order")
    for lesson in plan:
        if len(lesson["words"]) not in LESSON_SIZES:
            problems.append(f"lesson {lesson['lesson']}: {len(lesson['words'])} words, expected 11 or 12")
    repeated = sorted({w for w in planned if planned.count(w) > 1})
    if repeated:
        problems.append(f"taught more than once: {repeated}")
    lowered = [w.lower() for w in planned]
    if len(set(lowered)) != len(lowered):
        problems.append("two planned words differ only by case")
    slugs = [slug(w) for w in planned]
    if len(set(slugs)) != len(slugs):
        problems.append(f"two words share an id: {sorted({s for s in slugs if slugs.count(s) > 1})}")
    clash = sorted(set(lowered) & taken_spellings)
    if clash:
        problems.append(f"already taught in the first stage: {clash}")
    if {"stage2." + s for s in slugs} & taken_ids:
        problems.append("a stage2 id is already used by the first stage")
    for key in order:
        in_part = {w for lesson in plan if lesson["part"] == key for w in lesson["words"]}
        gap = set(gaps[key][0])
        if not in_part:
            if key != "a":
                notes.append(f"part {key} is not planned yet: {len(gap)} words wait")
            continue
        if in_part != gap:
            problems.append(f"plan.tsv and the gap of part {key} differ: only planned {sorted(in_part - gap)}, "
                            f"only in the gap {sorted(gap - in_part)}")
    cut = cut_candidates()
    if cut is None:
        notes.append("cut-candidates-v2.tsv is not in the repository: the clash check against it did not run")
    elif set(lowered) & cut:
        problems.append(f"clashes with cut candidates: {sorted(set(lowered) & cut)}")

    known = set(ALWAYS_KNOWN)
    for word in stage1:
        known.update(spelled(word["word"]))
    examples = []
    for lesson in plan:
        source = load_lesson(lesson["lesson"])
        if args.lesson is None or args.lesson == lesson["lesson"]:
            check_lesson(lesson, source, known, ipa_letters, problems)
        for word in lesson["words"]:
            known.update(spelled(word))
        if source:
            examples += [e.get("example", "") for e in source.get("words", [])]
    if args.lesson is None:
        for text in sorted({e for e in examples if e and examples.count(e) > 1}):
            problems.append(f"\"{text}\" is the example of more than one word")

    complete = all(load_lesson(lesson["lesson"]) for lesson in plan)
    if not problems and complete and args.lesson is None:
        words, course = build(plan)
        outputs = ((CONTENT / "stage2-words.json", dump(words)), (CONTENT / "stage2-course.json", dump(course)))
        if args.check:
            for file, text in outputs:
                if not file.is_file() or file.read_text() != text:
                    problems.append(f"{file.name} is out of date: run build_stage2.py")
        else:
            for file, text in outputs:
                file.write_text(text)
            print(f"wrote {len(words)} words in {len(course)} lessons")
    print(f"stage2: {len(planned)} words in {len(plan)} lessons, {len(problems)} problems")
    for line in notes:
        print(" note:", line)
    for line in problems:
        print(" -", line)
    return 1 if problems else 0


if __name__ == "__main__":
    sys.exit(main())
