"""Write Tools/curriculum/day-reference.json: for each of the 100 days, its scene and the words first taught that day.

Content authors use it to keep pattern sentences and listening dialogues within known vocabulary.
"""
import glob
import json
from pathlib import Path

ROOT = Path(__file__).resolve().parents[2]
CONTENT = ROOT / "WordRoot" / "Content"


def load_days():
    path = json.loads((CONTENT / "learning-path.json").read_text())
    advanced = set(json.loads((CONTENT / "advanced-words.json").read_text()))
    courses = {c["id"]: c for n in ("daily", "travel", "other")
               for c in json.loads((CONTENT / f"course-{n}.json").read_text())}
    words = {w["id"]: w for w in json.loads((CONTENT / "basic-850.json").read_text())}
    for file in glob.glob(str(CONTENT / "family-*.json")):
        words.update({w["id"]: w for w in json.loads(Path(file).read_text())["words"]})
    seen, days = set(), []
    for number, entry in enumerate(path, start=1):
        course = courses[entry["unit"]]
        taught = [i for i in entry.get("familyIDs") or course["wordIDs"] if i not in advanced]
        # Build 53 on: `pacedIDs` replaces the everyday words of the days whose load was evened out.
        everyday = entry.get("pacedIDs") or entry["basicIDs"] + entry.get("coreIDs", [])
        ids = [i for i in dict.fromkeys(taught + everyday) if i not in seen]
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
