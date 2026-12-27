//// The two talent requests at the widths of the client's code, built apart from the codec under
//// test (`message_support.packed`).
//// - `opcode.0x84e`: the writer `0x1400a5b50` writes three 32-bit words, the tradeskill, the
////   tier's index from 0 and the TradeskillBonus id (the sender `0x14059a900`).
//// - `opcode.0x858`: the one-word writer it is registered with writes the tradeskill (the sender
////   `0x14059acb0`).

import genesis_prime/data/message/tradeskill_talent_pick.{TradeskillTalentPick}
import genesis_prime/data/message/tradeskill_talent_reset.{TradeskillTalentReset}
import support/message_support
import tools/owned_test

pub fn talent_requests_read_the_bits_the_client_writes_test() -> Nil {
  use <- owned_test.run(5000)
  assert tradeskill_talent_pick.decode(
      message_support.packed([#(32, 21), #(32, 9), #(32, 0x01020304)]),
    )
    == Ok(TradeskillTalentPick(
      tradeskill_id: 21,
      tier_index: 9,
      bonus_id: 0x01020304,
    ))
    as "the pick: tradeskill, tier index and bonus, 32 bits each"
  assert tradeskill_talent_reset.decode(
      message_support.packed([#(32, 0x0A0B0C0D)]),
    )
    == Ok(TradeskillTalentReset(tradeskill_id: 0x0A0B0C0D))
    as "the reset: the tradeskill in 32 bits"
}
