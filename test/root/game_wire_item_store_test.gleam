//// The item store on the whole server: a real connection, listener and store play a character
//// that opens the store, buys an offer, reads the history, takes the item and logs in again.
//// Expected values come from these places.
//// - `opcode.0x82d`, `opcode.0x988`, `opcode.0x98b`, `opcode.0x987`: the catalog.
//// - `opcode.0x82a`, `opcode.0x975`, `opcode.0x966`, `opcode.0x98c`, `Storefront.purchase_wait`:
////   the purchase, told as the new entry, the currency's total and the result.
//// - `opcode.0x82e`, `opcode.0x98e`: the history, asked with an empty body.
//// - `opcode.0x839`, `opcode.0x97c`, `opcode.0x970`: the take of the entry.
//// - `opcode.0x96d`: the next login lists the entries left; the character list's reply holds
////   the account's totals (`opcode.0x966`).
//// The offer is made up (test/support/store_catalog_support): AccountItem 180, a game item, for
//// 2 OmniBits. The setting `dev_commands` is on, to give the account its OmniBits. Every wait is
//// for bytes the server writes, with a deadline a passing test never reaches.

import bots/bot_frames
import bots/game_client
import bots/socket_read
import character/world_entry_support as entry_support
import genesis_prime/character/item_store/store_catalog.{OfferRow, Rows}
import genesis_prime/connection/state as connection_state
import genesis_prime/data/message/account_currency_list
import genesis_prime/data/message/account_item_added
import genesis_prime/data/message/account_item_take_request.{
  AccountItemTakeRequest,
}
import genesis_prime/data/message/bit_stream
import genesis_prime/data/message/float32
import genesis_prime/data/message/item_added
import genesis_prime/data/message/store_catalog_begin
import genesis_prime/data/message/store_catalog_end
import genesis_prime/data/message/store_catalog_offers
import genesis_prime/data/message/store_catalog_request.{StoreCatalogRequest}
import genesis_prime/data/message/store_error_code
import genesis_prime/data/message/store_history_request
import genesis_prime/data/message/store_purchase.{StorePurchase}
import genesis_prime/data/message/store_purchase_history
import genesis_prime/data/message/store_purchase_result.{StorePurchaseResult}
import genesis_prime/platform/login/guid
import genesis_prime/platform/socket/frame.{type Frame}
import genesis_prime/platform/store/store.{AccountId}
import genesis_prime/root/server
import gleam/list
import pog
import support/character_tables
import support/connection_rule_support as support
import support/driven_time
import support/game_wire_support.{new_player_at_level, read_settled, send_play}
import support/login_support
import support/path_unlock_support.{account_of}
import support/store_catalog_support
import tools/owned_test

fn shop() -> store_catalog.Catalog {
  let offer =
    OfferRow(..store_catalog_support.offer(id: 10, group: 1), account_item_ids: [
      180,
    ])
  let assert Ok(catalog) =
    store_catalog.select(
      rows: Rows(..store_catalog_support.rows(), offers: [offer]),
      tables: character_tables.content_tables(),
    )
    as "the made-up rows pass the check"
  catalog
}

/// The server's settings with the development commands on and the store selling `catalog`.
fn selling(
  settings: server.Settings,
  catalog: store_catalog.Catalog,
) -> server.Settings {
  let settings = login_support.with_dev_commands(settings)
  server.Settings(
    ..settings,
    game: server.Served(..settings.game, settings: fn() {
      connection_state.Settings(
        ..settings.game.settings(),
        store_catalog: catalog,
      )
    }),
  )
}

fn ids(frames: List(Frame)) -> List(Int) {
  list.map(frames, fn(frame) { frame.message_id })
}

fn history(
  frames: List(Frame),
) -> List(store_purchase_history.StorePurchaseHistory) {
  bot_frames.decoded(
    frames,
    store_purchase_history.message_id,
    store_purchase_history.decode,
  )
}

