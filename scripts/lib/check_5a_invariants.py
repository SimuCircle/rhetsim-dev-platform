#!/usr/bin/env python3
"""Check RhetSim control-flow, registration and lock-policy invariants.

This gate is intentionally source-level: it runs on the checked-out simulator
tree in regular CI without building a platform. It enforces:

* entry/rhetsim-cli public flow has no concrete machine names, build_manifest,
  MachineKind, local Scheduler or create_unit;
* control/realizer/runtime/manifest production code does not branch on machine
  names (machine providers are the only place that knows machine names; the
  embedded platform table and x86 quick-mode manifest data module are guarded
  data-layer exemptions);
* quick, manifest and scenario sources all resolve through rhetsim-control and
  share the single run_document -> rh etsim_control::execute::execute path;
* backend selection goes through unit/class declarations (`ExecutionBackendCapability`)
  rather than CLI machine dispatch;
* every component registration crate is linked into rhetsim-builtin exactly
  once (dependency + `pub use` anchor + unique component/model/provider/
  profile-composer registration symbols);
* production Rust uses the poison-recovering lock helpers from
  `rhetsim_core::sync` instead of lock unwrap/expect/silent-skip patterns.
"""

import re
import sys
from pathlib import Path

MACHINE_NAMES = (
    "x86-kvm",
    "x86",
    "canmv-k230",
    "k230",
    "riscv-virt",
    "visionfive2",
    "virt",
)
QUOTED_MACHINE_RE = re.compile(
    r'"(?:' + "|".join(re.escape(name) for name in MACHINE_NAMES) + r')"'
)
LOCK_CALL = r"\.(?:lock|read|write|get_mut|try_lock)\s*\(\s*\)"
LOCK_CALL_RE = re.compile(r"\.(?:lock|read|write|get_mut)\s*\(\s*\)")
LOCK_HANDLING_RE = re.compile(
    # Recovery via unwrap_or_else(PoisonError::into_inner) / into_inner()
    # remains accepted because those names do not match this method list.
    r"\s*\.\s*(?:unwrap|expect|ok|map_or|map_err|map)\s*\("
)
LOCK_OK_BIND_RE = re.compile(
    r"\b(?:if\s+)?let\s+Ok\s*\([^)]*\)\s*=\s*[^;{}]*?" + LOCK_CALL,
    re.S,
)
LOCK_MATCH_RE = re.compile(
    r"\bmatch\s+[^;{}]*?" + LOCK_CALL,
    re.S,
)
LOCK_TRY_RE = re.compile(r"\.try_lock\s*\(")
CONDVAR_WAIT_RE = re.compile(r"\.(?:wait|wait_timeout)\s*\(")


def _matching_delimiter(text: str, start: int, open_ch: str, close_ch: str) -> int:
    """Return the index just past the delimiter matching `open_ch` at `start`."""
    depth = 0
    i = start
    in_line = False
    in_block = 0
    while i < len(text):
        ch = text[i]
        if in_line:
            if ch == "\n":
                in_line = False
            i += 1
            continue
        if in_block:
            if ch == "*" and i + 1 < len(text) and text[i + 1] == "/":
                in_block -= 1
                i += 2
                continue
            i += 1
            continue
        if ch == "/" and i + 1 < len(text) and text[i + 1] == "/":
            in_line = True
            i += 2
            continue
        if ch == "/" and i + 1 < len(text) and text[i + 1] == "*":
            in_block += 1
            i += 2
            continue
        if ch == "r" and (i == 0 or not (text[i - 1].isalnum() or text[i - 1] == "_")):
            j = i + 1
            hashes = 0
            while j < len(text) and text[j] == "#":
                hashes += 1
                j += 1
            if j < len(text) and text[j] == '"':
                end_raw = '"' + "#" * hashes
                k = text.find(end_raw, j + 1)
                i = len(text) if k < 0 else k + len(end_raw)
                continue
        if ch == '"':
            i += 1
            while i < len(text):
                if text[i] == "\\":
                    i += 2
                    continue
                if text[i] == '"':
                    i += 1
                    break
                i += 1
            continue
        if ch == "'":
            # Character literal ('x', '\n', '\u{..}'); lifetimes don't matter.
            if i + 2 < len(text) and text[i + 1] != "\\" and text[i + 2] == "'":
                i += 3
                continue
            if i + 1 < len(text) and text[i + 1] == "\\":
                k = text.find("'", i + 2)
                if k >= 0 and k - i <= 12:
                    i = k + 1
                    continue
            i += 1
            continue
        if ch == open_ch:
            depth += 1
        elif ch == close_ch:
            depth -= 1
            if depth == 0:
                return i + 1
        i += 1
    return len(text)


