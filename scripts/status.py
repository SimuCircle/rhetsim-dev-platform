#!/usr/bin/env python3
"""Single source of truth for repository status and documentation health.

`docs/status/status.json` is the only hand-edited status document.  `render`
writes the marked blocks in README.md, docs/status/roadmap.md and
docs/memory/current-plan.md; `check` fails when a block is stale or when
env/versions.toml pins changed since the last status review.  It also checks
that every non-memory docs page is linked from docs/README.md and that relative
Markdown links resolve (archived memory snapshots are excluded).  The memory
checks require every non-archive memory document to be indexed from
docs/memory/MEMORY.md, require plan/roadmap/vision documents to carry a known
frontmatter `status`, and keep index status tags consistent with it.  Plan
documents (`docs/plans/**` and memory docs carrying `plan_id`) must have a
valid, unique, registered `PLAN-<AREA>[-<ROLE>]` id in their frontmatter.  When
repos/rhetsim is present, `rhetsim:docs/...` references are checked to exist.
The check runs in the repository smoke test and in the closeout gates, so
status and docs cannot drift silently.
"""
import argparse
import difflib
import json
import re
import sys
from datetime import date
from pathlib import Path
from urllib.parse import unquote

ROOT = Path(__file__).resolve().parents[1]
sys.path.insert(0, str(ROOT / "scripts" / "lib"))

import versions  # noqa: E402  (repo helper, stdlib only)

STATUS_FILE = ROOT / "docs" / "status" / "status.json"
VERSIONS_FILE = ROOT / "env" / "versions.toml"
TARGETS = [
    Path("README.md"),
    Path("docs/status/roadmap.md"),
    Path("docs/memory/current-plan.md"),
]
DOCS_DIR = ROOT / "docs"
DOCS_INDEX = DOCS_DIR / "README.md"
LINK_RE = re.compile(
    r"\[[^\]]*\]\(\s*(<[^>]*>|[^)\s]+)(?:\s+[\"'][^)]*[\"'])?\s*\)"
)
BEGIN_PREFIX = "<!-- status:begin"
END_PREFIX = "<!-- status:end"
ALLOWED_PHASE_STATUS = {"Done", "In progress", "Partial", "Planned"}
REQUIRED_KEYS = {"schema", "updated", "release", "platform", "phases", "pinned"}
MEMORY_DIR = DOCS_DIR / "memory"
MEMORY_INDEX = MEMORY_DIR / "MEMORY.md"
ALLOWED_MEMORY_STATUS = {
    "proposed",
    "planned",
    "active",
    "completed",
    "superseded",
    "archived",
    "parked",
}
MEMORY_TAG_RE = re.compile(r"\[([a-z_]+)(?:[;\s][^\]]*)?\]\s*$")
CROSS_REPO_RE = re.compile(r"rhetsim:docs/([A-Za-z0-9_./-]+)")
PLAN_DIR = DOCS_DIR / "plans"
PLAN_INDEX = PLAN_DIR / "README.md"
PLAN_ID_RE = re.compile(r"^PLAN-[A-Z0-9]+(?:-[A-Z0-9]+)*$")
PLAN_FRONTMATTER_EXEMPT = {"README.md", "decisions.md"}


def fail(message: str) -> "None":
    print(f"status: {message}", file=sys.stderr)
    raise SystemExit(1)


def load_status() -> dict:
    try:
        data = json.loads(STATUS_FILE.read_text(encoding="utf-8"))
    except FileNotFoundError:
        fail(f"missing {STATUS_FILE.relative_to(ROOT)}")
    except json.JSONDecodeError as exc:
        fail(f"{STATUS_FILE.relative_to(ROOT)} is not valid JSON: {exc}")
    missing = REQUIRED_KEYS - set(data)
    if missing:
        fail(f"status.json is missing keys: {', '.join(sorted(missing))}")
    if data["schema"] != 1:
        fail(f"unsupported status schema: {data['schema']}")
    try:
        date.fromisoformat(data["updated"])
    except (TypeError, ValueError):
        fail(f"status.json updated is not an ISO date: {data['updated']!r}")
    if not str(data["release"].get("tag", "")).startswith("v"):
        fail("status.json release.tag must start with 'v'")
    phases = data["phases"]
    if not phases:
        fail("status.json has no phases")
    ids = [phase.get("id") for phase in phases]
    if len(set(ids)) != len(ids):
        fail("status.json phase ids are not unique")
    for phase in phases:
        if not phase.get("id") or not phase.get("goal"):
            fail("status.json phase entries need id and goal")
        if phase.get("status") not in ALLOWED_PHASE_STATUS:
            fail(f"phase {phase['id']} has unknown status {phase.get('status')!r}")
    return data


