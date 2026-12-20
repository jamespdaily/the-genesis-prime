//// The claim of a chair a player sits in (`genesis_prime/map/map`, `ClaimChair` and `ReleaseChair`),
//// run as the pure rule it is: inputs in, new state and effects out. Expected values come from
//// these places.
//// - The client keeps one in-use word on a unit, set by the 0x755 {unit id, bit} (reader
////   `0x14007c340`, handler `0x140641640`: the word at +0x1e4, fact `unit.0x1e4.construct`), and
////   the chair pick drops the click while the word is set (`0x14047a060`, fact
////   `0x14047a060.chair_click`). A chair the client creates starts at 0 (`unit.0x1e4.construct`),
////   so a chair that has a holder is written its 0x755 {chair, 1} after each 0x262. The sitter's
////   own client takes the 0x755 too, which turns off its own click (`unit.0x1e4.seated_chair`).
//// - A chair is a unit the client names by its unit id; the same pick serves a static chair and
////   a creature chair (`0x14047a060.chair_click`).
//// - Marked guesses (the client holds no rule for them): a creature chair is held by its unit id; a
////   chair that leaves the map by a use has its claim ended with it (its sitter's client sends the
////   all-zero 0x37e when the unit is destroyed under it, `0x1404550d0`); a sitter that moves away
////   from its chair keeps the claim; a claim ends when its holder's connection ends, however.
//// - The map's own rules: a unit id is never given to two units for the run, and the use release
////   returns an object under its unit id after the server's 30 s.

import genesis_prime/map/map.{type State}
import genesis_prime/map/message as map_message
import genesis_prime/platform/step/step.{
  type QuietServiceStep, LogError, LogInfo, OwnEvent, ServiceTimerFired, Told,
  WatchEnded,
}
import genesis_prime/shared/player/map_answer
import genesis_prime/shared/unit/unit_news.{Health, PeerNews}
import gleam/int
import gleam/list
import gleam/string
import map/map_support
import shared/creature/spawn_support
import support/connection_rule_support as support
import support/map_spawn_support as spawns
import support/place_support
import tools/owned_test

/// A map with Holorings at `xs` (spawns 101 up) and no creature, started.
fn started_with_chairs(xs: List(Float)) -> State {
  let state =
    map_support.with_objects(
      incarnation: 1,
      spawns: [],
      objects: list.index_map(xs, fn(x, index) {
        spawn_support.holoring(
          number: index + 101,
          place: place_support.at(
            world_id: 3460,
            world_zone_id: spawn_support.warfare_woods,
            x:,
            y: 0.0,
            z: 0.0,
          ),
        )
      }),
      kinds: spawns.default_kinds(),
    )
  let #(state, _) =
    spawns.feed(
      state:,
      at_ms: spawns.started_at_ms,
      event: OwnEvent(step.Started),
    )
  state
}

/// The unit ids of the objects a step shows (`ObjectsSeen`), in the order sent.
fn objects_shown(taken: QuietServiceStep(map_message.Outgoing)) -> List(Int) {
  list.flat_map(spawns.player_sends(taken), fn(sent) {
    case sent.1 {
      "Objects seen " <> ids ->
        string.split(ids, " ") |> list.filter_map(int.parse)
      _ -> []
    }
  })
}

/// The `ObjectsSeen` and chair notices the step sends, in the order sent for each connection:
/// the connection's number and what the notice says (`Objects seen 5`, `Chair 5 in use`).
fn sights_and_chairs(
  taken: QuietServiceStep(map_message.Outgoing),
) -> List(#(Int, String)) {
  list.filter(spawns.player_sends(taken), fn(sent) {
    string.starts_with(sent.1, "Objects seen")
    || string.starts_with(sent.1, "Chair ")
  })
}

fn objects_seen(chair: Int) -> String {
  "Objects seen " <> int.to_string(chair)
}

