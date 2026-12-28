//// A player's costume over the real sockets: the unlock of a held item's look, a costume saved
//// and worn, and what each player in the map sees. Expected values come from these places.
//// - `opcode.0x90f`, `0x1403b8f00` and `0x14041c210`: the unlock names the item's place and costs
////   75 credits times its power level, 100 for Item2 69754.
//// - `opcode.0x259`, `opcode.0xd8`, `opcode.0x257`: the answers, in the client's layouts.
//// - `opcode.0x262.worn_visuals`: a player is drawn from the visuals the server sends, and 69754's
////   display is 4595.

import bots/bot_frames
import bots/game_client
import genesis_prime/character/item/currency
import genesis_prime/data/message/code_enum_costume_save_result as save_result
import genesis_prime/data/message/code_enum_costume_unlock_result as look_result
import genesis_prime/data/message/costume_changed
import genesis_prime/data/message/costume_look_result.{CostumeLookResult}
import genesis_prime/data/message/costume_look_unlock_request.{
  CostumeLookUnlockRequest,
}
import genesis_prime/data/message/costume_piece.{CostumePiece}
import genesis_prime/data/message/costume_save_request.{CostumeSaveRequest}
import genesis_prime/data/message/costume_save_result.{CostumeSaveResult}
import genesis_prime/data/message/costume_wear_request.{CostumeWearRequest}
import genesis_prime/data/message/item_flags_changed
import genesis_prime/data/message/item_place.{ItemPlace}
import genesis_prime/data/message/unit_create_player
import genesis_prime/data/message/unit_item_visuals_changed
import genesis_prime/platform/socket/frame.{type Frame}
import genesis_prime/platform/store/store
import gleam/int
import gleam/list
import pog
import support/driven_time
import support/game_wire_support.{
  new_player_at_level, send_play, two_players_enter_seeded, unit_of,
}
import support/login_support
import tools/owned_test

const chest_costume = 69_754

/// 75 credits (GameFormula 1204) times the power level 100.
const price = 7500

fn ids(frames: List(Frame)) -> List(Int) {
  list.map(frames, fn(frame) { frame.message_id })
}

/// Whether some 0x933 among the frames draws the costume's chest on the unit.
fn redrawn(frames: List(Frame), unit_id: Int) -> Bool {
  bot_frames.decoded(
    frames,
    unit_item_visuals_changed.message_id,
    unit_item_visuals_changed.decode,
  )
  |> list.any(fn(changed) {
    changed.unit_id == unit_id
    && list.any(changed.item_visuals, fn(visual) { visual.display_id == 4595 })
  })
}

