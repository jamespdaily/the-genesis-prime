//// The arithmetic of a circuit craft (`genesis_prime/shared/tradeskill/circuit`). Expected
//// values come from these places.
//// - `0x140591bd0`: a socket's multiplier is its clicks of charge times the charge step, held
////   between minus and plus the charge limit, times a unit, plus 1, and at least the unit; the
////   unit is 1 / (GameFormula 1229 dataint01 x datafloat0) = 1 / 512. With no talent the step
////   is 32 and the limit 128.
//// - `opcode.0x111.shared_item_random_stats`: the property word holds the version 1 in its
////   top byte and, in byte i, ItemStat entry i's property plus 1, 0 for none; bits 48 to 55
////   hold the Assault and Support split of a crafted item.

import genesis_prime/data/message/float32
import genesis_prime/shared/tradeskill/circuit
import gleam/list
import support/fixture_tables
import tools/owned_test

pub fn the_circuit_multiplier_follows_the_charge_and_stops_at_the_limit_test() -> Nil {
  use <- owned_test.run(10_000)
  let tables = fixture_tables.shared()
  let cases = [
    #("no charge", 0, 1.0),
    #("one click", 1, 1.0625),
    #("four clicks, at the limit", 4, 1.25),
    #("four clicks of overcharge the other way", -4, 0.75),
    #("a fifth click adds nothing", 5, 1.25),
  ]
  list.each(cases, fn(row) {
    let #(what, charge, expected) = row
    assert float32.to_bits(circuit.multiplier(
        tables:,
        charge:,
        charge_step: 32,
        limit: 128,
      ))
      == float32.to_bits(expected)
      as what
  })
}

pub fn the_property_word_carries_each_choice_the_split_and_the_version_test() -> Nil {
  use <- owned_test.run(10_000)
  // Entry 0 chose property 32 (byte 33), entry 1 property 5 (byte 6).
  assert circuit.property_word(property_ids: [32, 5, 0, 0, 0], split: 0)
    == 0x0100000000000621
  assert circuit.property_word(property_ids: [32, 5, 0, 0, 0], split: 255)
    == 0x01FF000000000621
  // An entry that is no socket keeps the byte 0, whatever its place.
  assert circuit.property_word(property_ids: [0, 34, 0, 29, 58], split: 128)
    == 0x0180003B1E002300
}