/// The chair notices the step sends, in the order sent: the connection's number and what the
/// notice says (`Chair 2 in use`).
fn chair_notices(
  taken: QuietServiceStep(map_message.Outgoing),
) -> List(#(Int, String)) {
  list.filter_map(support.sends(taken), fn(sent) {
    case spawns.said(sent.1) {
      "Chair " <> _ as said -> Ok(#(sent.0, said))
      _ -> Error(Nil)
    }
  })
}

fn claimed(chair: Int) -> String {
  "Chair claimed " <> int.to_string(chair)
}

fn refused(chair: Int) -> String {
  "Chair refused " <> int.to_string(chair)
}

fn in_use(chair: Int) -> String {
  "Chair " <> int.to_string(chair) <> " in use"
}

fn free(chair: Int) -> String {
  "Chair " <> int.to_string(chair) <> " free"
}

/// A map with a Holoring chair (spawn 101) at x 0 and the players of connection 1 at x 0, of
/// connection 2 at x 10 (both in sight of the chair) and of connection 3 far away (out of
/// sight), joined by 6200 ms: the state and the chair's unit id.
fn three_players_one_chair() -> #(State, Int) {
  let state = started_with_chairs([0.0])
  let #(state, first) = spawns.join(state:, at_ms: 6000, connection: 1, x: 0.0)
  let assert [chair] = objects_shown(first) as "the first player sees the chair"
  let #(state, _) = spawns.join(state:, at_ms: 6100, connection: 2, x: 10.0)
  let #(state, _) =
    spawns.join(state:, at_ms: 6200, connection: 3, x: spawns.far)
  #(state, chair)
}

