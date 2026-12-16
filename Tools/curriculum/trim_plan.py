"""Build 57 (减负版): days 16-100 teach at most 13 new words a day. Days 1-15 keep their word lists.

Three things lighten a day, in this order:
1. Aliases (ALIASES in day_reference.py): a word taught under two ids counts once.
2. Family words that become 进阶 from this edition on (TRIMMED in plan_advanced.py, written to
   advanced-words-trimmed.json). They stay in the map; the lessons skip them.
3. This script: the everyday words still over the limit move to the nearest later day with room
   (an earlier one only when no later day has any). The word that goes is the one the lesson
   texts need least until its new day: a sentence of its own day counts five times as much as a
   sentence of a day in between, so a word its own day never uses goes first unless the days in
   between lean on it heavily. The word a bridge sentence needs, the words of a starter example
   and words that a later day lists again never move.

The result is written to learning-path.json as `trimmedIDs`: the everyday words of that day in the
new edition. `basicIDs`, `coreIDs` and `pacedIDs` stay untouched, so a lesson opened in an earlier
edition can still be shown exactly as it was.

Usage: python3 Tools/curriculum/trim_plan.py            plan and write
       python3 Tools/curriculum/trim_plan.py --report   plan and print, write nothing
"""
import json
import re
import sys
from collections import Counter
from pathlib import Path

sys.path.insert(0, str(Path(__file__).parent))
from day_reference import ALIASES, CONTENT, family_lists, trimmed_words  # noqa: E402
from pace_plan import day_sentences, load  # noqa: E402
from validate_content import stems  # noqa: E402

DAILY_LIMIT = 13
FIRST_DAY = 16
OWN_DAY_WEIGHT = 5   # a sentence of the word's own day against one of a day before its new day


def sentence_counts(sentences):
    count = Counter()
    for sentence in sentences:
        for token in re.findall(r"[a-z]+(?:'[a-z]+)?", sentence.lower()):
            count.update({stem for part in [token] + token.split("'") for stem in stems(part)})
    return count


def plan():
    path, advanced, courses, words = load()
    advanced = advanced | trimmed_words()
    patterns = json.loads((CONTENT / "patterns.json").read_text())
    listening = json.loads((CONTENT / "listening.json").read_text())

    families = {}
    for file in sorted(CONTENT.glob("family-*.json")):
        data = json.loads(file.read_text())
        families[data["id"]] = [w["id"] for w in data["words"]]
    listed_family = family_lists(path, courses, families)
    family, everyday, usage, fixed = {}, {}, {}, {}
    for number, entry in enumerate(path, start=1):
        course = courses[entry["unit"]]
        family[number] = [i for i in listed_family[number - 1] if i not in advanced]
        everyday[number] = list(dict.fromkeys(entry.get("pacedIDs") or entry["basicIDs"] + entry.get("coreIDs", [])))
        examples = entry.get("pacedExamples") or entry.get("examples", [])
        texts = day_sentences(number, entry, course, patterns, listening)
        usage[number] = sentence_counts(texts + [" ".join(p["text"] for p in e["pieces"]) for e in examples])
        fixed[number] = {course["bridge"]["basicID"]} | {i for e in examples for i in e["ids"]}
    days = range(1, len(path) + 1)
    listed = Counter(i for n in days for i in everyday[n])

    def new_words():
        seen, result = set(), {}
        for n in days:
            ids = [i for i in dict.fromkeys(ALIASES.get(i, i) for i in family[n] + everyday[n]) if i not in seen]
            seen.update(ids)
            result[n] = ids
        return result

    before = new_words()
    room = {n: DAILY_LIMIT - len(before[n]) for n in days if n >= FIRST_DAY}
    moves = []
    for source in range(FIRST_DAY, len(path) + 1):
        while room[source] < 0:
            later = [n for n in room if n > source and room[n] > 0]
            earlier = [n for n in room if n < source and room[n] > 0]
            if not later and not earlier:
                raise SystemExit(f"day {source}: no day has room for another word")
            target = min(later) if later else max(earlier)
            between = range(source + 1, target)

            def cost(word_id):
                key = words[word_id]["word"].lower()
                return OWN_DAY_WEIGHT * usage[source][key] + sum(usage[n][key] for n in between)

            movable = [i for i in everyday[source]
                       if i in before[source] and i not in fixed[source] and listed[i] == 1
                       and words[i]["word"].isalpha()
                       and not any(courses[path[n - 1]["unit"]]["bridge"]["basicID"] == i for n in between)]
            if not movable:
                raise SystemExit(f"day {source}: no everyday word can move")
            # Ties go to the word taught last that day.
            word_id = min(reversed(movable), key=cost)
            everyday[source].remove(word_id)
            everyday[target].append(word_id)
            before[source].remove(word_id)
            room[source] += 1
            room[target] -= 1
            own = usage[source][words[word_id]["word"].lower()]
            moves.append((word_id, source, target, own, cost(word_id) - OWN_DAY_WEIGHT * own))
    after = new_words()
    over = [(n, len(after[n])) for n in days if n >= FIRST_DAY and len(after[n]) > DAILY_LIMIT]
    if over:
        raise SystemExit(f"still over the limit: {over}")
    return path, words, everyday, moves, after


def main():
    path, words, everyday, moves, after = plan()
    changed = {day for _, source, target, _, _ in moves for day in (source, target)}
    for number, entry in enumerate(path, start=1):
        entry.pop("trimmedIDs", None)
        if number in changed:
            entry["trimmedIDs"] = everyday[number]
    loads = [len(after[n]) for n in sorted(after)]
    print("new words per day:", loads)
    print("days 16-100: max", max(loads[FIRST_DAY - 1:]), "sum", sum(loads[FIRST_DAY - 1:]), "all days", sum(loads))
    print("moved everyday words:", len(moves))
    for word_id, source, target, own, between in moves:
        print(f"  D{source} -> D{target}: {words[word_id]['word']} ({word_id}); used that day {own}, before its new day {between}")
    if "--report" in sys.argv:
        return
    (CONTENT / "learning-path.json").write_text(json.dumps(path, ensure_ascii=False, indent=2) + "\n")
    print("written")


if __name__ == "__main__":
    main()
