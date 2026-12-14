#!/usr/bin/env python3
"""Parse the heterogeneous SoC coverage matrix and enforce A6 exit rules.

Rules:
  - the capability matrix has a valid status marker in every topology cell;
  - P0 gap rows in the priority table have no `✗` in their matrix rows;
  - P1 gap rows have an explicit plan (non-empty action text) and no `✗`;
  - `✗` cells are limited to the DC-3/CXL out-of-scope column, whose A7/P2
    plan must be documented in the notes;
  - PMU / RAS / error injection is present as a `◐` declaration/test-double
    row across every topology.

Usage: check_a6_coverage.py <docs/heterogeneous-soc-coverage.md>
"""
import pathlib
import re
import sys

STATUSES = {"✅", "◐", "✗", "–"}


def fail(message):
    print(f"a6-coverage: {message}", file=sys.stderr)
    raise SystemExit(1)


def check(condition, message):
    if not condition:
        fail(message)


def split_table_row(line):
    stripped = line.strip()
    check(stripped.startswith("|") and stripped.endswith("|"), f"malformed table row: {line!r}")
    return [cell.strip() for cell in stripped[1:-1].split("|")]


def find_section(lines, prefix):
    for index, line in enumerate(lines):
        if line.startswith(prefix):
            return index
    fail(f"missing section {prefix!r}")
    return 0


def first_table(lines, start):
    rows = []
    header = None
    for line in lines[start:]:
        if line.startswith("## "):
            break
        if not line.lstrip().startswith("|"):
            if header is not None and rows:
                break
            continue
        cells = split_table_row(line)
        if header is None:
            header = cells
            continue
        if all(re.fullmatch(r":?-{2,}:?", cell.replace(" ", "")) for cell in cells):
            continue
        rows.append(cells)
    check(header is not None, "no table found")
    return header, rows


def status_of(cell, where):
    markers = [char for char in cell if char in STATUSES]
    check(len(markers) == 1, f"{where}: expected one status marker in {cell!r}")
    status = markers[0]
    remainder = cell
    for marker in STATUSES:
        remainder = remainder.replace(marker, "")
    remainder = remainder.strip()
    if status == "–":
        check(remainder in ("", "R", "O"), f"{where}: unexpected text {cell!r}")
    else:
        check(remainder in ("R", "O"), f"{where}: cell needs R/O marker: {cell!r}")
    return status


def gap_tokens(gap):
    """Capability identifiers in a gap description (generic words ignored)."""
    if "SCP/BMC" in gap:
        return ["Channel", "PowerControl"]
    tokens = re.findall(r"[A-Za-z][A-Za-z0-9_]+", gap)
    generic = {"domain", "channel", "powercontrol"}
    return [token for token in tokens if token.lower() not in generic]


