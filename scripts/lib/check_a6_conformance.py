#!/usr/bin/env python3
"""Validate A6 component conformance reports (L1 + cross_model).

Usage: check_a6_conformance.py <report-dir>
"""
import json
import pathlib
import sys

EXPECTED = {
    "rhetsim-io-uart": None,
    "rhetsim-intc-plic": None,
    "rhetsim-npu-selfdef": "gemm_across_models",
    "rhetsim-kpu-k230": "run_program_across_models",
    "rhetsim-k230-ai2d": "run_tile_across_models",
    "rhetsim-cpu-riscv": None,
    "rhetsim-cpu-arm": None,
}
L1_CASES = [
    "metadata",
    "models",
    "config",
    "realize",
    "reset",
    "unrealize",
    "fidelity",
    "multi_instance",
]


def fail(message):
    print(f"a6-conformance: {message}", file=sys.stderr)
    raise SystemExit(1)


def check(condition, message):
    if not condition:
        fail(message)


def fnv1a64(data):
    digest = 0xCBF29CE484222325
    for byte in data:
        digest ^= byte
        digest = (digest * 0x100000001B3) & 0xFFFFFFFFFFFFFFFF
    return f"fnv1a64:{digest:016x}"


def main():
    if len(sys.argv) != 2:
        fail("usage: check_a6_conformance.py <report-dir>")
    report_dir = pathlib.Path(sys.argv[1])
    check(report_dir.is_dir(), f"missing report directory {report_dir}")
    for kind, cross_model in EXPECTED.items():
        json_path = report_dir / f"{kind}-conformance.json"
        md_path = report_dir / f"{kind}-conformance.md"
        check(json_path.is_file(), f"missing conformance report {json_path.name}")
        check(md_path.is_file(), f"missing conformance markdown {md_path.name}")
        document = json.loads(json_path.read_text(encoding="utf-8"))
        check(isinstance(document, dict), f"{json_path.name}: not an object")
        check(document.get("kind") == kind, f"{json_path.name}: kind mismatch")
        check(document.get("passed") is True, f"{kind}: report is not passed")
        cases = document.get("cases")
        check(isinstance(cases, list) and cases, f"{kind}: no cases")
        names = []
        for case in cases:
            check(isinstance(case, dict), f"{kind}: malformed case")
            check(isinstance(case.get("name"), str) and case["name"], f"{kind}: missing case name")
            check(case.get("ok") is True, f"{kind}: case {case.get('name')} failed: {case.get('detail')}")
            check(isinstance(case.get("detail"), str), f"{kind}: case detail is not a string")
            names.append(case["name"])
        for required in L1_CASES:
            check(required in names, f"{kind}: missing L1 case {required!r}")
        if cross_model:
            check(cross_model in names, f"{kind}: missing cross_model case {cross_model!r}")
        payload = {
            "kind": document["kind"],
            "passed": document["passed"],
            "cases": cases,
        }
        canonical = json.dumps(payload, sort_keys=True, separators=(",", ":")).encode("utf-8")
        expected_digest = fnv1a64(canonical)
        check(
            document.get("digest") == expected_digest,
            f"{kind}: report digest mismatch: recorded {document.get('digest')}, computed {expected_digest}",
        )
        md_text = md_path.read_text(encoding="utf-8")
        check("- result: **passed**" in md_text, f"{kind}: markdown is not passed")
    print(
        f"a6-conformance: ok ({len(EXPECTED)} component reports; "
        f"L1 automatic cases present; cross_model covered for NPU/KPU/AI2D)"
    )


if __name__ == "__main__":
    main()
