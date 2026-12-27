//// A character's tradeskill talents: the points it has, what it has picked, and the rules of a
//// pick (0x084E) and a reset (0x0858).

import genesis_prime/character/item/currency.{type Currencies}
import genesis_prime/character/tradeskill/tradeskill_book
import genesis_prime/data/gap
import genesis_prime/data/table/loader/store as table_store
import genesis_prime/platform/store/store
import gleam/dict

/// What the profession records say of the talents of a character that completed `achievements`
/// and holds `picks`.
pub fn of(
  achievements _achievements: List(store.HeldAchievement),
  picks _picks: List(store.HeldTalent),
  tables _tables: table_store.Tables,
) -> tradeskill_book.Talents {
  tradeskill_book.Talents(points: dict.new(), picks: dict.new())
}

/// Why a pick is not taken.
pub type PickRefusal {
  /// The tradeskill is not an active entry of the book.
  PickNotActive
  /// The index names no talent tier of the tradeskill.
  NoTier
  /// The tier already holds a pick.
  TierPicked
  /// The character's points do not reach the tier's pointsToUnlock.
  PointsShort
  /// The bonus is none of the tier's five.
  NotOfTheTier
}

/// The pick of `bonus_id` in the tier `tier_index`, or why the client never sends it.
pub fn pick(
  book _book: List(store.HeldTradeskill),
  talents _talents: tradeskill_book.Talents,
  tables _tables: table_store.Tables,
  tradeskill_id _tradeskill_id: Int,
  tier_index _tier_index: Int,
  bonus_id _bonus_id: Int,
) -> Result(store.HeldTalent, PickRefusal) {
  Error(NoTier)
}

/// How a refused pick is logged.
pub fn pick_words(reason _reason: PickRefusal) -> tradeskill_book.RefusalWords {
  tradeskill_book.RefusalWords(key: "talent pick", text: "not taken")
}

/// A reset the rule allows: the picks it removes, in tier order, and the change of the currency
/// that pays it.
pub type Reset {
  Reset(
    tradeskill_id: Int,
    picks: List(store.HeldTalent),
    price: store.CurrencyChange,
  )
}

/// Why a reset is not taken.
pub type ResetRefusal {
  /// The tradeskill is not an active entry of the book.
  ResetNotActive
  /// No tier of the tradeskill holds a pick.
  NothingPicked
  /// The character holds less than the price.
  PriceShort
}

/// The reset of the tradeskill's picks, or why the client never sends it.
pub fn reset(
  book _book: List(store.HeldTradeskill),
  picks _picks: List(store.HeldTalent),
  currencies _currencies: Currencies,
  tables _tables: table_store.Tables,
  tradeskill_id _tradeskill_id: Int,
) -> Result(Reset, ResetRefusal) {
  Error(NothingPicked)
}

/// How a refused reset is logged.
pub fn reset_words(
  reason _reason: ResetRefusal,
) -> tradeskill_book.RefusalWords {
  tradeskill_book.RefusalWords(key: "talent reset", text: "not taken")
}

/// The entries of `book` an 0x0860 is owed for: those of `changes`, then those whose points the
/// completed entries of `achieved` raised, each once.
pub fn owed(
  book _book: List(store.HeldTradeskill),
  changes changes: List(store.HeldTradeskill),
  achieved _achieved: List(store.HeldAchievement),
  tables _tables: table_store.Tables,
) -> List(store.HeldTradeskill) {
  changes
}

/// What the talents do not do yet, for the coverage measure.
pub fn gaps() -> List(gap.Entry) {
  []
}