pub fn claim_free_chair_records_holder_and_notifies_holder_test() -> Nil {
  use <- owned_test.run(5000)
  let #(state, chair) = three_players_one_chair()
  let #(state, taken) =
    spawns.claim_chair(state:, at_ms: 8000, connection: 1, chair_unit_id: chair)
  assert list.first(chair_notices(taken)) == Ok(#(1, claimed(chair)))
    as "the claimer is answered first, with its own claim"
  assert support.logs(taken) == [] as "a free chair claimed is no event to log"
  let #(_, released) =
    spawns.release_chair(
      state:,
      at_ms: 9000,
      connection: 1,
      chair_unit_id: chair,
    )
  assert chair_notices(released) == [#(1, free(chair)), #(2, free(chair))]
    as "the claim was recorded for connection 1: its release frees the chair"
}

/// The answer to a claim is the character's own answer type, sent in one `ForCharacter` notice
/// to the claimer: the claim of a free chair gives `ChairClaimed`, the claim of a held one
/// `ChairRefused`, each with the chair's unit id.
pub fn the_map_answers_a_chair_claim_with_the_characters_own_answer_type_test() -> Nil {
  use <- owned_test.run(5000)
  let #(state, chair) = three_players_one_chair()
  let answers = fn(taken) {
    list.filter_map(support.sends(taken), fn(sent) {
      case sent.1 {
        map_message.Noticed(notice: map_message.ForCharacter(answer:)) ->
          Ok(#(sent.0, answer))
        _ -> Error(Nil)
      }
    })
  }
  let #(state, claim) =
    spawns.claim_chair(state:, at_ms: 8000, connection: 1, chair_unit_id: chair)
  assert answers(claim) == [#(1, map_answer.ChairClaimed(chair_unit_id: chair))]
    as "a free chair: the claimer alone is answered, with the claim"
  let #(_, taken) =
    spawns.claim_chair(state:, at_ms: 8100, connection: 2, chair_unit_id: chair)
  assert answers(taken) == [#(2, map_answer.ChairRefused(chair_unit_id: chair))]
    as "a held chair: the second claimer alone is answered, with the refusal"
}

pub fn claim_taken_chair_tells_taken_and_keeps_holder_test() -> Nil {
  use <- owned_test.run(5000)
  let #(state, chair) = three_players_one_chair()
  let #(state, _) =
    spawns.claim_chair(state:, at_ms: 8000, connection: 1, chair_unit_id: chair)
  let #(state, second) =
    spawns.claim_chair(state:, at_ms: 8100, connection: 2, chair_unit_id: chair)
  assert spawns.player_sends(second) == [#(2, refused(chair))]
    as "the second player is told it is taken, and nobody else is told anything"
  let #(state, by_second) =
    spawns.release_chair(
      state:,
      at_ms: 8200,
      connection: 2,
      chair_unit_id: chair,
    )
  assert support.effects_of(by_second) == []
    as "the refused player holds nothing to release"
  let #(_, by_first) =
    spawns.release_chair(
      state:,
      at_ms: 8300,
      connection: 1,
      chair_unit_id: chair,
    )
  assert chair_notices(by_first) == [#(1, free(chair)), #(2, free(chair))]
    as "the first player still holds the chair"
}

pub fn claim_by_the_holder_is_taken_test() -> Nil {
  use <- owned_test.run(5000)
  let #(state, chair) = three_players_one_chair()
  let #(state, _) =
    spawns.claim_chair(state:, at_ms: 8000, connection: 1, chair_unit_id: chair)
  let #(_, again) =
    spawns.claim_chair(state:, at_ms: 8100, connection: 1, chair_unit_id: chair)
  assert spawns.player_sends(again) == [#(1, refused(chair))]
    as "the sitter's own client has the click off (its own 0x755 bit 1), so a second claim from it is refused"
}

pub fn claim_of_a_chair_not_shown_to_the_claimer_is_taken_test() -> Nil {
  use <- owned_test.run(5000)
  let #(state, chair) = three_players_one_chair()
  let #(state, far) =
    spawns.claim_chair(state:, at_ms: 8000, connection: 3, chair_unit_id: chair)
  assert spawns.player_sends(far) == [#(3, refused(chair))]
    as "a player whose client does not show the chair cannot sit in it"
  let #(_, near) =
    spawns.claim_chair(state:, at_ms: 8100, connection: 1, chair_unit_id: chair)
  assert list.first(chair_notices(near)) == Ok(#(1, claimed(chair)))
    as "and the refused claim left the chair free"
}

pub fn claim_from_a_unit_not_in_the_map_is_refused_with_a_log_line_test() -> Nil {
  use <- owned_test.run(5000)
  let #(state, chair) = three_players_one_chair()
  let #(state, stranger) =
    spawns.claim_chair(state:, at_ms: 8000, connection: 9, chair_unit_id: chair)
  assert spawns.player_sends(stranger) == [#(9, refused(chair))]
    as "the unit is told it is refused"
  assert support.logs_of(step: stranger, level: LogError) == []
    as "no error line: a claim can follow its sender's camp"
  let assert [line] = support.logs_of(step: stranger, level: LogInfo)
    as "one info line"
  assert support.says(line:, words: "not in the map")
  let #(_, near) =
    spawns.claim_chair(state:, at_ms: 8100, connection: 1, chair_unit_id: chair)
  assert list.first(chair_notices(near)) == Ok(#(1, claimed(chair)))
    as "the chair is still free"
}

pub fn claim_of_a_creature_chair_is_recorded_by_unit_id_test() -> Nil {
  use <- owned_test.run(5000)
  let #(state, started) = spawns.started(at: [0.0])
  assert spawns.starts(started) == [] as "no player yet: no creature runs"
  let #(state, first) = spawns.join(state:, at_ms: 6000, connection: 1, x: 0.0)
  let assert [start] = spawns.starts(first)
    as "the creature starts for the player"
  let creature = { start.1 }.unit_id
  let #(state, _) = spawns.join(state:, at_ms: 6100, connection: 2, x: 10.0)
  let #(state, claim) =
    spawns.claim_chair(
      state:,
      at_ms: 8000,
      connection: 1,
      chair_unit_id: creature,
    )
  assert chair_notices(claim)
    == [
      #(1, claimed(creature)),
      #(1, in_use(creature)),
      #(2, in_use(creature)),
    ]
    as "a creature chair is held and shown in use like a static chair"
  let #(state, second) =
    spawns.claim_chair(
      state:,
      at_ms: 8100,
      connection: 2,
      chair_unit_id: creature,
    )
  assert spawns.player_sends(second) == [#(2, refused(creature))]
    as "held under its unit id"
  let #(_, released) =
    spawns.release_chair(
      state:,
      at_ms: 8200,
      connection: 1,
      chair_unit_id: creature,
    )
  assert chair_notices(released) == [#(1, free(creature)), #(2, free(creature))]
}

pub fn claim_notifies_each_viewer_including_the_sitter_test() -> Nil {
  use <- owned_test.run(5000)
  // Each row: where the players of connections 1, 2, ... stand (1 claims), and what the claim sends.
  let rows = [
    #("one viewer, the sitter", [0.0], [#(1, claimed), #(1, in_use)]),
    #("two viewers", [0.0, 10.0], [
      #(1, claimed),
      #(1, in_use),
      #(2, in_use),
    ]),
    #("a player not showing the chair gets none", [0.0, spawns.far], [
      #(1, claimed),
      #(1, in_use),
    ]),
  ]
  list.each(rows, fn(row) {
    let #(label, xs, expected) = row
    let state = started_with_chairs([0.0])
    let #(state, chair) =
      list.index_fold(xs, #(state, 0), fn(so_far, x, index) {
        let #(state, chair) = so_far
        let #(state, joined) =
          spawns.join(
            state:,
            at_ms: 6000 + index * 100,
            connection: index + 1,
            x:,
          )
        #(state, case objects_shown(joined) {
          [shown] -> shown
          _ -> chair
        })
      })
    let #(_, taken) =
      spawns.claim_chair(
        state:,
        at_ms: 8000,
        connection: 1,
        chair_unit_id: chair,
      )
    assert chair_notices(taken)
      == list.map(expected, fn(entry) { #(entry.0, entry.1(chair)) })
      as label
  })
}

pub fn release_carries_the_sender_and_a_non_holder_release_changes_nothing_test() -> Nil {
  use <- owned_test.run(5000)
  let #(state, chair) = three_players_one_chair()
  let #(state, nobody_holds) =
    spawns.release_chair(
      state:,
      at_ms: 7000,
      connection: 1,
      chair_unit_id: chair,
    )
  assert support.effects_of(nobody_holds) == []
    as "a release of a chair nobody holds changes nothing: a stand after the map freed the chair is no event"
  let #(state, _) =
    spawns.claim_chair(state:, at_ms: 8000, connection: 1, chair_unit_id: chair)
  let #(state, by_other) =
    spawns.release_chair(
      state:,
      at_ms: 8100,
      connection: 2,
      chair_unit_id: chair,
    )
  assert support.effects_of(by_other) == []
    as "the release names the sender, and a player that does not hold the chair frees nothing"
  let #(_, claim) =
    spawns.claim_chair(state:, at_ms: 8200, connection: 2, chair_unit_id: chair)
  assert spawns.player_sends(claim) == [#(2, refused(chair))]
    as "the chair is still held by the first player"
  let #(_, from_a_stranger) =
    spawns.release_chair(
      state:,
      at_ms: 8300,
      connection: 9,
      chair_unit_id: chair,
    )
  assert support.effects_of(from_a_stranger) == []
    as "a unit that is not in the map frees nothing"
}

pub fn release_by_holder_frees_and_notifies_each_viewer_test() -> Nil {
  use <- owned_test.run(5000)
  let #(state, chair) = three_players_one_chair()
  let #(state, _) =
    spawns.claim_chair(state:, at_ms: 8000, connection: 1, chair_unit_id: chair)
  let #(state, released) =
    spawns.release_chair(
      state:,
      at_ms: 9000,
      connection: 1,
      chair_unit_id: chair,
    )
  assert spawns.player_sends(released) == [#(1, free(chair)), #(2, free(chair))]
    as "the sitter too is written {chair, 0}, or its client could not click the chair again; the player out of sight is told nothing"
  let #(_, next) =
    spawns.claim_chair(state:, at_ms: 9100, connection: 2, chair_unit_id: chair)
  assert list.first(chair_notices(next)) == Ok(#(2, claimed(chair)))
    as "the chair is free again"
}

pub fn camp_frees_held_chairs_and_notifies_test() -> Nil {
  use <- owned_test.run(5000)
  let state = started_with_chairs([0.0, 5.0])
  let #(state, first) = spawns.join(state:, at_ms: 6000, connection: 1, x: 0.0)
  let assert [one, other] = objects_shown(first) as "both chairs in sight"
  let #(state, _) = spawns.join(state:, at_ms: 6100, connection: 2, x: 10.0)
  let #(state, _) =
    spawns.claim_chair(state:, at_ms: 8000, connection: 1, chair_unit_id: one)
  let #(state, _) =
    spawns.claim_chair(state:, at_ms: 8100, connection: 1, chair_unit_id: other)
  let #(state, left) = spawns.leave(state:, at_ms: 9000, connection: 1)
  assert chair_notices(left) == [#(2, free(one)), #(2, free(other))]
    as "each chair the leaver held is freed for the viewer still in the map, in unit id order, and the leaver is told nothing more"
  let #(_, next) =
    spawns.claim_chair(state:, at_ms: 9100, connection: 2, chair_unit_id: one)
  assert list.first(chair_notices(next)) == Ok(#(2, claimed(one)))
    as "the chair is free"
}

pub fn ended_watch_frees_held_chairs_and_notifies_test() -> Nil {
  use <- owned_test.run(5000)
  let state = started_with_chairs([0.0])
  let #(state, first) = spawns.join(state:, at_ms: 6000, connection: 1, x: 0.0)
  let assert [chair] = objects_shown(first) as "the chair is in sight"
  let assert Ok(watch) = spawns.watch_of(first)
    as "the joiner's unit is watched"
  let #(state, _) = spawns.join(state:, at_ms: 6100, connection: 2, x: 10.0)
  let #(state, _) =
    spawns.claim_chair(state:, at_ms: 8000, connection: 1, chair_unit_id: chair)
  let #(state, ended) =
    spawns.feed(state:, at_ms: 9000, event: WatchEnded(watch, step.Crashed))
  assert chair_notices(ended) == [#(2, free(chair))]
    as "a unit that ended without a leave frees its chair as a leave does"
  let #(_, next) =
    spawns.claim_chair(state:, at_ms: 9100, connection: 2, chair_unit_id: chair)
  assert list.first(chair_notices(next)) == Ok(#(2, claimed(chair)))
    as "the chair is free"
}

pub fn chair_released_from_the_map_frees_its_claim_test() -> Nil {
  use <- owned_test.run(5000)
  let #(state, chair) = three_players_one_chair()
  let #(state, _) =
    spawns.claim_chair(state:, at_ms: 8000, connection: 1, chair_unit_id: chair)
  let #(state, used) = spawns.released(state:, at_ms: 9000, unit_id: chair)
  assert spawns.player_sends(used)
    == [
      #(1, "Objects unseen " <> int.to_string(chair)),
      #(2, "Objects unseen " <> int.to_string(chair)),
    ]
    as "the chair is unseen by each viewer, the sitter too, whose client then sends its all-zero 0x37e"
  let #(state, back) =
    spawns.feed(
      state:,
      at_ms: 39_000,
      event: OwnEvent(ServiceTimerFired(timer: step.TimerId(101))),
    )
  assert sights_and_chairs(back)
    == [#(1, objects_seen(chair)), #(2, objects_seen(chair))]
    as "the chair comes back free, with no in-use notice: the claim ended with the chair's leaving the map"
  let #(_, next) =
    spawns.claim_chair(
      state:,
      at_ms: 39_100,
      connection: 2,
      chair_unit_id: chair,
    )
  assert list.first(chair_notices(next)) == Ok(#(2, claimed(chair)))
    as "a player can sit in it again"
}

pub fn sitters_own_unseen_of_the_chair_keeps_the_claim_test() -> Nil {
  use <- owned_test.run(5000)
  let #(state, chair) = three_players_one_chair()
  let #(state, _) =
    spawns.claim_chair(state:, at_ms: 8000, connection: 1, chair_unit_id: chair)
  let #(state, away) =
    spawns.move(state:, at_ms: 9000, connection: 1, x: spawns.far)
  assert spawns.player_sends(away)
    |> list.filter(fn(sent) { string.starts_with(sent.1, "Objects unseen") })
    == [#(1, "Objects unseen " <> int.to_string(chair))]
    as "the sitter's own sight of the chair ends"
  assert chair_notices(away) == []
    as "the chair stays in use for the viewers that still show it"
  let #(state, other) =
    spawns.claim_chair(state:, at_ms: 9100, connection: 2, chair_unit_id: chair)
  assert spawns.player_sends(other) == [#(2, refused(chair))]
    as "the claim is kept"
  let #(_, back) = spawns.move(state:, at_ms: 9200, connection: 1, x: 0.0)
  assert sights_and_chairs(back)
    == [#(1, objects_seen(chair)), #(1, in_use(chair))]
    as "and it is the sitter's again when it sees the chair again: told in use right after the chair"
}

pub fn late_viewer_of_a_claimed_chair_is_told_in_use_after_objects_seen_test() -> Nil {
  use <- owned_test.run(5000)
  let state = started_with_chairs([0.0])
  let #(state, first) = spawns.join(state:, at_ms: 6000, connection: 1, x: 0.0)
  let assert [chair] = objects_shown(first) as "the chair is in sight"
  assert sights_and_chairs(first) == [#(1, objects_seen(chair))]
    as "a chair with no holder is shown with no in-use notice"
  let #(state, _) =
    spawns.claim_chair(state:, at_ms: 8000, connection: 1, chair_unit_id: chair)
  let #(state, late) = spawns.join(state:, at_ms: 8500, connection: 2, x: 10.0)
  assert sights_and_chairs(late)
    == [#(2, objects_seen(chair)), #(2, in_use(chair))]
    as "a player that comes into sight of a held chair is told in use right after the chair, in the same step, to it alone (`opcode.0x755`: the client's chair starts free)"
  let #(state, _) =
    spawns.release_chair(
      state:,
      at_ms: 9000,
      connection: 1,
      chair_unit_id: chair,
    )
  let #(_, after) = spawns.join(state:, at_ms: 9500, connection: 3, x: 20.0)
  assert sights_and_chairs(after) == [#(3, objects_seen(chair))]
    as "a chair freed is shown with no in-use notice"
}

pub fn late_viewer_of_a_held_creature_chair_is_told_in_use_after_the_burst_test() -> Nil {
  use <- owned_test.run(5000)
  let #(state, _) = spawns.started(at: [0.0])
  let #(state, first) = spawns.join(state:, at_ms: 6000, connection: 1, x: 0.0)
  let assert [_] = spawns.starts(first) as "the creature starts for the player"
  let #(creature, life) = spawns.creature_of(state:, spawn: 1)
  let #(state, _) =
    spawns.claim_chair(
      state:,
      at_ms: 8000,
      connection: 1,
      chair_unit_id: creature,
    )
  let #(state, late) = spawns.join(state:, at_ms: 8500, connection: 2, x: 10.0)
  assert chair_notices(late) == []
    as "the creature's own picture comes with its snapshot, so nothing is told before it"
  let #(_, snapshot) =
    spawns.feed(
      state:,
      at_ms: 8600,
      event: OwnEvent(
        Told(
          message: map_message.Tells(
            map_message.Snapshot(
              unit_id: creature,
              life:,
              by: map_support.unit(state:, connection: 2),
              generation: spawns.generation_of(state:, spawn: 1, connection: 2),
              burst: [
                PeerNews(
                  unit_id: creature,
                  news: Health(health: 52, dead: False),
                ),
              ],
            ),
          ),
        ),
      ),
    )
  assert spawns.player_sends(snapshot)
    == [#(2, "Relayed"), #(2, in_use(creature))]
    as "the burst is relayed to the late viewer, then it is told the chair is in use, to it alone"
}

pub fn claim_arriving_after_camp_or_unseen_is_refused_at_info_level_test() -> Nil {
  use <- owned_test.run(5000)
  // A claim the unit sent before it left, or before its sight of the chair ended, reaches the map
  // after: the map refuses it and logs one line at info, the level of events the server
  // expects.
  let #(state, chair) = three_players_one_chair()
  let #(state, gone) = spawns.leave(state:, at_ms: 7000, connection: 3)
  assert support.logs_of(step: gone, level: LogError) == []
  let #(state, after_camp) =
    spawns.claim_chair(state:, at_ms: 7100, connection: 3, chair_unit_id: chair)
  assert spawns.player_sends(after_camp) == [#(3, refused(chair))]
    as "a unit that camped is refused"
  assert support.logs_of(step: after_camp, level: LogError) == []
    && support.logs_of(step: after_camp, level: step.LogWarning) == []
    as "no error or warning: a camp races its own claim"
  let assert [line] = support.logs_of(step: after_camp, level: LogInfo)
    as "one info line"
  assert support.says(line:, words: "not in the map")
  let #(state, away) =
    spawns.move(state:, at_ms: 8000, connection: 2, x: spawns.far)
  assert list.contains(spawns.player_sends(away), #(
    2,
    "Objects unseen " <> int.to_string(chair),
  ))
    as "the second player's sight of the chair ends"
  let #(_, after_unseen) =
    spawns.claim_chair(state:, at_ms: 8100, connection: 2, chair_unit_id: chair)
  assert spawns.player_sends(after_unseen) == [#(2, refused(chair))]
    as "a claim that comes after the unseen is refused"
  assert support.logs_of(step: after_unseen, level: LogError) == []
    && support.logs_of(step: after_unseen, level: step.LogWarning) == []
    as "no error or warning"
  let assert [line] = support.logs_of(step: after_unseen, level: LogInfo)
    as "one info line"
  assert support.says(line:, words: "not shown")
}

pub fn creature_ending_frees_its_claim_test() -> Nil {
  use <- owned_test.run(5000)
  let #(state, _) = spawns.started(at: [0.0])
  let #(state, first) = spawns.join(state:, at_ms: 6000, connection: 1, x: 0.0)
  let assert [start] = spawns.starts(first)
    as "the creature starts for the player"
  let #(state, _) = spawns.join(state:, at_ms: 6100, connection: 2, x: 10.0)
  let #(creature, _) = spawns.creature_of(state:, spawn: 1)
  let #(state, _) =
    spawns.claim_chair(
      state:,
      at_ms: 8000,
      connection: 1,
      chair_unit_id: creature,
    )
  assert map.chair_holder(state:, chair_unit_id: creature)
    == Ok(map_support.unit(state:, connection: 1))
    as "the claim is held"
  // Its corpse timer ends it: the unit is gone from every player and its claim with it.
  let #(ended, gone) =
    spawns.creature_ended(state:, at_ms: 9000, watch: start.0)
  assert list.contains(spawns.player_sends(gone), #(
    1,
    "Gone " <> int.to_string(creature),
  ))
  assert map.chair_holder(state: ended, chair_unit_id: creature) == Error(Nil)
    as "a creature that ends frees its claim, so a claim that is in flight finds none"
  let #(_, late) =
    spawns.claim_chair(
      state: ended,
      at_ms: 9100,
      connection: 2,
      chair_unit_id: creature,
    )
  assert spawns.player_sends(late) == [#(2, refused(creature))]
    as "a claim for the ended creature that was in flight is refused"
  assert support.logs_of(step: late, level: LogError) == []
  // A creature that expires and starts again under the same unit id is a new chair.
  let #(state, _) = spawns.started(at: [0.0])
  let #(state, _) = spawns.join(state:, at_ms: 6000, connection: 1, x: 0.0)
  let #(state, _) = spawns.join(state:, at_ms: 6100, connection: 2, x: 10.0)
  let #(creature, life) = spawns.creature_of(state:, spawn: 1)
  let #(state, _) =
    spawns.claim_chair(
      state:,
      at_ms: 8000,
      connection: 1,
      chair_unit_id: creature,
    )
  let #(state, _) =
    spawns.expired(state:, at_ms: 9000, unit_id: creature, life:)
  assert map.chair_holder(state:, chair_unit_id: creature) == Error(Nil)
    as "a creature that expires frees its claim: it removed its unit from every viewer"
}