def _matching_brace(text: str, brace: int) -> int:
    """Return the index just past the `}` matching the `{` at `brace`."""
    return _matching_delimiter(text, brace, "{", "}")


def _matching_paren(text: str, paren: int) -> int:
    """Return the index just past the `)` matching the `(` at `paren`."""
    return _matching_delimiter(text, paren, "(", ")")


def iter_lock_misuses(text: str):
    """Yield `(offset, pattern_kind)` for each lock-policy bypass."""
    found = []
    for match in LOCK_OK_BIND_RE.finditer(text):
        found.append((match.start(), "ok-binding"))
    for match in LOCK_MATCH_RE.finditer(text):
        found.append((match.start(), "match"))
    for match in LOCK_TRY_RE.finditer(text):
        found.append((match.start(), "try_lock"))
    for match in LOCK_CALL_RE.finditer(text):
        if LOCK_HANDLING_RE.match(text, match.end()):
            found.append((match.start(), "direct"))
    for match in CONDVAR_WAIT_RE.finditer(text):
        end = _matching_paren(text, match.end() - 1)
        if LOCK_HANDLING_RE.match(text, end):
            found.append((match.start(), "condvar"))
    found.sort()
    for item in found:
        yield item


def strip_test_modules(text: str) -> str:
    """Remove top-level `#[cfg(test)] mod ... { ... }` blocks from Rust source."""
    pattern = re.compile(
        r"(?m)^[ \t]*#\[cfg\(test\)\][ \t]*\r?\n"
        r"(?:[ \t]*#\[[^\n]*\][ \t]*\r?\n)*"
        r"[ \t]*(?:pub(?:\([^)]*\))?[ \t]+)?mod[ \t]+\w+[ \t]*\{"
    )
    out = []
    pos = 0
    while True:
        match = pattern.search(text, pos)
        if not match:
            out.append(text[pos:])
            break
        out.append(text[pos : match.start()])
        brace = text.find("{", match.start(), match.end())
        pos = _matching_brace(text, brace)
    return "".join(out)

def iter_rust_files(src: Path, subdir: str):
    root = src / subdir
    if not root.is_dir():
        return
    for path in sorted(root.rglob("*.rs")):
        rel = path.relative_to(src).as_posix()
        if "/tests/" in rel or rel.endswith("tests.rs"):
            continue
        yield path, rel, strip_test_modules(path.read_text(encoding="utf-8"))


def find_function_span(text: str, name: str):
    """Return (start, end) character offsets of a top-level fn body."""
    match = re.search(r"(?m)^[ \t]*(?:pub(?:\([^)]*\))?[ \t]+)?fn[ \t]+" + re.escape(name) + r"\b", text)
    if not match:
        return None
    brace = text.find("{", match.start())
    if brace < 0:
        return None
    depth = 0
    i = brace
    while i < len(text):
        if text[i] == "{":
            depth += 1
        elif text[i] == "}":
            depth -= 1
            if depth == 0:
                return match.start(), i + 1
        i += 1
    return match.start(), len(text)


class Checks:
    def __init__(self):
        self.failures = []
        self.notes = []

    def fail(self, message: str):
        self.failures.append(message)


