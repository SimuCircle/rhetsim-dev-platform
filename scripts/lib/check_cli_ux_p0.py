#!/usr/bin/env python3
"""CLI-UX P0 golden checks for rhetsim.

Checks help streams/sections/audience, version metadata, machine discovery,
usage/runtime exit codes and the historical -nographic semantics against a
built binary. Invoked by scripts/tests/cli-ux-closeout.sh.
"""
import json
import pathlib
import re
import subprocess
import sys
import tempfile


def fail(message):
    print(f"cli-ux: {message}", file=sys.stderr)
    raise SystemExit(1)


def check(condition, message):
    if not condition:
        fail(message)


def run(binary, args):
    return subprocess.run(
        [str(binary), *args], capture_output=True, text=True, check=False
    )


def expect_rc0(result, label):
    check(
        result.returncode == 0,
        f"{label}: exit {result.returncode}, stderr={result.stderr!r}",
    )
    check(result.stderr == "", f"{label}: unexpected stderr {result.stderr!r}")


def main():
    if len(sys.argv) != 5:
        fail("usage: check_cli_ux_p0.py <rhetsim> <source-root> <commit> <pin>")
    binary = pathlib.Path(sys.argv[1])
    source = pathlib.Path(sys.argv[2])
    expected_commit = sys.argv[3]
    expected_pin = sys.argv[4]
    check(binary.is_file(), f"missing binary {binary}")
    check(re.fullmatch(r"[0-9a-f]{40}", expected_commit), f"bad commit {expected_commit!r}")
    check(expected_pin != "", "empty simulator pin")

    # --- help stream, sections and audience golden -----------------------
    help_user = run(binary, ["--help"])
    expect_rc0(help_user, "--help")
    user_text = help_user.stdout
    check(user_text.startswith("Usage:"), "--help must start with Usage")
    headings = [
        "General options:",
        "Boot and machine:",
        "Devices and networking:",
        "Debug and trace:",
        "Fidelity and performance:",
        "Platform devices:",
        "x86 and heterogeneous:",
        "Subcommands:",
        "Quick mode:",
    ]
    positions = []
    for heading in headings:
        pos = user_text.find(heading)
        check(pos >= 0, f"--help missing section {heading!r}")
        positions.append(pos)
    check(positions == sorted(positions), "--help section order is not deterministic")
    for needle in [
        "--help-all",
        "--version",
        "--list-machines",
        "--list-units",
        "--print-models",
        "--json",
        "--error-json",
        "rhetsim inspect",
        "rhetsim validate",
        "rhetsim evidence show",
        "rhetsim completion",
        "rhetsim component new",
        "rhetsim conformance",
        "rhetsim ip install",
        "rhetsim ip remove",
        "rhetsim ip list",
        "--schema",
        "--arch <arch>",
        "-machine <name>",
        "-nographic",
        "--batch",
    ]:
        check(needle in user_text, f"--help missing option text {needle!r}")
    for hidden in [
        "Test hooks:",
        "Manifest inspection:",
        "--list-domains",
        "--dump-mem",
        "--child-stop-marker",
        "--print-expanded",
        "--dev-monitor",
        "--qmp",
        "--plugin",
        "--ip",
    ]:
        check(hidden not in user_text, f"--help leaks developer text {hidden!r}")
    check(
        "Use 'rhetsim --help-all'" in user_text,
        "--help must point at --help-all",
    )

    help_short = run(binary, ["-h"])
    expect_rc0(help_short, "-h")
    check(help_short.stdout == user_text, "-h output must match --help")

    help_all = run(binary, ["--help-all"])
    expect_rc0(help_all, "--help-all")
    all_text = help_all.stdout
    for needle in [
        "Manifest inspection:",
        "--list-domains",
        "--print-expanded",
        "--print-boot-plan",
        "--dev-monitor",
        "--qmp <unix:path>",
        "--plugin <path>",
        "--ip <name[@version]>",
        "--dir <path>",
        "Topics: general, boot, devices, debug, fidelity, platform, x86, inspection",
    ]:
        check(needle in all_text, f"--help-all missing {needle!r}")
    for hidden in [
        "Test hooks:",
        "--dump-mem <addr:len>",
        "--child-uart-input-at <domain>:<ms>:<path>",
        "--child-stop-marker <domain>:<marker>",
        "--media-frames <N>",
        "--report-json <path>",
    ]:
        check(hidden not in all_text, f"--help-all leaked test-driver flag {hidden!r}")

    boot_help = run(binary, ["--help", "boot"])
    expect_rc0(boot_help, "--help boot")
    boot_text = boot_help.stdout
    check("Boot and machine:" in boot_text, "--help boot missing Boot section")
    check("-machine <name>" in boot_text, "--help boot missing -machine")
    check("Devices and networking:" not in boot_text, "--help boot leaked another section")
    check("Test hooks:" not in boot_text, "--help boot leaked dev section")

    hidden_topic = run(binary, ["--help", "test"])
    check(hidden_topic.returncode == 2, "--help test must exit 2")
    check(hidden_topic.stdout == "", "--help test wrote stdout")
    check(
        "unknown help topic 'test'" in hidden_topic.stderr,
        "--help test should reject the removed test topic",
    )
    hidden_dev_topic = run(binary, ["--help-all", "test"])
    check(hidden_dev_topic.returncode == 2, "--help-all test must exit 2")
    check(hidden_dev_topic.stdout == "", "--help-all test wrote stdout")
    check(
        "unknown help topic 'test'" in hidden_dev_topic.stderr,
        "--help-all test should reject the removed test topic",
    )

    dev_topic = run(binary, ["--help-all", "inspection"])
    expect_rc0(dev_topic, "--help-all inspection")
    check("--print-expanded" in dev_topic.stdout, "--help-all inspection missing hooks")

    bad_topic = run(binary, ["--help", "bogus"])
    check(bad_topic.returncode == 2, "--help bogus must exit 2")
    check(bad_topic.stdout == "", "--help bogus wrote stdout")
    check("unknown help topic 'bogus'" in bad_topic.stderr, "--help bogus error")

    # --- version metadata -------------------------------------------------
    version = run(binary, ["--version"])
    expect_rc0(version, "--version")
    lines = version.stdout.splitlines()
    check(len(lines) == 3, f"--version expected 3 lines, got {version.stdout!r}")
    check(lines[0].startswith("rhetsim "), f"bad version line {lines[0]!r}")
    check(
        lines[1] == f"build commit: {expected_commit}",
        f"build commit mismatch: {lines[1]!r}",
    )
    check(
        lines[2] == f"simulator pin: {expected_pin}",
        f"simulator pin mismatch: {lines[2]!r}",
    )

    # --- machine discovery ------------------------------------------------
    machines = run(binary, ["--list-machines"])
    expect_rc0(machines, "--list-machines")
    check(machines.stdout.startswith("Available machines:"), "list-machines header")
    for needle in [
        "riscv-virt",
        "virt",
        "riscv-virt-advanced",
        "advanced",
        "canmv-k230",
        "c908",
        "visionfive2",
        "u74",
        "x86-kvm",
        "x86",
        "(default)",
    ]:
        check(needle in machines.stdout, f"--list-machines missing {needle!r}")

    machines_json = run(binary, ["--list-machines", "--json"])
    expect_rc0(machines_json, "--list-machines --json")
    entries = json.loads(machines_json.stdout)
    check(isinstance(entries, list) and len(entries) >= 5, "list-machines JSON shape")
    by_name = {entry["name"]: entry for entry in entries}
    virt = by_name.get("riscv-virt")
    check(virt is not None, "list-machines JSON missing riscv-virt")
    check(virt.get("aliases") == ["virt"], "riscv-virt aliases")
    check(virt.get("arch") == "riscv64", "riscv-virt arch")
    check(virt.get("default_cpu") == "virt", "riscv-virt default_cpu")
    check(virt.get("default") is True, "riscv-virt default marker")
    check(bool(virt.get("description")), "riscv-virt description")
    x86 = by_name.get("x86-kvm")
    check(x86 is not None, "list-machines JSON missing x86-kvm")
    check(x86.get("aliases") == ["x86"], "x86-kvm aliases")
    check(x86.get("arch") == "x86_64", "x86-kvm arch")
    check(x86.get("default_cpu") is None, "x86-kvm default_cpu should be null")
    check(x86.get("default") is True, "x86-kvm default marker for x86_64")
    check(bool(x86.get("description")), "x86-kvm description")

    # --- streams and exit codes ------------------------------------------
    cases = [
        ([], 2, "Usage:"),
        (["--bogus"], 2, "unknown option '--bogus'"),
        (["--kernel"], 2, "requires a value"),
        (["--batch"], 2, "missing manifest path"),
        (["--batch", "/nonexistent/rhetsim-manifest.toml"], 1, "rhetsim: error:"),
        (["-machine", "x86-kvm"], 2, "requires -kernel"),
        (["-m", "64M"], 2, "missing architecture"),
        (
            ["-machine", "x86-kvm", "-kernel", "/nonexistent/rhetsim-payload.bin"],
            1,
            "read x86 payload",
        ),
        (["/nonexistent/rhetsim-manifest.toml", "--checker", "bogus"], 2, "unknown checker mode"),
    ]
    for args, code, needle in cases:
        result = run(binary, args)
        check(
            result.returncode == code,
            f"{args}: expected exit {code}, got {result.returncode} "
            f"(stdout={result.stdout!r}, stderr={result.stderr!r})",
        )
        check(result.stdout == "", f"{args}: expected empty stdout, got {result.stdout!r}")
        check(needle in result.stderr, f"{args}: stderr missing {needle!r}: {result.stderr!r}")
        if args:
            check(
                result.stderr.startswith("rhetsim: error:"),
                f"{args}: stderr missing CLI error prefix: {result.stderr!r}",
            )

    # --- -nographic compatibility golden ---------------------------------
    check("equivalent to --batch" in user_text, "help must document -nographic alias")
    check("normative non-interactive" in user_text, "help must name --batch as normative")
    for relative in [
        "README.md",
        "README.zh-CN.md",
        "docs/guides/quick-mode.md",
        "docs/guides/quick-mode.zh-CN.md",
    ]:
        path = source / relative
        check(path.is_file(), f"missing doc {relative}")
        text = path.read_text(encoding="utf-8")
        check("-nographic" in text and "--batch" in text, f"{relative} missing -nographic/--batch note")

    with tempfile.TemporaryDirectory(prefix="rhetsim-ux-") as temp:
        dtb = pathlib.Path(temp) / "virt.dtb"
        quick = run(
            binary,
            [
                "-machine",
                "virt",
                "-nographic",
                "--print-manifest",
                "--dtb-out",
                str(dtb),
            ],
        )
        expect_rc0(quick, "-nographic --print-manifest")
        check('name = "riscv-virt"' in quick.stdout, "quick manifest missing machine name")
        check(dtb.is_file() and dtb.stat().st_size > 0, "-nographic quick DTB not written")

    print(
        "cli-ux: ok (help audience/sections, version, list-machines, "
        "exit codes, -nographic compatibility)"
    )


if __name__ == "__main__":
    main()
