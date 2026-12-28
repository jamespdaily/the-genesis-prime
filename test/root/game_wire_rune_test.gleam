//// A rune fill on the whole server: a level 50 warrior wearing a chest with a Fusion slot
//// asks for a rune from the bags (0x085B) and is told the change, over real sockets, a real
//// database and the content load. Expected values come from these places.
//// - `0x14059d250`, the client's sender: the item's guid and the whole list of the slots.
//// - The answer's order: the bags' frame (0x148 for a stack that ends), 0x567, 0x56D and
////   0x85D last.
//// - Item2 69754 has five slots, the first Fusion, which takes the Fire rune 78240, and that
////   rune gives 80.0 of UnitProperty2 34 (`0x14040cba0`, `0x14040f710`).
//// Every wait is for bytes the server writes, with a deadline a passing test never reaches.

import bots/game_client
import genesis_prime/data/message/code_enum_tradeskill_result.{Success}
import genesis_prime/data/message/float32
import genesis_prime/data/message/rune_install_request.{RuneInstallRequest}
import genesis_prime/data/message/rune_slot_clear_request.{RuneSlotClearRequest}
import genesis_prime/data/message/unit_create_player
import genesis_prime/data/message/unit_properties_changed
import genesis_prime/data/message/unit_property.{type UnitProperty}
import genesis_prime/platform/socket/frame.{type Frame}
import gleam/dynamic/decode
import gleam/list
import gleam/result
import pog
import support/character_tables
import support/driven_time
import support/game_wire_support.{await_settled, read_settled, send_play}
import support/login_support
import support/rune_support
import tools/owned_test
import unit/cast/cast_support

const folder = "test/fixture/world_data"

const host_item = 69_754

const rune_item = 78_240

/// The UnitProperty2 the rune gives, and how much of it.
const rune_property = 34

const rune_value = 80.0

/// Puts one item of `item2_id` at the place, over whatever is there, and returns its guid.
fn put(
  pool pool: pog.Connection,
  character character: Int,
  item2_id item2_id: Int,
  location location: Int,
  bag_index bag_index: Int,
) -> Int {
  let assert Ok(_) =
    pog.query(
      "delete from character_item where character_id = $1 and location = $2 and bag_index = $3",
    )
    |> pog.parameter(pog.int(character))
    |> pog.parameter(pog.int(location))
    |> pog.parameter(pog.int(bag_index))
    |> pog.execute(pool)
    as "the place is emptied"
  let assert Ok(pog.Returned(rows: [guid], ..)) =
    pog.query(
      "insert into character_item (character_id, item2_id, location, bag_index, stack_count, charges) values ($1, $2, $3, $4, 1, 0) returning item_guid::int",
    )
    |> pog.parameter(pog.int(character))
    |> pog.parameter(pog.int(item2_id))
    |> pog.parameter(pog.int(location))
    |> pog.parameter(pog.int(bag_index))
    |> pog.returning(decode.at([0], decode.int))
    |> pog.execute(pool)
    as "the item is stored"
  guid
}

/// The rune's property as the player's own 0x262 gives its value, 0.0 when it does not
/// list it.
fn entered_with(frames frames: List(Frame)) -> Float {
  let assert Ok(player) =
    list.find(frames, fn(frame) {
      frame.message_id == unit_create_player.message_id
    })
    as "the entry creates the player"
  let assert Ok(player) = unit_create_player.decode(player.body)
    as "the player's 0x262 decodes"
  case property(player.tail.properties) {
    Ok(held) -> value_of(held)
    Error(Nil) -> 0.0
  }
}

fn property(properties: List(UnitProperty)) -> Result(UnitProperty, Nil) {
  list.find(properties, fn(entry) { entry.property_id == rune_property })
}

fn value_of(entry: UnitProperty) -> Float {
  let assert Ok(bits) = float32.bits(entry.value)
  let assert Ok(value) = float32.value(bits)
  value
}

/// A whole server with a level 50 warrior that wears the host chest and is not yet in the
/// world: the server, its database, the game client, the character and the chest's guid.
fn wearing_the_host(
  time time: driven_time.Time,
) -> #(login_support.Started, pog.Connection, game_client.Game, Int, Int) {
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
      class_id: 1,
      level: 50,
    )
  let host =
    put(pool:, character:, item2_id: host_item, location: 0, bag_index: 0)
  #(started, pool, game, character, host)
}

