//// A kill script on a running game connection: the kill of a creature of the reward pane of a
//// type 5 objective in the kill table counts for it, as an ordinary kill does, and the client
//// is told. Expected values come from these places.
//// - `opcode.0x361`: quest id (15 bits), objective index (32) and progress (32), written by the
////   widths of the client's reader (`message_support.packed`), not by our codec.
//// - `opcode.0x35c`: quest id (15), state (32) and objective id (32); state 2 is Achieved, and
////   objective id 0 leaves the quest's objectives as they are.
//// - `opcode.0x1ac`: the kill's experience, written before its objective progress.
//// - `QuestObjective.type.5`: nothing the client sends completes a type 5 objective, so a quest
////   whose objective is a kill script sends no 0x361 on accept, and one 0x361 for the kill.
////
//// The client's rows in the fixture (`table_rows -- Quest2 5895`, `QuestObjective 8866 8936`,
//// `TargetGroup 5256`): quest 5895 has objective 8866 (type 5, count 1, flags 0x14, reward pane
//// 5256 = Creature2 26037, the scientist) and 8936 (type 2, Creature2 26042, flags 7, closed
//// until 8866 is done). Creature2 26206 receives the quest.
////
//// "I Shall Call Her..." (the fixture's big_mama and quest_buttons topics): quests 7668 and
//// 8058 each ask to use a handle, a barrel and a trigger once and twelve loads of ammunition
//// (Creature2 38715, 38720, 38722, 38902 and 40241 to 40244, objects of activate Spell4 1817
//// that link the quest's goals 0 to 3), then to kill ten of TargetGroup 12709 (goal 4, the
//// kill table's 14232 and 14583). Quest2 flags 8 hands each in over the communicator, which
//// the client allows when a creature that receives the quest (7668: Creature2 38705 of
//// faction 170; 8058: 40166 of faction 171) is not Hostile to the player. The units stand at
//// a marker of the kill goal, WorldLocation2 30702 and 32627.

import character/experience_support
import genesis_prime/character/quest/objective
import genesis_prime/connection/connection as game_connection
import genesis_prime/connection/state as connection_state
import genesis_prime/data/message/cast_activate.{CastActivate}
import genesis_prime/data/message/quest_turn_in.{QuestTurnIn} as quest_turn_in_message
import genesis_prime/platform/socket/exchange.{FromStore} as _
import genesis_prime/platform/step/step.{type ConnectionStep}
import genesis_prime/platform/store/store.{Character}
import genesis_prime/shared/creature/creature_combat
import genesis_prime/unit/exchange.{type Request}
import gleam/int
import gleam/list
import gleam/option.{Some}
import gleam/set
import support/game_connection_support as connection_support
import support/message_support
import support/quest_plan_support
import support/quest_support
import tools/owned_test

const the_scientist = 26_037

/// The creature quest 5895's second objective names.
const the_scientist_s_assistant = 26_042

const a_beast = 73_464

fn progress_frame(
  index index: Int,
  progress progress: Int,
) -> #(Int, BitArray) {
  message_support.quest_progress_frame(quest: 5895, index:, progress:)
}

fn state_frame(state state: Int) -> #(Int, BitArray) {
  message_support.quest_state_frame(quest: 5895, state:)
}

/// The ids and bodies the step writes to the client, in order.
fn written(taken taken: ConnectionStep(Request)) -> List(#(Int, BitArray)) {
  connection_support.written_pairs(taken:)
}

/// What the step tells of quests: its 0x361 and 0x35c frames.
fn quest_frames(
  taken taken: ConnectionStep(Request),
) -> List(#(Int, BitArray)) {
  list.filter(written(taken:), fn(frame) {
    frame.0 == 0x0361 || frame.0 == 0x035C
  })
}

/// The tests' settings with these objectives in the kill table.
fn killing(kills kills: List(Int)) -> connection_state.Settings {
  connection_state.Settings(
    ..connection_support.settings(),
    script_rows: objective.ScriptRows(
      ..objective.no_rows(),
      kills: set.from_list(kills),
    ),
  )
}

