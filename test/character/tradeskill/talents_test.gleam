//// The rules of crafting talents (`genesis_prime/character/tradeskill/talents`). Expected values
//// come from these places.
//// - A pick (`0x14059a900`, `opcode.0x84e`): the tradeskill is active, the tier index is below
////   10 and has a tier, nothing is picked in the tier, the talent points reach the tier's
////   pointsToUnlock and the bonus is one of the tier's five. Points are compared, not spent, and
////   no order between tiers is checked.
//// - A reset (`0x14059acb0`, `0x14059aaa0`): the tradeskill is active and holds a pick; it costs
////   the respecCost of the picked tier of the highest index, in Crafting Vouchers (currency 4),
////   or in credits (currency 1) for a hobby (Tradeskill.flags bit 0).
//// - A tier's index is its place among the tradeskill's TradeskillTalentTier rows
////   (`0x1405bcf90`). Weaponsmith (1) has tiers that unlock at 3, 6 and 9 points, cost 100, 200
////   and 300 and hold the bonuses 359 to 361, then 306, 308 and 303. Cooking (2), a hobby, has a
////   first tier at 5 points that costs 100 and holds 146. Technologist (16) has six tiers.
//// - Points (`TradeskillAchievementReward.talentPoints`): the tradeskill is the one whose
////   achievementCategoryId is the achievement's category or a parent of it. Achievements 6675,
////   6676 and 6677 give Weaponsmith 1, 2 and 3 points from category 19, a child of its category
////   13; 2531 gives Cooking 1 point; 342 has no reward row.

import genesis_prime/character/item/currency
import genesis_prime/character/tradeskill/talents
import genesis_prime/character/tradeskill/tradeskill_book
import genesis_prime/data/table/loader/store as table_store
import genesis_prime/data/table/tradeskill_achievement_reward
import genesis_prime/platform/store/store.{
  type HeldTalent, type HeldTradeskill, CurrencyChange, HeldAchievement,
  HeldTalent,
}
import gleam/dict
import gleam/int
import gleam/list
import support/character_tables
import support/client_tables
import support/tradeskill_learn_support as learning
import tools/owned_test
import unitest

const weaponsmith = 1

const cooking = 2

const technologist = 16

const filetime = 133_000_000_000_000_000

