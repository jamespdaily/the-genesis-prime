//// The desert plants of Farside on the whole server: a player breaks one plant of each kind
//// with an area ability, hands the quest in and takes the next. Expected values are the
//// client's rows (`test/fixture/client_topics/desert_plants.tsv`).
//// - Quest 7742 (Exile, Surveyor Oakhill 37905) and 7743 (Dominion, Surveyor Adellas 37907)
////   each ask 20 of two fruits, slot 0 from the Prickly Cactus (38681) and slot 1 from the
////   Valo Alera (38682). 7744 (Explorer Tanoga 37902) and 7745 (Explorer Bozim 37904) open
////   after them.
//// - The Warrior's Relentless Strikes (Spell4Base 18309, whose damage is Spell4 70033) strikes an area ahead
////   of the caster and names no target.
//// - `opcode.0x361`: quest id, objective index and progress. `opcode.0x35c`: quest id and
////   state; 1 is Accepted, 2 Achieved and 3 Completed.

import bots/bot_frames
import bots/game_client
import data/world/terrain_support
import genesis_prime
import genesis_prime/data/message/item_place.{ItemPlace}
import genesis_prime/data/message/quest_accept.{QuestAccept}
import genesis_prime/data/message/quest_objective_progress
import genesis_prime/data/message/quest_state
import genesis_prime/data/message/quest_turn_in.{QuestTurnIn}
import genesis_prime/platform/socket/frame.{type Frame}
import gleam/float
import gleam/int
import gleam/list
import gleam/string
import pog
import support/character_support
import support/character_tables
import support/content_support
import support/driven_time
import support/fixture_tables
import support/game_connection_support
import support/game_wire_support.{read_settled, send_play}
import support/login_support
import tools/owned_test

const world = 1421

const arid_sands = 2029

/// Where the player stands, facing along -x (yaw pi/2), and the plants 3 ahead of it.
const player_at = #(3984.0, -945.59, -1490.0)

const facing_the_plants = 1.5707964

const warrior = 1

const relentless_strikes = 18_309

const most_presses = 60

/// One side: its faction, its quest with the next, who takes it in and who gives the next.
type Side {
  Side(
    name: String,
    exile: Bool,
    quest_id: Int,
    next_id: Int,
    receiver: Int,
    receiver_look: #(Int, Int, Int),
    giver: Int,
    giver_look: #(Int, Int, Int),
  )
}

const exile =
  Side(
    name: "Exile",
    exile: True,
    quest_id: 7742,
    next_id: 7744,
    receiver: 37_905,
    receiver_look: #(27_945, 10_101, 171),
    giver: 37_902,
    giver_look: #(27_943, 9278, 171),
  )

const dominion =
  Side(
    name: "Dominion",
    exile: False,
    quest_id: 7743,
    next_id: 7745,
    receiver: 37_907,
    receiver_look: #(27_946, 10_104, 170),
    giver: 37_904,
    giver_look: #(27_944, 9361, 170),
  )

/// A stand as the place files write one: the entity type, the creature, its place beside the
/// player and its display, outfit and faction.
fn stand(
  entity_type entity_type: Int,
  creature creature: Int,
  x x: Float,
  z z: Float,
  look look: #(Int, Int, Int),
) -> String {
  let #(display, outfit, faction) = look
  let number = int.to_string
  "('client', "
  <> string.join(
    [
      number(entity_type),
      number(creature),
      number(world),
      number(arid_sands),
      float.to_string(x),
      float.to_string(player_at.1),
      float.to_string(z),
      "0.0",
      "0",
      "0",
      number(display),
      number(outfit),
      number(faction),
      number(faction),
      "0",
      "0",
      "null",
      "null",
      "false",
    ],
    ", ",
  )
  <> ")"
}

