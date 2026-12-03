#!/usr/bin/env python3
"""Fails when CLAUDE.md, a skill or an agent file cites something that does not exist.

    python3.13 -I scripts/workflow/cited_things.py

Run it in a git repository (CI's `tools` job runs it with GH_TOKEN set). It reads the tracked
files CLAUDE.md, `.claude/agents/*.md` and `.claude/skills/**/*.md`, prints one
`file:line: what` per problem and exits 1 when there is one, 2 when GitHub cannot be asked, else 0.

What is checked, and how it is written in the files:
- an issue or pull request number (`#N`, `issue N`, `pull request N`, `PR N`) must exist on
  GitHub; one call of `gh api graphql` answers every distinct number at once. A number cited as
  work still to do is written `open #N` (or `open issue #N`) and must be open; any other citation
  may be a closed issue (evidence of a finished measurement) or a merged pull request.
- a path with a root (`scripts/`, `dev/`, `test/`, `src/`, `priv/`, `.claude/`, `.github/`) must be
  a tracked file or folder (a glob needs one tracked match). A skill's own `scripts/X` is also looked
  for in that skill's folder. A path with a `<name>` placeholder is skipped, and so is one that
  starts with `~/`.
- a script name without a folder (`NAME.py`, `NAME.sh`) must be the name of a tracked file;
  `./check` and `setup-check` must be tracked files at the root. A name that is the last part of a
  `~/` path the same file cites (`env.sh` after `~/.genesis-prime/env.sh`) is that file, and skipped.
- a Markdown link is read relative to its file; a link with a scheme or only a `#part` is skipped.
- `gleam run -m MODULE` must be a file `dev/MODULE.gleam`.
- a skill (`NAME skill` with a hyphenated or backticked NAME, `skills/NAME`, an entry of an agent's
  frontmatter `skills:` list) must have `.claude/skills/NAME/SKILL.md`; an agent file's frontmatter
  `name:` must be its file name.
Not checked: agent names in prose, test names, environment variables.

Run the tests: python3.13 -I -m unittest discover -s scripts/workflow -p 'test_cited_things.py'
"""

import fnmatch
import json
import posixpath
import re
import subprocess
import sys
from pathlib import Path
from typing import NamedTuple

ROOTS = r"scripts|dev|test|src|priv|\.claude|\.github"
ISSUE = re.compile(r"(?<![\w&/])(?P<open>(?i:open) `?)?(?:(?:issue|pull request|PR) `?#?|#)(?P<number>\d+)\b")
PATH = re.compile(r"(?<![\w/.~<>$-])((?:%s)/[^\s`\"'(),;|\[\]]*)" % ROOTS)
HOME_PATH = re.compile(r"~/[^\s`\"'(),;|\[\]]*")
LINE_SUFFIX = re.compile(r":\d+(?::\d+)?$")
SCRIPT = re.compile(r"(?<![\w/.~<>$-])([\w-]+\.(?:py|sh))\b")
COMMAND = re.compile(r"(?<![\w/.-])(?:\./(check|setup-check)|(setup-check))(?![\w-])")
LINK = re.compile(r"\[[^\]]*\]\(([^)\s]+)\)")
MODULE = re.compile(r"gleam run -m ([\w/]+)")
SKILL_NAMED = re.compile(r"(?:`([a-z][a-z0-9-]*)`|(?<![\w`-])([a-z0-9]+(?:-[a-z0-9]+)+)) skill\b")
SKILL_FOLDER = re.compile(r"(?<![\w/.])skills/([a-z0-9][\w-]*)")
SKILL_OWN = re.compile(r"\.claude/skills/([^/]+)/")
AGENT_FILE = re.compile(r"\.claude/agents/([^/]+)\.md")
PROSE = re.compile(r"CLAUDE\.md|\.claude/agents/[^/]+\.md|\.claude/skills/.+\.md")
STATE_QUERY = (
    "query($owner: String!, $name: String!) { repository(owner: $owner, name: $name) { %s } }")
STATE_FIELD = "i%(n)s: issueOrPullRequest(number: %(n)s) { __typename ... on Issue { state } ... on PullRequest { state } }"


