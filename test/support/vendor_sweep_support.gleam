//// The vendor sweep on a whole server: a character of the faction a vendor is friendly to stands
//// beside the vendor on a server of its own whose vendors are read from the migrated database,
//// and the sweep (`bots/vendor_sweep`) opens its window and buys and sells each item it lists.
//// Each vendor is swept once and kept for the run's other tests.

import bots/bot_frames
import bots/game_client
import bots/item_bot
import bots/vendor_sweep
import bots/vendor_sweep/expect.{type Expected}
import bots/vendor_sweep/gate
import genesis_prime/character/character_frame
import genesis_prime/character/item/currency
import genesis_prime/character/vendor/vendor.{type ItemRow}
import genesis_prime/character/vendor/vendor_sale
import genesis_prime/connection/state as connection_state
import genesis_prime/data/message/buyback_added
import genesis_prime/data/message/buyback_entry.{type BuybackEntry}
import genesis_prime/data/message/buyback_list
import genesis_prime/data/message/item_action_failed
import genesis_prime/data/message/shared_item
import genesis_prime/data/table/creature2
import genesis_prime/data/table/id.{Creature2Id, Item2Id}
import genesis_prime/platform/socket/frame.{type Frame, Frame}
import genesis_prime/platform/store/store
import genesis_prime/root/content/vendor as content_vendor
import genesis_prime/root/server
import genesis_prime/shared/creature/creature_spawn
import genesis_prime/shared/creature/spawn
import genesis_prime/shared/item/buyback
import gleam/int
import gleam/list
import gleam/result
import gleam/string
import pog
import shared/creature/spawn_support
import support/character_tables
import support/client_tables
import support/content_support
import support/database_support
import support/driven_time
import support/game_wire_support
import support/loadout_support
import support/login_support

/// The credits a character holds when it starts: more than one lot of everything a vendor lists
/// costs (398,310 at a vendbot), since the sweep sells the second lot for less than it paid, and
/// less than the most a character may hold (GameFormula 1115), over which a sale pays nothing.
pub const ample_credits = 450_000

/// What one vendor's sweep gave.
pub type VendorRun {
  VendorRun(
    creature_id: Int,
    /// The Creature2 row's faction.
    vendor_faction: Int,
    /// The faction of the character that stood by the vendor.
    player_faction: Int,
    credits: Int,
    expected: List(Expected),
    rows: List(vendor_sweep.Row),
    /// The Buyback list (0xBC) the window sent when it was opened again after the sweep.
    buyback: List(BuybackEntry),
  )
}

/// The vendors the migrations insert: their creature, their multipliers and every stock row,
/// read from a migrated database once for the run.
fn stored() -> #(List(vendor.VendorRow), List(ItemRow)) {
  database_support.once("vendor_sweep_stored_rows", fn() {
    let database = database_support.new_database(on: database_support.shared())
    let db = content_support.connect(database:)
    let assert Ok(vendors) = content_vendor.vendor_rows(db)
      as "the migrated database holds the vendor rows"
    let assert Ok(items) = content_vendor.item_rows(db)
      as "the migrated database holds the vendor_item rows"
    #(vendors, items)
  })
}

/// Every `vendor_item` row the migrations insert, in creature and position order, read from a
/// migrated database.
pub fn item_rows() -> List(ItemRow) {
  stored().1
}

/// The expectation of every `vendor_item` row, from the client's raw rows, built once for the run.
pub fn expectations() -> List(Expected) {
  database_support.once("vendor_sweep_expectations", fn() {
    let assert Ok(rows) =
      expect.of_rows(
        tables: client_tables.shared(),
        vendors: stored().0,
        rows: item_rows(),
      )
      as "every stock row names rows the client's tables hold"
    rows
  })
}

/// The faction of the character that stands by a vendor: the Dominion's (166) for a vendor of
/// the Dominion (170, or 166 itself), the Exile's (167) for one of the Exile (171) and for one of
/// faction 219, which the client holds friendly to both (Faction2Relationship 726: level 10 with
/// 165, the parent of 166 and 167). A vendor of any other faction stops the run, since no
/// friendly faction is known for it.
pub fn friendly_faction(vendor_faction vendor_faction: Int) -> Int {
  case vendor_faction {
    166 | 170 -> 166
    171 | 219 -> 167
    other -> panic as { "no friendly faction for " <> int.to_string(other) }
  }
}

