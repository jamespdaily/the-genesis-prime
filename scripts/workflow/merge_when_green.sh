#!/usr/bin/env bash
# Merges the listed pull requests strictly in the order given, each only after CI passed on
# its branch combined with the current main.
#
#   scripts/workflow/merge_when_green.sh P1 [P2 ...]
#
# GitHub's merge queue is offered only to organization-owned repositories, so this script
# is the queue: one pull request at a time, the next only when the one before has merged. Each
# merge makes the next one's CI stale, so the next merges main in and waits for CI again.
# One pull request behaves as a list of one.
#
# It works in one merge worktree, $HOME/.genesis-prime/merge-worktree (or
# MERGE_WHEN_GREEN_WORKTREE): made on first use, reused by every later run, and reset to
# origin/<the pull request's branch> at the start of each run, so it never holds uncommitted
# work (untracked files are removed; ignored ones stay) and its build/ stays warm. A fresh
# worktree builds cold, and ./check fast (its fast budget, which includes the gap tests) is
# stopped as hung at 3 times that.
# One run at a time uses it: scripts/workflow/merge_lock.py holds an flock on the file beside it for the
# run's whole life (the operating system frees it when the run dies, SIGKILL included), and a
# second run waits for it (a line on stderr naming the holder's pid), up to
# MERGE_WHEN_GREEN_LOCK_SECONDS (default 3600), then stops naming the holder. Before it waits,
# every listed pull request is read, so a closed or mistyped number fails at once. Each gh and git
# call is stopped after MERGE_WHEN_GREEN_CALL_SECONDS (default 300). A run changes no branch, file or worktree of the caller's, except that the fetch updates
# # origin/main and origin/<branch> in the caller's repository and the merge worktree is
# registered in its .git. Then, until it merges or stops:
#
# For each pull request in turn:
#
#   0. The pull request is read; once origin/<branch> is its head, a draft is marked ready
#      (`gh pr ready P`), so a run that stops before that leaves a draft as it was.
#   1. origin/main is fetched. A branch that holds origin/main has had CI on exactly that
#      combination (CI tests the head merged with main), so nothing is merged in. So has a branch
#      stacked on the one main just merged: merging main into it changes no file. Otherwise
#      origin/main is merged into the worktree's copy of the branch, `./check fast` runs
#      there (so the merge commit builds before it is pushed), and the merge is pushed to the branch.
#   2. scripts/workflow/pr_wait.sh P waits for the head's checks: it waits while none exists or one is
#      pending, and gives no verdict on an empty set.
#   3. origin/main is fetched again. If the branch holds it, `gh pr merge P --merge
#      --match-head-commit <head>` merges the pull request; if main moved while CI ran,
#      back to 1, at most 3 merges of main in one run.
#
#   4. Each issue the pull request closes (`gh pr view P --json closingIssuesReferences`) gets
#      `scripts/workflow/card.sh status N Done`. A card that cannot be moved stops the run with
#      the issue and card.sh's error; the merge stays, nothing is undone or retried.
#
# It stops at the first pull request that fails, with a line on stderr that names the pull
# request and the failing job or cause, and the pull requests after it are left unmerged (the
# line lists them), and exit 1, in one of two states.
#
# Nothing of this run is pushed (the branch is as it was) when:
#   - the pull request is not open on main, is listed twice, or origin/<branch> is not its head;
#   - the merge of origin/main conflicts (the files are named; the merge is aborted);
#   - `./check fast` fails after the merge of main;
#   - the push is refused (the branch moved);
#   - the worktree path holds another repository's worktree, or a git call fails before the push.
#
# The merge of origin/main is already pushed, and stays on the branch, when, after a push:
#   - a check fails (the failing jobs are named) or none appears, so a failure of CI on the
#     merge leaves the pull request's branch ahead of the caller's local copy;
#   - a GitHub call fails, `gh pr merge` is refused, or main moved 3 times in a row.
# After such a stop the caller pulls the branch before working on it. A stop at the first
# wait, with nothing merged in, has pushed nothing.
#
# The merge itself is pinned to the head that CI passed on; main is not pinned, so a push to
# main between the last fetch and `gh pr merge` can still land first.
#
# MERGE_WHEN_GREEN_POLL_SECONDS (default 5): the pause between asks while GitHub catches up
# with a push.
set -euo pipefail

number=
rest=
is_draft=

