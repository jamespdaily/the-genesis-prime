//// A character's crafting talents: the points it has, what it has picked, and the rules of a
//// pick (0x084E) and a reset (0x0858).
////
//// ```text
//// completed achievements ──▶ points by tradeskill ┐
//// picks the store holds ───────────────────────────┴─▶ Talents ─▶ each profession record
//// ```
////
//// - The points are never stored: they are worked out from the completed achievements
////   (`achievement_earn.talent_points`). They are compared with a tier's need, never spent.
//// - A tier's index is its place among the tradeskill's TradeskillTalentTier rows in id order,
////   up to ten (`0x1405bcf90`).
//// - The client sends a pick or a reset only when its own checks pass (`0x14059a900`,
////   `0x14059acb0`, `0x14059aaa0`), so the rules refuse what those checks would.
//// - Marked guess: a tradeskill the character swapped out keeps its picks, as it keeps its
////   experience.

import genesis_prime/character/achievement_earn
import genesis_prime/character/item/currency.{type Currencies}
import genesis_prime/character/tradeskill/tradeskill_book
import genesis_prime/data/gap
import genesis_prime/data/table/id.{TradeskillId}
import genesis_prime/data/table/loader/store as table_store
import genesis_prime/data/table/tradeskill
import genesis_prime/data/table/tradeskill_talent_tier.{
  type TradeskillTalentTier,
}
import genesis_prime/platform/store/store
import genesis_prime/shared/tradeskill/talent_bonus
import gleam/bool
import gleam/dict
import gleam/int
import gleam/list
import gleam/option
import gleam/result

/// The most tiers a tradeskill shows: a profession record holds ten picks (`opcode.0x860`).
const most_tiers = 10

/// The CurrencyType number of the Crafting Vouchers, which a reset of any tradeskill but a hobby
/// costs; a hobby's costs credits (`0x14059acb0`).
const crafting_vouchers_type = 4

/// What the profession records say of the talents of a character that completed `achievements`
/// and holds `picks`.
pub fn of(
  achievements achievements: List(store.HeldAchievement),
  picks picks: List(store.HeldTalent),
  tables tables: table_store.Tables,
) -> tradeskill_book.Talents {
  tradeskill_book.Talents(
    points: achievement_earn.talent_points(tables:, held: achievements),
    picks: list.fold(picks, dict.new(), fn(by_tradeskill, pick) {
      dict.upsert(by_tradeskill, pick.tradeskill_id, fn(tiers) {
        option.unwrap(tiers, dict.new())
        |> dict.insert(pick.tier_index, pick.bonus_id)
      })
    }),
  )
}

/// The talent tiers of a tradeskill, in the order of their indexes from 0.
fn tiers_of(
  tables tables: table_store.Tables,
  tradeskill_id tradeskill_id: Int,
) -> List(TradeskillTalentTier) {
  tradeskill_talent_tier.all(tables)
  |> list.filter(fn(row) { row.trade_skill_id == tradeskill_id })
  |> list.sort(fn(a, b) { int.compare(a.id, b.id) })
  |> list.take(most_tiers)
}

