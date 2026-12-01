"""No tracked file names a script by the folder it used to live in.

Every shell and Python tool lives under scripts/{setup,workflow,data}, and every Erlang helper and fake
shell tool of the tests under test/support; a path such as `setup_check/`, `dev/with_env` or
`test/fixed_seed_ffi.erl` in a tracked file points at nothing.

Run: python3.13 -I -m unittest discover -s scripts/setup -p 'test_no_old_script_path_remains.py'
"""

import re
import subprocess
import unittest
from pathlib import Path

REPOSITORY = Path(__file__).resolve().parent.parent.parent

# The scripts that moved out of dev/ (what stayed there is Gleam sources).
MOVED_FROM_DEV = (
    "apply_migrations", "card", "ci_gate", "client_data", "codex_review", "hooks",
    "live_watch", "merge_lock", "merge_when_green", "migration_base", "play_service",
    "pr_wait", "repeat_tests", "rule_fire", "session_state", "similar_functions",
    "step_measure", "terrain_extract", "test_list_check", "where_it_stands", "with_env",
)

# The support files that moved from the top of test/ to test/support/.
MOVED_FROM_TEST = (
    "application_support_ffi.erl", "connection_actor_support_ffi.erl", "content_support_ffi.erl",
    "dashboard_state_report.sh", "dashboard_support_ffi.erl", "database_support_ffi.erl",
    "driven_time_ffi.erl", "driven_time_test_ffi.erl", "failing_transport_ffi.erl",
    "fixed_seed_ffi.erl", "frame_peer_ffi.erl", "fresh_node_ffi.erl", "listener_socket_ffi.erl",
    "literal_area_ffi.erl", "login_clock_ffi.erl", "mailbox_support_ffi.erl",
    "module_preload_ffi.erl", "owned_key_ffi.erl", "owned_test_ffi.erl", "planted_table_ffi.erl",
    "play_service_fake_look.sh", "play_service_fake_tool.sh", "play_service_support_ffi.erl",
    "rc4_oracle_ffi.erl", "relay_ffi.erl", "repository_ffi.erl", "server_tree_ffi.erl",
    "service_ask_support_ffi.erl", "serving_node_ffi.erl", "sitting_bot_signal_ffi.erl",
    "spawn_watch_ffi.erl", "supervisor_children_ffi.erl", "supervisor_flags_ffi.erl",
    "table_cache_ffi.erl", "table_rows_test_ffi.erl", "test_progress_ffi.erl",
    "unit_driver_ffi.erl",
)

OLD_PATH = re.compile(
    r"(?<![\w./-])(setup_check/|dev/(?:" + "|".join(MOVED_FROM_DEV) + r")(?!\w)"
    r"|test/(?:" + "|".join(re.escape(name) for name in MOVED_FROM_TEST) + r")(?![\w.]))"
)


def old_paths(name: str, text: str) -> list[str]:
    """Each place in `text` that names an old script path, as `name:line: path`."""
    return [
        f"{name}:{number}: {match.group(1)}"
        for number, line in enumerate(text.splitlines(), 1)
        for match in OLD_PATH.finditer(line)
    ]


# A migration's bytes are recorded by hash and never edited, so its comment keeps the path it was written with.
MIGRATIONS = "priv/migrations/"


def tracked_files() -> list[str]:
    listing = subprocess.run(
        ["git", "ls-files", "-z"], cwd=REPOSITORY, check=True, capture_output=True
    ).stdout
    return [name for name in listing.decode().split("\0") if name and not name.startswith(MIGRATIONS)]


class NoOldScriptPathRemains(unittest.TestCase):
    def test_no_old_script_path_remains(self):
        found = []
        for name in tracked_files():
            path = REPOSITORY / name
            if path == Path(__file__).resolve() or not path.is_file():
                continue
            try:
                text = path.read_text(encoding="utf-8")
            except UnicodeDecodeError:
                continue
            found += old_paths(name, text)
        self.assertEqual([], found, "paths of scripts that moved")

    def test_the_search_finds_a_planted_old_path(self):
        planted = "run dev/" + "with_env gleam test\n. setup_check" + "/environment.sh\n"
        planted += "read test/" + "driven_time_ffi.erl and test/" + "play_service_fake_tool.sh\n"
        self.assertEqual(4, len(old_paths("planted", planted)))
        kept = "scripts/workflow/with_env\nbuild/dev/erlang\ntest/support/driven_time_ffi.erl\ntest/planted_ffi.erl\n"
        self.assertEqual([], old_paths("kept", kept))


if __name__ == "__main__":
    unittest.main()
