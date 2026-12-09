//// What the sitting bot's rule for the cast checks of the combat sitting
//// (`bots/sitting_bot/cast_checks`) says of the casts a creature sends: checks 16, 17,
//// 21 and 23. Expected values come from the sitting list's text for each check (the
//// 26-check list, comment 7537196600 on #1690), the client's Spell4 rows and
//// `creature_attack_guess.spells_of`; each test names the one it uses.

import bots/sitting_bot/ability.{type SpellName, Blank, Missing, Named}
import bots/sitting_bot/cast_checks.{
  type Check, type Finding, type Verdict, ExileGuardDamage, Fail,
  GrimvaultGuardDamage, GuardDamage, NotSeen, Pass, PunchingAndTheRifle,
}
import bots/sitting_bot/cast_tracker
import bots/sitting_bot/creature_book
import bots/sitting_bot/effects.{type Effect, type Row}
import genesis_prime/data/table/loader/store
import genesis_prime/data/table/spell4
import genesis_prime/data/table/spell4_base
import gleam/list
import gleam/option.{type Option, None, Some}
import gleam/string
import support/fixture_tables
import support/language_file_support
import support/planted_table
import support/sitting_effect_support
import tools/owned_test

const bot_unit_id = 0x3001

const creature_unit_id = 0x2001

const other_unit_id = 0x4001

/// Spell4 2764, the Humanoid Shared Rifle auto-attack: "Plasma Shot" in the client's text
/// (Spell4Base 2764, text 42079).
const rifle = 2764

/// Spell4 5649, the class punch (test/root/content/content_load_test.gleam:2141).
const punch = 5649

/// Spell4 2605 and 2607, the Humanoid Shared Claws auto-attacks
/// (`creature_attack_guess.spells_of`).
const claw = 2605

const other_claw = 2607

/// Spell4 7504, a [DEPR_AUTO-ATTACK] spell whose damage is 0
/// (test/root/content/content_load_test.gleam:2151).
const deprecated_shot = 7504

/// The creatures each check of the sitting list names, by Creature2 id and name: the
/// Ellevar Guard for 17, Corporal Bridgewater and the Exile Guard for 21, the Dominion
/// Guard and the Ranged Guard for 23, the Vandarin Farmhand and Reaper for 16.
fn guards() -> List(#(Check, Int, String)) {
  [
    #(GuardDamage, 30_280, "Ellevar Guard"),
    #(ExileGuardDamage, 18_917, "Corporal Bridgewater"),
    #(ExileGuardDamage, 20_400, "Exile Guard"),
    #(GrimvaultGuardDamage, 38_638, "Dominion Guard"),
    #(GrimvaultGuardDamage, 38_640, "Ranged Guard"),
  ]
}

/// The Vandarin Farmhand and the Vandarin Reaper, the creatures of check 16.
const farmhand = 24_175

const reaper = 24_176

/// The cases a check judged, as the check, its verdict, the casting unit and the unit hit.
fn judged(
  findings: List(Finding),
) -> List(#(Check, Verdict, Int, Option(Int))) {
  list.map(findings, fn(finding) {
    #(
      finding.check,
      finding.verdict,
      finding.caster_unit_id,
      finding.target_unit_id,
    )
  })
}

/// The rule after the effects, read in order, with a creature of `creature_id` booked
/// under the unit that casts them, and every spell named `name`.
fn state_after(
  creature_id creature_id: Int,
  name name: SpellName,
  effects effects: List(Effect),
) -> cast_checks.State {
  state_after_by(creature_id:, name_of: fn(_spell4_id) { name }, effects:)
}

/// The rule after the effects, as `state_after` gives it, with each spell named by
/// `name_of`.
fn state_after_by(
  creature_id creature_id: Int,
  name_of name_of: fn(Int) -> SpellName,
  effects effects: List(Effect),
) -> cast_checks.State {
  let #(creatures, _added) =
    creature_book.shown(
      book: creature_book.new(),
      unit_id: creature_unit_id,
      creature_id:,
    )
  taken(
    state: cast_checks.new(own_unit_id: bot_unit_id, name_of:),
    effects:,
    creatures:,
  )
}

