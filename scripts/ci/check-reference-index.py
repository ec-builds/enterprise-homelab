#!/usr/bin/env python3
"""Check that the category table in docs/reference/README.md matches the guides on disk.

Each table row names one or more category folders (for example "RustDesk, SSH, Ventoy") and the number
of guides they hold. Guides are the .md files in each folder and its subfolders, excluding README.md.
Exits 1 and lists every mismatch, so the table can be fixed by hand.
"""
import re
import sys
from pathlib import Path

ROOT = Path(__file__).resolve().parents[2]
REF = ROOT / "docs" / "reference"
README = REF / "README.md"


def count_guides(folder: Path) -> int:
    return sum(1 for p in folder.rglob("*.md") if p.name.lower() != "readme.md")


def main() -> int:
    folders = {p.name.lower(): p for p in REF.iterdir() if p.is_dir()}
    rows = []
    for line in README.read_text(encoding="utf-8").splitlines():
        m = re.match(r"^\|\s*([^|]+?)\s*\|\s*(\d+)\s*\|", line)
        if m:
            rows.append((m.group(1), int(m.group(2))))

    if not rows:
        print(f"No category table found in {README.relative_to(ROOT)}.")
        return 1

    problems, listed = [], set()
    for label, stated in rows:
        names = [n.strip().lower() for n in label.split(",")]
        missing = [n for n in names if n not in folders]
        if missing:
            problems.append(f'Row "{label}": no folder named {", ".join(missing)} in docs/reference/')
            continue
        listed.update(names)
        actual = sum(count_guides(folders[n]) for n in names)
        if actual != stated:
            problems.append(f'Row "{label}": table says {stated}, folder has {actual}')

    for name in sorted(set(folders) - listed):
        problems.append(f'Folder "{name}" ({count_guides(folders[name])} guides) has no row in the table')

    if problems:
        print("The reference index in docs/reference/README.md is out of date:\n")
        print("\n".join(f"- {p}" for p in problems))
        return 1

    print(f"Reference index OK: {len(rows)} rows, {sum(count_guides(f) for f in folders.values())} guides.")
    return 0


if __name__ == "__main__":
    sys.exit(main())
