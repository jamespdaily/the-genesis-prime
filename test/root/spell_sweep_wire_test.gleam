//// The spell sweep on a whole server: a level 50 character of each class the sweep seats
//// stands at the marker ring of a server on real tables and a driven clock, and the sweep
//// presses each ability of its bag once. The rows are the server's answers, read from the
//// frames it wrote; what each should be comes from the client's raw rows
//// (`bots/spell_sweep/expect`), never from the spell plan. A run is made once for a faction
//// and shared by the tests below (`spell_sweep_support.run_of`).

import bots/spell_sweep
import bots/spell_sweep/answer.{Cast, Confirmed, NoAnswer, NotPressable, Refused}
import bots/spell_sweep/expect.{type Expected}
import bots/spell_sweep/gate
import genesis_prime/data/message/cast_result
import genesis_prime/data/table/id.{Spell4BaseId}
import genesis_prime/data/table/spell4
import genesis_prime/shared/spell/spell_plan
import genesis_prime/shared/spell/target_mechanic
import gleam/int
import gleam/list
import gleam/option.{Some}
import support/client_tables
import support/spell_sweep_support.{type ClassRun}
import tools/owned_test
import unitest

/// The sweep's first faction: the Dominion.
const dominion = 166

/// The rows of every class of a run.
fn rows_of(runs runs: List(ClassRun)) -> List(spell_sweep.Row) {
  list.flat_map(runs, fn(run) { run.sweep.rows })
}

fn name_of(row row: spell_sweep.Row) -> String {
  "class "
  <> int.to_string(row.expected.class_id)
  <> " Spell4 "
  <> int.to_string(row.expected.spell4_id)
  <> " "
  <> row.expected.name
  <> ": "
  <> answer.describe(answer: row.answer)
}

fn planned(row row: spell_sweep.Row) -> Bool {
  let plans = spell_plan.plans_with_later(tables: client_tables.shared())
  case
    spell_plan.in_plans(plans:, base: Spell4BaseId(row.expected.spell4_base_id))
  {
    Ok(_) -> True
    Error(Nil) -> False
  }
}

/// One character of each class the sweep seats (1, 2, 3, 4, 5 and 7) at level 50 reads a bag
/// of 29 slots: the class's 28 abilities and the Recall item.
pub fn sweep_seats_six_classes_with_full_bag_test() -> Nil {
  use <- owned_test.run(900_000)
  use <- unitest.tag("real_tables")
  use <- unitest.guard(client_tables.present())
  let runs = spell_sweep_support.run_of(faction_id: dominion)
  assert list.map(runs, fn(run) { run.class_id }) == gate.classes
    as "a character of each of the six classes was seated"
  list.each(runs, fn(run) {
    assert run.slots == 29
      as {
        "class "
        <> int.to_string(run.class_id)
        <> " reads a bag of 29 slots: 28 abilities and Recall"
      }
  })
}

/// The sweep prints a row for each of the 168 abilities (28 for each of the 6 classes): the 155
/// the plans hold, and the 13 they leave out, which are refused as an unknown spell (11) or
/// listed as not pressable (2, the Ground abilities).
pub fn sweep_prints_a_row_for_every_ability_test() -> Nil {
  use <- owned_test.run(900_000)
  use <- unitest.tag("real_tables")
  use <- unitest.guard(client_tables.present())
  let rows = rows_of(runs: spell_sweep_support.run_of(faction_id: dominion))
  assert list.length(rows) == 168
    as "168 rows: one for each of the 28 abilities of the 6 classes"
  assert list.length(list.filter(rows, planned)) == 155
    as "155 of the 168 abilities are planned"
  let left_out = list.filter(rows, fn(row) { !planned(row) })
  assert list.length(left_out) == 13 as "13 abilities are left out of the plans"
  assert list.length(
      list.filter(left_out, fn(row) { row.answer == Refused(result: 4) }),
    )
    == 11
    as "11 of them are refused SpellUnknown (4)"
  assert list.length(
      list.filter(left_out, fn(row) { row.answer == NotPressable }),
    )
    == 2
    as "2 of them are Ground abilities, listed as not pressable"
}

