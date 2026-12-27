//// The spell sweep on a whole server: a level 50 character of each class the sweep seats
//// stands at the marker ring of a server on real tables and a driven clock, and the sweep
//// presses each ability of its bag once. The rows are the server's answers, read from the
//// frames it wrote; what each should be comes from the client's raw rows
//// (`bots/spell_sweep/expect`), never from the spell plan. A run is made once for a faction
//// and shared by the tests below (`spell_sweep_support.run_of`).

import bots/spell_sweep
import bots/spell_sweep/answer.{Cast, Confirmed, NoAnswer, Refused}
import bots/spell_sweep/expect.{type Expected}
import bots/spell_sweep/gate
import genesis_prime/data/message/cast_result
import genesis_prime/data/table/id.{Spell4BaseId, Spell4Id}
import genesis_prime/data/table/spell4
import genesis_prime/shared/spell/spell_plan
import genesis_prime/shared/spell/target_mechanic
import gleam/int
import gleam/list
import gleam/option.{Some}
import support/client_tables
import support/spell_sweep_support.{type ClassRun}
import support/spell_tables
import support/whole_data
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

// Whole server: the sweep seats one character of each of six classes through real connections and reads each bag from the server's frames
/// One character of each class the sweep seats (1, 2, 3, 4, 5 and 7) at level 50 reads a bag
/// of 33 slots: the class's 28 abilities, the 3 abilities an AMP gates and the Recall Ability and
/// House items.
pub fn sweep_seats_six_classes_with_full_bag_test() -> Nil {
  use <- owned_test.run(60_000)
  use <- unitest.tag("world_data")
  use <- whole_data.sweep(needs: [whole_data.client_tables()])
  let runs = spell_sweep_support.run_of(faction_id: dominion)
  assert list.map(runs, fn(run) { run.class_id }) == gate.classes
    as "a character of each of the six classes was seated"
  list.each(runs, fn(run) {
    assert run.slots
      == expect.bag_slots(
        abilities: run.expected,
        gated: spell_tables.gated_rows_of(
          tables: client_tables.shared(),
          class_id: run.class_id,
          level: 50,
        ),
        level: 50,
      )
      as {
        "class "
        <> int.to_string(run.class_id)
        <> " reads a bag of 33 slots: 28 abilities, 3 an AMP gates, Recall and House"
      }
  })
}

// Whole server: the sweep's row for each of the 168 abilities is printed from the answers the server wrote over real connections, those left out being refused as unknown
/// The sweep prints a row for each of the 168 abilities (28 for each of the 6 classes): those
/// the plans hold, and those they leave out, each refused as an unknown spell (4).
pub fn sweep_prints_a_row_for_every_ability_test() -> Nil {
  use <- owned_test.run(60_000)
  use <- unitest.tag("world_data")
  use <- whole_data.sweep(needs: [whole_data.client_tables()])
  let rows = rows_of(runs: spell_sweep_support.run_of(faction_id: dominion))
  assert list.length(rows) == 168
    as "168 rows: one for each of the 28 abilities of the 6 classes"
  let #(held, left_out) = list.partition(rows, planned)
  assert list.length(held) == spell_sweep_support.planned_abilities
    as "the plans hold the abilities the rule test counts"
  assert list.filter(left_out, fn(row) { row.answer != Refused(result: 4) })
    == []
    as "each of them is refused SpellUnknown (4)"
}

// Whole server: each caster-kind ability's answer (a cast, a go or a go that struck no one) is the server's frame on a real connection after the bot waits out the cooldowns
/// Each planned ability cast at the caster or at nothing gets an answer inside the window
/// after the bot waits out the cooldowns and the resource: a cast, a confirmed go or a go
/// that struck no one, never no answer and never a refusal.
pub fn sweep_caster_spells_answer_inside_window_test() -> Nil {
  use <- owned_test.run(60_000)
  use <- unitest.tag("world_data")
  use <- whole_data.sweep(needs: [whole_data.client_tables()])
  let rows =
    list.filter(
      rows_of(runs: spell_sweep_support.run_of(faction_id: dominion)),
      fn(row) { planned(row) && row.expected.kind == target_mechanic.Caster },
    )
  assert rows != [] as "the planned abilities include caster-kind ones"
  list.each(rows, fn(row) {
    assert answered(row.answer) || explained(row:)
      as {
        name_of(row:) <> " is answered: " <> answer.describe(answer: row.answer)
      }
  })
}

