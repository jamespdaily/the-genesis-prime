//// The decor crate on the whole server: an owner on its plot buys a decor into the crate, uses a
//// decor item from the bags, destroys a decor and logs in again, over real sockets and a real
//// database. Expected values come from these places.
//// - `opcode.0x50b`, `opcode.0x4e7` and `opcode.0x4de`: the client's two messages and the
////   server's decor.
//// - `opcode.0x4df`: the entry's residence record gives the realm and the residence id the
////   client names its decor with.
//// - HousingDecorInfo 27 costs 5,000 credits; Item2 15082 is its decor item and stacks to 20.
//// - HousingPropertyInfo 35's place is WorldLocation2 17419.
//// Every wait is for bytes the server writes, with a deadline a passing test never reaches.

import bots/bot_frames
import bots/game_client.{type Game}
import character/world_entry_support
import genesis_prime/data/message/decor_entry.{type DecorEntry, DecorEntry}
import genesis_prime/data/message/housing_decor
import genesis_prime/data/message/housing_decor_item_use.{HousingDecorItemUse}
import genesis_prime/data/message/housing_decor_update.{HousingDecorUpdate}
import genesis_prime/data/message/housing_residences
import genesis_prime/data/world/start_place
import genesis_prime/platform/socket/frame.{type Frame}
import genesis_prime/platform/store/store
import gleam/dynamic/decode
import gleam/list
import platform/store/craft_store_support
import pog
import support/character_support
import support/character_tables
import support/driven_time
import support/game_wire_support.{await_settled, in_select, send_play}
import support/login_support
import support/path_unlock_support
import tools/owned_test
import unit/cast/cast_support

const decor_item = 15_082

fn ids(frames frames: List(Frame)) -> List(Int) {
  cast_support.ids(frames:)
}

/// The decor of every 0x04DE among the frames.
fn decor_of(frames frames: List(Frame)) -> List(DecorEntry) {
  bot_frames.decoded(frames, housing_decor.message_id, housing_decor.decode)
  |> list.flat_map(fn(message) { message.decor })
}

/// The realm and the residence id of the player's own record in the entry's 0x04DF.
fn residence_of(frames frames: List(Frame)) -> #(Int, Int) {
  let assert [message] =
    bot_frames.decoded(
      frames,
      housing_residences.message_id,
      housing_residences.decode,
    )
    as "the entry names the residence once"
  let assert [record] = message.residences
  #(record.realm, record.residence_id)
}

fn entry_of(
  realm realm: Int,
  residence_id residence_id: Int,
  decor_id decor_id: Int,
  info info: Int,
) -> DecorEntry {
  DecorEntry(
    residence_realm: realm,
    residence_id:,
    decor_id:,
    decor_type: 0,
    mannequin_word: 0,
    hook_index: 0,
    second_hook_choice: 0,
    plot_index: 0x7fffffff,
    scale: 0,
    position_x: 0,
    position_y: 0,
    position_z: 0,
    rotation_x: 0,
    rotation_y: 0,
    rotation_z: 0,
    rotation_w: 0x3F800000,
    housing_decor_info_id: info,
    active_prop_unit_id: 0,
    parent_decor_id: 0,
    color_shift_id: 0,
  )
}

/// Sends the message and waits for the 0x04DE it answers.
fn answered(
  time time: driven_time.Time,
  game game: Game,
  have have: BitArray,
  message_id message_id: Int,
  body body: BitArray,
) -> #(List(Frame), BitArray) {
  game_client.send_world(game:, message_id:, body:)
  await_settled(time:, game:, have:, what: "the 0x04DE", found: fn(frames) {
    list.contains(ids(frames:), housing_decor.message_id)
  })
}

fn update_body(operation operation: Int, entry entry: DecorEntry) -> BitArray {
  let assert Ok(body) =
    housing_decor_update.encode(
      HousingDecorUpdate(operation:, entries: [entry], pay_with_tokens: [0]),
    )
    as "the 0x050B encodes"
  body
}

/// The character plays and reads its entry.
fn enter(
  time time: driven_time.Time,
  game game: Game,
  character character: Int,
) -> #(List(Frame), BitArray) {
  send_play(game:, character_id: character)
  await_settled(
    time:,
    game:,
    have: <<>>,
    what: "the world entry",
    found: game_client.entry_ended,
  )
}