/// Each planned ability cast at the caster or at nothing gets an answer inside the window
/// after the bot waits out the cooldowns and the resource: a cast, a confirmed go or a go
/// that struck no one, never no answer and never a refusal.
pub fn sweep_caster_spells_answer_inside_window_test() -> Nil {
  use <- owned_test.run(900_000)
  use <- unitest.tag("real_tables")
  use <- unitest.guard(client_tables.present())
  let rows =
    list.filter(
      rows_of(runs: spell_sweep_support.run_of(faction_id: dominion)),
      fn(row) { planned(row) && row.expected.kind == target_mechanic.Caster },
    )
  assert rows != [] as "the planned abilities include caster-kind ones"
  list.each(rows, fn(row) {
    assert answered(row.answer) || explained(row:, answer: row.answer)
      as {
        name_of(row:) <> " is answered: " <> answer.describe(answer: row.answer)
      }
  })
}

/// Whether the first press of the ability was refused as its raw rows explain: such an ability
/// held no cooldown to meet, so it has no second press.
fn explained_refusal(row row: spell_sweep.Row) -> Bool {
  explained(row:, answer: row.answer)
}

/// A refusal the ability's raw rows explain: a condition on the caster, a cast method the
/// server does not build, or a cost in a resource the fresh character does not hold.
fn explained(row row: spell_sweep.Row, answer answer: answer.Answer) -> Bool {
  case answer {
    Refused(result:) ->
      list.contains(expect.explained_refusals(row: row.expected), result)
    _ -> False
  }
}

fn answered(answer: answer.Answer) -> Bool {
  case answer {
    Cast(..) | Confirmed(..) | answer.NoTargetInReach -> True
    Refused(..) | NoAnswer | NotPressable -> False
  }
}

