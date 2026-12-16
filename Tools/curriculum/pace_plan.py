"""Flatten the start of the 100-day path: at most 8 new words on day 1 and 12 on days 2-15.

The everyday and core words that no longer fit are taught later. The most used ones slide to the
next early day with room; the least used ones move to the light days 76-100. Family words and the
word each lesson's bridge sentence needs stay on their day. Days 16-75 are not changed.

The result is written to learning-path.json as `pacedIDs` (the everyday words of that day in the
new edition) next to the untouched `basicIDs` / `coreIDs`, so lessons opened in an earlier edition
can still be shown exactly as they were. first-days.tsv supplies the teaching order and the example
sentence of every word of days 1-10; the sentences are copied into the lexicon and into
`pacedExamples`.

Usage: python3 Tools/curriculum/pace_plan.py            plan and write
       python3 Tools/curriculum/pace_plan.py --report   plan and print, write nothing
"""
import glob
import json
import re
import sys
from collections import Counter
from pathlib import Path

sys.path.insert(0, str(Path(__file__).parent))
from validate_content import stems  # noqa: E402

ROOT = Path(__file__).resolve().parents[2]
CONTENT = ROOT / "WordRoot" / "Content"
FIRST_DAYS = Path(__file__).parent / "first-days.tsv"

FIRST_DAY_LIMIT = 8
DAILY_LIMIT = 12
EARLY_DAYS = 15
LATE_DAYS = range(76, 101)
AUTHORED_DAYS = 10
# The words a beginner needs before any sentence can be understood.
STARTERS = {1: ["basic.i", "basic.this", "basic.is", "basic.yes"],
            2: ["basic.you", "basic.a", "basic.the", "basic.thanks"]}
# Too common in daily speech to wait until day 76, however rarely the early lessons use them.
EVERYDAY = set("""no some have get may out please am cold need go to again little help are it here not good and or
my your food where from near what can store how much money do keep want we in put make be hello bread with sorry
okay one the say about why slow two three on see so bad together know they take bag you give of she me these those
first number today think four five six seven eight nine ten hi house mother father brother sister boy girl""".split())
NUMBERS = ["one", "two", "three", "four", "five", "six", "seven", "eight", "nine", "ten"]
# Two ids for one use; the app teaches it once. The build-53 plan was made with these two and must
# keep giving the same `pacedIDs`; the aliases added since are in day_reference.py and trim_plan.py.
ALIASES = {"basic.wash": "wash.wash", "basic.form": "form.form.0"}
EARLY_USE_WEIGHT = 2.0      # used in days 1-25
LATER_USE_WEIGHT = 0.5      # used in days 26-75
OWN_DAY_WEIGHT = 6.0        # used by the lesson, pattern or dialogue of the day itself
EARLY_USE_UNTIL = 25
LATE_FROM = LATE_DAYS.start
# Memory cues that quoted the sentence a word used to have.
CUES = {
    "basic.this": "用手指着身边的一个东西说 this。this water 就是「这水」。",
    "basic.a": "a 指一个，a box 就是「一个箱子」。后面的词以元音开头时改用 an，比如 an apple。",
    "basic.the": "双方都知道说的是哪一个时，用 the。the box 就是「那个箱子」。",
    "basic.need": "I need water 是「我需要水」。",
    "basic.no": "不想要米饭时可以说 No rice, thanks。no 放在不要的东西前。",
    "basic.do": "do 指做一件事。问「我能做什么」就说 What can I do?",
    "basic.have": "have 可以说手里有什么。I have a box 就是「我有一个箱子」。",
}


def load():
    path = json.loads((CONTENT / "learning-path.json").read_text())
    advanced = set(json.loads((CONTENT / "advanced-words.json").read_text()))
    courses = {c["id"]: c for n in ("daily", "travel", "other")
               for c in json.loads((CONTENT / f"course-{n}.json").read_text())}
    words = {w["id"]: w for w in json.loads((CONTENT / "basic-850.json").read_text())}
    for file in glob.glob(str(CONTENT / "family-*.json")):
        words.update({w["id"]: w for w in json.loads(Path(file).read_text())["words"]})
    return path, advanced, courses, words


def family_ids(entry, course, advanced):
    return [i for i in entry.get("familyIDs") or course["wordIDs"] if i not in advanced]