def short_ref(ref: str) -> str:
    return ref[:12]


def _words_keeping_code_spans(text: str) -> list:
    """Split on spaces but never split an inline `code span` or a URL."""
    words = []
    buffer = []
    in_code = False
    for token in text.split(" "):
        buffer.append(token)
        if token.count("`") % 2 == 1:
            in_code = not in_code
        if not in_code:
            words.append(" ".join(buffer))
            buffer = []
    if buffer:
        words.append(" ".join(buffer))
    return words


def wrap_quote(text: str, width: int = 78) -> list:
    """Greedy-wrap prose into Markdown blockquote lines."""
    if not text:
        return [">"]
    lines = []
    current = ""
    for word in _words_keeping_code_spans(text):
        if not current:
            current = word
        elif len(current) + 1 + len(word) <= width - 2:
            current += " " + word
        else:
            lines.append(f"> {current}")
            current = word
    if current:
        lines.append(f"> {current}")
    return lines


def wrap_paragraphs(paragraphs: list) -> list:
    lines = []
    for index, paragraph in enumerate(paragraphs):
        if index:
            lines.append(">")
        lines.extend(wrap_quote(paragraph))
    return lines


def render_readme(status: dict) -> list:
    pinned = status["pinned"]["rhetsim"]
    return wrap_paragraphs([
        f"**Status: {status['platform']['headline']}.** "
        f"{status['platform']['summary']}",
        f"**Current focus: {status['platform']['focus_title']}.** "
        f"{status['platform']['focus']}",
        f"Platform release `{status['release']['tag']}`; pinned simulator "
        f"`{short_ref(pinned)}`; status updated {status['updated']}.",
    ])


def render_roadmap(status: dict) -> list:
    pinned = status["pinned"]["rhetsim"]
    lines = wrap_paragraphs([
        f"Current focus: {status['platform']['roadmap_focus']}",
        f"Platform release `{status['release']['tag']}`; pinned simulator "
        f"`{short_ref(pinned)}`; status updated {status['updated']}.",
    ])
    lines.append("")
    lines.append("| Phase | Status | Goal |")
    lines.append("|---|---|---|")
    for phase in status["phases"]:
        lines.append(f"| {phase['id']} | {phase['status']} | {phase['goal']} |")
    return lines


def render_current_plan(status: dict) -> list:
    pinned = status["pinned"]["rhetsim"]
    return wrap_paragraphs([
        f"**Status snapshot (generated).** Platform release "
        f"`{status['release']['tag']}` · simulator pinned "
        f"`{short_ref(pinned)}` · updated {status['updated']}. "
        f"Current focus: {status['platform']['focus_title']}.",
        "Source of truth: `docs/status/status.json`; rendered by "
        "`./run.sh status render` into `README.md`, "
        "`docs/status/roadmap.md` and this block.",
    ])


RENDERERS = {
    Path("README.md"): render_readme,
    Path("docs/status/roadmap.md"): render_roadmap,
    Path("docs/memory/current-plan.md"): render_current_plan,
}


def find_block(path: Path, lines: list) -> tuple:
    starts = [i for i, line in enumerate(lines) if line.startswith(BEGIN_PREFIX)]
    ends = [i for i, line in enumerate(lines) if line.startswith(END_PREFIX)]
    if len(starts) != 1 or len(ends) != 1:
        fail(
            f"{path}: expected exactly one '{BEGIN_PREFIX} ...' and one "
            f"'{END_PREFIX}' marker; add the generated status block first"
        )
    if starts[0] >= ends[0]:
        fail(f"{path}: status:end marker appears before status:begin")
    return starts[0], ends[0]


def read_block(path: Path) -> list:
    lines = path.read_text(encoding="utf-8").splitlines()
    start, end = find_block(path, lines)
    return lines[start + 1:end]


def write_block(path: Path, body: list) -> None:
    lines = path.read_text(encoding="utf-8").splitlines()
    start, end = find_block(path, lines)
    updated = lines[:start + 1] + body + lines[end:]
    path.write_text("\n".join(updated) + "\n", encoding="utf-8")