def main():
    if len(sys.argv) != 2:
        fail("usage: check_a6_coverage.py <docs/heterogeneous-soc-coverage.md>")
    path = pathlib.Path(sys.argv[1])
    check(path.is_file(), f"missing coverage matrix {path}")
    text = path.read_text(encoding="utf-8")
    lines = text.splitlines()

    matrix_start = find_section(lines, "## 2.")
    header, matrix_rows = first_table(lines, matrix_start + 1)
    check(len(header) >= 3, "capability table header is too short")
    check(header[0] == "能力" and header[1] == "核心抽象", "unexpected capability table header")
    topologies = header[2:]
    capabilities = []
    columns = {}
    for row in matrix_rows:
        check(len(row) == len(header), f"capability row column mismatch: {row!r}")
        name, abstract = row[0], row[1]
        statuses = []
        for index, cell in enumerate(row[2:]):
            where = f"{name}/{topologies[index]}"
            status = status_of(cell, where)
            statuses.append(status)
            if status == "✗":
                check(
                    "DC-3" in topologies[index] or "CXL" in topologies[index],
                    f"unexpected ✗ outside the DC-3/CXL out-of-scope column: {where}",
                )
                columns.setdefault("negative", []).append(where)
        capabilities.append(
            {"name": name, "abstract": abstract, "cells": row[2:], "statuses": statuses}
        )
    check(capabilities, "capability matrix has no rows")
    check(len(set(topologies)) == len(topologies), "duplicate topology columns")
    check(
        any("DC-3" in name or "CXL" in name for name in topologies),
        "matrix is missing the DC-3/CXL column",
    )

    # PMU / RAS / error injection declaration row.
    pmu_rows = [
        row
        for row in capabilities
        if "PMU" in row["name"] and "RAS" in row["name"]
        and ("错误注入" in row["name"] or "error injection" in row["name"].lower())
    ]
    check(len(pmu_rows) == 1, "matrix must have exactly one PMU / RAS / error-injection row")
    pmu = pmu_rows[0]
    check(
        all(status == "◐" for status in pmu["statuses"]),
        f"PMU / RAS / error injection must be ◐ in every topology: {pmu['statuses']}",
    )
    check(
        "test double" in text or "test doubles" in text,
        "matrix notes must mark PMU/RAS/error injection as declaration/test double",
    )
    check(
        "不是完整硬件模型" in text or "not a full hardware model" in text,
        "matrix notes must state PMU/RAS/error injection is not a full hardware model",
    )

    # Priority gap table.
    gaps_start = find_section(lines, "## 3.")
    gap_header, gap_rows = first_table(lines, gaps_start + 1)
    check(
        gap_header[:4] == ["优先级", "缺口", "影响拓扑", "需要的抽象"],
        f"unexpected gap table header: {gap_header!r}",
    )
    priorities = {"P0": [], "P1": [], "P2": [], "P3": []}
    for row in gap_rows:
        check(len(row) == len(gap_header), f"gap row column mismatch: {row!r}")
        priority = row[0]
        check(priority in priorities, f"unknown gap priority {priority!r}")
        check(row[1] and row[2] and row[3], f"incomplete gap row: {row!r}")
        priorities[priority].append(
            {"gap": row[1], "topologies": row[2], "plan": row[3].strip()}
        )
    check(priorities["P0"], "priority table has no P0 gaps")
    check(priorities["P1"], "priority table has no P1 gaps")

    def matching_rows(gap):
        tokens = gap_tokens(gap)
        if not tokens:
            return []
        matches = []
        for row in capabilities:
            haystack = row["name"] + " " + row["abstract"]
            if any(token.lower() in haystack.lower() for token in tokens):
                matches.append(row)
        return matches

    for entry in priorities["P0"]:
        matches = matching_rows(entry["gap"])
        check(matches, f"P0 gap is not represented in the matrix: {entry['gap']!r}")
        for row in matches:
            check(
                "✗" not in row["statuses"],
                f"P0 gap has a ✗ cell: {entry['gap']!r} -> {row['name']} {row['statuses']}",
            )

    for entry in priorities["P1"]:
        check(len(entry["plan"]) >= 12, f"P1 gap lacks an explicit plan: {entry['gap']!r}")
        markers = ("完成", "留", "仍缺", "计划", "后续", "A5", "A6", "A7", "完成")
        check(
            any(marker in entry["plan"] for marker in markers),
            f"P1 gap plan is not explicit: {entry['gap']!r}: {entry['plan']!r}",
        )
        matches = matching_rows(entry["gap"])
        check(matches, f"P1 gap is not represented in the matrix: {entry['gap']!r}")

    # Document the DC-3/A7/P2 exclusion that explains any remaining ✗.
    if columns.get("negative"):
        check("DC-3" in text, "matrix remaining ✗ cells must document the DC-3 scope")
        check(
            "A7" in text or "P2" in text,
            "matrix remaining ✗ cells must document the A7/P2 plan",
        )

    print(
        f"a6-coverage: ok ({len(capabilities)} capabilities, {len(topologies)} topologies; "
        f"P0={len(priorities['P0'])} without ✗, P1={len(priorities['P1'])} with plans; "
        f"PMU/RAS/error-injection ◐; remaining ✗ {len(columns.get('negative', []))} in DC-3/CXL)"
    )


if __name__ == "__main__":
    main()
