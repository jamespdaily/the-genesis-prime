#!/usr/bin/env bash
# Records one fire of a rule: `scripts/workflow/rule_fire.sh RULE KIND [DIRECTORY]`, KIND `warn` or `fail`.
# The line is `UTC-time RULE KIND COMMIT`, COMMIT the `git rev-parse HEAD` of DIRECTORY (default:
# here), so the audit of the rules can count what each one caught before a push.
#
# Where it goes: the file GENESIS_RULE_FIRE_LOG names, else, in CI (GITHUB_ACTIONS set), the
# run's log as a line `rule fire: LINE`, else ~/.genesis-prime/rule_fires.log. Never a file of
# the repository. Called by the code rules' report (test/code_rule/rule_report.gleam), by the
# check script's parts that fail or warn on a rule, and by the hook that refuses a hand-back
# with a process left running. Always exits 0: a log that cannot be written must not fail a check,
# but it prints `check WARNING: rule fire log not written: PATH` on stderr.
rule=${1:?rule name} kind=${2:?warn or fail}
case "$kind" in warn | fail) ;; *) echo "rule_fire.sh: the kind is warn or fail, not $kind" >&2; exit 2 ;; esac
commit=$(git -C "${3:-.}" rev-parse HEAD 2>/dev/null || echo unknown)
line="$(date -u +%Y-%m-%dT%H:%M:%SZ) $rule $kind $commit"
if [ -n "${GENESIS_RULE_FIRE_LOG:-}" ]; then
  log=$GENESIS_RULE_FIRE_LOG
elif [ -n "${GITHUB_ACTIONS:-}" ]; then
  echo "rule fire: $line"
  exit 0
else
  log=${GENESIS_HOME:-$HOME/.genesis-prime}/rule_fires.log
fi
if ! { mkdir -p "$(dirname "$log")" && echo "$line" >>"$log"; } 2>/dev/null; then
  echo "check WARNING: rule fire log not written: $log" >&2
fi
exit 0
