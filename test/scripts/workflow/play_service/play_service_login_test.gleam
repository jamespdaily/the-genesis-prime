//// Who `update.sh` asks GitHub as (`scripts/workflow/play_service/update.sh`, run from `$state/bin`
//// with the fake `podman` and `gh`, see `play_service_update_support`). The updater starts by
//// itself every two minutes with nothing in its environment but PATH, and gh's active login on
//// Jim's laptop is a work account that must never reach this project (2026-12-09), so each `gh`
//// call carries the token of jamespdaily, taken from the GH_TOKEN of the environment when it has
//// one and else from `gh auth token --user jamespdaily`. With no such token the run asks GitHub
//// nothing, builds nothing and ends with status 1.

import gleam/int
import gleam/list
import gleam/string
import scripts/workflow/play_service/play_service_support as support
import scripts/workflow/play_service/play_service_update_support as update
import tools/owned_test
import unitest

const login_ask = "unset auth token --user jamespdaily"

fn push_a_commit(scene: support.Scene) -> Nil {
  update.push_commit(
    scene:,
    files: update.commit_files(folder: "tools/play", edits: [
      update.moved_entrypoint,
    ]),
  )
  Nil
}

fn api_calls(scene: support.Scene) -> List(String) {
  list.filter(support.gh_tokens(scene), string.contains(_, " api "))
}

pub fn the_updater_asks_github_with_the_token_of_jamespdaily_when_the_environment_has_none_test() -> Nil {
  use <- owned_test.run(60_000)
  use <- unitest.tag("real_process")
  use scene <- support.with_scene
  update.prepare(scene:, installed_edits: [], server: update.ComesUp)
  push_a_commit(scene)
  let ran = update.run_update(scene)
  let story = update.story(scene, ran)
  assert ran.status == 0 as story
  let asked = support.gh_tokens(scene)
  assert list.count(asked, fn(call) { call == login_ask }) == 1
    as { "the token is asked once: " <> story }
  let api = api_calls(scene)
  assert api != [] as { "the updater asked GitHub for the check: " <> story }
  assert list.all(api, string.starts_with(_, "planted-token "))
    as {
      "each gh api call carries jamespdaily's token: "
      <> string.join(asked, "\n")
    }
}

pub fn the_updater_asks_nothing_of_github_and_ends_with_status_1_when_gh_holds_no_token_for_jamespdaily_test() -> Nil {
  use <- owned_test.run(60_000)
  use <- unitest.tag("real_process")
  let rows = [
    #("gh fails", 1),
    #("gh prints no token", 0),
  ]
  list.each(rows, fn(row) {
    let #(name, exit) = row
    use scene <- support.with_scene
    update.prepare(scene:, installed_edits: [], server: update.ComesUp)
    update.plant_login(scene:, exit:, output: "")
    push_a_commit(scene)
    let ran = update.run_update(scene)
    let story = update.story(scene, ran)
    assert ran.status == 1
      as { name <> ": status " <> int.to_string(ran.status) <> ": " <> story }
    assert string.contains(
      support.log_of(scene),
      "gh holds no token for jamespdaily",
    )
      as { name <> ": the log says why: " <> story }
    assert support.gh_tokens(scene) == [login_ask]
      as { name <> ": only the token was asked: " <> story }
    assert !update.called(scene:, text: "build")
      as { name <> ": nothing was built: " <> story }
    assert !update.called(scene:, text: "run -d --replace --name genesis-play")
      as { name <> ": nothing was deployed: " <> story }
  })
}

pub fn a_token_in_the_environment_is_used_as_it_is_and_gh_is_not_asked_for_one_test() -> Nil {
  use <- owned_test.run(60_000)
  use <- unitest.tag("real_process")
  use scene <- support.with_scene
  update.prepare(scene:, installed_edits: [], server: update.ComesUp)
  push_a_commit(scene)
  let ran = update.run_update_with(scene, [#("GH_TOKEN", "given-token")])
  let story = update.story(scene, ran)
  assert ran.status == 0 as story
  let asked = support.gh_tokens(scene)
  assert api_calls(scene) != [] as { "the updater asked GitHub: " <> story }
  assert list.all(asked, string.starts_with(_, "given-token "))
    as {
      "every gh call carries the token given, none asks for another: "
      <> string.join(asked, "\n")
    }
}
