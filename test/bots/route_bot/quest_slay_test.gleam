//// The route bot's slay for a quest (`bots/tutorial_bot`), run by the bot over a scripted
//// peer, and its plan for a goal whose linked creatures are both pressed and fought
//// (`bots/quest_plan`). Expected values come from these places.
//// - Quest2 7184: QuestObjective 13169 (slot 1) asks for 15 Dune Roans (Creature2 34760), of
////   which the Malgrave place file stands 12. A played run stopped at 12 of 15, and with one
////   respawn's wait it completed the quest.
//// - A respawn's wait is 60 s of the server's time, as a hunt's.
//// - Quest2 7388: QuestObjective 13607 (slot 0) is linked by the Scorchblooms 36061, 36067
////   and 37277 (activate spell 448, cast in the creature's own 1000 ms) and by the Fangstems
////   35987, 62094 and 62111.

import bots/aside_kind
import bots/quest_plan.{PressElseSlay, Way}
import bots/route_bot/bot_state
import bots/socket_read
import bots/tutorial_bot_test.{type PeerRun, Watching}
import genesis_prime/platform/socket/frame.{type Frame}
import gleam/erlang/process
import gleam/list
import gleam/option.{None}
import support/already_there
import support/quest_plan_support
import support/tutorial_bot_support
import tools/owned_test

const roan = 34_760

const roans_quest = 7184

const flowers_quest = 7388

const fangstem = 35_987

const unit = 0x2400

const attack = 0x009A

const respawn_ms = 60_000

pub fn a_quests_slay_waits_one_respawn_before_it_finds_no_creature_test() -> Nil {
  use <- owned_test.run(60_000)
  // No Dune Roan stands until the bot has let a respawn pass.
  let peer = tutorial_bot_support.scripted_peer(limit: socket_read.Open)
  tutorial_bot_test.pongs(peer:, presses: 1)
  let waited = process.new_subject()
  let stands = process.new_subject()
  process.send(stands, Nil)
  let run =
    one_action(
      peer:,
      quest: roans_quest,
      entry: quest_plan_support.holding_at(
        quest: roans_quest,
        slot: 1,
        progress: 0,
      ),
      passing: fn(ms) {
        case ms == respawn_ms {
          True -> process.send(waited, Nil)
          False -> Nil
        }
      },
      answer: fn(sent) {
        let back =
          already_there.drained(
            from: waited,
            because: "the run's own advance counted itself, in this process",
          )
        let created = case back {
          [] -> []
          [_, ..] ->
            case
              already_there.drained(
                from: stands,
                because: "the test put it there, in this process",
              )
            {
              [] -> []
              [_, ..] ->
                tutorial_bot_support.standing_beside_the_player(
                  unit_id: unit,
                  creature_id: roan,
                )
            }
        }
        list.append(created, struck_down(sent, roans_quest, slot: 1))
      },
    )
  let assert tutorial_bot_test.Played(played) = run.ended
    as "the route ends in a played run"
  assert played.stopped == None
  assert played.aside == [] as "the quest is not set aside"
  assert waits(run) == 1 as "one respawn's wait"
  assert attacked(run) as "and then the kill"
}

pub fn a_quests_slay_that_finds_none_after_its_wait_is_set_aside_test() -> Nil {
  use <- owned_test.run(60_000)
  let run =
    one_action(
      peer: tutorial_bot_support.scripted_peer(limit: socket_read.Open),
      quest: roans_quest,
      entry: quest_plan_support.holding_at(
        quest: roans_quest,
        slot: 1,
        progress: 0,
      ),
      passing: fn(_) { Nil },
      answer: fn(_) { [] },
    )
  let assert tutorial_bot_test.Played(played) = run.ended
    as "the route ends in a played run"
  assert played.stopped == None
  assert list.map(played.aside, fn(aside) { #(aside.quest_id, aside.kind) })
    == [#(roans_quest, aside_kind.NoUnitStands)]
  assert waits(run) == 1 as "one wait, and no loop"
}

pub fn a_goal_with_pressed_and_fought_links_slays_when_no_bloom_is_left_test() -> Nil {
  use <- owned_test.run(60_000)
  let blooms =
    list.map([36_061, 36_067, 37_277], fn(creature) {
      Way(creature:, cast_ms: 1000)
    })
  assert quest_plan_support.plan_at(
      sources: sources(),
      quest: flowers_quest,
      slot: 0,
    )
    == PressElseSlay(flowers_quest, 0, blooms, [fangstem, 62_094, 62_111])
    as "the plan names both kinds"

  // No bloom stands, and one Fangstem does.
  let peer = tutorial_bot_support.scripted_peer(limit: socket_read.Open)
  tutorial_bot_test.pongs(peer:, presses: 1)
  let run =
    one_action(
      peer:,
      quest: flowers_quest,
      entry: list.append(
        quest_plan_support.holding_at(
          quest: flowers_quest,
          slot: 0,
          progress: 0,
        ),
        tutorial_bot_support.standing_beside_the_player(
          unit_id: unit,
          creature_id: fangstem,
        ),
      ),
      passing: fn(_) { Nil },
      answer: struck_down(_, flowers_quest, slot: 0),
    )
  let assert tutorial_bot_test.Played(played) = run.ended
    as "the route ends in a played run"
  assert played.stopped == None
  assert played.aside == []
  assert attacked(run) as "the Fangstem is struck"
}

fn sources() -> quest_plan.Sources {
  quest_plan_support.malgrave_sources(
    faction: quest_plan_support.exile,
    spawned: [roan, fangstem],
  )
}

/// A route that takes one action of its plan and ends, for a Medic of level 45 who holds
/// the quest as `entry` tells it.
fn one_action(
  peer peer: tutorial_bot_support.Peer,
  quest quest: Int,
  entry entry: List(Frame),
  passing passing: fn(Int) -> Nil,
  answer answer: fn(List(Frame)) -> List(Frame),
) -> PeerRun {
  let turns = process.new_subject()
  process.send(turns, Nil)
  let #(run, _) =
    tutorial_bot_test.route_run_at(
      level: 45,
      peer:,
      entry: list.append(
        tutorial_bot_support.entry_with(
          quest_id: quest,
          bag: tutorial_bot_support.medic_bag,
        ),
        entry,
      ),
      sources: sources(),
      turn: fn(_) {
        case
          already_there.drained(
            from: turns,
            because: "the test put it there, in this process",
          )
        {
          [] -> bot_state.EndRoute
          [_, ..] -> bot_state.PlayQuest
        }
      },
      moved: fn(_, _) { None },
      watching: Watching(..tutorial_bot_test.raw_socket(), passing:),
      answer:,
    )
  run
}

/// What the server writes for the bot's attack: its go, the unit's death and the goal's count.
fn struck_down(sent: List(Frame), quest: Int, slot slot: Int) -> List(Frame) {
  case list.any(sent, fn(frame) { frame.message_id == attack }) {
    True -> [
      tutorial_bot_test.go_of(cast_id: 90, units: [unit]),
      tutorial_bot_support.death(unit_id: unit, dead: 1),
      quest_plan_support.credited(quest:, slot:, progress: 1),
    ]
    False -> []
  }
}

fn waits(run: PeerRun) -> Int {
  list.count(run.advances, fn(ms) { ms == respawn_ms })
}

fn attacked(run: PeerRun) -> Bool {
  list.any(run.sent, fn(frame) { frame.message_id == attack })
}