def check_entry_flow(src: Path, checks: Checks):
    entry = src / "entry" / "rhetsim-cli" / "src"
    if not entry.is_dir():
        checks.fail(f"missing entry source directory: {entry}")
        return 0
    scanned = 0
    forbidden = ("build_manifest", "MachineKind", "Scheduler::new", "create_unit")
    for path, rel, flow in iter_rust_files(src, "entry/rhetsim-cli/src"):
        scanned += 1
        if not rel.startswith("entry/rhetsim-cli/src/profiles/"):
            for lineno, line in enumerate(flow.splitlines(), 1):
                if QUOTED_MACHINE_RE.search(line):
                    checks.fail(f"{rel}:{lineno}: machine name in entry flow: {line.strip()}")
        for lineno, line in enumerate(flow.splitlines(), 1):
            for needle in forbidden:
                if needle in line and not line.strip().startswith("//"):
                    checks.fail(f"{rel}:{lineno}: entry {needle} remains: {line.strip()}")
    return scanned


def check_control_flow_routing(src: Path, checks: Checks):
    files = {rel: flow for _, rel, flow in iter_rust_files(src, "entry/rhetsim-cli/src")}

    def count(pattern, only=None):
        total = 0
        for rel, flow in files.items():
            if only and rel != only:
                continue
            total += len(re.findall(pattern, flow))
        return total

    quick_rs = "entry/rhetsim-cli/src/quick.rs"
    frontend_rs = "entry/rhetsim-cli/src/frontend.rs"
    lib_rs = "entry/rhetsim-cli/src/lib.rs"
    for rel in (quick_rs, frontend_rs, lib_rs):
        if rel not in files:
            checks.fail(f"missing entry routing source: {rel}")
            return

    if count(r"Request::Quick\s*\{", quick_rs) < 1:
        checks.fail("quick mode no longer builds Request::Quick")
    if count(r"Request::Manifest\s*\{", frontend_rs) < 1:
        checks.fail("manifest mode no longer builds Request::Manifest")
    if count(r"Request::Scenario\s*\{", frontend_rs) < 1:
        checks.fail("scenario mode no longer builds Request::Scenario")

    run_document_calls = count(r"crate::run_document\s*\(")
    if run_document_calls != 3:
        checks.fail(
            f"expected exactly 3 shared crate::run_document calls (quick/manifest/scenario), found {run_document_calls}"
        )
    if count(r"crate::run_document\s*\(", quick_rs) != 1 or count(r"crate::run_document\s*\(", frontend_rs) != 2:
        checks.fail("quick/manifest/scenario must route through crate::run_document exactly once each")

    execute_calls = count(r"rhetsim_control::execute::execute\s*\(")
    if execute_calls != 1:
        checks.fail(
            f"entry must call rhetsim_control::execute::execute once in the run_document flow; found {execute_calls}"
        )
    run_document_rs = "entry/rhetsim-cli/src/run_document.rs"
    execute_in_flow = count(r"rhetsim_control::execute::execute\s*\(", lib_rs) + count(
        r"rhetsim_control::execute::execute\s*\(", run_document_rs
    )
    if execute_in_flow != 1:
        checks.fail(
            "execute::execute must live in the run_document flow "
            "(entry lib.rs run_document_inner or run_document.rs)"
        )

    # Backend selection: the runtime asks the realized unit/class, and the CLI
    # only inspects manifest unit.backend declarations (document_uses_kvm_backend).
    # The scheduler lives either as scheduler.rs or as a scheduler/ module tree.
    sched_file = src / "simulator/rhetsim-runtime/src/scheduler.rs"
    sched_dir = src / "simulator/rhetsim-runtime/src/scheduler"
    sched_texts = []
    if sched_file.is_file():
        sched_texts.append(strip_test_modules(sched_file.read_text(encoding="utf-8")))
    if sched_dir.is_dir():
        for path in sorted(sched_dir.rglob("*.rs")):
            sched_texts.append(strip_test_modules(path.read_text(encoding="utf-8")))
    if not sched_texts:
        checks.fail("missing runtime scheduler source")
    elif not any("ExecutionBackendCapability" in text for text in sched_texts):
        checks.fail(
            "runtime scheduler does not select backends via ExecutionBackendCapability"
        )

    lib_flow = files[lib_rs]
    span = find_function_span(lib_flow, "document_uses_kvm_backend")
    for lineno, line in enumerate(lib_flow.splitlines(), 1):
        if "execution_backend" in line:
            checks.fail(f"{lib_rs}:{lineno}: entry directly selects execution backend: {line.strip()}")
        if "BackendKind" in line:
            if span is not None:
                offset = sum(len(l) + 1 for l in lib_flow.splitlines()[: lineno - 1])
                if not (span[0] <= offset < span[1]):
                    checks.fail(
                        f"{lib_rs}:{lineno}: BackendKind outside manifest-declaration helper: {line.strip()}"
                    )
            elif "document_uses_kvm_backend" not in lib_flow:
                checks.fail(f"{lib_rs}:{lineno}: BackendKind use without manifest declaration helper")

    request = src / "simulator/rhetsim-control/src/request.rs"
    if not request.is_file():
        checks.fail("missing simulator/rhetsim-control/src/request.rs")
    else:
        text = strip_test_modules(request.read_text(encoding="utf-8"))
        for needle in (
            "Request::Quick",
            "Request::Manifest",
            "Request::Scenario",
            "ManifestSource::Quick",
            "ManifestSource::File",
            "ManifestSource::Scenario",
        ):
            if needle not in text:
                checks.fail(f"request.rs no longer resolves {needle}")


