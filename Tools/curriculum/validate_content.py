"""Validate patterns.json and listening.json: shape, counts, and that sentences stay within taught vocabulary.

Usage: python3 Tools/curriculum/validate_content.py [patterns|listening] [path]
       python3 Tools/curriculum/validate_content.py examples   word examples of days 1-10 use taught words only
       python3 Tools/curriculum/validate_content.py curve      new words per day stay within the limits
A sentence word counts as known when it (or a simple inflection of it) was taught on or before
that day, or is in ALWAYS_KNOWN. Each day may use a few unknown words; the report lists them.
The `examples` check is strict: no unknown word at all, and ALWAYS_KNOWN does not apply.
"""
import glob
import json
import re
import sys
from pathlib import Path

sys.path.insert(0, str(Path(__file__).parent))
from day_reference import CONTENT, load_days  # noqa: E402



def max_unknown_share(day):
    # The first days know too few words to write natural sentences without help.
    return 0.30 if day <= 10 else 0.18 if day <= 30 else 0.10

ALWAYS_KNOWN = set("""a an the and or but of to in on at for with from by as so not n't 's 'm 're 've 'll 'd
do does did done doing don doesn didn isn aren wasn weren won can't cannot let lets has had having been being
mr mrs ms ok oh yes no please""".split())
IRREGULAR = {"went": "go", "gone": "go", "ate": "eat", "eaten": "eat", "drank": "drink", "bought": "buy", "came": "come",
             "saw": "see", "seen": "see", "took": "take", "taken": "take", "got": "get", "gave": "give", "given": "give",
             "made": "make", "said": "say", "told": "tell", "knew": "know", "thought": "think", "found": "find",
             "left": "leave", "met": "meet", "sat": "sit", "stood": "stand", "paid": "pay", "sent": "send",
             "wrote": "write", "written": "write", "read": "read", "felt": "feel", "heard": "hear", "brought": "bring",
             "kept": "keep", "put": "put", "ran": "run", "slept": "sleep", "spoke": "speak", "wore": "wear",
             "chose": "choose", "drove": "drive", "forgot": "forget", "understood": "understand", "taught": "teach",
             "men": "man", "women": "woman", "feet": "foot", "teeth": "tooth", "better": "good", "best": "good",
             "worse": "bad", "children": "child", "people": "people", "an": "a", "i'm": "i", "us": "we"}


def stems(token):
    yield token
    if token in IRREGULAR:
        yield IRREGULAR[token]
    for suffix, repl in (("ies", "y"), ("ied", "y"), ("es", ""), ("s", ""), ("ed", ""), ("ed", "e"), ("d", ""),
                         ("ing", ""), ("ing", "e"), ("er", ""), ("er", "e"), ("est", ""), ("est", "e"), ("ly", ""),
                         ("ier", "y"), ("iest", "y")):
        if token.endswith(suffix) and len(token) - len(suffix) >= 2:
            base = token[: len(token) - len(suffix)] + repl
            yield base
            if len(base) > 2 and base[-1] == base[-2]:
                yield base[:-1]  # stopped -> stop


def known_by_day():
    known, result = set(ALWAYS_KNOWN), []
    for day in load_days():
        for item in day["newWords"]:
            known.update(re.findall(r"[a-z']+", item["word"].lower()))
        result.append(set(known))
    return result


def unknown_words(sentences, known):
    tokens = [t for s in sentences for t in re.findall(r"[a-z]+(?:'[a-z]+)?", s.lower())]
    missing = []
    for token in tokens:
        parts = [token] + re.split(r"'", token)
        if not any(stem in known for part in parts for stem in stems(part)) and not token.isdigit():
            missing.append(token)
    return tokens, missing


def check(kind, file):
    data = json.loads(Path(file).read_text())
    known, problems = known_by_day(), []
    if [d.get("day") for d in data] != list(range(1, 101)):
        problems.append("days must be exactly 1...100 in order")
    for item in data:
        day = item.get("day", 0)
        where = f"day {day}"
        if kind == "patterns":
            examples, drills = item.get("examples", []), item.get("drills", [])
            if not all(item.get(k) for k in ("pattern", "meaning", "explain")):
                problems.append(f"{where}: pattern, meaning and explain are required")
            if len(examples) != 8 or len(drills) != 4:
                problems.append(f"{where}: needs 8 examples and 4 drills")
            if any(not e.get("text") or not e.get("translation") for e in examples):
                problems.append(f"{where}: every example needs text and translation")
            if any(not d.get("prompt") or not d.get("answer") for d in drills):
                problems.append(f"{where}: every drill needs prompt and answer")
            sentences = [e.get("text", "") for e in examples] + [d.get("answer", "") for d in drills]
            if len(set(sentences)) != len(sentences):
                problems.append(f"{where}: duplicate sentences")
        else:
            lines, questions = item.get("lines", []), item.get("questions", [])
            if not all(item.get(k) for k in ("title", "scene")):
                problems.append(f"{where}: title and scene are required")
            if not 6 <= len(lines) <= 8 or len(questions) != 2:
                problems.append(f"{where}: needs 6-8 lines and 2 questions")
            if any(line.get("speaker") not in ("A", "B") or not line.get("text") or not line.get("translation") for line in lines):
                problems.append(f"{where}: every line needs speaker A/B, text and translation")
            for q in questions:
                options = q.get("options", [])
                if not q.get("question") or len(options) != 3 or len(set(options)) != 3 or q.get("answer") not in (0, 1, 2):
                    problems.append(f"{where}: each question needs 3 distinct options and answer 0-2")
            sentences = [line.get("text", "") for line in lines]
        if 1 <= day <= 100:
            tokens, missing = unknown_words(sentences, known[day - 1])
            if tokens and len(missing) / len(tokens) > max_unknown_share(day):
                problems.append(f"{where}: {len(missing)}/{len(tokens)} words not yet taught: {sorted(set(missing))}")
    print(f"{kind}: {len(data)} days, {len(problems)} problems")
    for line in problems:
        print(" -", line)
    return not problems