// Whole server: the unlock, the save and the wear pass the sockets, the connection, the character, the store, the unit and the map to two clients and a third who enters later, which no layer below holds together
pub fn a_player_unlocks_saves_and_wears_a_costume_another_player_sees_test() -> Nil {
  use <- owned_test.run(60_000)
  let time = driven_time.new()
  let started = login_support.start(time:)
  let pool = pog.named_connection(started.settings.pool.pool_name)
  let entered =
    two_players_enter_seeded(started:, seed: fn(first, _) {
      game_wire_support.stored_row(
        pool,
        "insert into character_item (character_id, item2_id, location, bag_index, stack_count, charges) values ($1, $2, 1, 10, 1, 0)",
        [first, chest_costume],
      )
      game_wire_support.stored_row(
        pool,
        "insert into character_currency (character_id, currency_type_id, amount) values ($1, 1, $2) on conflict (character_id, currency_type_id) do update set amount = excluded.amount",
        [first, 10_000],
      )
    })
  let first_unit = unit_of(entered.seen_second)
  let assert Ok(seen_first) =
    list.last(
      list.filter(entered.second_burst, fn(frame) { frame.message_id == 0x0262 }),
    )
    as "the second's burst ends with the first player's create"
  let first_unit_seen = unit_of(seen_first)
  assert first_unit_seen != first_unit as "the two players are two units"

  game_client.send_world(
    game: entered.first,
    message_id: costume_look_unlock_request.message_id,
    body: game_client.encoded_body(
      costume_look_unlock_request.encode(
        CostumeLookUnlockRequest(place: ItemPlace(location: 1, bag_index: 10)),
      ),
    ),
  )
  let #(unlocked, first_have) =
    game_wire_support.await_settled(
      time:,
      game: entered.first,
      have: entered.first_have,
      what: "the answer to the unlock",
      found: fn(frames) {
        list.contains(ids(frames), costume_look_result.message_id)
      },
    )
  let assert [flags] =
    bot_frames.decoded(
      unlocked,
      item_flags_changed.message_id,
      item_flags_changed.decode,
    )
    as "the item's flags change"
  assert flags.item_flags == int.bitwise_or(1, store.no_refund_bit)
    as "soulbound and no longer refunded"
  assert list.contains(
    unlocked,
    currency.changed_frame(currency_type_id: 1, total: 10_000 - price),
  )
    as "the credits fall by the price"
  assert bot_frames.decoded(
      unlocked,
      costume_look_result.message_id,
      costume_look_result.decode,
    )
    == [
      CostumeLookResult(
        item2_id: chest_costume,
        result: look_result.UnlockSuccess,
      ),
    ]
    as "0x259 with the result 0"

  let none = CostumePiece(item2_id: 0, dye_1: 0, dye_2: 0, dye_3: 0)
  game_client.send_world(
    game: entered.first,
    message_id: costume_save_request.message_id,
    body: game_client.encoded_body(
      costume_save_request.encode(CostumeSaveRequest(
        index: 0,
        kind: 0,
        mannequin_decor_id: 0,
        chest: CostumePiece(..none, item2_id: chest_costume),
        legs: none,
        head: none,
        shoulder: none,
        feet: none,
        hands: none,
        weapon: none,
        shown_slots: 0x7F,
        service_token: 0,
      )),
    ),
  )
  let #(saved, first_have) =
    game_wire_support.await_settled(
      time:,
      game: entered.first,
      have: first_have,
      what: "the answer to the save",
      found: fn(frames) {
        list.contains(ids(frames), costume_save_result.message_id)
      },
    )
  assert list.filter(ids(saved), list.contains(
      [costume_changed.message_id, costume_save_result.message_id],
      _,
    ))
    == [costume_changed.message_id, costume_save_result.message_id]
    as "0xD8, then 0x257"
  assert bot_frames.decoded(
      saved,
      costume_save_result.message_id,
      costume_save_result.decode,
    )
    == [CostumeSaveResult(index: 0, kind: 0, result: save_result.Saved)]
    as "the costume is saved"

  game_client.send_world(
    game: entered.first,
    message_id: costume_wear_request.message_id,
    body: game_client.encoded_body(
      costume_wear_request.encode(CostumeWearRequest(index: 0)),
    ),
  )
  // The sender first: its unit redraws it and then tells its viewers.
  let #(_, _) =
    game_wire_support.await_settled(
      time:,
      game: entered.first,
      have: first_have,
      what: "the sender's 0x933",
      found: redrawn(_, first_unit_seen),
    )
  let #(_, _) =
    game_wire_support.await_settled(
      time:,
      game: entered.second,
      have: entered.second_have,
      what: "the other player's 0x933",
      found: redrawn(_, first_unit_seen),
    )

  // A player who enters later is told of the costume in the create.
  let #(third, third_character) =
    new_player_at_level(
      started:,
      number: 3,
      character_name: "Cee Qu",
      class_id: 4,
      level: 1,
    )
  send_play(game: third, character_id: third_character)
  let #(burst, have) = game_client.read_entry_kept(game: third, have: <<>>)
  let #(later, _) = game_wire_support.read_settled(time:, game: third, have:)
  assert bot_frames.decoded(
      list.append(burst, later),
      unit_create_player.message_id,
      unit_create_player.decode,
    )
    |> list.any(fn(created) {
      created.unit_id == first_unit_seen
      && list.any(created.tail.item_visuals, fn(visual) {
        visual.display_id == 4595
      })
    })
    as "the later viewer's 0x262 has the costume"
  game_client.close(game: third)
  game_client.close(game: entered.second)
  game_client.close(game: entered.first)
  login_support.stop(entered.started)
}