def day_sentences(number, entry, course, patterns, listening):
    parts = [course["bridge"]["text"], course["transfer"]["answer"], course["nextTransfer"]["answer"]]
    parts += [line["text"] for line in course["dialogue"]]
    for mission in (course["mission"], course.get("beginnerMission") or {}):
        for turn in mission.get("turns", []):
            parts += [turn["partner"], turn["reply"]]
    pattern, dialogue = patterns[number - 1], listening[number - 1]
    parts += [e["text"] for e in pattern["examples"]] + [d["answer"] for d in pattern["drills"]]
    parts += [line["text"] for line in dialogue["lines"]]
    return parts


def usage_by_day(path, courses):
    patterns = json.loads((CONTENT / "patterns.json").read_text())
    listening = json.loads((CONTENT / "listening.json").read_text())
    result = []
    for number, entry in enumerate(path, start=1):
        count = Counter()
        for sentence in day_sentences(number, entry, courses[entry["unit"]], patterns, listening):
            for token in re.findall(r"[a-z]+(?:'[a-z]+)?", sentence.lower()):
                for part in [token] + token.split("'"):
                    count.update(set(stems(part)))
        result.append(count)
    return result


def read_first_days():
    """day | word id | translation | piece=gloss / piece=gloss ..."""
    rows = []
    if not FIRST_DAYS.exists():
        return rows
    for line in FIRST_DAYS.read_text().splitlines():
        if not line.strip() or line.startswith("#"):
            continue
        day, word_id, translation, pieces = [field.strip() for field in line.split("|")]
        parsed = [dict(zip(("text", "meaning"), (p.strip() for p in piece.split("=", 1)))) for piece in pieces.split(" / ")]
        rows.append({"day": int(day), "id": word_id, "translation": translation, "pieces": parsed})
    return rows


def plan(path, advanced, courses, words):
    usage = usage_by_day(path, courses)
    early, later = Counter(), Counter()
    for number, count in enumerate(usage, start=1):
        if number <= EARLY_USE_UNTIL:
            early.update(count)
        elif number < LATE_FROM:
            later.update(count)

    def spelling(word_id):
        return words[word_id]["word"].lower()

    def score(word_id, day):
        key = spelling(word_id)
        return EARLY_USE_WEIGHT * early[key] + LATER_USE_WEIGHT * later[key] + OWN_DAY_WEIGHT * usage[day - 1][key]

    # What each day teaches for the first time in the build-51 edition.
    seen, first_new, fixed, movable, origin = set(), [], {}, {}, {}
    for number, entry in enumerate(path, start=1):
        course = courses[entry["unit"]]
        family = family_ids(entry, course, advanced)
        everyday = list(dict.fromkeys(entry["basicIDs"] + entry.get("coreIDs", [])))
        new = [i for i in dict.fromkeys(family + everyday)
               if i not in seen and (i not in ALIASES or ALIASES[i] not in seen | set(family))]
        seen.update(new)
        first_new.append(new)
        if number <= EARLY_DAYS:
            starters = [i for day, ids in STARTERS.items() for i in ids]
            fixed[number] = [i for i in new if i in family or i == course["bridge"]["basicID"]]
            movable[number] = [i for i in new if i not in fixed[number] and i not in starters]
            for i in movable[number]:
                origin[i] = number
    for day, ids in STARTERS.items():
        fixed[day] = fixed[day] + [i for i in ids if i not in fixed[day]]

    limit = {day: FIRST_DAY_LIMIT if day == 1 else DAILY_LIMIT for day in range(1, EARLY_DAYS + 1)}
    surplus = sum(len(fixed[d]) + len(movable[d]) for d in limit) - sum(limit.values())
    ranked = sorted(origin, key=lambda i: (spelling(i) in EVERYDAY, score(i, origin[i]), -origin[i]))
    moved_late = ranked[:max(0, surplus)]
    staying = set(origin) - set(moved_late)

    assigned, carried = {}, []
    for day in range(1, EARLY_DAYS + 1):
        candidates = carried + [i for i in movable[day] if i in staying]
        room = limit[day] - len(fixed[day])
        if room < 0:
            raise SystemExit(f"day {day}: family and bridge words alone exceed the limit")
        # Today's own sentences come first; the rest keep the order they were waiting in.
        order = sorted(candidates, key=lambda i: (-usage[day - 1][spelling(i)], candidates.index(i)))
        kept = set(order[:room])
        assigned[day] = fixed[day] + [i for i in candidates if i in kept]
        carried = [i for i in candidates if i not in kept]
    # Count in order: the slots the number words won are handed out from one upwards.
    slots = [(day, index) for day in sorted(assigned) for index, i in enumerate(assigned[day]) if spelling(i) in NUMBERS]
    numbers = sorted((assigned[day][index] for day, index in slots), key=lambda i: NUMBERS.index(spelling(i)))
    for (day, index), word_id in zip(slots, numbers):
        assigned[day][index] = word_id
    # Whatever could not slide into a later early day joins the late group.
    moved_late += carried
    moved_late.sort(key=lambda i: -score(i, origin[i]))

    load = {day: len(first_new[day - 1]) for day in LATE_DAYS}
    added = {day: [] for day in LATE_DAYS}
    for word_id in moved_late:
        day = min(LATE_DAYS, key=lambda d: (load[d], d))
        if load[day] >= DAILY_LIMIT:
            raise SystemExit("days 76-100 have no room left under the daily limit")
        added[day].append(word_id)
        load[day] += 1
    return assigned, added, moved_late, first_new