/// Enters the world: the rune's property as the entry gives it, and the bytes read past the
/// entry.
fn enter(
  time time: driven_time.Time,
  game game: game_client.Game,
  character character: Int,
) -> #(Float, BitArray) {
  send_play(game:, character_id: character)
  let #(entry, have) =
    game_client.read_until(game:, have: <<>>, found: fn(frames) {
      game_client.entry_ended(frames)
    })
  let #(settled, have) = read_settled(time:, game:, have:)
  #(entered_with(frames: list.append(entry, settled)), have)
}

/// Sends a rune request and reads until its 0x085D of success.
fn succeed(
  time time: driven_time.Time,
  game game: game_client.Game,
  have have: BitArray,
  message_id message_id: Int,
  body body: BitArray,
) -> List(Frame) {
  game_client.send_world(game:, message_id:, body:)
  let result = rune_support.result_frame(result: Success)
  let #(told, _) =
    await_settled(
      time:,
      game:,
      have:,
      what: "the request's 0x085D",
      found: fn(frames) { list.contains(frames, result) },
    )
  told
}

/// The rune's property in each 0x93a among `frames` that gives it.
fn changed_values(frames frames: List(Frame)) -> List(Float) {
  list.filter_map(frames, fn(frame) {
    case
      frame.message_id == unit_properties_changed.message_id,
      unit_properties_changed.decode(frame.body)
    {
      True, Ok(message) -> property(message.properties) |> result.map(value_of)
      _, _ -> Error(Nil)
    }
  })
}

// Whole server: a new message
pub fn a_player_fills_a_slot_of_a_worn_item_test() -> Nil {
  use <- owned_test.run(60_000)
  let time = driven_time.new()
  let #(started, pool, game, character, host) = wearing_the_host(time:)
  let rune =
    put(pool:, character:, item2_id: rune_item, location: 1, bag_index: 0)
  assert rune != host as "two items"
  let #(before, have) = enter(time:, game:, character:)
  let assert Ok(body) =
    rune_install_request.encode(
      RuneInstallRequest(item_guid: host, rune_item_ids: [rune_item, 0, 0, 0, 0]),
    )
    as "the 0x085B encodes"
  let told =
    succeed(
      time:,
      game:,
      have:,
      message_id: rune_install_request.message_id,
      body:,
    )
  assert list.filter(cast_support.ids(frames: told), fn(id) {
      list.contains([0x0148, 0x017F, 0x0567, 0x056D, 0x085D], id)
    })
    == [0x0148, 0x0567, 0x056D, 0x085D]
    as "the rune leaves the bags, the item's flags, its runes, then the result"
  assert changed_values(frames: told) == [float32.sum(before, rune_value)]
    as "one 0x93a gives the property the rune's 80.0 more"
  game_client.close(game:)
  login_support.stop(started)
}

// Whole server: a new message
pub fn rune_cleared_from_a_worn_item_removes_its_stats_test() -> Nil {
  use <- owned_test.run(60_000)
  let time = driven_time.new()
  let #(started, pool, game, character, host) = wearing_the_host(time:)
  let assert Ok(_) =
    pog.query(
      "insert into item_runes (item_guid, slot_word, rune_item_ids) values ($1, $2, $3)",
    )
    |> pog.parameter(pog.int(host))
    |> pog.parameter(
      pog.int(rune_support.word(types: rune_support.chest_types)),
    )
    |> pog.parameter(pog.array(pog.int, [rune_item, 0, 0, 0, 0]))
    |> pog.execute(pool)
    as "the rune is in the chest's first slot"
  let #(before, have) = enter(time:, game:, character:)
  let assert Ok(body) =
    rune_slot_clear_request.encode(RuneSlotClearRequest(
      item_guid: host,
      slot: 0,
      recover: 0,
      service_token: 0,
    ))
    as "the 0x085A encodes"
  let told =
    succeed(
      time:,
      game:,
      have:,
      message_id: rune_slot_clear_request.message_id,
      body:,
    )
  assert changed_values(frames: told)
    == [float32.difference(before, rune_value)]
    as "one 0x93a takes the rune's 80.0 from the property"
  game_client.close(game:)
  login_support.stop(started)
}
