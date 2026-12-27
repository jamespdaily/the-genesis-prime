//// The bonuses a character's picked crafting talents give, looked up as the client looks them
//// up, and the 0x084C that tells them.
////
//// ```text
//// picks ──▶ one entry for each applied kind of each picked bonus ──┬──▶ `sum`, `held`: the rules
////                                                                  └──▶ 0x084C
//// ```
////
//// - **A pick's first filter is the tradeskill of the tier it is picked in**, not the row's
////   objectIdPrimary: two rows name another (329, on an Armorer tier, names Outfitter; 331, on
////   Outfitter tiers, names Weaponsmith in one slot), and their tooltips name no tradeskill, so
////   the tier's is a marked guess. The other two filters are objectIdSecondary and objectIdTertiary.
//// - **Only the kinds the server applies are held**, so the client's window never shows a bonus
////   the server ignores.
//// - **A flag kind goes only through `held`** (`0x14079e7c0`): the client's sum answers 1 for one
////   whether or not anything is picked (`0x14079e410`).

import genesis_prime/data/message/bit_stream
import genesis_prime/data/message/float32
import genesis_prime/data/message/tradeskill_bonus_entry.{TradeskillBonusEntry}
import genesis_prime/data/message/tradeskill_bonus_list.{TradeskillBonusList}
import genesis_prime/data/table/id.{TradeskillBonusId}
import genesis_prime/data/table/loader/store as table_store
import genesis_prime/data/table/tradeskill_bonus.{type TradeskillBonus}
import genesis_prime/data/table/tradeskill_talent_tier.{
  type TradeskillTalentTier,
}
import genesis_prime/platform/socket/frame.{type Frame, Frame}
import genesis_prime/platform/store/store
import gleam/float
import gleam/int
import gleam/list
import gleam/order
import gleam/result

/// A bonus kind that adds up.
pub type Amount {
  /// Kind 1: the hundredths taken off the share a mismatched element adds.
  MismatchCut
  /// Kind 2: the hundredths added to the highest failure chance.
  HighestChanceAdded
  /// Kind 3: the steps the charge limit is raised by.
  ChargeSteps
  /// Kind 6: the count taken off a material's need.
  MaterialSaved
  /// Kind 8: the hundredths taken off the failure chance.
  FailureCut
  /// Kind 9: the times one click of charge is halved.
  FinerSteps
  /// Kind 21: the power of two the Assault and Support split is divided into.
  SplitGranularity
}

/// A bonus kind that holds or does not.
pub type Flag {
  /// Kind 12: the element in the second filter is never drawn.
  ElementBlocked
  /// Kind 13: a crafted item names its maker.
  MakersMark
}

/// The kinds a tier of a tradeskill offers that the server applies nothing of, each with what
/// it changes: the gap of the talents is written from them.
pub const unbuilt_kinds = [
  #(5, "experience"),
  #(10, "output count"),
  #(11, "materials kept"),
  #(14, "an additive's cost and a vendor's price"),
  #(15, "an additive's power"),
  #(16, "target size"),
  #(17, "target size"),
  #(20, "discovery size"),
  #(26, "an extra additive"),
  #(28, "catalyst"),
]

/// The client's added amount before it cuts a sum to a whole number (`0x1405e6300`).
const cut_margin = 0.00001

/// A kind the server applies.
type Kind {
  Summed(Amount)
  Flagged(Flag)
}

/// The kind of a tradeskillBonusEnum, `Error(Nil)` for one the server applies nothing of.
fn kind_of(number number: Int) -> Result(Kind, Nil) {
  case number {
    1 -> Ok(Summed(MismatchCut))
    2 -> Ok(Summed(HighestChanceAdded))
    3 -> Ok(Summed(ChargeSteps))
    6 -> Ok(Summed(MaterialSaved))
    8 -> Ok(Summed(FailureCut))
    9 -> Ok(Summed(FinerSteps))
    12 -> Ok(Flagged(ElementBlocked))
    13 -> Ok(Flagged(MakersMark))
    21 -> Ok(Summed(SplitGranularity))
    _ -> Error(Nil)
  }
}

/// One bonus of a pick: its kind and the number 0x084C sends for it, its three filters (0
/// matches any) and its values.
type Entry {
  Entry(
    kind: Kind,
    number: Int,
    tradeskill_id: Int,
    second: Int,
    third: Int,
    value: Float,
    whole: Int,
  )
}

/// The bonuses of a character's picks.
pub opaque type Bonuses {
  Bonuses(entries: List(Entry))
}

/// The bonuses a talent tier offers. An empty column holds 0, which is no bonus.
pub fn offered(tier tier: TradeskillTalentTier) -> List(Int) {
  [
    tier.trade_skill_bonus_id00,
    tier.trade_skill_bonus_id01,
    tier.trade_skill_bonus_id02,
    tier.trade_skill_bonus_id03,
    tier.trade_skill_bonus_id04,
  ]
  |> list.filter(fn(bonus_id) { bonus_id != 0 })
}

