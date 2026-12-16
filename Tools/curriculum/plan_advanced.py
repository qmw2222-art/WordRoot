"""Decide which family words leave the 100-day main line and become 进阶 (map-only) words.

A word stays in the main line when it is an everyday word (KEEP below, hand-curated for an
A2-level learner) or when the lesson text of its day depends on it (bridge sentence,
dialogue, speaking mission, transfer prompts, starter examples).
Writes WordRoot/Content/advanced-words.json and prints a per-day load report.

Build 57 (减负版) takes a further, hand-picked group out of the lessons (TRIMMED below) and writes
it to advanced-words-trimmed.json. The first file is unchanged: the editions before build 57 keep
teaching these words, so their saved lessons stay as they were.
"""
import glob
import json
import re
import sys
from pathlib import Path

CONTENT = Path(__file__).resolve().parents[2] / "WordRoot" / "Content"
MAX_FAMILY_SIZE_KEPT_WHOLE = 8  # the small everyday families stay complete

KEEP = set("""
audio audience audiobook
biology biography biological
chronic synchronize
credit incredible credible
predict prediction dictionary dictate predictable unpredictable
conduct produce reduce introduce production product reduction introduction educate educational conductor
transfer refer prefer differ reference preference difference offer suffer
graph paragraph photograph graphic graphics autograph
project reject object subject inject injection projector turn_down
dialogue apology technology psychology catalogue apologize
submit admit permit permission admission dismiss commit commitment
motion motor promote promotion motivate motivation movement motivated
sympathy pathetic
depend independent independence dependent pending suspend
phone telephone microphone
press express pressure expression impress impression impressive depress depression
interrupt interruption corrupt bankrupt abrupt
describe description prescribe prescription subscribe subscription script
sign signal signature significant
inspect respect prospect suspect aspect perspective spectacular inspection respectful
structure construct construction instruct instruction instructor destruction
extend extension intend intention attend attention pretend tend tendency
attract attractive attraction contract distract extract abstract subtract tractor distraction
reverse version diverse conversion
vision visible visual invisible supervisor supervise review preview revise revision
voice vocal vocabulary advocate
geography geology
""".split())

# Build 57: the second sense of a spelling whose lessons only use the first one.
TRIMMED_SENSES = """
sign.signal.3 vis.review.extra6 duc.conduct.behavior graph.paragraph.8 dict.dictate.order
cred.credit.attribute path.pathetic.extra6 vers.reverse.0
""".split()
# Build 57: the derivatives an A2 learner needs least, only on days that taught more than 13 new
# words and only as many as bring the day down to 13. None is used by a lesson text.
TRIMMED_DERIVATIVES = """
aud.audit.9
press.depress press.impressive press.expression
act.activate act.reaction
sign.significant.7
direct.redirect
vis.supervise.7 vis.supervisor.8 vis.revision.extra2 vis.visual.4
fer.differ fer.refer fer.reference fer.preference
duc.production duc.reduction duc.educate duc.educational duc.conduct duc.conductor
pend.independence
graph.autograph.4 graph.graphic.1
log.psychology.7
mot.motivate.8 mot.motivated.extra3 mot.motivation.extra2 mot.promote.3 mot.promotion.4
mit.commitment
spect.prospect
rupt.abrupt
ten.tendency.extra2 ten.tend.extra1
struct.destruction
scrib.prescribe
tract.subtract tract.tractor tract.abstract
ject.injection ject.subject
""".split()
TRIMMED = TRIMMED_SENSES + TRIMMED_DERIVATIVES


def trimmed_problems(courses, path, word_of, advanced):
    """A trimmed word must be a taught family word that no text of its days depends on."""
    patterns = json.loads((CONTENT / "patterns.json").read_text())
    listening = json.loads((CONTENT / "listening.json").read_text())
    course_of = {c["id"]: c for c in courses}
    problems = []
    if len(set(TRIMMED)) != len(TRIMMED):
        problems.append("TRIMMED lists a word twice")
    for word_id in TRIMMED:
        if word_id not in word_of or word_id in advanced:
            problems.append(f"{word_id}: not a family word the lessons teach")
            continue
        spelling = re.compile(r"\b" + re.escape(word_of[word_id]["word"].lower()) + r"(?:s|es|d|ed|ing)?\b")
        for number, entry in enumerate(path, start=1):
            course = course_of[entry["unit"]]
            taught = entry.get("familyIDs") or course["wordIDs"]
            if word_id not in taught:
                continue
            examples = entry.get("pacedExamples") or entry.get("examples", [])
            if word_id == course["bridge"]["familyID"] or any(word_id in e["ids"] for e in examples):
                problems.append(f"{word_id}: day {number} builds its bridge or starter sentence on it")
            texts = [course["bridge"]["text"], course["transfer"]["answer"], course["nextTransfer"]["answer"]]
            texts += [line["text"] for line in course["dialogue"]]
            for mission in (course["mission"], course.get("beginnerMission") or {}):
                for turn in mission.get("turns", []):
                    texts += [turn["partner"], turn["reply"]]
            texts += [" ".join(p["text"] for p in e["pieces"]) for e in examples]
            texts += [e["text"] for e in patterns[number - 1]["examples"]] + [d["answer"] for d in patterns[number - 1]["drills"]]
            texts += [line["text"] for line in listening[number - 1]["lines"]]
            # Another sense of the same spelling stays in the lesson; the texts were read by hand and use that one.
            twin = any(i != word_id and i not in advanced and i not in TRIMMED
                       and word_of[i]["word"].lower() == word_of[word_id]["word"].lower() for i in taught)
            if not twin and any(spelling.search(text.lower()) for text in texts):
                problems.append(f"{word_id}: a text of day {number} uses it")
    return problems