/// The rule after the effects, read in order as the sitting bot reads them: the tracker
/// takes each effect first, then the rule reads it with the tracker as it is after it.
fn taken(
  state state: cast_checks.State,
  effects effects: List(Effect),
  creatures creatures: creature_book.Book,
) -> cast_checks.State {
  let #(state, _tracker) =
    list.fold(effects, #(state, cast_tracker.new()), fn(taken, effect) {
      let #(state, tracker) = taken
      let tracker = cast_tracker.took(tracker:, effect:, creatures:)
      #(cast_checks.took(state:, effect:, tracker:, creatures:), tracker)
    })
  state
}

/// The findings of a creature's strike on the bot: its start and its go with `rows` on
/// the bot's unit.
fn strike(
  creature_id creature_id: Int,
  spell4_id spell4_id: Int,
  name name: SpellName,
  rows rows: List(Row),
) -> List(Finding) {
  cast_checks.findings(
    state_after(creature_id:, name:, effects: [
      sitting_effect_support.cast_started(
        cast_id: 1,
        spell4_id:,
        caster_unit_id: creature_unit_id,
      ),
      sitting_effect_support.cast_went(cast_id: 1, spell4_id:, rows: [
        #(bot_unit_id, rows),
      ]),
    ]),
  )
}

pub fn a_hit_on_the_bot_by_a_watched_guard_is_judged_by_its_spell_its_damage_and_its_name_test() -> Nil {
  use <- owned_test.run(5000)
  let plasma_shot = Named("Plasma Shot")
  list.each(guards(), fn(guard) {
    let #(check, creature_id, creature_name) = guard
    let struck = fn(verdict) {
      [#(check, verdict, creature_unit_id, Some(bot_unit_id))]
    }
    let plain =
      sitting_effect_support.hit(
        amount: 12,
        overkill: 0,
        absorbed: 0,
        shield_absorbed: 0,
      )
    // Sitting list, checks 17, 21 and 23: "Pass: ... the hit does damage and names
    // "Plasma Shot" (Spell4 2764)."
    assert judged(
        strike(creature_id:, spell4_id: rifle, name: plasma_shot, rows: [plain]),
      )
      == struck(Pass)
      as { creature_name <> ": a rifle hit of 12 named Plasma Shot passes" }
    // "Fail: the hit does 0 damage or shows a blank spell name."
    let nothing =
      sitting_effect_support.hit(
        amount: 0,
        overkill: 0,
        absorbed: 0,
        shield_absorbed: 0,
      )
    assert judged(
        strike(creature_id:, spell4_id: rifle, name: plasma_shot, rows: [
          nothing,
        ]),
      )
      == struck(Fail)
      as { creature_name <> ": a hit of 0 fails" }
    assert judged(
        strike(creature_id:, spell4_id: rifle, name: Blank, rows: [plain]),
      )
      == struck(Fail)
      as { creature_name <> ": a blank name fails" }
    assert judged(
        strike(creature_id:, spell4_id: rifle, name: Missing, rows: [plain]),
      )
      == struck(Fail)
      as { creature_name <> ": a name the tables lack fails" }
    // The pass names "Plasma Shot" itself, so another name for Spell4 2764 does not pass.
    assert judged(
        strike(creature_id:, spell4_id: rifle, name: Named("Quick Shot"), rows: [
          plain,
        ]),
      )
      == struck(Fail)
      as {
        creature_name <> ": another name for Spell4 2764 is not Plasma Shot"
      }
    // The list passes the rifle only, but a hit that does 0 or shows no name fails
    // whichever spell it is: the guards' deprecated auto-attack (7504, which does 0
    // and has no text) is the failure the checks exist to find.
    assert strike(
        creature_id:,
        spell4_id: deprecated_shot,
        name: Named("Quick Shot"),
        rows: [plain],
      )
      == []
      as { creature_name <> ": a hit by another named spell decides nothing" }
    assert judged(
        strike(creature_id:, spell4_id: deprecated_shot, name: Blank, rows: [
          plain,
        ]),
      )
      == struck(Fail)
      as { creature_name <> ": a hit by a spell with a blank name fails" }
    assert judged(
        strike(creature_id:, spell4_id: deprecated_shot, name: Missing, rows: [
          plain,
        ]),
      )
      == struck(Fail)
      as { creature_name <> ": a hit by a spell with no name fails" }
    assert judged(
        strike(
          creature_id:,
          spell4_id: deprecated_shot,
          name: Named("Quick Shot"),
          rows: [nothing],
        ),
      )
      == struck(Fail)
      as { creature_name <> ": a hit of 0 by another named spell fails" }
    // The name judged is the cast's own spell's: the rifle is named, 7504 is not.
    let rifle_named = fn(spell4_id) {
      case spell4_id == rifle {
        True -> plasma_shot
        False -> Missing
      }
    }
    assert judged(
        cast_checks.findings(
          state_after_by(creature_id:, name_of: rifle_named, effects: [
            sitting_effect_support.cast_started(
              cast_id: 1,
              spell4_id: deprecated_shot,
              caster_unit_id: creature_unit_id,
            ),
            sitting_effect_support.cast_went(
              cast_id: 1,
              spell4_id: deprecated_shot,
              rows: [
                #(bot_unit_id, [plain]),
              ],
            ),
          ]),
        ),
      )
      == struck(Fail)
      as {
        creature_name
        <> ": a hit by 7504 is judged by 7504's name, not the rifle's"
      }
    // A row on another unit is not a strike on the bot.
    assert cast_checks.findings(
        state_after(creature_id:, name: plasma_shot, effects: [
          sitting_effect_support.cast_started(
            cast_id: 1,
            spell4_id: rifle,
            caster_unit_id: creature_unit_id,
          ),
          sitting_effect_support.cast_went(cast_id: 1, spell4_id: rifle, rows: [
            #(other_unit_id, [plain]),
          ]),
        ]),
      )
      == []
      as {
        creature_name <> ": a hit on another unit is not a strike on the bot"
      }
    // The client's damage description (0x1400946c0, 0x140563dc0) shows the health
    // damage less the overkill, with the shield and the absorption as figures of their
    // own, so a hit of 50 with 20 over shows 30.
    let killing =
      sitting_effect_support.hit(
        amount: 50,
        overkill: 20,
        absorbed: 0,
        shield_absorbed: 0,
      )
    let assert [killed] =
      strike(creature_id:, spell4_id: rifle, name: plasma_shot, rows: [killing])
      as "a killing hit gives one finding"
    assert killed.verdict == Pass && string.contains(killed.what, "for 30 ")
      as {
        creature_name <> ": the damage shown is the amount less the overkill"
      }
    // A hit the shield and the absorption took is damage too (the sum is the tool's
    // marked guess).
    let taken =
      sitting_effect_support.hit(
        amount: 0,
        overkill: 0,
        absorbed: 5,
        shield_absorbed: 3,
      )
    let assert [absorbed] =
      strike(creature_id:, spell4_id: rifle, name: plasma_shot, rows: [taken])
      as "an absorbed hit gives one finding"
    assert absorbed.verdict == Pass && string.contains(absorbed.what, "for 8 ")
      as { creature_name <> ": a hit absorbed in full is 8 of damage" }
    // No strike by the end of the run: the check says NOT SEEN and names the creature.
    let quiet = state_after(creature_id:, name: plasma_shot, effects: [])
    assert cast_checks.verdict(state: quiet, check:) == NotSeen
      as { creature_name <> ": no strike is NOT SEEN" }
    assert list.any(
      cast_checks.lines(state: quiet, creatures: creature_book.new()),
      fn(line) { string.contains(line, creature_name) },
    )
      as {
        creature_name
        <> ": the line of a check that saw nothing names the creature"
      }
  })
}

pub fn a_creature_of_check_16_is_judged_by_the_spell_it_starts_and_the_line_names_the_server_guess_test() -> Nil {
  use <- owned_test.run(5000)
  let starts = fn(creature_id, spell4_id) {
    judged(
      cast_checks.findings(
        state_after(creature_id:, name: Named("x"), effects: [
          sitting_effect_support.cast_started(
            cast_id: 1,
            spell4_id:,
            caster_unit_id: creature_unit_id,
          ),
        ]),
      ),
    )
  }
  let cast_by_the_creature = fn(verdict) {
    [#(PunchingAndTheRifle, verdict, creature_unit_id, None)]
  }
  // Sitting list, check 16: "Pass: the Farmhand shows its rifle at range. The Reaper
  // swings its claws. Neither uses the 5649 weapon swing." The Farmhand's rifle is
  // Spell4 2764 and the Reaper's claws 2605 and 2607 (`creature_attack_guess.spells_of`).
  assert starts(farmhand, rifle) == cast_by_the_creature(Pass)
    as "a Farmhand that starts the rifle passes"
  assert starts(farmhand, punch) == cast_by_the_creature(Fail)
    as "a Farmhand that starts the punch fails"
  assert starts(reaper, claw) == cast_by_the_creature(Pass)
    as "a Reaper that starts the first claw passes"
  assert starts(reaper, other_claw) == cast_by_the_creature(Pass)
    as "a Reaper that starts the second claw passes"
  // "Fail: a creature punches from range, or a clawed one swings a weapon it does not
  // hold" (the rifle).
  assert starts(reaper, punch) == cast_by_the_creature(Fail)
    as "a Reaper that starts the punch fails"
  assert starts(reaper, rifle) == cast_by_the_creature(Fail)
    as "a Reaper that starts the rifle fails"
  // The list names no claw for a Farmhand, so a cast of one decides nothing.
  assert starts(farmhand, claw) == []
    as "a Farmhand that starts a claw decides nothing"
  assert starts(farmhand, other_claw) == []
    as "a Farmhand that starts the other claw decides nothing"
  let none = state_after(creature_id: farmhand, name: Named("x"), effects: [])
  assert cast_checks.verdict(state: none, check: PunchingAndTheRifle) == NotSeen
    as "no cast of either creature is NOT SEEN"
  let assert [line, ..] =
    cast_checks.lines(
      state: state_after(creature_id: farmhand, name: Named("x"), effects: [
        sitting_effect_support.cast_started(
          cast_id: 1,
          spell4_id: rifle,
          caster_unit_id: creature_unit_id,
        ),
      ]),
      creatures: creature_book.new(),
    )
    as "the report holds the lines"
  assert string.contains(line, "server's own guess")
    as "the line of check 16 says its cast table is the server's own guess"
  assert string.contains(line, "range is not judged")
    as "and that range is not judged"
}

pub fn a_check_that_saw_no_case_never_prints_pass_test() -> Nil {
  use <- owned_test.run(5000)
  let plain =
    sitting_effect_support.hit(
      amount: 12,
      overkill: 0,
      absorbed: 0,
      shield_absorbed: 0,
    )
  let plasma_shot = Named("Plasma Shot")
  let at_the_bot = fn(spell4_id) {
    [
      sitting_effect_support.cast_started(
        cast_id: 1,
        spell4_id:,
        caster_unit_id: creature_unit_id,
      ),
      sitting_effect_support.cast_went(cast_id: 1, spell4_id:, rows: [
        #(bot_unit_id, [plain]),
      ]),
    ]
  }
  let creatures_of_the_checks = [
    #(farmhand, "Vandarin Farmhand"),
    #(reaper, "Vandarin Reaper"),
    ..list.map(guards(), fn(guard) { #(guard.1, guard.2) })
  ]
  // The sitting list's own rule: a check that saw no case says NOT SEEN, whatever else
  // the bot saw.
  let nothing_sighted = creature_book.new()
  let rows = [
    #(
      "no events at all",
      fn(creature_id) {
        state_after(creature_id:, name: plasma_shot, effects: [])
      },
      nothing_sighted,
    ),
    #(
      "every creature of the checks shown and no cast",
      fn(creature_id) {
        state_after(creature_id:, name: plasma_shot, effects: [])
      },
      list.fold(creatures_of_the_checks, nothing_sighted, fn(book, shown) {
        creature_book.sighted(book:, creature_id: shown.0, at_ms: 0)
      }),
    ),
    #(
      "a hit by a creature that is not booked",
      fn(_creature_id) {
        taken(
          state: cast_checks.new(
            own_unit_id: bot_unit_id,
            name_of: fn(_spell4_id) { plasma_shot },
          ),
          effects: at_the_bot(rifle),
          creatures: creature_book.new(),
        )
      },
      nothing_sighted,
    ),
    #(
      "a booked creature that casts a spell its check does not judge",
      fn(creature_id) {
        let not_judged = case creature_id == farmhand {
          True -> claw
          False -> deprecated_shot
        }
        state_after(
          creature_id:,
          name: plasma_shot,
          effects: at_the_bot(not_judged),
        )
      },
      nothing_sighted,
    ),
  ]
  list.each(rows, fn(row) {
    let #(case_name, build, creatures) = row
    list.each(creatures_of_the_checks, fn(creature) {
      let state = build(creature.0)
      let lines = cast_checks.lines(state:, creatures:)
      assert list.length(lines) == 4
        as {
          case_name <> ": the report has one line for each of the four checks"
        }
      assert list.all(lines, string.contains(_, "NOT SEEN"))
        as { case_name <> ": every line says NOT SEEN" }
      assert !list.any(lines, string.contains(_, "PASS"))
        as { case_name <> ": no line says PASS" }
      assert list.map(cast_checks.all(), cast_checks.verdict(state:, check: _))
        == [NotSeen, NotSeen, NotSeen, NotSeen]
        as { case_name <> ": every check's verdict is NOT SEEN" }
      assert list.zip(lines, ["check 16", "check 17", "check 21", "check 23"])
        |> list.all(fn(pair) { string.starts_with(pair.0, pair.1) })
        as { case_name <> ": the lines come in the order of the sitting list" }
      assert list.all(creatures_of_the_checks, fn(named) {
        string.contains(string.join(lines, "\n"), named.1)
      })
        as { case_name <> ": the lines name the creatures that were not seen" }
    })
  })
}

