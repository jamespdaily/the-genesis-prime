//// A costed AMP reset on the real tree and the scripted client (`game_client`): the request
//// 0x0151 is decoded by the connection, judged and priced by the character, charged and saved
//// by the store, and answered. Expected values come from these places.
//// - `opcode.0x151`, `opcode.0x152`, `opcode.0x1a3`, `opcode.0x919`: the request, and the
////   reset's answer, the set's remaining AMPs and the credits, each written by its schema codec.
//// - `0x1403d16c0` and GameFormula, as `amp_reset_test` has it: at level 50 one point of power
////   costs 11111 credits to reset, and AMPs 220, 221 and 204 cost 1 point each.
//// - No recording and no retail capture holds 0x0151 or 0x0152.

import bots/game_client
import genesis_prime/character/ability/ability_book_frame
import genesis_prime/character/item/currency
import genesis_prime/data/message/action_set_amps
import genesis_prime/data/message/amp_reset_request.{AmpResetRequest}
import genesis_prime/data/message/amp_reset_result
import genesis_prime/data/message/bit_stream
import genesis_prime/data/message/currency_changed
import gleam/dynamic/decode
import gleam/list
import pog
import support/driven_time
import support/game_wire_support
import support/login_support
import tools/owned_test

const credits_before = 50_000

/// The cost of a Full reset of 3 points.
const cost = 33_333

// Whole server: an AMP reset is decoded by the connection, judged by the character, saved and charged in one transaction of the real store, and answered over a real socket
pub fn a_connected_player_resets_a_full_set_and_the_client_gets_0x0152_0x01a3_and_the_credits_frame_test() -> Nil {
  use <- owned_test.run(60_000)
  let time = driven_time.new()
  let started = login_support.start(time:)
  let pool = pog.named_connection(started.settings.pool.pool_name)
  let #(game, character) =
    game_wire_support.new_player_at_level(
      started:,
      number: 1,
      character_name: "Amp Qu",
      class_id: 7,
      level: 50,
    )
  list.each([204, 220, 221], fn(amp) {
    let assert Ok(_) =
      pog.query(
        "insert into character_action_amp (character_id, action_set, eldan_augmentation_id) values ($1, 0, $2)",
      )
      |> pog.parameter(pog.int(character))
      |> pog.parameter(pog.int(amp))
      |> pog.execute(pool)
      as "the player holds the AMP"
  })
  let assert Ok(_) =
    pog.query(
      "insert into character_currency (character_id, currency_type_id, amount) values ($1, 1, $2) on conflict (character_id, currency_type_id) do update set amount = excluded.amount",
    )
    |> pog.parameter(pog.int(character))
    |> pog.parameter(pog.int(credits_before))
    |> pog.execute(pool)
    as "the player holds credits"
  game_wire_support.send_play(game:, character_id: character)
  let #(_entry, have) = game_client.read_entry_kept(game:, have: <<>>)
  game_client.send_worlds(game:, messages: [
    #(
      amp_reset_request.message_id,
      bit_stream.must(
        AmpResetRequest(action_set_index: 0, reset_type: 0, id: 0),
        amp_reset_request.encode,
      ),
    ),
  ])
  let answers = [
    amp_reset_result.message_id,
    action_set_amps.message_id,
    currency_changed.message_id,
  ]
  let #(frames, _have) =
    game_wire_support.await_settled(
      time:,
      game:,
      have:,
      what: "the 0x0919 of the reset",
      found: fn(frames) {
        list.any(frames, fn(frame) {
          frame.message_id == currency_changed.message_id
        })
      },
    )
  assert list.filter(frames, fn(frame) {
      list.contains(answers, frame.message_id)
    })
    == [
      ability_book_frame.amp_reset_result(set: 0),
      ability_book_frame.amp_list(set: 0, ids: []),
      currency.changed_frame(
        currency_type_id: currency.credits_type,
        total: credits_before - cost,
      ),
    ]
    as "0x0152 for set 0, its empty 0x01A3 and the credits left, once each and in this order"
  let assert Ok(pog.Returned(rows: [#(amps, credits)], ..)) =
    pog.query(
      "select (select count(*)::int from character_action_amp where character_id = $1), (select amount from character_currency where character_id = $1 and currency_type_id = 1)",
    )
    |> pog.parameter(pog.int(character))
    |> pog.returning({
      use amps <- decode.field(0, decode.int)
      use credits <- decode.field(1, decode.int)
      decode.success(#(amps, credits))
    })
    |> pog.execute(pool)
    as "the rows were read"
  assert amps == 0 && credits == credits_before - cost
    as "the database holds neither the AMPs nor the cost"
  game_client.close(game:)
  login_support.stop(started)
}
