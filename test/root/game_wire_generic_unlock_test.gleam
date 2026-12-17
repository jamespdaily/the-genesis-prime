//// A dye used on the client's unlock request on the whole server: a real connection, listener and
//// store play a character holding Item2 29004, which sends 0x0400 for it, gets its set's entry and
//// the result, and finds the entry listed after a relog. Expected values come from these places.
//// - `0x1404528b0` (the client's sender) and the registration `0x14006c290`: 0x0400 is an item
////   place, a 9-bit location then a 32-bit bag index (6 bytes). The expected bytes are laid out
////   by `message_support.packed` from those widths.
//// - Item2 29004 holds GenericUnlockSet 101, whose one entry is GenericUnlockEntry 101, one in a
////   stack and one charge (`table_rows -- Item2 29004`).
//// - `0x140452a30`: the reply is 0x0982 with the entry and 0x0985 with the result 1, "Unlock
////   Granted!". Every reply is decoded by the codec the client's reader widths give.
//// - `Item.CodeEnumItemUpdateReason`: the used-up item is told by a 0x0148 of reason 1.
//// - `0x140452d90`: the next play's entry burst holds one 0x0981 with the entry.
//// Marked guess: a used dye is used up.
//// Every wait is for bytes the server writes, with a deadline a passing test never reaches.

import bots/bot_frames
import bots/game_client
import genesis_prime/data/message/generic_unlock_added
import genesis_prime/data/message/generic_unlock_list
import genesis_prime/data/message/generic_unlock_result
import genesis_prime/data/message/item_removed
import genesis_prime/platform/socket/frame.{type Frame}
import genesis_prime/platform/store/store.{AccountId}
import gleam/dynamic/decode
import gleam/list
import pog
import support/driven_time
import support/game_wire_support.{
  await_settled, in_select, new_player_at_level, send_play,
}
import support/login_support
import support/message_support
import support/path_unlock_support.{account_of}
import tools/owned_test

const dye = 29_004

const entry = 101

const request_id = 0x0400

fn ids(frames frames: List(Frame)) -> List(Int) {
  list.map(frames, fn(frame) { frame.message_id })
}

fn count_of(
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

// Whole server: a dye used on the client's unlock request: no layer below holds the socket, the store's commit of the item's removal with the account's entry and the next entry's burst together
pub fn dye_use_whole_server_test() -> Nil {
  use <- owned_test.run(60_000)
  let time = driven_time.new()
  let started =
    login_support.start_with(time:, change: fn(settings) { settings })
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
  let assert Ok(_) =
    pog.query(
      "insert into character_item (character_id, item2_id, location, bag_index, stack_count, charges) values ($1, $2, 1, 0, 1, 1)",
    )
    |> pog.parameter(pog.int(character))
    |> pog.parameter(pog.int(dye))
    |> pog.execute(pool)
    as "the dye was stored"
  send_play(game:, character_id: character)
  let #(burst, have) = game_client.read_entry_kept(game:, have: <<>>)
  assert !list.contains(ids(frames: burst), generic_unlock_list.message_id)
    as "an account holding no entry is sent no list"
  game_client.send_world(
    game:,
    message_id: request_id,
    body: message_support.packed([#(9, 1), #(32, 0)]),
  )
  let #(reply, _) =
    await_settled(
      time:,
      game:,
      have:,
      what: "the unlock's 0x0985",
      found: fn(frames) {
        list.contains(ids(frames:), generic_unlock_result.message_id)
      },
    )
  let assert [added] =
    bot_frames.decoded(
      reply,
      generic_unlock_added.message_id,
      generic_unlock_added.decode,
    )
    as "one 0x0982"
  assert added.entry_id == entry as "it gives the set's entry"
  let assert [result] =
    bot_frames.decoded(
      reply,
      generic_unlock_result.message_id,
      generic_unlock_result.decode,
    )
    as "one 0x0985"
  assert result.result == 1 as "the result is 1, Unlock Granted"
  assert list.filter(ids(frames: reply), fn(id) {
      id == generic_unlock_added.message_id
      || id == generic_unlock_result.message_id
    })
    == [generic_unlock_added.message_id, generic_unlock_result.message_id]
    as "the entry comes before the result"
  let assert [removed] =
    bot_frames.decoded(reply, item_removed.message_id, item_removed.decode)
    as "the used-up dye is told removed"
  assert removed.reason == 1 as "with the reason ConsumeCharge"
  assert count_of(
      pool:,
      sql: "select bag_index from character_item where character_id = $1 and location = 1 and item2_id = 29004",
      parameter: character,
    )
    == []
    as "the dye is gone from the store"
  assert count_of(
      pool:,
      sql: "select generic_unlock_entry_id from account_generic_unlock where account_id = (select account_id from character where character_id = $1)",
      parameter: character,
    )
    == [entry]
    as "the account holds the entry"
  // The client leaves, and the next login lists the entry.
  game_client.close(game:)
  login_support.await_no_game_connection(started)
  let again =
    in_select(
      started:,
      port:,
      account: AccountId(account_of(pool:, character:)),
    )
  send_play(game: again, character_id: character)
  let #(second, _) = game_client.read_entry_kept(game: again, have: <<>>)
  assert list.map(
      bot_frames.decoded(
        second,
        generic_unlock_list.message_id,
        generic_unlock_list.decode,
      ),
      fn(list) { list.entry_ids },
    )
    == [[entry]]
    as "the next login's burst holds one 0x0981 with the entry"
  game_client.close(game: again)
  login_support.stop(started)
  Nil
}