/// The character's credits, its stacks of the decor item and its decor rows.
fn stored(
  pool pool: pog.Connection,
  character character: Int,
) -> #(Int, List(Int), List(#(Int, Int))) {
  let assert [#(credits, _)] =
    craft_store_support.pairs(
      pool:,
      character:,
      sql: "select (select amount from character_currency where character_id = $1 and currency_type_id = 1)::int, 0",
    )
  let assert Ok(stacks) =
    pog.query(
      "select stack_count::int from character_item where character_id = $1 and item2_id = $2",
    )
    |> pog.parameter(pog.int(character))
    |> pog.parameter(pog.int(decor_item))
    |> pog.returning(decode.at([0], decode.int))
    |> pog.execute(pool)
  let decor =
    craft_store_support.pairs(
      pool:,
      character:,
      sql: "select d.decor_id::bigint, d.housing_decor_info_id from residence_decor d join residence r on r.residence_id = d.residence_id where r.character_id = $1 order by d.decor_id",
    )
  #(credits, stacks.rows, decor)
}

// Whole server: the three new messages and the new entry message in a client flow no other test walks; the bytes, the real transaction and the relog need a socket and a database
pub fn the_owner_buys_uses_an_item_destroys_and_relogs_test() -> Nil {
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
  let port = login_support.ports(started).game_port
  let #(game, character) =
    game_wire_support.new_player_at_level(
      started:,
      number: 1,
      character_name: "Zed Qu",
      class_id: 4,
      level: 14,
    )
  let plot = world_entry_support.skyplot_place()
  character_support.move_to(
    pool:,
    character_id: character,
    world_id: start_place.world_id(plot),
    world_zone_id: start_place.world_zone_id(plot),
    position: game_wire_support.skyplot_entry,
  )
  craft_store_support.seed(
    pool:,
    sql: "insert into residence (character_id, housing_property_info_id) values ($1, $2)",
    params: [character, 35],
  )
  craft_store_support.seed(
    pool:,
    sql: "insert into character_currency (character_id, currency_type_id, amount) values ($1, 1, $2) on conflict (character_id, currency_type_id) do update set amount = excluded.amount",
    params: [character, 100_000],
  )
  craft_store_support.seed(
    pool:,
    sql: "insert into character_item (character_id, item2_id, location, bag_index, stack_count, charges) values ($1, $2, 1, 60, 2, 0)",
    params: [character, decor_item],
  )
  let #(entry, have) = enter(time:, game:, character:)
  assert decor_of(frames: entry) == [] as "the crate is empty"
  let #(realm, residence_id) = residence_of(frames: entry)

  // Buy decor 27 into the crate.
  let #(bought, have) =
    answered(
      time:,
      game:,
      have:,
      message_id: housing_decor_update.message_id,
      body: update_body(
        operation: 0,
        entry: entry_of(realm:, residence_id:, decor_id: 0, info: 27),
      ),
    )
  let assert [first] = decor_of(frames: bought) as "one decor is told"
  assert first
    == entry_of(realm:, residence_id:, decor_id: first.decor_id, info: 27)
  assert list.contains(ids(frames: bought), 0x0919) as "the money is told"

  // Use one of the two items.
  let assert [#(guid, _)] =
    craft_store_support.pairs(
      pool:,
      character:,
      sql: "select item_guid::bigint, 0 from character_item where character_id = $1 and item2_id = 15082",
    )
  let assert Ok(use_body) =
    housing_decor_item_use.encode(HousingDecorItemUse(item_guid: guid))
  let #(crated, have) =
    answered(
      time:,
      game:,
      have:,
      message_id: housing_decor_item_use.message_id,
      body: use_body,
    )
  let assert [second] = decor_of(frames: crated)
  assert second.housing_decor_info_id == 27 && second.decor_id != first.decor_id

  // Destroy the first.
  let #(destroyed, _) =
    answered(
      time:,
      game:,
      have:,
      message_id: housing_decor_update.message_id,
      body: update_body(operation: 2, entry: first),
    )
  assert decor_of(frames: destroyed)
    == [DecorEntry(..first, housing_decor_info_id: 0)]
    as "info id 0 removes the decor from the client's crate"
  assert stored(pool:, character:) == #(95_000, [1], [#(second.decor_id, 27)])
    as "5,000 credits, one of the stack and one decor left"

  game_client.close(game:)
  login_support.await_no_game_connection(started)
  let next =
    in_select(
      started:,
      port:,
      account: store.AccountId(path_unlock_support.account_of(pool:, character:)),
    )
  let #(again, _) = enter(time:, game: next, character:)
  assert decor_of(frames: again) == [second]
    as "the login sends the crate as the store holds it"
  game_client.close(game: next)
  login_support.stop(started)
}
