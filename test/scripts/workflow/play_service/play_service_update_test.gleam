//// What a whole run of `update.sh` does with the scripts of the commit it
//// deploys (`scripts/workflow/play_service/update.sh`, run from `$state/bin` with
//// the fake `podman` and `gh` and a real bare repository as the remote, see
//// `play_service_update_support`): it installs the commit's own scripts, found
//// by the `update.sh` that sits beside a `lib.sh` in the commit's tree, only
//// after the commit's check passed and only when every script passes `bash -n`;
//// it then runs the commit's `update.sh` once, which holds the lock the first
//// run took. Expected values are the updater's header: a commit that moves the
//// scripts or the migration entrypoint still deploys (the run of 00d0f2d8
//// stopped on the scripts folder it had learned, which the commit had moved), and the
//// last good revision is put back when a new container does not come up.

import gleam/int
import gleam/list
import gleam/string
import scripts/workflow/play_service/play_service_support as support
import scripts/workflow/play_service/play_service_update_support as update
import simplifile
import tools/owned_test
import unitest

const scripts = "scripts/workflow/play_service"

pub fn a_commit_that_moves_the_play_service_scripts_and_the_migration_entrypoint_still_deploys_test() -> Nil {
  use <- owned_test.run(60_000)
  use <- unitest.tag("real_process")
  use scene <- support.with_scene
  update.prepare(scene:, installed_edits: [], server: update.ComesUp)
  let commit =
    update.push_commit(
      scene:,
      files: update.commit_files(folder: "tools/play", edits: [
        update.moved_entrypoint,
      ]),
    )
  let ran = update.run_update(scene)
  let story = update.story(scene, ran)
  assert ran.status == 0 as story
  assert update.called(
    scene:,
    text: "--entrypoint /migrate/moved/apply_migrations.sh genesis-play:"
      <> commit,
  )
    as { "the migration ran the commit's entrypoint: " <> story }
  assert update.called(scene:, text: "run -d --replace --name genesis-play")
    && string.contains(support.log_of(scene), commit <> " came up")
    as { "the container was replaced: " <> story }
}

pub fn the_scripts_folder_is_found_by_the_update_sh_beside_lib_sh_at_any_depth_test() -> Nil {
  use <- owned_test.run(60_000)
  use <- unitest.tag("real_process")
  let rows = [
    #("one folder deep", "play", []),
    #("two folders deep", "tools/play", []),
    #("four folders deep", "a/b/c/play", []),
    #("beside a lone update.sh elsewhere", "tools/play", [
      #("other/update.sh", "echo not the updater\n"),
    ]),
  ]
  list.each(rows, fn(row) {
    let #(name, folder, extra) = row
    use scene <- support.with_scene
    update.prepare(scene:, installed_edits: [], server: update.ComesUp)
    let commit =
      update.push_commit(
        scene:,
        files: list.append(
          update.commit_files(folder:, edits: [update.moved_entrypoint]),
          extra,
        ),
      )
    let ran = update.run_update(scene)
    let story = update.story(scene, ran)
    assert ran.status == 0 as { name <> ": " <> story }
    assert update.called(
      scene:,
      text: "--entrypoint /migrate/moved/apply_migrations.sh genesis-play:"
        <> commit,
    )
      as { name <> ": " <> story }
  })
}

pub fn a_commit_with_no_update_sh_beside_lib_sh_installs_nothing_and_leaves_the_server_test() -> Nil {
  use <- owned_test.run(60_000)
  use <- unitest.tag("real_process")
  let no_lib = fn(files: List(#(String, String))) {
    list.filter(files, fn(file) { !string.ends_with(file.0, "/lib.sh") })
  }
  let two_pairs = fn(files: List(#(String, String))) {
    list.append(files, update.commit_files(folder: "second/play", edits: []))
  }
  let rows = [
    #(
      "no lib.sh beside update.sh",
      no_lib,
      "no folder holds update.sh and lib.sh side by side",
    ),
    #(
      "two folders each hold both",
      two_pairs,
      "more than one folder holds update.sh and lib.sh side by side",
    ),
  ]
  list.each(rows, fn(row) {
    let #(name, shape, reason) = row
    use scene <- support.with_scene
    update.prepare(scene:, installed_edits: [], server: update.ComesUp)
    let before = update.installed_files(scene)
    update.push_commit(
      scene:,
      files: shape(update.commit_files(folder: "tools/play", edits: [])),
    )
    let ran = update.run_update(scene)
    let story = update.story(scene, ran)
    assert ran.status == 1 as { name <> ": " <> story }
    assert string.contains(support.log_of(scene), reason)
      as { name <> ": the log says why: " <> story }
    assert update.installed_files(scene) == before
      as { name <> ": nothing installed" }
    assert !update.called(scene:, text: "run -d --replace")
      as { name <> ": the server is left as it was: " <> story }
    assert !update.called(scene:, text: "build")
      as { name <> ": no image built: " <> story }
  })
}