def check_pins(status: dict) -> list:
    try:
        components = versions.load(VERSIONS_FILE)
    except FileNotFoundError:
        fail(f"missing {VERSIONS_FILE.relative_to(ROOT)}")
    reviewed = status["pinned"]
    problems = []
    for name in sorted(set(components) | set(reviewed)):
        if name not in reviewed:
            problems.append(f"{name}: not recorded in docs/status/status.json")
        elif name not in components:
            problems.append(f"{name}: recorded in docs/status/status.json but no longer pinned")
        else:
            current = components[name].get("ref", "")
            if current != reviewed[name]:
                problems.append(
                    f"{name}: reviewed {short_ref(reviewed[name])} -> "
                    f"env/versions.toml {short_ref(current)}"
                )
    if problems:
        fail(
            "component pins changed since the last status review:\n  "
            + "\n  ".join(problems)
            + "\nReview the roadmap/README status, then run "
            "`./run.sh status accept-pins`."
        )
    return sorted(components)


def _strip_code(text: str) -> str:
    """Remove fenced and inline code so examples do not look like links."""
    text = re.sub(r"```.*?```", "", text, flags=re.S)
    return re.sub(r"`[^`]*`", "", text)


def iter_local_links(path: Path):
    text = _strip_code(path.read_text(encoding="utf-8"))
    for match in LINK_RE.finditer(text):
        target = match.group(1)
        if target.startswith("<") and target.endswith(">"):
            target = target[1:-1]
        if not target or target.startswith("#") or target.startswith("//"):
            continue
        if re.match(r"^[A-Za-z][A-Za-z0-9+.-]*:", target):
            continue
        clean = unquote(target.split("#", 1)[0].split("?", 1)[0])
        if not clean:
            continue
        if clean.startswith("/"):
            resolved = ROOT / clean.lstrip("/")
        else:
            resolved = (path.parent / clean).resolve()
        yield target, resolved


def check_docs() -> tuple:
    """Check the docs index covers authoritative docs and local links resolve."""
    problems = []
    if not DOCS_INDEX.exists():
        return ["docs/README.md: missing documentation index"], 0, 0
    indexed = {resolved for _, resolved in iter_local_links(DOCS_INDEX)}
    memory_dir = DOCS_DIR / "memory"
    authoritative = sorted(
        doc
        for doc in DOCS_DIR.rglob("*.md")
        if doc.resolve() != DOCS_INDEX.resolve()
        and not doc.resolve().is_relative_to(memory_dir.resolve())
    )
    for doc in authoritative:
        if doc.resolve() not in indexed:
            problems.append(
                f"docs/README.md: missing link to {doc.relative_to(ROOT)}"
            )
    archive_dir = (memory_dir / "archive").resolve()
    readmes = [ROOT / "README.md"]
    zh_readme = ROOT / "README.zh-CN.md"
    if zh_readme.exists():
        readmes.append(zh_readme)
    doc_paths = readmes + sorted(
        path
        for path in DOCS_DIR.rglob("*.md")
        if not path.resolve().is_relative_to(archive_dir)
    )
    link_count = 0
    for path in doc_paths:
        if not path.exists():
            continue
        for target, resolved in iter_local_links(path):
            link_count += 1
            if not resolved.exists():
                problems.append(
                    f"{path.relative_to(ROOT)}: broken link {target}"
                )
    return problems, len(doc_paths), link_count


def read_frontmatter_field(path: Path, key: str):
    """Return a frontmatter field; None when no frontmatter, '' when absent."""
    text = path.read_text(encoding="utf-8")
    if not text.startswith("---\n"):
        return None
    end = text.find("\n---", 4)
    if end == -1:
        return None
    prefix = key + ":"
    for line in text[4:end].splitlines():
        if line.startswith(prefix):
            return line.split(":", 1)[1].strip().strip("\"'")
    return ""


def read_frontmatter_status(path: Path):
    return read_frontmatter_field(path, "status")


def is_plan_doc(path: Path) -> bool:
    """Plan/roadmap/vision/strategy records must declare a lifecycle status."""
    if path.resolve() in (MEMORY_INDEX.resolve(),
                          (MEMORY_DIR / "current-plan.md").resolve()):
        return False
    try:
        rel = path.resolve().relative_to(MEMORY_DIR.resolve())
    except ValueError:
        return False
    if len(rel.parts) > 1 and rel.parts[0] == "plans":
        return True
    if len(rel.parts) != 1:
        return False
    stem = path.stem.lower()
    if "review" in stem:
        return False
    return any(word in stem for word in ("plan", "roadmap", "vision", "strategy"))


