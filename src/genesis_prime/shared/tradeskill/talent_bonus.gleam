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
////   Outfitter tiers, names Weaponsmith in one slot), and their tooltips say the tier's (marked
////   guess). The other two filters are objectIdSecondary and objectIdTertiary.
//// - **Only the kinds the server applies are held**, so the client's window never shows a bonus
////   the server ignores.
//// - **A flag kind goes only through `held`** (`0x14079e7c0`): the client's sum answers 1 for one
////   whether or not anything is picked (`0x14079e410`).

import genesis_prime/data/message/bit_stream
import genesis_prime/data/message/float32
import genesis_prime/data/message/tradeskill_bonus_entry.{TradeskillBonusEntry}
import genesis_prime/data/message/tradeskill_bonus_list.{TradeskillBonusList}
import genesis_prime/data/table/id.{Item2Id, TradeskillBonusId}
import genesis_prime/data/table/item2
import genesis_prime/data/table/loader/store as table_store
import genesis_prime/data/table/tradeskill_bonus.{type TradeskillBonus}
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

/// The kinds of `Amount` and `Flag`.
const applied_kinds = [1, 2, 3, 6, 8, 9, 12, 13, 21]

/// The kinds a tier of a tradeskill offers that the server applies nothing of.
pub const unbuilt_kinds = [5, 10, 11, 14, 15, 16, 17, 20, 26, 28]

/// The client's added amount before it cuts a sum to a whole number (`0x1405e6300`).
const cut_margin = 0.00001

/// One bonus of a pick: a kind, its three filters (0 matches any) and its values.
type Entry {
  Entry(
    kind: Int,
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

/// The bonuses of a character that picked nothing.
pub fn none() -> Bonuses {
  Bonuses(entries: [])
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
  let entry = fn(kind, second, third, value, whole) {
    Entry(kind:, tradeskill_id:, second:, third:, value:, whole:)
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
  |> list.filter(fn(entry) { applied(entry.kind) })
}

/// Whether the server applies the bonus kind.
pub fn applied(kind kind: Int) -> Bool {
  list.contains(applied_kinds, kind)
}

/// The Item2Type of an item, which a bonus filters by.
pub fn item_type(
  tables tables: table_store.Tables,
  item2_id item2_id: Int,
) -> Result(Int, Nil) {
  item2.get(tables:, id: Item2Id(item2_id))
  |> result.map(fn(row) { row.item2_type_id })
  |> result.replace_error(Nil)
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
  let kind = case amount {
    MismatchCut -> 1
    HighestChanceAdded -> 2
    ChargeSteps -> 3
    MaterialSaved -> 6
    FailureCut -> 8
    FinerSteps -> 9
    SplitGranularity -> 21
  }
  list.fold(bonuses.entries, 0.0, fn(total, entry) {
    case
      entry.kind == kind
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
  let kind = case flag {
    ElementBlocked -> 12
    MakersMark -> 13
  }
  list.any(bonuses.entries, fn(entry) {
    entry.kind == kind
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
            bonus_kind: entry.kind,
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
