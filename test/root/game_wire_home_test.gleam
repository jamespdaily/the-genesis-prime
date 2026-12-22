//// "Housing of the Future" on the whole server, the flow a real client walks to a home: the
//// call, the accept, the four displays and the hologram, the plot, the hand-in by
//// communicator and a relog on the plot. Expected values come from these places.
//// - Quest2 9160: flags 2097164 (0x4 accept and 0x8 turn-in by communicator), level 14.
////   Its objectives in slot order: 16550, 17643, 17920 (type 14: the four displays of
////   TargetGroup 8966, Creature2 54400, 54401, 54403 and 54404) and 18082 (type 12: the
////   hologram, Creature2 26350). Quest2Reward 5950 is item 41984.
//// - Creature2 54400: activateSpellMaxRange 3.0 and activateSpellCastTime 1000, as the other
////   displays. Creature2 26350: activateSpellCastTime 1000.
//// - The places of the displays, the hologram and Creature2 59724 are the world database's
////   spawn rows (`test/fixture/world_data_home`).
//// - HousingPropertyInfo 35's place, WorldLocation2 17419: World 1229 at 1573.51, -707.93,
////   1322.66.
//// - `opcode.0x10e`: the housing message of an owner, sent when the home is granted and at
////   every entry after it.
//// Every wait is for bytes the server writes, with a deadline a passing test never reaches.

import bots/bot_frames
import bots/game_client.{type Game}
import bots/quest_bot
import genesis_prime/data/message/quest_objective_progress.{
  QuestObjectiveProgress,
}
import genesis_prime/data/message/quest_state
import genesis_prime/data/message/quest_turn_in.{QuestTurnIn}
import genesis_prime/data/message/unit_create_static
import genesis_prime/platform/socket/frame.{type Frame}
import gleam/int
import gleam/list
import pog
import support/character_support
import support/character_tables
import support/driven_time
import support/game_wire_support.{await_settled, players_placed, read_settled}
import support/login_support
import tools/owned_test

const exile_quest = 9160

/// Creature2 26350, the Protostar housing hologram.
const hologram = 26_350

/// The world database's spawn rows of the quest's four displays, in the order they are used.
const displays = [
  #(54_400, #(4078.783, -818.9699, -1653.37)),
  #(54_401, #(4066.41, -818.9699, -1613.534)),
  #(54_403, #(4093.528, -818.9697, -1629.719)),
  #(54_404, #(4051.468, -818.9697, -1637.125)),
]

/// Beside the hologram: where Creature2 59724 stands.
const beside_the_hologram = #(4047.499, -820.8616, -1696.964)

/// WorldLocation2 17419, HousingPropertyInfo 35's place in World 1229.
const skyplot_entry = #(1573.510009765625, -707.93359375, 1322.6600341796875)

/// The activateSpellCastTime of the displays and of the hologram.
const use_ms = 1000

/// Longer than the global cooldown the displays' activate spell (Spell4 1388) starts, so that
/// the next use is not refused for it.
const between_uses_ms = 2000

/// How many of the frames are of the message.
fn count_of(frames frames: List(Frame), message_id message_id: Int) -> Int {
  list.count(frames, fn(frame) { frame.message_id == message_id })
}

/// The unit id of the one static object of the Creature2 id that the frames create: the
/// hologram and the displays are spawns of entity type 10.
fn unit_of(frames frames: List(Frame), creature_id creature_id: Int) -> Int {
  let assert [unit_id, ..] =
    list.filter_map(frames, fn(frame) {
      case frame.message_id == 0x0262, unit_create_static.decode(frame.body) {
        True, Ok(object) if object.creature_id == creature_id ->
          Ok(object.unit_id)
        _, _ -> Error(Nil)
      }
    })
    |> list.unique
    as "the client is shown the one spawn of the creature"
  unit_id
}

/// Uses the unit and lets the use's cast run out: what the server wrote by then.
fn used(
  time time: driven_time.Time,
  game game: Game,
  have have: BitArray,
  client_cast_id client_cast_id: Int,
  unit_id unit_id: Int,
) -> #(List(Frame), BitArray) {
  let read = fn(game, have) { read_settled(time:, game:, have:) }
  let #(pressed, have) =
    quest_bot.activate(game:, have:, read:, client_cast_id:, unit_id:)
  driven_time.advance(time:, ms: use_ms)
  let #(went, have) = read_settled(time:, game:, have:)
  #(list.append(pressed.frames, went), have)
}

/// The 0x0361 messages among the frames for the objective at the index.
fn progress_of(
  frames frames: List(Frame),
  objective_index objective_index: Int,
) -> List(Int) {
  list.filter_map(frames, fn(frame) {
    case frame.message_id == quest_objective_progress.message_id {
      False -> Error(Nil)
      True ->
        case quest_objective_progress.decode(frame.body) {
          Ok(QuestObjectiveProgress(objective_index: index, progress:, ..))
            if index == objective_index
          -> Ok(progress)
          _ -> Error(Nil)
        }
    }
  })
}

