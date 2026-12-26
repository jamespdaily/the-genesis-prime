//// Walking into a hidden cave and out again on the whole server: the move onto the pad, the
//// placement the client takes, its zone report and the cave's event it joins, over real
//// sockets, a real database and the content load. The cave is event 262's, in World 51.
//// Expected values come from these places.
//// - `opcode.0x636`: the control given back with the placement's echo value, which the client
////   sends back in 0x635 (`opcode.0x635`).
//// - `opcode.0x63a`: the client's report that it entered another zone; `PublicEvent 262` lies
////   in WorldZone 1980, and the pad above its cave in zone 694.
//// - `opcode.0x112`: the join of a public event.
//// - `WorldLocation2` 29370 and 44765: the cave's exit marker and arrival marker.

import bots/game_client.{type Game}
import genesis_prime/data/message/client_control_echoed.{ClientControlEchoed}
import genesis_prime/data/message/client_control_granted
import genesis_prime/data/message/public_event_join
import genesis_prime/data/message/terrain_loaded.{TerrainLoaded}
import genesis_prime/data/message/world_zone_changed.{WorldZoneChanged}
import genesis_prime/data/world/start_place
import genesis_prime/platform/socket/frame.{type Frame}
import gleam/list
import pog
import support/character_support
import support/content_support
import support/driven_time
import support/game_wire_support.{read_settled, send_play}
import tools/owned_test
import unit/movement/pad_support

fn of_id(frames frames: List(Frame), id id: Int) -> List(Frame) {
  list.filter(frames, fn(frame) { frame.message_id == id })
}

/// Moves the player to `position` and takes the one placement the step brings, as the client
/// does (0x635): the frames the step brought and the bytes read beyond them.
fn stepped_through(
  time time: driven_time.Time,
  game game: Game,
  have have: BitArray,
  clock clock: Int,
  onto onto: #(Float, Float, Float),
) -> #(List(Frame), BitArray) {
  game_client.move_to(game:, clock:, x: onto.0, y: onto.1, z: onto.2)
  let #(placed, have) = read_settled(time:, game:, have:)
  let assert [granted] = of_id(placed, client_control_granted.message_id)
    as "opcode.0x636: one placement for the step"
  let assert Ok(granted) = client_control_granted.decode(granted.body)
  let assert Ok(echo_body) =
    client_control_echoed.encode(ClientControlEchoed(
      echo_value: granted.echo_value,
    ))
  game_client.send_world(
    game:,
    message_id: client_control_echoed.message_id,
    body: echo_body,
  )
  #(placed, have)
}

// Whole server: the step's move in the unit, the client's echo, its zone report and the map's
// event cross the unit, the client and the map, which no rule test joins
pub fn a_walk_through_a_pad_starts_the_cave_event_test() -> Nil {
  use <- owned_test.run(60_000)
  let time = driven_time.new()
  let started =
    game_wire_support.start_with_world_data(
      folder: content_support.fixture_folder,
      time:,
    )
  let pool = pog.named_connection(started.settings.pool.pool_name)
  let #(game, character) =
    game_wire_support.new_player_at_level(
      started:,
      number: 1,
      character_name: "Cave Walker",
      class_id: 4,
      level: 22,
    )
  let surface = pad_support.surface
  character_support.move_to(
    pool:,
    character_id: character,
    world_id: 51,
    world_zone_id: 694,
    position: #(surface.0 +. 6.0, surface.1, surface.2),
  )
  send_play(game:, character_id: character)
  let #(_, have) =
    game_client.read_until(game:, have: <<>>, found: game_client.entry_ended)
  let #(_, have) = read_settled(time:, game:, have:)
  let assert Ok(loaded) = terrain_loaded.encode(TerrainLoaded(694))
  game_client.send_world(
    game:,
    message_id: terrain_loaded.message_id,
    body: loaded,
  )
  let #(_, have) = read_settled(time:, game:, have:)

  // Onto the pad above: the player is placed at the cave's arrival marker, and the client,
  // standing there, reports the cave's zone and moves.
  let #(placed, have) =
    stepped_through(time:, game:, have:, clock: 2000, onto: surface)
  let arrival = pad_support.marker(44_765)
  let assert Ok(body) =
    world_zone_changed.encode(WorldZoneChanged(
      old_world_zone_id: 694,
      new_world_zone_id: 1980,
    ))
  game_client.send_world(
    game:,
    message_id: world_zone_changed.message_id,
    body:,
  )
  game_client.move_to(
    game:,
    clock: 3000,
    x: start_place.x(arrival) +. 0.5,
    y: start_place.y(arrival),
    z: start_place.z(arrival),
  )
  let #(inside, have) = read_settled(time:, game:, have:)
  assert of_id(inside, client_control_granted.message_id) == []
    as "the player stands on the pad in the cave and is not moved back"
  let assert [join] =
    of_id(list.append(placed, inside), public_event_join.message_id)
    as "opcode.0x112: the player joins the cave's event, once"
  let assert Ok(join) = public_event_join.decode(join.body)
  assert join.event_id == 262

  // Off the pad in the cave and back onto it: the player is placed on the ground above.
  let cave = pad_support.marker(29_370)
  let floor = #(start_place.x(cave), start_place.y(cave), start_place.z(cave))
  game_client.move_to(
    game:,
    clock: 4000,
    x: floor.0 +. 10.0,
    y: floor.1,
    z: floor.2,
  )
  let #(away, have) = read_settled(time:, game:, have:)
  assert of_id(away, client_control_granted.message_id) == []
  let #(out, _) = stepped_through(time:, game:, have:, clock: 5000, onto: floor)
  let assert [_] = of_id(out, client_control_granted.message_id)
    as "opcode.0x636: the pad in the cave places the player on the ground above"
  Nil
}
