//// The charges a player holds of its abilities (`genesis_prime/shared/combat/ability_charges`).
//// Expected values come from these places:
//// - `0x14039a040` CastAbilityBagSpell: an ability that uses charges and holds none is
////   refused before any other check, and the client spends no charge itself.
//// - `0x1405a6c90` SetAbilityCharges (message 0x914) and `0x1405a7090` RearmAbilityRecharge:
////   the client keeps the number the server last sent, caps it at the most, runs its
////   recharge sweep while the number is below the most, restarts a step when the number
////   rose and starts one on a fall only when none runs.
//// - `0x1403ba550` AddAbilityBookEntry: a book entry added is filled to the most, and
////   the server sends no 0x914 for it, so a player holds its most at login.
//// - `0x1405693b0` RegisterSpellCharges: an ability has charge data when any of Spell4's
////   abilityChargeCount, abilityRechargeTime and abilityRechargeCount is not 0.
//// - Spell4 row 74774 (`table_rows -- Spell4 74774`): 10 charges, recharge time 0 and
////   recharge count 0.
//// - The server's choices (decided with the step, marked guesses): a cast spends one
////   charge, a step is the row's `abilityRechargeTime` and gives `abilityRechargeCount`
////   charges up to the most, a cast does not restart a running step, a row with a
////   recharge count of 0 never recharges, and held charges are not saved.

import genesis_prime/data/table/id.{Spell4BaseId}
import genesis_prime/shared/combat/ability_charges.{
  type Book, type Charges, CancelStep, Charges, StartStep, Tell,
}
import gleam/int
import gleam/list
import gleam/option.{None, Some}
import tools/owned_test

const base = Spell4BaseId(100)

/// The measure's commonest row: 2 charges, a step of 10 000 ms giving 1 back.
fn two_of_one() -> Charges {
  Charges(most: 2, recharge_ms: 10_000, recharge_count: 1)
}

fn three_of_one() -> Charges {
  Charges(most: 3, recharge_ms: 8000, recharge_count: 1)
}

fn spent(book book: Book, times times: Int, charges charges: Charges) -> Book {
  list.fold(list.repeat(Nil, times), book, fn(book, _) {
    ability_charges.spend(book:, base:, charges:).0
  })
}

pub fn an_ability_with_no_charges_never_refuses_a_press_test() -> Nil {
  use <- owned_test.run(5000)
  let none_held =
    spent(book: ability_charges.new(), times: 5, charges: two_of_one())
  assert ability_charges.pressable(
    book: ability_charges.new(),
    base:,
    charges: None,
  )
    as "a row with no charge columns is never refused"
  assert ability_charges.pressable(book: none_held, base:, charges: None)
    as "what is held under another row's data does not refuse an ability with none"
  assert ability_charges.pressable(
    book: ability_charges.new(),
    base:,
    charges: Some(Charges(most: 0, recharge_ms: 12_000, recharge_count: 1)),
  )
    as "a row with a recharge time and no count loads with most 0, which uses no charges (`AbilityUsesCharges` 0x1405a7020)"
}

pub fn a_charged_ability_holds_its_most_at_login_test() -> Nil {
  use <- owned_test.run(5000)
  assert ability_charges.held(
      book: ability_charges.new(),
      base:,
      charges: two_of_one(),
    )
    == 2
    as "the client fills the book entry to the most and the server sends no 0x914 for it"
  assert ability_charges.held(
      book: ability_charges.new(),
      base:,
      charges: Charges(most: 6, recharge_ms: 1850, recharge_count: 1),
    )
    == 6
  assert ability_charges.pressable(
    book: ability_charges.new(),
    base:,
    charges: Some(two_of_one()),
  )
}

pub fn a_press_with_charges_held_spends_one_test() -> Nil {
  use <- owned_test.run(5000)
  let #(book, effects) =
    ability_charges.spend(
      book: ability_charges.new(),
      base:,
      charges: two_of_one(),
    )
  assert ability_charges.held(book:, base:, charges: two_of_one()) == 1
    as "one charge is spent"
  assert list.contains(effects, Tell(base:, held: 1))
    as "the client is told the number held, since it spends nothing itself (opcode.0x914)"
  let book = spent(book:, times: 1, charges: two_of_one())
  assert ability_charges.held(book:, base:, charges: two_of_one()) == 0
}

pub fn a_press_at_no_charges_is_refused_with_0xb6_and_spends_nothing_test() -> Nil {
  use <- owned_test.run(5000)
  let none = spent(book: ability_charges.new(), times: 2, charges: two_of_one())
  assert !ability_charges.pressable(
    book: none,
    base:,
    charges: Some(two_of_one()),
  )
    as "held 0 of an ability that uses charges is refused (the shell answers 0xB6, 182)"
  let #(book, effects) =
    ability_charges.spend(book: none, base:, charges: two_of_one())
  assert book == none as "a spend at none changes nothing"
  assert effects == [] as "and tells the client nothing"
  assert ability_charges.held(book:, base:, charges: two_of_one()) == 0
}

