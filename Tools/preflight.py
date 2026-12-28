#!/usr/bin/env python3
"""Checks the limits in docs/飞行手册.md before a push or a release. Any problem means: do not go.

    python3 -I Tools/preflight.py                      before a push
    python3 -I Tools/preflight.py --app WordRoot.app   before a release, with the app that would be released

It only reads: nothing is built, sent or played. It needs nothing but the system's own Python.
"""

import argparse
import plistlib
import re
import subprocess
import sys
from pathlib import Path
from typing import NamedTuple

ROOT = Path(__file__).resolve().parent.parent
RECORDINGS = ROOT / "WordRoot" / "Content" / "LessonAudio.sqlite"
MB = 1_000_000

# The limits. A change here is a revision of the manual: record it there as well.
METERED_UPLOAD_MB = 5
RECORDINGS_MB = 942
APP_WITHOUT_RECORDINGS_MB = 20

HOTSPOT_GATEWAY = "172.20.10.1"  # The address every iPhone hotspot gives itself.
POINTER = b"version https://git-lfs"
POINTER_LARGEST_BYTES = 1024
NETWORK_CODE = re.compile(r"\b(URLSession|URLRequest|NWConnection|WKWebView|CKContainer|AsyncImage)\b|Data\(contentsOf: *URL\(string")


class Reading(NamedTuple):
    name: str
    within: bool
    detail: str


def output(*command: str) -> str:
    return subprocess.run(command, cwd=ROOT, capture_output=True, text=True, check=True, timeout=60).stdout


def network() -> tuple[bool, str]:
    """Whether what is sent now is paid for by the megabyte, and the network in words."""
    route = subprocess.run(["route", "-n", "get", "default"], capture_output=True, text=True, timeout=15).stdout
    interface = re.search(r"interface: (\S+)", route)
    if not interface:
        return False, "没有联网"
    summary = subprocess.run(["ipconfig", "getsummary", interface[1]], capture_output=True, text=True, timeout=15).stdout
    if HOTSPOT_GATEWAY in route or re.search(r"IsExpensive : TRUE", summary):
        return True, "手机热点或按流量计费的网络"
    return False, "不按流量计费的网络"


def upload_bytes(since: str) -> int:
    """What a push would send: every file version made after `since`, large files at their real size."""
    names = [line.split(" ", 1)[0] for line in output("git", "rev-list", "--objects", f"{since}..HEAD").splitlines()]
    total = 0
    for name in names:
        size = int(output("git", "cat-file", "-s", name))
        total += size
        if size <= POINTER_LARGEST_BYTES and output("git", "cat-file", "-t", name).strip() == "blob":
            blob = subprocess.run(["git", "cat-file", "blob", name], cwd=ROOT, capture_output=True, check=True).stdout
            stored = re.search(rb"^size (\d+)$", blob, re.MULTILINE)
            if blob.startswith(POINTER) and stored:
                total += int(stored[1])
    return total


def check_push(since: str) -> Reading:
    size = upload_bytes(since) / MB
    metered, words = network()
    return Reading("往外传", not metered or size <= METERED_UPLOAD_MB,
                   f"要传 {size:.1f} MB，现在是{words}（计费网络上最多 {METERED_UPLOAD_MB} MB）")


def check_recordings() -> Reading:
    size = RECORDINGS.stat().st_size
    if size <= POINTER_LARGEST_BYTES:
        return Reading("录音体积", False, "音库没有拉下来，量不了")
    return Reading("录音体积", round(size / MB) <= RECORDINGS_MB, f"{size / MB:.0f} MB（最多 {RECORDINGS_MB} MB）")


def check_network_code() -> Reading:
    found = [f"{path.relative_to(ROOT)}:{number}"
             for path in sorted((ROOT / "WordRoot").rglob("*.swift"))
             for number, line in enumerate(path.read_text(encoding="utf-8").splitlines(), 1) if NETWORK_CODE.search(line)]
    return Reading("应用自己联网", not found, "、".join(found) or "没有联网代码")


def check_app(app: Path) -> list[Reading]:
    info = plistlib.loads((app / "Info.plist").read_bytes())
    files = [path for path in app.rglob("*") if path.is_file()]
    rest = sum(path.stat().st_size for path in files if path.name != RECORDINGS.name) / MB
    debug = [path.name for path in files if path.name.endswith(".debug.dylib")]
    background = info.get("UIBackgroundModes", [])
    return [
        Reading("录音以外的体积", rest <= APP_WITHOUT_RECORDINGS_MB, f"{rest:.1f} MB（最多 {APP_WITHOUT_RECORDINGS_MB} MB）"),
        Reading("优化版", not debug, "是调试版：" + "、".join(debug) if debug else "是"),
        Reading("后台运行", not background, "、".join(background) or "没有"),
    ]


def main() -> int:
    parser = argparse.ArgumentParser(description=__doc__, formatter_class=argparse.RawDescriptionHelpFormatter)
    parser.add_argument("--app", type=Path, help="the built WordRoot.app that would be released")
    parser.add_argument("--since", default="@{upstream}", help="what the other side already has (default: the pushed branch)")
    args = parser.parse_args()
    readings = [check_push(args.since), check_recordings(), check_network_code()]
    if args.app:
        readings += check_app(args.app)
    for reading in readings:
        print("可以" if reading.within else "停下", reading.name, reading.detail, sep="  ")
    broken = sum(not reading.within for reading in readings)
    print(f"{broken} problems")
    return 1 if broken else 0


if __name__ == "__main__":
    sys.exit(main())
