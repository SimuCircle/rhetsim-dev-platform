#!/usr/bin/env python3
"""Check the Phase 5A control-flow invariants in the simulator entry crate."""

import re
import sys
from pathlib import Path


def strip_tests(text: str) -> str:
    """Drop the trailing #[cfg(test)] module(s) from a Rust source file."""
    match = re.search(r"^[ \t]*#\[cfg\(test\)\]", text, re.MULTILINE)
    return text[: match.start()] if match else text


def main() -> int:
    if len(sys.argv) != 2:
        print(f"usage: {sys.argv[0]} <rhetsim-src>", file=sys.stderr)
        return 2
    src = Path(sys.argv[1])
    entry = src / "entry" / "rhetsim-cli" / "src"
    if not entry.is_dir():
        print(f"missing entry source directory: {entry}", file=sys.stderr)
        return 1

    failures = []
    files = sorted(entry.rglob("*.rs"))
    machine_re = re.compile(r'"(x86-kvm|k230|virt)"')
    for path in files:
        rel = path.relative_to(src).as_posix()
        text = path.read_text(encoding="utf-8")
        flow = strip_tests(text)

        # Invariant 1: no concrete machine names in the entry public flow.
        # profiles/ is manifest-selected platform policy, not machine dispatch.
        if not rel.startswith("entry/rhetsim-cli/src/profiles/"):
            for lineno, line in enumerate(flow.splitlines(), 1):
                if machine_re.search(line):
                    failures.append(
                        f"{rel}:{lineno}: machine name in entry flow: {line.strip()}"
                    )

        # 5A closeout: quick manifests come from provider.build only.
        for lineno, line in enumerate(text.splitlines(), 1):
            if "build_manifest" in line:
                failures.append(
                    f"{rel}:{lineno}: entry build_manifest remains: {line.strip()}"
                )
            if "MachineKind" in line:
                failures.append(
                    f"{rel}:{lineno}: entry MachineKind routing remains: {line.strip()}"
                )
            # Scheduler is created only in rhetsim-control.
            if "Scheduler::new" in line:
                failures.append(
                    f"{rel}:{lineno}: Scheduler created in entry: {line.strip()}"
                )
            # Step 4 (A3 debt) is non-blocking; keep create_unit confined to
            # the legacy catalog factory until components migrate.
            if "create_unit" in line and rel != "entry/rhetsim-cli/src/composition/catalog.rs":
                failures.append(
                    f"{rel}:{lineno}: create_unit outside catalog.rs: {line.strip()}"
                )

    if failures:
        print("Phase 5A invariant check failed:")
        for failure in failures:
            print(f"  {failure}")
        return 1
    print(
        f"Phase 5A invariants OK ({len(files)} entry files; "
        "create_unit confined to composition/catalog.rs)"
    )
    return 0


if __name__ == "__main__":
    raise SystemExit(main())