pub fn a_creature_the_book_has_sighted_reads_as_in_sight_in_a_cast_check_line_and_one_it_has_not_reads_as_not_in_sight_test() -> Nil {
  use <- owned_test.run(5000)
  // The sentences are this tooling's own text, and no client fact. The sitting list's
  // rule is that a check with no case says NOT SEEN; the sentence says whether the creature
  // it names was in sight, which the creature book answers.
  let ellevar_guard = 30_280
  let sighted =
    creature_book.sighted(
      book: creature_book.new(),
      creature_id: ellevar_guard,
      at_ms: 5000,
    )
  let not_sighted = creature_book.new()
  let no_cast =
    state_after(creature_id: ellevar_guard, name: Named("x"), effects: [])
  let hit_the_bot =
    state_after(
      creature_id: ellevar_guard,
      name: Named("Plasma Shot"),
      effects: [
        sitting_effect_support.cast_started(
          cast_id: 1,
          spell4_id: rifle,
          caster_unit_id: creature_unit_id,
        ),
        sitting_effect_support.cast_went(cast_id: 1, spell4_id: rifle, rows: [
          #(bot_unit_id, [
            sitting_effect_support.hit(
              amount: 12,
              overkill: 0,
              absorbed: 0,
              shield_absorbed: 0,
            ),
          ]),
        ]),
      ],
    )
  let assert [finding] = cast_checks.findings(state: hit_the_bot)
    as "the guard's rifle hit is one finding"
  let check_17 = "check 17 (real damage from a guard): "
  let rows = [
    #(
      "sighted and no cast",
      no_cast,
      sighted,
      check_17
        <> "NOT SEEN. Ellevar Guard (Creature2 30280) was in sight and judged nothing.",
    ),
    #(
      "not sighted and no cast",
      no_cast,
      not_sighted,
      check_17 <> "NOT SEEN. Ellevar Guard (Creature2 30280) was not in sight.",
    ),
    #(
      "a finding and sighted",
      hit_the_bot,
      sighted,
      check_17 <> "PASS. " <> finding.what <> ".",
    ),
    #(
      "a finding and not sighted",
      hit_the_bot,
      not_sighted,
      check_17 <> "PASS. " <> finding.what <> ".",
    ),
  ]
  list.each(rows, fn(row) {
    let #(case_name, state, creatures, wanted) = row
    let lines = cast_checks.lines(state:, creatures:)
    let assert [_, line_17, line_21, line_23] = lines
      as { case_name <> ": the report has the four lines" }
    assert line_17 == wanted
      as { case_name <> ": check 17's line reads the book for the guard" }
    // The book answers for each creature by its own Creature2 id: the guard's sighting
    // does not put the creatures of the other checks in sight.
    assert string.contains(
      line_21,
      "Corporal Bridgewater (Creature2 18917) was not in sight",
    )
      as { case_name <> ": check 21 names a creature that was never sighted" }
    assert string.contains(
      line_23,
      "Ranged Guard (Creature2 38640) was not in sight",
    )
      as { case_name <> ": check 23 names a creature that was never sighted" }
  })
}

