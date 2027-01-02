//// The route bot's press under a state that refuses its spell, run by the bot over a
//// scripted peer: the wait before it (`moving.released`) and the press sent again after a
//// refusal. Expected values come from these places.
//// - The caster conditions of the four press spells here (Spell4 28447, 35424, 43164 and
////   51348) are Spell4CCConditions 1, whose mask holds Stun, Sleep, Polymorph, Fear,
////   Knockdown, Vulnerability, Disable, Knockback, Pull, PositionSwitch, Subdue,
////   DisableCinematic and AbilityRestriction, and not Disarm, Silence or Blind.
//// - A Starblight Triturator (Creature2 46470) puts Subdue for 7.5 s and Knockdown for 3 s
////   on the player in one strike (a recorded play of this server).
//// - A press under Subdue is refused with cast result 271 (`crowd_control.caster_result`).
//// - The 30 s the bot waits, the 3 presses it sends again and the 1 s before each are the
////   bot's own limits, guesses.

import bots/bot_frames
import bots/route_bot/stops
import bots/socket_read
import bots/tutorial_bot
import bots/tutorial_bot_test.{type PeerRun, Played, Watching}
import genesis_prime/data/message/cast_activate
import genesis_prime/data/message/cast_result
import genesis_prime/data/message/crowd_control_state.{
  type CrowdControlState, AbilityRestriction, Blind, Disable, DisableCinematic,
  Disarm, Fear, Knockback, Knockdown, Polymorph, PositionSwitch, Pull, Silence,
  Sleep, Stun, Subdue, Vulnerability,
}
import genesis_prime/platform/socket/frame.{type Frame}
import gleam/erlang/process
import gleam/int
import gleam/list
import gleam/option.{type Option, None, Some}
import gleam/string
import support/quest_plan_support
import support/tutorial_bot_support
import tools/owned_test

/// What the bot presses: a tool's button at a unit, with no target or at a unit to wound,
/// or a creature.
type Button {
  AtUnit
  NoTarget
  AtWounded
  OfCreature
}

const buttons = [AtUnit, NoTarget, AtWounded, OfCreature]

/// The quest, its slot, the spell and what stands for a button.
type Pressing {
  Pressing(quest: Int, slot: Int, spell4_id: Int, units: List(Frame))
}

fn pressing(button: Button) -> Pressing {
  case button {
    AtUnit ->
      Pressing(
        quest: 5041,
        slot: 0,
        spell4_id: 28_447,
        units: tutorial_bot_support.standing_beside_the_player(
          unit_id: 0x2001,
          creature_id: 19_895,
        ),
      )
    NoTarget -> Pressing(quest: 6805, slot: 0, spell4_id: 35_424, units: [])
    AtWounded ->
      Pressing(
        quest: 8604,
        slot: 0,
        spell4_id: 43_164,
        units: tutorial_bot_support.protector(
          unit_id: 0x2500,
          health: 1000,
          x: 4600.65,
        ),
      )
    // A Medical Refrigerator of quest 8848, whose activate spell opens a window.
    OfCreature ->
      Pressing(
        quest: 8848,
        slot: 1,
        spell4_id: 51_348,
        units: tutorial_bot_support.standing_beside_the_player(
          unit_id: 0x2001,
          creature_id: 51_176,
        ),
      )
  }
}

/// A state the server puts on the bot, and ends once the run's clock has moved `ends_after_ms`
/// past it; none for one it never ends.
type Hold {
  Hold(state: CrowdControlState, ends_after_ms: Option(Int))
}

fn held(state: CrowdControlState, ms: Int) -> Hold {
  Hold(state:, ends_after_ms: Some(ms))
}

/// What the server does with a press: counts it, or refuses it with a result and puts
/// states on the bot with the refusal.
type Verdict {
  Counts
  Refuses(result: Int, holding: List(Hold))
}

/// What the scripted server does: the states of the entry, those that land with the first
/// strike, and its answer to the nth press from 0.
type Scene {
  Scene(
    button: Button,
    at_entry: List(Hold),
    at_strike: List(Hold),
    verdict: fn(Int) -> Verdict,
  )
}

fn scene(button: Button) -> Scene {
  Scene(button:, at_entry: [], at_strike: [], verdict: fn(_) { Counts })
}

/// A press the server read: the clock's time, and the unit it named.
type Sent {
  Sent(at_ms: Int, unit_id: Int)
}