pub fn a_commit_whose_scripts_fail_bash_n_installs_nothing_and_is_logged_once_test() -> Nil {
  use <- owned_test.run(60_000)
  use <- unitest.tag("real_process")
  use scene <- support.with_scene
  update.prepare(scene:, installed_edits: [], server: update.ComesUp)
  let before = update.installed_files(scene)
  update.push_commit(
    scene:,
    files: update.commit_files(folder: "tools/play", edits: [update.broken]),
  )
  let first = update.run_update(scene)
  let second = update.run_update(scene)
  let story = update.story(scene, second)
  assert first.status == 1 as update.story(scene, first)
  assert second.status == 1 as story
  assert update.installed_files(scene) == before
    as "no script of a commit with a syntax error is installed"
  assert update.log_count(scene:, text: "fails bash -n") == 1
    as { "the refusal is logged once: " <> story }
  assert !update.called(scene:, text: "run -d --replace")
    as { "the server is left as it was: " <> story }
  assert simplifile.is_file(scene.home <> "/play-service/skipped") == Ok(False)
    as "the commit is not skipped, so the next one is asked"
  let next =
    update.push_commit(
      scene:,
      files: update.commit_files(folder: "tools/play", edits: [
        update.moved_entrypoint,
      ]),
    )
  let third = update.run_update(scene)
  assert third.status == 0 as update.story(scene, third)
  assert update.called(scene:, text: "run -d --replace --name genesis-play")
    && string.contains(support.log_of(scene), next <> " came up")
    as { "the next commit deploys: " <> update.story(scene, third) }
}

pub fn the_updater_runs_the_commits_update_sh_once_per_run_test() -> Nil {
  use <- owned_test.run(60_000)
  use <- unitest.tag("real_process")
  let rows = [
    #("scripts that differ from the installed ones", [], 1, False),
    #(
      "scripts equal to the installed ones",
      [update.counting_its_runs],
      1,
      True,
    ),
  ]
  list.each(rows, fn(row) {
    let #(name, installed_edits, runs, untouched) = row
    use scene <- support.with_scene
    update.prepare(scene:, installed_edits:, server: update.ComesUp)
    update.age_installed(scene)
    let aged = update.installed_times(scene)
    update.push_commit(
      scene:,
      files: update.commit_files(folder: scripts, edits: [
        update.counting_its_runs,
      ]),
    )
    let ran = update.run_update(scene)
    let story = update.story(scene, ran)
    assert ran.status == 0 as { name <> ": " <> story }
    assert update.counted_runs(scene) == runs
      as { name <> ": the commit's update.sh ran once: " <> story }
    assert untouched == { update.installed_times(scene) == aged }
      as { name <> ": a script equal to the installed one is not rewritten" }
  })
}

pub fn the_re_executed_run_keeps_the_update_lock_and_removes_it_at_its_end_test() -> Nil {
  use <- owned_test.run(60_000)
  use <- unitest.tag("real_process")
  use scene <- support.with_scene
  update.prepare(scene:, installed_edits: [], server: update.ComesUp)
  update.push_commit(
    scene:,
    files: update.commit_files(folder: "tools/play", edits: [
      update.counting_its_runs,
    ]),
  )
  let ran = update.run_update(scene)
  let story = update.story(scene, ran)
  assert ran.status == 0 as story
  assert update.counted_runs(scene) == 1
    as { "the commit's copy ran: " <> story }
  assert !string.contains(support.log_of(scene), "another update runs")
    as { "the re-executed run is not turned away by its own lock: " <> story }
  assert simplifile.is_directory(support.update_lock_path(scene)) == Ok(False)
    as "the lock is gone after the run"
  assert update.staging_folders(scene) == [] as "the staged scripts are removed"
}