// Whole server: no test walks a client's flow from the communicator's call to a home; the call, the accept, the grant in the store, the five uses, the move to the plot, the hand-in and the relog cross the connection, the store, the unit and two maps
pub fn a_real_client_earns_a_home_visits_it_and_hands_the_quest_in_test() -> Nil {
  use <- owned_test.run(60_000)
  let time = driven_time.new()
  let started =
    game_wire_support.world_on(
      folder: "test/fixture/world_data_home",
      tables: character_tables.shared(),
      time:,
      tutorial: False,
    )
  let pool = pog.named_connection(started.settings.pool.pool_name)
  let #(game, character) =
    game_wire_support.new_player_at_level(
      started:,
      number: 1,
      character_name: "Zed Qu",
      class_id: 4,
      level: 14,
    )
  let assert Ok(_) =
    pog.query("update character set faction_id = 167 where character_id = $1")
    |> pog.parameter(pog.int(character))
    |> pog.execute(pool)
    as "Quest2 9160 is the Exiles' (faction 167)"
  character_support.move_to(
    pool:,
    character_id: character,
    world_id: 51,
    world_zone_id: 122,
    position: beside_the_hologram,
  )
  game_wire_support.send_play(game:, character_id: character)
  let #(entered, have) =
    await_settled(
      time:,
      game:,
      have: <<>>,
      what: "the world entry",
      found: game_client.entry_ended,
    )
  assert count_of(frames: entered, message_id: 0x010E) == 0
    as "a new character holds no home"
  let read = fn(game, have) { read_settled(time:, game:, have:) }

  // The call and the accept: the home is granted while the player stands in the world.
  let #(_, have) = quest_bot.mention(game:, have:, read:, quest_id: exile_quest)
  let #(accepted, have) =
    quest_bot.accept(game:, have:, read:, quest_id: exile_quest)
  assert count_of(frames: accepted.frames, message_id: 0x010E) == 1
    as "opcode.0x10e: the accept grants the home and the client is told once"

  // The four displays, each from within its 3.0 range.
  let #(seen, _, have) =
    list.index_fold(displays, #(entered, 1, have), fn(walk, display, index) {
      let #(seen, client_cast_id, have) = walk
      let #(creature_id, at) = display
      game_client.move_to(
        game:,
        clock: 1000 * client_cast_id,
        x: at.0,
        y: at.1,
        z: at.2,
      )
      let #(moved, have) = read_settled(time:, game:, have:)
      driven_time.advance(time:, ms: between_uses_ms)
      let #(waited, have) = read_settled(time:, game:, have:)
      let seen = list.flatten([seen, moved, waited])
      let #(frames, have) =
        used(
          time:,
          game:,
          have:,
          client_cast_id:,
          unit_id: unit_of(frames: seen, creature_id:),
        )
      assert progress_of(frames:, objective_index: 2)
        == [int.bitwise_shift_left(1, index + 1) - 1]
        as "QuestObjective 17920 is a checklist: each display adds its bit to the mask"
      #(list.append(seen, frames), client_cast_id + 1, have)
    })

  // The hologram: its use counts objective 18082 and takes the owner to the plot.
  game_client.move_to(
    game:,
    clock: 10_000,
    x: beside_the_hologram.0,
    y: beside_the_hologram.1,
    z: beside_the_hologram.2,
  )
  let #(moved, have) = read_settled(time:, game:, have:)
  driven_time.advance(time:, ms: between_uses_ms)
  let #(waited, have) = read_settled(time:, game:, have:)
  let #(visited, have) =
    used(
      time:,
      game:,
      have:,
      client_cast_id: 5,
      unit_id: unit_of(
        frames: list.flatten([seen, moved, waited]),
        creature_id: hologram,
      ),
    )
  assert progress_of(frames: visited, objective_index: 3) == [1]
    as "QuestObjective 18082: the hologram's use counts"
  let assert [placed] = players_placed(frames: visited)
    as "the use takes the owner out of the map and into another"
  assert game_wire_support.is_near(left: placed, right: skyplot_entry)
    as "the owner stands at HousingPropertyInfo 35's place"

  // The hand-in by communicator, from the plot.
  let assert Ok(turn_in) =
    quest_turn_in.encode(QuestTurnIn(
      quest_id: exile_quest,
      reward_id: 5950,
      by_communicator: 1,
    ))
    as "the 0x35D encodes"
  game_client.send_world(
    game:,
    message_id: quest_turn_in.message_id,
    body: turn_in,
  )
  let #(handed_in, have) =
    await_settled(
      time:,
      game:,
      have:,
      what: "the quest's completion",
      found: fn(frames) {
        list.any(
          bot_frames.decoded(frames, quest_state.message_id, quest_state.decode),
          fn(told) { told.quest_id == exile_quest && told.state == 3 },
        )
      },
    )
  assert count_of(frames: handed_in, message_id: 0x0111) >= 1
    as "Quest2Reward 5950: the player holds the chosen item"

  // The relog: the character is still on their plot, with their home.
  let #(again, _) =
    game_client.camp_and_play(game:, have:, character_id: character)
  let assert [placed] = players_placed(frames: again)
    as "the entry places the player once"
  assert game_wire_support.is_near(left: placed, right: skyplot_entry)
    as "the player logs back in on the plot"
  assert count_of(frames: again, message_id: 0x010E) == 1
    as "opcode.0x10e: the home is held after the relog"
  game_client.close(game:)
  login_support.stop(started)
}
