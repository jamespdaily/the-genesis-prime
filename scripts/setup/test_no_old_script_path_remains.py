"""No tracked file names a script by the folder it used to live in.

Every shell and Python tool lives under scripts/{setup,workflow,data}, and every Erlang helper and fake
shell tool of the tests beside the one Gleam module that names it, or under test/support when several
levels use it; a path such as `setup_check/`, `dev/with_env`, `test/fixed_seed_ffi.erl` or a flat
`test/NAME.gleam` whose file lives in a folder of test/ points at nothing.

Run: python3.13 -I -m unittest discover -s scripts/setup -p 'test_no_old_script_path_remains.py'
"""

import re
import subprocess
import time
import unittest
from dataclasses import dataclass
from pathlib import Path, PurePosixPath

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

# The Gleam modules that moved out of dev/ and dev/genesis_prime/ into dev/{tools,bots,load}/.
MOVED_MODULES = (
    "add_account", "add_character", "coverage", "dashboard", "dev_database", "dev_exit",
    "dev_start", "fixture_rows", "generate_messages", "import_retail_record",
    "import_world_data", "jabbithole_page", "language_file", "load_deadline", "load_fight",
    "load_join", "load_judged", "load_move_delay", "load_moves", "load_player",
    "load_queue", "load_respawn", "load_round", "load_run", "load_sample", "load_sight",
    "load_step", "load_wait", "load_wait_lock", "load_walk", "mark_rename",
    "message_generator", "message_schema", "named_fields", "recorded_message",
    "recording_dump", "retail_creature_spell", "sitting_bot", "table_folder",
    "table_generator", "table_rows", "terrain_walk", "tooltip_token", "unhandled_ranking",
    "wire_replay",
)

MOVED_ROOT_MODULES = (
    "bot_frames", "fight_bot", "frame_reader", "game_client", "item_bot", "log_capture",
    "login_client", "open_wait", "quest_bot", "scripted_client", "socket_read",
    "tutorial_bot",
)

# The folders and loose modules of `genesis_prime/` that the move into level folders emptied. A name
# such as `connection/` or `unit/` is also a level's folder now, so only the build can tell its old
# use; these name nothing else.
EMPTIED_FOLDERS = (
    "game", "world_map", "login", "content", "wire_recording", "step", "store", "service",
    "account_session", "application", "client_archive", "client_connection", "digest",
    "game_settings", "gap", "group_registry", "hand_off", "migration", "random", "readiness",
    "seed", "server", "sitting", "terrain", "message", "table",
)

OLD_MODULE_PREFIX = re.compile(
    r"(?<![\w@])genesis_prime(?:/|@)(?:" + "|".join(EMPTIED_FOLDERS) + r")(?!\w)"
)

# The three names recordings are made under (header `rule`, and the file name with dots): fixed,
# so a module's move never renames a recording (`rule_name` of the three listeners).
RECORDING_NAMES = re.compile(
    r"(?<![\w@])genesis_prime(?:/|\.|@)(?:game(?:/|\.|@)connection|login(?:/|\.|@)(?:sts|auth)_connection)(?!\w)"
)


def old_module_prefixes(line: str) -> list[str]:
    """Each old module prefix in `line`, but for the names a recording is made under."""
    return [match.group(0) for match in OLD_MODULE_PREFIX.finditer(RECORDING_NAMES.sub("", line))]


OLD_PATH = re.compile(
    r"(?<![\w./-])(setup_check/|dev/(?:" + "|".join(MOVED_FROM_DEV) + r")(?!\w)"
    r"|test/(?:" + "|".join(re.escape(name) for name in MOVED_FROM_TEST) + r")(?![\w.]))"
    r"|(?<![\w@])(genesis_prime/(?:" + "|".join(MOVED_MODULES) + r")(?!\w))"
    r"|(?<![\w@])(dev/genesis_prime(?!\w))"
    r"|(?<![\w@/])((?:import|-m) (?:" + "|".join(MOVED_ROOT_MODULES) + r")(?!\w))"
    r"|(?<![\w./-])(dev/(?:" + "|".join(MOVED_ROOT_MODULES) + r")(?=\.gleam|\.erl|_ffi))"
)


def old_paths(name: str, text: str) -> list[str]:
    """Each place in `text` that names an old script path, as `name:line: path`."""
    return [
        f"{name}:{number}: {match.group(0)}"
        for number, line in enumerate(text.splitlines(), 1)
        for match in OLD_PATH.finditer(line)
    ]


# A migration's bytes are recorded by hash and never edited, so its comment keeps the path it was written with.
MIGRATIONS = "priv/migrations/"


TEST_FILE_SUFFIXES = (".gleam", ".erl", ".sh")

# `test/NAME.ext` with nothing before `test/` that makes it another path (`build/test/`, `my_test/`).
FLAT_TEST_PATH = re.compile(r"(?<![\w./-])test/(\w+(?:\.gleam|\.erl|\.sh))(?![\w/])")


