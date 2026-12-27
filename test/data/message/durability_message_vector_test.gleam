//// The messages of durability and repair the server sends, against the client's own readers.
//// Expected bytes are the widths of the client's code in its order (`message_support.packed`),
//// so they owe nothing to the codec under test, and each has a vector record in the fact file:
//// bytes the client's own reader (`client_oracle.py check`) took whole.
//// - `opcode.0x1a7`: the item's guid in 64 bits, then a 32-bit float.
//// - `opcode.0x14d`: an empty body.
//// - `opcode.0x247.durability_loss`: the log type 29 in 6 bits, the unit in 32 bits and a
////   32-bit float.

import genesis_prime/character/item/wear
import genesis_prime/character/vendor/vendor_repair
import genesis_prime/data/message/combat_log.{CombatLog}
import genesis_prime/data/message/combat_log_durability_loss.{
  CombatLogDurabilityLoss,
}
import genesis_prime/data/message/combat_log_entry
import genesis_prime/data/message/float32
import genesis_prime/data/message/item_durability_changed.{ItemDurabilityChanged}
import genesis_prime/data/message/vendor_repair_done
import genesis_prime/shared/item/item_frame
import support/message_support
import tools/owned_test

const guid = 0x1122334455667788

const unit_id = 77

pub fn the_clients_readers_accept_the_durability_repair_and_combat_log_messages_test() -> Nil {
  use <- owned_test.run(60_000)
  let durability = item_frame.durability_changed_frame(guid:, fraction: 0.96)
  assert durability.message_id == 0x01A7
  assert durability.body
    == message_support.packed([#(64, guid), #(32, float32.to_bits(0.96))])
  message_support.assert_vector(
    name: "vector.opcode.0x1a7.body",
    body: durability.body,
    value: ItemDurabilityChanged(
      item_guid: guid,
      fraction: float32.to_bits(0.96),
    ),
    encode: item_durability_changed.encode,
    decode: item_durability_changed.decode,
  )
  let done = vendor_repair.done_frame()
  assert done.message_id == 0x014D
  message_support.assert_vector(
    name: "vector.opcode.0x14d.body",
    body: done.body,
    value: vendor_repair_done.VendorRepairDone,
    encode: vendor_repair_done.encode,
    decode: vendor_repair_done.decode,
  )
  let loss = wear.loss_frame(unit_id:, amount: 0.05)
  assert loss.message_id == 0x0247
  assert loss.body
    == message_support.packed([
      #(6, 29),
      #(32, unit_id),
      #(32, float32.to_bits(0.05)),
    ])
  message_support.assert_vector(
    name: "vector.opcode.0x247.durability_loss",
    body: loss.body,
    value: CombatLog(
      entry: combat_log_entry.DurabilityLoss(CombatLogDurabilityLoss(
        caster_unit_id: unit_id,
        amount: float32.to_bits(0.05),
      )),
    ),
    encode: combat_log.encode,
    decode: combat_log.decode,
  )
}
