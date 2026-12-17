//// The daily login window on the whole server: a real connection, listener and store play a
//// character whose first entry of the day counts a login day, the client claims it with 0x78F,
//// and the next login's state holds the claim. Expected values come from these places.
//// - `opcode.0x96e`: the entry holds one 0x096E, written after the unit's burst; the first entry
////   of an account's day counts one login day (total 1), none claimed, key status 5 (Disabled).
//// - `opcode.0x78f` and `0x1403e0840`: the client sends the claim when a reward waits; the
////   server answers with the item it gives (0x0111), the state again with the last rewarded day
////   1 (0x096E), then the result (0x0970: operation 16, result 0 Ok), in that order.
//// - Day 1 of the client's DailyLoginReward table names AccountItem 180, a plain day (flags 1):
////   its Item2 83615 goes to the bags (Jim's decision of 2026-12-13).
//// - A second claim finds nothing waiting: the state again and the result GenericFail (1).
//// - The claim reaches the next login only when the store saved it: that entry's 0x096E holds
////   the last rewarded day 1.
//// The server's day comes from its clock, which this test does not move: it is the real day, so
//// a test that crosses UTC midnight between the two logins would see a second day counted.
//// Every wait is for bytes the server writes, with a deadline a passing test never reaches.

import bots/game_client
import character/world_entry_support as entry_support
import genesis_prime/data/message/account_operation_result.{
  AccountOperationResult,
}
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

const key_disabled = 5

const operation_request_rewards = 16

const day_ms = 86_400_000

// Whole server: the daily login claim: no layer below holds the real socket, the store's claim transaction and the next entry's burst together
pub fn daily_login_claim_walks_the_real_client_flow_test() -> Nil {
  use <- owned_test.run(60_000)
  let time = driven_time.new()
  let started = login_support.start(time:)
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
  let #(_, entered, have) =
    game_client.read_entry_and_update_kept(game:, have: <<>>)
  let assert [first] = entry_support.daily_login_updates(frames: [entered])
    as "opcode.0x96e: the entry holds one daily login state"
  assert first.login_days_total == 1
    as "the first entry of the day counts one login day"
  assert first.last_rewarded_day == 0 as "none is claimed"
  assert first.key_status == key_disabled as "the premium key is disabled"
  assert first.ms_until_next_day > 0 && first.ms_until_next_day <= day_ms
    as "the milliseconds to the next UTC midnight are within one day"
  // The client's claim: one 0x78F.
  game_client.send_world(game:, message_id: 0x078F, body: <<>>)
  let #(claimed, have) = read_settled(time:, game:, have:)
  assert list.map(claimed, fn(frame) { frame.message_id })
    |> list.filter(fn(id) { id == 0x0111 || id == 0x096E || id == 0x0970 })
    == [0x0111, 0x096E, 0x0970]
    as "the claim is answered by the item, the state, then the result"
  let assert [added] = entry_support.items_added(frames: claimed)
    as "one item is given"
  assert added.held_item.item.item_id == 83_615
    as "day 1 gives Item2 83615, the item of AccountItem 180"
  assert added.held_item.item.stack_count == 1 as "one of it"
  let assert [after] = entry_support.daily_login_updates(frames: claimed)
  assert after.last_rewarded_day == 1 as "the state says day 1 is claimed"
  assert entry_support.account_operation_results(frames: claimed)
    == [AccountOperationResult(operation: operation_request_rewards, result: 0)]
    as "opcode.0x970: operation 16, Ok"
  // A second claim: nothing waits.
  game_client.send_world(game:, message_id: 0x078F, body: <<>>)
  let #(again_claimed, _) = read_settled(time:, game:, have:)
  assert entry_support.items_added(frames: again_claimed) == []
    as "a second claim gives nothing"
  assert entry_support.account_operation_results(frames: again_claimed)
    == [AccountOperationResult(operation: operation_request_rewards, result: 1)]
    as "and is answered GenericFail"
  // The client leaves: the connection holds no more once its end is saved.
  game_client.close(game:)
  login_support.await_no_game_connection(started)
  // The next login of the same day: the state holds the claim and no new day.
  let next =
    in_select(
      started:,
      port:,
      account: AccountId(account_of(pool:, character:)),
    )
  send_play(game: next, character_id: character)
  let #(_, second, _have) =
    game_client.read_entry_and_update_kept(game: next, have: <<>>)
  let assert [again] = entry_support.daily_login_updates(frames: [second])
  assert again.login_days_total == 1 as "the same day counts nothing more"
  assert again.last_rewarded_day == 1 as "the claim was saved"
  game_client.close(game: next)
  login_support.stop(started)
}