/// The creature's Creature2 row of the tables the server runs on.
fn creature_row(creature_id creature_id: Int) -> creature2.Creature2 {
  let assert Ok(row) =
    creature2.get(
      tables: character_tables.shared(),
      id: Creature2Id(creature_id),
    )
    as "the vendor's creature has a Creature2 row"
  row
}

/// The spawn of the vendor beside the player: its row's own faction, display and outfit as
/// the Creature2 row gives them.
fn spawn_of(
  creature creature: creature2.Creature2,
  vendors vendors: vendor.Vendors,
) -> creature_spawn.Spawn {
  let looks = spawn.looks(tables: character_tables.shared())
  game_wire_support.beside_the_player(
    row: spawn.Row(
      ..spawn_support.beast_row(number: 10_706),
      creature_id: creature.id,
      display_info_id: spawn.first_display(
          looks:,
          group: creature.creature2_display_group_id,
        )
        |> result.unwrap(0),
      outfit_info_id: spawn.first_outfit(
          looks:,
          group: creature.creature2_outfit_group_id,
        )
        |> result.unwrap(0),
      faction_id: creature.faction_id,
      base_faction_id: creature.faction_id,
    ),
    vendors:,
    edge_gap: 3.0,
    ahead: False,
  )
}

/// One vendor swept by a character of this faction holding these credits, on a server and a
/// database of their own, made once for the run: the tests that name the same vendor, faction
/// and credits share one sweep.
pub fn run_vendor(
  creature_id creature_id: Int,
  player_faction player_faction: Int,
  credits credits: Int,
) -> VendorRun {
  let key =
    string.join(
      [
        "vendor_sweep_run",
        int.to_string(creature_id),
        int.to_string(player_faction),
        int.to_string(credits),
      ],
      "_",
    )
  database_support.once(key, fn() {
    sweep_vendor(creature_id:, player_faction:, credits:)
  })
}

