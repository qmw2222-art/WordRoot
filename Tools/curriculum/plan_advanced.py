"""Decide which family words leave the 100-day main line and become 进阶 (map-only) words.

A word stays in the main line when it is an everyday word (KEEP below, hand-curated for an
A2-level learner) or when the lesson text of its day depends on it (bridge sentence,
dialogue, speaking mission, transfer prompts, starter examples).
Writes WordRoot/Content/advanced-words.json and prints a per-day load report.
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
