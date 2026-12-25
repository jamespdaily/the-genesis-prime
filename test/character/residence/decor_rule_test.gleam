//// The rules of the decor crate (genesis_prime/character/residence/decor) on the client's own
//// HousingDecorInfo, ColorShift, GameFormula and Item2 rows. Expected values come from these
//// places.
//// - The catalogue: HousingLib.GetDecorCatalogList lists the rows of hookTypeId 12, 54 and 22
////   (0x140735880) whose unlock prerequisite the player meets (0x1406ad5f0), and leaves out the
////   rows with bit 0 of their flags set.
//// - A price is HousingDecorInfo.cost in the currency costCurrencyTypeId.
//// - A colour costs GameFormula 2369: dataint0 (100,000) credits, or dataint01 (1) service
////   token, account currency 9, when the entry's token bit is set.
//// - The owned limit is GameFormula 1035's dataint0 (1,000) plus 2 for each point of reward
////   property 31 (0x1406aa5a0).
//// - The result codes are the client's HousingResult (opcode.0x536).

import genesis_prime/character/account_currency
import genesis_prime/character/item/currency
import genesis_prime/character/item/wearer
import genesis_prime/character/residence/decor.{
  type At, type Judged, At, Change, Judged, Refusal,
}
import genesis_prime/data/message/decor_entry.{type DecorEntry, DecorEntry}
import genesis_prime/data/table/id.{ClassId, HousingDecorInfoId, Item2Id, RaceId}
import genesis_prime/data/table/loader/store as table_store
import genesis_prime/platform/store/store.{
  type HeldDecor, type HeldItem, CurrencyChange, HeldAccountCurrency,
  HeldAchievement, HeldCurrency, HeldDecor, HeldItem, HeldResidence, NewDecor,
}
import genesis_prime/shared/item/item_charge
import gleam/int
import gleam/list
import gleam/option.{None, Some}
import shared/spell/ability_book_support
import support/decor_entry_support
import support/fixture_tables
import support/item_builder
import support/planted_table.{Integer}
import support/quest_support
import tools/owned_test

const realm = 3

const residence_id = 9

const not_sold = 31

const locked = 25

const colour_refused = 24

const cannot_afford = 21

const full = 45

/// HousingLib.HousingResult: the results of the refusals.
const no_home = 5

const off_the_plot = 14

const cannot_create = 28

const cannot_modify = 29

const cannot_delete = 30

const another_residence = 38

const failed = 1

const buy = 0

const change = 1

const destroy = 2

const credits = 1

const renown = 2

const winterfest = 9

const service_token = 9

const purse = 1_000_000

