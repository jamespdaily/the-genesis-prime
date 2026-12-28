"""Prove that a commit only moved code out of the character's rule file.

Run: python3 -I scripts/workflow/prove_move.py BEFORE AFTER [ROOT]

BEFORE and AFTER are commits of the repository in ROOT, by default the current folder. The files
AFTER adds are the new modules. It compares tokens, comments and the spaces inside strings
included:

- each definition of BEFORE's rule file is in exactly one of AFTER's rule file and new modules,
  unchanged but for `pub`, a module's name before a moved name and what `gleam format` adds or
  takes (a trailing comma); none is new, and each name it reads comes from the module it came from;
- every other changed Gleam file differs only in its imports and in the module's name before a
  moved name;
- no other file changed, but the rows file of move_functions.py.

The comments outside a definition that AFTER leaves out of the rule file are not compared. It
prints one line for each difference, then the counts; exits 1 on any difference and 2 when it
cannot read the commits or the files.
"""

import collections
import subprocess
import sys
from pathlib import Path

sys.path.insert(0, str(Path(__file__).resolve().parent))

import gleam_source  # noqa: E402
from move_functions import (  # noqa: E402
    FOLDER,
    PACKAGE,
    ROUTER,
    ROWS,
    SOURCE,
    definitions,
    space_of,
)

CLOSERS = frozenset({")", "]", "}", ">>"})


class Unreadable(Exception):
    pass


def git(root, *args):
    done = subprocess.run(["git", *args], cwd=root, capture_output=True, text=True)
    if done.returncode:
        raise Unreadable(f"git {' '.join(args)}: {done.stderr.strip()}")
    return done.stdout


def module_path(path):
    return path.removeprefix("src/").removesuffix(".gleam")


class Names:
    """Where each name a file reads comes from."""

    def __init__(self, module, moved):
        self.defined = definitions(module)
        self.aliases = module.aliases()
        self.imported = {
            (u.space, u.alias): (i.path, u.name) for i in module.imports for u in i.unqualified
        }
        self.moved = moved  # {module path: its definitions}: the rule file and the new modules

    def origin(self, ref):
        space = space_of(ref)
        if ref.qualifier is None:
            if (space, ref.name) in self.defined:
                return f"item {space} {ref.name}"
            entry = self.imported.get(("type" if space == "type" else "value", ref.name))
            if entry is None:
                return f"prelude {ref.name}"
            path, name = entry
            written = ""
        else:
            path, name = self.aliases.get(ref.qualifier, "?"), ref.name
            written = f"written {ref.qualifier}."
        if (space, name) in self.moved.get(path, ()):
            return f"item {space} {name}"
        return f"{written}from {path} {space} {name}"


def stream(module, names, start, end, refs, skipped, moved_definition):
    """The tokens and comments of module.text[start:end] as the proof compares them: each name
    of a module's scope as where it comes from, without the spans of skipped or a trailing
    comma, and a negative number that opens a line as one token. A moved definition is also
    compared without its `pub`, which a move adds; an importer keeps it."""
    by_start = {r.start: r for r in refs}
    tokens = sorted(
        (
            t
            for t in module.tokens + module.comments
            if start <= t.start < end and not any(a <= t.start < b for a, b in skipped)
        ),
        key=lambda t: t.start,
    )
    code = [t for t in tokens if t.kind != "comment"]
    dropped = {
        a.start
        for a, b in zip(code, code[1:])
        if (a.text == "," and b.text in CLOSERS)
        or (moved_definition and a.text == "pub" and b.text in ("fn", "type", "const", "opaque"))
    }
    negative = {
        a.start
        for a, b in zip(code, code[1:])
        if gleam_source.is_negative_number_opening_a_line(a, b)
    }
    out, resume = [], start
    for t in tokens:
        if t.start < resume or t.start in dropped:
            continue
        ref = by_start.get(t.start)
        if ref is None:
            text = t.text.rstrip() if t.kind == "comment" else t.text
            out.append("- opening a line" if t.start in negative else text)
            continue
        out.append(names.origin(ref))
        if ref.qualifier is not None:
            # The alias, the dot and the name are one token here.
            after = [c for c in code if c.start > t.start]
            resume = after[1].end
    return out


def item_stream(module, names, item):
    return stream(module, names, item.start, item.end, item.refs, (), True)


