//// An invite and its cancel between two bots in the world over real sockets: the cipher, the
//// 0x038C wrapper, each connection, unit and character, the trades service and the routes
//// between them. Expected values come from these places.
//// - `opcode.0x192`, `opcode.0x193`: the client names the partner's unit and is shown the
////   inviter's unit.
//// - `opcode.0x18f`, `opcode.0x196`: the cancel, and the result 2 PlayerCanceled with the end
////   flag.

import bots/game_client
import bots/group_bot
import genesis_prime/data/message/trade_cancel.{TradeCancel}
import genesis_prime/data/message/trade_invite.{TradeInvite}
import genesis_prime/data/message/trade_invited
import genesis_prime/data/message/trade_result.{TradeResult}
import gleam/list
import support/driven_time
import support/game_wire_support.{two_players_enter_one_map, unit_of}
import support/login_support
import tools/owned_test

// Whole server: two bots in one map invite and cancel over real sockets, which holds the order of the tells between the two connections, their units and the trades service as no layer below does
pub fn two_players_open_and_cancel_a_trade_test() -> Nil {
  use <- owned_test.run(60_000)
  let time = driven_time.new()
  let entered = two_players_enter_one_map(time:)
  let second_unit = unit_of(entered.seen_second)
  // The second client's burst ends with the 0x262 of the first player.
  let assert Ok(seen_first) =
    list.last(
      list.filter(entered.second_burst, fn(frame) { frame.message_id == 0x0262 }),
    )
  let first_unit = unit_of(seen_first)

  game_client.send_encoded(
    game: entered.first,
    message_id: trade_invite.message_id,
    encoded: trade_invite.encode(TradeInvite(partner_unit_id: second_unit)),
  )
  let #(invite, second_have) =
    group_bot.await(
      game: entered.second,
      have: entered.second_have,
      message_id: trade_invited.message_id,
      decode: trade_invited.decode,
    )
  assert invite.inviter_unit_id == first_unit

  game_client.send_encoded(
    game: entered.first,
    message_id: trade_cancel.message_id,
    encoded: trade_cancel.encode(TradeCancel),
  )
  let #(first_told, _) =
    group_bot.await(
      game: entered.first,
      have: entered.first_have,
      message_id: trade_result.message_id,
      decode: trade_result.decode,
    )
  let #(second_told, _) =
    group_bot.await(
      game: entered.second,
      have: second_have,
      message_id: trade_result.message_id,
      decode: trade_result.decode,
    )
  assert first_told == TradeResult(result: 2, ended: 1)
  assert second_told == TradeResult(result: 2, ended: 1)
  game_client.close(game: entered.second)
  game_client.close(game: entered.first)
  login_support.stop(entered.started)
}