pub fn a_kill_of_the_scientist_sends_the_type_5_kill_objectives_progress_and_achieved_test() -> Nil {
  use <- owned_test.run(10_000)
  let quest = quest_support.accepted(quest_id: 5895, progress: [0, 0])
  // Without the kill table the objective is a stand-in, done when the quest is accepted, so
  // the scientist's kill finds it done and counts nothing: the rule this step replaces.
  let #(state, _) =
    connection_support.entered_with_quests_in(
      settings: killing(kills: []),
      quests: [quest],
    )
  let #(_, standing_in) =
    experience_support.credited(state:, creature_id: the_scientist, level: 1)
  assert quest_frames(taken: standing_in) == []
    as "a stand-in objective is done at accept, so its kill sends no progress"

  let #(state, entry) =
    connection_support.entered_with_quests_in(
      settings: killing(kills: [8866]),
      quests: [quest],
    )
  assert quest_frames(taken: entry) == []
    as "with objective 8866 in the kill table the entry sends no 0x361: the stand-in no longer completes the kill"

  let #(state, stranger) =
    experience_support.credited(state:, creature_id: a_beast, level: 1)
  assert list.map(written(taken: stranger), fn(frame) { frame.0 })
    == [0x01AC, 0x07F2, 0x0262]
    as "the kill of a creature outside the pane tells the experience, its money's notify and pickup unit, and nothing of the objective, and the settle after it completes nothing"

  let #(state, killed) =
    experience_support.credited(state:, creature_id: the_scientist, level: 1)
  assert list.map(written(taken: killed), fn(frame) { frame.0 })
    == [0x01AC, 0x0361, 0x07F2, 0x0262]
    as "the experience is written first, then the objective's progress: objective 8936 still waits, so the quest is not Achieved; the kill's money, its notify and pickup unit, comes last"
  assert quest_frames(taken: killed) == [progress_frame(index: 0, progress: 1)]
    as "opcode.0x361: objective 0 (8866) is at 1 of 1"

  let #(_, finished) =
    experience_support.credited(
      state:,
      creature_id: the_scientist_s_assistant,
      level: 1,
    )
  assert quest_frames(taken: finished)
    == [progress_frame(index: 1, progress: 1), state_frame(state: 2)]
    as "opcode.0x361 and opcode.0x35c: the second objective, a type 2 kill, is done and the quest is Achieved"
}