def main():
    path, advanced, courses, words = load()
    assigned, added, moved_late, first_new = plan(path, advanced, courses, words)
    rows = read_first_days()
    authored = {}
    for row in rows:
        authored.setdefault(row["day"], []).append(row)

    problems = []
    for number, entry in enumerate(path, start=1):
        course = courses[entry["unit"]]
        family = set(family_ids(entry, course, advanced))
        entry.pop("pacedIDs", None)
        entry.pop("pacedExamples", None)
        if number in assigned:
            everyday = [i for i in assigned[number] if i not in family]
            if number <= AUTHORED_DAYS and rows:
                listed = [row["id"] for row in authored.get(number, [])]
                if sorted(listed) != sorted(assigned[number]):
                    problems.append(f"day {number}: first-days.tsv lists {sorted(set(listed) ^ set(assigned[number]))} differently from the plan")
                order = {word_id: index for index, word_id in enumerate(listed)}
                everyday.sort(key=lambda i: order.get(i, len(order)))
                entry["pacedExamples"] = [{"ids": [row["id"]], "translation": row["translation"], "pieces": row["pieces"]}
                                          for row in authored.get(number, [])]
            entry["pacedIDs"] = everyday
        elif number in added and added[number]:
            entry["pacedIDs"] = list(dict.fromkeys(entry["basicIDs"] + entry.get("coreIDs", []))) + added[number]
            # A moved word keeps the lesson sentence it had on its first day.
            kept = [{**phrase, "ids": [i for i in phrase["ids"] if i in added[number]]}
                    for early in path[:EARLY_DAYS] for phrase in early.get("examples", [])]
            kept = [phrase for phrase in kept if phrase["ids"]]
            if kept:
                entry["pacedExamples"] = entry.get("examples", []) + kept

    loads = [len(assigned[n]) if n in assigned else len(first_new[n - 1]) + len(added.get(n, [])) for n in range(1, 101)]
    print("new words per day:", loads)
    print("days 1-15:", loads[:15], "sum", sum(loads[:15]))
    print("days 76-100:", loads[75:], "sum", sum(loads[75:]))
    print("moved to days 76-100:", len(moved_late), [words[i]["word"] for i in moved_late])
    for day in sorted(assigned):
        print(f"D{day}:", ", ".join(words[i]["word"] for i in assigned[day]))
    if problems:
        print("\n".join(problems))
        raise SystemExit(1)
    if "--report" in sys.argv:
        return

    (CONTENT / "learning-path.json").write_text(json.dumps(path, ensure_ascii=False, indent=2) + "\n")
    if rows:
        sentence = {row["id"]: (" ".join(p["text"] for p in row["pieces"]), row["translation"]) for row in rows}
        files = [CONTENT / "basic-850.json"] + [Path(f) for f in sorted(glob.glob(str(CONTENT / "family-*.json")))]
        for file in files:
            data = json.loads(file.read_text())
            entries = data if isinstance(data, list) else data["words"]
            changed = False
            for word in entries:
                if word["id"] in sentence and (word["example"], word["translation"]) != sentence[word["id"]]:
                    old = word["translation"]
                    word["example"], word["translation"] = sentence[word["id"]]
                    word.pop("exampleReading", None)
                    word.pop("exampleForm", None)
                    # A cue may quote the old sentence; keep it in step with the new one.
                    for key in ("memoryCue", "explanation", "plainCue"):
                        if old in word.get(key, ""):
                            word[key] = word[key].replace(old, word["translation"])
                    changed = True
                cue = CUES.get(word["id"])
                if cue and word["memoryCue"] != cue:
                    if word["explanation"] == word["memoryCue"]:
                        word["explanation"] = cue
                    word["memoryCue"] = cue
                    changed = True
            if changed:
                file.write_text(json.dumps(data, ensure_ascii=False, indent=2) + "\n")
    print("written")


if __name__ == "__main__":
    main()
