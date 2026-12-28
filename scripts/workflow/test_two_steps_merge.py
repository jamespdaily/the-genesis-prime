"""Two steps that each add a message and a migration merge without a conflict.

The end condition of the shared-lists set: a message and a migration touch lists that other steps
touch too (the schema, the generated message files, the routing table, the owner lists, the
named-schemas list, the migration folder, the whole-server markers), and a step that writes its
entry at its own place in each list meets no conflict from another step that does the same.

The scratch repository is built in a temp folder from the real files of this tree. Each of two
branches adds a client message, a server message and a migration the way a step does, one at a
place a third of the way down each list and the other at the end of each list (two entries at the
end of one list are one place and conflict by nature, so they are not the case); both
migrations carry the same number. The generated message files are not generated here (the
generator is Gleam), so each branch writes the lines the generator writes for its messages, at the
place the schema order gives them.

The merged tree is held to the two rules a merge may break, read here in Python (the Gleam rules
run over the real tree in the full check, not over this scratch one): the migration-hash rule
(`test/code_rule/migration_hash.gleam`: each migration has a hash file holding its SHA-256, and no
hash file is without its migration) and the part of the whole-server rule that a merge can break
(`test/code_rule/whole_server_rule.gleam`: a `// Whole server:` line sits directly above its
`pub fn`, and no branch's marker is lost). The whole-server rule's call graph is not read here.

Run: python3 -I scripts/workflow/test_two_steps_merge.py
"""

import hashlib
import os
import re
import subprocess
import sys
import tempfile
import unittest
from pathlib import Path
from unittest import mock

ROOT = Path(__file__).resolve().parents[2]

sys.path.insert(0, str(ROOT / ".claude/skills/decoding-the-client/scripts"))

import check_facts  # noqa: E402

ROUTING = "src/genesis_prime/link/routing.gleam"
SCHEMA = "src/genesis_prime/data/message/schema.toml"
CLIENT = "src/genesis_prime/data/message/client_message.gleam"
REQUEST = "src/genesis_prime/data/message/client_request.gleam"
SERVER = "src/genesis_prime/data/message/server_message.gleam"
SQL = "src/genesis_prime/platform/store/sql.gleam"
INTENT = "src/genesis_prime/connection/intent.gleam"
CLIENT_TEST = "test/data/message/client_message_test.gleam"
ROUTING_TEST = "test/link/routing_test.gleam"
IMPORT_RULE = "test/code_rule/import_rule.gleam"
NAMED_SCHEMAS = "test/priv/migrations/named_schemas_test.gleam"
WHOLE_SERVER = "test/code_rule/whole_server_rule.gleam"
FACTS = ".claude/skills/decoding-the-client/references/client-facts.toml"
TOPIC_FACTS = ".claude/skills/decoding-the-client/references/facts"
HASHES = "test/code_rule/migration_hashes"
MARKER = "// Whole server:"

# The places in a list: a third of the way down it, or its end.
MID, END = "mid", "end"

# The two steps: the name of each step's message pair and where it writes in each list.
STEPS = (("aa_probe", MID, 0x0F01), ("zz_probe", END, 0x0F11))

GIT_ENV = {
    "GIT_CONFIG_GLOBAL": "/dev/null",
    "GIT_CONFIG_NOSYSTEM": "1",
    "GIT_CONFIG_COUNT": "2",
    "GIT_CONFIG_KEY_0": "gc.auto",
    "GIT_CONFIG_VALUE_0": "0",
    "GIT_CONFIG_KEY_1": "maintenance.auto",
    "GIT_CONFIG_VALUE_1": "false",
    "GIT_AUTHOR_NAME": "proof",
    "GIT_AUTHOR_EMAIL": "proof@example.invalid",
    "GIT_COMMITTER_NAME": "proof",
    "GIT_COMMITTER_EMAIL": "proof@example.invalid",
}


def camel(snake: str) -> str:
    return "".join(word.capitalize() for word in snake.split("_"))


def routing_doc(text: str) -> list[str]:
    """The lines of a Gleam file's leading `////` module doc."""
    doc = []
    for line in text.split("\n"):
        if not line.startswith("////"):
            break
        doc.append(line)
    return doc


