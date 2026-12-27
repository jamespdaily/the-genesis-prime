//// A loot bag opened on the client's salvage request (0x015E) on the whole server: a real
//// connection, listener and store play a character of level 9 holding one Item2 49996 (a bag whose
//// SalvageException row has flags 1) in bag place 1/0. Expected values come from these places.
//// - `0x1403c1460` (the client's sender) and the registration of 0x015E: the request is an item
////   place, a 9-bit location then a 32-bit bag index, then the item's 64-bit guid. The bytes are
////   laid out by `message_support.packed` from those widths.
//// - `table_rows -- SalvageException`: the row of Item2 49996 holds flags 1, so the client sends
////   the request on a right-click, and the Item2 holds no flag 0x100 the client refuses.
//// - The planted record holds one item, Item2 14781, so the server's pick is that item whatever
////   the entropy is (`creature_drop_test`). It is the item of the satchel's material 11
////   (`TradeskillMaterial.categories`), so it goes to the satchel.
//// - `Item.CodeEnumItemUpdateReason` 5 is Salvage (client-facts "item.update_reason"): the reply
////   is a 0x0148 for the bag, of reason 5, and a 0x0199 with the satchel's count (`0x1403c0d70`).
//// Marked guess: the record's drop count of 1 stands for a retail record.
//// Every wait is for bytes the server writes, with a deadline a passing test never reaches.

import bots/bot_frames
import bots/game_client
import genesis_prime/connection/state as connection_state
import genesis_prime/data/message/item_removed
import genesis_prime/data/message/supply_satchel_update
import genesis_prime/platform/socket/frame.{type Frame}
import genesis_prime/root/server
import genesis_prime/shared/item/loot_bag_content.{Row}
import gleam/dynamic/decode
import gleam/list
import pog
import support/driven_time
import support/game_wire_support.{await_settled, new_player_at_level, send_play}
import support/login_support
import support/message_support
import tools/owned_test

const bag = 49_996

const yielded = 14_781

const material = 11

const request_id = 0x015E

const salvage_reason = 5

fn ids(frames frames: List(Frame)) -> List(Int) {
  list.map(frames, fn(frame) { frame.message_id })
}

fn rows_of(
  pool pool: pog.Connection,
  sql sql: String,
  parameter parameter: Int,
) -> List(Int) {
  let assert Ok(returned) =
    pog.query(sql)
    |> pog.parameter(pog.int(parameter))
    |> pog.returning(decode.at([0], decode.int))
    |> pog.execute(pool)
    as "the rows were read"
  returned.rows
}

// Whole server: the opened loot bag: no layer below holds the socket, the roll's entropy, the store's one commit of the bag's removal with the item and the frames together
pub fn bag_open_whole_server_test() -> Nil {
  use <- owned_test.run(60_000)
  let time = driven_time.new()
  let started =
    login_support.start_with(time:, change: fn(settings) {
      let assert Ok(contents) =
        loot_bag_content.select(
          rows: [Row(bag_item2_id: bag, item2_id: yielded, drops: 1)],
          tables: settings.game.settings().tables,
        )
        as "the planted record names items the tables hold"
      server.Settings(
        ..settings,
        game: server.Served(..settings.game, settings: fn() {
          connection_state.Settings(
            ..settings.game.settings(),
            bag_contents: contents,
          )
        }),
      )
    })
  let pool = pog.named_connection(started.settings.pool.pool_name)
  let #(game, character) =
    new_player_at_level(
      started:,
      number: 1,
      character_name: "Zed Qu",
      class_id: 4,
      level: 9,
    )
  let assert Ok(_) =
    pog.query(
      "insert into character_item (character_id, item2_id, location, bag_index, stack_count, charges) values ($1, $2, 1, 0, 1, 0)",
    )
    |> pog.parameter(pog.int(character))
    |> pog.parameter(pog.int(bag))
    |> pog.execute(pool)
    as "the bag was stored"
  let assert [guid] =
    rows_of(
      pool:,
      sql: "select item_guid from character_item where character_id = $1 and item2_id = 49996",
      parameter: character,
    )
    as "the bag has one row"
  send_play(game:, character_id: character)
  let #(_, have) = game_client.read_entry_kept(game:, have: <<>>)
  game_client.send_world(
    game:,
    message_id: request_id,
    body: message_support.packed([#(9, 1), #(32, 0), #(64, guid)]),
  )
  let #(reply, _) =
    await_settled(
      time:,
      game:,
      have:,
      what: "the satchel's 0x0199 of the yield",
      found: fn(frames) {
        list.contains(ids(frames:), supply_satchel_update.message_id)
      },
    )
  let assert [removed] =
    bot_frames.decoded(reply, item_removed.message_id, item_removed.decode)
    as "the opened bag is told removed"
  assert removed.item_guid == guid as "the removed item is the bag"
  assert removed.reason == salvage_reason as "with the reason Salvage"
  let assert [counted] =
    bot_frames.decoded(
      reply,
      supply_satchel_update.message_id,
      supply_satchel_update.decode,
    )
    as "one 0x0199"
  assert counted.material_id == material as "it is the recorded item's material"
  assert counted.stack_count == 1
  assert rows_of(
      pool:,
      sql: "select bag_index from character_item where character_id = $1 and item2_id = 49996",
      parameter: character,
    )
    == []
    as "the bag is gone from the store"
  assert rows_of(
      pool:,
      sql: "select count from character_supply_satchel where character_id = $1 and material_id = 11",
      parameter: character,
    )
    == [1]
    as "the yield is in the satchel"
  game_client.close(game:)
  login_support.stop(started)
  Nil
}
