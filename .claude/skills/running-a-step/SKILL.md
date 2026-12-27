---
name: running-a-step
description: How the coordinator carries a step from design to merge - the issue, the phases, the brief block, reviews, fix round, failures, tracking and the live sitting. Use when planning a milestone, filing an issue, or running a step.
---

# Running a step

The coordinator (the main session) owns a step to its merge; other roles are fresh agents with their own files. The step's issue holds its state, so a new session resumes from the parent issue and the board.

## The issue

- The body holds the current state, edited in place: Goal and proof, Done when, Test list, Decisions (one dated line each), Status (one line).
- Comments are events, with a fixed first line: `**Hand-back** <branch> @ <commit>`, `## Result review`.
- Long evidence (the map, a Codex review, measurements) is an issue artifact, Markdown, one per kind per issue, named Map, Design or Measurements, under about two pages. Five top lines: name, covers, base commit, date, status (draft, settled, superseded). Facts are table rows with file:line and a source mark (client, retail record, bezgelor, guess); raw data is a TSV or JSON attachment. The Map is one page: facts, questions for Jim, options, draft tests.

## The phases

Test list (with a Design and its review when needed), shape (when processes change), one builder, hand-back check, one result review, fix round if needed, green, merge.
- No builder starts until the approved list is posted in the issue body under a "Test list" heading; `scripts/workflow/test_list_check.py --existing BASE N` exits 2 when none is.
- Ask Jim the decisions CLAUDE.md (Steps) lists, in one batch while the list is drafted; decide the rest and say what was chosen.
- Up to four approved steps may merge together: each branch joins the one ahead of it, so the last holds them all, and CI's full check on that joined commit covers the four. Then `scripts/workflow/merge_when_green.sh P` merges the last one's pull request; check that the others read as merged and their issues' cards as Done. A failure stops all four until its cause is fixed in the step that made it. A step alone merges the same way; the merge line carries `step_measure.py N`.
- After each merge, say in one line what can start now (a step whose blockers are all merged, or that stacks on a named base branch, and that changes no function a running builder changes; the sharing rules above still decide); then remove the step's worktree from the main checkout (`git -C <main checkout> worktree remove`, never from inside it, which leaves the shell in a folder that no longer exists) and stop each agent that has finished.
- Name every agent after its step and role (`bot-step-builder`, `loot-investigator`), so Jim can follow who does what and a message can reach one by name.
- When work runs and Jim has been quiet for a while, say in one line what is running, and again when that changes; when he writes again after a gap, open with where the work stands (done, in progress, waiting on him) before anything else.
- Every message to Jim follows his plain-words rule: the answer first, no issue number without its title, numbers with their unit.

## Design and test list

- One fresh investigator per step maps the code it touches and drafts the list. Planning a milestone is a run of its own.
- One case per decision the step adds, at the layer writing-tests names; a decision that fits a table test is a row, marked "row".
- A whole-server test only for a new message, a new order across processes, or a client flow none walks yet; it carries a `// Whole server:` marker with its reason. Each listed test names its layer; one above the pure rule says why the rule cannot decide it, else it is a row of the rule's table test.
- A Design, with one review before any code (`scripts/workflow/codex_review.sh ask`, else a `reviewer`), only for a step that adds or changes a process or plans over about 150 lines.
- For a change the client sees, trace the client's code from the step's messages to the visible goal; each check on that path is a test.
- Every client address the step will cite in code has a fact record before the builder starts: the investigator or the client-decoder writes the missing ones, and Jim approves them in the batch with the test list. Seen: pull requests failed the fact-checker in CI on a cited address with no record, each then waiting for Jim's approval.
- Weigh at least two options; reject one only on a measured cost or a client fact. Take the one that removes the cause for every case shown.
- Before approving, settle the review's open questions and trace every input the changed process takes.
- Steps that share no function run at once; parts that share one are one build. At most four builders run at once; `scripts/workflow/run_tests` decides how many test runs go at once. A Design investigator takes no builder slot.
- A step that builds on an unmerged step stacks on its branch (`gh stack link`, then `gh stack merge`); the base merges main at each builder session's start (no CI runs on a conflict).

## The shape

A step that changes processes, supervision or what one process asks another gets a shape commit first: types, signatures, supervision, each message's sequence, and what a passed deadline or a dead process does. Codex reviews it, else a `reviewer`.

## The brief block