def main():
    courses = [c for n in ("daily", "travel", "other") for c in json.loads((CONTENT / f"course-{n}.json").read_text())]
    path = json.loads((CONTENT / "learning-path.json").read_text())
    day_of_unit = {entry["unit"]: i + 1 for i, entry in enumerate(path)}
    families = [json.loads(Path(f).read_text()) for f in sorted(glob.glob(str(CONTENT / "family-*.json")))]
    word_of = {w["id"]: w for f in families for w in f["words"]}

    def lesson_text(course, entry):
        parts = [course["bridge"]["text"], course["transfer"]["answer"], course["nextTransfer"]["answer"]]
        parts += [line["text"] for line in course["dialogue"]]
        for mission in (course["mission"], course.get("beginnerMission") or {}):
            for turn in mission.get("turns", []):
                parts += [turn["partner"], turn["reply"]]
        parts += [" ".join(p["text"] for p in ex["pieces"]) for ex in entry.get("examples", [])]
        return " ".join(parts).lower()

    # Pass 1: a word needed by any lesson text stays in the main line on every day.
    needed, large = set(), {}
    for course in courses:
        entry = path[day_of_unit[course["id"]] - 1]
        family = next(f for f in families if f["id"] == course["familyID"])
        large[course["id"]] = len(family["words"]) > MAX_FAMILY_SIZE_KEPT_WHOLE
        text = lesson_text(course, entry)
        needed.add(course["bridge"]["familyID"])
        needed.update(i for ex in entry.get("examples", []) for i in ex["ids"])
        for word_id in entry.get("familyIDs") or course["wordIDs"]:
            if re.search(r"\b" + re.escape(word_of[word_id]["word"].lower()), text):
                needed.add(word_id)

    def stays(word_id):
        return word_id in needed or word_of[word_id]["word"].replace(" ", "_") in KEEP

    # Pass 2: report the load of words met for the first time on each day.
    advanced, seen, report = set(), set(), []
    for entry in path:
        course = next(c for c in courses if c["id"] == entry["unit"])
        taught = entry.get("familyIDs") or course["wordIDs"]
        kept = [i for i in taught if not large[course["id"]] or stays(i)]
        advanced.update(i for i in taught if i not in kept)
        before = len([i for i in taught + entry["basicIDs"] if i not in seen])
        after = len([i for i in kept + entry["basicIDs"] if i not in seen])
        seen.update(taught + entry["basicIDs"])
        report.append((day_of_unit[course["id"]], course["familyID"].split(".")[1], before, after))

    (CONTENT / "advanced-words.json").write_text(json.dumps(sorted(advanced), ensure_ascii=False, indent=1) + "\n")
    problems = trimmed_problems(courses, path, word_of, advanced)
    if problems:
        print("\n".join(problems))
        raise SystemExit(1)
    (CONTENT / "advanced-words-trimmed.json").write_text(json.dumps(sorted(TRIMMED), ensure_ascii=False, indent=1) + "\n")
    print("trimmed in build 57:", len(TRIMMED_SENSES), "senses and", len(TRIMMED_DERIVATIVES), "derivatives")
    loads = [after for _, _, _, after in report]
    print("advanced:", len(advanced), "of", len(word_of), "family words")
    print("new items per day:", loads)
    print("mean %.1f max %d days>=16: %d  total %d" % (sum(loads) / len(loads), max(loads), sum(l >= 16 for l in loads), sum(loads)))
    if "-v" in sys.argv:
        for day, root, before, after in report:
            if before != after:
                print(f"D{day} {root}: new items {before}->{after}")


if __name__ == "__main__":
    main()
