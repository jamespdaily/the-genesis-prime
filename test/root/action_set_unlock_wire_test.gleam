//// An action set unlock item on the whole server: a bot holding two copies of Item2 41263 uses
//// one and then the other, and logs in again. Expected values come from these places.
//// - Item2 41263 (one charge) casts Spell4 67740 (castTime 0), whose one type 20 row,
////   Spell4Effects 170048, names action set 1 (`Item2.action_set_unlock`), and whose caster
////   prerequisite 36092 asks that set 1 is not open.
//// - `opcode.0x19d`: one 0x019D for set 1, bit 0 of its value set and result 1, written once the
////   store has saved the spend and the set in one commit; an entry sends one for each open set.
//// - The inventory frame of the removed item (0x148) comes with the press; result 151 refuses the
////   second copy before it costs or spends anything.
//// Every wait is for bytes the server writes, with a deadline a passing test never reaches.

import bots/bot_frames
import bots/game_client
import genesis_prime/data/message/action_set
import genesis_prime/data/message/cast_result
import genesis_prime/data/message/item_place.{ItemPlace}
import genesis_prime/data/message/item_use
import genesis_prime/data/message/spell_cast_refused
import genesis_prime/platform/socket/frame.{type Frame}
import genesis_prime/platform/store/store.{AccountId}
import gleam/dynamic/decode
import gleam/int
import gleam/list
import pog
import shared/item/item_charge_support
import support/driven_time
import support/game_wire_support
import support/login_support
import support/path_unlock_support
import tools/owned_test

const unlock_item = 41_263

/// The bag slots that hold the unlock item, in order.
fn copies(pool pool: pog.Connection, character character: Int) -> List(Int) {
  let assert Ok(returned) =
    pog.query(
      "select bag_index from character_item where character_id = $1 and item2_id = $2 and location = 1 order by 1",
    )
    |> pog.parameter(pog.int(character))
    |> pog.parameter(pog.int(unlock_item))
    |> pog.returning(decode.at([0], decode.int))
    |> pog.execute(pool)
    as "the item rows were read"
  returned.rows
}

fn press(
  client_cast_id client_cast_id: Int,
  bag_index bag_index: Int,
) -> BitArray {
  item_charge_support.use_body(
    client_cast_id:,
    place: ItemPlace(location: 1, bag_index:),
    target_unit_id: 0,
  )
}

fn ids(frames frames: List(Frame)) -> List(Int) {
  list.map(frames, fn(frame) { frame.message_id })
}

/// The set and bit 0 of each 0x019D.
fn sets(frames frames: List(Frame)) -> List(#(Int, Int)) {
  bot_frames.decoded(frames, action_set.message_id, action_set.decode)
  |> list.map(fn(set) {
    #(set.action_set_index, int.bitwise_and(set.unlocked, 1))
  })
}

// Whole server: the unlock item, a new item flow: the press's one store request that spends the item and opens the set, the 0x019D, the refusal of a second copy and the entry's burst after a relog need a real connection and a real database
pub fn a_used_unlock_item_opens_the_set_now_and_after_relog_test() -> Nil {
  use <- owned_test.run(60_000)
  let time = driven_time.new()
  let started =
    login_support.start_with(time:, change: fn(settings) { settings })
  let pool = pog.named_connection(started.settings.pool.pool_name)
  let port = login_support.ports(started).game_port
  let #(game, character) =
    game_wire_support.new_player_at_level(
      started:,
      number: 1,
      character_name: "Zed Qu",
      class_id: 4,
      level: 3,
    )
  list.each([0, 1], fn(bag_index) {
    let assert Ok(_) =
      pog.query(
        "insert into character_item (character_id, item2_id, location, bag_index, stack_count, charges) values ($1, $2, 1, $3, 1, 1)",
      )
      |> pog.parameter(pog.int(character))
      |> pog.parameter(pog.int(unlock_item))
      |> pog.parameter(pog.int(bag_index))
      |> pog.execute(pool)
      as "a copy of the unlock item was stored"
  })
  game_wire_support.send_play(game:, character_id: character)
  let #(burst, have) = game_client.read_entry_kept(game:, have: <<>>)
  assert sets(frames: burst) == [#(0, 1)] as "only set 0 is open at first"
  // The first copy.
  game_client.send_world(
    game:,
    message_id: item_use.message_id,
    body: press(client_cast_id: 1, bag_index: 0),
  )
  let #(first, have) =
    game_wire_support.await_settled(
      time:,
      game:,
      have:,
      what: "the opened set's 0x019D",
      found: fn(frames) { list.contains(ids(frames:), action_set.message_id) },
    )
  assert sets(frames: first) == [#(1, 1)] as "one 0x019D, set 1 unlocked"
  assert list.contains(ids(frames: first), 0x0148)
    as "the inventory frame tells the item removed"
  assert copies(pool:, character:) == [1]
    as "the first copy is gone from the store"
  // The second copy.
  game_client.send_world(
    game:,
    message_id: item_use.message_id,
    body: press(client_cast_id: 2, bag_index: 1),
  )
  let #(second, _) = game_wire_support.read_settled(time:, game:, have:)
  let assert [refused] =
    bot_frames.decoded(second, 0x07FC, spell_cast_refused.decode)
    as "the press is refused"
  assert cast_result.to_value(refused.result) == 151
    as "by the spell's caster prerequisite"
  assert sets(frames: second) == [] as "no second 0x019D"
  assert copies(pool:, character:) == [1] as "the second copy is kept"
  // The client leaves, and the next login is told both sets.
  game_client.close(game:)
  login_support.await_no_game_connection(started)
  let again =
    game_wire_support.in_select(
      started:,
      port:,
      account: AccountId(path_unlock_support.account_of(pool:, character:)),
    )
  game_wire_support.send_play(game: again, character_id: character)
  let #(reentry, _) = game_client.read_entry_kept(game: again, have: <<>>)
  assert sets(frames: reentry) == [#(0, 1), #(1, 1)]
  login_support.stop(started)
}
