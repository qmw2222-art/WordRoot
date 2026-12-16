"""Write Tools/curriculum/day-reference.json: for each of the 100 days, its scene and the words first taught that day.

Content authors use it to keep pattern sentences and listening dialogues within known vocabulary.
"""
import glob
import json
from pathlib import Path

ROOT = Path(__file__).resolve().parents[2]
CONTENT = ROOT / "WordRoot" / "Content"
# Two ids for one use; the app teaches it once (WordSense.aliases in Lexicon.swift).
ALIASES = {"basic.wash": "wash.wash", "basic.form": "form.form.0",
           "basic.help": "help.help", "basic.work": "work.work", "basic.respect": "spect.respect"}


def trimmed_words():
    """Family words that are 进阶 only from build 57 on. Earlier editions still teach them."""
    return set(json.loads((CONTENT / "advanced-words-trimmed.json").read_text()))


def family_lists(path, courses, families):
    """The family words of each day before any is set aside as 进阶, exactly as the app lists them.

    A day without `familyIDs` teaches its unit's `wordIDs`; the first unit of a family (in unit order)
    also takes every family word the unit does not list, as on days 10, 63 and 72.
    """
    added, met = {}, set()
    for unit in sorted(courses):
        course = courses[unit]
        if course["familyID"] not in met:
            met.add(course["familyID"])
            listed = set(course["wordIDs"]) | {ALIASES.get(i, i) for i in course["basicIDs"]}
            added[unit] = [i for i in families[course["familyID"]] if i not in listed]
    return [entry.get("familyIDs") or courses[entry["unit"]]["wordIDs"] + added.get(entry["unit"], []) for entry in path]


def everyday_ids(entry):
    """The everyday words of a day in the current edition: build 57, else build 53, else build 51."""
    return entry.get("trimmedIDs") or entry.get("pacedIDs") or entry["basicIDs"] + entry.get("coreIDs", [])


def load_days():
    path = json.loads((CONTENT / "learning-path.json").read_text())
    advanced = set(json.loads((CONTENT / "advanced-words.json").read_text())) | trimmed_words()
    courses = {c["id"]: c for n in ("daily", "travel", "other")
               for c in json.loads((CONTENT / f"course-{n}.json").read_text())}
    words = {w["id"]: w for w in json.loads((CONTENT / "basic-850.json").read_text())}
    families = {}
    for file in glob.glob(str(CONTENT / "family-*.json")):
        family = json.loads(Path(file).read_text())
        families[family["id"]] = [w["id"] for w in family["words"]]
        words.update({w["id"]: w for w in family["words"]})
    seen, days = set(), []
    family_ids = family_lists(path, courses, families)
    for number, entry in enumerate(path, start=1):
        course = courses[entry["unit"]]
        taught = [i for i in family_ids[number - 1] if i not in advanced]
        # `pacedIDs` (build 53) and `trimmedIDs` (build 57) replace the everyday words of the days they changed.
        ids = [i for i in dict.fromkeys(ALIASES.get(i, i) for i in taught + everyday_ids(entry)) if i not in seen]
        seen.update(ids)
        days.append({
            "day": number, "title": course["title"], "scene": course["scene"],
            "dialogue": [line["text"] for line in course["dialogue"]],
            "newWords": [{"word": words[i]["word"], "meaning": words[i]["meaning"]} for i in ids if i in words],
            "newIDs": [i for i in ids if i in words],
        })
    return days


if __name__ == "__main__":
    days = [{key: value for key, value in day.items() if key != "newIDs"} for day in load_days()]
    (Path(__file__).parent / "day-reference.json").write_text(json.dumps(days, ensure_ascii=False, indent=1) + "\n")
    print(len(days), "days,", sum(len(d["newWords"]) for d in days), "words")
