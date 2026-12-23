//// An invite to trade through two game connections and the running trades service
//// (`support/trade_table_support`): what the rule tests cannot claim, that the invite travels
//// from the inviter's unit to the invited player's connection and names the inviter's unit.
//// - `opcode.0x192`, `opcode.0x193`: the client names the partner's unit and is shown the
////   inviter's unit. [client]

import genesis_prime/data/message/trade_invited
import gleam/list
import support/trade_table_support as table
import tools/owned_test

pub fn an_invite_reaches_the_invited_player_and_shows_the_inviters_unit_test() -> Nil {
  use <- owned_test.run(30_000)
  let seated = table.invited()

  assert shown(seated, 2) == [table.unit_id(1)]
  assert shown(seated, 1) == []
}

/// The inviter unit ids of the 0x193s the connection was written.
fn shown(seated: table.Table, number: Int) -> List(Int) {
  table.frames(
    seated,
    number:,
    id: trade_invited.message_id,
    decode: trade_invited.decode,
  )
  |> list.map(fn(invite) { invite.inviter_unit_id })
}