/// One side of "I Shall Call Her...": its quest, the player's Faction2 id, the marker of its
/// kill goal, and the objects its first four goals ask to use, with how often each goal asks.
type Side {
  Side(quest: Int, faction: Int, marker: Int, objects: List(#(Int, Int)))
}

/// A connection and the steps it has taken since the entry.
type Played {
  Played(state: game_connection.State, steps: List(ConnectionStep(Request)))
}

pub fn i_shall_call_her_is_played_to_its_hand_in_test() -> Nil {
  use <- owned_test.run(60_000)
  let settings =
    connection_state.Settings(
      ..connection_support.settings(),
      script_rows: quest_plan_support.scripts().rows,
      // Two ammunition units stand for a side, and the goals 14231 and 14582 count twelve.
      reused_unit_objectives: set.from_list([14_231, 14_582]),
    )
  list.each(
    [
      Side(quest: 7668, faction: 166, marker: 30_702, objects: [
        #(38_715, 1),
        #(38_720, 1),
        #(38_722, 1),
        #(38_902, 12),
      ]),
      Side(quest: 8058, faction: 167, marker: 32_627, objects: [
        #(40_241, 1),
        #(40_242, 1),
        #(40_243, 1),
        #(40_244, 12),
      ]),
    ],
    played_to_its_hand_in(_, settings),
  )
}

fn played_to_its_hand_in(
  side: Side,
  settings: connection_state.Settings,
) -> Nil {
  let name = "Quest2 " <> int.to_string(side.quest)
  let place = quest_plan_support.place_of(side.marker)
  let #(state, _) =
    connection_support.entered_under(
      settings:,
      character: Character(
        ..connection_support.world_character(),
        faction_id: side.faction,
        level: 46,
        place: Some(place),
      ),
      quests: [
        quest_support.accepted(quest_id: side.quest, progress: [0, 0, 0, 0, 0]),
      ],
    )

  // The four goals before the kills: one object each, and the ammunition is used twelve times.
  let objects =
    list.index_map(side.objects, fn(goal, n) { #(100 + n, goal.0, goal.1) })
  let state =
    list.fold(objects, state, fn(state, object) {
      let #(unit_id, creature_id, _) = object
      connection_support.feed(
        state:,
        event: connection_support.creature_appears(
          unit_id:,
          creature_id:,
          display_info_id: 25_000,
          outfit_info_id: 0,
          hit_radius: 1.0,
          place:,
          hostile_to: creature_combat.Hostile(exile: False, dominion: False),
        ),
      ).0
    })
  let presses =
    list.flat_map(objects, fn(object) { list.repeat(object.0, object.2) })
  let used =
    list.index_fold(presses, Played(state:, steps: []), fn(played, unit_id, n) {
      let assert Ok(press) =
        cast_activate.encode(CastActivate(
          client_cast_id: n + 1,
          target_unit_id: unit_id,
        ))
        as "the press fits the message"
      let ms = 10_000 * { n + 1 }
      let #(state, pressed) =
        connection_support.at(
          state: played.state,
          ms:,
          event: step.OwnEvent(
            step.Read(connection_support.world_message(
              message_id: cast_activate.message_id,
              body: press,
            )),
          ),
        )
      let #(state, cast) =
        connection_support.casts_run(
          state:,
          pending: connection_support.cast_timers(steps: [pressed], ms:),
          until_ms: ms + 5000,
          steps: [],
        )
      Played(state:, steps: list.flatten([played.steps, [pressed], cast]))
    })
  let frame = fn(index, progress) {
    message_support.quest_progress_frame(quest: side.quest, index:, progress:)
  }
  let twelve = [1, 2, 3, 4, 5, 6, 7, 8, 9, 10, 11, 12]
  assert list.flat_map(used.steps, quest_frames)
    == [frame(0, 1), frame(1, 1), frame(2, 1), ..list.map(twelve, frame(3, _))]
    as { name <> ": each use counts for its goal" }

  // Ten kills, of a creature of group 12708 and of one only group 12719 holds, in turn.
  let ten = list.take(twelve, 10)
  let killed =
    list.fold(ten, Played(state: used.state, steps: []), fn(played, n) {
      let creature_id = case n % 2 {
        0 -> 62_182
        _ -> 37_962
      }
      let #(state, taken) =
        experience_support.credited(
          state: played.state,
          creature_id:,
          level: 46,
        )
      Played(state:, steps: list.append(played.steps, [taken]))
    })
  assert list.flat_map(killed.steps, quest_frames)
    == list.append(list.map(ten, frame(4, _)), [
      message_support.quest_state_frame(quest: side.quest, state: 2),
    ])
    as { name <> ": each kill counts one, and the tenth finishes the quest" }

  let assert Ok(turn_in) =
    quest_turn_in_message.encode(QuestTurnIn(
      quest_id: side.quest,
      reward_id: 0,
      by_communicator: 1,
    ))
    as "the hand-in fits the message"
  let #(state, asked) =
    connection_support.read(
      state: killed.state,
      bytes: connection_support.world_message(
        message_id: quest_turn_in_message.message_id,
        body: turn_in,
      ),
    )
  // The turn-in asks the store; the frames follow its answer.
  let #(_, answered) =
    connection_support.answer(
      state:,
      taken: asked,
      outcome: step.Answer(
        FromStore(
          store.ForItems(
            store.TurnedIn(credits: 0, made: [], account_currencies: []),
          ),
        ),
      ),
    )
  assert list.contains(
    list.flat_map([asked, answered], quest_frames),
    message_support.quest_state_frame(quest: side.quest, state: 3),
  )
    as { name <> ": the quest is handed in over the communicator" }
}