- One fresh local `implementer` per step, in its own worktree, never `isolation: remote`. Split a build over about 2 hours or 60 files first.
- The coordinator opens the draft pull request before the builder starts.
- The brief is a short block at the top of the issue's Test list section; the builder's prompt is one line naming the issue. It names the simplest mechanism and each test's layer, no line budget. Its headings are in [brief.md](brief.md). A brief asks for no more local runs than the implementer file, plus `./check part fact-checker` before the hand-back; CI is the broad run.
- A scope change edits the Test list section in place; once the builder starts, changes go as a message.

## Reviews

- Run `scripts/workflow/test_list_check.py N BASE HEAD` first; a missing test goes to the fix round without a reviewer.
- A comment not headed `**Hand-back** <branch> @ <commit>`, or a hand-back with a field missing, goes back to the builder.
- After the hand-back check and before the result review, a Sonnet agent runs `/simplify` in the builder's worktree (the builder has no Skill tool) and posts a `## Simplify` comment: the findings per dimension (reuse, simplification, efficiency, altitude) and what each became. Its fixes are pushed before the last CI run.
- One result review per build, on the pushed commit once CI is green on it: by Codex (`scripts/workflow/codex_review.sh code`, with the test list and design text in its prompt) for a diff under about 300 changed lines (Jim's choice: not billed to Claude); by a `reviewer` for a larger or riskier one; either review also reads the diff for simplification, wasted work and whether the fix sits at the root cause (the reviewer's list names them; a Codex prompt says so); a CI failure goes to the builder with the findings.
- The coordinator reads every diff against the step's skills.
- A `## Result review` comment gives one line per finding: `fixed`, `deferred` or `rejected`, and `Codex` or `reviewer`, so a later count of what each check caught needs no guessing.

## The fix round

- Check each finding against the code, then fix what holds in one round. A few-line fix the coordinator makes, tests and pushes; a larger round goes to a fresh implementer, never the first builder.
- A bug the step caused is fixed before it merges. A test finding blocks the merge only as the reviewer's rule says; any other test and no-behaviour finding goes to the next step in the area.
- A top finding caused by the last fix is a second failure with one cause.

## Failures, gaps and questions

- Done is CI green with no rerun (`scripts/workflow/pr_wait.sh P`).
- A failure met in a step is fixed before it merges: in the step if it caused it, else in its own pull request first.
- A red main stops merging. A failure in a test the pull request did not touch is main's: never rerun or merge around it; name its cause and fix it first, then every open pull request merges main.
- Unhandled is missing, not a bug; build it only when the step's goal fails without it. A wrong, crashed or silently wrong result is a bug. Where evidence cannot settle it, ask Jim.
- A live report on a built system is a bug and the next step; on unbuilt work, a dated line on the issue that builds it. A milestone does not end with a bug open; when live reports keep extending it, propose a scope cut to Jim.
- A gap has a dated line on the open issue that closes it; closing an issue as not planned names where its open items go.
- A bug fix covers every type, row or path the same rule applies to; a suspected bug found by reading goes to a builder for its failing test at once.
- Before a fix, a question to Jim or a new issue, search the closed issues for the same cause.
- Two failures with one cause, or three in one module in a milestone, stop the patching: the next step finds the root cause and names the fix, check or redesign that removes it.

## The live sitting

When the client sees or sends something new, a goal's steps share one sitting after the last merges (`playing-live`), on a Veteran character except for the tutorial; the goal stays open until it passes.

## Tracking

- A milestone has a parent issue with a measured end condition; its sub-issues are the steps, ordered by blocked-by links (`scripts/workflow/card.sh block`). File every issue with `scripts/workflow/card.sh file`.
- Next step: biggest impact first (`gleam run -m tools/coverage`, `tools/unhandled_ranking`); a step handles a type for every row using it. The tutorial goal is last.
- Each step's map names what Eldan (`the-eldan-experiment`) and bezgelor do for the mechanic as leads, each marked with its source (CLAUDE.md, Authority).
- A new issue states its proof (a failing test, a measurement, a client fact or Jim's ask), else it is a line on the parent. It ends with `Done when:` (one sentence) and, when no list exists yet, `Test list: not drafted`.
- After each merge, post "Where it stands" from `scripts/workflow/where_it_stands.py PARENT`, and run it with `--body`.
- At a milestone's close, post the coverage measure and cost per type (`scripts/workflow/step_measure.py --milestone`); a cost that did not fall goes to Jim.
- When a rule is broken twice in a row, or catches nothing in ten steps, tell Jim with the counts and propose a check or a removal.
