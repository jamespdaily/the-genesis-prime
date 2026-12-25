"""Prints the draft of a milestone parent's "Where it stands" comment from GitHub's state.

    python3 -I scripts/workflow/where_it_stands.py PARENT [--body]

PARENT is the milestone parent's issue number. The script reads GitHub through `gh` and prints
Markdown; it posts nothing, so the coordinator adds the notes and posts it. Sections: the pull
requests merged since the parent's newest "Where it stands" comment (the last 24 hours when it
has none, and the line says so), the open pull requests with their checks, the pushed `jimd/*`
branches with no pull request (work that is not a board issue: those with a commit since the
earlier of that window's start and 24 hours ago), then the milestone's open issues on the board (project 2) that are in progress, waiting on Jim. The next-in-order list (the milestone's to-do issues, those with no open blocker
first, in the parent's sub-issue order) is not in the comment: with `--body` the script rewrites
the parent's body between `<!-- next-in-order -->` and `<!-- /next-in-order -->` with it (the
marked section is appended when the body has none) and prints nothing else. It exits non-zero
when a `gh` call fails.
"""
import concurrent.futures
import json
import re
import sys
import tempfile
from datetime import datetime, timedelta, timezone
from pathlib import Path

sys.path.insert(0, str(Path(__file__).resolve().parent))
import session_state  # noqa: E402

PROJECT = 2
OWNER = "jamespdaily"
REPOSITORY = "the-genesis-prime"
WITHOUT_COMMENT = timedelta(hours=24)
CAP_SECONDS = 60


def gh_json(*arguments):
    """The parsed JSON a `gh` call prints; raises when the call fails."""
    return json.loads(session_state.run(["gh", *arguments], cap_seconds=CAP_SECONDS))


def parse_time(text):
    return datetime.fromisoformat(text.replace("Z", "+00:00"))


def merged_since(since):
    """The pull requests merged after `since`, oldest first, as (number, title)."""
    rows = gh_json(
        "pr", "list", "--state", "merged", "--limit", "200",
        "--search", f"merged:>={since.strftime('%Y-%m-%dT%H:%M:%SZ')}",
        "--json", "number,title,mergedAt",
    )
    fresh = [row for row in rows if parse_time(row["mergedAt"]) > since]
    return [(row["number"], row["title"]) for row in sorted(fresh, key=lambda row: row["mergedAt"])]


# One page of a milestone's open issues with their card and blockers, 2 of the 5,000 points GitHub
# gives an hour. `gh project item-list` would read every card of the board: about 1,000 points a run.
# 50 is the most blockers GitHub lets an issue have.
ISSUES_QUERY = """
query($owner: String!, $repo: String!, $milestone: String!, $endCursor: String) {
  repository(owner: $owner, name: $repo) {
    issues(states: OPEN, first: 100, after: $endCursor, filterBy: {milestoneNumber: $milestone}) {
      pageInfo { hasNextPage endCursor }
      nodes {
        number
        title
        blockedBy(first: 50) { nodes { number state } }
        projectItems(first: 5) {
          nodes {
            project { number }
            status: fieldValueByName(name: "Status") { ... on ProjectV2ItemFieldSingleSelectValue { name } }
          }
        }
      }
    }
  }
}
"""


def open_issues(milestone_number):
    """The milestone's open issues, as GitHub's nodes with number, title, blockers and cards."""
    pages = gh_json(
        "api", "graphql", "--paginate", "--slurp", "-f", f"query={ISSUES_QUERY}",
        "-F", f"owner={OWNER}", "-F", f"repo={REPOSITORY}", "-f", f"milestone={milestone_number}",
    )
    return [node for page in pages for node in page["data"]["repository"]["issues"]["nodes"]]


def board_items(nodes, parent):
    """The issues on the board other than the parent, as (number, title, status)."""
    return [
        (node["number"], node["title"], (card["status"] or {}).get("name", ""))
        for node in nodes
        for card in node["projectItems"]["nodes"]
        if card["project"]["number"] == PROJECT and node["number"] != parent
    ]


def open_blockers(node):
    """The numbers of an issue's open blockers."""
    return [blocker["number"] for blocker in node["blockedBy"]["nodes"] if blocker["state"] == "OPEN"]


