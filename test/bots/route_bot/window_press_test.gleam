//// The route bot's press of a quest button whose spell opens a window at the client
//// (`presses.use_tool`, `presses.use_tool_alone`), run by the bot over a scripted peer.
//// Expected values come from these places.
//// - A cast of castMethod 5 opens the window its Spell4Base's clientSideInteractionId names,
////   at the 0x7fd, and none with an id of 0 (`opcode.0x7fd.csi`). The client answers it with
////   0x805: 3 as it begins, then one of 0, 1 or 2, naming the server's cast and the base plus
////   1 (`opcode.0x805.fields`). The server's go waits for the 1.
//// - Quest2 6330 slot 2 is Spell4 33294 (Spell4Base 19290, castMethod 5,
////   clientSideInteractionId 285). Its rows are not in the fixture, so each tool here stands
////   in for it with those two cells on its own base: Spell4 35424 of quest 6805, pressed with
////   no target (Spell4Base 21120), Spell4 28447 of quest 5041, pressed at a unit (14929), and
////   Spell4 43164 of quest 8604, which asks for a wounded unit (27343).

import bots/route_bot/stops
import bots/socket_read
import bots/tutorial_bot_test.{type PeerRun, type Watching, Played}
import genesis_prime/data/message/client_side_interaction_result.{
  ClientSideInteractionResult,
}
import genesis_prime/data/message/interaction_result
import genesis_prime/platform/socket/frame.{type Frame}
import gleam/erlang/process
import gleam/list
import gleam/option.{Some}
import gleam/string
import support/planted_table.{Integer}
import support/quest_plan_support
import support/tutorial_bot_support
import tools/owned_test

/// A quest whose tool's button a run presses: the spell, its base, and what stands.
type Tool {
  Tool(quest: Int, spell4_id: Int, spell4_base_id: Int, units: List(Frame))
}

fn with_no_target() -> Tool {
  Tool(quest: 6805, spell4_id: 35_424, spell4_base_id: 21_120, units: [])
}

fn at_a_unit() -> Tool {
  Tool(
    quest: 5041,
    spell4_id: 28_447,
    spell4_base_id: 14_929,
    units: tutorial_bot_support.standing_beside_the_player(
      unit_id: 0x2001,
      creature_id: 19_895,
    ),
  )
}

fn at_a_wounded_unit() -> Tool {
  Tool(
    quest: 8604,
    spell4_id: 43_164,
    spell4_base_id: 27_343,
    units: tutorial_bot_support.protector(
      unit_id: 0x2500,
      health: 1000,
      x: 4600.65,
    ),
  )
}

/// The cells of Spell4Base 19290 that make a cast open a window.
const window = [
  #("castMethod", Integer(5)),
  #("clientSideInteractionId", Integer(285)),
]