/// The 0x933 of `unit_id` among the frames draws the costume's chest with this dye.
fn dyed_redraw(frames: List(Frame), unit_id: Int, dye: Int) -> Bool {
  bot_frames.decoded(
    frames,
    unit_item_visuals_changed.message_id,
    unit_item_visuals_changed.decode,
  )
  |> list.any(fn(changed) {
    changed.unit_id == unit_id
    && list.any(changed.item_visuals, fn(visual) {
      visual.display_id == 4595 && visual.dye == dye
    })
  })
}

// Whole server: a paid, dyed save and its wear pass the sockets, the connection, the character, the store, the unit and the map to two clients, which no layer below holds together
pub fn a_player_dyes_a_costume_another_player_sees_test() -> Nil {
  use <- owned_test.run(60_000)
  let time = driven_time.new()
  let started = login_support.start(time:)
  let pool = pog.named_connection(started.settings.pool.pool_name)
  let account_of =
    "select account_id, $2::int from character where character_id = $1"
  let entered =
    two_players_enter_seeded(started:, seed: fn(first, _) {
      game_wire_support.stored_row(
        pool,
        "insert into account_costume_item (account_id, item2_id) " <> account_of,
        [first, chest_costume],
      )
      // GenericUnlockEntry 186 and 65 unlock the DyeColorRamp rows 4 and 3.
      list.each([186, 65], fn(entry) {
        game_wire_support.stored_row(
          pool,
          "insert into account_generic_unlock (account_id, generic_unlock_entry_id) "
            <> account_of,
          [first, entry],
        )
      })
      game_wire_support.stored_row(
        pool,
        "insert into character_currency (character_id, currency_type_id, amount) values ($1, 1, $2) on conflict (character_id, currency_type_id) do update set amount = excluded.amount",
        [first, 10_000],
      )
    })
  let assert Ok(seen_first) =
    list.last(
      list.filter(entered.second_burst, fn(frame) { frame.message_id == 0x0262 }),
    )
    as "the second's burst ends with the first player's create"
  let first_unit = unit_of(seen_first)
  let none = CostumePiece(item2_id: 0, dye_1: 0, dye_2: 0, dye_3: 0)
  game_client.send_world(
    game: entered.first,
    message_id: costume_save_request.message_id,
    body: game_client.encoded_body(
      costume_save_request.encode(CostumeSaveRequest(
        index: 0,
        kind: 0,
        mannequin_decor_id: 0,
        chest: CostumePiece(
          item2_id: chest_costume,
          dye_1: 4,
          dye_2: 3,
          dye_3: 0,
        ),
        legs: none,
        head: none,
        shoulder: none,
        feet: none,
        hands: none,
        weapon: none,
        shown_slots: 0x7F,
        service_token: 0,
      )),
    ),
  )
  let #(saved, first_have) =
    game_wire_support.await_settled(
      time:,
      game: entered.first,
      have: entered.first_have,
      what: "the answer to the save",
      found: fn(frames) {
        list.contains(ids(frames), costume_save_result.message_id)
      },
    )
  // The ramps 4 and 3 have the rampIndexes 3 and 2.
  let dye = 0x8000_0000 + 3 + 2 * 1024
  let assert [changed] =
    bot_frames.decoded(
      saved,
      costume_changed.message_id,
      costume_changed.decode,
    )
    as "one 0xD8"
  assert changed.costume.dye_chest == dye as "the packed dye of the chest"
  // Level 1: 90.2 and 33.1 credits, each rounded up (0x14070c8c0).
  assert list.contains(
    saved,
    currency.changed_frame(currency_type_id: 1, total: 10_000 - 91 - 34),
  )
    as "the dyes are paid"
  game_client.send_world(
    game: entered.first,
    message_id: costume_wear_request.message_id,
    body: game_client.encoded_body(
      costume_wear_request.encode(CostumeWearRequest(index: 0)),
    ),
  )
  let #(_, _) =
    game_wire_support.await_settled(
      time:,
      game: entered.first,
      have: first_have,
      what: "the sender's dyed 0x933",
      found: dyed_redraw(_, first_unit, dye),
    )
  let #(_, _) =
    game_wire_support.await_settled(
      time:,
      game: entered.second,
      have: entered.second_have,
      what: "the other player's dyed 0x933",
      found: dyed_redraw(_, first_unit, dye),
    )
  game_client.close(game: entered.second)
  game_client.close(game: entered.first)
  login_support.stop(entered.started)
}
