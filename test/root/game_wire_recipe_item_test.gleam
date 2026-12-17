//// A recipe item on the whole server: a bot of level 10 holding two copies of Item2 13025 uses
//// one and then the other. Expected values come from these places.
//// - Item2 13025 (one charge, requiredLevel 10) casts Spell4 36956 (castTime 0), whose one type
////   38 row, Spell4Effects 78310, names TradeskillSchematic2 982 (`table_rows -- Spell4Effects
////   78310`), a recipe of tradeSkillId 22 (`-- TradeskillSchematic2 982`).
//// - `opcode.0x85f`: one 0x085F for the recipe, with the row's own vectorX and vectorY (0.0 for a
////   base row), written once the store has saved the spend and the recipe in one commit.
//// - The cast's frames and the inventory frame of the removed item (0x148, ConsumeCharge) come with
////   the press; result 180 (Spell4CastResult row 180, SchematicAlreadyKnown) refuses the second
////   copy before it costs or spends anything.
//// Every wait is for bytes the server writes, with a deadline a passing test never reaches.

import bots/bot_frames
import bots/game_client
import genesis_prime/data/message/cast_result
import genesis_prime/data/message/item_place.{ItemPlace}
import genesis_prime/data/message/item_use
import genesis_prime/data/message/schematic_learned
import genesis_prime/data/message/spell_cast_refused
import genesis_prime/platform/socket/frame.{type Frame}
import gleam/dynamic/decode
import gleam/list
import platform/store/account_store_support
import pog
import shared/item/item_charge_support
import support/driven_time
import support/game_wire_support.{
  await_settled, new_player_at_level, read_settled, send_play,
}
import support/login_support
import tools/owned_test

const recipe_item = 13_025

const recipe = 982

/// The bag slots that hold the recipe item, in order.
fn copies(pool pool: pog.Connection, character character: Int) -> List(Int) {
  let assert Ok(returned) =
    pog.query(
      "select bag_index from character_item where character_id = $1 and item2_id = $2 and location = 1 order by 1",
    )
    |> pog.parameter(pog.int(character))
    |> pog.parameter(pog.int(recipe_item))
    |> pog.returning(decode.at([0], decode.int))
    |> pog.execute(pool)
    as "the item rows were read"
  returned.rows
}

fn press(
  client_cast_id client_cast_id: Int,
  bag_index bag_index: Int,
) -> BitArray {
  item_charge_support.use_body(
    client_cast_id:,
    place: ItemPlace(location: 1, bag_index:),
    target_unit_id: 0,
  )
}

fn ids(frames frames: List(Frame)) -> List(Int) {
  list.map(frames, fn(frame) { frame.message_id })
}

// Whole server: the recipe item, a new item flow: the press's one store request that spends the item and saves the recipe, the 0x085F, and the refusal of a second copy need a real connection and a real database
pub fn a_recipe_item_teaches_through_the_whole_server_test() -> Nil {
  use <- owned_test.run(60_000)
  let time = driven_time.new()
  let started =
    login_support.start_with(time:, change: fn(settings) { settings })
  let pool = pog.named_connection(started.settings.pool.pool_name)
  let #(game, character) =
    new_player_at_level(
      started:,
      number: 1,
      character_name: "Zed Qu",
      class_id: 4,
      level: 10,
    )
  list.each([0, 1], fn(bag_index) {
    let assert Ok(_) =
      pog.query(
        "insert into character_item (character_id, item2_id, location, bag_index, stack_count, charges) values ($1, $2, 1, $3, 1, 1)",
      )
      |> pog.parameter(pog.int(character))
      |> pog.parameter(pog.int(recipe_item))
      |> pog.parameter(pog.int(bag_index))
      |> pog.execute(pool)
      as "a copy of the recipe item was stored"
  })
  send_play(game:, character_id: character)
  let #(_, have) =
    game_client.read_until(game:, have: <<>>, found: fn(frames) {
      game_client.entry_ended(frames)
    })
  // The first copy.
  game_client.send_world(
    game:,
    message_id: item_use.message_id,
    body: press(client_cast_id: 1, bag_index: 0),
  )
  let #(first, have) =
    await_settled(
      time:,
      game:,
      have:,
      what: "the recipe's 0x085F",
      found: fn(frames) { list.contains(ids(frames:), 0x085F) },
    )
  assert list.contains(ids(frames: first), 0x07FD)
    && list.contains(ids(frames: first), 0x07F4)
    as "the cast is confirmed and goes"
  assert list.contains(ids(frames: first), 0x0148)
    as "the inventory frame tells the item removed"
  let assert [learned] =
    bot_frames.decoded(first, 0x085F, schematic_learned.decode)
    as "one 0x085F"
  assert learned.tradeskill_schematic2_id == recipe
    && learned.field_3 == 0
    && learned.field_4 == 0
    as "for the recipe, with the base row's vectors"
  assert copies(pool:, character:) == [1]
    as "the first copy is gone from the store"
  assert account_store_support.recipes_of(pool:, character_id: character)
    == [recipe]
    as "and the recipe is stored with it"
  // The second copy.
  game_client.send_world(
    game:,
    message_id: item_use.message_id,
    body: press(client_cast_id: 2, bag_index: 1),
  )
  let #(second, _) = read_settled(time:, game:, have:)
  let assert [refused] =
    bot_frames.decoded(second, 0x07FC, spell_cast_refused.decode)
    as "the press is refused"
  assert cast_result.to_value(refused.result) == 180
    as "with SchematicAlreadyKnown"
  assert !list.contains(ids(frames: second), 0x085F) as "no second 0x085F"
  assert copies(pool:, character:) == [1]
    && account_store_support.recipes_of(pool:, character_id: character)
    == [recipe]
    as "the second copy keeps its charge and nothing more is stored"
  login_support.stop(started)
}
