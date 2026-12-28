"""Move the character's functions, constants and types out of its rule file, by a rows file.

Run: python3 -I scripts/workflow/move_functions.py ROWS [ROOT]

ROWS is a table of tab-separated `module kind name lines`, one row for each function, constant and
type of src/genesis_prime/character/character_rule.gleam: the module, under
src/genesis_prime/character/, that it lives in. ROOT is the project's folder, by default the
current one. The rows committed for the character are scripts/workflow/move_functions.tsv.

It writes each module with its definitions in the rule file's order. A definition changes only by a
module's name before a moved function or constant, by `pub` where another module needs it, and by
`gleam format` (a file that was not formatted before is not); types and constructors are imported
by name, so no body changes for them. A module
whose name a local or another import of a file has is imported there as `<name>_module`. It
rewrites the imports and qualified names of every file of src, test and dev that imports the rule
file, and drops an import that nothing uses. The rule file keeps its `////` doc; it prints each
other comment outside a definition, which it leaves out.

It refuses, writes nothing and exits 2 when the rule file holds a name with no row, a row names
what the rule file does not hold, the rows give an import cycle, or a move would need another
change than the above. A new name never stays in the rule file by default: add its row, the module
of the function that calls it; for a function two features call, the lowest module both can
import; character_rule only for a function that only chooses which feature gets a message.

Prove its output with scripts/workflow/prove_move.py.
"""

import collections
import subprocess
import sys
from pathlib import Path

sys.path.insert(0, str(Path(__file__).resolve().parent))

import gleam_source  # noqa: E402

SOURCE = "src/genesis_prime/character/character_rule.gleam"
ROUTER = "character_rule"
ROWS = "scripts/workflow/move_functions.tsv"
FOLDER = "src/genesis_prime/character/"
PACKAGE = "genesis_prime/character/"
TREES = ("src", "test", "dev")


class Refusal(Exception):
    def __init__(self, lines):
        super().__init__("\n".join(lines))
        self.lines = lines


def gleam_format(text):
    done = subprocess.run(
        ["gleam", "format", "--stdin"], input=text, capture_output=True, text=True
    )
    if done.returncode:
        raise Refusal([f"gleam format refused a written module: {done.stderr.strip()}"])
    return done.stdout


def read_rows(path):
    """{(kind, name): module}"""
    rows = {}
    for number, line in enumerate(Path(path).read_text().splitlines()[1:], 2):
        fields = line.split("\t")
        if len(fields) < 3:
            raise Refusal([f"{path}:{number}: a row is `module kind name lines`"])
        module, kind, name = fields[:3]
        if (kind, name) in rows:
            raise Refusal([f"{path}:{number}: a second row for {kind} {name}"])
        rows[kind, name] = module
    return rows


def definitions(module):
    """{(space, name): the key of the item that defines it}"""
    found = {}
    for item in module.items:
        key = (item.kind, item.name)
        found["type" if item.kind == "type" else "value", item.name] = key
        for constructor in item.constructors:
            found["constructor", constructor] = key
    return found


def space_of(ref):
    return "value" if ref.space == "shorthand" else ref.space


def target(ref, defined):
    """The key of the rule file's item a reference reads, if it reads one."""
    if ref.qualifier is not None:
        return None
    return defined.get((space_of(ref), ref.name))


def names(keys):
    return ", ".join(sorted(keys)) or "none"


def reaches(graph, start, goal):
    seen, open_ = set(), [start]
    while open_:
        node = open_.pop()
        if node == goal:
            return True
        if node not in seen:
            seen.add(node)
            open_.extend(graph.get(node, ()))
    return False


def a_cycle(graph):
    """The modules of one import cycle, in the order they import each other, or None."""
    done, path = set(), []

    def visit(node):
        if node in path:
            return path[path.index(node) :]
        if node in done:
            return None
        path.append(node)
        for next_ in sorted(graph.get(node, ())):
            found = visit(next_)
            if found:
                return found
        path.pop()
        done.add(node)
        return None

    for node in sorted(graph):
        found = visit(node)
        if found:
            return found
    return None


