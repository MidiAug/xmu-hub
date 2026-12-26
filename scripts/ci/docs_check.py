"""Check tracked Markdown by default. Use --local for private engineering docs."""
import argparse
import json
import posixpath
import re
import subprocess
from pathlib import Path
from urllib.parse import unquote

ROOT = Path(__file__).resolve().parents[2]
PUBLIC = {"README.md", "CHANGELOG.md", "api-reference/README.md"}
REQUIRED = PUBLIC | {".github/workflows/_quality.yml", ".fvmrc"}
LOCAL = {"AGENTS.md", "DESIGN.md", "docs/STATE.md", "docs/INDEX.md",
         "docs/ARCHITECTURE.md", "docs/spec/SPEC.md", "docs/spec/ACCEPTANCE.md"}


def tracked(root):
    data = subprocess.check_output(["git", "ls-files", "-z"], cwd=root)
    return set(data.decode("utf-8").split("\0")) - {""}


def links(body):
    fence = ""
    for number, line in enumerate(body.splitlines(), 1):
        marker = re.match(r"^ {0,3}(\x60{3,}|~{3,})", line)
        if marker:
            if not fence:
                fence = marker[1]
            elif marker[1].startswith(fence):
                fence = ""
            continue
        if fence:
            continue
        line = re.sub(r"(\x60+).*?\1", "", line)
        for match in re.finditer(
            r'(?:\]\(\s*|^ {0,3}\[[^\]]+\]:\s*)(?:<([^>]+)>|((?:[^\s()]|\([^()]*\))+))'
            r'|<[^>]*?\b(?:href|src)=["\x27]([^"\x27]+)', line, re.I
        ):
            url = next(value for value in match.groups() if value)
            if not re.match(r"^(?:[a-z][\w+.-]*:|//)", url, re.I):
                path = unquote(re.split("[?#]", url)[0])
                if path:
                    yield number, path


def paths_with_parents(files):
    paths = set(files)
    for name in files:
        paths.update(p.as_posix() for p in Path(name).parents)
    return paths


def index_errors(body, paths, features):
    section = 0
    found = set()
    headers = []
    for number, line in enumerate(body.splitlines(), 1):
        label = f"docs/INDEX.md:{number}"
        header = re.match(r"^## ([123])\. ", line)
        if header:
            section = int(header[1])
            headers.append(section)
        elif section != 3 and line.strip() and not (number == 1 and line.startswith("# ")):
            columns = line.strip().split("|")
            if not section or len(columns) != {1: 5, 2: 7}.get(section) or columns[0] or columns[-1]:
                yield f"{label}: expected a table row"
        for path in re.findall(r"(?<![\w/-])(?:lib|test|docs|api-reference)/[\w./*+-]+", line):
            path = path.rstrip("/")
            if path not in paths:
                yield f"{label}: missing or wrong case: {path}"
            elif section == 2 and path.startswith("lib/features/"):
                found.add(path.split("/")[2])
    if headers != [1, 2, 3]:
        yield "docs/INDEX.md: expected sections 1, 2, 3"
    for feature in sorted(features - found):
        yield f"docs/INDEX.md: unindexed feature {feature}"


def local_errors(files, read, features, version):
    for name, limit in (("AGENTS.md", 6), ("docs/STATE.md", 6),
                        ("docs/INDEX.md", 16), ("docs/ARCHITECTURE.md", 12)):
        if name not in files:
            continue
        body = read(name)
        if len(body.encode("utf-8")) > limit * 1024:
            yield f"{name}: exceeds {limit} KiB"
        if name == "AGENTS.md" and len(body.splitlines()) > 200:
            yield f"{name}: exceeds 200 lines"
    ids = {}
    for name in sorted(files):
        if not name.startswith("docs/") or name.startswith("docs/history/"):
            continue
        path = Path(name)
        if path.name.lower().startswith("packet-") or path.suffix.lower() in {".jsonl", ".log"}:
            yield f"{name}: private artifact in active docs"
        adr = re.match(r"ADR-(\d+)\b", path.name, re.I)
        if adr:
            key = int(adr[1])
            if key in ids:
                yield f"{name}: duplicate ADR with {ids[key]}"
            ids[key] = name
    if "docs/INDEX.md" in files:
        yield from index_errors(read("docs/INDEX.md"), paths_with_parents(files), features)
    for name in {"AGENTS.md", "README.md", "docs/STATE.md"} & files:
        versions = re.findall(r"Flutter[\s\x60*-]+v?(\d+\.\d+\.\d+)", read(name), re.I)
        if set(versions) != {version}:
            yield f"{name}: expected Flutter {version}, found {versions}"


def capture_errors(files):
    for name in sorted(files):
        if "captures" in name.lower().split("/")[:-1]:
            yield f"{name}: captures must not be tracked"


def check(root=ROOT, local=False):
    git = tracked(root)
    public = {n for n in git if n in PUBLIC or n.startswith(("api-reference/", ".github/"))}
    yield from capture_errors(git)
    files = {n for n in git if (root / n).is_file()}
    missing = (REQUIRED | public) - files
    public_paths = paths_with_parents(files)
    if "api-reference/README.md" in files:
        for folder in ("api-reference", "api-reference/tronclass"):
            index = folder + "/README.md"
            if index not in files:
                yield f"{index}: missing protocol index"
                continue
            listed = {target for _, target in links((root / index).read_text(encoding="utf-8"))}
            for name in sorted(public):
                if (name.endswith(".md") and posixpath.dirname(name) == folder
                        and name != index and posixpath.basename(name) not in listed):
                    yield f"{name}: not linked from {index}"
            if folder == "api-reference" and "tronclass/README.md" not in listed:
                yield "api-reference/README.md: missing TronClass index link"

    def read(name):
        return (root / name).read_text(encoding="utf-8")

    private = set()
    if local:
        private = {p.relative_to(root).as_posix() for p in (root / "docs").rglob("*")
                   if p.is_file()}
        private.update(p.name for p in root.glob("*.md") if p.name in LOCAL)
        missing.update(LOCAL - private)
        source = {p.relative_to(root).as_posix() for d in ("lib", "test")
                  for p in (root / d).rglob("*") if p.is_file()}
        files.update(source | private)
        picker = "tools/location_picker/README.md"
        if (root / picker).is_file():
            files.add(picker)
        features = {p.name for p in (root / "lib/features").iterdir() if p.is_dir()}
        version = json.loads(read(".fvmrc"))["flutter"] if ".fvmrc" in files else ""
        yield from local_errors(files, read, features, version)
        private = {n for n in private if not n.startswith("docs/history/")}
    for name in sorted(missing):
        yield f"{name}: missing required file"
    all_paths = paths_with_parents(files) if local else public_paths
    for name in sorted((public | private) & files):
        if not name.lower().endswith(".md"):
            continue
        paths = public_paths if name in public else all_paths
        for number, target in links(read(name)):
            path = posixpath.normpath(posixpath.join(posixpath.dirname(name), target))
            if name in private and path.startswith("../xmu-map-workspace/"):
                continue  # Sibling checkout is optional.
            if path not in paths:
                yield f"{name}:{number}: missing or wrong case: {target}"


if __name__ == "__main__":
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("--local", action="store_true")
    args = parser.parse_args()
    errors = list(check(local=args.local))
    if errors:
        parser.exit(1, "\n".join(errors) + "\n")
    print("Documentation OK (" + ("public + local" if args.local else "public") + ")")
