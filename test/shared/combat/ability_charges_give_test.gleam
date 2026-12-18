//// A ModifyAbilityCharges give on the charges a player holds
//// (`genesis_prime/shared/combat/ability_charges` `give`). Expected values come from these
//// places:
//// - `0x1405a6c90` SetAbilityCharges (message 0x914): the client keeps the number the server
////   last sent, caps it at the most, cancels the running recharge step when the number rose
////   and starts a full new step while it is below the most.
//// - `Spell4Effects.effectType.90`: dataBits00 is the Spell4Base and dataBits01 the number of
////   charges; dataBits02 0 gives them once and the server tells the number held with 0x914.
//// - Spell4 rows, read by `ability_charges.of_row`: Assassinate (base 23274) holds 2 charges
////   (recharge 10 000 ms, 1 back) at tiers 1 to 4 and 3 at tiers 5 to 9 (rows 38905 and
////   49054); Concentrated Blade (base 28756) holds 3 charges (recharge 12 000 ms, 3 back) at
////   tier 9 (row 52028).
//// - The server's choice (marked guess, the client's own 0x914 sender is the server): a give
////   at the most changes nothing and tells nothing.

import genesis_prime/data/table/id.{type Spell4BaseId, Spell4BaseId, Spell4Id}
import genesis_prime/data/table/spell4
import genesis_prime/shared/combat/ability_charges.{
  type Book, type Charges, CancelStep, StartStep, Tell,
}
import gleam/list
import gleam/option.{Some}
import support/fixture_tables
import tools/owned_test

const assassinate = Spell4BaseId(23_274)

const concentrated_blade = Spell4BaseId(28_756)

/// The charge data of a Spell4 row of the committed rows: Assassinate's 38905 (tier 1) and
/// 49054 (tier 5), Concentrated Blade's 52028 (tier 9).
fn charges_of(row row: Int) -> Charges {
  let assert Ok(spell) =
    spell4.get(tables: fixture_tables.shared(), id: Spell4Id(row))
    as "the committed rows hold the Spell4 row"
  let assert Some(charges) = ability_charges.of_row(row: spell)
    as "the row holds charge data"
  charges
}

/// A book that has spent every charge of the base under these charges.
fn spent_all(base base: Spell4BaseId, charges charges: Charges) -> Book {
  list.fold(list.repeat(Nil, charges.most), ability_charges.new(), fn(book, _) {
    ability_charges.spend(book:, base:, charges:).0
  })
}

pub fn a_give_adds_the_count_up_to_the_most_test() -> Nil {
  use <- owned_test.run(60_000)
  let tier_1 = charges_of(row: 38_905)
  let tier_5 = charges_of(row: 49_054)
  let blade = charges_of(row: 52_028)
  assert tier_1.most == 2 && tier_5.most == 3 && blade.most == 3
    as "the rows hold the counts the test's cases rest on"
  let #(book, effects) =
    ability_charges.give(
      book: spent_all(base: assassinate, charges: tier_1),
      base: assassinate,
      charges: tier_1,
      count: 1,
    )
  assert ability_charges.held(book:, base: assassinate, charges: tier_1) == 1
    as "a give of 1 at none held holds 1"
  assert list.contains(effects, Tell(base: assassinate, held: 1))
    as "and tells the number held"
  let #(book, effects) =
    ability_charges.give(book:, base: assassinate, charges: tier_1, count: 3)
  assert ability_charges.held(book:, base: assassinate, charges: tier_1) == 2
    as "a give of 3 holds the most of 2, not 4"
  assert list.contains(effects, Tell(base: assassinate, held: 2))
    as "the number told is the capped one"
  let #(book, effects) =
    ability_charges.give(
      book: spent_all(base: assassinate, charges: tier_5),
      base: assassinate,
      charges: tier_5,
      count: 3,
    )
  assert ability_charges.held(book:, base: assassinate, charges: tier_5) == 3
    as "Assassinate at tier 5 takes 3 up to its most of 3"
  assert list.contains(effects, Tell(base: assassinate, held: 3))
  let #(book, effects) =
    ability_charges.give(
      book: spent_all(base: concentrated_blade, charges: blade),
      base: concentrated_blade,
      charges: blade,
      count: 1,
    )
  assert ability_charges.held(book:, base: concentrated_blade, charges: blade)
    == 1
    as "Concentrated Blade at tier 9 gains the 1 its row gives"
  assert list.contains(effects, Tell(base: concentrated_blade, held: 1))
}

pub fn a_give_that_raises_the_count_cancels_and_restarts_the_step_test() -> Nil {
  use <- owned_test.run(60_000)
  let tier_5 = charges_of(row: 49_054)
  let #(book, spent) =
    ability_charges.spend(
      book: ability_charges.new(),
      base: assassinate,
      charges: tier_5,
    )
  assert list.contains(spent, StartStep(base: assassinate, after_ms: 10_000))
    as "the spend starts a step"
  let #(book, effects) =
    ability_charges.give(book:, base: assassinate, charges: tier_5, count: 1)
  assert effects
    == [
      CancelStep(base: assassinate),
      Tell(base: assassinate, held: 3),
    ]
    as "a rise to the most cancels the running step and starts none (0x1405a6c90)"
  let #(book, _) =
    ability_charges.spend(book:, base: assassinate, charges: tier_5)
  let #(book, _) =
    ability_charges.spend(book:, base: assassinate, charges: tier_5)
  let #(book, _) =
    ability_charges.spend(book:, base: assassinate, charges: tier_5)
  let #(_, effects) =
    ability_charges.give(book:, base: assassinate, charges: tier_5, count: 1)
  assert effects
    == [
      CancelStep(base: assassinate),
      Tell(base: assassinate, held: 1),
      StartStep(base: assassinate, after_ms: 10_000),
    ]
    as "a rise that stays below the most cancels the step and starts a full new one of the row's time"
}

pub fn a_give_at_the_most_changes_and_tells_nothing_test() -> Nil {
  use <- owned_test.run(60_000)
  let tier_1 = charges_of(row: 38_905)
  let fresh = ability_charges.new()
  assert ability_charges.give(
      book: fresh,
      base: assassinate,
      charges: tier_1,
      count: 1,
    )
    == #(fresh, [])
    as "a player who holds the most is given nothing, and told nothing (a guess)"
  let #(spent, _) =
    ability_charges.spend(book: fresh, base: assassinate, charges: tier_1)
  let #(_, effects) =
    ability_charges.give(
      book: spent,
      base: assassinate,
      charges: tier_1,
      count: 1,
    )
  assert effects != []
    as "the same give below the most does change the count and tells it"
  assert ability_charges.give(
      book: spent,
      base: assassinate,
      charges: tier_1,
      count: 0,
    )
    == #(spent, [])
    as "a give of 0 raises nothing"
}