/// A refusal the ability's raw rows explain: a condition on the caster, a cast method the
/// server does not build, or a cost in a resource the fresh character does not hold.
fn explained(row row: spell_sweep.Row) -> Bool {
  case row.answer {
    Refused(result:) ->
      list.contains(expect.explained_refusals(row: row.expected), result)
    _ -> False
  }
}

fn answered(answer: answer.Answer) -> Bool {
  case answer {
    Cast(..) | Confirmed(..) | answer.NoTargetInReach -> True
    Refused(..) | NoAnswer -> False
  }
}

// Whole server: the four Targeted abilities' cast start or go, and the NoTarget refusal with no target, are the server's answers on a real connection
/// The four Targeted abilities (three of class 3, one of class 7) pressed at the creature get
/// a cast start or a go, and pressed with no target they are refused NoTarget (91).
pub fn sweep_targeted_spells_answer_at_creature_test() -> Nil {
  use <- owned_test.run(60_000)
  use <- unitest.tag("world_data")
  use <- whole_data.sweep(needs: [whole_data.client_tables()])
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
    assert answered(row.answer) || explained(row:)
      as { name_of(row:) <> " at the creature" }
    assert row.without_target == Some(Refused(result: 91))
      as { name_of(row:) <> " with no target is refused NoTarget (91)" }
  })
}

