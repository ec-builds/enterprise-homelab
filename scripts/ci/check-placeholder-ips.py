#!/usr/bin/env python3
"""Check that placeholder IP addresses in the docs match the table in docs/standards/ip-addressing.md.

The "Assigned addresses" table lists every 10.0.0.x address the docs may use: single addresses for
named hosts, and ranges for pools such as DHCP. Two checks run on every tracked text file:

1. Every 10.0.0.x address must be assigned in the table (the network and broadcast addresses are allowed).
2. Where a host listed in the table is written right next to an address, as in "`adguard-lab-01` at
   `10.0.0.53`", "`docker-lab-01`, `10.0.0.60`" or "prox-lab-01 ansible_host=10.0.0.20", the address
   must be the one assigned to that host.

Exits 1 and lists every problem, so the docs or the table can be fixed by hand.
"""
import re
import subprocess
import sys
from pathlib import Path

ROOT = Path(__file__).resolve().parents[2]
STANDARD = ROOT / "docs" / "standards" / "ip-addressing.md"
EXTENSIONS = {".md", ".yaml", ".yml", ".sh", ".py", ".conf", ".alloy", ".txt"}
SKIP_PREFIXES = ("site/",)  # The docs site is generated from the repo at build time

ADDRESS = re.compile(r"\b10\.0\.0\.(\d{1,3})\b(?!\.\d)")
OCTET = r"`?\.(\d{1,3})`?"


def read_table():
    """Return ({octet: label}, [(start, end, label)], {host: octet}) from the Assigned addresses table."""
    singles, ranges, hosts = {}, [], {}
    in_table = False
    for line in STANDARD.read_text(encoding="utf-8").splitlines():
        if line.startswith("## Assigned Addresses"):
            in_table = True
            continue
        if in_table and line.startswith("#"):
            break
        if not in_table or not line.startswith("|"):
            continue
        cells = [c.strip() for c in line.strip("|").split("|")]
        if len(cells) < 2:
            continue
        address, label = cells[0], cells[1]
        span = re.fullmatch(OCTET + r"\s*[–-]\s*" + OCTET, address)
        one = re.fullmatch(OCTET, address)
        if span:
            ranges.append((int(span.group(1)), int(span.group(2)), label))
        elif one:
            octet = int(one.group(1))
            singles[octet] = label
            for host in re.findall(r"`([a-z0-9-]+-lab(?:-\d+)?)`", label):
                hosts[host] = octet
    return singles, ranges, hosts


def tracked_files():
    out = subprocess.run(["git", "ls-files"], cwd=ROOT, capture_output=True, text=True, check=True).stdout
    for rel in out.splitlines():
        if rel.startswith(SKIP_PREFIXES) or Path(rel).suffix.lower() not in EXTENSIONS:
            continue
        path = ROOT / rel
        if path.is_file():
            yield rel, path


def main() -> int:
    singles, ranges, hosts = read_table()
    if not singles:
        print(f"No Assigned addresses table found in {STANDARD.relative_to(ROOT)}.")
        return 1

    def assigned(octet):
        return octet in (0, 255) or octet in singles or any(a <= octet <= b for a, b, _ in ranges)

    host_next_to_address = re.compile(
        r"\b(" + "|".join(map(re.escape, sorted(hosts, key=len, reverse=True))) + r")\b"
        r"`?[\s,:|(]*(?:at\s+|ansible_host=)?`?10\.0\.0\.(\d{1,3})\b"
    ) if hosts else None

    problems, checked = [], 0
    for rel, path in tracked_files():
        try:
            lines = path.read_text(encoding="utf-8").splitlines()
        except UnicodeDecodeError:
            continue
        for n, line in enumerate(lines, 1):
            for m in ADDRESS.finditer(line):
                checked += 1
                octet = int(m.group(1))
                if not assigned(octet):
                    problems.append(f"{rel}:{n}: 10.0.0.{octet} is not in the Assigned addresses table")
            if host_next_to_address:
                for m in host_next_to_address.finditer(line):
                    host, octet = m.group(1), int(m.group(2))
                    if hosts[host] != octet:
                        problems.append(
                            f"{rel}:{n}: {host} is shown at 10.0.0.{octet}, but its address is 10.0.0.{hosts[host]}"
                        )

    if problems:
        print(f"Placeholder addresses don't match {STANDARD.relative_to(ROOT)}:\n")
        print("\n".join(f"- {p}" for p in problems))
        return 1

    print(f"Placeholder IPs OK: {checked} addresses checked against {len(singles)} assigned addresses and {len(ranges)} pools.")
    return 0


if __name__ == "__main__":
    sys.exit(main())