pub fn a_commit_whose_check_has_not_passed_installs_no_scripts_test() -> Nil {
  use <- owned_test.run(60_000)
  use <- unitest.tag("real_process")
  let rows = [
    #(
      "a red check",
      0,
      "completed:failure\n",
      "has not passed or has not finished",
    ),
    #(
      "an unfinished check",
      0,
      "in_progress:\n",
      "has not passed or has not finished",
    ),
    #("GitHub unreachable", 1, "", "could not ask GitHub"),
  ]
  list.each(rows, fn(row) {
    let #(name, exit, output, reason) = row
    use scene <- support.with_scene
    update.prepare(scene:, installed_edits: [], server: update.ComesUp)
    update.plant_checks(scene:, exit:, output:)
    let before = update.installed_files(scene)
    update.push_commit(
      scene:,
      files: update.commit_files(folder: "tools/play", edits: [
        update.moved_entrypoint,
      ]),
    )
    let ran = update.run_update(scene)
    let story = update.story(scene, ran)
    assert ran.status == 0 as { name <> ": " <> story }
    assert string.contains(support.log_of(scene), reason)
      as { name <> ": " <> story }
    assert update.installed_files(scene) == before
      as { name <> ": no script installed" }
    assert !update.called(scene:, text: "build") as { name <> ": " <> story }
  })
}

pub fn a_deploy_that_fails_to_come_up_puts_back_the_last_good_revision_with_the_new_scripts_test() -> Nil {
  use <- owned_test.run(60_000)
  use <- unitest.tag("real_process")
  use scene <- support.with_scene
  update.prepare(scene:, installed_edits: [], server: update.DoesNotComeUp)
  let commit =
    update.push_commit(
      scene:,
      files: update.commit_files(folder: "tools/play", edits: [
        update.moved_entrypoint,
      ]),
    )
  let ran = update.run_update(scene)
  let story = update.story(scene, ran)
  assert ran.status == 1 as story
  assert string.contains(
    support.log_of(scene),
    "putting back " <> update.old_revision,
  )
    as { "the last good revision is put back: " <> story }
  assert update.called(scene:, text: "run -d --replace --name genesis-play")
    && update.called(scene:, text: "genesis-play:" <> update.old_revision)
    as { "the container of the last good revision is run: " <> story }
  assert simplifile.read(scene.home <> "/play-service/skipped")
    == Ok(commit <> "\n")
    as "the failed commit is not tried again"
  let assert Ok(installed) =
    simplifile.read(update.installed_folder(scene) <> "/update.sh")
  assert string.contains(installed, "/migrate/moved/apply_migrations.sh")
    as "the installed updater is the commit's"
}

/// A commit's places are in the database once it has migrated, so the server of the revision
/// put back would start on them: that revision's image applies its own places first.
pub fn a_revision_put_back_has_its_places_applied_first_test() -> Nil {
  use <- owned_test.run(60_000)
  use <- unitest.tag("real_process")
  let rows = [
    #("its image applies them", [0]),
    #("its image cannot, and it is put back all the same", [0, 1]),
  ]
  list.each(rows, fn(row) {
    let #(name, migrate_exits) = row
    use scene <- support.with_scene
    update.prepare(scene:, installed_edits: [], server: update.DoesNotComeUp)
    support.plant(
      scene:,
      key: "migrate",
      answer: support.Answer(..support.quiet, exits: migrate_exits),
    )
    update.push_commit(
      scene:,
      files: update.commit_files(folder: scripts, edits: []),
    )
    let ran = update.run_update(scene)
    let story = update.story(scene, ran)
    let image = "genesis-play:" <> update.old_revision
    let after_apply =
      list.drop_while(support.calls(scene), fn(call) {
        !string.contains(call, "apply_migrations.sh " <> image <> " ")
      })
    assert after_apply != [] as { name <> ": its image applies: " <> story }
    assert list.any(after_apply, fn(call) {
      string.contains(call, "run -d --replace --name genesis-play")
      && string.contains(call, image)
    })
      as { name <> ": and it is run after: " <> story }
  })
}