fn value(
  points points: List(#(Int, Int)),
  picks picks: List(#(Int, List(#(Int, Int)))),
) -> tradeskill_book.Talents {
  tradeskill_book.Talents(
    points: dict.from_list(points),
    picks: dict.from_list(
      list.map(picks, fn(pair) { #(pair.0, dict.from_list(pair.1)) }),
    ),
  )
}

type PickRow {
  PickRow(
    why: String,
    book: List(HeldTradeskill),
    points: Int,
    picked: List(#(Int, Int)),
    tradeskill: Int,
    tier: Int,
    bonus: Int,
    expected: Result(HeldTalent, talents.PickRefusal),
  )
}

pub fn talent_pick_refusals_test() -> Nil {
  use <- owned_test.run(10_000)
  let tables = character_tables.shared()
  let row =
    PickRow(
      why: "the points the tier needs and a bonus of the tier",
      book: [learning.held_active(weaponsmith, 0)],
      points: 3,
      picked: [],
      tradeskill: weaponsmith,
      tier: 0,
      bonus: 359,
      expected: Ok(HeldTalent(weaponsmith, 0, 359)),
    )
  list.each(
    [
      row,
      PickRow(
        ..row,
        why: "a later tier with none below it picked",
        points: 6,
        tier: 1,
        bonus: 306,
        expected: Ok(HeldTalent(weaponsmith, 1, 306)),
      ),
      PickRow(
        ..row,
        why: "a tradeskill the character does not hold",
        book: [],
        expected: Error(talents.PickNotActive),
      ),
      PickRow(
        ..row,
        why: "a tradeskill the character dropped",
        book: [learning.held_inactive(weaponsmith, 0)],
        expected: Error(talents.PickNotActive),
      ),
      PickRow(
        ..row,
        why: "tier index 10",
        points: 100,
        tier: 10,
        expected: Error(talents.NoTier),
      ),
      PickRow(
        ..row,
        why: "a tier index with no row: Technologist has six",
        book: [learning.held_active(technologist, 0)],
        points: 100,
        tradeskill: technologist,
        tier: 6,
        expected: Error(talents.NoTier),
      ),
      PickRow(
        ..row,
        why: "a tier that holds a pick, so a pick sent twice too",
        points: 30,
        picked: [#(0, 360)],
        expected: Error(talents.TierPicked),
      ),
      PickRow(
        ..row,
        why: "one point short",
        points: 2,
        expected: Error(talents.PointsShort),
      ),
      PickRow(
        ..row,
        why: "a bonus of the tier above",
        bonus: 306,
        expected: Error(talents.NotOfTheTier),
      ),
      PickRow(
        ..row,
        why: "bonus 0, which the tier's empty columns hold",
        bonus: 0,
        expected: Error(talents.NotOfTheTier),
      ),
    ],
    fn(row) {
      assert talents.pick(
          book: row.book,
          talents: value(points: [#(row.tradeskill, row.points)], picks: [
            #(row.tradeskill, row.picked),
          ]),
          tables:,
          tradeskill_id: row.tradeskill,
          tier_index: row.tier,
          bonus_id: row.bonus,
        )
        == row.expected
        as row.why
    },
  )
}

fn holding(amounts: List(#(Int, Int))) -> currency.Currencies {
  list.fold(amounts, currency.from_held([]), fn(held, pair) {
    currency.with_amount(
      currencies: held,
      currency_type_id: pair.0,
      total: pair.1,
    )
  })
}

pub fn talent_reset_costs_the_highest_tier_in_its_currency_test() -> Nil {
  use <- owned_test.run(10_000)
  let tables = character_tables.shared()
  list.each(
    [
      #(
        "Weaponsmith pays Crafting Vouchers",
        weaponsmith,
        [HeldTalent(weaponsmith, 0, 359)],
        [#(4, 500), #(1, 9000)],
        [HeldTalent(weaponsmith, 0, 359)],
        CurrencyChange(currency_type_id: 4, held: 500, after: 400),
      ),
      #(
        "Cooking, a hobby, pays credits, and the price held is enough",
        cooking,
        [HeldTalent(cooking, 0, 146)],
        [#(1, 100)],
        [HeldTalent(cooking, 0, 146)],
        CurrencyChange(currency_type_id: 1, held: 100, after: 0),
      ),
      #(
        "the price is the highest tier's, not the last picked one's; the other tradeskill's "
          <> "pick is not reset",
        weaponsmith,
        [
          HeldTalent(weaponsmith, 2, 310),
          HeldTalent(weaponsmith, 0, 359),
          HeldTalent(cooking, 0, 146),
        ],
        [#(4, 1000)],
        [HeldTalent(weaponsmith, 0, 359), HeldTalent(weaponsmith, 2, 310)],
        CurrencyChange(currency_type_id: 4, held: 1000, after: 700),
      ),
    ],
    fn(row) {
      let #(why, tradeskill_id, picks, held, reset, price) = row
      assert talents.reset(
          book: [
            learning.held_active(weaponsmith, 0),
            learning.held_active(cooking, 0),
          ],
          picks:,
          currencies: holding(held),
          tables:,
          tradeskill_id:,
        )
        == Ok(talents.Reset(tradeskill_id:, picks: reset, price:))
        as why
    },
  )
}

pub fn talent_reset_refusals_test() -> Nil {
  use <- owned_test.run(10_000)
  let tables = character_tables.shared()
  let picked = [HeldTalent(weaponsmith, 0, 359)]
  list.each(
    [
      #(
        "a dropped tradeskill",
        [learning.held_inactive(weaponsmith, 0)],
        picked,
        500,
        talents.ResetNotActive,
      ),
      #("a tradeskill not held", [], picked, 500, talents.ResetNotActive),
      #(
        "nothing picked, so a reset sent twice",
        [learning.held_active(weaponsmith, 0)],
        [],
        500,
        talents.NothingPicked,
      ),
      #(
        "only another tradeskill's pick",
        [learning.held_active(weaponsmith, 0)],
        [HeldTalent(cooking, 0, 146)],
        500,
        talents.NothingPicked,
      ),
      #(
        "one voucher short, whatever the credits",
        [learning.held_active(weaponsmith, 0)],
        picked,
        99,
        talents.PriceShort,
      ),
    ],
    fn(row) {
      let #(why, book, picks, vouchers, refusal) = row
      assert talents.reset(
          book:,
          picks:,
          currencies: holding([#(4, vouchers), #(1, 9000)]),
          tables:,
          tradeskill_id: weaponsmith,
        )
        == Error(refusal)
        as why
    },
  )
}

fn completed(achievement_id: Int) -> store.HeldAchievement {
  HeldAchievement(
    achievement_id:,
    word_a: 1,
    word_b: 0,
    completed_filetime: filetime,
  )
}

pub fn talent_points_are_the_completed_achievements_of_the_tradeskill_test() -> Nil {
  use <- owned_test.run(10_000)
  let tables = character_tables.shared()
  let points = fn(achievements) {
    talents.of(achievements:, picks: [], tables:).points
    |> dict.to_list
    |> list.sort(fn(a, b) { int.compare(a.0, b.0) })
  }
  list.each(
    [
      #("through a child category", [completed(6675)], [#(weaponsmith, 1)]),
      #(
        "an entry that is not complete",
        [HeldAchievement(..completed(6675), completed_filetime: 0)],
        [],
      ),
      #("an achievement with no reward row", [completed(342)], []),
      #(
        "two tradeskills, each with its sum",
        [completed(342), completed(2531), completed(6675), completed(6676)],
        [#(weaponsmith, 3), #(cooking, 1)],
      ),
    ],
    fn(row) {
      let #(why, achievements, expected) = row
      assert points(achievements) == expected as why
    },
  )
  assert talents.of(
      achievements: [],
      picks: [
        HeldTalent(weaponsmith, 0, 359),
        HeldTalent(weaponsmith, 2, 310),
        HeldTalent(cooking, 0, 146),
      ],
      tables:,
    )
    == value(points: [], picks: [
      #(weaponsmith, [#(0, 359), #(2, 310)]),
      #(cooking, [#(0, 146)]),
    ])
    as "the picks, by tradeskill and tier index"
}

/// The talent points each tradeskill's completed achievements give over `rows`.
fn all_points(
  rows rows: List(tradeskill_achievement_reward.TradeskillAchievementReward),
  tables tables: table_store.Tables,
) -> List(#(Int, Int)) {
  talents.of(
    achievements: list.map(rows, fn(row) { completed(row.achievement_id) }),
    picks: [],
    tables:,
  ).points
  |> dict.to_list
  |> list.sort(fn(a, b) { int.compare(a.0, b.0) })
}

pub fn every_talent_point_row_belongs_to_one_tradeskill_test() -> Nil {
  use <- owned_test.run(60_000)
  use <- unitest.tags(["real_tables"])
  use <- unitest.guard(client_tables.present())
  let tables = client_tables.shared()
  let rows =
    list.filter(tradeskill_achievement_reward.all(tables), fn(row) {
      row.talent_points > 0
    })
  assert list.length(rows) == 146 as "the rows that give a talent point"
  list.each(rows, fn(row) {
    let assert [#(_, points)] = all_points(rows: [row], tables:)
      as { "row " <> int.to_string(row.id) <> " belongs to one tradeskill" }
    assert points == row.talent_points
      as { "row " <> int.to_string(row.id) <> " gives its points" }
  })
  // Weaponsmith 1, Cooking 2, Armorer 12, Tailor 14, Technologist 16, Architect 17 and
  // Outfitter 21.
  assert all_points(rows:, tables:)
    == [
      #(1, 30),
      #(2, 40),
      #(12, 30),
      #(14, 30),
      #(16, 41),
      #(17, 5),
      #(21, 30),
    ]
    as "206 points in all"
}