/// The load's check that each bonus a tier offers has its row, as every login reads the rows of
/// the picks.
pub fn requirements() -> List(table_store.Requirement) {
  [
    table_store.Requirement(
      from_table: "TradeskillTalentTier",
      column: "tradeSkillBonusId00 to tradeSkillBonusId04",
      to_table: "TradeskillBonus",
      missing: fn(tables) {
        tradeskill_talent_tier.all(tables)
        |> list.flat_map(fn(tier) { offered(tier:) })
        |> list.filter(fn(bonus_id) {
          result.is_error(tradeskill_bonus.get(
            tables:,
            id: TradeskillBonusId(bonus_id),
          ))
        })
        |> list.unique
      },
    ),
  ]
}

/// The bonuses of `picks`, in the order of their tradeskills and tiers. A pick's row is one its
/// tier names, so a missing row is a table that changed under a stored pick.
pub fn of(
  picks picks: List(store.HeldTalent),
  tables tables: table_store.Tables,
) -> Bonuses {
  picks
  |> list.sort(fn(a, b) {
    int.compare(a.tradeskill_id, b.tradeskill_id)
    |> order.break_tie(int.compare(a.tier_index, b.tier_index))
  })
  |> list.flat_map(fn(pick) {
    case tradeskill_bonus.get(tables:, id: TradeskillBonusId(pick.bonus_id)) {
      Ok(row) -> entries_of(row:, tradeskill_id: pick.tradeskill_id)
      Error(Nil) -> panic as "a picked bonus has its TradeskillBonus row"
    }
  })
  |> Bonuses
}

fn entries_of(
  row row: TradeskillBonus,
  tradeskill_id tradeskill_id: Int,
) -> List(Entry) {
  let entry = fn(number, second, third, value, whole) {
    kind_of(number:)
    |> result.map(fn(kind) {
      Entry(kind:, number:, tradeskill_id:, second:, third:, value:, whole:)
    })
  }
  [
    entry(
      row.tradeskill_bonus_enum00,
      row.object_id_secondary00,
      row.object_id_tertiary00,
      row.value00,
      row.value_int00,
    ),
    entry(
      row.tradeskill_bonus_enum01,
      row.object_id_secondary01,
      row.object_id_tertiary01,
      row.value01,
      row.value_int01,
    ),
    entry(
      row.tradeskill_bonus_enum02,
      row.object_id_secondary02,
      row.object_id_tertiary02,
      row.value02,
      row.value_int02,
    ),
  ]
  |> result.values
}

/// Whether the server applies the bonus kind.
pub fn applied(kind kind: Int) -> Bool {
  result.is_ok(kind_of(number: kind))
}

/// Whether an entry's filter passes what is asked: a 0 on either side matches all.
fn passes(filter filter: Int, asked asked: Int) -> Bool {
  asked == 0 || filter == 0 || asked == filter
}

/// The whole number the client makes of the entries of `amount` that pass the three filters
/// asked (`0x14079e410`, `0x1405e6300`).
pub fn sum(
  bonuses bonuses: Bonuses,
  amount amount: Amount,
  tradeskill_id tradeskill_id: Int,
  output_type_id output_type_id: Int,
  material_type_id material_type_id: Int,
) -> Int {
  list.fold(bonuses.entries, 0.0, fn(total, entry) {
    case
      entry.kind == Summed(amount)
      && passes(filter: entry.tradeskill_id, asked: tradeskill_id)
      && passes(filter: entry.second, asked: output_type_id)
      && passes(filter: entry.third, asked: material_type_id)
    {
      True -> float32.sum(total, entry.value)
      False -> total
    }
  })
  |> float32.sum(float32.rounded(cut_margin))
  |> float.truncate
}

/// Whether a flag kind holds for the tradeskill and the second filter: the output's item type,
/// or for a blocked element the element (`0x14079e7c0`).
pub fn held(
  bonuses bonuses: Bonuses,
  flag flag: Flag,
  tradeskill_id tradeskill_id: Int,
  second second: Int,
) -> Bool {
  list.any(bonuses.entries, fn(entry) {
    entry.kind == Flagged(flag)
    && passes(filter: entry.tradeskill_id, asked: tradeskill_id)
    && passes(filter: entry.second, asked: second)
  })
}

/// Whether there is no bonus to tell.
pub fn is_none(bonuses bonuses: Bonuses) -> Bool {
  list.is_empty(bonuses.entries)
}

/// The 0x084C of the bonuses, which replaces the client's whole list: an empty one removes all.
pub fn frame(bonuses bonuses: Bonuses) -> Frame {
  Frame(
    message_id: tradeskill_bonus_list.message_id,
    body: bit_stream.must(
      TradeskillBonusList(
        bonuses: list.map(bonuses.entries, fn(entry) {
          TradeskillBonusEntry(
            bonus_kind: entry.number,
            object_id_primary: entry.tradeskill_id,
            object_id_secondary: entry.second,
            object_id_tertiary: entry.third,
            value: float32.to_bits(value: entry.value),
            value_int: entry.whole,
          )
        }),
      ),
      tradeskill_bonus_list.encode,
    ),
  )
}