pub fn a_commit_that_merged_during_the_re_exec_is_asked_at_the_next_run_with_its_own_scripts_test() -> Nil {
  use <- owned_test.run(60_000)
  use <- unitest.tag("real_process")
  use scene <- support.with_scene
  update.prepare(scene:, installed_edits: [], server: update.ComesUp)
  let later =
    update.push_commit(
      scene:,
      files: update.commit_files(folder: scripts, edits: [
        update.moved_entrypoint,
      ]),
    )
  let first =
    update.push_commit(
      scene:,
      files: update.commit_files(folder: scripts, edits: [
        update.moving_main_to(later),
      ]),
    )
  let ran = update.run_update(scene)
  let story = update.story(scene, ran)
  assert ran.status == 0 as story
  assert update.called(scene:, text: "genesis-play:" <> first)
    as { "the commit whose scripts ran is deployed: " <> story }
  assert !update.called(scene:, text: "genesis-play:" <> later)
    as { "the commit that merged after is left to the next run: " <> story }
}

pub fn an_image_is_started_by_the_launcher_of_its_own_commit_not_the_installed_scripts_test() -> Nil {
  use <- owned_test.run(60_000)
  use <- unitest.tag("real_process")
  let rows = [
    #("an address change while a newer commit's check is unfinished", False),
    #("the put-back after a deploy that did not come up", True),
  ]
  list.each(rows, fn(row) {
    let #(name, deploy_fails) = row
    use scene <- support.with_scene
    let server = case deploy_fails {
      True -> update.DoesNotComeUp
      False -> update.ComesUp
    }
    update.prepare(scene:, installed_edits: [], server:)
    let running =
      update.push_commit(
        scene:,
        files: update.launcher_marked(
          update.commit_files(folder: scripts, edits: []),
          "running",
        ),
      )
    support.plant_container(
      scene:,
      name: support.server_container,
      status: case deploy_fails {
        True -> "exited 1 0"
        False -> "running 0 0"
      },
      labels: running <> " 192.0.2.99 true",
    )
    support.plant_home_file(
      scene:,
      name: "play-service/good",
      text: running <> "\n",
    )
    case deploy_fails {
      True -> Nil
      False -> update.plant_checks(scene:, exit: 0, output: "in_progress:\n")
    }
    update.push_commit(
      scene:,
      files: update.launcher_marked(
        update.commit_files(folder: scripts, edits: [update.moved_entrypoint]),
        "newer",
      ),
    )
    let ran = update.run_update(scene)
    let story = update.story(scene, ran)
    assert update.called(scene:, text: "launcher=running")
      as {
        name <> ": the running commit's launcher started its image: " <> story
      }
  })
}

pub fn the_server_container_gets_the_record_accounts_list_only_when_env_sh_sets_it_test() -> Nil {
  use <- owned_test.run(60_000)
  use <- unitest.tag("real_process")
  // Each row: what env.sh adds, then the variable lines the container's
  // environment must hold (an empty value would refuse the sitting's start, so
  // an unset list is passed as nothing).
  let rows = [
    #("", [], "env.sh does not set the list"),
    #(
      "GENESIS_RECORD_ACCOUNTS=sitting-bot\n",
      ["GENESIS_RECORD_ACCOUNTS=sitting-bot"],
      "env.sh sets the list",
    ),
  ]
  list.each(rows, fn(row) {
    let #(line, expected, name) = row
    use scene <- support.with_scene
    update.prepare(scene:, installed_edits: [], server: update.ComesUp)
    let assert Ok(env) = simplifile.read(scene.home <> "/env.sh")
      as "env.sh was planted"
    support.plant_home_file(scene:, name: "env.sh", text: env <> line)
    update.push_commit(
      scene:,
      files: update.commit_files(folder: scripts, edits: []),
    )
    let ran = update.run_update(scene)
    let story = update.story(scene, ran)
    assert ran.status == 0 as { name <> ": " <> story }
    let assert Ok(started) = simplifile.read(scene.fakes <> "/server.env")
      as { name <> ": a server container was started: " <> story }
    let held =
      list.filter(string.split(started, "\n"), string.starts_with(
        _,
        "GENESIS_RECORD_ACCOUNTS",
      ))
    assert held == expected as { name <> ": " <> started }
  })
}

