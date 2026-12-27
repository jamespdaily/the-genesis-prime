//// The item store's messages at character select (`genesis_prime/link/link`). Expected
//// values come from these places.
//// - The small store of character select opens through a store link, and the client keeps
////   its catalog and links after a visit to the world (`0x1404f1560`,
////   `opcode.0x988.kept`), so a purchase can come from that screen, where it waits for a
////   result (`Storefront.purchase_wait`).
//// - 0x82A travels in 0x38C with the value 0x13 and 0x828 with 0xB (`opcode.0x82a`,
////   `opcode.0x828`).
//// - The catalog request is not answered at character select (the server's choice).

import bots/game_client
import genesis_prime/connection/state as connection_state
import genesis_prime/data/message/store_purchase.{StorePurchase}
import genesis_prime/data/message/store_purchase_for_character.{
  StorePurchaseForCharacter,
}
import genesis_prime/link/character_select
import genesis_prime/link/link.{
  type Out, ClientSent, Do, InCharacterSelect, Log, Unhandled,
} as game_link
import genesis_prime/platform/socket/encrypted_frame.{GameWrapper}
import genesis_prime/platform/socket/frame.{Frame}
import genesis_prime/platform/step/step.{
  ConnectionId, LogWarning, OwnEffect, Stop, Write,
}
import gleam/bit_array
import gleam/list
import support/connection_rule_support as support
import support/game_connection_support as connection_support
import tools/owned_test

/// What the link makes of a message the client sends inside 0x38C at character select.
fn at_select(
  kind kind: Int,
  message_id message_id: Int,
  body body: BitArray,
) -> #(Bool, List(Out)) {
  let selecting =
    InCharacterSelect(
      holder: connection_support.holder(),
      select: character_select.new(),
    )
  let state =
    game_link.staged(
      settings: connection_state.link_settings(connection_support.settings()),
      connection: ConnectionId(1),
      cipher: connection_support.keyed(),
      stage: selecting,
    )
  let #(state, outs) =
    game_link.step(
      state,
      step.Now(monotonic_ms: support.now_ms, filetime: 0),
      ClientSent(Frame(
        0x038C,
        game_client.world_body(kind:, message_id:, body:),
      )),
    )
  #(game_link.stage(state) == selecting, outs)
}

pub fn a_purchase_at_character_select_is_refused_test() -> Nil {
  use <- owned_test.run(10_000)
  let assert Ok(own) =
    store_purchase.encode(StorePurchase(10, 6, 0, 1, 27, 0, 0, 1))
    as "0x82A encodes"
  let assert Ok(other) =
    store_purchase_for_character.encode(StorePurchaseForCharacter(
      10,
      6,
      0,
      1,
      27,
      0,
      0,
      1,
      0,
      0,
      0,
      "Made Up",
    ))
    as "0x828 encodes"
  // 0x98C: not succeeded in 1 bit, the error 4 in the next 5.
  let refusal =
    Do(
      OwnEffect(
        Write(encrypted_frame.must_wrap(
          GameWrapper,
          Frame(0x098C, <<0x08>>),
          connection_support.keyed(),
        )),
      ),
    )
  [#(0x13, 0x082A, own), #(0xB, 0x0828, other)]
  |> list.each(fn(row) {
    let #(kind, message_id, body) = row
    let #(stays, outs) = at_select(kind:, message_id:, body:)
    assert stays as "the screen goes on"
    let assert [Log(level: LogWarning, ..), written] = outs
      as "one line and one answer"
    assert written == refusal
    // One byte short: the client's own writer cannot send it.
    let assert Ok(short) =
      bit_array.slice(body, 0, bit_array.byte_size(body) - 1)
      as "a shorter body"
    let #(_, outs) = at_select(kind:, message_id:, body: short)
    assert list.contains(outs, Do(Stop)) as "a short body ends the connection"
    assert !list.contains(outs, refusal)
  })
  let #(stays, outs) = at_select(kind: 0x13, message_id: 0x082D, body: <<1, 0>>)
  assert stays
  assert outs == [Unhandled(0x082D, LogWarning)]
}