def collect_memory_entries() -> dict:
    """Map resolved memory files to their MEMORY.md index status tags."""
    entries = {}
    if not MEMORY_INDEX.exists():
        return entries
    for line in MEMORY_INDEX.read_text(encoding="utf-8").splitlines():
        if not line.startswith("- "):
            continue
        match = LINK_RE.search(_strip_code(line))
        if not match:
            continue
        target = match.group(1)
        if target.startswith("<") and target.endswith(">"):
            target = target[1:-1]
        if not target.endswith(".md"):
            continue
        clean = unquote(target.split("#", 1)[0])
        resolved = (MEMORY_INDEX.parent / clean).resolve()
        tag_match = MEMORY_TAG_RE.search(line.rstrip())
        tag = tag_match.group(1) if tag_match else None
        entries.setdefault(resolved, tag)
    return entries


def check_memory() -> tuple:
    """Check memory index coverage, plan status fields and index tags."""
    if not MEMORY_INDEX.exists():
        return ["docs/memory/MEMORY.md: missing memory index"], 0
    problems = []
    entries = collect_memory_entries()
    archive_dir = (MEMORY_DIR / "archive").resolve()
    memory_files = sorted(
        path
        for path in MEMORY_DIR.rglob("*.md")
        if path.resolve() != MEMORY_INDEX.resolve()
        and not path.resolve().is_relative_to(archive_dir)
    )
    for path in memory_files:
        rel = path.relative_to(ROOT)
        if path.resolve() not in entries:
            problems.append(
                f"docs/memory/MEMORY.md: missing link to {rel}"
            )
        status = read_frontmatter_status(path)
        if is_plan_doc(path):
            if status is None:
                problems.append(f"{rel}: missing frontmatter")
            elif not status:
                problems.append(
                    f"{rel}: plan/roadmap/vision document needs a status field"
                )
        if status:
            if status not in ALLOWED_MEMORY_STATUS:
                problems.append(
                    f"{rel}: unknown status {status!r} (allowed: "
                    + ", ".join(sorted(ALLOWED_MEMORY_STATUS))
                    + ")"
                )
            if path.resolve() in entries:
                tag = entries[path.resolve()]
                if tag:
                    if tag != status:
                        problems.append(
                            f"docs/memory/MEMORY.md: {rel} tag [{tag}] != "
                            f"frontmatter status {status!r}"
                        )
        elif path.resolve() in entries and entries[path.resolve()]:
            problems.append(
                f"docs/memory/MEMORY.md: {rel} has status tag "
                f"[{entries[path.resolve()]}] but no frontmatter status"
            )
    return problems, len(memory_files)


def check_plans() -> tuple:
    """Check plan_id format/uniqueness/registry and plan frontmatter status."""
    if not PLAN_INDEX.exists():
        return ["docs/plans/README.md: missing plans index"], 0
    registry = PLAN_INDEX.read_text(encoding="utf-8")
    problems = []
    required = []
    if PLAN_DIR.is_dir():
        for path in sorted(PLAN_DIR.rglob("*.md")):
            rel_plan = path.relative_to(PLAN_DIR).as_posix()
            if rel_plan in PLAN_FRONTMATTER_EXEMPT:
                continue
            required.append(path)
    archive_dir = (MEMORY_DIR / "archive").resolve()
    for path in sorted(MEMORY_DIR.rglob("*.md")):
        if path.name == "MEMORY.md":
            continue
        if path.resolve().is_relative_to(archive_dir):
            continue
        if read_frontmatter_field(path, "plan_id"):
            required.append(path)
    seen = {}
    for path in required:
        rel = path.relative_to(ROOT)
        plan_id = read_frontmatter_field(path, "plan_id")
        status = read_frontmatter_status(path)
        if plan_id is None:
            problems.append(f"{rel}: missing frontmatter")
            continue
        if not plan_id:
            problems.append(f"{rel}: missing plan_id in frontmatter")
        else:
            if not PLAN_ID_RE.match(plan_id):
                problems.append(
                    f"{rel}: invalid plan_id {plan_id!r} "
                    "(expected PLAN-<AREA>[-<ROLE>])"
                )
            if plan_id in seen:
                problems.append(
                    f"{rel}: duplicate plan_id {plan_id} "
                    f"(also {seen[plan_id]})"
                )
            else:
                seen[plan_id] = rel
            registered = re.search(
                r"(?<![A-Za-z0-9-])" + re.escape(plan_id) + r"(?![A-Za-z0-9-])",
                registry,
            )
            if not registered:
                problems.append(
                    f"{rel}: plan_id {plan_id} not registered in "
                    "docs/plans/README.md"
                )
        if not status:
            problems.append(f"{rel}: plan document needs a status field")
        elif status not in ALLOWED_MEMORY_STATUS:
            problems.append(
                f"{rel}: unknown status {status!r} (allowed: "
                + ", ".join(sorted(ALLOWED_MEMORY_STATUS))
                + ")"
            )
    return problems, len(required)


