//// A vanity pet from its item to its dismissal on a whole server, with a second player who
//// sees it. Expected values come from these places.
//// - Item2 53776 casts Spell4 78799, whose UnlockVanityPet row teaches the Vind pup, Spell4
////   78503 of Spell4Base 54313, whose SummonVanityPet row names Creature2 69515.
//// - `opcode.0x111.ability_bag`: an ability is an item of location 4; the index 256 of the
////   first collected spell is the server's choice.
//// - `opcode.0x1ae`, `opcode.0x82f`, `opcode.0x262.pet`, `opcode.0x68`: the line of a new
////   pet, the request that summons and dismisses it, its unit and its place among the
////   owner's pets.

import bots/bot_frames
import bots/game_client
import bots/item_bot
import genesis_prime/connection/state as connection_state
import genesis_prime/data/message/item_use
import genesis_prime/data/message/pet_added
import genesis_prime/data/message/pet_removed
import genesis_prime/data/message/unit_create_pet
import genesis_prime/data/message/vanity_pet_request.{VanityPetRequest}
import genesis_prime/data/message/vanity_pet_unlocked
import genesis_prime/platform/socket/frame.{type Frame}
import genesis_prime/root/server
import gleam/list
import pog
import shared/creature/spawn_support
import shared/item/item_charge_support
import support/driven_time
import support/game_wire_support
import support/login_support
import support/mail_store_support
import support/vendor_support
import tools/owned_test

const pet_item = 53_776

/// The collected spells among the abilities the frames add: bag index and Spell4Base.
fn collected(frames: List(Frame)) -> List(#(Int, Int)) {
  list.filter(game_wire_support.location_4_items(frames:), fn(item) {
    item.0 >= 256
  })
}

fn ask_for_the_pet(game: game_client.Game) -> Nil {
  let assert Ok(body) =
    vanity_pet_request.encode(VanityPetRequest(spell4_base_id: 54_313))
    as "0x82f encodes"
  game_client.send_world(
    game:,
    message_id: vanity_pet_request.message_id,
    body:,
  )
}

fn pets_created(frames: List(Frame)) -> List(unit_create_pet.UnitCreatePet) {
  bot_frames.decoded(frames, unit_create_pet.message_id, unit_create_pet.decode)
}

// Whole server: the vendor, the item's press, the store, the character, the unit, the map and a second player who sees the pet need real connections and a real database together
pub fn a_player_learns_summons_and_dismisses_a_pet_test() -> Nil {
  use <- owned_test.run(60_000)
  let time = driven_time.new()
  let vendors =
    vendor_support.stocking_items(creature_ids: [28_739], items: [pet_item])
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
  let player = fn(number, name) {
    let #(game, character) =
      game_wire_support.new_player_at_level(
        started:,
        number:,
        character_name: name,
        class_id: 4,
        level: 3,
      )
    let assert Ok(_) =
      pog.query("update character set faction_id = 167 where character_id = $1")
      |> pog.parameter(pog.int(character))
      |> pog.execute(pool)
      as "the character is of the faction Ingavak is friendly to"
    #(game, character)
  }
  let #(game, character) = player(1, "Mia Tallis")
  mail_store_support.set_credits_in(
    pool:,
    character_id: character,
    amount: 100_000_000,
  )
  game_wire_support.send_play(game:, character_id: character)
  let #(entry, have) =
    game_client.read_until(game:, have: <<>>, found: fn(frames) {
      game_client.entry_ended(frames)
      && game_client.creatures_created_in(frames:) != []
    })
  assert collected(entry) == []
  let assert [vendor] = game_client.creatures_created_in(frames: entry)
    as "Supplier Ingavak is in sight"
  let #(window, have) =
    item_bot.open_vendor(game:, have:, unit_id: vendor.unit_id)
  let assert [row] = window.items as "the window shows the pet's item"
  let #(_, have) =
    item_bot.buy(game:, have:, unique_id: row.unique_id, quantity: 1)

  game_client.send_world(
    game:,
    message_id: item_use.message_id,
    body: item_charge_support.bag_use_body(client_cast_id: 1, bag_index: 0),
  )
  let #(learned, have) = game_wire_support.read_settled(time:, game:, have:)
  assert collected(learned) == [#(256, 54_313)]
  let assert [line] =
    bot_frames.decoded(
      learned,
      vanity_pet_unlocked.message_id,
      vanity_pet_unlocked.decode,
    )
    as "the line of the new pet"
  assert line.spell4_id == 78_503

  // A second player stands by.
  let #(other, other_character) = player(2, "Orin Vey")
  game_wire_support.send_play(game: other, character_id: other_character)
  let #(_, other_have) =
    game_client.read_until(game: other, have: <<>>, found: fn(frames) {
      game_client.entry_ended(frames)
    })
  let #(_, other_have) =
    game_wire_support.read_settled(time:, game: other, have: other_have)
  let #(_, have) = game_wire_support.read_settled(time:, game:, have:)

  // The item's use started the global cooldown, and the pet is cast for 2,000 ms.
  driven_time.advance(time:, ms: 2000)
  ask_for_the_pet(game)
  let #(casting, have) = game_wire_support.read_settled(time:, game:, have:)
  driven_time.advance(time:, ms: 2000)
  let #(cast, have) = game_wire_support.read_settled(time:, game:, have:)
  let summoned = list.append(casting, cast)
  let assert [pet] = pets_created(summoned) as "the pet's unit"
  assert pet.creature_id == 69_515
  let assert [added] =
    bot_frames.decoded(summoned, pet_added.message_id, pet_added.decode)
    as "the pet joins the owner's pets"
  assert #(added.unit_id, added.spell4_id) == #(pet.unit_id, 78_503)
  let #(seen, other_have) =
    game_wire_support.read_settled(time:, game: other, have: other_have)
  assert list.map(pets_created(seen), fn(one) { one.unit_id }) == [pet.unit_id]
    as "the second player sees it"

  driven_time.advance(time:, ms: 1000)
  ask_for_the_pet(game)
  let #(dismissed, _) = game_wire_support.read_settled(time:, game:, have:)
  let assert [removed] =
    bot_frames.decoded(dismissed, pet_removed.message_id, pet_removed.decode)
  assert removed.unit_id == pet.unit_id
  assert game_wire_support.destroyed_units(frames: dismissed) == [pet.unit_id]
  let #(gone, _) =
    game_wire_support.read_settled(time:, game: other, have: other_have)
  assert game_wire_support.destroyed_units(frames: gone) == [pet.unit_id]
  game_client.close(game: other)
  game_client.close(game:)
  login_support.stop(started)
}
