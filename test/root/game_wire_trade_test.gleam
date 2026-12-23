//// An invite and its cancel, and a swap, between two bots in the world over real sockets: the
//// cipher, the 0x038C wrapper, each connection, unit and character, the trades service, the
//// store and the routes between them. Expected values come from these places.
//// - `opcode.0x192`, `opcode.0x193`: the client names the partner's unit and is shown the
////   inviter's unit.
//// - `opcode.0x18f`, `opcode.0x196`: the cancel, and the result 2 PlayerCanceled with the end
////   flag.
//// - `opcode.0x18d`, `opcode.0x197`, `opcode.0x190`: the client offers an item by its guid and
////   an amount of credits, and commits; 11 FinishedSuccess ends the trade, and each
////   character's next login finds what the swap left.

import bots/bot_frames
import bots/game_client
import bots/group_bot
import bots/item_bot
import genesis_prime/data/message/trade_accept.{TradeAccept}
import genesis_prime/data/message/trade_cancel.{TradeCancel}
import genesis_prime/data/message/trade_commit.{TradeCommit}
import genesis_prime/data/message/trade_invite.{TradeInvite}
import genesis_prime/data/message/trade_invited
import genesis_prime/data/message/trade_item_add.{TradeItemAdd}
import genesis_prime/data/message/trade_item_added
import genesis_prime/data/message/trade_money_changed
import genesis_prime/data/message/trade_money_set.{TradeMoneySet}
import genesis_prime/data/message/trade_result.{TradeResult}
import gleam/dynamic/decode
import gleam/list
import pog
import support/driven_time
import support/game_wire_support.{
  two_players_enter_one_map, two_players_enter_seeded, unit_of,
}
import support/login_support
import tools/owned_test

/// Item2 20791, rations, which may be given away.
const rations = 20_791

fn execute(pool: pog.Connection, sql: String, values: List(Int)) -> Nil {
  let query =
    list.fold(values, pog.query(sql), fn(query, value) {
      pog.parameter(query, pog.int(value))
    })
  let assert Ok(_) = pog.execute(query, pool) as "the row is stored"
  Nil
}

fn set_credits(pool: pog.Connection, character: Int, amount: Int) -> Nil {
  execute(
    pool,
    "insert into character_currency (character_id, currency_type_id, amount) values ($1, 1, $2) on conflict (character_id, currency_type_id) do update set amount = excluded.amount",
    [character, amount],
  )
}

fn stored_credits(pool: pog.Connection, character: Int) -> Int {
  let assert Ok(pog.Returned(rows: [credits], ..)) =
    pog.query(
      "select amount from character_currency where character_id = $1 and currency_type_id = 1",
    )
    |> pog.parameter(pog.int(character))
    |> pog.returning(decode.at([0], decode.int))
    |> pog.execute(pool)
    as "the character's credits"
  credits
}

/// The guids of the stacks of rations among the items the frames add.
fn rations_in(frames) -> List(Int) {
  item_bot.answer_in(frames:).added
  |> list.filter_map(fn(added) {
    case added.item.item_id == rations {
      True -> Ok(added.item.item_guid)
      False -> Error(Nil)
    }
  })
}

/// Reads the client's frames up to the 0x196 with this result, and gives the bytes read.
/// Results can arrive together in one read, so all of them are looked at.
fn awaited(game: game_client.Game, have: BitArray, result: Int) -> BitArray {
  let #(_, have) =
    game_client.read_until(game:, have:, found: fn(frames) {
      bot_frames.decoded(frames, trade_result.message_id, trade_result.decode)
      |> list.any(fn(told) { told.result == result })
    })
  have
}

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

fn send(
  game: game_client.Game,
  message_id: Int,
  encoded: Result(BitArray, error),
) -> Nil {
  game_client.send_encoded(game:, message_id:, encoded:)
}

// Whole server: a trade from the invite to the next login of each: no layer below holds the sockets, both connections, the service, the store's transaction and the relog together
pub fn two_players_swap_an_item_for_credits_and_keep_them_over_a_relog_test() -> Nil {
  use <- owned_test.run(60_000)
  let time = driven_time.new()
  let started = login_support.start(time:)
  let pool = pog.named_connection(started.settings.pool.pool_name)
  let entered =
    two_players_enter_seeded(started:, seed: fn(first, second) {
      execute(
        pool,
        "insert into character_item (character_id, item2_id, location, bag_index, stack_count, charges) values ($1, $2, 1, 10, 3, 0)",
        [first, rations],
      )
      set_credits(pool, first, 100)
      set_credits(pool, second, 500)
    })
  let second_unit = unit_of(entered.seen_second)
  let assert [stack] = rations_in(entered.first_burst)
    as "the first enters with the stack of rations"
  send(
    entered.first,
    trade_invite.message_id,
    trade_invite.encode(TradeInvite(partner_unit_id: second_unit)),
  )
  let #(_, second_have) =
    group_bot.await(
      game: entered.second,
      have: entered.second_have,
      message_id: trade_invited.message_id,
      decode: trade_invited.decode,
    )
  send(
    entered.second,
    trade_accept.message_id,
    trade_accept.encode(TradeAccept),
  )
  let first_have = awaited(entered.first, entered.first_have, 3)
  let second_have = awaited(entered.second, second_have, 3)

  send(
    entered.first,
    trade_item_add.message_id,
    trade_item_add.encode(TradeItemAdd(item_guid: stack)),
  )
  let #(added, second_have) =
    group_bot.await(
      game: entered.second,
      have: second_have,
      message_id: trade_item_added.message_id,
      decode: trade_item_added.decode,
    )
  assert added.item_guid == stack
  send(
    entered.second,
    trade_money_set.message_id,
    trade_money_set.encode(TradeMoneySet(amount: 500)),
  )
  let #(money, first_have) =
    group_bot.await(
      game: entered.first,
      have: first_have,
      message_id: trade_money_changed.message_id,
      decode: trade_money_changed.decode,
    )
  assert money.amount == 500
  let #(_, second_have) =
    group_bot.await(
      game: entered.second,
      have: second_have,
      message_id: trade_money_changed.message_id,
      decode: trade_money_changed.decode,
    )
  // Past the time in which a commit is not taken after the partner's change.
  driven_time.advance(time:, ms: 1000)
  send(entered.first, trade_commit.message_id, trade_commit.encode(TradeCommit))
  send(
    entered.second,
    trade_commit.message_id,
    trade_commit.encode(TradeCommit),
  )
  let first_have = awaited(entered.first, first_have, 11)
  let second_have = awaited(entered.second, second_have, 11)

  let #(first_again, _) =
    game_client.camp_and_play(
      game: entered.first,
      have: first_have,
      character_id: entered.first_character,
    )
  let #(second_again, _) =
    game_client.camp_and_play(
      game: entered.second,
      have: second_have,
      character_id: entered.second_character,
    )
  assert rations_in(first_again) == []
  assert rations_in(second_again) == [stack]
  assert stored_credits(pool, entered.first_character) == 600
  assert stored_credits(pool, entered.second_character) == 0
  game_client.close(game: entered.second)
  game_client.close(game: entered.first)
  login_support.stop(entered.started)
}
