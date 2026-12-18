//// What a test reads of the number held of a charged ability: the 0x914 messages among
//// frames.

import genesis_prime/data/message/ability_charges
import genesis_prime/platform/socket/frame.{type Frame}
import gleam/list

/// The 0x914 messages among the frames, as (base, held) in order.
pub fn told(frames frames: List(Frame)) -> List(#(Int, Int)) {
  frames
  |> list.filter(fn(frame) { frame.message_id == ability_charges.message_id })
  |> list.map(fn(frame) {
    let assert Ok(ability_charges.AbilityCharges(spell4_base_id:, charges:)) =
      ability_charges.decode(frame.body)
    #(spell4_base_id, charges)
  })
}
