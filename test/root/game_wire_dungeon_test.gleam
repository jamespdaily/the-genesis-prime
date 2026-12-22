//// Walking into a dungeon on the whole server: the move at the entrance, the 0x0164 that shows
//// the dialog, the client's 0x0163 and the map change into the character's own copy, over real
//// sockets, a real database and the content load's spawn. The entrance is Creature2 33528, the
//// world database's spawn 56704 in World 22, area 1551 (`test/fixture/world_data_dungeon`).
//// Expected values come from these places.
//// - `opcode.0x164`: the dialog the server shows. `opcode.0x163`: the client's answer.
//// - `opcode.0xd2`: the client sends it with unit id 0 after Enter, and the server holds no
////   open dialog.
//// - `opcode.0xad`: the map change is the client's world change. `World 1336` is the Ruins of
////   Kel Voreth.
//// Every wait is for bytes the server writes, with a deadline a passing test never reaches.

import bots/game_client
import genesis_prime/data/message/enter_world
import genesis_prime/data/message/instance_settings_chosen.{
  InstanceSettingsChosen,
}
import genesis_prime/data/message/instance_settings_closed.{
  InstanceSettingsClosed,
}
import genesis_prime/data/message/instance_settings_show
import genesis_prime/map/registry as world_map_registry
import genesis_prime/platform/address/map_id.{MapId}
import genesis_prime/platform/socket/frame.{type Frame}
import gleam/list
import pog
import root/ask_support
import support/character_support
import support/character_tables
import support/driven_time
import support/game_wire_support.{read_settled, send_play}
import support/login_support
import tools/owned_test

const folder = "test/fixture/world_data_dungeon"

/// The entrance's place, the world database's spawn 56704: World 22, area 1551.
const entrance = #(-756.6497, -794.9814, -435.6624)

fn walk(game game: game_client.Game, x x: Float, clock clock: Int) -> Nil {
  game_client.send_world(
    game:,
    message_id: 0x0637,
    body: game_client.moves_body(client_clock: clock, commands: [
      game_client.position_command(x:, y: entrance.1, z: entrance.2),
    ]),
  )
}

fn of_id(frames frames: List(Frame), id id: Int) -> List(Frame) {
  list.filter(frames, fn(frame) { frame.message_id == id })
}

// Whole server: the entrance's dialog, the client's answer and the map change cross the connection, the unit, the character and the map registry, over a real socket and a real database
pub fn walking_in_and_choosing_normal_puts_the_player_in_its_own_copy_test() -> Nil {
  use <- owned_test.run(60_000)
  let time = driven_time.new()
  let started =
    game_wire_support.world_on(
      folder:,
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
      level: 22,
    )
  character_support.move_to(
    pool:,
    character_id: character,
    world_id: 22,
    world_zone_id: 1551,
    position: #(entrance.0 +. 6.0, entrance.1, entrance.2),
  )
  send_play(game:, character_id: character)
  let #(_, have) =
    game_client.read_until(game:, have: <<>>, found: fn(frames) {
      game_client.entry_ended(frames)
    })
  let #(entry, have) = read_settled(time:, game:, have:)
  assert of_id(entry, instance_settings_show.message_id) == []
    as "6 m from the entrance nothing is asked"

  walk(game:, x: entrance.0 +. 0.5, clock: 2000)
  let #(asked, have) = read_settled(time:, game:, have:)
  let assert [shown] = of_id(asked, instance_settings_show.message_id)
    as "opcode.0x164: one dialog for the walk into the entrance"
  let assert Ok(shown) = instance_settings_show.decode(shown.body)

  let assert Ok(chosen) =
    instance_settings_chosen.encode(InstanceSettingsChosen(
      unit_id: shown.unit_id,
      difficulty: 0,
      prime_level: 0,
      flags: 0,
    ))
  game_client.send_world(
    game:,
    message_id: instance_settings_chosen.message_id,
    body: chosen,
  )
  let assert Ok(closed) =
    instance_settings_closed.encode(InstanceSettingsClosed(unit_id: 0))
  game_client.send_world(
    game:,
    message_id: instance_settings_closed.message_id,
    body: closed,
  )
  let #(leaving, have) = read_settled(time:, game:, have:)
  driven_time.advance(time:, ms: 1)
  let #(after, _) = read_settled(time:, game:, have:)
  let frames = list.append(leaving, after)
  let assert [change] = of_id(frames, enter_world.message_id)
    as "opcode.0xad: the player changes world once"
  let assert Ok(change) = enter_world.decode(change.body)
  assert change.world_id == 1336 as "into the Ruins of Kel Voreth"
  let assert Ok(running) =
    world_map_registry.running(
      started.settings.world.maps,
      deadline_ms: ask_support.deadline_far_beyond_the_tests_deadline(),
    )
  assert list.filter_map(running, fn(run) {
      case run.map {
        MapId(world_id: 1336, instance:) -> Ok(instance)
        _ -> Error(Nil)
      }
    })
    == [character]
    as "one copy of the dungeon runs, the character's own"
  game_client.close(game:)
  login_support.stop(started)
}
