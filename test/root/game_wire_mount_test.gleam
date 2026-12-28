//// A mount from the vendor to a ride and back on a whole server. Expected values come from
//// these places.
//// - Item2 4101 casts Spell4 47437, whose UnlockMount row names the mount Spell4 18990 of
////   Spell4Base 8740; its buy price is 100000 credits.
//// - `opcode.0x111.ability_bag`: an ability is an item of location 4, whose bag index a press
////   names; the index 256 of the first mount is the server's choice.
//// - `opcode.0x129`, `opcode.0x636`, `opcode.0x635`, `opcode.0x1af`: the line of a new mount,
////   the control of the mount, the client's echo and its ask to get off.

import bots/bot_frames
import bots/game_client
import bots/item_bot
import genesis_prime/character/ability/ability_book_frame
import genesis_prime/connection/state as connection_state
import genesis_prime/data/message/cast_ability.{CastAbility}
import genesis_prime/data/message/item_use
import genesis_prime/data/message/leave_ride_request
import genesis_prime/data/message/mount_unlocked
import genesis_prime/data/message/unit_create_mount
import genesis_prime/platform/socket/frame.{type Frame}
import genesis_prime/platform/store/store.{AccountId}
import genesis_prime/root/server
import gleam/list
import pog
import shared/creature/spawn_support
import shared/item/item_charge_support
import support/driven_time
import support/game_wire_support
import support/login_support
import support/path_unlock_support
import support/ride_support

import support/vendor_support
import tools/owned_test

const mount_item = 4101

/// The mounts among the abilities the frames add: bag index and Spell4Base.
fn mounts(frames: List(Frame)) -> List(#(Int, Int)) {
  list.filter(game_wire_support.location_4_items(frames:), fn(item) {
    item.0 >= 256
  })
}

// Whole server: the vendor, the item's press, the store, the character, the unit, the map and a second login need a real connection and a real database together
pub fn a_character_buys_uses_and_rides_a_mount_test() -> Nil {
  use <- owned_test.run(60_000)
  let time = driven_time.new()
  let vendors =
    vendor_support.stocking_items(creature_ids: [28_739], items: [mount_item])
  let ingavak = game_wire_support.supplier_ingavak(vendors:, ahead: False)
  let started =
    login_support.start_with(time:, change: fn(settings) {
      server.Settings(
        ..settings,
        game: server.Served(..settings.game, settings: fn() {
          connection_state.Settings(..settings.game.settings(), vendors:)
        }),
        world: server.World(
          ..settings.world,
          spawns: spawn_support.key_in(
            world_id: 1387,
            spawns: [ingavak],
            respawn_ms: 1000,
          ),
        ),
      )
    })
  let pool = pog.named_connection(started.settings.pool.pool_name)
  let #(game, character) =
    game_wire_support.new_player_at_level(
      started:,
      number: 1,
      character_name: "Mia Tallis",
      class_id: 4,
      level: 3,
    )
  let assert Ok(_) =
    pog.query("update character set faction_id = 167 where character_id = $1")
    |> pog.parameter(pog.int(character))
    |> pog.execute(pool)
    as "the character is of the faction Ingavak is friendly to"
  let assert Ok(_) =
    pog.query(
      "insert into character_currency (character_id, currency_type_id, amount) values ($1, 1, 100000)",
    )
    |> pog.parameter(pog.int(character))
    |> pog.execute(pool)
    as "the character holds the mount's price"
  game_wire_support.send_play(game:, character_id: character)
  let #(entry, have) =
    game_client.read_until(game:, have: <<>>, found: fn(frames) {
      game_client.entry_ended(frames)
      && game_client.creatures_created_in(frames:) != []
    })
  assert mounts(entry) == []
  let assert [vendor] = game_client.creatures_created_in(frames: entry)
    as "Supplier Ingavak is in sight"
  let #(window, have) =
    item_bot.open_vendor(game:, have:, unit_id: vendor.unit_id)
  let assert [row] = window.items as "the window shows the mount's item"
  let #(bought, have) =
    item_bot.buy(game:, have:, unique_id: row.unique_id, quantity: 1)
  let assert [added] = bought.added as "the item is bought"
  assert #(added.item.item_id, added.item.location, added.item.bag_index)
    == #(mount_item, 1, 0)

  game_client.send_world(
    game:,
    message_id: item_use.message_id,
    body: item_charge_support.bag_use_body(client_cast_id: 1, bag_index: 0),
  )
  let #(learned, have) = game_wire_support.read_settled(time:, game:, have:)
  assert mounts(learned) == [#(256, 8740)]
  let assert [line] =
    bot_frames.decoded(
      learned,
      mount_unlocked.message_id,
      mount_unlocked.decode,
    )
    as "the line of the new mount"
  assert line.spell4_id == 18_990

  let assert Ok(press) =
    cast_ability.encode(CastAbility(
      client_cast_id: 2,
      bag_index: 256,
      target_unit_id: 0,
      press: 1,
    ))
    as "the press encodes"
  // The item's use started the global cooldown, so the Mount key is pressed after it.
  driven_time.advance(time:, ms: 2000)
  game_client.send_world(
    game:,
    message_id: cast_ability.message_id,
    body: press,
  )
  let #(casting, have) = game_wire_support.read_settled(time:, game:, have:)
  driven_time.advance(time:, ms: 2000)
  let #(cast, have) = game_wire_support.read_settled(time:, game:, have:)
  let boarding = list.append(casting, cast)
  let assert [mount] =
    bot_frames.decoded(
      boarding,
      unit_create_mount.message_id,
      unit_create_mount.decode,
    )
    as "the press creates the mount"
  let assert [#(controlled, value)] = ride_support.controls(frames: boarding)
    as "one 0x636"
  assert controlled == mount.unit_id
  game_client.echo_control(game:, echo_value: value)

  game_client.send_world(
    game:,
    message_id: leave_ride_request.message_id,
    body: <<>>,
  )
  let #(left, _) = game_wire_support.read_settled(time:, game:, have:)
  assert game_wire_support.destroyed_units(frames: left) == [mount.unit_id]

  game_client.close(game:)
  login_support.await_no_game_connection(started)
  let again =
    game_wire_support.in_select(
      started:,
      port: login_support.ports(started).game_port,
      account: AccountId(path_unlock_support.account_of(pool:, character:)),
    )
  game_wire_support.send_play(game: again, character_id: character)
  let #(reentry, _) = game_client.read_entry_kept(game: again, have: <<>>)
  assert mounts(reentry) == [#(256, 8740)]
  assert !list.any(reentry, fn(frame) {
    frame.message_id == mount_unlocked.message_id
  })
  assert !list.any(item_bot.answer_in(frames: reentry).added, fn(held) {
    held.item.location != ability_book_frame.ability_location
    && held.item.item_id == mount_item
  })
    as "the item is gone"
  game_client.close(game: again)
  login_support.stop(started)
}