/// A run of the tool's quest, with `cells` on the base of its
/// spell. The server confirms each press as its cast 70 and writes `pressed` after it, writes
/// `yes` to a 0x805 with result 1, and writes `other` to the rest of what the bot sends.
fn run(
  tool tool: Tool,
  name name: String,
  cells cells: List(#(String, planted_table.Cell)),
  peer peer: tutorial_bot_support.Peer,
  watching watching: Watching,
  pressed pressed: List(Frame),
  yes yes: List(Frame),
  other other: fn(List(Frame)) -> List(Frame),
) -> PeerRun {
  let #(run, _) =
    tutorial_bot_test.route_run(
      peer:,
      entry: tutorial_bot_test.ready_entry([
        quest_plan_support.told(quest: tool.quest, state: 1),
        ..tool.units
      ]),
      sources: tutorial_bot_support.wilds_sources(
        name: "window_press_" <> name,
        edits: [#("Spell4Base", tool.spell4_base_id, cells)],
        spawned: [19_895, 41_884],
      ),
      turn: tutorial_bot_test.quests_only,
      watching:,
      answer: fn(sent) {
        let confirmed =
          list.flat_map(tutorial_bot_support.tool_messages(sent:), fn(press) {
            [
              tutorial_bot_support.confirmed_press(
                client_cast_id: press.client_cast_id,
                spell4_id: tool.spell4_id,
              ),
              ..pressed
            ]
          })
        let answered = case tutorial_bot_test.yeses_in(sent) {
          0 -> []
          _ -> yes
        }
        list.flatten([other(sent), confirmed, answered])
      },
    )
  run
}

/// The go's count of slot 0, with the quest told achieved, so that the run ends there.
fn credit(tool: Tool) -> List(Frame) {
  [
    quest_plan_support.credited(quest: tool.quest, slot: 0, progress: 1),
    quest_plan_support.told(quest: tool.quest, state: 3),
  ]
}

/// A run of the tool against a server that holds the go of its cast until the window's yes.
fn run_to_the_yes(
  tool tool: Tool,
  name name: String,
  yes yes: List(Frame),
) -> PeerRun {
  run(
    tool:,
    name:,
    cells: window,
    peer: tutorial_bot_support.scripted_peer(limit: socket_read.Open),
    watching: tutorial_bot_test.unwatched(),
    pressed: [],
    yes:,
    other: fn(_) { [] },
  )
}

/// The bot sent the client's two answers to the window of the tool's cast, and its slot was
/// credited with no quest set aside.
fn answered_the_window(run run: PeerRun, tool tool: Tool) -> Nil {
  let answers =
    tutorial_bot_test.sent_of(
      run:,
      id: client_side_interaction_result.message_id,
    )
    |> list.map(fn(frame) { client_side_interaction_result.decode(frame.body) })
  let answer = fn(result) {
    Ok(ClientSideInteractionResult(
      cast_id: 70,
      result:,
      spell4_base_id_plus_one: tool.spell4_base_id + 1,
    ))
  }
  assert answers
    == [
      answer(interaction_result.Started),
      answer(interaction_result.Succeeded),
    ]
    as { "the 0x805 the bot sent: " <> string.inspect(#(answers, run.ended)) }
  let assert Played(played) = run.ended as string.inspect(run.ended)
  assert played.aside == [] as string.inspect(played.aside)
}

pub fn a_press_with_no_target_answers_the_window_its_cast_opens_test() -> Nil {
  use <- owned_test.run(60_000)
  let tool = with_no_target()
  run_to_the_yes(tool:, name: "no_target", yes: credit(tool))
  |> answered_the_window(tool:)
}

pub fn a_press_at_a_unit_answers_the_window_its_cast_opens_test() -> Nil {
  use <- owned_test.run(60_000)
  let tool = at_a_unit()
  run_to_the_yes(tool:, name: "at_a_unit", yes: credit(tool))
  |> answered_the_window(tool:)
}

/// What the server writes to the strikes among the messages, counted in `struck`: the first
/// leaves the unit at half health and the next kills it.
fn wounding_strikes(
  sent sent: List(Frame),
  struck struck: process.Subject(Nil),
) -> List(Frame) {
  use frame <- list.flat_map(list.filter(sent, is_strike))
  let health = case tutorial_bot_support.count(of: struck) {
    0 -> 500
    _ -> 0
  }
  process.send(struck, Nil)
  tutorial_bot_support.strike_leaving(frame:, unit_id: 0x2500, health:)
}

fn is_strike(frame: Frame) -> Bool {
  frame.message_id == 0x009A
}

pub fn a_wounded_press_answers_the_window_its_cast_opens_test() -> Nil {
  use <- owned_test.run(60_000)
  // The first strike leaves the unit at half health, where the tool takes it, and the next
  // one kills it. The count comes only to the yes.
  let tool = at_a_wounded_unit()
  let peer = tutorial_bot_support.scripted_peer(limit: socket_read.Open)
  tutorial_bot_test.pongs(peer:, presses: 60)
  let struck = process.new_subject()
  run(
    tool:,
    name: "wounded",
    cells: window,
    peer:,
    watching: tutorial_bot_test.raw_socket(),
    pressed: [],
    yes: credit(tool),
    other: fn(sent) { wounding_strikes(sent:, struck:) },
  )
  |> answered_the_window(tool:)
}

pub fn a_button_whose_spell_opens_no_window_sends_no_answer_test() -> Nil {
  use <- owned_test.run(60_000)
  let rows = [
    #("castMethod 0", "method_0", [#("clientSideInteractionId", Integer(285))]),
    #("castMethod 5 with interaction id 0", "id_0", [
      #("castMethod", Integer(5)),
    ]),
  ]
  use #(reason, name, cells) <- list.each(rows)
  let tool = with_no_target()
  let run =
    run(
      tool:,
      name:,
      cells:,
      peer: tutorial_bot_support.scripted_peer(limit: socket_read.Open),
      watching: tutorial_bot_test.unwatched(),
      // The server's go waits for no answer.
      pressed: credit(tool),
      yes: [],
      other: fn(_) { [] },
    )
  assert tutorial_bot_test.sent_of(
      run:,
      id: client_side_interaction_result.message_id,
    )
    == []
    as reason
  let assert Played(played) = run.ended as string.inspect(run.ended)
  assert played.aside == []
    as { reason <> ": " <> string.inspect(played.aside) }
}

pub fn a_bot_that_dies_in_a_buttons_window_names_its_death_test() -> Nil {
  use <- owned_test.run(60_000)
  let tool = with_no_target()
  let run =
    run_to_the_yes(tool:, name: "dies", yes: [
      tutorial_bot_support.death(
        unit_id: tutorial_bot_test.exile_unit(),
        dead: 1,
      ),
    ])
  let assert Played(played) = run.ended
  let assert Some(stops.StuckAfterTheLanding(reason:, ..)) = played.stopped
    as string.inspect(played.aside)
  assert string.contains(
    reason,
    "the bot's own unit died (0x88c) in the interaction",
  )
    as reason
}
