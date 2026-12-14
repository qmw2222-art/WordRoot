"""Merge Tools/curriculum/core-words.tsv into the lexicon and schedule the words on the 100-day path.

Each word becomes a basic entry (id "basic.<word>") appended to basic-850.json. Words go to the
earliest days that still have room, in file order, so the most useful ones are learned first.
Re-running is safe: existing core entries are replaced and the schedule is rebuilt.
"""
import json
from pathlib import Path

ROOT = Path(__file__).resolve().parents[2]
CONTENT = ROOT / "WordRoot" / "Content"
DAILY_NEW_WORD_TARGET = 14   # a day at or above this load gets no core words
MAX_CORE_WORDS_PER_DAY = 4
EARLY_DAYS = 40             # pronouns, be, numbers and greetings cannot wait for a light day
EARLY_CORE_WORDS_PER_DAY = 2
CATEGORY = "核心高频词"


def read_entries():
    entries = []
    for line in (Path(__file__).parent / "core-words.tsv").read_text().splitlines():
        if not line.strip() or line.startswith("#"):
            continue
        word, part, meaning, ipa, example, translation, cue = [f.strip() for f in line.split("|")]
        answers = meaning.split(";")
        shown = "；".join(answers)
        entries.append({
            "id": "basic." + word.lower(), "word": word, "meaning": shown, "pronunciation": ipa,
            "example": example, "translation": translation, "memoryCue": cue, "category": CATEGORY,
            "partOfSpeech": part, "acceptedAnswers": answers + ([shown] if len(answers) > 1 else []),
            "formation": f"{word} · {shown}", "explanation": cue,
        })
    return entries


def main():
    basic_file = CONTENT / "basic-850.json"
    basic = [w for w in json.loads(basic_file.read_text()) if w.get("category") != CATEGORY]
    taken = {w["word"].lower() for w in basic} | {w["id"] for w in basic}
    core = [e for e in read_entries() if e["word"].lower() not in taken and e["id"] not in taken]
    skipped = [e["word"] for e in read_entries() if e not in core]

    path_file = CONTENT / "learning-path.json"
    path = json.loads(path_file.read_text())
    advanced = set(json.loads((CONTENT / "advanced-words.json").read_text()))
    courses = {c["id"]: c for n in ("daily", "travel", "other")
               for c in json.loads((CONTENT / f"course-{n}.json").read_text())}
    seen, queue = set(), [e["id"] for e in core]
    for number, entry in enumerate(path, start=1):
        taught = [i for i in entry.get("familyIDs") or courses[entry["unit"]]["wordIDs"] if i not in advanced]
        load = len({i for i in taught + entry["basicIDs"] if i not in seen})
        seen.update(taught + entry["basicIDs"])
        room = max(EARLY_CORE_WORDS_PER_DAY if number <= EARLY_DAYS else 0,
                   min(MAX_CORE_WORDS_PER_DAY, DAILY_NEW_WORD_TARGET - load))
        entry.pop("coreIDs", None)
        if room and queue:
            entry["coreIDs"], queue = queue[:room], queue[room:]
        entry["_load"] = load + len(entry.get("coreIDs", []))
    if queue:
        raise SystemExit(f"{len(queue)} core words did not fit; raise the limits")

    loads = [entry.pop("_load") for entry in path]
    last = max(i + 1 for i, e in enumerate(path) if e.get("coreIDs"))
    day_of = {i: n + 1 for n, e in enumerate(path) for i in e.get("coreIDs", [])}
    for e in core:
        e["assigned"] = day_of[e["id"]]
    basic_file.write_text(json.dumps(basic + core, ensure_ascii=False, indent=2) + "\n")
    path_file.write_text(json.dumps(path, ensure_ascii=False, indent=2) + "\n")
    print("core words:", len(core), "skipped (already taught):", skipped)
    print("last day with a core word:", last)
    print("new words per day:", loads)
    print("mean %.1f max %d total %d" % (sum(loads) / len(loads), max(loads), sum(loads)))


if __name__ == "__main__":
    main()