def pushed_branches(cutoff, with_pull_request):
    """The remote `jimd/*` branches with commits beyond main, no open pull request and a commit after `cutoff`."""
    root = session_state.ROOT
    session_state.run(["git", "fetch", "--prune", "origin"], cwd=root)
    listing = session_state.run(
        ["git", "for-each-ref", "--format=%(refname:short)|%(objectname:short)|%(committerdate:iso-strict)|%(contents:subject)",
         "refs/remotes/origin/jimd"],
        cwd=root,
    )
    found = []
    for row in listing.splitlines():
        ref, short, date, subject = row.split("|", 3)
        branch = ref.removeprefix("origin/")
        committed = parse_time(date).astimezone(timezone.utc)
        if branch in with_pull_request or committed <= cutoff:
            continue
        if int(session_state.run(["git", "rev-list", "--count", f"origin/main..{ref}"], cwd=root)) > 0:
            found.append((committed, f"- {branch} ({short}, {committed.strftime('%Y-%m-%d %H:%M')} UTC, {subject})"))
    return [line for _, line in sorted(found)] or ["- none"]


def issue_lines(items, status):
    return [f"- #{number} {title}" for number, title, item_status in items if item_status == status] or ["- none"]


def next_in_order(items, blockers, order):
    """The open to-do issues: no open blocker first, each group in the parent's sub-issue order."""
    todo = [item for item in items if item[2] == "To do"]
    todo.sort(key=lambda item: (bool(blockers[item[0]]), order.get(item[0], len(order))))
    return [
        f"- #{number} {title}" + (f" (blocked by {', '.join(f'#{b}' for b in blockers[number])})" if blockers[number] else "")
        for number, title, _ in todo
    ] or ["- none"]


NEXT_START = "<!-- next-in-order -->"
NEXT_END = "<!-- /next-in-order -->"


def with_next_section(body, next_lines):
    """The parent's body with the marked next-in-order section replaced, or appended when absent."""
    section = "\n".join([NEXT_START, "**Next in order**", *next_lines, NEXT_END])
    pattern = re.compile(re.escape(NEXT_START) + r".*?" + re.escape(NEXT_END), re.DOTALL)
    if pattern.search(body):
        return pattern.sub(lambda _: section, body, count=1)
    return f"{body.rstrip()}\n\n{section}\n"


def write_body(parent, next_lines):
    body = gh_json("issue", "view", str(parent), "--json", "body")["body"]
    with tempfile.NamedTemporaryFile("w", suffix=".md") as file:
        file.write(with_next_section(body, next_lines))
        file.flush()
        session_state.run(["gh", "issue", "edit", str(parent), "--body-file", file.name])


def draft(parent):
    """The comment draft and the next-in-order lines."""
    parent_data = gh_json("issue", "view", str(parent), "--json", "milestone,subIssues")
    if parent_data["milestone"] is None:
        sys.exit(f"issue {parent} has no milestone")
    milestone_title = parent_data["milestone"]["title"]
    order = {node["number"]: index for index, node in enumerate(parent_data["subIssues"]["nodes"])}
    now = datetime.now(timezone.utc)
    newest = session_state.milestone_comment(parent)
    if newest:
        since = parse_time(newest[0])
        window = f"since the last line ({newest[0][:16].replace('T', ' ')} UTC)"
    else:
        since = now - WITHOUT_COMMENT
        window = "in the last 24 hours (the parent has no \"Where it stands\" comment yet)"

    with concurrent.futures.ThreadPoolExecutor(max_workers=8) as pool:
        merged_job = pool.submit(merged_since, since)
        issues_job = pool.submit(open_issues, parent_data["milestone"]["number"])
        pulls = session_state.open_pull_requests()
        pushed_job = pool.submit(
            pushed_branches, min(since, now - WITHOUT_COMMENT), {branch for _, _, branch, _ in pulls}
        )
        nodes = issues_job.result()
        merged = merged_job.result()
        pushed = pushed_job.result()

    open_items = board_items(nodes, parent)
    found = {node["number"]: open_blockers(node) for node in nodes}
    pull_lines = [f"- #{number} {title} [{state}]" for number, title, _, state in pulls] or ["- none"]
    lines = [f"**Where it stands ({now.strftime('%Y-%m-%d')}, {milestone_title})**"]
    lines.append(f"- Merged {window}:")
    lines += [f"  - #{number} {title}" for number, title in merged] or ["  - none"]
    sections = (
        ("Open pull requests", pull_lines),
        ("Pushed, no pull request", pushed),
        ("In progress", issue_lines(open_items, "In progress")),
        ("Waiting on Jim", issue_lines(open_items, "Waiting on Jim")),
    )
    for heading, body in sections:
        lines.append(f"- {heading}:")
        lines += [f"  {line}" for line in body]
    lines.append("- Notes:")
    return "\n".join(lines), next_in_order(open_items, found, order)


def main():
    arguments = sys.argv[1:]
    body = "--body" in arguments
    if body:
        arguments.remove("--body")
    if len(arguments) != 1 or not arguments[0].isdigit():
        sys.exit(__doc__)
    comment, next_lines = draft(int(arguments[0]))
    if body:
        write_body(int(arguments[0]), next_lines)
    else:
        print(comment)


if __name__ == "__main__":
    main()