// The `memory.peak` of the genesis-play cgroup, read 2026-12-04 00:58 UTC after
// the start of cedb7e2e at 00:42 UTC under a 6 GB limit (page cache included,
// one start). The kernel killed beam.smp 17 times on 2026-12-03 at an
// anon-rss of 3,124,328 to 3,128,380 kB under the 3 GiB limit (journal of the
// podman machine), so the peak is real and a limit below it kills the start.
const measured_start_peak_bytes = 3_469_246_464

// The margin the limit keeps above the measured peak: 50 percent, as 3 over 2.
const margin_numerator = 3

const margin_denominator = 2

pub fn the_server_container_is_run_with_a_memory_limit_that_holds_the_measured_start_peak_with_margin_test() -> Nil {
  use <- owned_test.run(60_000)
  use <- unitest.tag("real_process")
  use scene <- support.with_scene
  // A failing deploy makes two server calls: the new commit's, then the
  // put-back of the last good revision.
  update.prepare(scene:, installed_edits: [], server: update.DoesNotComeUp)
  update.push_commit(
    scene:,
    files: update.commit_files(folder: "tools/play", edits: [
      update.moved_entrypoint,
    ]),
  )
  let ran = update.run_update(scene)
  let story = update.story(scene, ran)
  let runs =
    list.filter(support.calls(scene), string.contains(
      _,
      "run -d --replace --name genesis-play",
    ))
  assert list.length(runs) == 2 as { "two server calls: " <> story }
  let wanted = measured_start_peak_bytes * margin_numerator / margin_denominator
  list.each(runs, fn(call) {
    let limit = memory_limit_bytes(call)
    assert limit >= wanted
      as {
        "the limit holds the measured start peak with margin ("
        <> int.to_string(limit)
        <> " bytes, wanted "
        <> int.to_string(wanted)
        <> "): "
        <> call
      }
  })
}

/// The value of the `--memory` flag of a `podman run` line, in bytes (`g` and
/// `m` suffixes, powers of 1024, as podman reads them); 0 when the flag is
/// missing or its value is not of that form.
fn memory_limit_bytes(call: String) -> Int {
  let after =
    string.split(call, " ")
    |> list.drop_while(fn(word) { word != "--memory" })
  case after {
    [_, value, ..] ->
      case string.pop_grapheme(string.reverse(value)) {
        Ok(#("g", digits)) -> scaled(digits, 1_073_741_824)
        Ok(#("m", digits)) -> scaled(digits, 1_048_576)
        _ -> 0
      }
    _ -> 0
  }
}

fn scaled(reversed_digits: String, unit: Int) -> Int {
  case int.parse(string.reverse(reversed_digits)) {
    Ok(count) -> count * unit
    Error(Nil) -> 0
  }
}

pub fn the_image_is_checked_against_the_client_files_folder_env_sh_names_test() -> Nil {
  use <- owned_test.run(60_000)
  use <- unitest.tag("real_process")
  use scene <- support.with_scene
  update.prepare(scene:, installed_edits: [], server: update.ComesUp)
  // The start mounts the folder `GENESIS_CLIENT_FILES_DIR` names (`lib.sh`), so the check that
  // no image holds a file of the client's must read that folder, not `client-files` under the
  // home.
  let folder = scene.folder <> "/elsewhere"
  let assert Ok(Nil) = simplifile.create_directory_all(folder)
  let assert Ok(Nil) = simplifile.write(folder <> "/en-US.bin", "text file\n")
  let assert Ok(env) = simplifile.read(scene.home <> "/env.sh")
    as "env.sh was planted"
  support.plant_home_file(
    scene:,
    name: "env.sh",
    text: env <> "GENESIS_CLIENT_FILES_DIR=" <> folder <> "\n",
  )
  update.push_commit(
    scene:,
    files: update.commit_files(folder: scripts, edits: []),
  )
  let ran = update.run_update(scene)
  let story = update.story(scene, ran)
  assert ran.status == 0 as story
  assert string.contains(
    story,
    "files in "
      <> scene.home
      <> "/tables "
      <> scene.home
      <> "/terrain "
      <> folder,
  )
    as {
      "the image check read the tables, the terrain and the folder env.sh names: "
      <> story
    }
}