die() {
  echo "merge_when_green: ${number:+pull request $number: }$*${rest:+; not merged: $rest}" >&2
  exit 1
}

(($# >= 1)) || { echo "usage: scripts/workflow/merge_when_green.sh P1 [P2 ...]" >&2; exit 2; }
for argument; do
  [[ $argument =~ ^[0-9]+$ ]] || { echo "usage: scripts/workflow/merge_when_green.sh P1 [P2 ...]" >&2; exit 2; }
done
here=$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)
repository=$(cd "$here/../.." && pwd)
poll_seconds=${MERGE_WHEN_GREEN_POLL_SECONDS:-5}
work=${MERGE_WHEN_GREEN_WORKTREE:-$HOME/.genesis-prime/merge-worktree}
lock="$work.lock"
lock_seconds=${MERGE_WHEN_GREEN_LOCK_SECONDS:-3600}
call_seconds=${MERGE_WHEN_GREEN_CALL_SECONDS:-300}
max_merges=3
errors=

# bounded: runs a command, stopping it after call_seconds so a hung gh or git cannot hold the lock.
bounded() {
  local pid watcher status=0
  "$@" &
  pid=$!
  {
    # The sleep closes fd 3 and writes nowhere: if this subshell is killed before its trap is set
    # (a call that ends at once), the sleep outlives it, and any pipe it held would keep a
    # `$(gh ...)` of ours reading, with the lock held, until it ended.
    sleep "$call_seconds" >/dev/null 2>&1 3>&- &
    trap 'kill $!; exit 0' TERM
    wait $!
    echo "merge_when_green: stopped after $call_seconds s: $*" >&3
    kill "$pid"
  } 3>&2 2>/dev/null &
  watcher=$!
  wait "$pid" || status=$?
  kill "$watcher" 2>/dev/null || true
  wait "$watcher" 2>/dev/null || true
  return "$status"
}
gh() { bounded command gh "$@"; }
git() { bounded command git "$@"; }

# read_pull_request: reads the pull request in $number into branch, head and is_draft.
read_pull_request() {
  local view state base draft=
  view=$(gh pr view "$number" --json state,baseRefName,headRefName,headRefOid,isDraft \
    --jq '[.state, .baseRefName, .headRefName, .headRefOid, .isDraft] | join(" ")') \
    || die "gh pr view failed"
  read -r state base branch head draft <<<"$view"
  [[ $state == OPEN && $base == main ]] || die "it is $state on $base, not open on main"
  is_draft=$draft
}

# take_lock: runs this script again, holding the lock, after every listed pull request has been read.
take_lock() {
  local seen=" "
  for number; do
    [[ $seen != *" $number "* ]] || die "it is listed twice"
    seen+="$number "
    read_pull_request
  done
  mkdir -p "$(dirname "$work")"
  MERGE_WHEN_GREEN_LOCKED=1 exec python3.13 -I "$here/merge_lock.py" "$lock" "$lock_seconds" "$poll_seconds" \
    -- bash "${BASH_SOURCE[0]}" "$@"
}

cleanup() {
  pkill -P $$ 2>/dev/null || true
  rm -f ${errors:+"$errors"}
}

fetch() {
  git -C "$repository" fetch -q origin main "$branch" || die "fetch of origin main and $branch failed"
}

# holds_main: succeeds when HEAD holds origin/main, or lacks only merge commits of main that change
# no file of HEAD. The same files alone are not enough: main may have gained a change while CI
# tested it with HEAD, and taken it back since.
holds_main() {
  local status=0 merged
  git -C "$work" merge-base --is-ancestor origin/main HEAD || status=$?
  case $status in
    0) return 0 ;;
    1)
      [[ $(git -C "$work" rev-list --count --no-merges HEAD..origin/main) == 0 ]] || return 1
      merged=$(git -C "$work" merge-tree --write-tree origin/main HEAD) || return 1
      [[ $merged == "$(git -C "$work" rev-parse 'HEAD^{tree}')" ]]
      ;;
    *) die "git merge-base failed (exit $status)" ;;
  esac
}