def feature_variants(routing: str) -> list[str]:
    """The variants of the `Feature` type of the routing module."""
    body = routing.split("pub type Feature {\n", 1)[1].split("\n}", 1)[0]
    return re.findall(r"^  ([A-Z][A-Za-z0-9]*)$", body, re.MULTILINE)


class Tree:
    """A scratch tree's files as text, edited in memory and written once per commit."""

    def __init__(self, path: Path):
        self.path = path

    def read(self, name: str) -> str:
        return (self.path / name).read_text()

    def write(self, name: str, text: str) -> None:
        target = self.path / name
        target.parent.mkdir(parents=True, exist_ok=True)
        target.write_text(text)


def add_after(text: str, pattern: str, where: str, new: str) -> str:
    """Writes `new` after the line, among those that match `pattern`, a third of the way down
    (MID) or the last (END). A match is a whole statement on one line."""
    lines = text.split("\n")
    hits = [i for i, line in enumerate(lines) if re.match(pattern, line)]
    assert hits, f"no line matches {pattern}"
    at = hits[len(hits) // 3] if where == MID else hits[-1]
    lines[at + 1 : at + 1] = new.rstrip("\n").split("\n")
    return "\n".join(lines)


def add_before(text: str, pattern: str, where: str, new: str) -> str:
    """Writes `new` before the line, among those that match `pattern`, a third of the way down
    (MID) or after the last (END), which is the line before the closer of the list."""
    lines = text.split("\n")
    hits = [i for i, line in enumerate(lines) if re.match(pattern, line)]
    assert hits, f"no line matches {pattern}"
    at = hits[len(hits) // 3] if where == MID else hits[-1] + 1
    lines[at:at] = new.rstrip("\n").split("\n")
    return "\n".join(lines)


def add_at_list_end(text: str, start: str, closer: str, new: str) -> str:
    """Writes `new` as the last entry of the list that starts at `start` and ends at `closer`."""
    first = text.index(start)
    end = text.index(closer, first)
    return text[:end] + new.rstrip("\n") + "\n" + text[end:]


def add_sorted(text: str, pattern: str, key: str, new: str) -> str:
    """Writes `new` in a sorted run of statements: before the first one whose name (group 1 of
    `pattern`) sorts after `key`, else after the last (past a statement of several lines)."""
    lines = text.split("\n")
    hits = []
    for i, line in enumerate(lines):
        found = re.match(pattern, line)
        if found:
            hits.append((i, found.group(1)))
            if found.group(1) > key:
                lines[i:i] = new.rstrip("\n").split("\n")
                return "\n".join(lines)
    at = hits[-1][0]
    if lines[at].endswith("{"):
        while not lines[at].startswith("}"):
            at += 1
    lines[at + 1 : at + 1] = new.rstrip("\n").split("\n")
    return "\n".join(lines)


def region(text: str, start: str, closer: str) -> tuple[str, str, str]:
    """The text before, inside and after the part that begins at `start` and ends at `closer`."""
    first = text.index(start) + len(start)
    last = text.index(closer, first)
    return text[:first], text[first:last], text[last:]


def generated(text: str, kinds: dict[str, str], name: str, snake: str, number: int, where: str) -> str:
    """The lines the message generator writes for a message into a generated message file: its
    import (alphabetical) and, at the place the schema order gives it, one line for each kind of
    statement the file holds, which `kinds` maps from a pattern of such a line to the line."""
    variant = camel(name)
    text = add_sorted(
        text,
        r"import genesis_prime/data/message/([a-z0-9_]+)",
        name,
        f"import genesis_prime/data/message/{name}.{{type {variant}}}",
    )
    for pattern, line in kinds.items():
        text = add_after(text, pattern, where, line.format(V=variant, v=name, id=number))
    return text


CLIENT_KINDS = {
    r"^  [A-Z][A-Za-z0-9]*\(message: [A-Z][A-Za-z0-9]*\)$": "  {V}(message: {V})",
    r"^    0x[0-9A-F]{4} -> decoded\(body, message_id, \w+\.decode, \w+\)$": (
        "    0x{id:04X} -> decoded(body, message_id, {v}.decode, {V})"
    ),
    r"^    [A-Za-z0-9]+\(message:\) -> \w+\.encode\(message\)$": "    {V}(message:) -> {v}.encode(message)",
    r"^    [A-Za-z0-9]+\(\.\.\) -> \w+\.message_id$": "    {V}(..) -> {v}.message_id",
    r'^    [A-Za-z0-9]+\(\.\.\) -> "\w+"$': '    {V}(..) -> "{v}"',
}
REQUEST_KINDS = {
    r"^  [A-Z][A-Za-z0-9]*\(message: [A-Z][A-Za-z0-9]*\)$": "  {V}(message: {V})",
    r"^    client_message\.\w+\(message:\) -> \w+\(message:\)$": "    client_message.{V}(message:) -> {V}(message:)",
}
SERVER_KINDS = {
    r"^  [A-Z][A-Za-z0-9]*\(message: [A-Z][A-Za-z0-9]*\)$": "  {V}(message: {V})",
    r"^    0x[0-9A-F]{4} -> decoded\(body, message_id, \w+\.decode, \w+\)$": (
        "    0x{id:04X} -> decoded(body, message_id, {v}.decode, {V})"
    ),
    r'^    [A-Za-z0-9]+\(\.\.\) -> "\w+"$': '    {V}(..) -> "{v}"',
}


def message_module(name: str, number: int) -> str:
    variant = camel(name)
    return (
        "//// Generated from `schema.toml` by `tools/generate_messages`;\n//// never edited by hand.\n\n"
        f"pub const message_id = 0x{number:04X}\n\npub type {variant} {{\n  {variant}(value: Int)\n}}\n"
    )


def schema_block(name: str, number: int, direction: str) -> str:
    return (
        f'[[message]]\nid = 0x{number:04X}\nname = "{name}"\ndirection = "{direction}"\n'
        f'evidence = "opcode.0x{number:x}"\nsummary = "probe"\nfields = [\n'
        f'  {{ name = "value", kind = "unsigned", bits = 32, evidence = "0x1400806f0", named_by = "opcode.0x{number:x}" }},\n]\n\n'
    )


def add_step(tree: Tree, step: str, where: str, first_id: int) -> None:
    """What one step writes: a client message, a server message and a migration, each at the place
    `where` in every list the real step edits."""
    client, server = f"{step}_request", f"{step}_reply"
    c, s = camel(client), camel(server)
    ids = (first_id, first_id + 1)

    # The schema: the two messages, before a message a third of the way down or at the file's end.
    schema = tree.read(SCHEMA)
    blocks = schema_block(client, ids[0], "client_to_server") + schema_block(server, ids[1], "server_to_client")
    if where == MID:
        schema = add_before(schema, r"^\[\[message\]\]$", MID, blocks)
    else:
        schema = schema.rstrip("\n") + "\n\n" + blocks.rstrip("\n") + "\n"
    tree.write(SCHEMA, schema)

    # The generated files the generator writes from the schema.
    tree.write(f"src/genesis_prime/data/message/{client}.gleam", message_module(client, ids[0]))
    tree.write(f"src/genesis_prime/data/message/{server}.gleam", message_module(server, ids[1]))
    tree.write(CLIENT, generated(tree.read(CLIENT), CLIENT_KINDS, client, client, ids[0], where))
    tree.write(REQUEST, generated(tree.read(REQUEST), REQUEST_KINDS, client, client, ids[0], where))
    tree.write(SERVER, generated(tree.read(SERVER), SERVER_KINDS, server, server, ids[1], where))

    # The client message's own test: its import and its sample.
    text = tree.read(CLIENT_TEST)
    text = add_sorted(
        text, r"import genesis_prime/data/message/([a-z0-9_]+)", client, f"import genesis_prime/data/message/{client}.{{{c}}}"
    )
    sample = f"    #(0x{ids[0]:04X}, client_message.{c}(message: {c}(value: 1))),"
    if where == MID:
        text = add_before(text, r"^    #\(", MID, sample)
    else:
        text = add_at_list_end(text, "pub fn client_samples", "  ]\n", sample)
    tree.write(CLIENT_TEST, text)

    # The two exhaustive lists of client messages, the generated `inner_frame` and the hand-written
    # one of the intent module: the new one joins a group of alternatives.
    for path, module, tail in ((CLIENT, "", "None"), (INTENT, "client_request.", "Outside")):
        text = tree.read(path)
        arm = rf"^    \| {re.escape(module)}\w+\(\.\.\)"
        if where == MID:
            text = add_after(text, arm + "$", MID, f"    | {module}{c}(..)")
        else:
            last = re.findall(arm + f" -> {tail}$", text, re.MULTILINE)[-1]
            text = text.replace(last, last.replace(f" -> {tail}", "") + f"\n    | {module}{c}(..) -> {tail}")
        tree.write(path, text)

    # The routing table: import, Feature variant, the doc's list when it has one, and the row.
    text = tree.read(ROUTING)
    text = add_sorted(text, r"import genesis_prime/data/message/([a-z0-9_]+)", client, f"import genesis_prime/data/message/{client}")
    before, body, after = region(text, "pub type Feature {\n", "\n}")
    body = add_after(body, r"^  [A-Z][A-Za-z0-9]*$", where, f"  /// probe\n  {c}")
    text = before + body + after
    text = list_in_doc(text, c, where)
    row = f"  Row({client}.message_id, InsideWorldMessage, {c}, Unit, [], [AtWorld]),"
    if where == MID:
        text = add_after(text, r"^  Row\(.*\),$", MID, row)
    else:
        text = add_at_list_end(text, "const table = [", "\n]\n", row)
    tree.write(ROUTING, text)

    # The routing test's owners and the import rule's unit-fact features.
    text = tree.read(ROUTING_TEST)
    owner = f"  #(InsideWorldMessage, 0x{ids[0]:04X}, Unit, []),"
    if where == MID:
        text = add_after(text, r"^  #\(InsideWorldMessage, 0x[0-9A-F]{4}, \w+, \[.*\]\),$", MID, owner)
    else:
        text = add_at_list_end(text, "const owners = [", "\n]\n", owner)
    tree.write(ROUTING_TEST, text)
    text = tree.read(IMPORT_RULE)
    if where == MID:
        text = add_after(text, r"^    0x[0-9A-F]{4},$", MID, f"    0x{ids[0]:04X},")
    else:
        text = add_at_list_end(text, "pub const unit_fact_features = [", "\n]\n", f'  #("unit/{step}", [\n    0x{ids[0]:04X},\n  ]),')
    tree.write(IMPORT_RULE, text)

    # The migration (the same number on both branches), its hash file, the named-schemas list and
    # the generated queries module.
    migration = f"0093_{step}"
    sql = f"-- probe {step}\ncreate table character_{step} (id integer primary key);\n"
    tree.write(f"priv/migrations/{migration}.sql", sql)
    tree.write(f"{HASHES}/{migration}.sha256", hashlib.sha256(sql.encode()).hexdigest() + "\n")
    text = tree.read(NAMED_SCHEMAS)
    text = add_sorted(text, r'  #\("([a-z_0-9]+)", "character"\),', f"character_{step}", f'  #("character_{step}", "character"),')
    tree.write(NAMED_SCHEMAS, text)
    query = f"/// probe query of {step}\npub fn {step}_probe() -> Nil {{\n  Nil\n}}\n"
    text = tree.read(SQL)
    if where == MID:
        lines = text.split("\n")
        at = next(i for i, line in enumerate(lines) if re.match(r"pub fn ([a-z_0-9]+)\(", line))
        while lines[at - 1].startswith(("///", "@")):
            at -= 1
        lines[at:at] = query.split("\n")
        text = "\n".join(lines)
    else:
        text = text.rstrip("\n") + "\n\n" + query
    tree.write(SQL, text)

    # A fact file of the step's own topic, and a new test file with its whole-server marker.
    tree.write(f"{TOPIC_FACTS}/probe_{step}.toml", f'["probe.{step}"]\nstatement = "probe"\nproof = "probe"\ngrade = "sure"\n')
    tree.write(
        f"test/root/probe_{step}_test.gleam",
        "import genesis_prime/root/server\n\n"
        f"{MARKER} probe {step}\npub fn probe_{step}_test() {{\n  let _ = server.start\n  Nil\n}}\n",
    )


def list_in_doc(text: str, variant: str, where: str) -> str:
    """A step keeps the routing module's doc true: when the doc names Feature variants, it adds
    its own to that list, at the place `where` in it. A doc that names none is left as it is, so
    a step adds no line there."""
    doc = routing_doc(text)
    names = [name for name in feature_variants(text) for line in doc if re.search(rf"\b{name}\b", line)]
    if not names:
        return text
    in_doc = [name for name in dict.fromkeys(names)]
    anchor = in_doc[len(in_doc) // 3] if where == MID else in_doc[-1]
    return re.sub(rf"\b{anchor}\b", f"{anchor}, {variant}", text, count=1)


def git(path: Path, *args: str, check: bool = True) -> subprocess.CompletedProcess:
    return subprocess.run(
        ["git", *args],
        cwd=path,
        check=check,
        capture_output=True,
        text=True,
        # An inherited GIT_DIR or GIT_WORK_TREE would send the scratch commits into the repository that ran the test.
        env={**{k: v for k, v in os.environ.items() if not k.startswith("GIT_")}, **GIT_ENV},
    )


EDITED = (
    ROUTING, SCHEMA, CLIENT, REQUEST, SERVER, SQL, INTENT, CLIENT_TEST, ROUTING_TEST, IMPORT_RULE, NAMED_SCHEMAS, FACTS, WHOLE_SERVER,
    ".gitattributes",
)


def real_files() -> list[str]:
    """The real files the scratch repository starts from: the ones the steps edit, the migrations
    with their hash files, and the test files that carry a whole-server marker."""
    listed = subprocess.run(
        ["git", "ls-files", "-z", "priv/migrations", HASHES, "test", "src", "dev"],
        cwd=ROOT, check=True, capture_output=True, text=True,
    ).stdout.split("\0")
    kept = [f for f in listed if f.startswith(("priv/migrations/", HASHES + "/"))]
    marked = [f for f in listed if f.endswith(".gleam") and f.startswith("test/") and MARKER in (ROOT / f).read_text()]
    return sorted({*EDITED, *kept, *marked})


def build_repository(folder: Path) -> Tree:
    """A git repository of the real files, committed on `main`."""
    for name in real_files():
        target = folder / name
        target.parent.mkdir(parents=True, exist_ok=True)
        target.write_bytes((ROOT / name).read_bytes())
    git(folder, "init", "-q", "-b", "main")
    git(folder, "add", "-A")
    git(folder, "commit", "-q", "-m", "the real files")
    return Tree(folder)


COUNT_LINE = "//// Whole-server tests counted: 3"


def merge_two_steps(folder: Path, shared_line: bool) -> subprocess.CompletedProcess:
    """Each step on its own branch from `main`, then the first branch merged with the second.
    With `shared_line`, `main` first gains a count line in the whole-server rule's doc, which each
    step rewrites to count its own test (the line the rule's count was before the markers)."""
    tree = build_repository(folder)
    if shared_line:
        text = tree.read(WHOLE_SERVER)
        tree.write(WHOLE_SERVER, COUNT_LINE + "\n" + text)
        git(folder, "commit", "-q", "-am", "a shared count line")
    for step, where, number in STEPS:
        git(folder, "switch", "-q", "-c", step, "main")
        add_step(tree, step, where, number)
        if shared_line:
            tree.write(WHOLE_SERVER, tree.read(WHOLE_SERVER).replace(COUNT_LINE, f"{COUNT_LINE[:-1]}4 ({step})", 1))
        git(folder, "add", "-A")
        git(folder, "commit", "-q", "-m", f"step {step}")
    git(folder, "switch", "-q", STEPS[0][0])
    return git(folder, "merge", "--no-edit", STEPS[1][0], check=False)


def migration_hash_breaches(tree: Tree) -> list[str]:
    """The migration-hash rule over a tree: a migration with no hash file, a changed one and a hash
    file with no migration."""
    migrations = {p.stem: p for p in (tree.path / "priv/migrations").glob("*.sql")}
    hashes = {p.stem: p for p in (tree.path / HASHES).glob("*.sha256")}
    breaches = [f"{name}: no hash file" for name in migrations if name not in hashes]
    breaches += [f"{name}: no migration" for name in hashes if name not in migrations]
    for name, path in migrations.items():
        if name in hashes and hashes[name].read_text().strip() != hashlib.sha256(path.read_bytes()).hexdigest():
            breaches.append(f"{name}: a different hash")
    return breaches


def markers(tree: Tree) -> set[tuple[str, str]]:
    """The whole-server markers of a tree as (file, test function), and a breach as ("breach", where)
    for a marker with no reason or not directly above a `pub fn` (past its doc lines)."""
    found = set()
    for path in (tree.path / "test").rglob("*.gleam"):
        lines = path.read_text().split("\n")
        for i, line in enumerate(lines):
            if not line.startswith(MARKER):
                continue
            below = i + 1
            while below < len(lines) and lines[below].startswith("///"):
                below += 1
            function = re.match(r"pub fn (\w+_test)\(", lines[below]) if below < len(lines) else None
            if function and line[len(MARKER) :].strip():
                found.add((str(path.relative_to(tree.path)), function.group(1)))
            else:
                found.add(("breach", f"{path.relative_to(tree.path)}:{i + 1}"))
    return found


class TwoStepsMergeTest(unittest.TestCase):
    def test_routing_doc_names_no_feature_variant(self) -> None:
        text = (ROOT / ROUTING).read_text()
        doc = "\n".join(routing_doc(text))
        variants = feature_variants(text)
        self.assertGreater(len(variants), 40, "the Feature type was read")
        named = [name for name in variants if re.search(rf"\b{name}\b", doc)]
        self.assertEqual([], named, "the module doc of the routing table names these Feature variants")

    def test_two_branches_that_each_add_a_message_and_a_migration_merge_without_a_conflict(self) -> None:
        with tempfile.TemporaryDirectory() as folder:
            merged = merge_two_steps(Path(folder), shared_line=False)
            self.assertEqual(
                0, merged.returncode, f"the merge conflicts:\n{merged.stdout}\n{merged.stderr}"
            )
            self.assertNotIn("CONFLICT", merged.stdout)
            tree = Tree(Path(folder))
            for step, _, _ in STEPS:
                self.assertIn(f'name = "{step}_request"', tree.read(SCHEMA))
                self.assertIn(f"{camel(step)}Request(..)", tree.read(CLIENT))
                self.assertIn(f"client_message.{camel(step)}Request(message:)", tree.read(REQUEST))
                self.assertIn(f"{camel(step)}Reply(..)", tree.read(SERVER))
                self.assertIn(f"Row({step}_request.message_id", tree.read(ROUTING))
                self.assertIn(f'"character_{step}"', tree.read(NAMED_SCHEMAS))
            with mock.patch.object(check_facts, "FACT_FILE", Path(folder) / FACTS):
                records = check_facts.load_all()
            for step, _, _ in STEPS:
                self.assertIn(f"probe.{step}", records, "the step's fact file is read after the merge")
            self.assertEqual([], migration_hash_breaches(tree), "the merged tree breaks the migration-hash rule")
            real = markers(Tree(ROOT))
            kept = markers(tree)
            self.assertLessEqual(real, kept, "the merged tree lost a whole-server marker of the real files")
            self.assertEqual(
                {(f"test/root/probe_{step}_test.gleam", f"probe_{step}_test") for step, _, _ in STEPS},
                kept - real,
                "the merged tree keeps each branch's whole-server marker and breaks none",
            )

    def test_the_same_merge_with_a_shared_count_line_conflicts(self) -> None:
        with tempfile.TemporaryDirectory() as folder:
            merged = merge_two_steps(Path(folder), shared_line=True)
            self.assertNotEqual(0, merged.returncode, "a line both branches rewrite merged without a conflict")
            conflicted = git(Path(folder), "diff", "--name-only", "--diff-filter=U").stdout.split()
            self.assertIn(WHOLE_SERVER, conflicted, "the count line conflicts")


if __name__ == "__main__":
    unittest.main()