# `test/DIR/NAME.erl` or `.sh` (a Gleam module's path is named by the planted paths of the code
# rules' own tests, which the code-rule tests check), and a flat `test/NAME` with no extension.
SUBFOLDER_TEST_PATH = re.compile(r"(?<![\w./-])test/(?:\w+/)+\w+\.(?:erl|sh)(?![\w/])")
EXTENSIONLESS_TEST_PATH = re.compile(r"(?<![\w./-])test/(\w+)(?![\w/]|\.\w)")


def deeper_test_names(tracked: list[str]) -> set[str]:
    """The names of the Gleam, Erlang and shell files that live below a folder of test/ and have no
    file of that name at the top of test/."""
    below = {
        name.rsplit("/", 1)[1]
        for name in tracked
        if name.startswith("test/") and name.count("/") > 1 and name.endswith(TEST_FILE_SUFFIXES)
    }
    return {name for name in below if f"test/{name}" not in tracked}


def flat_test_paths(name: str, text: str, deeper: set[str]) -> list[str]:
    """Each place in `text` that names `test/NAME` flat, as `name:line: path`, where a file of that
    name lives deeper (`deeper`)."""
    return [
        f"{name}:{number}: {match.group(0)}"
        for number, line in enumerate(text.splitlines(), 1)
        for match in FLAT_TEST_PATH.finditer(line)
        if match.group(1) in deeper
    ]


@dataclass(frozen=True)
class PathIndex:
    """What moved_test_paths compares a path with, built once for the tracked tree: `known` the tracked
    paths, `names` the file names below a folder of test/, `stems` their stems (`NAME` and `NAME_test`)
    and `folders` every folder of a tracked path."""

    known: frozenset[str]
    names: frozenset[str]
    stems: frozenset[str]
    folders: frozenset[str]


def path_index(tracked: list[str]) -> PathIndex:
    below = [path for path in tracked if path.startswith("test/") and path.count("/") > 1]
    names = {path.rsplit("/", 1)[1] for path in below}
    return PathIndex(
        known=frozenset(tracked),
        names=frozenset(names),
        stems=frozenset(stem for name in names for stem in (name.split(".", 1)[0], name.split(".", 1)[0].removesuffix("_test"))),
        folders=frozenset(
            folder
            for path in tracked
            for folder in (path.rsplit("/", 1)[0],) + tuple(str(parent) for parent in PurePosixPath(path).parents)
        ),
    )


