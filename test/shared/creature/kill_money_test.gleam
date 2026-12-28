//// The money a killed creature drops (`genesis_prime/shared/creature/kill_money`). No client
//// table holds an amount of money for a kill, so the rule is a designed one, taken from
//// bezgelor as this project's guess: a player's share is 1.25 x the creature's level squared x
//// the rank weight, divided by the members of the party paid, and one roll gives it 25% each
//// way, at least 1 copper.
////
//// - The rank weight is the client's `Creature2Difficulty`
////   `clusterContributionValueDifficulty`: 0.8 in row 4 and 9.0 in row 12
////   (`gleam run -m tools/table_rows -- Creature2Difficulty`).
//// - A drop of amount 0 cannot be taken, so the least is 1 (`0x1403a6440`).
//// - Creature2 4148 has difficulty 4, 17160 difficulty 12 and 4064 difficulty 0.

import genesis_prime/data/table/id.{Creature2Id, Faction2Id}
import genesis_prime/shared/combat/kill_credit.{type Credit, Credit}
import genesis_prime/shared/creature/kill_money
import gleam/float
import gleam/int
import gleam/list
import gleam/option.{None, Some}
import qcheck
import support/character_tables
import support/kill_credit_support
import support/place_support
import tools/owned_test

const factor = 1.25

const spread = 0.25

const ordinary = 4148

const boss = 17_160

const unranked = 4064

fn kill(creature creature: Int, level level: Int) -> Credit {
  Credit(
    unit_id: 7,
    creature_id: Creature2Id(creature),
    faction_id: Faction2Id(0),
    level:,
    place: place_support.live_character_place(),
    corpse_for_ms: 60_000,
    share: kill_credit_support.paid_in_full(),
    checklist_index: 0,
  )
}

pub fn kill_money_follows_level_rank_and_party_test() -> Nil {
  use <- owned_test.run(60_000)
  let tables = character_tables.shared()
  // Each share in copper, worked by hand: 1.25 x level^2 x weight / sharers.
  let rows = [
    #(ordinary, 3, 1, 9.0, "1.25 x 9 x 0.8"),
    #(ordinary, 10, 1, 100.0, "1 silver"),
    #(ordinary, 50, 1, 2500.0, "25 silver"),
    #(boss, 20, 1, 4500.0, "a dungeon boss: 45 silver, 1.25 x 400 x 9"),
    #(ordinary, 50, 2, 1250.0, "two sharers halve it"),
    #(ordinary, 50, 5, 500.0, "five sharers take a fifth each"),
  ]
  list.each(rows, fn(row) {
    let #(creature, level, sharers, expected, why) = row
    let assert Some(share) =
      kill_money.share(
        credit: kill(creature:, level:),
        sharers:,
        tables:,
        factor:,
      )
      as why
    assert float.loosely_equals(share, expected, tolerating: 0.001) as why
  })
  assert kill_money.share(
      credit: kill(creature: unranked, level: 50),
      sharers: 1,
      tables:,
      factor:,
    )
    == None
    as "a creature of difficulty 0 has no weight: no money"
}

pub fn kill_money_roll_stays_in_its_spread_and_is_never_0_test() -> Nil {
  use <- owned_test.run(60_000)
  let amount = fn(share, word) {
    kill_money.amount(share:, spread:, entropy: <<word:size(32)>>)
  }
  // The lowest word gives the share less the spread and the highest the share and the spread.
  assert amount(1000.0, 0) == 750
  assert amount(1000.0, 4_294_967_295) == 1250
  assert amount(0.2, 0) == 1 as "a share under 1 copper gives 1"
  assert amount(0.2, 4_294_967_295) == 1 as "a share under 1 copper gives 1"
  qcheck.given(
    qcheck.tuple2(
      qcheck.bounded_int(from: 0, to: 10_000_000),
      qcheck.bounded_int(from: 0, to: 4_294_967_295),
    ),
    fn(drawn) {
      let share = int.to_float(drawn.0) /. 100.0
      let rolled = amount(share, drawn.1)
      assert rolled >= 1 as "a loot of amount 0 cannot be taken"
      assert rolled >= int.max(1, float.round(share *. 0.75))
      assert rolled <= int.max(1, float.round(share *. 1.25))
      Nil
    },
  )
}