/// A state the server has put on: when, and its instance id.
type Landed {
  Landed(hold: Hold, at_ms: Int, instance_id: Int)
}

/// What one run left: the run, the presses in order, and when the first strike came.
type Ran {
  Ran(run: PeerRun, presses: List(Sent), struck_at_ms: Option(Int))
}

fn run(scene: Scene) -> Ran {
  let Pressing(quest:, slot:, spell4_id:, units:) = pressing(scene.button)
  let peer = tutorial_bot_support.scripted_peer(limit: socket_read.Open)
  tutorial_bot_test.pongs(peer:, presses: 200)
  let passed = process.new_subject()
  let presses = process.new_subject()
  let landed = process.new_subject()
  let struck = process.new_subject()
  let counted = process.new_subject()
  let waited = fn() { int.sum(tutorial_bot_support.recorded(in: passed)) }
  let put_on = fn(holds: List(Hold)) {
    list.map(holds, fn(hold) {
      let instance_id =
        list.length(tutorial_bot_support.recorded(in: landed)) + 1
      process.send(landed, Landed(hold:, at_ms: waited(), instance_id:))
      tutorial_bot_support.put_on_the_player(state: hold.state, instance_id:)
    })
  }
  let entry_holds = put_on(scene.at_entry)
  let count = fn() {
    process.send(counted, Nil)
    [
      quest_plan_support.credited(quest:, slot:, progress: 1),
      quest_plan_support.told(quest:, state: 3),
    ]
  }
  // The answer to a press of this client cast id at this unit.
  let pressed = fn(client_cast_id, unit_id) {
    let nth = list.length(tutorial_bot_support.recorded(in: presses))
    process.send(presses, Sent(at_ms: waited(), unit_id:))
    case scene.verdict(nth) {
      Refuses(result:, holding:) -> [
        tutorial_bot_support.refused_with(client_cast_id:, spell4_id:, result:),
        ..put_on(holding)
      ]
      Counts -> {
        let confirmed =
          tutorial_bot_support.confirmed_press(client_cast_id:, spell4_id:)
        case scene.button {
          // The creature's window is answered first, and the count follows the yes.
          OfCreature -> [confirmed]
          AtUnit | NoTarget | AtWounded -> [confirmed, ..count()]
        }
      }
    }
  }
  let answer = fn(sent: List(Frame)) {
    let buttons =
      list.flat_map(tutorial_bot_support.tool_messages(sent:), fn(press) {
        pressed(press.client_cast_id, press.target_unit_id)
      })
    let creatures =
      bot_frames.decoded(sent, cast_activate.message_id, cast_activate.decode)
      |> list.flat_map(fn(press) {
        pressed(press.client_cast_id, press.target_unit_id)
      })
    let yes = case tutorial_bot_test.yeses_in(sent) {
      0 -> []
      _ -> count()
    }
    let strikes =
      list.flat_map(sent, fn(frame) {
        case frame.message_id {
          0x009A -> {
            let first = tutorial_bot_support.recorded(in: struck) == []
            process.send(struck, waited())
            // Half health until the tool has counted, then the kill.
            let health = case tutorial_bot_support.recorded(in: counted) {
              [] -> 500
              _ -> 0
            }
            let holds = case first {
              True -> put_on(scene.at_strike)
              False -> []
            }
            list.append(
              tutorial_bot_support.strike_leaving(
                frame:,
                unit_id: 0x2500,
                health:,
              ),
              holds,
            )
          }
          _ -> []
        }
      })
    let ended =
      list.filter_map(tutorial_bot_support.recorded(in: landed), fn(one) {
        case one.hold.ends_after_ms {
          Some(ms) ->
            case waited() >= one.at_ms + ms {
              True ->
                Ok(tutorial_bot_support.ended_on_the_player(
                  state: one.hold.state,
                  instance_id: one.instance_id,
                ))
              False -> Error(Nil)
            }
          None -> Error(Nil)
        }
      })
    list.flatten([ended, buttons, creatures, yes, strikes])
  }
  let #(run, _) =
    tutorial_bot_test.route_run(
      peer:,
      entry: tutorial_bot_test.ready_entry(
        list.flatten([
          [quest_plan_support.told(quest:, state: 1)],
          units,
          entry_holds,
        ]),
      ),
      sources: tutorial_bot_support.wilds_sources(
        name: "held_press",
        edits: [],
        spawned: [19_895, 41_884, 51_176],
      ),
      turn: tutorial_bot_test.quests_only,
      watching: Watching(..tutorial_bot_test.raw_socket(), passing: fn(ms) {
        process.send(passed, ms)
      }),
      answer:,
    )
  Ran(
    run:,
    presses: tutorial_bot_support.recorded(in: presses),
    struck_at_ms: option.from_result(
      list.first(tutorial_bot_support.recorded(in: struck)),
    ),
  )
}