/// The server standing one plant of each kind ahead of the player and the side's two people
/// behind it.
fn server(
  time time: driven_time.Time,
  side side: Side,
) -> login_support.Started {
  let rows = [
    stand(5, 38_681, 3981.0, -1490.5, #(27_950, 0, 988)),
    stand(5, 38_682, 3981.0, -1489.5, #(21_968, 0, 988)),
    stand(0, side.receiver, 3986.0, -1489.0, side.receiver_look),
    stand(0, side.giver, 3986.0, -1491.0, side.giver_look),
  ]
  login_support.start_with(
    time:,
    change: game_wire_support.with_database_filled(
      fill: fn(_, database) {
        content_support.change(
          database:,
          sql: "insert into content.spawn (source, entity_type, creature_id, world_id, area_id, x, y, z, rotation_x, rotation_y, rotation_z, display_info_id, outfit_info_id, faction_id, base_faction_id, active_prop_id, world_socket_id, page_url, captured, facing_guess) values "
            <> string.join(rows, ", "),
        )
      },
      recorded: genesis_prime.load_migrations(),
      content: character_tables.content_tables(),
      terrain: terrain_support.flat_reader(),
      // The load's counted reward panes, as the server reads them.
      adjusted: game_wire_support.with_script_rows,
    ),
  )
}

/// The progress of each 0x361 of the quest among the frames, with its objective index.
fn progress_in(frames: List(Frame), quest_id: Int) -> List(#(Int, Int)) {
  bot_frames.decoded(
    frames,
    quest_objective_progress.message_id,
    quest_objective_progress.decode,
  )
  |> list.filter(fn(told) { told.quest_id == quest_id })
  |> list.map(fn(told) { #(told.objective_index, told.progress) })
}

/// The state of each 0x35c of the quest among the frames.
fn states_in(frames: List(Frame), quest_id: Int) -> List(Int) {
  bot_frames.decoded(frames, quest_state.message_id, quest_state.decode)
  |> list.filter(fn(told) { told.quest_id == quest_id })
  |> list.map(fn(told) { told.state })
}

/// The unit the frames created of the creature, a player's own client being shown it.
fn unit_of(frames: List(Frame), creature_id: Int) -> Int {
  let created =
    list.filter_map(frames, fn(frame) {
      case frame.message_id {
        0x0262 ->
          case game_client.created_unit(body: frame.body) {
            Ok(game_client.CreatureCreated(unit:))
              if unit.creature_id == creature_id
            -> Ok(unit.unit_id)
            _ -> Error(Nil)
          }
        _ -> Error(Nil)
      }
    })
  let assert [unit, ..] = created as "the player is shown the creature"
  unit
}

/// Presses the ability once a second until both fruits are counted, the frames read
/// so far with the rest.
fn pressed_until_counted(
  time time: driven_time.Time,
  game game: game_client.Game,
  have have: BitArray,
  quest_id quest_id: Int,
  press press: Int,
  read read: List(Frame),
) -> #(List(Frame), BitArray) {
  case list.length(progress_in(read, quest_id)) >= 2 {
    True -> #(read, have)
    False -> {
      assert press <= most_presses as "the plants break within the presses"
      game_client.press_ability(
        game:,
        client_cast_id: press,
        bag_index: game_connection_support.bag_index_of(
          tables: fixture_tables.shared(),
          class_id: warrior,
          level: 30,
          ability: relentless_strikes,
        ),
        target: 0,
      )
      let #(pressed, have) = read_settled(time:, game:, have:)
      driven_time.advance(time:, ms: 1500)
      let #(landed, have) = read_settled(time:, game:, have:)
      pressed_until_counted(
        time:,
        game:,
        have:,
        quest_id:,
        press: press + 1,
        read: list.flatten([read, pressed, landed]),
      )
    }
  }
}

fn played(side: Side) -> Nil {
  let time = driven_time.new()
  let started = server(time:, side:)
  let pool = pog.named_connection(started.settings.pool.pool_name)
  let #(game, character) =
    game_wire_support.new_player_at_level(
      started:,
      number: 1,
      character_name: "Zed Qu",
      class_id: warrior,
      level: 30,
    )
  case side.exile {
    True ->
      character_support.exile_at(
        pool:,
        character_id: character,
        world_id: world,
        world_zone_id: arid_sands,
        position: player_at,
      )
    False ->
      character_support.move_to(
        pool:,
        character_id: character,
        world_id: world,
        world_zone_id: arid_sands,
        position: player_at,
      )
  }
  let assert Ok(_) =
    pog.query("update character set rotation_yaw = $2 where character_id = $1")
    |> pog.parameter(pog.int(character))
    |> pog.parameter(pog.float(facing_the_plants))
    |> pog.execute(pool)
    as "the character faces the plants"
  let assert Ok(_) =
    pog.query(
      "insert into character_quest (character_id, quest_id, state, completed_at, placeholder_objective_id, tracked, done_mask, progress, quest_ms_left, objective_ms_left, kill_mask, used_objective, used_spawn) values ($1, $2, 1, null, 0, false, 0, '{19,19}', 0, '{0,0}', '{0,0,0,0,0,0}', '{}', '{}')",
    )
    |> pog.parameter(pog.int(character))
    |> pog.parameter(pog.int(side.quest_id))
    |> pog.execute(pool)
    as "the quest is held at 19 of each fruit"
  send_play(game:, character_id: character)
  let #(entry, have) =
    game_client.read_until(game:, have: <<>>, found: fn(frames) {
      game_client.entry_ended(frames)
    })
  let #(settled, have) = read_settled(time:, game:, have:)
  let shown = list.append(entry, settled)

  let #(fought, have) =
    pressed_until_counted(
      time:,
      game:,
      have:,
      quest_id: side.quest_id,
      press: 1,
      read: [],
    )
  assert list.sort(progress_in(fought, side.quest_id), fn(a, b) {
      int.compare(a.0, b.0)
    })
    == [#(0, 20), #(1, 20)]
    as { side.name <> ": each broken plant counts its own fruit once" }
  assert states_in(fought, side.quest_id) == [2] as "the quest is Achieved"

  let assert Ok(turn_in) =
    quest_turn_in.encode(QuestTurnIn(
      quest_id: side.quest_id,
      reward_id: 0,
      by_communicator: 0,
    ))
    as "the turn-in fits the message"
  game_client.send_world(
    game:,
    message_id: quest_turn_in.message_id,
    body: turn_in,
  )
  let #(handed_in, have) = read_settled(time:, game:, have:)
  assert states_in(handed_in, side.quest_id) == [3] as "the quest is handed in"

  assert unit_of(shown, side.giver) > 0
    as "the giver of the next quest is shown since the entry"
  let assert Ok(accept) =
    quest_accept.encode(QuestAccept(
      item: ItemPlace(location: 300, bag_index: 4_294_967_295),
      quest_id: side.next_id,
    ))
    as "the accept fits the message"
  game_client.send_world(
    game:,
    message_id: quest_accept.message_id,
    body: accept,
  )
  let #(accepted, _) = read_settled(time:, game:, have:)
  assert states_in(accepted, side.next_id) == [1] as "the next quest is taken"
  game_client.close(game:)
  login_support.stop(started)
}

// Whole server: the press crosses connection, unit, creature, map, character and store, and no lower layer crosses all of them
pub fn native_foodstuffs_is_played_to_the_next_quest_test() -> Nil {
  use <- owned_test.run(60_000)
  list.each([exile, dominion], played)
}