/// A character at the faction, holding the achievements, on its own plot, holding no decor,
/// with a purse of 1,000,000 of each currency and 5 service tokens, under the limit of 1,000.
fn at_with(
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
fn at(tables tables: table_store.Tables) -> At {
  at_with(tables:, faction_id: 167, achievements: [])
}

/// An entry as HousingLib.PurchaseDecorIntoCrate writes it: the residence, decor id 0, the crate
/// type, the info id and the colour, and no place.
fn entry(info info: Int, colour colour: Int) -> DecorEntry {
  decor_entry_support.crate_entry(
    realm:,
    residence_id:,
    decor_id: 0,
    info:,
    colour:,
  )
}

fn held(decor_id decor_id: Int, info info: Int) -> HeldDecor {
  HeldDecor(
    decor_id:,
    housing_decor_info_id: HousingDecorInfoId(info),
    color_shift_id: 0,
  )
}

/// One entry for each info id, none coloured, paid without tokens.
fn bought(
  tables tables: table_store.Tables,
  at at: At,
  infos infos: List(Int),
) -> Judged {
  decor.judge(
    tables:,
    at:,
    operation: buy,
    entries: list.map(infos, fn(info) { entry(info:, colour: 0) }),
    pay_with_tokens: list.map(infos, fn(_) { 0 }),
  )
}

/// What one purchase of `info` with the given totals gives: the decor added and the currencies
/// lowered.
fn sold(
  info info: Int,
  colour colour: Int,
  currencies currencies: List(#(Int, Int)),
  tokens tokens: List(#(Int, Int)),
) -> Judged {
  let changes = fn(totals: List(#(Int, Int)), before) {
    list.map(totals, fn(total) {
      CurrencyChange(currency_type_id: total.0, held: before, after: total.1)
    })
  }
  Judged(
    change: Some(Change(
      added: [
        NewDecor(
          housing_decor_info_id: HousingDecorInfoId(info),
          color_shift_id: colour,
        ),
      ],
      removed: [],
      currencies: changes(currencies, purse),
      account_currencies: changes(tokens, 5),
    )),
    refusals: [],
  )
}

/// A purchase refused with the code: nothing changes, and no stored entry is sent again.
fn refused(code code: Int) -> Judged {
  Judged(change: None, refusals: [Refusal(code:, stored: None)])
}

pub fn the_catalogue_sells_the_rows_the_client_lists_test() {
  use <- owned_test.run(60_000)
  let tables = fixture_tables.shared()
  let exile = at(tables:)
  // info id, what the server answers, why
  [
    #(27, sold(27, 0, [#(credits, purse - 5000)], []), "hookTypeId 12"),
    #(50, sold(50, 0, [#(renown, purse - 1500)], []), "Renown, hookTypeId 12"),
    #(726, sold(726, 0, [#(renown, purse - 2000)], []), "hookTypeId 54"),
    #(109, sold(109, 0, [#(credits, purse - 1000)], []), "hookTypeId 22"),
    #(29, refused(not_sold), "flags bit 0"),
    #(685, refused(not_sold), "hookTypeId 53 is sold on a warplot only"),
    #(999_999, refused(not_sold), "no such row"),
    #(588, refused(locked), "prerequisite 18 wants base faction 166"),
    #(1894, refused(locked), "prerequisite 36568 wants achievement 5744"),
    #(1727, refused(locked), "prerequisite 31743 wants quest 9585 completed"),
  ]
  |> list.each(fn(row) {
    let #(info, expected, reason) = row
    assert bought(tables:, at: exile, infos: [info]) == expected as reason
  })
  // With the prerequisite met the same rows are sold.
  let dominion = at_with(tables:, faction_id: 166, achievements: [])
  assert bought(tables:, at: dominion, infos: [588])
    == sold(588, 0, [#(credits, purse - 80_000)], [])
    as "the faction of prerequisite 18"
  let achieved = at_with(tables:, faction_id: 167, achievements: [5744])
  assert bought(tables:, at: achieved, infos: [1894])
    == sold(1894, 0, [#(renown, purse - 25_000)], [])
    as "a row of flags 12 is sold on the player's own plot"
  let finished =
    At(
      ..exile,
      quests: quest_support.view_of(rows: [
        quest_support.completed(quest_id: 9585, at: 1),
      ]),
    )
  assert bought(tables:, at: finished, infos: [1727])
    == sold(1727, 0, [#(credits, purse - 10_000)], [])
    as "the finished quest of prerequisite 31743"
}

pub fn a_purchase_costs_the_rows_price_in_its_currency_test() {
  use <- owned_test.run(60_000)
  let tables = fixture_tables.shared()
  let achieved = at_with(tables:, faction_id: 167, achievements: [5743])
  assert bought(tables:, at: achieved, infos: [27])
    == sold(27, 0, [#(credits, purse - 5000)], [])
    as "5,000 credits"
  assert bought(tables:, at: achieved, infos: [50])
    == sold(50, 0, [#(renown, purse - 1500)], [])
    as "1,500 Renown"
  assert bought(tables:, at: achieved, infos: [1897]) == sold(1897, 0, [], [])
    as "row 1897 costs nothing"
  // The one row priced in currency 9 needs a public event that the server never runs, so the
  // test drops the prerequisite and keeps the rest of the client's row.
  use winter <- fixture_tables.changed(
    table: "HousingDecorInfo",
    id: 2464,
    with: [#("prerequisiteIdUnlock", Integer(0))],
  )
  assert bought(tables: winter, at: at(tables: winter), infos: [2464])
    == sold(2464, 0, [#(winterfest, purse - 10)], [])
    as "10 of currency 9"
}

/// One purchase of `info` in `colour`, the token bit as given.
fn bought_in_colour(
  tables tables: table_store.Tables,
  at at: At,
  info info: Int,
  colour colour: Int,
  tokens tokens: Int,
) -> Judged {
  decor.judge(
    tables:,
    at:,
    operation: buy,
    entries: [entry(info:, colour:)],
    pay_with_tokens: [tokens],
  )
}

pub fn a_colour_adds_its_price_in_credits_or_one_token_test() {
  use <- owned_test.run(60_000)
  let tables = fixture_tables.shared()
  let exile = at(tables:)
  assert bought_in_colour(tables:, at: exile, info: 27, colour: 0, tokens: 1)
    == sold(27, 0, [#(credits, purse - 5000)], [])
    as "no colour, so the token bit buys nothing"
  assert bought_in_colour(tables:, at: exile, info: 27, colour: 2, tokens: 0)
    == sold(27, 2, [#(credits, purse - 105_000)], [])
    as "the colour's 100,000 credits on top of the decor's 5,000"
  assert bought_in_colour(tables:, at: exile, info: 27, colour: 2, tokens: 1)
    == sold(27, 2, [#(credits, purse - 5000)], [#(service_token, 4)])
    as "one service token for the colour, the decor still in credits"
  assert bought_in_colour(tables:, at: exile, info: 50, colour: 2, tokens: 0)
    == sold(50, 2, [#(credits, purse - 100_000), #(renown, purse - 1500)], [])
    as "a Renown decor's colour is paid in credits"
}

pub fn a_colour_with_no_row_is_refused_test() {
  use <- owned_test.run(60_000)
  let tables = fixture_tables.shared()
  // ColorShift's ids start at 2.
  list.each([1, 999, 16_383], fn(colour) {
    assert bought_in_colour(
        tables:,
        at: at(tables:),
        info: 27,
        colour:,
        tokens: 0,
      )
      == refused(colour_refused)
      as { "colour " <> int.to_string(colour) }
  })
}

pub fn a_purchase_that_cannot_be_paid_is_refused_with_21_test() {
  use <- owned_test.run(60_000)
  let tables = fixture_tables.shared()
  let with_credits = fn(amount) {
    At(
      ..at(tables:),
      currencies: currency.from_held(held: [
        HeldCurrency(currency_type_id: credits, amount:),
      ]),
    )
  }
  assert bought(tables:, at: with_credits(4999), infos: [27])
    == refused(cannot_afford)
    as "one credit short of the decor"
  assert bought_in_colour(
      tables:,
      at: with_credits(104_999),
      info: 27,
      colour: 2,
      tokens: 0,
    )
    == refused(cannot_afford)
    as "one credit short of the colour"
  assert bought_in_colour(
      tables:,
      at: At(
        ..at(tables:),
        account_currencies: account_currency.from_held(held: []),
      ),
      info: 27,
      colour: 2,
      tokens: 1,
    )
    == refused(cannot_afford)
    as "no service token"
  assert bought(tables:, at: with_credits(1_000_000), infos: [50])
    == refused(cannot_afford)
    as "no Renown"
}

pub fn the_owned_limit_counts_crate_and_placed_test() {
  use <- owned_test.run(60_000)
  let tables = fixture_tables.shared()
  assert decor.owned_limit(tables:, reward_decor: 0) == 1000
    as "GameFormula 1035's dataint0"
  assert decor.owned_limit(tables:, reward_decor: 5) == 1010
    as "2 more for each point of reward property 31"
  let owning = fn(count, limit) {
    At(
      ..at(tables:),
      decor: list.repeat(held(decor_id: 1, info: 27), count),
      owned_limit: limit,
    )
  }
  assert bought(tables:, at: owning(999, 1000), infos: [27])
    == sold(27, 0, [#(credits, purse - 5000)], [])
    as "the thousandth decor"
  assert bought(tables:, at: owning(1000, 1000), infos: [27]) == refused(full)
    as "one more than the limit"
  assert bought(tables:, at: owning(1009, 1010), infos: [27])
    == sold(27, 0, [#(credits, purse - 5000)], [])
    as "the limit with the reward"
  assert bought(tables:, at: owning(1010, 1010), infos: [27]) == refused(full)
    as "one more than the limit with the reward"
  // The entries of the message count too.
  let two = bought(tables:, at: owning(999, 1000), infos: [27, 27])
  assert two
    == Judged(..sold(27, 0, [#(credits, purse - 5000)], []), refusals: [
      Refusal(code: full, stored: None),
    ])
    as "the first of the two fills the crate"
}

pub fn entries_of_one_message_are_judged_in_order_test() {
  use <- owned_test.run(60_000)
  let tables = fixture_tables.shared()
  let poor =
    At(
      ..at(tables:),
      currencies: currency.from_held(held: [
        HeldCurrency(currency_type_id: credits, amount: 6000),
      ]),
    )
  assert bought(tables:, at: poor, infos: [27, 27, 109])
    == Judged(
      change: Some(
        Change(
          added: [
            NewDecor(HousingDecorInfoId(27), 0),
            NewDecor(HousingDecorInfoId(109), 0),
          ],
          removed: [],
          currencies: [
            CurrencyChange(currency_type_id: credits, held: 6000, after: 0),
          ],
          account_currencies: [],
        ),
      ),
      refusals: [Refusal(code: cannot_afford, stored: None)],
    )
    as "money for one decor 27 and then the 1,000 of decor 109, not for two 27s"
}

/// One entry of operation `operation`.
fn judged_one(
  tables tables: table_store.Tables,
  at at: At,
  operation operation: Int,
  entry entry: DecorEntry,
) -> Judged {
  decor.judge(tables:, at:, operation:, entries: [entry], pay_with_tokens: [0])
}

pub fn a_change_of_another_residence_or_off_the_plot_is_refused_test() {
  use <- owned_test.run(60_000)
  let tables = fixture_tables.shared()
  let owner = at(tables:)
  let asked = entry(info: 27, colour: 0)
  [
    #(
      owner,
      DecorEntry(..asked, residence_id: 8),
      another_residence,
      "another id",
    ),
    #(
      owner,
      DecorEntry(..asked, residence_realm: realm + 1),
      another_residence,
      "another realm",
    ),
    #(At(..owner, on_plot: False), asked, off_the_plot, "not on the plot"),
    #(At(..owner, residence: None), asked, no_home, "no residence"),
  ]
  |> list.each(fn(row) {
    let #(at, entry, code, reason) = row
    assert judged_one(tables:, at:, operation: buy, entry:) == refused(code)
      as reason
  })
}

pub fn operations_3_and_4_and_kinds_not_for_the_crate_are_refused_test() {
  use <- owned_test.run(60_000)
  let tables = fixture_tables.shared()
  let lamp = held(decor_id: 5_000_000_000_000, info: 86)
  let owner = At(..at(tables:), decor: [lamp])
  let of_lamp =
    DecorEntry(..entry(info: 86, colour: 0), decor_id: lamp.decor_id)
  list.each([3, 4, 5, 6, 7], fn(operation) {
    assert judged_one(tables:, at: owner, operation:, entry: of_lamp)
      == Judged(change: None, refusals: [Refusal(failed, Some(lamp))])
      as { "operation " <> int.to_string(operation) }
  })
  assert judged_one(tables:, at: owner, operation: change, entry: of_lamp)
    == Judged(change: None, refusals: [Refusal(cannot_modify, Some(lamp))])
    as "a change is not built: the stored entry goes back"
  list.each(
    [
      DecorEntry(..entry(info: 27, colour: 0), decor_type: 4),
      DecorEntry(..entry(info: 27, colour: 0), decor_type: 6),
      DecorEntry(..entry(info: 27, colour: 0), decor_id: 5),
    ],
    fn(placed) {
      assert judged_one(tables:, at: owner, operation: buy, entry: placed)
        == refused(cannot_create)
        as "a purchase goes to the crate with no decor id"
    },
  )
}

pub fn a_crate_decor_is_destroyed_and_pays_nothing_test() {
  use <- owned_test.run(60_000)
  let tables = fixture_tables.shared()
  let lamp = held(decor_id: 5_000_000_000_000, info: 86)
  let chair = held(decor_id: 5_000_000_000_001, info: 27)
  let owner = At(..at(tables:), decor: [lamp, chair])
  let of = fn(decor_id, info) {
    DecorEntry(..entry(info:, colour: 0), decor_id:)
  }
  assert judged_one(
      tables:,
      at: owner,
      operation: destroy,
      entry: of(lamp.decor_id, 86),
    )
    == Judged(
      change: Some(
        Change(
          added: [],
          removed: [lamp],
          currencies: [],
          account_currencies: [],
        ),
      ),
      refusals: [],
    )
    as "the row goes and nothing is paid back (text 134849)"
  assert judged_one(tables:, at: owner, operation: destroy, entry: of(12, 86))
    == refused(cannot_delete)
    as "a decor the character does not hold"
  assert judged_one(
      tables:,
      at: owner,
      operation: destroy,
      entry: of(chair.decor_id, 86),
    )
    == Judged(change: None, refusals: [Refusal(cannot_delete, Some(chair))])
    as "an info id that is not the decor's"
  assert decor.judge(
      tables:,
      at: owner,
      operation: destroy,
      entries: [of(lamp.decor_id, 86), of(lamp.decor_id, 86)],
      pay_with_tokens: [0, 0],
    )
    == Judged(
      change: Some(
        Change(
          added: [],
          removed: [lamp],
          currencies: [],
          account_currencies: [],
        ),
      ),
      refusals: [Refusal(cannot_delete, None)],
    )
    as "one decor is destroyed once, and its entry is not sent again"
}

/// A held item of the Item2 row in the bags (location 1).
fn item(item2 item2: Int, stack stack: Int) -> HeldItem {
  HeldItem(
    ..item_builder.held_item(),
    item_guid: 77,
    item2_id: Item2Id(item2),
    stack_count: stack,
  )
}

pub fn a_decor_item_becomes_one_crate_decor_test() {
  use <- owned_test.run(60_000)
  let tables = fixture_tables.shared()
  let owner = at(tables:)
  let new = fn(info) { NewDecor(HousingDecorInfoId(info), 0) }
  // item, character, what the use gives, why
  [
    #(
      item(15_082, 3),
      owner,
      Ok(#(item_charge.StackLowered(2), new(27))),
      "one of a stack of 3",
    ),
    #(item(15_082, 1), owner, Ok(#(item_charge.Gone, new(27))), "the last one"),
    #(item(15_238, 1), owner, Ok(#(item_charge.Gone, new(334))), "no stack"),
    #(
      item(15_083, 1),
      owner,
      Ok(#(item_charge.Gone, new(29))),
      "a decor no vendor sells is still the item's",
    ),
    #(
      item(15_082, 1),
      At(..owner, on_plot: False),
      Ok(#(item_charge.Gone, new(27))),
      "away from the plot",
    ),
    #(item(1039, 1), owner, Error(not_sold), "an item with no decor"),
    #(
      HeldItem(..item(15_082, 1), location: 2),
      owner,
      Error(not_sold),
      "an item in the bank",
    ),
    #(
      item(15_082, 1),
      At(..owner, residence: None),
      Error(no_home),
      "no residence",
    ),
    #(
      item(15_082, 1),
      At(..owner, decor: list.repeat(held(decor_id: 1, info: 27), 1000)),
      Error(full),
      "the crate is full, so the item stays",
    ),
  ]
  |> list.each(fn(row) {
    let #(item, at, expected, reason) = row
    assert decor.crate_item(tables:, at:, item:) == expected as reason
  })
}