def check_backend_machine_isolation(src: Path, checks: Checks):
    """Control/realizer/runtime/manifest must not branch on machine names."""
    for subdir in (
        "simulator/rhetsim-control/src",
        "simulator/rhetsim-realizer/src",
        "simulator/rhetsim-runtime/src",
        "simulator/rhetsim-manifest/src",
    ):
        for path, rel, flow in iter_rust_files(src, subdir):
            if rel == "simulator/rhetsim-control/src/builtin_presets.rs":
                continue
            if rel in (
                "simulator/rhetsim-manifest/src/data/embedded_platforms.rs",
                "simulator/rhetsim-manifest/src/data/x86_quick.rs",
            ):
                # Exempt the embedded platform/device tables and x86 quick-mode
                # manifest policy: machine names live in the manifest data layer.
                # Guard: the module must stay decoupled from simulator layers
                # (no control-flow or registration sneaking in).
                for needle in (
                    "rhetsim_control",
                    "rhetsim_realizer",
                    "rhetsim_runtime",
                    "rhetsim_cli",
                ):
                    if needle in flow:
                        checks.fail(
                            f"{rel}: manifest data module must stay passive data "
                            f"(found simulator-layer reference: {needle})"
                        )
                continue
            for lineno, line in enumerate(flow.splitlines(), 1):
                if QUOTED_MACHINE_RE.search(line) and not line.strip().startswith("//"):
                    checks.fail(f"{rel}:{lineno}: machine name in shared flow: {line.strip()}")