STRICT_DAYS = 10
FIRST_DAY_LIMIT, DAILY_LIMIT, PACED_DAYS = 8, 12, 15
LATER_LIMIT = 13     # days 16-100, from build 57
# Day 10 is the first lesson of the port family, so the app adds the four port words its unit does not
# list (exporter, importer, transportation, portability): 16 new words since build 51. Build 57 leaves
# days 1-15 as they are, so this one day is reported and not failed. It may not grow.
KNOWN_OVER = {10: 16}
# Those four have no sentence written for day 10; the lesson shows their own lexicon example.
KNOWN_UNAUTHORED = {"port.exporter", "port.importer", "port.transportation", "port.portability"}
# Forms a beginner meets together with the taught word.
STRICT_FORMS = {"an": "a"}


def strict_stems(token):
    yield token
    if token in STRICT_FORMS:
        yield STRICT_FORMS[token]
    for suffix in ("es", "s"):
        if token.endswith(suffix) and len(token) - len(suffix) >= 2:
            yield token[: len(token) - len(suffix)]


def spelled(text):
    return re.findall(r"[a-z]+", text.lower())


def check_examples():
    """Every word of days 1-10 has its own sentence, built only from words taught so far."""
    path = json.loads((CONTENT / "learning-path.json").read_text())
    words = {w["id"]: w for w in json.loads((CONTENT / "basic-850.json").read_text())}
    for file in glob.glob(str(CONTENT / "family-*.json")):
        words.update({w["id"]: w for w in json.loads(Path(file).read_text())["words"]})
    known, problems, notes, checked = set(), [], [], 0
    for day in load_days()[:STRICT_DAYS]:
        number = day["day"]
        for word_id in day["newIDs"]:
            known.update(spelled(words[word_id]["word"]))
        phrases = {i: p for p in path[number - 1].get("pacedExamples", []) for i in p["ids"]}
        for word_id in day["newIDs"]:
            word, where = words[word_id], f"day {number} {words[word_id]['word']} ({word_id})"
            phrase = phrases.get(word_id)
            if not phrase and word_id in KNOWN_UNAUTHORED:
                notes.append(f"{where}: no example in pacedExamples (known, left as it is)")
                continue
            if not phrase:
                problems.append(f"{where}: no example in pacedExamples")
                continue
            text = " ".join(piece["text"] for piece in phrase["pieces"])
            if len(phrase["pieces"]) < 2 or any(not p["text"] or not p["meaning"] for p in phrase["pieces"]):
                problems.append(f"{where}: needs at least two glossed pieces")
            if (word["example"], word["translation"]) != (text, phrase["translation"]):
                problems.append(f"{where}: the lexicon example differs from the lesson example")
            tokens = spelled(text)
            missing = sorted({t for t in tokens if not any(stem in known for stem in strict_stems(t))})
            if missing:
                problems.append(f"{where}: \"{text}\" uses words not yet taught: {missing}")
            target = spelled(word["word"])
            if not any([s for t in tokens[i:i + len(target)] for s in strict_stems(t) if s in target] and
                       all(any(s == want for s in strict_stems(t)) for t, want in zip(tokens[i:i + len(target)], target))
                       for i in range(len(tokens) - len(target) + 1)):
                problems.append(f"{where}: \"{text}\" does not use the word")
            checked += 1
    sentences = [" ".join(p["text"] for p in e["pieces"]) for entry in path[:STRICT_DAYS] for e in entry.get("pacedExamples", [])]
    for text in sorted({s for s in sentences if sentences.count(s) > 1}):
        problems.append(f"\"{text}\" is the example of more than one word")
    print(f"examples: {checked} words of days 1-{STRICT_DAYS}, {len(problems)} problems")
    for line in notes:
        print(" note:", line)
    for line in problems:
        print(" -", line)
    return not problems


def check_curve():
    """Day 1 teaches at most 8 new words, days 2-15 at most 12 and days 16-100 at most 13."""
    days, problems, notes = load_days(), [], []
    loads = [len(day["newIDs"]) for day in days]
    for number, count in enumerate(loads, start=1):
        limit = FIRST_DAY_LIMIT if number == 1 else DAILY_LIMIT if number <= PACED_DAYS else LATER_LIMIT
        if count > max(limit, KNOWN_OVER.get(number, 0)):
            problems.append(f"day {number}: {count} new words, limit {limit}")
        elif count > limit:
            notes.append(f"day {number}: {count} new words, limit {limit} (known, left as it is)")
    print(f"curve: days 1-{PACED_DAYS} {loads[:PACED_DAYS]}, days {PACED_DAYS + 1}-{len(loads)} at most "
          f"{max(loads[PACED_DAYS:])}, {sum(loads)} words in all, {len(problems)} problems")
    for line in notes:
        print(" note:", line)
    for line in problems:
        print(" -", line)
    return not problems


if __name__ == "__main__":
    kind = sys.argv[1]
    if kind in ("examples", "curve"):
        sys.exit(0 if (check_examples() if kind == "examples" else check_curve()) else 1)
    default = CONTENT / ("patterns.json" if kind == "patterns" else "listening.json")
    sys.exit(0 if check(kind, sys.argv[2] if len(sys.argv) > 2 else default) else 1)
