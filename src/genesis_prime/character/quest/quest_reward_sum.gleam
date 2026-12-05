//// Reward amounts added by the object they name, the one place a turn-in adds the rows that name
//// the same faction or currency into one amount, so a rule that gives one change per object
//// (`genesis_prime/character/reputation_standing`,
//// `genesis_prime/character/quest/quest_currency_reward`) adds first. A currency's change
//// is an absolute total the client stores (`opcode.0x919`); a faction's change is one the
//// client adds to its standing (`opcode.0x1a5`).

import gleam/dict
import gleam/list
import gleam/option
import gleam/result

/// The amounts of `#(object, amount)` pairs added by object, each object at its first appearance.
pub fn by_object(amounts: List(#(Int, Int))) -> List(#(Int, Int)) {
  let totals =
    list.fold(amounts, dict.new(), fn(totals, amount) {
      dict.upsert(totals, amount.0, fn(found) {
        option.unwrap(found, 0) + amount.1
      })
    })
  list.map(list.unique(list.map(amounts, fn(amount) { amount.0 })), fn(object) {
    #(object, result.unwrap(dict.get(totals, object), 0))
  })
}
