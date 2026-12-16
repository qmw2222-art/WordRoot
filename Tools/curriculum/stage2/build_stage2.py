"""Build the second-stage course (common Oxford A1–A2 words the 100-day course does not teach).

Sources, all in this folder:
  oxford-a1-a2.tsv   the Oxford 3000 headwords at A1–A2
  plan.tsv           lesson number | title | the lesson's words, in teaching order
  lessons/NN.json    the authored entries and the dialogue of lesson NN

Output: WordRoot/Content/stage2-words.json (ids "stage2.<slug>") and stage2-course.json.

Usage: python3 Tools/curriculum/stage2/build_stage2.py            write the two files
       python3 Tools/curriculum/stage2/build_stage2.py --check    validate sources and that the files are current
       python3 Tools/curriculum/stage2/build_stage2.py --check --lesson 7   validate one lesson file only
       python3 Tools/curriculum/stage2/build_stage2.py --gap      print the gap computation

An example sentence may only use first-stage words, second-stage words of earlier lessons, and the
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

LEVELS = ("A1", "A2")
# The same word under another spelling. The first stage already teaches the right-hand side,
# or (None) the gap itself keeps the other spelling.
ALIASES = {"OK": "okay", "colour": "color", "grey": "gray", "behaviour": "behavior", "traveller": "traveler",
           "programme": None, "practise": None}
# The course uses American pronunciation, so these headwords take their American spelling.
AMERICAN = {"centre": "center", "favourite": "favorite", "jewellery": "jewelry", "kilometre": "kilometer",
            "metre": "meter", "neighbour": "neighbor", "theatre": "theater", "maths": "math", "mum": "mom",
            "per cent": "percent"}
# British words in the Oxford list. The course teaches American English, so each one gives way to the
# American word, or (None) is left out because the gap already teaches the American word.
BRITISH = {"biscuit": "cookie", "cinema": "movie theater", "rubbish": "garbage", "bin": "trash",
           "trainer": "sneaker", "mobile": "cell phone", "term": "semester", "railway": "railroad",
           "underground": "subway", "towards": "toward", "any more": "anymore", "washing": "laundry",
           "lorry": None, "petrol": None, "pub": None}
# American words the Oxford list has no entry for.
AMERICAN_ONLY = ("fries",)
LESSON_SIZES = (11, 12)
LINE_COUNTS = range(6, 9)
MAX_CUE_LENGTH = 60
CATEGORY = "第二阶段常用词"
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


def gap_words():
    taken = {w["word"].lower() for w in first_stage()}
    gap, dropped = [], []
    for line in (HERE / "oxford-a1-a2.tsv").read_text().splitlines():
        if not line.strip() or line.startswith("#"):
            continue
        word, level = line.split("|")
        if level not in LEVELS:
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
        gap.append(AMERICAN.get(word, word))
    return gap + list(AMERICAN_ONLY), dropped


def read_plan():
    lessons = []
    for line in (HERE / "plan.tsv").read_text().splitlines():
        if not line.strip() or line.startswith("#"):
            continue
        number, title, words = line.split("|")
        lessons.append({"lesson": int(number), "title": title.strip(), "words": [w.strip() for w in words.split(",")]})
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
        if not re.search(r"[一-鿿]", entry.get("meaning", "")) or not re.search(r"[一-鿿]", entry.get("translation", "")):
            problems.append(f"{spot}: meaning and translation must be Chinese")
    dialogue = source.get("dialogue", {})
    lines, questions = dialogue.get("lines", []), dialogue.get("questions", [])
    if not dialogue.get("title") or not dialogue.get("scene"):
        problems.append(f"{where}: the dialogue needs a title and a scene")
    if len(lines) not in LINE_COUNTS:
        problems.append(f"{where}: the dialogue needs 6-8 lines, has {len(lines)}")
    if any(l.get("speaker") not in ("A", "B") or not l.get("text") or not l.get("translation") for l in lines):
        problems.append(f"{where}: every line needs speaker A/B, text and translation")
    if len(questions) != 2:
        problems.append(f"{where}: the dialogue needs 2 questions")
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
                "memoryCue": entry["cue"], "category": CATEGORY, "lesson": plan["lesson"],
                "partOfSpeech": entry["pos"], "acceptedAnswers": answers + ([shown] if len(senses) > 1 else []),
                "formation": f"{entry['word']} · {shown}", "explanation": entry["cue"],
            }
            if entry.get("form"):
                item["exampleForm"] = entry["form"]
            words.append(item)
            ids.append(item["id"])
        dialogue = source["dialogue"]
        course.append({
            "lesson": plan["lesson"], "title": plan["title"], "wordIDs": ids,
            "dialogue": {"day": plan["lesson"], "title": dialogue["title"], "scene": dialogue["scene"],
                         "lines": dialogue["lines"], "questions": dialogue["questions"]},
        })
    return words, course


def dump(data):
    return json.dumps(data, ensure_ascii=False, indent=1) + "\n"


def main():
    parser = argparse.ArgumentParser(description=__doc__, formatter_class=argparse.RawDescriptionHelpFormatter)
    parser.add_argument("--check", action="store_true")
    parser.add_argument("--lesson", type=int, help="with --check: validate this lesson file only")
    parser.add_argument("--gap", action="store_true")
    args = parser.parse_args()

    stage1 = first_stage()
    gap, dropped = gap_words()
    plan = read_plan()
    if args.gap:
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
    if set(planned) != set(gap):
        problems.append(f"plan.tsv and the gap differ: only planned {sorted(set(planned) - set(gap))}, "
                        f"only in the gap {sorted(set(gap) - set(planned))}")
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