pub fn a_spells_name_for_the_checks_comes_from_the_spell_rows_and_the_language_file_alone_test() -> Nil {
  use <- owned_test.run(20_000)
  // The folder holds the Spell4 and Spell4Base rows and no other table. Spell4 2764
  // names Spell4Base 2764 (text 42079, "Plasma Shot"); Spell4 7504 names Spell4Base
  // 6565, whose text 90484 the language file lacks (test/fixture/client_tables).
  let spell_tables = [spell4.entry(), spell4_base.entry()]
  use language <- language_file_support.with_texts([#(42_079, "Plasma Shot")])
  use folder <- planted_table.in_folder(
    list.map(spell_tables, fn(entry) {
      fixture_tables.file(store.schema(entry))
    }),
  )
  let assert Ok(names) =
    ability.load_spell_names_from(tables: folder, language:)
    as "the names read from the two spell tables and the language file"
  let struck_with = fn(spell4_id) {
    judged(
      cast_checks.findings(
        state_after_by(
          creature_id: 30_280,
          name_of: fn(spell4_id) { ability.spell_name(names:, spell4_id:) },
          effects: [
            sitting_effect_support.cast_started(
              cast_id: 1,
              spell4_id:,
              caster_unit_id: creature_unit_id,
            ),
            sitting_effect_support.cast_went(cast_id: 1, spell4_id:, rows: [
              #(bot_unit_id, [
                sitting_effect_support.hit(
                  amount: 12,
                  overkill: 0,
                  absorbed: 0,
                  shield_absorbed: 0,
                ),
              ]),
            ]),
          ],
        ),
      ),
    )
  }
  assert struck_with(rifle)
    == [#(GuardDamage, Pass, creature_unit_id, Some(bot_unit_id))]
    as "a guard's rifle hit passes on the names of the two spell tables alone"
  assert struck_with(deprecated_shot)
    == [#(GuardDamage, Fail, creature_unit_id, Some(bot_unit_id))]
    as "a guard's hit by 7504 fails: its text is not in the language file"
  // A missing table or file is a typed failure, never a crash.
  use only_one <- planted_table.in_folder([
    fixture_tables.file(store.schema(spell4.entry())),
  ])
  assert case ability.load_spell_names_from(tables: only_one, language:) {
    Error(ability.TablesUnreadable(..)) -> True
    Ok(_) | Error(ability.LanguageUnreadable(..)) -> False
  }
    as "a folder without the Spell4Base table is a tables failure"
  let absent = folder <> "/absent.bin"
  assert case ability.load_spell_names_from(tables: folder, language: absent) {
    Error(ability.LanguageUnreadable(file:, ..)) -> file == absent
    Ok(_) | Error(ability.TablesUnreadable(..)) -> False
  }
    as "a language file that is not there is a failure that names the file"
}
