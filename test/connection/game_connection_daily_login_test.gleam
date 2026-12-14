//// The game connection's daily login window: what world entry writes and the messages the
//// client sends for it, run as the pure rule (`genesis_prime/connection/connection`). Expected
//// values come from these places.
//// - `opcode.0x96e`: the state the server tells the client; the client's window opens from it, so
////   it is in the entry burst of a player in the world. The test character is the first entry of
////   its account's day, so one login day is counted and none is claimed. The key status is 5,
////   Disabled (`ui_key_status`), because the premium lockbox key is a later step.
//// - `opcode.0x79e`: the client sends the key claim only at key status 4 (Available), and the
////   server tells it status 5, so the message is a whole frame the server has no row for: it is
////   logged as unhandled and the connection goes on. The body is empty.

import character/world_entry_support
import genesis_prime/data/message/premium_lockbox_key_request.{
  PremiumLockboxKeyRequest,
}
import gleam/list
import gleam/option.{None, Some}
import support/connection_rule_support as support
import support/game_connection_support
import tools/owned_test

const day_ms = 86_400_000

const key_disabled = 5

pub fn world_entry_sends_daily_login_update_test() -> Nil {
  use <- owned_test.run(60_000)
  let #(_, taken) =
    game_connection_support.entered_as(
      game_connection_support.world_character(),
    )
  let ids = game_connection_support.written_ids(taken)
  assert list.contains(ids, 0x096E)
    as "the entry burst writes the daily login state"
  let frames =
    game_connection_support.heard(
      taken:,
      cipher: game_connection_support.keyed(),
    )
  let assert [update] = world_entry_support.daily_login_updates(frames:)
    as "one update"
  assert update.login_days_total == 1
    as "the entry counts the account's first login day"
  assert update.last_rewarded_day == 0 as "no day is claimed"
  assert update.key_status == key_disabled as "the premium key is disabled"
  assert update.ms_until_next_day > 0 && update.ms_until_next_day <= day_ms
    as "the time to the next day is within one day"
}

pub fn premium_lockbox_key_request_is_logged_unhandled_test() -> Nil {
  use <- owned_test.run(60_000)
  // The body is empty (`opcode.0x79e`).
  assert premium_lockbox_key_request.decode(<<>>)
    == Ok(PremiumLockboxKeyRequest)
    as "the request has an empty body"
  assert premium_lockbox_key_request.encode(PremiumLockboxKeyRequest)
    == Ok(<<>>)
    as "and writes none"
  assert premium_lockbox_key_request.message_id == 0x079E
  let #(_, taken) =
    game_connection_support.read(
      game_connection_support.in_world(),
      game_connection_support.keyed_world_message(
        message_id: premium_lockbox_key_request.message_id,
        body: <<>>,
      ),
    )
  assert support.unhandled_ids(taken) == [Some(#("unhandled", 0x079E))]
    as "the connection has no row for it, so it is logged unhandled"
  assert support.asked(taken) == None
    && support.writes(taken) == []
    && !support.stops(taken)
    as "and goes on, asking nothing and writing nothing"
}