/// The run played to its end with no quest set aside.
fn counted(ran: Ran, reason: String) -> Nil {
  let assert Played(played) = ran.run.ended
    as { reason <> ": " <> string.inspect(ran.run.ended) }
  assert played.aside == []
    as { reason <> ": " <> string.inspect(played.aside) }
}

/// The one press of the run, which counted.
fn pressed_once(ran: Ran, reason: String) -> Sent {
  counted(ran, reason)
  let assert [press] = ran.presses
    as { reason <> ", the presses: " <> string.inspect(ran.presses) }
  press
}

/// A press at `ms`, or within one step of the bot's wait after it.
fn pressed_at(press: Sent, ms: Int, reason: String) -> Nil {
  assert press.at_ms >= ms && press.at_ms < ms + 250
    as { reason <> ": pressed at " <> int.to_string(press.at_ms) }
}

pub fn a_button_waits_until_the_server_ends_a_subdue_test() -> Nil {
  use <- owned_test.run(60_000)
  let ran =
    run(
      Scene(..scene(AtUnit), at_entry: [
        held(Knockdown, 3000),
        held(Subdue, 7500),
      ]),
    )
  pressed_at(pressed_once(ran, "Subdue"), 7500, "once the Subdue ended")
}

pub fn a_button_waits_out_every_state_its_spell_refuses_and_no_other_test() -> Nil {
  use <- owned_test.run(120_000)
  let refusing = [
    Stun,
    Sleep,
    Polymorph,
    Fear,
    Knockdown,
    Vulnerability,
    Disable,
    Knockback,
    Pull,
    PositionSwitch,
    Subdue,
    DisableCinematic,
    AbilityRestriction,
  ]
  let press = fn(state) {
    let ran = run(Scene(..scene(AtUnit), at_entry: [held(state, 5000)]))
    pressed_once(ran, string.inspect(state))
  }
  list.each(refusing, fn(state) {
    pressed_at(press(state), 5000, string.inspect(state))
  })
  list.each([Disarm, Silence, Blind], fn(state) {
    assert press(state).at_ms < 5000
      as { string.inspect(state) <> " does not hold the button" }
  })
}

pub fn a_button_with_no_target_waits_out_a_subdue_test() -> Nil {
  use <- owned_test.run(60_000)
  let ran = run(Scene(..scene(NoTarget), at_entry: [held(Subdue, 7500)]))
  pressed_at(pressed_once(ran, "no target"), 7500, "once the Subdue ended")
}