def check_rows(module, rows):
    """Refuse a name with no row, a row with no name, and a cycle."""
    defined = definitions(module)
    held = {(i.kind, i.name) for i in module.items}
    graph, calls = collections.defaultdict(set), {}
    for item in module.items:
        here = rows.get((item.kind, item.name))
        for ref in item.refs:
            key = target(ref, defined)
            there = rows.get(key) if key else None
            if here and there and here != there:
                graph[here].add(there)
                calls.setdefault((here, there), f"{item.name} reads {ref.name}")
    problems = [f"no such {kind}: {name}" for kind, name in sorted(set(rows) - held)]
    for item in module.items:
        key = (item.kind, item.name)
        if key in rows:
            continue
        callers = {
            rows.get((other.kind, other.name))
            for other in module.items
            for ref in other.refs
            if other is not item and target(ref, defined) == key
        } - {None}
        callees = {rows.get(target(ref, defined)) for ref in item.refs} - {None}
        fits = []
        for candidate in sorted(set(rows.values())):
            added = {m: set(to) for m, to in graph.items()}
            for caller in callers - {candidate}:
                added.setdefault(caller, set()).add(candidate)
            added.setdefault(candidate, set()).update(callees - {candidate})
            if not a_cycle(added):
                fits.append(candidate)
        problems.append(
            f"no row: {item.kind} {item.name}; called from {names(callers)}; "
            f"calls {names(callees)}; can take it: {names(fits)}"
        )
    cycle = a_cycle(graph)
    if cycle:
        for here, there in zip(cycle, cycle[1:] + cycle[:1]):
            problems.append(f"cycle: {here} -> {there}: {calls[here, there]}")
    if problems:
        raise Refusal(problems)


def alias_of(module):
    return module.rsplit("/", 1)[-1]


def free_alias(module, taken, where):
    """The name a file calls a new module by: its own, or `<name>_module` where a local or
    another import of the file has it."""
    for alias in (alias_of(module), alias_of(module) + "_module"):
        if alias not in taken:
            return alias
    raise Refusal([f"{where}: both names for the module {module} are taken"])


def import_line(path, unqualified, alias=None):
    line = f"import {path}"
    if unqualified:
        line += ".{" + ", ".join(unqualified) + "}"
    if alias:
        line += f" as {alias}"
    return line


def edited(text, start, end, edits):
    """text[start:end] with each (from, to, replacement) of edits applied."""
    out, at = [], start
    for from_, to, replacement in sorted(edits):
        out.append(text[at:from_])
        out.append(replacement)
        at = to
    out.append(text[at:end])
    return "".join(out)


class Split:
    def __init__(self, text, rows):
        self.module = gleam_source.parse(text)
        check_rows(self.module, rows)
        self.rows = rows
        self.text = text
        self.defined = definitions(self.module)
        self.used_outside = self.find_used_outside()

    def owner(self, key):
        return self.rows[key]

    def find_used_outside(self):
        """The keys another module reads, and the types such a name's signature shows."""
        items = {(i.kind, i.name): i for i in self.module.items}
        used = set()
        for key, item in items.items():
            for ref in item.refs:
                other = target(ref, self.defined)
                if other and self.owner(other) != self.owner(key):
                    used.add(other)
        open_ = [k for k, i in items.items() if k in used or i.public]
        while open_:
            item = items[open_.pop()]
            for ref in item.signature:
                other = target(ref, self.defined)
                if other and other not in used and not items[other].public:
                    used.add(other)
                    open_.append(other)
        return used

    def write(self, here):
        """The text of one module."""
        items = [i for i in self.module.items if self.owner((i.kind, i.name)) == here]
        unqualified = collections.defaultdict(set)  # target module -> entries to import
        qualified = set()  # target modules whose name is written before a call
        outside = set()  # (space, name) read from another import
        aliases = {r.qualifier for i in items for r in i.refs if r.qualifier is not None}
        bound = set().union(*(i.bound for i in items))
        written = {}  # target module -> the name this module calls it by
        for there in {
            self.owner(key)
            for i in items
            for r in i.refs
            if r.space == "value" and (key := target(r, self.defined))
        } - {here}:
            written[there] = free_alias(there, bound | aliases, here)
        bodies = []
        for item in items:
            edits = []
            for ref in item.refs:
                if ref.qualifier is not None:
                    continue
                key = target(ref, self.defined)
                if key is None:
                    outside.add((space_of(ref), ref.name))
                    continue
                there = self.owner(key)
                if there == here:
                    continue
                if ref.space == "shorthand":
                    raise Refusal(
                        [f"{item.name}: the label `{ref.name}:` reads a name that moves"]
                    )
                if ref.space == "value":
                    qualified.add(there)
                    edits.append((ref.start, ref.start, written[there] + "."))
                else:
                    prefix = "type " if ref.space == "type" else ""
                    unqualified[there].add(prefix + ref.name)
            key = (item.kind, item.name)
            if not item.public and key in self.used_outside:
                edits.append((item.keyword, item.keyword, "pub "))
            bodies.append(edited(self.text, item.start, item.end, edits))
        lines = []
        for old in self.module.imports:
            entries = [
                u.text()
                for u in old.unqualified
                if (u.space == "type" and ("type", u.alias) in outside)
                or (
                    u.space == "value"
                    and {("value", u.alias), ("constructor", u.alias)} & outside
                )
            ]
            if entries or old.alias in aliases:
                lines.append(import_line(old.path, entries, old.renamed and old.alias))
        for there in sorted(qualified | set(unqualified)):
            alias = written.get(there) or free_alias(there, aliases, here)
            renamed = alias != alias_of(there) and alias
            lines.append(import_line(PACKAGE + there, sorted(unqualified[there]), renamed))
        head = ""
        if here == ROUTER and self.module.imports:
            head = self.text[: self.module.imports[0].start]
        return head + "\n".join(lines) + "\n\n" + "\n\n".join(bodies) + "\n"

    def left_out(self):
        """The comments outside every definition and the rule file's `////` doc."""
        head = self.module.imports[0].start if self.module.imports else 0
        return [
            c
            for c in self.module.comments
            if c.start >= head and not any(i.start <= c.start < i.end for i in self.module.items)
        ]

    def importer(self, path, text):
        """The text of a file that imports the rule file, or None if it needs no change."""
        module = gleam_source.parse(text)
        router = [i for i in module.imports if i.path == PACKAGE + ROUTER]
        if not router:
            return None
        router = router[0]
        existing = {i.path: i for i in module.imports}
        bound = set().union(*(i.bound for i in module.items))
        edits, qualified, still_qualified = [], set(), False
        written = {}
        for item in module.items:
            for ref in item.refs:
                if ref.qualifier != router.alias:
                    continue
                key = self.defined.get((space_of(ref), ref.name))
                there = self.owner(key) if key else ROUTER
                if there == ROUTER:
                    still_qualified = True
                    continue
                other = existing.get(PACKAGE + there)
                if there not in written:
                    taken = bound | set(module.aliases())
                    written[there] = other.alias if other else free_alias(there, taken, path)
                alias = written[there]
                qualified.add(there)
                edits.append((ref.start, ref.start + len(router.alias), alias))
        moved = collections.defaultdict(list)
        kept = []
        for u in router.unqualified:
            spaces = ("type",) if u.space == "type" else ("value", "constructor")
            key = next((self.defined[s, u.name] for s in spaces if (s, u.name) in self.defined), None)
            there = self.owner(key) if key else ROUTER
            (kept if there == ROUTER else moved[there]).append(u.text())
        targets = sorted(qualified | set(moved))
        if not targets:
            return None
        lines = []
        if kept or still_qualified:
            lines.append(
                import_line(router.path, kept, router.renamed and router.alias)
            )
        for there in targets:
            other = existing.get(PACKAGE + there)
            if other:
                entries = [u.text() for u in other.unqualified]
                entries += [e for e in moved[there] if e not in entries]
                edits.append(
                    (
                        other.start,
                        other.end,
                        import_line(other.path, entries, other.renamed and other.alias),
                    )
                )
                continue
            alias = written.get(there) or free_alias(there, set(module.aliases()), path)
            renamed = alias != alias_of(there) and alias
            lines.append(import_line(PACKAGE + there, moved[there], renamed))
        end = router.end
        if not lines and text[end : end + 1] == "\n":
            end += 1
        edits.append((router.start, end, "\n".join(lines)))
        return edited(text, 0, len(text), edits)