def check_component_registrations(src: Path, checks: Checks):
    components_dir = src / "components"
    builtin_cargo = src / "entry/rhetsim-builtin/Cargo.toml"
    builtin_lib = src / "entry/rhetsim-builtin/src/lib.rs"
    if not components_dir.is_dir():
        checks.fail("missing components/ directory")
        return
    if not builtin_cargo.is_file() or not builtin_lib.is_file():
        checks.fail("missing entry/rhetsim-builtin anchor crate")
        return

    cargo_text = builtin_cargo.read_text(encoding="utf-8")
    deps = {}
    in_deps = False
    for line in cargo_text.splitlines():
        stripped = line.strip()
        if stripped.startswith("["):
            in_deps = stripped == "[dependencies]"
            continue
        if in_deps:
            match = re.match(r"([A-Za-z0-9_-]+)\s*=", stripped)
            if match:
                deps[match.group(1)] = deps.get(match.group(1), 0) + 1

    lib_text = builtin_lib.read_text(encoding="utf-8")
    anchors = {}
    for match in re.finditer(r"(?m)^pub\s+use\s+([a-z0-9_]+)\s*;", lib_text):
        anchors[match.group(1)] = anchors.get(match.group(1), 0) + 1
    for ident, count in anchors.items():
        if count != 1:
            checks.fail(f"rhetsim-builtin anchors '{ident}' {count} times (expected exactly once)")

    registration_symbols = {}
    provider_macros = {}
    registration_crates = 0
    for cargo in sorted(components_dir.glob("*/*/Cargo.toml")):
        crate_dir = cargo.parent
        text = cargo.read_text(encoding="utf-8")
        name_match = re.search(r'(?m)^name\s*=\s*"([^"]+)"', text)
        if not name_match:
            checks.fail(f"{cargo}: cannot read package name")
            continue
        name = name_match.group(1)
        ident = name.replace("-", "_")
        is_support = name.endswith("-model-api") or name == "rhetsim-disk-image"

        symbols = []
        registration_count = 0
        for rs in sorted(crate_dir.rglob("*.rs")):
            rel = rs.relative_to(src).as_posix()
            if "/tests/" in rel or rel.endswith("tests.rs"):
                continue
            flow = strip_test_modules(rs.read_text(encoding="utf-8"))
            for prefix, macro in (
                ("rhetsim_kit::", "register_component!"),
                ("rhetsim_kit::", "register_model_provider!"),
                ("rhetsim_kit::", "register_profile_composer!"),
                ("rhetsim_virtio_api::", "register_virtio_net_provider!"),
                ("rhetsim_virtio_api::", "register_virtio_transport!"),
            ):
                for match in re.finditer(
                    r"\b" + re.escape(prefix + macro) + r"\s*\(\s*([^,]+?)\s*,\s*([A-Za-z_][A-Za-z0-9_]*)\s*,?\s*\)",
                    flow,
                    re.S,
                ):
                    registration_count += 1
                    symbols.append(match.group(2))
                    provider_macros[macro] = provider_macros.get(macro, 0) + 1
        if is_support:
            continue
        if registration_count == 0:
            checks.fail(
                f"component crate '{name}' has no component/model/provider/profile-composer registration"
            )
            continue
        registration_crates += 1
        for symbol in symbols:
            if symbol in registration_symbols:
                checks.fail(
                    f"duplicate registration symbol '{symbol}' in '{name}' and '{registration_symbols[symbol]}'"
                )
            else:
                registration_symbols[symbol] = name
        dep_count = deps.get(name, 0)
        if dep_count != 1:
            checks.fail(
                f"component '{name}' must be a rhetsim-builtin dependency exactly once (found {dep_count})"
            )
        anchor_count = anchors.get(ident, 0)
        if anchor_count != 1:
            checks.fail(
                f"component '{name}' must have exactly one `pub use {ident};` link anchor in rhetsim-builtin (found {anchor_count})"
            )

    for macro in ("register_virtio_transport!", "register_virtio_net_provider!"):
        count = provider_macros.get(macro, 0)
        if count != 1:
            checks.fail(f"{macro} must be linked exactly once (found {count})")
    checks.notes.append(
        f"components: {registration_crates} registration crate(s), "
        f"{len(registration_symbols)} registration symbol(s), all linked exactly once"
    )


def check_lock_policy(src: Path, checks: Checks):
    sync_rs = src / "foundation/rhetsim-core/src/sync.rs"
    if not sync_rs.is_file():
        checks.fail("missing foundation/rhetsim-core/src/sync.rs lock policy helpers")
    scanned = 0
    for subdir in ("foundation", "simulator", "components", "entry", "tools"):
        for path, rel, flow in iter_rust_files(src, subdir):
            if rel == "foundation/rhetsim-core/src/sync.rs":
                continue
            scanned += 1
            for offset, kind in iter_lock_misuses(flow):
                lineno = flow.count("\n", 0, offset) + 1
                line_start = flow.rfind("\n", 0, offset) + 1
                line_end = flow.find("\n", offset)
                if line_end < 0:
                    line_end = len(flow)
                line = flow[line_start:line_end].strip()
                if line.startswith("//"):
                    continue
                checks.fail(
                    f"{rel}:{lineno}: lock handling bypasses poison-recovery helpers "
                    f"({kind}): {line}"
                )
    checks.notes.append(f"lock policy: scanned {scanned} production Rust files")


def collect_failures(src: Path, checks: Checks):
    """Run every check against `src`, filling `checks.failures`/`checks.notes`."""
    check_entry_flow(src, checks)
    check_control_flow_routing(src, checks)
    check_backend_machine_isolation(src, checks)
    check_component_registrations(src, checks)
    check_lock_policy(src, checks)