pub fn a_button_at_a_wounded_unit_waits_out_a_subdue_test() -> Nil {
  use <- owned_test.run(60_000)
  // The state lands with the strike that wounds the unit.
  let ran = run(Scene(..scene(AtWounded), at_strike: [held(Subdue, 7500)]))
  let press = pressed_once(ran, "wounded")
  let assert Some(struck_at_ms) = ran.struck_at_ms as "the unit was wounded"
  assert press.at_ms >= struck_at_ms + 7500
    as string.inspect(#(struck_at_ms, press))
}

pub fn a_press_of_a_creature_waits_out_a_subdue_test() -> Nil {
  use <- owned_test.run(60_000)
  let ran = run(Scene(..scene(OfCreature), at_entry: [held(Subdue, 7500)]))
  // The unit is found again once the state ends, so its own activate wait follows.
  let press = pressed_once(ran, "creature")
  assert press.at_ms >= 7500 as string.inspect(press)
}

/// The result of a press the server refuses a subdued caster (`crowd_control.caster_result`).
const refused_subdued = 271

pub fn a_press_refused_for_a_state_not_yet_heard_is_sent_again_test() -> Nil {
  use <- owned_test.run(120_000)
  use button <- list.each(buttons)
  let reason = string.inspect(button)
  let ran =
    run(
      Scene(..scene(button), verdict: fn(nth) {
        case nth {
          0 -> Refuses(result: refused_subdued, holding: [held(Subdue, 5000)])
          _ -> Counts
        }
      }),
    )
  counted(ran, reason)
  let assert [first, second] = ran.presses
    as { reason <> ", the presses: " <> string.inspect(ran.presses) }
  assert second.unit_id == first.unit_id
    as { reason <> ": the unit still counts" }
  assert second.at_ms >= first.at_ms + 5000
    as { reason <> ": " <> string.inspect(ran.presses) }
}

/// The quest set aside for the refusal with this result, after this many presses.
fn set_aside_after(ran: Ran, presses: Int, result: Int, reason: String) -> Nil {
  assert list.length(ran.presses) == presses
    as { reason <> ", the presses: " <> string.inspect(ran.presses) }
  let assert Played(played) = ran.run.ended
    as { reason <> ": " <> string.inspect(ran.run.ended) }
  let assert [aside] = played.aside
    as { reason <> ": " <> string.inspect(played.aside) }
  assert string.contains(
    aside.reason,
    "refused with result " <> int.to_string(result),
  )
    as { reason <> ": " <> aside.reason }
}

pub fn a_press_refused_for_a_state_each_time_ends_the_goal_test() -> Nil {
  use <- owned_test.run(120_000)
  use button <- list.each(buttons)
  run(
    Scene(..scene(button), verdict: fn(_) {
      Refuses(result: refused_subdued, holding: [])
    }),
  )
  |> set_aside_after(4, refused_subdued, string.inspect(button))
}

pub fn a_press_refused_for_another_reason_is_not_sent_again_test() -> Nil {
  use <- owned_test.run(120_000)
  use button <- list.each(buttons)
  let result = cast_result.to_value(cast_result.NoTarget)
  run(Scene(..scene(button), verdict: fn(_) { Refuses(result:, holding: []) }))
  |> set_aside_after(1, result, string.inspect(button))
}

pub fn a_state_that_outlasts_the_wait_names_itself_test() -> Nil {
  use <- owned_test.run(60_000)
  let ran =
    run(
      Scene(..scene(NoTarget), at_entry: [
        Hold(state: Subdue, ends_after_ms: None),
      ]),
    )
  let stop = stops.HeldTooLong(state: Subdue, waited_ms: 30_000)
  let assert Played(played) = ran.run.ended as string.inspect(ran.run.ended)
  assert played.stopped == Some(stop) as string.inspect(played)
  assert string.contains(stops.describe(stop:), "Subdue")
    as stops.describe(stop:)
  assert ran.presses == [] as "no press is sent while the state stays"
}

pub fn a_dead_bot_does_not_wait_to_press_test() -> Nil {
  use <- owned_test.run(60_000)
  // The bot dies at its entry, which ends its states, and is then told of a Subdue.
  let peer = tutorial_bot_support.scripted_peer(limit: socket_read.Open)
  let passed = process.new_subject()
  let presses = process.new_subject()
  let answer = fn(sent: List(Frame)) {
    bot_frames.decoded(sent, cast_activate.message_id, cast_activate.decode)
    |> list.each(fn(_) {
      process.send(presses, int.sum(tutorial_bot_support.recorded(in: passed)))
    })
    case list.any(sent, fn(frame) { frame.message_id == 0x0635 }) {
      True -> [
        tutorial_bot_support.put_on_the_player(state: Subdue, instance_id: 1),
      ]
      False -> []
    }
  }
  let entry =
    tutorial_bot_test.ready_entry(
      list.flatten([
        [
          quest_plan_support.told(quest: 8848, state: 1),
          tutorial_bot_support.death(unit_id: 1, dead: 1),
        ],
        pressing(OfCreature).units,
      ]),
    )
  let _ =
    tutorial_bot_test.run_playing_over_peer(
      spawns: None,
      peer:,
      sources: quest_plan_support.sources(),
      watching: Watching(
        ..tutorial_bot_test.unwatched(),
        socket_in_settled: False,
        passing: fn(ms) { process.send(passed, ms) },
      ),
      answer:,
      playing: fn(env) {
        tutorial_bot.play_press(
          game: peer.game,
          have: <<>>,
          entry:,
          env:,
          start_zone: tutorial_bot_support.start_zone(),
          creature: 51_176,
        )
      },
    )
  let assert [at_ms] = tutorial_bot_support.recorded(in: presses)
    as "the press is sent"
  assert at_ms < 30_000 as int.to_string(at_ms)
}