def moved_test_paths(name: str, text: str, index: PathIndex) -> list[str]:
    """Each place in `text` that names a test path whose file moved, as `name:line: path`: a path to a
    file of a folder of test/ that is no tracked file while a file of that name is tracked elsewhere
    below test/, or a flat `test/NAME` with no extension (a file or folder of that name is no
    tracked path) whose stem (`NAME` or `NAME_test`) a file below a folder of test/ has."""
    known, names, stems, folders = index.known, index.names, index.stems, index.folders
    found = []
    for number, line in enumerate(text.splitlines(), 1):
        for match in SUBFOLDER_TEST_PATH.finditer(line):
            moved = match.group(0)
            if moved not in known and moved.rsplit("/", 1)[1] in names:
                found.append(f"{name}:{number}: {moved}")
        for match in EXTENSIONLESS_TEST_PATH.finditer(line):
            flat = match.group(0)
            if flat not in known and flat not in folders and match.group(1) in stems:
                found.append(f"{name}:{number}: {flat}")
    return found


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

    def test_no_flat_test_path_remains(self):
        tracked = tracked_files()
        deeper = deeper_test_names(tracked)
        found = []
        for name in tracked:
            path = REPOSITORY / name
            if path == Path(__file__).resolve() or not path.is_file():
                continue
            try:
                text = path.read_text(encoding="utf-8")
            except UnicodeDecodeError:
                continue
            found += flat_test_paths(name, text, deeper)
        self.assertEqual([], found, "test files named flat that live in a folder of test/")

    def test_the_search_finds_a_planted_flat_test_path(self):
        deeper = deeper_test_names(
            ["test/unit/cast_test.gleam", "test/support/cast_ffi.erl", "test/platform/step/planted_shell/tool.sh"]
        )
        self.assertEqual({"cast_test.gleam", "cast_ffi.erl", "tool.sh"}, deeper)
        planted = "read test/" + "cast_test.gleam and test/" + "cast_ffi.erl\nsh test/" + "tool.sh\n"
        self.assertEqual(3, len(flat_test_paths("planted", planted, deeper)))
        kept = "test/unit/cast_test.gleam\ntest/genesis_prime_test.gleam\nbuild/test/cast_test.gleam\n"
        self.assertEqual([], flat_test_paths("kept", kept, deeper))

    def test_test_path_without_extension_is_found_stale_test(self):
        tracked = ["test/unit/spell_tables_test.gleam", "test/support/mailbox_support_ffi.erl", "test/unit/cast.gleam"]
        planted = "read `test/" + "spell_tables` and test/" + "cast.\ntest/support/mailbox_support_ffi.erl\ntest/unit\n"
        found = moved_test_paths("planted", planted, path_index(tracked))
        self.assertEqual(["planted:1: test/spell_tables", "planted:1: test/cast"], found)

    def test_a_whole_tree_is_searched_in_seconds_test(self):
        # The sets the search compares with are built once for the tree, not once per file: 400 files of a
        # tree of 3,500 paths took 9.6 s when each file rebuilt them (the tracked tree, 3,461 files, 84 s).
        tracked = [f"test/area{n % 40}/part{n}_test.gleam" for n in range(1700)]
        tracked += [f"src/area{n % 40}/module{n}.gleam" for n in range(1800)]
        index = path_index(tracked)
        started = time.monotonic()
        for number in range(400):
            moved_test_paths(f"file{number}", "", index)
        took = time.monotonic() - started
        self.assertLess(took, 3, f"400 files of a tree of {len(tracked)} paths took {took:.1f} s")

    def test_the_exact_extensionless_module_name_of_a_moved_file_is_found_stale_test(self):
        tracked = ["test/unit/cast_test.gleam"]
        planted = "read test/" + "cast_test and test/" + "cast\n"
        self.assertEqual(["planted:1: test/cast_test", "planted:1: test/cast"], moved_test_paths("planted", planted, path_index(tracked)))

    def test_a_folder_holding_only_subfolders_is_a_tracked_path_test(self):
        tracked = ["test/unit/cast/cast_test.gleam", "test/other/unit_test.gleam"]
        self.assertEqual([], moved_test_paths("kept", "see test/unit and test/other\n", path_index(tracked)))

    def test_a_test_path_to_a_moved_file_in_a_subfolder_is_found_stale_test(self):
        tracked = ["test/scripts/workflow/play_service/play_service_fake_tool.sh", "test/support/driven_time_ffi.erl"]
        planted = "sh test/" + "support/play_service_fake_tool.sh\n"
        self.assertEqual(
            ["planted:1: test/support/play_service_fake_tool.sh"], moved_test_paths("planted", planted, path_index(tracked))
        )
        kept = "sh test/scripts/workflow/play_service/play_service_fake_tool.sh\ntest/support/driven_time_ffi.erl\n"
        self.assertEqual([], moved_test_paths("kept", kept, path_index(tracked)))

    def test_no_flat_or_stale_subfolder_test_path_remains_test(self):
        tracked = tracked_files()
        index = path_index(tracked)
        found = []
        for name in tracked:
            path = REPOSITORY / name
            if path == Path(__file__).resolve() or not path.is_file():
                continue
            try:
                text = path.read_text(encoding="utf-8")
            except UnicodeDecodeError:
                continue
            found += moved_test_paths(name, text, index)
        self.assertEqual([], found, "test paths whose file moved")

    def test_the_search_finds_a_planted_old_module_name(self):
        planted = (
            "gleam run -m genesis_prime/" + "coverage\nimport genesis_prime/" + "load_run\n"
            "dev/genesis_" + "prime/dashboard.gleam\nimport game_" + "client\ndev/open_" + "wait.gleam\n"
        )
        self.assertEqual(5, len(old_paths("planted", planted)))
        kept = "gleam run -m tools/coverage\nimport genesis_prime/platform/socket/frame\nimport bots/game_client\n"
        self.assertEqual([], old_paths("kept", kept))

    def test_no_moved_module_prefix_remains(self):
        found = []
        for name in tracked_files():
            path = REPOSITORY / name
            if path == Path(__file__).resolve() or not path.is_file():
                continue
            try:
                text = path.read_text(encoding="utf-8")
            except UnicodeDecodeError:
                continue
            found += [
                f"{name}:{number}: {prefix}"
                for number, line in enumerate(text.splitlines(), 1)
                for prefix in old_module_prefixes(line)
            ]
        self.assertEqual([], found, "module prefixes that moved into level folders")

    def test_the_search_finds_a_planted_old_module_prefix(self):
        planted = (
            "import genesis_prime/" + "game/chat\nsrc/genesis_prime/" + "world_map/terrain.gleam\n"
            "genesis_prime@" + "login@srp\nimport genesis_prime/" + "gap\n"
        )
        found = [prefix for line in planted.splitlines() for prefix in old_module_prefixes(line)]
        self.assertEqual(4, len(found))
        kept = (
            "import genesis_prime/root/content/content\nimport genesis_prime/data/gap\ngenesis_prime@@main\n"
            "rule: genesis_prime/game/connection\ngenesis_prime.login.sts_connection-3.jsonl\n"
            "genesis_prime/login/auth_connection\n"
        )
        self.assertEqual([], [prefix for line in kept.splitlines() for prefix in old_module_prefixes(line)])
        self.assertEqual(1, len(old_module_prefixes("genesis_prime/" + "login/srp")))


if __name__ == "__main__":
    unittest.main()
