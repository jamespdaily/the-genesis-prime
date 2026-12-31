//// What a run of `update.sh` does when the image of main's commit does not build, or its
//// migrations or places do not apply
//// (`scripts/workflow/play_service/update.sh`, run from `$state/bin` with the fake
//// `podman`, `gh` and `curl`, see `play_service_update_support`). Expected values
//// are the updater's header: a server that is down is started again from the
//// revision it was deployed with, unless a live session holds the lock, and each
//// commit that does not build or apply is posted to the channel once. An image its check
//// refuses never gets the commit's name, which the next run would deploy.

import gleam/list
import gleam/string
import scripts/workflow/play_service/play_service_support as support
import scripts/workflow/play_service/play_service_update_support as update
import tools/owned_test
import unitest

const scripts = "scripts/workflow/play_service"

const replace = "run -d --replace --name genesis-play"

pub fn a_build_that_fails_starts_a_stopped_server_again_from_its_deployed_revision_test() -> Nil {
  use <- owned_test.run(60_000)
  use <- unitest.tag("real_process")
  // Each row: whether the server is stopped, whether a live session takes the
  // lock during the build, and whether the server is replaced.
  let rows = [
    #("the server is stopped", True, False, True),
    #("the server runs", False, False, False),
    #("a live session holds the lock", True, True, False),
  ]
  list.each(rows, fn(row) {
    let #(name, stopped, locked, replaced) = row
    use scene <- support.with_scene
    update.prepare(scene:, installed_edits: [], server: update.ComesUp)
    update.plant_failing_build(scene)
    case stopped {
      True -> update.plant_stopped_server(scene)
      False -> Nil
    }
    case locked {
      True -> update.plant_live_lock_during_build(scene)
      False -> Nil
    }
    update.push_commit(
      scene:,
      files: update.commit_files(folder: scripts, edits: []),
    )
    let ran = update.run_update(scene)
    let story = update.story(scene, ran)
    assert update.called(scene:, text: "build --quiet")
      as { name <> ": the build ran: " <> story }
    assert ran.status == 1 as { name <> ": the run fails: " <> story }
    let runs = list.filter(support.calls(scene), string.contains(_, replace))
    case replaced {
      True -> {
        let assert [call] = runs
          as { name <> ": one server container is run: " <> story }
        assert string.contains(call, "genesis-play:" <> update.old_revision)
          as { name <> ": from the deployed revision: " <> story }
      }
      False -> {
        assert runs == []
          as { name <> ": the container is not touched: " <> story }
      }
    }
  })
}

pub fn a_commit_that_does_not_build_is_posted_to_the_channel_once_test() -> Nil {
  use <- owned_test.run(60_000)
  use <- unitest.tag("real_process")
  use scene <- support.with_scene
  update.prepare(scene:, installed_edits: [], server: update.ComesUp)
  update.plant_failing_build(scene)
  update.plant_alerts(scene)
  let first =
    update.push_commit(
      scene:,
      files: update.commit_files(folder: scripts, edits: []),
    )
  let once = update.run_update(scene)
  assert once.status == 1 as update.story(scene, once)
  let ran = update.run_update(scene)
  let story = update.story(scene, ran)
  assert update.log_count(scene:, text: "building genesis-play:" <> first) == 2
    as { "the commit's build ran twice: " <> story }
  let assert [posted] = update.alerts(scene) as { "one alert: " <> story }
  assert string.contains(posted, string.slice(first, 0, 8))
    as { "the alert names the commit: " <> story }
  let second =
    update.push_commit(
      scene:,
      files: list.append(update.commit_files(folder: scripts, edits: []), [
        #("src/b", "b\n"),
      ]),
    )
  let ran = update.run_update(scene)
  let story = update.story(scene, ran)
  let assert [_, next] = update.alerts(scene)
    as { "another commit's build posts a second alert: " <> story }
  assert string.contains(next, string.slice(second, 0, 8))
    as { "the second alert names its commit: " <> story }
}

pub fn a_commit_whose_places_do_not_apply_is_posted_once_and_a_stopped_server_starts_again_test() -> Nil {
  use <- owned_test.run(60_000)
  use <- unitest.tag("real_process")
  list.each([#("stopped", True), #("running", False)], fn(row) {
    let #(name, stopped) = row
    use scene <- support.with_scene
    update.prepare(scene:, installed_edits: [], server: update.ComesUp)
    update.plant_alerts(scene)
    case stopped {
      True -> update.plant_stopped_server(scene)
      False -> Nil
    }
    // The new commit's image fails; in the row of a stopped server the deployed one's then
    // applies.
    support.plant(
      scene:,
      key: "migrate",
      answer: support.Answer(..support.quiet, exits: case stopped {
        True -> [1, 0, 1, 0]
        False -> [1]
      }),
    )
    let commit =
      update.push_commit(
        scene:,
        files: update.commit_files(folder: scripts, edits: []),
      )
    let once = update.run_update(scene)
    assert once.status == 1 as { name <> ": " <> update.story(scene, once) }
    let applies = fn(image) {
      list.filter(support.calls(scene), string.contains(
        _,
        "apply_migrations.sh genesis-play:" <> image <> " ",
      ))
      |> list.length
    }
    let story = update.story(scene, once)
    assert applies(commit) == 1 as { name <> ": " <> story }
    let after_failure =
      list.drop_while(support.calls(scene), fn(call) {
        !string.contains(call, "genesis-play:" <> commit <> " ")
        || !string.contains(call, "apply_migrations.sh ")
      })
    let old = "genesis-play:" <> update.old_revision
    let own_places =
      list.drop_while(after_failure, fn(call) {
        !string.contains(call, "apply_migrations.sh " <> old <> " ")
      })
    assert list.any(own_places, fn(call) {
        string.contains(call, replace) && string.contains(call, old)
      })
      == stopped
      as { name <> ": a stopped server starts over its own places: " <> story }
    assert update.called(scene:, text: replace) == stopped
      as { name <> ": and a running one is left as it was: " <> story }
    let again = update.run_update(scene)
    let story = update.story(scene, again)
    assert applies(commit) == 2 as { name <> ": it is tried again: " <> story }
    let assert [posted] = update.alerts(scene)
      as { name <> ": one alert: " <> story }
    assert string.contains(posted, string.slice(commit, 0, 8))
      && string.contains(posted, "did not apply its migrations or places")
      as { name <> ": " <> posted }
  })
}

pub fn an_image_gets_its_commits_name_only_after_its_check_passed_test() -> Nil {
  use <- owned_test.run(60_000)
  use <- unitest.tag("real_process")
  // Each row: whether the check of the image fails, and whether it is named.
  let rows = [#("the check refuses", True, False), #("it passes", False, True)]
  list.each(rows, fn(row) {
    let #(name, refused, named) = row
    use scene <- support.with_scene
    update.prepare(scene:, installed_edits: [], server: update.ComesUp)
    case refused {
      True -> update.plant_refused_image(scene)
      False -> Nil
    }
    let commit =
      update.push_commit(
        scene:,
        files: update.commit_files(folder: scripts, edits: []),
      )
    let ran = update.run_update(scene)
    let story = update.story(scene, ran)
    let assert [build] =
      list.filter(support.calls(scene), string.contains(_, "build --quiet"))
      as { name <> ": one build: " <> story }
    assert !string.contains(build, "-t genesis-play:" <> commit)
      as { name <> ": the build does not name the commit's image: " <> story }
    assert update.called(
        scene:,
        text: "podman tag genesis-play:unchecked genesis-play:" <> commit,
      )
      == named
      as { name <> ": " <> story }
  })
}