class ImporterNames(Names):
    """An importer's own definition is not a moved one, whatever its name."""

    def origin(self, ref):
        if ref.qualifier is None and (space_of(ref), ref.name) in self.defined:
            return f"own {ref.name}"
        return super().origin(ref)


def importer_stream(text, moved):
    module = gleam_source.parse(text)
    names = ImporterNames(module, moved)
    refs = [r for item in module.items for r in item.refs]
    imports = [(i.start, i.end) for i in module.imports]
    paths = {i.path for i in module.imports}
    return stream(module, names, 0, len(text), refs, imports, False), paths


def outside(module):
    """The comments of a module that stand in no import and no definition."""
    spans = [(i.start, i.end) for i in [*module.imports, *module.items]]
    return collections.Counter(
        c.text.rstrip() for c in module.comments if not any(a <= c.start < b for a, b in spans)
    )


def above_imports(module):
    return module.text[: module.imports[0].start] if module.imports else ""


def compare(root, before, after):
    """([difference], items checked, importers checked)"""
    status = [
        line.split("\t")
        for line in git(root, "diff", "--name-status", "--no-renames", before, after).splitlines()
    ]
    differences, added, others = [], [], []
    for kind, path in status:
        if path == ROWS:
            continue
        if not path.endswith(".gleam"):
            differences.append(f"{path} is not a Gleam file")
        elif kind == "D":
            differences.append(f"{path} is deleted")
        elif kind == "A":
            if not path.startswith(FOLDER):
                differences.append(f"{path} is new outside {FOLDER}")
            added.append(path)
        elif path != SOURCE:
            others.append(path)

    def show(commit, path):
        return git(root, "show", f"{commit}:{path}")

    old = gleam_source.parse(show(before, SOURCE))
    places = {p: gleam_source.parse(show(after, p)) for p in [SOURCE, *added]}
    new_modules = {module_path(p): definitions(places[p]) for p in added}
    router = PACKAGE + ROUTER
    old_moved = {router: definitions(old)}
    new_moved = {router: definitions(places[SOURCE]), **new_modules}

    old_names = Names(old, old_moved)
    items = {(i.kind, i.name): i for i in old.items}
    held = collections.defaultdict(list)
    for path, module in places.items():
        names = Names(module, new_moved)
        for item in module.items:
            held[item.kind, item.name].append((path, module, names, item))
            if (item.kind, item.name) not in items:
                differences.append(f"{item.name} is new in {path}")
    for key, item in items.items():
        found = held.get(key, [])
        if len(found) != 1:
            differences.append(f"{item.name} is in {len(found)} files")
            continue
        path, module, names, moved_item = found[0]
        if item_stream(old, old_names, item) != item_stream(module, names, moved_item):
            differences.append(f"{item.name} differs in {path}")
        if item.public and not moved_item.public:
            differences.append(f"{item.name} is no longer pub in {path}")

    # Outside every definition: the rule file's doc, and nothing new.
    for path, module in places.items():
        for comment in outside(module) - (outside(old) if path == SOURCE else collections.Counter()):
            differences.append(f"{path} has a new comment outside any definition: {comment}")
    if above_imports(old) != above_imports(places[SOURCE]):
        differences.append(f"{SOURCE} differs in what stands above its imports")

    for path in others:
        old_tokens, old_paths = importer_stream(show(before, path), old_moved)
        new_tokens, new_paths = importer_stream(show(after, path), new_moved)
        if old_tokens != new_tokens:
            differences.append(f"{path} differs beyond its imports and the moved names")
        for extra in sorted(new_paths - old_paths - set(new_moved)):
            differences.append(f"{path} imports {extra}, which it did not")
    return differences, len(items), len(others)


def main(argv):
    if len(argv) not in (2, 3):
        print("usage: python3 -I scripts/workflow/prove_move.py BEFORE AFTER [ROOT]")
        return 2
    try:
        differences, items, importers = compare(argv[2] if len(argv) == 3 else ".", *argv[:2])
    except (Unreadable, gleam_source.ParseError) as unreadable:
        print(unreadable)
        return 2
    for difference in differences:
        print(difference)
    print(f"{items} items and {importers} importers checked, {len(differences)} differences")
    return 1 if differences else 0


if __name__ == "__main__":
    sys.exit(main(sys.argv[1:]))