def run_self_test() -> int:
    """Negative fixtures: every injected violation must be reported."""
    import tempfile

    with tempfile.TemporaryDirectory(prefix="rhetsim-invariants-") as tmp:
        root = Path(tmp)
        entry = root / "entry" / "rhetsim-cli" / "src"
        entry.mkdir(parents=True)
        (entry / "frontend.rs").write_text(
            'pub fn dispatch(name: &str) { if name == "x86-kvm" { } }\n',
            encoding="utf-8",
        )
        (entry / "quick.rs").write_text("", encoding="utf-8")
        (entry / "lib.rs").write_text("", encoding="utf-8")
        (entry / "locks.rs").write_text(
            "use std::sync::{Condvar, Mutex, MutexGuard};\n"
            "use std::time::Duration;\n"
            "fn a(m: &mut Mutex<u8>) { let _ = m.get_mut().expect(\"x\"); }\n"
            "fn b(c: &Condvar, g: MutexGuard<'_, u8>) { let _ = c.wait(g).expect(\"x\"); }\n"
            "fn c(m: &Mutex<u8>, c: &Condvar, g: MutexGuard<'_, u8>) {\n"
            "    if let Ok(mut guard) = m.lock() { *guard += 1; }\n"
            "    let Ok(guard) = m.lock() else { return; };\n"
            "    match m.lock() { Ok(g) => drop(g), Err(_) => {} }\n"
            "    let _ = m.lock().map_or(0, |g| *g);\n"
            "    let _ = m.try_lock();\n"
            "    let _ = c.wait_timeout(g, Duration::from_secs(1)).unwrap();\n"
            "}\n"
            "fn clean(m: &Mutex<u8>, c: &Condvar, g: MutexGuard<'_, u8>) {\n"
            "    let _ = m.lock_or_recover();\n"
            "    let _ = m.lock().unwrap_or_else(|e| e.into_inner());\n"
            "    let _ = c.wait_or_recover(g);\n"
            "}\n",
            encoding="utf-8",
        )
        checks = Checks()
        collect_failures(root, checks)
        failures = checks.failures
        needles = {
            "machine name in entry flow": False,
            "get_mut().expect": False,
            "wait(g).expect": False,
            "if let Ok": False,
            "let Ok(guard)": False,
            "match m.lock()": False,
            "map_or": False,
            "try_lock": False,
            "wait_timeout": False,
        }
        for failure in failures:
            for needle in needles:
                if needle in failure:
                    needles[needle] = True
            if "lock_or_recover" in failure or "unwrap_or_else" in failure:
                print(
                    "check_5a_invariants self-test failed: accepted helper reported: "
                    + failure,
                    file=sys.stderr,
                )
                return 1
        missing = [name for name, found in needles.items() if not found]
        if missing:
            print(
                "check_5a_invariants self-test failed: injected violations not reported: "
                + ", ".join(missing),
                file=sys.stderr,
            )
            return 1
    print("check_5a_invariants self-test: injected violations detected")
    return 0


def main() -> int:
    if len(sys.argv) == 2 and sys.argv[1] == "--self-test":
        return run_self_test()
    if len(sys.argv) != 2:
        print(f"usage: {sys.argv[0]} <rhetsim-src> | --self-test", file=sys.stderr)
        return 2
    src = Path(sys.argv[1])
    if not src.is_dir():
        print(f"missing source directory: {src}", file=sys.stderr)
        return 1
    checks = Checks()
    collect_failures(src, checks)
    entry_files = len(iter_rust_files(src, "entry/rhetsim-cli/src") and [])
    # count entry files directly for the summary line
    entry_root = src / "entry" / "rhetsim-cli" / "src"
    entry_files = 0
    if entry_root.is_dir():
        for _path in entry_root.rglob("*.rs"):
            entry_files += 1
    if checks.failures:
        print("Phase 5A invariant check failed:")
        for failure in checks.failures:
            print(f"  {failure}")
        return 1
    print(
        f"Phase 5A invariants OK "
        f"({entry_files} entry files; quick/manifest/scenario share execute; "
        f"components linked exactly once; lock policy clean)"
    )
    for note in checks.notes:
        print(f"  {note}")
    return 0


if __name__ == "__main__":
    raise SystemExit(main())