/// The four Targeted abilities (three of class 3, one of class 7) pressed at the creature get
/// a cast start or a go, and pressed with no target they are refused NoTarget (91).
pub fn sweep_targeted_spells_answer_at_creature_test() -> Nil {
  use <- owned_test.run(900_000)
  use <- unitest.tag("real_tables")
  use <- unitest.guard(client_tables.present())
  let rows =
    list.filter(
      rows_of(runs: spell_sweep_support.run_of(faction_id: dominion)),
      fn(row) { planned(row) && row.expected.kind == target_mechanic.Targeted },
    )
  assert list.map(rows, fn(row) {
      #(row.expected.class_id, row.expected.spell4_base_id)
    })
    |> list.sort(by: fn(a, b) { int.compare(a.1, b.1) })
    == [#(7, 16_454), #(3, 19_030), #(3, 19_031), #(3, 19_033)]
    as "the four Targeted abilities of the Esper and the Spellslinger"
  list.each(rows, fn(row) {
    assert answered(row.answer) || explained(row:, answer: row.answer)
      as { name_of(row:) <> " at the creature" }
    assert row.without_target == Some(Refused(result: 91))
      as { name_of(row:) <> " with no target is refused NoTarget (91)" }
  })
}

/// For the 24 planned spells with a cast time, the cast's start to its last go is within the
/// table's cast time and the sweep's read step. (The finish is not the mark: an effect that
/// lasts after the last go holds the cast open, as Bio Shell's does for 1000 ms.)
pub fn sweep_cast_time_within_table_wait_test() -> Nil {
  use <- owned_test.run(900_000)
  use <- unitest.tag("real_tables")
  use <- unitest.guard(client_tables.present())
  let rows =
    list.filter(
      rows_of(runs: spell_sweep_support.run_of(faction_id: dominion)),
      fn(row) { planned(row) && row.expected.cast_time_ms > 0 },
    )
  assert list.length(rows) == 24 as "24 planned spells have a cast time"
  list.each(rows, fn(row) {
    let assert Some(span) = row.cast_span_ms
      as { name_of(row:) <> " started and finished a cast" }
    let cast_time = row.expected.cast_time_ms
    assert span > cast_time - spell_sweep.step_ms
      && span < cast_time + 2 * spell_sweep.step_ms
      as {
        name_of(row:)
        <> ": the cast ran "
        <> int.to_string(span)
        <> " ms, the table says "
        <> int.to_string(cast_time)
        <> " ms"
      }
  })
}

/// A second press inside the cooldown of an ability whose table gives one is refused with the
/// kind the table gives: group, then own, then global.
pub fn sweep_second_press_refused_with_table_cooldown_test() -> Nil {
  use <- owned_test.run(900_000)
  use <- unitest.tag("real_tables")
  use <- unitest.guard(client_tables.present())
  let rows =
    list.filter(
      rows_of(runs: spell_sweep_support.run_of(faction_id: dominion)),
      fn(row) {
        planned(row)
        && row.expected.kind != target_mechanic.Targeted
        && option.is_some(row.expected.second_press)
        && !explained_refusal(row:)
      },
    )
  assert rows != [] as "some ability holds a cooldown over the queue window"
  list.each(rows, fn(row) {
    let assert Some(kind) = row.expected.second_press
    assert row.second_press == Some(Refused(result: cast_result.to_value(kind)))
      as {
        name_of(row:) <> ": a second press is refused with the table's kind"
      }
  })
}

/// The Dominion and the Exile give the same table of abilities: each class lists the same
/// spells, and the rows no target decides (an ability the plans lack, refused as an unknown
/// spell, and a Ground ability, not pressable) are the same. The words of the other rows differ
/// with whom the ring's creature is hostile to: Creature2 73492 is hostile to the Exile only, so
/// a Dominion press finds no one in reach.
pub fn sweep_factions_166_and_167_equal_test() -> Nil {
  use <- owned_test.run(900_000)
  use <- unitest.tag("real_tables")
  use <- unitest.guard(client_tables.present())
  let table = fn(faction_id) {
    spell_sweep_support.gate_run(runs: spell_sweep_support.run_of(faction_id:)).lines
    |> list.map(fn(line) {
      let fixed = case line.result {
        "refused 4" | "not pressable" -> line.result
        _ -> "answered by the target"
      }
      #(line.class_id, line.spell4_id, fixed)
    })
  }
  let dominion_table = table(166)
  assert list.length(dominion_table) == 168
    as "168 abilities are listed for the Dominion"
  assert dominion_table == table(167)
    as "168 abilities give the same rows, and the same unknown and not pressable ones, for both factions"
}

/// A Ground ability is listed "not pressable, client sends 0x009B": the schema has no 0x9B,
/// so the sweep sends no 0x9A for it.
pub fn sweep_never_presses_ground_spell_test() -> Nil {
  use <- owned_test.run(900_000)
  use <- unitest.tag("real_tables")
  use <- unitest.guard(client_tables.present())
  let runs = spell_sweep_support.run_of(faction_id: dominion)
  let ground =
    list.filter(rows_of(runs:), fn(row) {
      row.expected.kind == target_mechanic.Ground
    })
  assert list.length(ground) == 2
    as "two abilities are Ground: Spell4Base 23236 and 23481"
  list.each(ground, fn(row) {
    assert row.answer == NotPressable
      as { name_of(row:) <> " is not pressable" }
    assert answer.describe(answer: row.answer)
      == "not pressable, client sends 0x009B"
    list.each(runs, fn(run) {
      assert !list.contains(run.sweep.pressed, row.expected.spell4_id)
        as { name_of(row:) <> ": no 0x009A went out for it" }
    })
  })
}

/// The wait between presses is a function of the class's raw rows alone: the longest cast time
/// and cooldown of the Spell4 rows and the margin. A plan's figure reaches no wait, so a plan
/// that disagreed with the rows would show as a difference, never as a changed wait; and a row
/// doctored to a longer cooldown lengthens the wait by as much.
pub fn sweep_waits_come_from_raw_tables_test() -> Nil {
  use <- owned_test.run(900_000)
  use <- unitest.tag("real_tables")
  use <- unitest.guard(client_tables.present())
  let tables = client_tables.shared()
  list.each(gate.classes, fn(class_id) {
    let abilities: List(Expected) =
      spell_sweep_support.expectations(class_id:, faction_id: dominion)
    let longest =
      list.fold(abilities, 0, fn(longest, row) {
        let assert [raw] =
          list.filter(spell4.all(tables), fn(found) {
            found.id == row.spell4_id
          })
        int.max(
          longest,
          raw.cast_time
            + raw.channel_max_time
            + raw.threshold_time
            + raw.spell_cool_down,
        )
      })
    assert spell_sweep.wait_ms(abilities:)
      == longest + spell_sweep.wait_margin_ms
      as {
        "class "
        <> int.to_string(class_id)
        <> ": the wait is the raw rows' longest cast time and cooldown and the margin"
      }
    let doctored =
      list.map(abilities, fn(row) {
        expect.Expected(..row, cooldown_ms: row.cooldown_ms + 100_000)
      })
    assert spell_sweep.wait_ms(abilities: doctored)
      > spell_sweep.wait_ms(abilities:)
      as "the wait follows the expectation alone"
  })
}