class Citation(NamedTuple):
    file: str
    line: int
    kind: str  # issue, path, glob, script, command, link, module, skill, agent-name
    target: str
    open_marked: bool = False


class LookupFailed(Exception):
    pass


def frontmatter_lines(lines: list[str]) -> range:
    """The 1-based numbers of the lines between the two `---` lines that open a file."""
    if not lines or lines[0].strip() != "---":
        return range(0)
    for index in range(1, len(lines)):
        if lines[index].strip() == "---":
            return range(2, index + 1)
    return range(0)


def citations(file: str, text: str) -> list[Citation]:
    """Everything `text`, the text of `file`, cites, in the order of the lines."""
    lines = text.splitlines()
    cited = []
    head = frontmatter_lines(lines)
    is_agent = AGENT_FILE.fullmatch(file) is not None
    in_skills = False
    home_names = {posixpath.basename(path.rstrip(".:")) for path in HOME_PATH.findall(text)}
    for number, line in enumerate(lines, 1):
        if number in head:
            if is_agent and line.startswith("name:"):
                cited.append(Citation(file, number, "agent-name", line[5:].strip()))
            if line.startswith("skills:"):
                in_skills = True
            elif in_skills and (entry := re.fullmatch(r"\s+- ([\w-]+)\s*", line)):
                cited.append(Citation(file, number, "skill", entry.group(1)))
            elif not line.startswith(" "):
                in_skills = False
        found: list[tuple[int, Citation]] = []
        for match in ISSUE.finditer(line):
            found.append((match.start(), Citation(file, number, "issue", match.group("number"), bool(match.group("open")))))
        for match in PATH.finditer(line):
            path = LINE_SUFFIX.sub("", match.group(1)).rstrip(".:")
            if re.search(r"[<>${}]", path):
                continue
            found.append((match.start(), Citation(file, number, "glob" if re.search(r"[*?]", path) else "path", path)))
        for match in SCRIPT.finditer(line):
            if match.group(1) in home_names:
                continue
            found.append((match.start(), Citation(file, number, "script", match.group(1))))
        for match in COMMAND.finditer(line):
            found.append((match.start(), Citation(file, number, "command", match.group(1) or match.group(2))))
        for match in LINK.finditer(line):
            target = match.group(1).split("#")[0]
            if target and not re.match(r"[a-z][a-z0-9+.-]*:", target):
                found.append((match.start(), Citation(file, number, "link", posixpath.normpath(posixpath.join(posixpath.dirname(file), target)))))
        for match in MODULE.finditer(line):
            found.append((match.start(), Citation(file, number, "module", match.group(1))))
        for match in SKILL_NAMED.finditer(line):
            found.append((match.start(), Citation(file, number, "skill", match.group(1) or match.group(2))))
        for match in SKILL_FOLDER.finditer(line):
            found.append((match.start(), Citation(file, number, "skill", match.group(1))))
        cited.extend(citation for _, citation in sorted(found, key=lambda item: item[0]))
    return cited


def problems(cited: list[Citation], tracked: set[str], issue_states: dict[int, str] | None) -> list[str]:
    """One `file:line: what` per citation whose thing does not exist; `issue_states` None skips the issues."""
    folders = {posixpath.dirname(path) for path in tracked}
    for path in list(folders):
        while path:
            path = posixpath.dirname(path)
            folders.add(path)

    def exists(path: str) -> bool:
        return path in tracked or path.rstrip("/") in folders

    def has_script_named(name: str) -> bool:
        return any(posixpath.basename(path) == name for path in tracked)

    found = []
    for each in cited:
        where = "%s:%d: " % (each.file, each.line)
        own = SKILL_OWN.match(each.file)
        if each.kind == "issue":
            if issue_states is None:
                continue
            number = int(each.target)
            state = issue_states.get(number)
            if state is None:
                found.append(where + "issue #%d does not exist" % number)
            elif each.open_marked and state != "OPEN":
                found.append(where + "open #%d is cited as work to do but is %s" % (number, state.lower()))
        elif each.kind in ("path", "glob"):
            candidates = [each.target] + (["%s/%s" % (own.group(0).rstrip("/"), each.target)]
                                          if own and each.target.startswith("scripts/") else [])
            if each.kind == "path" and not any(exists(path) for path in candidates):
                found.append(where + "%s is not a tracked file or folder" % each.target)
            if each.kind == "glob" and not any(fnmatch.filter(tracked, path) for path in candidates):
                found.append(where + "%s matches no tracked file" % each.target)
        elif each.kind == "script":
            if not has_script_named(each.target):
                found.append(where + "no tracked file is named %s" % each.target)
        elif each.kind == "command":
            if each.target not in tracked:
                found.append(where + "%s is not a tracked file at the root" % each.target)
        elif each.kind == "link":
            if not exists(each.target):
                found.append(where + "the link goes to %s, which is not tracked" % each.target)
        elif each.kind == "module":
            if "dev/%s.gleam" % each.target not in tracked:
                found.append(where + "gleam module %s has no file dev/%s.gleam" % (each.target, each.target))
        elif each.kind == "skill":
            if ".claude/skills/%s/SKILL.md" % each.target not in tracked:
                found.append(where + "skill %s has no .claude/skills/%s/SKILL.md" % (each.target, each.target))
        elif each.kind == "agent-name":
            expected = AGENT_FILE.fullmatch(each.file).group(1)
            if each.target != expected:
                found.append(where + "the agent is named %s but its file is %s.md" % (each.target, expected))
    return found


