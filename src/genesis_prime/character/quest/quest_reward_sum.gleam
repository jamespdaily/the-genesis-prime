//// Reward amounts added by the object they name, the one place a turn-in adds the rows that name
//// the same faction or currency into one amount, so a rule that gives one change per object
//// (`genesis_prime/character/reputation_standing`,
//// `genesis_prime/character/quest/quest_currency_reward` and
//// `genesis_prime/character/quest/quest_account_currency_reward`) adds first. A currency's change
//// is an absolute total the client stores (`opcode.0x919`); a faction's change is one the
//// client adds to its standing (`opcode.0x1a5`); an account currency's change is an amount the
//// store adds to the account's total. The sum is one per object; each caller decides what it means.

import genesis_prime/data/table/quest2_reward.{type Quest2Reward}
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

/// The rows of `given` that `is_kind` selects, kept when `has_row` finds a row of the object
/// the client's table names for them: the amounts of the kept rows added by object, and the
/// objects of the others in row order, which the server does not keep.
pub fn kept_by_object(
  given given: List(Quest2Reward),
  is_kind is_kind: fn(Quest2Reward) -> Bool,
  has_row has_row: fn(Int) -> Bool,
) -> #(List(#(Int, Int)), List(Int)) {
  let #(kept, left_out) =
    list.filter(given, is_kind)
    |> list.partition(fn(reward) { has_row(reward.object_id) })
  #(
    by_object(
      list.map(kept, fn(reward) { #(reward.object_id, reward.object_amount) }),
    ),
    list.map(left_out, fn(reward) { reward.object_id }),
  )
}