// Whole server: a cast's start to its last go is timed on the server's frames on a real connection against the table's cast time
/// For each planned spell with a cast time, the cast's start to its last go is within the
/// table's cast time and the sweep's read step. (The finish is not the mark: an effect that
/// lasts after the last go holds the cast open, as Bio Shell's does for 1000 ms.)
pub fn sweep_cast_time_within_table_wait_test() -> Nil {
  use <- owned_test.run(60_000)
  use <- unitest.tag("world_data")
  use <- whole_data.sweep(needs: [whole_data.client_tables()])
  let rows =
    list.filter(
      rows_of(runs: spell_sweep_support.run_of(faction_id: dominion)),
      fn(row) { planned(row) && row.expected.cast_time_ms > 0 },
    )
  assert list.length(rows) == spell_sweep_support.planned_with_cast_time
    as "the planned spells with a cast time are those the rule test counts"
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

// Whole server: the refusal kind of a second press inside a cooldown is the server's answer on a real connection
/// A second press inside the cooldown of an ability whose table gives one is refused with the
/// kind the table gives: group, then own, then global.
pub fn sweep_second_press_refused_with_table_cooldown_test() -> Nil {
  use <- owned_test.run(60_000)
  use <- unitest.tag("world_data")
  use <- whole_data.sweep(needs: [whole_data.client_tables()])
  let rows =
    list.filter(
      rows_of(runs: spell_sweep_support.run_of(faction_id: dominion)),
      fn(row) {
        planned(row)
        && row.expected.kind != target_mechanic.Targeted
        && option.is_some(row.expected.second_press)
        && !explained(row:)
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

/// The Caster-kind abilities whose press found no unit at the baseline's first form, when the
/// sweep named no unit: each is now pressed with the caster's own unit id (the client's picker
/// `PickCastTarget` 0x14055bdc0 names the caster for the kinds 0, 2, 6 and 7), facing the
/// creature, and answers "cast" or "effect" because the creature is struck or a proc starts.
/// Each is a class and a tier-1 Spell4.
const found_no_unit_before = [
  #(1, 32_132),
  #(1, 54_342),
  #(1, 32_342),
  #(1, 49_557),
  #(2, 41_438),
  #(2, 41_275),
  #(2, 34_426),
  #(3, 32_893),
  #(3, 32_812),
  #(3, 44_641),
  #(4, 58_832),
  #(4, 29_874),
  #(4, 42_352),
  #(4, 42_338),
  #(4, 41_539),
  #(5, 38_803),
  #(5, 42_676),
  #(5, 38_899),
  #(7, 34_353),
  #(7, 43_609),
  #(7, 46_160),
  #(7, 36_052),
]

// Whole server: the factions test compares full answers of the two factions' bots read from a real connection, which no layer below holds
/// The Dominion and the Exile give the same table of abilities, and the same full answer to
/// each, but where the ring's creature decides it: Creature2 73492 is hostile to the Exile
/// only, so a press that strikes a hostile unit answers "cast" or "effect" for the Exile where
/// the Dominion's press found no one. A line may differ only so, the Dominion's word "no target"
/// or "effect" and the Exile's "cast" or "effect"; the unknown (refused 4) lines and every
/// other word, with its refusal number, are the same for both. The abilities
/// that found no unit at the baseline's first form are among the lines it decides: the Dominion's
/// press of each still finds no one, the Exile's strikes the creature.
pub fn the_factions_test_compares_full_answers_test() -> Nil {
  use <- owned_test.run(60_000)
  use <- unitest.tag("world_data")
  use <- whole_data.sweep(needs: [whole_data.client_tables()])
  let table = fn(faction_id) {
    rows_of(runs: spell_sweep_support.run_of(faction_id:))
    |> list.map(fn(row) {
      #(
        #(row.expected.class_id, row.expected.spell4_id),
        answer.word(answer: row.answer),
      )
    })
  }
  let dominion_table = table(166)
  let exile_table = table(167)
  assert list.length(dominion_table) == 168
    as "168 abilities are listed for the Dominion"
  assert list.map(dominion_table, fn(entry) { entry.0 })
    == list.map(exile_table, fn(entry) { entry.0 })
    as "both factions list the same abilities of the same classes"
  let pairs = list.zip(dominion_table, exile_table)
  let differing = list.filter(pairs, fn(pair) { pair.0.1 != pair.1.1 })
  assert differing != []
    as "the creature's hostility decides some lines, so the factions differ somewhere"
  list.each(found_no_unit_before, fn(key) {
    assert list.any(differing, fn(pair) { pair.0.0 == key })
      as {
        "class "
        <> int.to_string(key.0)
        <> " Spell4 "
        <> int.to_string(key.1)
        <> " answers the Dominion and the Exile alike, though only the Exile is hostile to the creature"
      }
  })
  list.each(differing, fn(pair) {
    let #(#(class_id, spell4_id), dominion_word) = pair.0
    let exile_word = pair.1.1
    assert { dominion_word == "no target" || dominion_word == "effect" }
      && { exile_word == "cast" || exile_word == "effect" }
      as {
        "class "
        <> int.to_string(class_id)
        <> " Spell4 "
        <> int.to_string(spell4_id)
        <> ": the Dominion's \""
        <> dominion_word
        <> "\" and the Exile's \""
        <> exile_word
        <> "\" differ by more than the creature's hostility"
      }
  })
}

fn caster_rows_of(
  runs runs: List(ClassRun),
) -> List(#(ClassRun, spell_sweep.Row)) {
  list.flat_map(runs, fn(run) {
    list.filter_map(run.sweep.rows, fn(row) {
      case row.expected.kind {
        target_mechanic.Caster -> Ok(#(run, row))
        _ -> Error(Nil)
      }
    })
  })
}

// Whole server: the Exile's caster-kind lines that found no unit at the baseline now answer cast or effect in the rows the server's frames gave on real connections
/// At the Exile (167) each Caster-kind ability that found no unit at the baseline's first form
/// answers "cast" or "effect" now. The lines of each word are counted: the words "cast" and
/// "effect" hold every one of them, and "no target" and the refusals none.
pub fn the_caster_lines_that_were_no_target_now_answer_cast_or_effect_test() -> Nil {
  use <- owned_test.run(60_000)
  use <- unitest.tag("world_data")
  use <- whole_data.sweep(needs: [whole_data.client_tables()])
  let rows =
    caster_rows_of(runs: spell_sweep_support.run_of(
      faction_id: spell_sweep_support.gate_faction,
    ))
  let rose =
    list.filter(rows, fn(entry) {
      list.contains(found_no_unit_before, #(
        { entry.0 }.class_id,
        { entry.1 }.expected.spell4_id,
      ))
    })
  assert list.length(rose) == list.length(found_no_unit_before)
    as "every one of those abilities is a Caster-kind row of its class"
  let words =
    list.map(rose, fn(entry) { answer.word(answer: { entry.1 }.answer) })
  let count = fn(word) { list.count(words, fn(found) { found == word }) }
  assert count("cast") + count("effect") == list.length(rose)
    as {
      "each Caster-kind line that found no unit before answers cast or effect now: "
      <> int.to_string(count("cast"))
      <> " cast, "
      <> int.to_string(count("effect"))
      <> " effect, "
      <> int.to_string(count("no target"))
      <> " no target, of "
      <> int.to_string(list.length(rose))
    }
}

/// The tier rows (Spell4 ids) of Caster-kind abilities that answer no target at home with the
/// bot's scene showing the creature alive and out of a fight, and that the client's rows do not
/// explain: where their areas reach the creature as `spell_sweep_support.why_no_target` reads
/// them (the same area row and hit shape as tiers whose press struck), or the spell has no area
/// the server builds (59473, 59534). A server probe at the press of 57654, 52353
/// and 52424 showed the creature (unit 42) in the server's picture with `alive` False, which the
/// bot's frames did not show (the same press of 52357, which strikes, shows it alive): why the
/// bot's scene is stale is an open question, and each of these lines says nothing about its
/// area. Whiplash's tiers 5 to 9 (59937 to 59941) are not here: their area does not reach the
/// creature, which is a reason from the client's rows.
const unexplained_tier_rows = [57_654, 52_353, 52_424, 60_510, 59_473, 59_534]

/// The tier rows retaken from the scene of the ring: Calm tiers 3, 8 and 9, Razor Storm tiers
/// 3, 5 and 9.
const retaken_rows = [52_456, 52_461, 52_462, 59_583, 59_585, 59_589]

// Whole server: the caster-kind lines that still answer no target are explained by the client's rows against the answers the server gave on real connections
/// Every Caster-kind line of the tiered run (tier 1 and the tiers 2 to 9) pressed with the
/// creature alive and out of a fight that still answers "no target" at the Exile has a reason
/// from the client's rows: its first go strikes no unit
/// (a Proxy spell for its children, or a property of the caster), finds only the caster's
/// allies where the character stands with none, or selects from an area that does not reach
/// the creature where the frames placed it. A line pressed in a fight is held to no reason, and
/// the three Targeted Esper buffs (32820, 32821 and 32823) are Targeted, not Caster-kind; the
/// sweep's gaps state both. It reads the run from 12 m, a second run of every class and tier,
/// so it is the nightly's. Every row of that run is also held to the flags of its answer (no
/// refusal its raw rows do not explain, no answer of a row the plans leave out), and not to
/// its crash lines, which may be another test's.
pub fn every_remaining_caster_no_target_line_has_a_reason_or_a_gap_test() -> Nil {
  use <- owned_test.run(450_000)
  use <- unitest.tag("world_data")
  use <- whole_data.sweep(needs: [whole_data.client_tables()])
  let runs =
    spell_sweep_support.far_tiered_run_of(
      faction_id: spell_sweep_support.gate_faction,
    )
  let answers_alone =
    list.map(rows_of(runs:), fn(row) { spell_sweep.Row(..row, crash: []) })
  assert spell_sweep_support.flag_lines(rows: answers_alone) == []
    as "no row from 12 m is refused without a reason or cast though unplanned"
  let rows =
    list.filter(caster_rows_of(runs:), fn(entry) {
      let scene = { entry.1 }.scene
      { entry.1 }.answer == answer.NoTargetInReach
      && scene.creature_alive
      && !scene.creature_fighting
    })
  assert rows != [] as "some Caster-kind abilities answer no target"
  let tables = client_tables.shared()
  list.each(rows, fn(entry) {
    let #(_, row) = entry
    let why =
      spell_sweep_support.why_no_target(
        tables:,
        scene: row.scene,
        spell4_id: row.expected.spell4_id,
      )
    assert { why == Error(Nil) }
      == list.contains(unexplained_tier_rows, row.expected.spell4_id)
      as {
        name_of(row:)
        <> ": a line with no reason is one of the unexplained tier rows, and one of them with a reason is taken out of them"
      }
  })
  // The retaken rows of Calm (tiers 3, 8, 9) and Razor Storm (tiers 3, 5, 9) answer no target
  // because the area does not reach the creature (Razor Storm's by 7.6 micrometres, see
  // `game_wire_support.marker_51740`).
  list.each(retaken_rows, fn(spell4_id) {
    let assert Ok(entry) =
      list.find(rows, fn(entry) { { entry.1 }.expected.spell4_id == spell4_id })
      as {
        "the tiered run has a no-target line for Spell4 "
        <> int.to_string(spell4_id)
      }
    assert spell_sweep_support.why_no_target(
        tables:,
        scene: { entry.1 }.scene,
        spell4_id:,
      )
      == Ok(spell_sweep_support.ReachesNone)
      as {
        "the area of Spell4 "
        <> int.to_string(spell4_id)
        <> " does not reach the creature"
      }
  })
  let assert Ok(reached_none) =
    list.find(rows, fn(entry) {
      spell_sweep_support.why_no_target(
        tables:,
        scene: { entry.1 }.scene,
        spell4_id: { entry.1 }.expected.spell4_id,
      )
      == Ok(spell_sweep_support.ReachesNone)
    })
    as "some no-target line pressed at home is explained by an area that does not reach the creature"
  let row = reached_none.1
  let home = row.scene
  assert spell_sweep_support.why_no_target(
      tables:,
      scene: spell_sweep.PressScene(..home, creature_fighting: True),
      spell4_id: row.expected.spell4_id,
    )
    == Error(Nil)
    as {
      name_of(row:) <> " pressed in a fight has no reason from the home scene"
    }
  assert spell_sweep_support.why_no_target(
      tables:,
      scene: spell_sweep.PressScene(..home, creature_alive: False),
      spell4_id: row.expected.spell4_id,
    )
    == Error(Nil)
    as {
      name_of(row:)
      <> " pressed with the creature dead has no reason from the home scene"
    }
}

// Whole server: a 0x9b press on a real connection and where the server's frames put the casts it starts, which no layer below holds together
/// Two abilities are placed on the ground. Voidspring (Spell4Base 23481) is cast at the point
/// the bot placed, away from the character: its own 0x7fd and its field's 0x7ff name it. Tether
/// Mine (23236), which the plans leave out, is refused as an unknown spell (4).
pub fn each_ground_ability_has_its_fixed_answer_test() -> Nil {
  use <- owned_test.run(60_000)
  use <- unitest.tag("world_data")
  use <- whole_data.sweep(needs: [whole_data.client_tables()])
  let ground =
    rows_of(runs: spell_sweep_support.run_of(faction_id: dominion))
    |> list.filter(fn(row) { row.expected.kind == target_mechanic.Ground })
  assert list.map(ground, fn(row) { row.expected.spell4_base_id })
    |> list.sort(by: int.compare)
    == [23_236, 23_481]
    as "two abilities are placed on the ground"
  list.each(ground, fn(row) {
    case row.expected.spell4_base_id {
      23_481 -> {
        // Its own go strikes nobody, which the sweep words as no target in reach: what
        // strikes is the field it places.
        assert row.answer == answer.NoTargetInReach
          as { name_of(row:) <> " is cast, and its own go strikes nobody" }
        let assert Some(spell_sweep.Placed(point:, caster:, starts:)) =
          row.placed
          as { name_of(row:) <> " was pressed at a point" }
        assert point != caster as "the point is away from the character"
        assert list.length(starts) >= 2
          && list.all(starts, fn(start) { start == point })
          as "the cast and its field start at the point"
      }
      _ -> {
        assert row.answer == Refused(result: 4)
          as { name_of(row:) <> " is refused as unknown" }
      }
    }
  })
}

/// The wait between presses is a function of the class's raw rows alone: the longest cast time
/// and cooldown of the Spell4 rows and the margin. A plan's figure reaches no wait, so a plan
/// that disagreed with the rows would show as a difference, never as a changed wait; and a row
/// doctored to a longer cooldown lengthens the wait by as much.
pub fn sweep_waits_come_from_raw_tables_test() -> Nil {
  use <- owned_test.run(60_000)
  use <- unitest.tag("world_data")
  use <- whole_data.sweep(needs: [whole_data.client_tables()])
  let tables = client_tables.shared()
  list.each(gate.classes, fn(class_id) {
    let abilities: List(Expected) =
      spell_sweep_support.expectations(class_id:, faction_id: dominion)
    let longest =
      list.fold(abilities, 0, fn(longest, row) {
        let assert Ok(raw) = spell4.get(tables:, id: Spell4Id(row.spell4_id))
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
