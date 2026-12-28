//// A rider with a licence on a whole server: a mount and a licence used from the bag, the ride and
//// its sprint. Expected values come from these places.
//// - Item2 4101 gives the mount Spell4 18990, at bag index 256; Item2 49297 gives Riding Skill
////   3 (Spell4 75442), which adds 0.35 to property 191.
//// - Spell4 80530, the mount's own free sprint (GameFormula 1227), multiplies property 191 by
////   1.5, after the licence.

import bots/bot_frames
import bots/game_client
import genesis_prime/data/message/cast_ability
import genesis_prime/data/message/float32
import genesis_prime/data/message/item_use
import genesis_prime/data/message/leave_ride_request
import genesis_prime/data/message/mount_unlocked
import genesis_prime/platform/socket/frame.{type Frame}
import gleam/float
import gleam/list
import gleam/result
import pog
import shared/item/item_charge_support
import support/driven_time
import support/game_connection_support
import support/game_wire_support
import support/login_support
import support/mail_store_support
import support/ride_support
import tools/owned_test

const mount_item = 4101

const expert_licence = 49_297

/// The values of property 191 the frames tell, each to a thousandth.
fn mount_speeds(frames frames: List(Frame)) -> List(Int) {
  game_connection_support.property_values(frames, property_id: 191)
  |> list.map(fn(bits) {
    let assert Ok(value) =
      float32.bits(number: bits) |> result.try(float32.value)
      as "a finite property value"
    float.round(value *. 1000.0)
  })
}

// Whole server: the item's press, the store, the character, the unit and the map need a real connection and a real database together
pub fn a_rider_with_a_licence_sprints_across_the_field_test() -> Nil {
  use <- owned_test.run(60_000)
  let time = driven_time.new()
  let started =
    login_support.start_with(time:, change: fn(settings) { settings })
  let pool = pog.named_connection(started.settings.pool.pool_name)
  let #(game, character) =
    game_wire_support.new_player_at_level(
      started:,
      number: 1,
      character_name: "Mia Tallis",
      class_id: 4,
      level: 20,
    )
  // The vendor cannot sell a licence, which is priced in two currencies, so both items are
  // put in the bag.
  let _mount =
    mail_store_support.give_item_in(
      pool:,
      character_id: character,
      item2_id: mount_item,
      bag_index: 0,
      stack_count: 1,
    )
  let _licence =
    mail_store_support.give_item_in(
      pool:,
      character_id: character,
      item2_id: expert_licence,
      bag_index: 1,
      stack_count: 1,
    )
  let assert Ok(_) =
    pog.query("update character_item set charges = 1 where character_id = $1")
    |> pog.parameter(pog.int(character))
    |> pog.execute(pool)
    as "each item holds its one charge, as a bought one does"
  game_wire_support.send_play(game:, character_id: character)
  let #(_, have) =
    game_client.read_until(game:, have: <<>>, found: fn(frames) {
      game_client.entry_ended(frames)
    })
  let #(_, have) = game_wire_support.read_settled(time:, game:, have:)
  // Each use and press waits out the global cooldown of the one before.
  let use_bag = fn(have, client_cast_id, bag_index) {
    driven_time.advance(time:, ms: 2000)
    game_client.send_world(
      game:,
      message_id: item_use.message_id,
      body: item_charge_support.bag_use_body(client_cast_id:, bag_index:),
    )
    game_wire_support.read_settled(time:, game:, have:)
  }
  let #(first_used, have) = use_bag(have, 1, 0)
  let #(second_used, have) = use_bag(have, 2, 1)
  let learned = list.append(first_used, second_used)
  assert list.length(bot_frames.decoded(
      learned,
      mount_unlocked.message_id,
      mount_unlocked.decode,
    ))
    == 1
    as "one chat line: the mount's, none for the licence"

  driven_time.advance(time:, ms: 2000)
  game_client.send_world(
    game:,
    message_id: cast_ability.message_id,
    body: game_client.press_body(
      client_cast_id: 3,
      bag_index: 256,
      target: 0,
      press: 1,
    ),
  )
  let #(casting, have) = game_wire_support.read_settled(time:, game:, have:)
  driven_time.advance(time:, ms: 2000)
  let #(cast, have) = game_wire_support.read_settled(time:, game:, have:)
  let boarding = list.append(casting, cast)
  assert mount_speeds(boarding) == [1350, 2025]
    as "the licence, then the mount's sprint"
  let assert [#(mount_unit_id, value)] = ride_support.controls(frames: boarding)
    as "one 0x636"
  game_client.echo_control(game:, echo_value: value)
  // The ride across the field: the client's 0x637 gives the mount's place, and the sprint and
  // the licence stay as they are.
  game_wire_support.walk_to(game:, z: 0.0, clock: 1000)
  let #(crossing, have) = game_wire_support.read_settled(time:, game:, have:)
  assert mount_speeds(crossing) == []

  game_client.send_world(
    game:,
    message_id: leave_ride_request.message_id,
    body: <<>>,
  )
  let #(left, _) = game_wire_support.read_settled(time:, game:, have:)
  assert game_wire_support.destroyed_units(frames: left) == [mount_unit_id]
  assert list.last(mount_speeds(left)) == Ok(1000)
    as "on foot the licence and the mount's sprint are over"
  game_client.close(game:)
  login_support.stop(started)
}
