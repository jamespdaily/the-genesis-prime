//// What the use of an item gives beside what its spell does: what the item's press carries to
//// the character, which the store writes in the transaction that spends the item.

import gleam/option.{type Option, None, Some}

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
    /// How long the character holds those.
    collected_for: CollectedFor,
  )
}

/// How long what an item adds to the collection is held.
pub type CollectedFor {
  ForGood
  /// A rented mount: the time the licence's row gives it, from the use.
  ForMs(length_ms: Int)
  /// The same once the character has named when the time ends, which the store keeps.
  UntilUnixMs(ends_at_unix_ms: Int)
}

/// `gives` with a rental's time turned into the Unix millisecond it ends, for a use at
/// `now_unix_ms`.
pub fn from_the_use(
  gives gives: ItemGives,
  now_unix_ms now_unix_ms: Int,
) -> ItemGives {
  case gives.collected_for {
    ForMs(length_ms:) ->
      ItemGives(..gives, collected_for: UntilUnixMs(now_unix_ms + length_ms))
    ForGood | UntilUnixMs(..) -> gives
  }
}

/// The end the store keeps with what `gives` collects, or none for what is owned for good. The
/// character names a rental's end before it asks the store.
pub fn ends_at_unix_ms(gives gives: ItemGives) -> Option(Int) {
  case gives.collected_for {
    ForGood -> None
    UntilUnixMs(ends_at_unix_ms:) -> Some(ends_at_unix_ms)
    ForMs(..) -> panic as "a rental is stored with the time it ends"
  }
}

/// What an item that gives nothing gives.
pub const nothing =
  ItemGives(
    recipes: [],
    action_sets: [],
    account_unlocks: [],
    collected: [],
    collected_for: ForGood,
  )
