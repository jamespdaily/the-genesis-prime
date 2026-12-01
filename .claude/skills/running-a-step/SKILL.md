---
name: running-a-step
description: How the coordinator carries a step from its design to merge - the phases, the brief, the reviews, the fix round, failures met during a step, tracking on GitHub, the live sitting and the closing summary. Use when planning a milestone, filing an issue, or starting, building, reviewing or closing a step.
---

# Running a step

The coordinator (the main session) owns a step from design to merge; investigators, builders and reviewers are fresh agents that follow their own agent files. The step's issue holds its state, so a new session resumes from the parent issue and the board.

## The phases

Test list (with a Design and its review when needed), shape (when processes change), one builder, hand-back check, one result review, fix round if needed, green, merge, closing summary.
- No builder starts until the approved list is posted as one issue comment headed "Test list"; `scripts/workflow/test_list_check.py --existing BASE N` exits 2 when none is.
- Ask Jim every decision the step needs in one batch while the list is drafted, never after the build.
- Merge with `scripts/workflow/merge_when_green.sh P`, one at a time (it sets the card of each issue the pull request closes to Done); the merge line carries `scripts/workflow/step_measure.py N`.

## Design and test list

- One fresh investigator per step maps the code it touches (file, line, signature, callers) and drafts the list from the map. Planning a milestone is a run of its own.
- One case per decision the step adds, at the lowest layer that makes it; a decision that fits a table test is a row there, marked "row".
- A whole-server test only for a new message, a new order across processes, or a client flow none walks yet. Each listed test names its layer; one above the pure rule says why the rule cannot make that decision, else it is a row of the rule's table. A whole-server test raises the ceiling of `whole_server_rule`.
- A Design, with one review before any code (`scripts/workflow/codex_review.sh ask`, else a `reviewer`), only for a step that adds or changes a process or plans over about 150 lines.
- For a change the client sees, trace the client's code from the step's messages to the visible goal; each check on that path is a test.
- Weigh at least two options; reject one only on a measured cost or a client fact. Take the one that removes the cause for every case the evidence shows, not the one that ends the case at hand.
- Before approving, settle the review's open questions and trace in the code every input the changed process takes.
- Detail goes in "Design" and "Brief" artifacts on the issue (`gh issue artifact list N`); reviews and hand-backs are comments.
- Steps that share no function run at once; parts that share one are one build. At most two builders and two test runs at once.
- A step that builds on an unmerged step stacks on its branch (`gh stack link`, then `gh stack merge`); the base branch merges main at each builder session's start, since GitHub runs no CI on a conflicting pull request.

## The shape

A step that changes processes, supervision or what one process asks another gets a shape commit before the build: types, signatures, supervision, each message's sequence, and what happens when a deadline passes or a process dies. Codex reviews it (`scripts/workflow/codex_review.sh`), else a `reviewer`.

## The brief

- One fresh `implementer` per step, local, in its own worktree, never `isolation: remote`. Split a build over about 2 hours or 60 files first (#1483 3c: 128 files ran a builder out of context).
- The coordinator opens the draft pull request with the branch, before the builder starts.
- The brief is a "Brief" artifact; the prompt is one line naming the issue and artifact. It points to the Design and list, and names the simplest mechanism and each test's layer, never a line budget.
- Write it under the headings in [brief.md](brief.md); read that file when the brief starts.
- A brief asks for no more local runs than the implementer file; CI is the broad run (every importing module cost #1483 3c about 3 hours).
- A scope change edits the "Test list" comment in place and the brief; once the builder starts, changes go as a message.

## Reviews

- Run `scripts/workflow/test_list_check.py N BASE HEAD` first; a missing test goes to the fix round without a reviewer.
- Builders and reviewers run only the test files they touch and `./check fast`; CI runs the rest.
- A hand-back without each listed test's first failure lines, each touched file's last pass line, or a cause for a test fix goes back to the builder.
- One result review per build, on the pushed commit, started once CI is green on it: by Codex (`scripts/workflow/codex_review.sh code`, with the test list and design text in its prompt) for a diff under about 300 changed lines, since Codex is not billed to Claude (Jim, 2026-12-01); by a `reviewer` for a larger or riskier one; a CI failure goes to the builder with the review's findings. Codex runs design and shape reviews with the list and design text in its prompt; the coordinator posts its output.
- The coordinator reads every diff against the skills the step used.

## The fix round

- Check each finding against the code, then fix what holds in one round.
- A few-line fix the coordinator makes, tests and pushes; a larger round goes to a fresh implementer naming the findings comment, never the first builder.
- A bug the step caused is fixed before it merges, as is a test that hangs, depends on timing or lets a player-visible bug through. Other test and no-behaviour findings go on the next step in the area.
- A top finding caused by the last fix counts as a second failure with one cause.

## Failures, gaps and questions

- Done is CI green with no rerun (`scripts/workflow/pr_wait.sh P`, in the background).
- A failure met in a step is fixed before it merges: in the step if it caused it, else in its own pull request merged first.
- A red main stops merging. A failure in a test the pull request did not touch is main's: never rerun or merge around it; name its cause, fix it first, then every open pull request merges main.
- Unhandled is missing, not a bug; build it only when the step's goal fails without it. A wrong, crashed or silently wrong result is a bug. Where the evidence cannot settle it, ask Jim (Waiting on Jim).
- A live report on a built system is a bug and the next step; one on unbuilt work is a dated line on the issue that builds it. A milestone does not end with a bug open.
- When live reports keep extending a nearly done milestone, propose a scope cut to Jim as one question.
- A gap has a dated line on the open issue that closes it; closing an issue as not planned names where its open items go.
- A bug fix covers every type, row or path the same rule applies to.
- A suspected bug found by reading goes to a builder for its failing test at once.
- Before a fix, a question to Jim or a new issue, search the closed issues for the same cause or topic.
- Two failures with one cause, or three in one module in a milestone, stop the patching: the next step finds the root cause and says whether a fix, a check or a redesign removes it.

## The live sitting

When the client sees or sends something new, a goal's steps share one sitting after the last merges (the `playing-live` skill), on a Veteran character except for the tutorial; the goal stays open until it passes.

## Tracking

- A milestone has a parent issue with a measured end condition; its sub-issues are the steps, ordered by blocked-by links (`scripts/workflow/card.sh block`). File every issue with `scripts/workflow/card.sh file`; a hook refuses a bare `gh issue create` here.
- Next step: biggest impact first, by `gleam run -m tools/coverage` and `tools/unhandled_ranking`; a step handles a type for every row that uses it. The tutorial goal is last.
- A new issue states its proof (a failing test, a measurement, a client fact or Jim's ask), else it is a line on the parent.
- After each merge, post "Where it stands" from `scripts/workflow/where_it_stands.py PARENT`, and run it with `--body`.
- At a milestone's close, post the coverage measure and the cost per type (`scripts/workflow/step_measure.py --milestone`); a cost that did not fall goes to Jim.
- When a rule is broken twice in a row, or a rule or check catches nothing in ten steps, the coordinator tells Jim, with the counts, and proposes a check or a removal instead of more text.

## The closing summary

One comment of three lines: time and cost against comparable steps, fix rounds, and the whole-server ceiling before and after; what the reviews caught, and any bug after the merge; each workaround or gap with its issue, and for a bug fix the check that now stops it.
