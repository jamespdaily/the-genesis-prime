//// The account inventory on the whole server: a real connection, listener and store play a
//// character, a development command gives its account entries, the client takes one of an item
//// and one of a currency with 0x839, and the next login lists what is left. Expected values come
//// from these places.
//// - `opcode.0x975`: a new entry of a character in the world is told by one 0x0975.
//// - `opcode.0x839`: the take names the entry by its 64-bit id.
//// - `opcode.0x97c` and `opcode.0x970`: a saved take removes the entry (0x097C), then answers
////   operation 3, TakeItem, with result 0, Ok, then gives the item (0x0111) or the currency
////   (0x0966 with the total before, 0x0967 with the total after, both before the 0x0970).
//// - `opcode.0x96d` and `opcode.0x96d.order`: the next login's burst lists the entries left, and
////   then the totals of the currencies they name.
//// - AccountItem 1 gives Item2 175 to a living player, 2485 five of currency 14, 2486 seven and
////   3085 one of entitlement 75, told by 0x0973 and by the next login's 0x0968 (`opcode.0x973`,
////   `opcode.0x968`).
//// The setting `dev_commands` is on, as the play container sets it. Every wait is for bytes the
//// server writes, with a deadline a passing test never reaches.

import bots/game_client
import character/world_entry_support as entry_support
import genesis_prime/data/message/account_item_take_request.{
  AccountItemTakeRequest,
}
import genesis_prime/data/message/account_operation_result.{
  AccountOperationResult,
}
import genesis_prime/data/message/bit_stream
import genesis_prime/platform/socket/frame.{type Frame}
import genesis_prime/platform/store/store.{AccountId}
import gleam/list
import pog
import support/driven_time
import support/game_wire_support.{
  in_select, new_player_at_level, read_settled, send_play,
}
import support/login_support
import support/path_unlock_support.{account_of}
import tools/owned_test

const operation_take_item = 3

const id_added = 0x0975

const id_removed = 0x097c

const id_result = 0x0970

const id_items_added = 0x0111

const id_currency_list = 0x0966

const id_currency_total = 0x0967

const id_entitlement_changed = 0x0973

/// The ids of the account inventory's frames and of what a take gives, in the order written.
fn told(frames frames: List(Frame)) -> List(Int) {
  list.map(frames, fn(frame) { frame.message_id })
  |> list.filter(list.contains(
    [
      id_added,
      id_removed,
      id_result,
      id_items_added,
      id_currency_list,
      id_currency_total,
      id_entitlement_changed,
    ],
    _,
  ))
}

/// The client's take of an entry.
fn take(game game: game_client.Game, entry_id entry_id: Int) -> Nil {
  game_client.send_world(
    game:,
    message_id: 0x0839,
    body: bit_stream.must(
      AccountItemTakeRequest(entry_id:),
      account_item_take_request.encode,
    ),
  )
}

// Whole server: the take of an account entry: no layer below holds the real socket, the store's take transaction and the next login's list together
pub fn an_account_item_given_taken_and_read_again_after_a_relog_test() -> Nil {
  use <- owned_test.run(60_000)
  let time = driven_time.new()
  let started =
    login_support.start_with(time:, change: login_support.with_dev_commands)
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
  let #(burst, have) = game_client.read_entry_kept(game:, have: <<>>)
  assert entry_support.account_item_lists(frames: burst) == []
    as "a new account holds nothing"

  // Three entries: an item, and two of a currency.
  let give = fn(have, account_item_id: String, chat_message_id) {
    game_client.say(
      game:,
      text: "!account-item " <> account_item_id,
      chat_message_id:,
    )
    let #(frames, have) = read_settled(time:, game:, have:)
    let assert [new] = entry_support.account_item_additions(frames:)
      as "opcode.0x975: one new entry"
    #(new.entry.entry_id, have)
  }
  let #(item, have) = give(have, "1", 1)
  let #(coins, have) = give(have, "2485", 2)
  let #(more_coins, have) = give(have, "2486", 3)
  // And one of an entitlement, the realm bank's slots.
  let #(slots, have) = give(have, "3085", 4)

  take(game:, entry_id: item)
  let #(taken, have) = read_settled(time:, game:, have:)
  assert told(taken) == [id_removed, id_result, id_items_added]
  assert entry_support.account_operation_results(frames: taken)
    == [AccountOperationResult(operation: operation_take_item, result: 0)]
  let assert [added] = entry_support.items_added(frames: taken)
  assert added.held_item.item.item_id == 175 as "row 1 gives Item2 175"

  take(game:, entry_id: coins)
  let #(taken, have) = read_settled(time:, game:, have:)
  assert told(taken)
    == [id_removed, id_currency_list, id_currency_total, id_result]

  take(game:, entry_id: slots)
  let #(taken, _) = read_settled(time:, game:, have:)
  assert told(taken) == [id_removed, id_entitlement_changed, id_result]
  let assert [changed] =
    entry_support.account_entitlement_changes(frames: taken)
  assert #(changed.entitlement_id, changed.count) == #(75, 1)

  game_client.close(game:)
  login_support.await_no_game_connection(started)
  let next =
    in_select(
      started:,
      port:,
      account: AccountId(account_of(pool:, character:)),
    )
  send_play(game: next, character_id: character)
  let #(second, _) = game_client.read_entry_kept(game: next, have: <<>>)
  let assert [left] = entry_support.account_item_lists(frames: second)
    as "opcode.0x96d: the burst holds one list"
  assert list.map(left.entries, fn(entry) {
      #(entry.entry_id, entry.account_item_id)
    })
    == [#(more_coins, 2486)]
    as "the two taken entries are gone and the third is kept"
  let assert [totals] = entry_support.account_currency_lists(frames: second)
    as "opcode.0x966: the totals follow the list"
  assert list.map(totals.entries, fn(total) {
      #(total.account_currency_type_id, total.total)
    })
    == [#(14, 5)]
    as "the taken currency was saved"
  let assert [entitlements] =
    entry_support.account_entitlement_lists(frames: second)
    as "opcode.0x968: the burst holds the stored entitlements"
  assert list.map(entitlements.entitlements, fn(held) {
      #(held.entitlement_id, held.count)
    })
    == [#(75, 1)]
    as "the taken entitlement was saved, its last entry gone"
  game_client.close(game: next)
  login_support.stop(started)
}