def check_cross_repo_refs() -> tuple:
    """Check `rhetsim:docs/...` references against the fetched simulator repo."""
    repo_docs = ROOT / "repos" / "rhetsim" / "docs"
    if not repo_docs.is_dir():
        return [], 0
    archive_dir = (MEMORY_DIR / "archive").resolve()
    doc_paths = [ROOT / "README.md"]
    zh_readme = ROOT / "README.zh-CN.md"
    if zh_readme.exists():
        doc_paths.append(zh_readme)
    doc_paths += sorted(
        path
        for path in DOCS_DIR.rglob("*.md")
        if not path.resolve().is_relative_to(archive_dir)
    )
    problems = []
    count = 0
    for path in doc_paths:
        if not path.exists():
            continue
        # Cross-repo references are usually written in inline code spans, so
        # only fenced blocks are ignored here.
        text = re.sub(
            r"```.*?```",
            "",
            path.read_text(encoding="utf-8"),
            flags=re.S,
        )
        for match in CROSS_REPO_RE.finditer(text):
            ref = match.group(1)
            if "..." in ref or "*" in ref:
                continue
            count += 1
            if not (repo_docs / ref).exists():
                problems.append(
                    f"{path.relative_to(ROOT)}: missing cross-repo doc "
                    f"rhetsim:docs/{ref}"
                )
    return problems, count


def cmd_check(_args) -> int:
    status = load_status()
    components = check_pins(status)
    stale = []
    for target in TARGETS:
        path = ROOT / target
        if not path.exists():
            stale.append(f"{target}: missing")
            continue
        current = read_block(path)
        expected = RENDERERS[target](status)
        if current != expected:
            diff = difflib.unified_diff(
                current,
                expected,
                fromfile=f"{target} (current)",
                tofile=f"{target} (docs/status/status.json)",
                lineterm="",
                n=2,
            )
            stale.append("\n".join(list(diff)[:80]))
    if stale:
        print("status: generated blocks are stale:", file=sys.stderr)
        for item in stale:
            print(item, file=sys.stderr)
        print("run `./run.sh status render` to regenerate them", file=sys.stderr)
        return 1
    doc_problems, doc_count, link_count = check_docs()
    memory_problems, memory_count = check_memory()
    plan_problems, plan_count = check_plans()
    xref_problems, xref_count = check_cross_repo_refs()
    problems = doc_problems + memory_problems + plan_problems + xref_problems
    if problems:
        print("status: documentation checks failed:", file=sys.stderr)
        for problem in problems:
            print(f"  {problem}", file=sys.stderr)
        return 1
    print(
        f"status: ok ({len(TARGETS)} generated blocks, "
        f"{len(components)} reviewed pins, {status['release']['tag']}; "
        f"{doc_count} docs, {link_count} links, {memory_count} memory docs, "
        f"{plan_count} plan docs, {xref_count} cross-repo refs)"
    )
    return 0


def cmd_render(_args) -> int:
    status = load_status()
    for target in TARGETS:
        path = ROOT / target
        if not path.exists():
            fail(f"{target}: missing")
        write_block(path, RENDERERS[target](status))
        print(f"status: rendered {target}")
    return 0


def cmd_accept_pins(_args) -> int:
    status = load_status()
    components = versions.load(VERSIONS_FILE)
    status["pinned"] = {
        name: component.get("ref", "")
        for name, component in sorted(components.items())
    }
    status["updated"] = date.today().isoformat()
    STATUS_FILE.write_text(
        json.dumps(status, indent=2, ensure_ascii=False) + "\n",
        encoding="utf-8",
    )
    print(f"status: recorded {len(components)} pins, updated {status['updated']}")
    return cmd_render([])


def main() -> int:
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("action", choices=["check", "render", "accept-pins"])
    args = parser.parse_args()
    return {
        "check": cmd_check,
        "render": cmd_render,
        "accept-pins": cmd_accept_pins,
    }[args.action](args)


if __name__ == "__main__":
    sys.exit(main())