fn sweep_vendor(
  creature_id creature_id: Int,
  player_faction player_faction: Int,
  credits credits: Int,
) -> VendorRun {
  let #(vendor_rows, item_rows) = stored()
  let tables = character_tables.shared()
  let assert Ok(vendors) =
    vendor.select(
      vendors: list.filter(vendor_rows, fn(row) {
        row.creature_id == creature_id
      }),
      items: list.filter(item_rows, fn(row) { row.creature_id == creature_id }),
      tables:,
    )
    as "the vendor's rows are of the client's tables"
  let creature = creature_row(creature_id:)
  let time = driven_time.new()
  let started =
    login_support.start_with(time:, change: fn(settings) {
      server.Settings(
        ..settings,
        game: server.Served(..settings.game, settings: fn() {
          connection_state.Settings(
            ..settings.game.settings(),
            tables:,
            vendors:,
          )
        }),
        world: server.World(
          ..settings.world,
          spawns: spawn_support.key_in(
            world_id: 1387,
            spawns: [spawn_of(creature:, vendors:)],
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
      character_name: "Zed Qu",
      class_id: 4,
      level: 9,
    )
  let assert Ok(_) =
    pog.query("update character set faction_id = $2 where character_id = $1")
    |> pog.parameter(pog.int(character))
    |> pog.parameter(pog.int(player_faction))
    |> pog.execute(pool)
    as "the character is of the faction"
  let assert Ok(_) =
    pog.query(
      "insert into character_currency (character_id, currency_type_id, amount) values ($1, 1, $2)",
    )
    |> pog.parameter(pog.int(character))
    |> pog.parameter(pog.int(credits))
    |> pog.execute(pool)
    as "the character holds credits"
  game_wire_support.send_play(game:, character_id: character)
  let #(entry, have) =
    game_client.read_until(game:, have: <<>>, found: fn(frames) {
      game_client.entry_ended(frames)
      && list.length(game_client.creatures_created_in(frames:)) >= 1
    })
  let assert Ok(unit) =
    game_client.creatures_created_in(frames: entry)
    |> list.find(fn(unit) { unit.creature_id == creature_id })
    as "the vendor is in sight"
  let expected =
    list.filter(expectations(), fn(row) { row.creature_id == creature_id })
  let #(rows, have) =
    vendor_sweep.sweep(
      seat: vendor_sweep.Seat(
        game:,
        have:,
        unit_id: unit.unit_id,
        credits:,
        wait: fn(ms) { driven_time.advance(time:, ms:) },
      ),
      expected:,
    )
  // The sweep read up to its last pong; the window opened again sends the list.
  let #(opening, _, _) =
    item_bot.try_open_vendor(game:, have:, unit_id: unit.unit_id)
  let buyback =
    bot_frames.decoded(
      opening.frames,
      buyback_list.message_id,
      buyback_list.decode,
    )
    |> list.flat_map(fn(list) { list.entries })
  login_support.stop(started)
  VendorRun(
    creature_id:,
    vendor_faction: creature.faction_id,
    player_faction:,
    credits:,
    expected:,
    rows:,
    buyback:,
  )
}

/// Every vendor the migrations insert, each swept by a character of the faction it is friendly to with ample
/// credits.
pub fn run_of_all() -> List(VendorRun) {
  list.map(vendor_creatures(), fn(creature_id) {
    run_vendor(
      creature_id:,
      player_faction: friendly_faction(
        vendor_faction: creature_row(creature_id:).faction_id,
      ),
      credits: ample_credits,
    )
  })
}

/// The creatures of the vendors the migrations insert, in creature order, from the stored rows.
fn vendor_creatures() -> List(Int) {
  list.map(stored().1, fn(row) { row.creature_id }) |> list.unique
}

/// The run as the gate reads it: the vendors it seated and a line for each stock row.
pub fn gate_run(runs runs: List(VendorRun)) -> gate.Run {
  gate.Run(
    seated: list.map(runs, fn(run) { run.creature_id }),
    lines: list.flat_map(runs, fn(run) { vendor_sweep.lines(rows: run.rows) }),
  )
}

/// A 0x919 that sets the credits to `total`.
pub fn credits_frame(total total: Int) -> Frame {
  currency.changed_frame(currency_type_id: 1, total:)
}

/// A 0x106 with the code.
pub fn error_frame(code code: Int) -> Frame {
  character_frame.generic_error_frame(code:)
}

/// A 0x56A that refuses an item action with the code.
pub fn item_refused_frame(code code: Int) -> Frame {
  let assert Ok(body) =
    item_action_failed.encode(item_action_failed.ItemActionFailed(
      unread_1: 0,
      code:,
    ))
    as "0x56A encodes"
  Frame(message_id: item_action_failed.message_id, body:)
}

/// A 0x111 that adds a stack of the item in the first bag slot, as a vendor's sale of it does.
pub fn added_frame(item2_id item2_id: Int, count count: Int) -> Frame {
  loadout_support.added_for(
    item: shared_item.SharedItem(
      ..loadout_support.item(location: 0, index: 0, id: item2_id),
      stack_count: count,
    ),
    reason: 49,
  )
}

/// A 0xBA that adds one stack of the item to the Buyback list, sold for `amount` credits.
pub fn buyback_frame(
  item2_id item2_id: Int,
  quantity quantity: Int,
  amount amount: Int,
) -> Frame {
  let assert Ok(body) =
    buyback_added.encode(
      buyback_added.BuybackAdded(entry: vendor_sale.buyback_entry_message(
        tables: character_tables.shared(),
        entry: buyback.BuybackEntry(
          buyback_id: 1,
          item2_id: Item2Id(item2_id),
          item_guid: 1,
          quantity:,
          words: store.plain_words,
          currency_type_id: 1,
          amount:,
        ),
      )),
    )
    as "0xBA encodes"
  Frame(message_id: buyback_added.message_id, body:)
}
