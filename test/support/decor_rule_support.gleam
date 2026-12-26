//// The character the decor rules are tested on (`genesis_prime/character/residence/decor`): one
//// on its own plot with money and no decor, the decor it may hold, and the entries of 0x050B it
//// sends (`opcode.0x50b`, `opcode.0x4de.decor_entry`).

import genesis_prime/character/account_currency
import genesis_prime/character/item/currency
import genesis_prime/character/item/wearer
import genesis_prime/character/residence/decor.{
  type At, type Judged, At, Judged, Refusal,
}
import genesis_prime/data/message/decor_entry.{type DecorEntry}
import genesis_prime/data/table/id.{ClassId, HousingDecorInfoId, RaceId}
import genesis_prime/data/table/loader/store as table_store
import genesis_prime/platform/store/store.{
  type HeldDecor, type PlacedType, type Placement, DecorPosition, DecorRotation,
  HeldAccountCurrency, HeldAchievement, HeldCurrency, HeldDecor, HeldResidence,
  Placement,
}
import gleam/list
import gleam/option.{type Option, None, Some}
import shared/spell/ability_book_support
import support/decor_entry_support
import support/quest_support

pub const realm = 3

pub const residence_id = 9

pub const credits = 1

pub const renown = 2

pub const winterfest = 9

pub const service_token = 9

pub const purse = 1_000_000

/// A character at the faction, holding the achievements, on its own plot, holding no decor,
/// with a purse of 1,000,000 of each currency and 5 service tokens, under the limit of 1,000.
pub fn at_with(
  tables tables: table_store.Tables,
  faction_id faction_id: Int,
  achievements achievements: List(Int),
) -> At {
  At(
    residence: Some(HeldResidence(residence_id:, housing_property_info_id: 35)),
    realm_id: realm,
    on_plot: True,
    decor: [],
    currencies: currency.from_held(held: [
      HeldCurrency(currency_type_id: credits, amount: purse),
      HeldCurrency(currency_type_id: renown, amount: purse),
      HeldCurrency(currency_type_id: winterfest, amount: purse),
    ]),
    account_currencies: account_currency.from_held(held: [
      HeldAccountCurrency(account_currency_type_id: service_token, amount: 5),
    ]),
    owned_limit: 1000,
    placed_limits: decor.PlacedLimits(inside: 500, outside: 500),
    wearer: wearer.of(
      tables:,
      faction_id:,
      level: 50,
      race_id: RaceId(1),
      class_id: ClassId(1),
      path: 0,
      gender: 0,
      world_id: 1229,
      zone: 1136,
      items: [],
      materials: [],
      tradeskills: [],
      achievements: list.map(achievements, fn(achievement_id) {
        HeldAchievement(
          achievement_id:,
          word_a: 1,
          word_b: 0,
          completed_filetime: 132_000_000_000_000_000,
        )
      }),
      loadout: ability_book_support.loadout_of(tables:, class_id: 1),
      open_sets: [],
    ),
    quests: quest_support.view_of(rows: []),
  )
}

/// `at_with` for an Exile (faction 167) with no achievement.
pub fn at(tables tables: table_store.Tables) -> At {
  at_with(tables:, faction_id: 167, achievements: [])
}

/// An entry as HousingLib.PurchaseDecorIntoCrate writes it: the residence, decor id 0, the crate
/// type, the info id and the colour, and no place.
pub fn entry(info info: Int, colour colour: Int) -> DecorEntry {
  decor_entry_support.crate_entry(
    realm:,
    residence_id:,
    decor_id: 0,
    info:,
    colour:,
  )
}

pub fn held(decor_id decor_id: Int, info info: Int) -> HeldDecor {
  HeldDecor(
    decor_id:,
    housing_decor_info_id: HousingDecorInfoId(info),
    color_shift_id: 0,
    placed: None,
  )
}

/// Where a decor stands at this x and height on plot 0, with no turn, scale 1 and no link.
pub fn placement(
  placed_type placed_type: PlacedType,
  x x: Float,
  y y: Float,
) -> Placement {
  Placement(
    placed_type:,
    mannequin_word: 0,
    plot_index: 0,
    scale: 1.0,
    position: DecorPosition(x:, y:, z: 0.0),
    rotation: DecorRotation(x: 0.0, y: 0.0, z: 0.0, w: 1.0),
    parent_decor_id: None,
  )
}

/// What a message of `operation` with these entries gives, none paid with a token.
pub fn judged(
  tables tables: table_store.Tables,
  at at: At,
  operation operation: Int,
  entries entries: List(DecorEntry),
) -> Judged {
  decor.judge(
    tables:,
    at:,
    operation:,
    entries:,
    pay_with_tokens: list.map(entries, fn(_) { 0 }),
  )
}

/// A message whose one refused entry leaves nothing to change, the decor of `decor_id` sent
/// again as it is stored.
pub fn refused(code code: Int, decor_id decor_id: Option(Int)) -> Judged {
  Judged(change: None, refusals: [Refusal(code:, decor_id:)])
}
