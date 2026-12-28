//// What the use of an item gives beside what its spell does: what the item's press carries to
//// the character, which the store writes in the transaction that spends the item.

/// What the use of an item gives.
pub type ItemGives {
  ItemGives(
    /// The TradeskillSchematic2 ids of the recipes it teaches.
    recipes: List(Int),
    /// The action sets (0 to 3) it opens.
    action_sets: List(Int),
    /// The GenericUnlockEntry ids it gives the account.
    account_unlocks: List(Int),
    /// The Spell4 ids of what it adds to the character's collection.
    collected: List(Int),
  )
}

/// What an item that gives nothing gives.
pub const nothing =
  ItemGives(recipes: [], action_sets: [], account_unlocks: [], collected: [])