// Whole server: a new client flow no other test walks: the catalog, the purchase's transaction, the history, the take and the next login together
pub fn a_player_opens_the_store_buys_and_finds_it_after_a_new_login_test() -> Nil {
  use <- owned_test.run(60_000)
  let time = driven_time.new()
  let catalog = shop()
  let started = login_support.start_with(time:, change: selling(_, catalog))
  let pool = pog.named_connection(started.settings.pool.pool_name)
  let port = login_support.ports(started).game_port
  let #(game, character) =
    new_player_at_level(
      started:,
      number: 1,
      character_name: "Zed Qu",
      class_id: 4,
      level: 9,
    )
  send_play(game:, character_id: character)
  let #(_, have) = game_client.read_entry_kept(game:, have: <<>>)
  game_client.say(game:, text: "!currency account 6 10", chat_message_id: 1)
  let #(_, have) = read_settled(time:, game:, have:)

  game_client.send_world(
    game:,
    message_id: store_catalog_request.message_id,
    body: bit_stream.must(
      StoreCatalogRequest(language_number: 1),
      store_catalog_request.encode,
    ),
  )
  let #(opened, have) = read_settled(time:, game:, have:)
  assert ids(opened)
    == [
      store_catalog_begin.message_id,
      store_catalog_offers.message_id,
      store_catalog_end.message_id,
    ]

  game_client.send_world(
    game:,
    message_id: store_purchase.message_id,
    body: bit_stream.must(
      StorePurchase(10, 6, float32.to_bits(2.0), 1, 27, 1, character, 1),
      store_purchase.encode,
    ),
  )
  let #(bought, have) = read_settled(time:, game:, have:)
  assert ids(bought)
    == [
      account_item_added.message_id,
      account_currency_list.message_id,
      store_purchase_result.message_id,
    ]
  assert entry_support.account_currency_totals(frames: bought) == [[#(6, 8)]]
  assert bot_frames.decoded(
      bought,
      store_purchase_result.message_id,
      store_purchase_result.decode,
    )
    == [StorePurchaseResult(1, store_error_code.CatalogUnavailable)]
  let assert [new] = entry_support.account_item_additions(frames: bought)
  assert new.entry.account_item_id == 180

  game_client.send_world(
    game:,
    message_id: store_history_request.message_id,
    body: <<>>,
  )
  let #(listed, have) = read_settled(time:, game:, have:)
  let assert [first] = history(listed)
  let assert [row] = first.purchases as "one purchase"
  assert #(
      row.offer_name,
      row.account_currency_type_id,
      row.price,
      row.quantity,
    )
    == #("Made-up offer", 6, float32.to_bits(2.0), 1)

  game_client.send_world(
    game:,
    message_id: account_item_take_request.message_id,
    body: bit_stream.must(
      AccountItemTakeRequest(entry_id: new.entry.entry_id),
      account_item_take_request.encode,
    ),
  )
  let #(taken, _) = read_settled(time:, game:, have:)
  assert list.contains(ids(taken), item_added.message_id)

  game_client.close(game:)
  login_support.await_no_game_connection(started)
  let account = AccountId(account_of(pool:, character:))
  // The character list's reply, which holds the account's totals.
  game_wire_support.hold_session_key(
    started:,
    account:,
    login_name: "jim",
    game_account_id: support.jim().game_account_id,
    key: support.guid_of(1),
  )
  let next =
    game_client.connect(
      port:,
      account_id: game_wire_support.account_number(account),
      session_key: guid.to_wire(support.guid_of(1)),
      account_name: "jim",
      limit: socket_read.Open,
    )
  game_client.send(game: next, message_id: 0x07E0, body: <<>>)
  let list_reply = game_client.read(game: next, count: 5)
  assert entry_support.account_currency_totals(frames: list_reply)
    == [[#(6, 8)]]
    as "the balance holds"
  send_play(game: next, character_id: character)
  let #(entry, have) = game_client.read_entry_kept(game: next, have: <<>>)
  assert entry_support.account_item_lists(frames: entry) == []
    as "the taken entry is gone"
  assert list.any(entry_support.items_added(frames: entry), fn(added) {
    added.held_item.item.item_id == 83_615
  })
    as "the item AccountItem 180 gives is in the bags"
  game_client.send_world(
    game: next,
    message_id: store_history_request.message_id,
    body: <<>>,
  )
  let #(again, _) = read_settled(time:, game: next, have:)
  assert history(again) == [first] as "the history holds"
  game_client.close(game: next)
  login_support.stop(started)
}
