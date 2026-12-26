//// The reader of the rune slot word an item is sent with.

import gleam/int
import gleam/list

/// The types of the eight slots of a rune slot word (`opcode.0x111.rune_words`), 0 for none.
pub fn types(rune_slots: Int) -> List(Int) {
  [0, 1, 2, 3, 4, 5, 6, 7]
  |> list.map(fn(slot) {
    int.bitwise_and(int.bitwise_shift_right(rune_slots, 7 + 3 * slot), 7)
  })
}