/// The tier at an index, from 0.
fn tier_at(
  tiers tiers: List(TradeskillTalentTier),
  index index: Int,
) -> Result(TradeskillTalentTier, Nil) {
  list.drop(tiers, index) |> list.first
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

/// The pick of `bonus_id` in the tier `tier_index`, or why the client never sends it. No tier
/// needs another to be picked first, and no station is needed.
pub fn pick(
  book book: List(store.HeldTradeskill),
  talents talents: tradeskill_book.Talents,
  tables tables: table_store.Tables,
  tradeskill_id tradeskill_id: Int,
  tier_index tier_index: Int,
  bonus_id bonus_id: Int,
) -> Result(store.HeldTalent, PickRefusal) {
  use <- bool.guard(
    when: !tradeskill_book.holds(book:, tradeskill_id:),
    return: Error(PickNotActive),
  )
  use tier <- result.try(
    tier_at(tiers: tiers_of(tables:, tradeskill_id:), index: tier_index)
    |> result.replace_error(NoTier),
  )
  let picked =
    dict.get(talents.picks, tradeskill_id)
    |> result.try(dict.get(_, tier_index))
  use <- bool.guard(when: result.is_ok(picked), return: Error(TierPicked))
  let points = result.unwrap(dict.get(talents.points, tradeskill_id), 0)
  use <- bool.guard(
    when: points < tier.points_to_unlock,
    return: Error(PointsShort),
  )
  use <- bool.guard(
    when: !list.contains(talent_bonus.offered(tier:), bonus_id),
    return: Error(NotOfTheTier),
  )
  Ok(store.HeldTalent(tradeskill_id:, tier_index:, bonus_id:))
}

/// How a refused pick is logged, one key and one text for each reason.
pub fn pick_words(reason reason: PickRefusal) -> tradeskill_book.RefusalWords {
  case reason {
    PickNotActive ->
      tradeskill_book.RefusalWords(
        key: "talent pick: not active",
        text: "the tradeskill is not an active entry of the character",
      )
    NoTier ->
      tradeskill_book.RefusalWords(
        key: "talent pick: no tier",
        text: "the tradeskill has no talent tier at the index",
      )
    TierPicked ->
      tradeskill_book.RefusalWords(
        key: "talent pick: tier picked",
        text: "the tier already holds a pick",
      )
    PointsShort ->
      tradeskill_book.RefusalWords(
        key: "talent pick: points short",
        text: "the character has fewer talent points than the tier needs",
      )
    NotOfTheTier ->
      tradeskill_book.RefusalWords(
        key: "talent pick: not of the tier",
        text: "the tier does not offer the bonus",
      )
  }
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

/// The reset of the tradeskill's picks, or why the client never sends it. The price is the
/// respecCost of the picked tier with the highest index (`0x14059aaa0`).
pub fn reset(
  book book: List(store.HeldTradeskill),
  picks picks: List(store.HeldTalent),
  currencies currencies: Currencies,
  tables tables: table_store.Tables,
  tradeskill_id tradeskill_id: Int,
) -> Result(Reset, ResetRefusal) {
  use <- bool.guard(
    when: !tradeskill_book.holds(book:, tradeskill_id:),
    return: Error(ResetNotActive),
  )
  let picked =
    list.filter(picks, fn(pick) { pick.tradeskill_id == tradeskill_id })
    |> list.sort(fn(a, b) { int.compare(a.tier_index, b.tier_index) })
  let tiers = tiers_of(tables:, tradeskill_id:)
  use highest <- result.try(
    list.filter_map(picked, fn(pick) { tier_at(tiers:, index: pick.tier_index) })
    |> list.last
    |> result.replace_error(NothingPicked),
  )
  let currency_type_id = reset_currency(tables:, tradeskill_id:)
  let held = currency.held(currencies:, currency_type_id:)
  use <- bool.guard(when: held < highest.respec_cost, return: Error(PriceShort))
  Ok(Reset(
    tradeskill_id:,
    picks: picked,
    price: store.CurrencyChange(
      currency_type_id:,
      held:,
      after: held - highest.respec_cost,
    ),
  ))
}

/// Credits for a hobby's reset and Crafting Vouchers for any other's.
fn reset_currency(
  tables tables: table_store.Tables,
  tradeskill_id tradeskill_id: Int,
) -> Int {
  let hobby =
    tradeskill.get(tables:, id: TradeskillId(tradeskill_id))
    |> result.map(tradeskill_book.hobby)
    |> result.unwrap(False)
  case hobby {
    True -> currency.credits_type
    False -> crafting_vouchers_type
  }
}

/// How a refused reset is logged, one key and one text for each reason.
pub fn reset_words(
  reason reason: ResetRefusal,
) -> tradeskill_book.RefusalWords {
  case reason {
    ResetNotActive ->
      tradeskill_book.RefusalWords(
        key: "talent reset: not active",
        text: "the tradeskill is not an active entry of the character",
      )
    NothingPicked ->
      tradeskill_book.RefusalWords(
        key: "talent reset: nothing picked",
        text: "the tradeskill holds no pick",
      )
    PriceShort ->
      tradeskill_book.RefusalWords(
        key: "talent reset: price short",
        text: "the character holds less than the price",
      )
  }
}

/// The entries of `book` an 0x0860 is owed for: those of `changes`, then those whose points the
/// completed entries of `achieved` raised, each once. Every 0x0860 replaces the client's points
/// and picks of its tradeskill.
pub fn owed(
  book book: List(store.HeldTradeskill),
  changes changes: List(store.HeldTradeskill),
  achieved achieved: List(store.HeldAchievement),
  tables tables: table_store.Tables,
) -> List(store.HeldTradeskill) {
  let raised = achievement_earn.talent_points(tables:, held: achieved)
  let told = list.map(changes, fn(entry) { entry.tradeskill_id })
  list.append(
    changes,
    list.filter(book, fn(entry) {
      dict.has_key(raised, entry.tradeskill_id)
      && !list.contains(told, entry.tradeskill_id)
    }),
  )
}

/// Why a pick or a reset is not taken while a finish cast runs, as an additive is not: the start
/// and the landing of the cast use the same talents. The client refuses neither (marked: the
/// server's choice). A finish pressed before a pick's 0x084C arrives is judged with the new
/// talents, which the window did not show yet.
pub fn finishing_words() -> tradeskill_book.RefusalWords {
  tradeskill_book.RefusalWords(
    key: "talent change: finish cast runs",
    text: "the craft's finish cast runs",
  )
}

/// How a change asked of the store is named in the log.
pub fn save_named(request request: store.TalentsRequest) -> String {
  case request {
    store.PickTalent(pick:, ..) ->
      "the talent pick of the tradeskill " <> int.to_string(pick.tradeskill_id)
    store.ResetTalents(tradeskill_id:, ..) ->
      "the talent reset of the tradeskill " <> int.to_string(tradeskill_id)
  }
}

/// What the talents do not do yet, for the coverage measure.
pub fn gaps() -> List(gap.Entry) {
  [
    gap.Entry(
      area: "Tradeskills",
      missing: "a picked talent of the bonus kinds 5 (experience), 10 (output count), 11 (materials kept), 14 (an additive's cost and a vendor's price), 15 (an additive's power), 16 and 17 (target size), 20 (discovery size), 26 (an extra additive) and 28 (catalyst): the server saves and tells the pick and applies nothing of these kinds",
    ),
    gap.Entry(
      area: "Tradeskills",
      missing: "the Cooking talent \"Gatherer\" (TradeskillBonus 153): its text promises more plants and produce, its row holds no bonus kind to say how much, and a harvest gives no more",
    ),
    gap.Entry(
      area: "Tradeskills",
      missing: "the TradeskillBonus rows no talent tier of a tradeskill offers, which achievements and tiers would give: none is applied or told",
    ),
    gap.Entry(
      area: "Tradeskills",
      missing: "a source of Crafting Vouchers (currency 4): nothing the server does gives them, so a reset of any tradeskill but a hobby needs vouchers set by hand",
    ),
  ]
}