pub fn held_never_exceeds_the_most_test() -> Nil {
  use <- owned_test.run(5000)
  // The (most, recharge count) pairs of the client's rows, with the rows' step times.
  list.each(
    [
      Charges(most: 2, recharge_ms: 10_000, recharge_count: 1),
      Charges(most: 2, recharge_ms: 12_000, recharge_count: 2),
      Charges(most: 3, recharge_ms: 10_000, recharge_count: 1),
      Charges(most: 3, recharge_ms: 10_000, recharge_count: 2),
      Charges(most: 3, recharge_ms: 10_000, recharge_count: 3),
      Charges(most: 6, recharge_ms: 1850, recharge_count: 1),
    ],
    fn(charges) {
      let spent_all =
        spent(book: ability_charges.new(), times: charges.most, charges:)
      let #(book, highest) =
        list.fold(
          list.repeat(Nil, charges.most + 3),
          #(spent_all, 0),
          fn(state, _) {
            let #(book, highest) = state
            let #(book, effects) =
              ability_charges.step_ended(book:, base:, charges:)
            let told =
              list.filter_map(effects, fn(effect) {
                case effect {
                  Tell(held:, ..) -> Ok(held)
                  StartStep(..) | CancelStep(..) -> Error(Nil)
                }
              })
            #(book, list.fold(told, highest, int.max))
          },
        )
      assert highest <= charges.most
        as "the number told never passes the most, whatever the step gives"
      assert ability_charges.held(book:, base:, charges:) == charges.most
        as "enough steps bring it back to the most"
    },
  )
}

pub fn a_recharge_runs_while_held_is_below_the_most_and_ends_at_the_most_test() -> Nil {
  use <- owned_test.run(5000)
  let charges = three_of_one()
  let #(book, effects) =
    ability_charges.spend(book: ability_charges.new(), base:, charges:)
  assert effects == [Tell(base:, held: 2), StartStep(base:, after_ms: 8000)]
    as "a spend below the most starts a step of the row's time"
  let #(book, effects) = ability_charges.step_ended(book:, base:, charges:)
  assert effects == [Tell(base:, held: 3)]
    as "the step that reaches the most ends the recharge: no step starts"
  let #(_, effects) = ability_charges.step_ended(book:, base:, charges:)
  assert effects == [] as "a step ending at the most changes nothing"
  let two_down = spent(book: ability_charges.new(), times: 2, charges:)
  let #(_, effects) =
    ability_charges.step_ended(book: two_down, base:, charges:)
  assert effects == [Tell(base:, held: 2), StartStep(base:, after_ms: 8000)]
    as "a step that leaves the number below the most starts the next (0x1405a7090)"
}

pub fn a_recharge_step_adds_the_rows_recharge_count_and_sends_the_total_test() -> Nil {
  use <- owned_test.run(5000)
  let charges = Charges(most: 3, recharge_ms: 10_000, recharge_count: 2)
  let book = spent(book: ability_charges.new(), times: 3, charges:)
  let #(book, effects) = ability_charges.step_ended(book:, base:, charges:)
  assert effects == [Tell(base:, held: 2), StartStep(base:, after_ms: 10_000)]
    as "0 and a step of 2 gives 2, told as the total, not as the 2 gained (opcode.0x914)"
  let #(book, effects) = ability_charges.step_ended(book:, base:, charges:)
  assert effects == [Tell(base:, held: 3)]
    as "2 and a step of 2 is capped at the most, 3"
  assert ability_charges.held(book:, base:, charges:) == 3
}

pub fn a_spend_during_a_recharge_does_not_restart_it_test() -> Nil {
  use <- owned_test.run(5000)
  let charges = three_of_one()
  let #(book, first) =
    ability_charges.spend(book: ability_charges.new(), base:, charges:)
  assert first == [Tell(base:, held: 2), StartStep(base:, after_ms: 8000)]
  let #(book, second) = ability_charges.spend(book:, base:, charges:)
  assert second == [Tell(base:, held: 1)]
    as "a second spend tells the number and starts no step: the client's step runs on (a fall starts one only when none runs, 0x1405a6c90)"
  let #(_, ended) = ability_charges.step_ended(book:, base:, charges:)
  assert ended == [Tell(base:, held: 2), StartStep(base:, after_ms: 8000)]
}

/// Spell4 row 74774: 10 charges, recharge time 0 and recharge count 0.
pub fn a_recharge_count_of_zero_never_recharges_test() -> Nil {
  use <- owned_test.run(5000)
  let charges = Charges(most: 10, recharge_ms: 0, recharge_count: 0)
  let #(book, effects) =
    ability_charges.spend(book: ability_charges.new(), base:, charges:)
  assert effects == [Tell(base:, held: 9)]
    as "the spend is told and no step starts: a recharge count of 0 gives nothing back"
  let #(book, effects) = ability_charges.step_ended(book:, base:, charges:)
  assert effects == [] as "a step that ends (it cannot start) gives nothing"
  assert ability_charges.held(book:, base:, charges:) == 9
  let spent_all = spent(book: ability_charges.new(), times: 10, charges:)
  assert !ability_charges.pressable(
    book: spent_all,
    base:,
    charges: Some(charges),
  )
    as "the ten charges, once spent, stay spent"
}