def plan(root, rows_path):
    """({path: text} to write, the comments left out). Writes nothing."""
    rows = read_rows(rows_path)
    last = collections.defaultdict(set)
    for module in rows.values():
        last[alias_of(module)].add(module)
    twice = [f"two modules are named {a}: {names(m)}" for a, m in last.items() if len(m) > 1]
    if twice:
        raise Refusal(twice)
    split = Split((root / SOURCE).read_text(), rows)
    files = {}
    for here in sorted(set(rows.values())):
        path = f"{FOLDER}{here}.gleam"
        if here != ROUTER and (root / path).exists():
            raise Refusal([f"{path} is there already"])
        files[path] = split.write(here)
    for tree in TREES:
        for found in sorted((root / tree).rglob("*.gleam")):
            path = found.relative_to(root).as_posix()
            text = found.read_text()
            if path == SOURCE or PACKAGE + ROUTER not in text:
                continue
            new = split.importer(path, text)
            if new is not None:
                files[path] = new
    return files, [c.text for c in split.left_out()]


def main(argv, formatter=gleam_format):
    if len(argv) not in (1, 2):
        print("usage: python3 -I scripts/workflow/move_functions.py ROWS [ROOT]")
        return 2
    root = Path(argv[1] if len(argv) == 2 else ".")
    try:
        files, left_out = plan(root, argv[0])
        # A file that was not formatted stays so: formatting it would change lines nobody moved.
        for path, text in files.items():
            old = root / path
            if not old.exists() or formatter(old.read_text()) == old.read_text():
                files[path] = formatter(text)
    except (Refusal, gleam_source.ParseError) as refusal:
        print(refusal)
        print("nothing written")
        return 2
    for path, text in files.items():
        (root / path).parent.mkdir(parents=True, exist_ok=True)
        (root / path).write_text(text)
    for comment in left_out:
        print(f"left out: {comment}")
    print(f"{len(files)} files written")
    return 0


if __name__ == "__main__":
    sys.exit(main(sys.argv[1:]))