def scan(root: Path, tracked: list[str]) -> list[Citation]:
    """The citations of every tracked prose file under `root`."""
    cited = []
    for file in tracked:
        if PROSE.fullmatch(file) and (root / file).is_file():
            cited.extend(citations(file, (root / file).read_text()))
    return cited


def ask_github(numbers: list[int]) -> subprocess.CompletedProcess:
    fields = " ".join(STATE_FIELD % {"n": number} for number in numbers)
    return subprocess.run(
        ["gh", "api", "graphql", "-F", "owner={owner}", "-F", "name={repo}", "-f", "query=" + STATE_QUERY % fields],
        capture_output=True, text=True)


def read_answer(done: subprocess.CompletedProcess, numbers: list[int]) -> dict[int, str]:
    """The state of each number gh found. gh exits 1 with the JSON on stdout when a number is missing."""
    if not done.stdout.strip():
        raise LookupFailed(done.stderr.strip() or "gh answered nothing")
    try:
        answer = json.loads(done.stdout)
        repository = answer["data"]["repository"]
    except (ValueError, KeyError, TypeError):
        raise LookupFailed((done.stderr.strip() or "gh answered") + ": " + done.stdout.strip()[:300])
    other = [error for error in answer.get("errors", []) if error.get("type") != "NOT_FOUND"]
    if other:
        raise LookupFailed("GitHub refused: " + json.dumps(other)[:300])
    if done.returncode != 0 and "errors" not in answer:
        raise LookupFailed(done.stderr.strip() or "gh exited %d" % done.returncode)
    return {number: repository["i%d" % number]["state"] for number in numbers if repository.get("i%d" % number)}


def issue_states(numbers: list[int]) -> dict[int, str]:
    """The state of each of `numbers` that exists, from one GitHub call; a failed call is tried once more."""
    for attempt in (1, 2):
        try:
            return read_answer(ask_github(numbers), numbers)
        except (LookupFailed, OSError) as failure:
            if attempt == 2:
                raise LookupFailed(str(failure))
    raise AssertionError("unreachable")


def main() -> int:
    top = subprocess.run(["git", "rev-parse", "--show-toplevel"], capture_output=True, text=True)
    if top.returncode != 0:
        print("cited_things: not in a git repository: " + top.stderr.strip(), file=sys.stderr)
        return 2
    root = Path(top.stdout.strip())
    tracked = subprocess.run(["git", "ls-files"], cwd=root, capture_output=True, text=True, check=True).stdout.splitlines()
    cited = scan(root, tracked)
    numbers = sorted({int(each.target) for each in cited if each.kind == "issue"})
    try:
        states = issue_states(numbers) if numbers else {}
    except LookupFailed as failure:
        print("cited_things: the issue lookup failed: %s" % failure, file=sys.stderr)
        return 2
    found = problems(cited, set(tracked), states)
    for line in found:
        print(line)
    return 1 if found else 0


if __name__ == "__main__":
    sys.exit(main())