/// A map change carries the numbers held and runs the recharge again: the next stay's
/// timers start empty, so the book that is left has no step running and `resume` starts
/// one for each ability below its most.
pub fn a_settled_book_keeps_the_numbers_and_resume_starts_the_step_again_test() -> Nil {
  use <- owned_test.run(5000)
  let charges = two_of_one()
  let #(running, _) =
    ability_charges.spend(book: ability_charges.new(), base:, charges:)
  let #(running, _) = ability_charges.spend(book: running, base:, charges:)
  assert ability_charges.held(book: running, base:, charges:) == 0
  let carried = ability_charges.settled(book: running)
  assert ability_charges.held(book: carried, base:, charges:) == 0
    as "the number held crosses the map change"
  let #(carried, effects) =
    ability_charges.resume(book: carried, base:, charges:)
  assert effects == [Tell(base:, held: 0), StartStep(base:, after_ms: 10_000)]
    as "the client is told none and a step of the row's time starts, since none runs in the new stay"
  let #(_, ended) = ability_charges.step_ended(book: carried, base:, charges:)
  assert ended == [Tell(base:, held: 1), StartStep(base:, after_ms: 10_000)]
    as "the step the resume started gives one back and the next starts"
}

/// A base the book does not hold yet is at its most (`AddAbilityBookEntry` 0x1403ba550), and
/// the client is told so: its own count at an entry or after a tier change can differ.
pub fn a_resume_of_an_ability_at_its_most_tells_the_most_and_starts_no_step_test() -> Nil {
  use <- owned_test.run(5000)
  let charges = three_of_one()
  let #(book, effects) =
    ability_charges.resume(book: ability_charges.new(), base:, charges:)
  assert effects == [Tell(base:, held: 3)]
  assert ability_charges.held(book:, base:, charges:) == 3
}

pub fn a_resume_while_a_step_runs_tells_the_number_and_starts_no_second_step_test() -> Nil {
  use <- owned_test.run(5000)
  let charges = two_of_one()
  let #(book, _) =
    ability_charges.spend(book: ability_charges.new(), base:, charges:)
  let #(book, effects) = ability_charges.resume(book:, base:, charges:)
  assert effects == [Tell(base:, held: 1)]
    as "the step the spend started runs on: one more would give charges twice"
  let #(_, ended) = ability_charges.step_ended(book:, base:, charges:)
  assert ended == [Tell(base:, held: 2)] as "and it ends once, at the most"
}

/// A tier change that lowers the most: the number told and kept is the capped one, so a
/// later tier with a higher most does not give back charges the client never held.
pub fn a_resume_under_a_lower_most_tells_and_keeps_the_capped_number_test() -> Nil {
  use <- owned_test.run(5000)
  let #(book, _) =
    ability_charges.resume(
      book: ability_charges.new(),
      base:,
      charges: three_of_one(),
    )
  let #(book, effects) =
    ability_charges.resume(book:, base:, charges: two_of_one())
  assert effects == [Tell(base:, held: 2)]
  let #(book, effects) =
    ability_charges.resume(book:, base:, charges: three_of_one())
  assert effects == [Tell(base:, held: 2), StartStep(base:, after_ms: 8000)]
    as "the capped number is what is held, so the higher tier starts below its most with a step"
  assert ability_charges.held(book:, base:, charges: three_of_one()) == 2
}

pub fn a_resume_of_a_row_that_cannot_recharge_starts_no_step_test() -> Nil {
  use <- owned_test.run(5000)
  let charges = Charges(most: 10, recharge_ms: 0, recharge_count: 0)
  let #(book, _) =
    ability_charges.spend(book: ability_charges.new(), base:, charges:)
  let #(_, effects) = ability_charges.resume(book:, base:, charges:)
  assert effects == [Tell(base:, held: 9)]
}

/// The row of the tier the step ends at has no charge data: no step runs on, and a later
/// resume starts one again.
pub fn a_dropped_step_runs_no_more_and_a_later_resume_starts_one_test() -> Nil {
  use <- owned_test.run(5000)
  let charges = two_of_one()
  let #(book, _) =
    ability_charges.spend(book: ability_charges.new(), base:, charges:)
  let book = ability_charges.step_dropped(book:, base:)
  let #(_, ended) = ability_charges.step_ended(book:, base:, charges:)
  assert ended == [] as "no step runs, so none ends"
  let #(_, effects) = ability_charges.resume(book:, base:, charges:)
  assert effects == [Tell(base:, held: 1), StartStep(base:, after_ms: 10_000)]
}
