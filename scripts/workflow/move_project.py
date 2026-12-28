"""A scratch project for test_move_functions.py and test_prove_move.py: a small rule file of the
character, two importers and a git repository, in a temp folder."""

import subprocess
from pathlib import Path

CHARACTER = "src/genesis_prime/character/"
RULE = CHARACTER + "character_rule.gleam"
OUT = CHARACTER + "character_out.gleam"
GREET = CHARACTER + "greet/greet_step.gleam"
ROWS = "scripts/workflow/move_functions.tsv"
HEADER = "module\tkind\tname\tlines\n"
QUALIFIED = "test/character/qualified_test.gleam"
UNQUALIFIED = "test/character/unqualified_test.gleam"

SOURCE = """//// The character's rules.

import genesis_prime/character/character.{type State}
import genesis_prime/character/mail
import gleam/int
import gleam/list

// ---- the types ----

/// What a step asks.
pub type Out {
  Send(text: String)
}

const greeting = "hello  there"

/// Routes.
pub fn step(state: State, total: Int) -> List(Out) {
  case total > 0 {
    True -> greet(state, total)
    False -> []
  }
}

fn tally(greet: Int) -> Int {
  let step = greet + 1
  case step {
    greeting -> greeting
  }
}

/// Greets.
fn greet(state: State, total: Int) -> List(Out) {
  // Twice when asked.
  let shout = greeting <> int.to_string(tally(total) * 3)
  list.map([shout, mail.subject(state)], Send)
}
"""

ROW_LINES = {
    "Out": "character_out\ttype\tOut\t4",
    "greeting": "greet/greet_step\tconst\tgreeting\t1",
    "step": "character_rule\tfn\tstep\t6",
    "tally": "greet/greet_step\tfn\ttally\t6",
    "greet": "greet/greet_step\tfn\tgreet\t6",
}

QUALIFIED_SOURCE = """import genesis_prime/character/character_rule

pub fn a_line_is_read_test() {
  let out: character_rule.Out = character_rule.Send("x")
  case out {
    character_rule.Send(text) -> text
  }
}
"""

UNQUALIFIED_SOURCE = """import genesis_prime/character/character_rule.{type Out, Send}

pub fn a_step_answers_test() {
  let out: Out = Send("x")
  character_rule.step(out, 1)
}
"""


def rows(names=tuple(ROW_LINES), more=()):
    return HEADER + "\n".join([ROW_LINES[n] for n in names] + list(more)) + "\n"


def write(root, files):
    for path, text in files.items():
        target = Path(root) / path
        target.parent.mkdir(parents=True, exist_ok=True)
        target.write_text(text)


def snapshot(root):
    return {
        str(path.relative_to(root)): path.read_text()
        for path in sorted(Path(root).rglob("*"))
        if path.is_file() and ".git" not in path.relative_to(root).parts
    }


def git(root, *args, check=True):
    env = {
        "PATH": "/usr/bin:/bin:/usr/local/bin:/opt/homebrew/bin",
        "GIT_CONFIG_GLOBAL": "/dev/null",
        "GIT_CONFIG_NOSYSTEM": "1",
        "GIT_AUTHOR_NAME": "proof",
        "GIT_AUTHOR_EMAIL": "proof@example.invalid",
        "GIT_COMMITTER_NAME": "proof",
        "GIT_COMMITTER_EMAIL": "proof@example.invalid",
    }
    done = subprocess.run(
        ["git", "-c", "gc.auto=0", "-c", "maintenance.auto=false", *args],
        cwd=root,
        env=env,
        capture_output=True,
        text=True,
    )
    if check and done.returncode:
        raise AssertionError(f"git {' '.join(args)}: {done.stdout}{done.stderr}")
    return done


def commit(root, message):
    git(root, "add", "--all")
    git(root, "commit", "-qm", message)
    return git(root, "rev-parse", "HEAD").stdout.strip()


def project(root):
    """The project as main holds it before the move, committed; returns the commit."""
    write(
        root,
        {
            RULE: SOURCE,
            ROWS: rows(),
            QUALIFIED: QUALIFIED_SOURCE,
            UNQUALIFIED: UNQUALIFIED_SOURCE,
        },
    )
    git(root, "init", "-q", "-b", "main")
    return commit(root, "base")