# merge_main_in: merges origin/main into the worktree's branch, checks it, pushes it, and
# waits until GitHub shows the pushed commit as the pull request's head.
merge_main_in() {
  local conflicted pushed seen=
  if ! git -C "$work" merge --no-edit -m "Merge remote-tracking branch 'origin/main' into $branch" \
    origin/main >/dev/null; then
    conflicted=$(git -C "$work" diff --name-only --diff-filter=U | tr '\n' ' ')
    git -C "$work" merge --abort || true
    die "origin/main conflicts with $branch in: ${conflicted:-(no file named)}; nothing was pushed"
  fi
  (cd "$work" && ./check fast) \
    || die "./check fast failed on $branch merged with origin/main; nothing was pushed"
  git -C "$work" push -q origin "HEAD:refs/heads/$branch" \
    || die "push of $branch was refused; it moved since this run started"
  pushed=$(git -C "$work" rev-parse HEAD)
  for _ in $(seq 20); do
    seen=$(gh pr view "$number" --json headRefOid --jq .headRefOid) || die "gh pr view failed"
    [[ $seen == "$pushed" ]] && return 0
    sleep "$poll_seconds"
  done
  die "GitHub still shows head ${seen:0:9}, not the pushed ${pushed:0:9}"
}

# wait_for_ci: waits for the head's checks; stops unless they all passed.
wait_for_ci() {
  local status=0 failing
  errors=$(mktemp "${TMPDIR:-/tmp}/merge-when-green.XXXXXX")
  "$here/pr_wait.sh" "$number" 2>"$errors" || status=$?
  cat "$errors" >&2
  failing=$(sed -n 's/^pr_wait: failing jobs: //p' "$errors")
  rm -f "$errors"
  errors=
  case $status in
    0) ;;
    1) die "CI failed: ${failing:-no check passed}" ;;
    *) die "scripts/workflow/pr_wait.sh could not tell the state of the checks (exit $status)" ;;
  esac
}

# prepare_worktree: makes the merge worktree when it is absent, then resets it to
# origin/<branch>. An existing folder must be a worktree of this repository.
prepare_worktree() {
  local mine theirs=
  if [[ -e $work/.git ]]; then
    mine=$(git -C "$repository" rev-parse --path-format=absolute --git-common-dir) \
      || die "git rev-parse failed in $repository"
    theirs=$(git -C "$work" rev-parse --path-format=absolute --git-common-dir 2>/dev/null) || theirs=
    [[ $mine == "$theirs" ]] \
      || die "$work is not a worktree of $repository; remove it and rerun"
  else
    git -C "$repository" worktree prune
    git -C "$repository" worktree add --detach "$work" "origin/$branch" \
      || die "no worktree of origin/$branch at $work"
  fi
  git -C "$work" reset -q --hard "origin/$branch" || die "reset of $work to origin/$branch failed"
  git -C "$work" clean -fdq || die "clean of $work failed"
}

# close_cards: sets the card of each issue the merged pull request closes to Done; the merge
# stands when a card cannot be moved.
close_cards() {
  local closed issue error
  closed=$(gh pr view "$number" --json closingIssuesReferences --jq '.closingIssuesReferences[].number') \
    || die "merged, but gh pr view failed reading the issues it closes; set their cards with scripts/workflow/card.sh"
  for issue in $closed; do
    error=$("$here/card.sh" status "$issue" Done 2>&1) \
      || die "merged, but the card of #$issue was not moved to Done: $error"
  done
}

# merge_one: the steps 0 to 4 for the pull request in $number.
merge_one() {
  local up_to_date merges=0
  errors=
  read_pull_request
  fetch
  prepare_worktree
  [[ $(git -C "$work" rev-parse HEAD) == "$head" ]] \
    || die "origin/$branch is not its head; fetch again and rerun"
  if [[ $is_draft == true ]]; then
    gh pr ready "$number" || die "gh pr ready failed"
  fi

  if holds_main; then up_to_date=true; else up_to_date=false; fi
  while true; do
    if ! $up_to_date; then
      ((merges < max_merges)) \
        || die "origin/main moved again after $max_merges rounds of merge and CI; the merge of main is pushed to $branch, so pull it; rerun to go on"
      merges=$((merges + 1))
      merge_main_in
    fi
    wait_for_ci
    fetch
    holds_main && break
    up_to_date=false
  done

  head=$(git -C "$work" rev-parse HEAD)
  gh pr merge "$number" --merge --match-head-commit "$head" || die "gh pr merge failed"
  echo "merge_when_green: pull request $number merged at head ${head:0:9}"
  close_cards
}

[[ -n ${MERGE_WHEN_GREEN_LOCKED:-} ]] || take_lock "$@"
trap cleanup EXIT
while (($# > 0)); do
  number=$1
  shift
  rest="$*"
  merge_one
done
