//// The creature_special table's rows and their checks
//// (`genesis_prime/shared/creature/creature_special`, `creature_kind` `select` and `taken`), on the
//// client's committed rows. Expected values come from these places.
//// - The retail record: the Jabbithole pages of the creatures, Abilities tab, list Earthen
////   Roar at tier 1 (Spell4 55317) and tier 2 (55318, which the server leaves out by its own
////   choice) for Rootbrute Grimspore (Creature2 12212, 13118, 13549),
////   Crash (55296) for Mysthoof Trampler (27687) and Mysthoof Doe (28623), Venomous
////   Mandible (55327) for Venombite Spider (24057) and Slime Spray (55330) for Saltwater
////   Snoglug (25979). The 10 000 ms cooldown is a server choice, a guess.
//// - The client holds no spell list for a creature (`creature.ai_data`), so the default kind
////   row 0 is the one every creature takes and a special for it would be cast by every
////   creature; a creature with no kind row of its own takes the default's fields.
//// - The strike deadline (`strike_tell.deadline_ms`, 1000 ms): a cooldown below it would open
////   two strike rounds at once, as `creature_kind` refuses an attack interval below it.
//// - The spells the checks name, from `table_rows -- Spell4Effects spellId=N`:
////   33251 has castTime 0 (a Yeti auto-attack); 42764 has effects of types 8, 17, 71 and 4;
////   55635 (Ice Breath) has damage row 132757 with phaseFlags 6, phases 1 and 2 of 4 gos;
////   54675 (Wallop) has damage row 159798 with phaseFlags 4, go 2 of 4, and 66285 and 55317
////   strike at their last go.

import genesis_prime/data/content/refusal.{Refusal, RowId}
import genesis_prime/data/message/crowd_control_state
import genesis_prime/data/table/id.{Spell4CCConditionsId, Spell4Id}
import genesis_prime/data/table/loader/store as table_store
import genesis_prime/data/table/spell4
import genesis_prime/data/table/spell4_cc_conditions
import genesis_prime/data/table/spell4_effects
import genesis_prime/root/content/creature_kind as content_creature_kind
import genesis_prime/shared/combat/area
import genesis_prime/shared/combat/forced_move
import genesis_prime/shared/combat/hit
import genesis_prime/shared/combat/strike_tell
import genesis_prime/shared/creature/creature_attack
import genesis_prime/shared/creature/creature_combat
import genesis_prime/shared/creature/creature_kind
import genesis_prime/shared/creature/creature_special.{type Row, Row}
import genesis_prime/shared/creature/spawn
import genesis_prime/shared/spell/crowd_control
import genesis_prime/shared/spell/lasts
import genesis_prime/shared/spell/spell_area
import genesis_prime/shared/spell/spell_effect
import genesis_prime/shared/spell/spell_plan
import genesis_prime/shared/spell/target_mechanic
import genesis_prime/shared/unit/unit_properties
import gleam/dict
import gleam/int
import gleam/list
import gleam/option.{None, Some}
import gleam/result
import gleam/set
import gleam/string
import shared/creature/spawn_support
import support/character_tables
import support/client_tables
import support/content_support
import support/database_support
import support/fixture_tables
import support/planted_table.{Integer}
import support/whole_data
import tools/owned_test
import unitest

/// The default row as migration 0010 leaves it.
const default_row =
  creature_kind.Row(
    creature_id: 0,
    respawn_ms: 60_000,
    attack_spell4_id: 5649,
    attack_interval_ms: 1500,
    guard: option.None,
  )

/// A special of Rootbrute Grimspore (Creature2 12212): first in its list, cast again after
/// 10 000 ms.
fn special(spell4_id spell4_id: Int) -> Row {
  Row(creature_id: 12_212, spell4_id:, order_index: 0, cooldown_ms: 10_000)
}

/// The refusals of the rows, with the default kind row beside them.
fn refused(rows rows: List(Row)) -> List(refusal.Refusal) {
  refused_on(tables: fixture_tables.shared(), rows:)
}

/// The refusals of the rows over these tables.
fn refused_on(
  tables tables: table_store.Tables,
  rows rows: List(Row),
) -> List(refusal.Refusal) {
  let assert Error(refusals) =
    creature_kind.select(
      boss_rows: [],
      no_strike: set.new(),
      rows: [default_row],
      special_rows: rows,
      auto_attack_rows: [],
      tables:,
    )
    as "the rows are refused"
  refusals
}

/// The one refusal of one special row, its sentence.
fn rule_of(row row: Row) -> String {
  rule_on(tables: fixture_tables.shared(), row:)
}

/// The one refusal of one special row over these tables, its sentence.
fn rule_on(tables tables: table_store.Tables, row row: Row) -> String {
  let assert [
    Refusal(table: "creature_special", row: RowId(creature_id), rule:),
  ] = refused_on(tables:, rows: [row])
    as "the one row is refused, under its table and the creature's id"
  assert creature_id == row.creature_id as "the refusal names the creature"
  rule
}

pub fn the_rows_for_the_five_creatures_load_as_their_kinds_specials_test() -> Nil {
  use <- owned_test.run(60_000)
  let database = database_support.new_database(on: database_support.shared())
  let #(loaded, key) = content_support.load(database:)
  assert loaded == Ok(Nil) as "a migrated database loads with its specials"
  let kinds = content_creature_kind.kinds(key:)
  let specials = fn(creature) {
    creature_kind.kind_of(kinds:, creature2_id: creature).specials
  }
  list.each(
    [
      #(12_212, 55_317),
      #(13_118, 55_317),
      #(13_549, 55_317),
      #(27_687, 55_296),
      #(28_623, 55_296),
      #(24_057, 55_327),
      #(25_979, 55_330),
    ],
    fn(row) {
      assert specials(row.0)
        == [creature_special.ordinary(spell4_id: row.1, cooldown_ms: 10_000)]
        as "the creature's retail ability (Jabbithole, Abilities tab) with the guessed cooldown"
    },
  )
  assert specials(73_464) == []
    as "a creature the table does not name casts no special"
  let trampler = creature_kind.kind_of(kinds:, creature2_id: 27_687)
  assert trampler.attack_spell4_id == Spell4Id(5649)
    && trampler.attack_interval_ms == 1500
    && trampler.respawn_ms == 60_000
    as "a creature with specials, no auto-attack rows and no kind row takes the default kind's own fields"
}

pub fn a_special_for_a_creature_the_client_lacks_is_refused_test() -> Nil {
  use <- owned_test.run(60_000)
  // The client's Creature2 holds no row 200001 (as content_load_test's refusal of a kind).
  let rule =
    rule_of(row: Row(..special(spell4_id: 55_317), creature_id: 200_001))
  assert string.contains(rule, "Creature2") && string.contains(rule, "200001")
    as "the refusal names the table and the creature"
  assert string.contains(rule, "55317") as "and its spell"
}

pub fn a_special_for_the_default_kind_is_refused_test() -> Nil {
  use <- owned_test.run(60_000)
  let rule = rule_of(row: Row(..special(spell4_id: 55_317), creature_id: 0))
  assert string.contains(rule, "default") && string.contains(rule, "55317")
    as "creature_kind row 0 is the default every creature takes, so every creature would cast it"
}

pub fn a_special_the_client_lacks_is_refused_test() -> Nil {
  use <- owned_test.run(60_000)
  let rule = rule_of(row: special(spell4_id: 5650))
  assert string.contains(rule, "Spell4") && string.contains(rule, "5650")
    as "the client's Spell4 holds no row 5650"
}

pub fn a_cooldown_below_the_strike_deadline_is_refused_test() -> Nil {
  use <- owned_test.run(60_000)
  let deadline = strike_tell.deadline_ms
  let rule =
    rule_of(row: Row(..special(spell4_id: 55_317), cooldown_ms: deadline - 1))
  assert string.contains(rule, int.to_string(deadline - 1))
    && string.contains(rule, int.to_string(deadline))
    as "the refusal names the cooldown and the deadline"
  let assert Ok(_) =
    creature_kind.select(
      boss_rows: [],
      no_strike: set.new(),
      rows: [default_row],
      special_rows: [Row(..special(spell4_id: 55_317), cooldown_ms: deadline)],
      auto_attack_rows: [],
      tables: fixture_tables.shared(),
    )
    as "a cooldown of the deadline itself is taken"
  Nil
}

pub fn a_special_with_a_cast_time_of_0_loads_when_its_plan_reads_it_test() -> Nil {
  use <- owned_test.run(60_000)
  // Each spell has castTime 0 (`table_rows -- Spell4 N`) and a creature the retail record
  // pairs with it (the lowest Creature2 id of the Jabbithole pairing the import reads).
  list.each(
    [
      #(34_262, 4148, "Multiphase, castBarType 1, gos at 200 to 1,600 ms"),
      #(34_252, 35_947, "Multiphase whose first go is at 0"),
      #(70_136, 20_775, "no SpellPhase row: no bar, one go"),
      #(52_150, 17_079, "a channel of eight pulses"),
    ],
    fn(row) {
      let #(spell4_id, creature_id, what) = row
      let assert Ok(_) =
        creature_kind.select(
          boss_rows: [],
          no_strike: set.new(),
          rows: [default_row],
          special_rows: [
            Row(..special(spell4_id:), creature_id:),
          ],
          auto_attack_rows: [],
          tables: fixture_tables.shared(),
        )
        as {
          "Spell4 "
          <> int.to_string(spell4_id)
          <> " ("
          <> what
          <> ") loads for Creature2 "
          <> int.to_string(creature_id)
        }
    },
  )
}

pub fn an_auto_attack_listed_as_a_special_is_refused_for_its_missing_area_row_test() -> Nil {
  use <- owned_test.run(60_000)
  // Spell4 33251, `[AUTO-ATTACK]` Yeti Auto-Attack #1: no cast prerequisite, innate cost or
  // target condition, its damage rows 184751 and 184829 (type 8, phaseFlags -1, no tickTime)
  // carry only the difficulty prerequisites, the plan reads one go at 0 that they name, and
  // spell4AoeTargetConstraintsId is 0 (`table_rows -- Spell4`, `-- Spell4Effects spellId=33251`).
  // Both rows are aimed at the cast's own target (targetFlags 2) and the targeting kind is 1,
  // so it loads as a cast at its target (test 8's table), a cast time of 0 being no reason to
  // refuse it; the area rule it broke is the one that no longer applies.
  assert refused_over(
      tables: fixture_tables.shared(),
      creature_id: 12_212,
      spell4_ids: [33_251],
    )
    == []
    as "a cast time of 0 with no area row, aimed at its target alone, loads"
  // Synthetic: the same spell whose Spell4Base 19252 names the Spell4TargetMechanics row 1
  // (targetType 0, the caster) is cast at no target, so no unit is the one it strikes and the
  // missing area is the rule it breaks, by name.
  let by_name =
    refused_when(spell4_id: 33_251, table: "Spell4Base", id: 19_252, cells: [
      #("spell4TargetMechanicId", Integer(1)),
    ])
  assert by_name
    == "the special Spell4 33251 of Creature2 12212 is refused: Spell4 33251 has no area row (spell4AoeTargetConstraintsId 0), so its telegraph selects nobody, and it is not aimed at its cast's own target alone: its Spell4TargetMechanics targetType is 0, not 1 (the cast at its target)"
    as "a spell of kind 0 with no area row is still refused by name"
}

/// The cast of the one special of Rootbrute Grimspore (Creature2 12212) with the Spell4, as the
/// fixture's rows load it into a spawn.
fn cast_of_special(spell4_id spell4_id: Int) -> creature_combat.Cast {
  let assert [loaded] =
    spawn_support.special_creature(number: 1, creature_id: 12_212, spell4_id:).combat.specials
    as "the kind lists the one special and the spawn carries it"
  loaded.attack.cast
}

pub fn a_special_with_no_area_row_aimed_only_at_the_casts_target_loads_as_an_aimed_cast_test() -> Nil {
  use <- owned_test.run(60_000)
  // Each spell has spell4AoeTargetConstraintsId 0 and every row but its delay rows at
  // targetFlags 2, and its Spell4Base names the Spell4TargetMechanics row 3 (targetType 1, the
  // cast at its target); the client never reads targetFlags, so the aim is a marked guess
  // (`table_rows -- Spell4Effects spellId=N`, `-- Spell4Base`, `-- Spell4TargetMechanics`).
  list.each(
    [
      #(
        57_627,
        1000,
        "Stemdragon Stun: damage 137743 and Stun 138106, range 25",
      ),
      #(57_057, 2250, "Snoglug Drag: damage, forced move and state rows"),
      #(
        79_582,
        0,
        "Gribbon Auto-Attack: damage 209642 and state 209644, a cast time of 0",
      ),
    ],
    fn(row) {
      let #(spell4_id, cast_ms, what) = row
      assert refused_over(
          tables: fixture_tables.shared(),
          creature_id: 12_212,
          spell4_ids: [spell4_id],
        )
        == []
        as {
          "Spell4 " <> int.to_string(spell4_id) <> " (" <> what <> ") loads"
        }
      let assert creature_combat.TargetAlone(cast_ms: loaded_cast_ms, ..) =
        cast_of_special(spell4_id:)
        as {
          "Spell4 "
          <> int.to_string(spell4_id)
          <> " loads as a cast at its target"
        }
      assert loaded_cast_ms == cast_ms as "the cast time is the spell's own"
    },
  )
  // Refused by name: the first row or kind the aim breaks. Spell 57627's rows are changed one
  // at a time (the damage row 137743), then its Spell4Base 37194 names
  // other Spell4TargetMechanics rows (id 1: type 0, id 6: type 2, id 17: type 6, id 18: type 7).
  list.each(
    [
      #(
        137_743,
        4,
        "a damage row aimed at foes around the caster (targetFlags 4)",
      ),
      #(137_743, 6, "a damage row aimed at both of them (targetFlags 6)"),
      #(
        137_743,
        1,
        "a damage row aimed at the caster alone (targetFlags 1 beside the state row's 2)",
      ),
    ],
    fn(row) {
      let #(effect_id, flags, what) = row
      let rule =
        refused_when(
          spell4_id: 57_627,
          table: "Spell4Effects",
          id: effect_id,
          cells: [
            #("targetFlags", Integer(flags)),
          ],
        )
      assert string.contains(
          rule,
          "Spell4 57627 has no area row (spell4AoeTargetConstraintsId 0)",
        )
        && string.contains(
          rule,
          "Spell4Effects "
            <> int.to_string(effect_id)
            <> " has targetFlags "
            <> int.to_string(flags)
            <> ", not 2",
        )
        as { what <> " is refused naming the row: " <> rule }
    },
  )
  list.each([#(1, 0), #(6, 2), #(17, 6), #(18, 7)], fn(mechanic) {
    let #(mechanic_id, target_type) = mechanic
    let rule =
      refused_when(spell4_id: 57_627, table: "Spell4Base", id: 37_194, cells: [
        #("spell4TargetMechanicId", Integer(mechanic_id)),
      ])
    assert string.contains(
      rule,
      "its Spell4TargetMechanics targetType is "
        <> int.to_string(target_type)
        <> ", not 1",
    )
      as {
        "a cast of targeting kind "
        <> int.to_string(target_type)
        <> " is refused naming the kind: "
        <> rule
      }
  })
  // Spell 42588 (Malgrave Small Dust Storm): every row at targetFlags 2 and kind 1 like the
  // rest, but Spell4Telegraph 6458 draws one telegraph for it, which the load does not place.
  let rule = rule_of(row: special(spell4_id: 42_588))
  assert string.contains(rule, "Spell4 42588 has no area row")
    && string.contains(rule, "Spell4Telegraph 6458")
    as { "spell 42588 is refused naming its telegraph: " <> rule }
}

pub fn a_channeled_cast_that_ends_after_its_last_pulse_stays_refused_test() -> Nil {
  use <- owned_test.run(60_000)
  // Synthetic, a cell of Spell4 52150's row: pulses at 250 ms steps end at 2,500, 100 ms before
  // a channelMaxTime of 2,600, where the client's cast ends; the round writes its 0x7fe after
  // the last go and has no later finish.
  let late_finish =
    refused_when(spell4_id: 52_150, table: "Spell4", id: 52_150, cells: [
      #("channelMaxTime", Integer(2600)),
    ])
  assert string.contains(late_finish, "52150")
    && string.contains(late_finish, "2600")
    && string.contains(late_finish, "2500")
    as "the refusal names the spell, the channelMaxTime and the last pulse"
}

pub fn a_channel_the_creatures_round_cannot_carry_is_refused_by_name_test() -> Nil {
  use <- owned_test.run(60_000)
  // Spell4 47977, Forge Lava: castMethod 3 (ChanneledField). The client keeps a channel record
  // for it (`0x14055e180`) that the plan does not read, so its go count is not settled.
  let field = rule_of(row: special(spell4_id: 47_977))
  assert string.contains(field, "47977")
    && string.contains(field, "ChanneledField")
    as "the refusal names the spell and the method"
  // A channelMaxTime of 100 is before the first pulse at 250: the channel has no pulse, so the
  // refusal is the missing go, not a last pulse at 0.
  let no_pulse =
    refused_when(spell4_id: 52_150, table: "Spell4", id: 52_150, cells: [
      #("channelMaxTime", Integer(100)),
    ])
  assert string.contains(no_pulse, "has no go time")
    && !string.contains(no_pulse, "last pulse")
    as "a channel with no pulse is refused for having no go"
}

pub fn a_spell_with_another_effect_type_is_refused_naming_it_test() -> Nil {
  use <- owned_test.run(60_000)
  let rule = rule_of(row: special(spell4_id: 42_764))
  assert string.contains(rule, "type 17") && string.contains(rule, "97539")
    as "Spell4Effects 97539 is the first row of Spell4 42764 that is neither damage (8) nor NpcExecutionDelay (35): type 17"
}

/// The special of Rootbrute Grimspore (Creature2 12212) with the Spell4, as the fixture's rows
/// load it: its gos' times and what each strikes with, and its hold.
fn loaded_special(
  spell4_id spell4_id: Int,
) -> #(List(#(Int, option.Option(List(Int)))), Int) {
  let assert [loaded] =
    spawn_support.special_creature(number: 1, creature_id: 12_212, spell4_id:).combat.specials
    as "the kind lists the one special and the spawn carries it"
  let assert creature_combat.Charged(gos:, hold_ms:, ..) = loaded.attack.cast
    as "the spell is a charge"
  #(
    list.map(gos, fn(go) {
      #(
        go.at_ms,
        option.map(go.strike, fn(strike) { strike.spell4_effects_ids }),
      )
    }),
    hold_ms,
  )
}

pub fn a_cast_with_two_damage_gos_loads_and_holds_after_its_last_go_test() -> Nil {
  use <- owned_test.run(60_000)
  // Spell4Effects 132757 (damage, phaseFlags 6) names gos 1 and 2 of Ice Breath's four; the delay
  // row 132758 (NpcExecutionDelay, 500 ms, phaseFlags 0xffff0008) names the last, go 3
  // (`table_rows -- Spell4Effects spellId=55635`, `-- SpellPhase spell4IdOwner=55635`).
  let assert Ok(_) =
    creature_kind.select(
      boss_rows: [],
      no_strike: set.new(),
      rows: [default_row],
      special_rows: [special(spell4_id: 55_635)],
      auto_attack_rows: [],
      tables: fixture_tables.shared(),
    )
    as "a cast that strikes at two gos is taken"
  assert loaded_special(spell4_id: 55_635)
    == #(
      [
        #(2600, option.None),
        #(3000, Some([132_757])),
        #(3500, Some([132_757])),
        #(3800, option.None),
      ],
      500,
    )
    as "the damage row strikes at gos 1 and 2, and the creature holds 500 ms after go 3"
}

/// The blows of the one special of Rootbrute Grimspore (Creature2 12212) with the Spell4, as the
/// load builds it and `values_of` works them out.
fn blows_of_special(spell4_id spell4_id: Int) -> List(hit.Blow) {
  let spawn =
    spawn_support.special_creature(number: 1, creature_id: 12_212, spell4_id:)
  let assert [special] =
    spawn.values_of(
      spawn:,
      properties: unit_properties.of_creature(
        bases: spawn.bases,
        level: spawn.level,
      ),
    ).combat.specials
    as "the kind lists the one special and the spawn carries it"
  special.attack.offence.blows
}

pub fn a_special_reading_a_target_vital_loads_and_its_blow_waits_for_the_struck_unit_test() -> Nil {
  use <- owned_test.run(60_000)
  // Spell4 41004: damage row 91684 (damage type 3, type 7 x 0.4: the target's maximum health) and a
  // state row 138608 (`table_rows -- Spell4Effects spellId=41004`). The kind load takes it, and its
  // blow holds the amount the struck unit's vitals complete (`hit.ByTarget`), not a whole number.
  // Spell4 55632 (Claw Slam) has no parameter of the target's, so its blow is worked at load.
  assert refused_over(
      tables: fixture_tables.shared(),
      creature_id: 12_212,
      spell4_ids: [41_004],
    )
    == []
    as "the kind load takes Spell4 41004, whose damage row reads the target's maximum health"
  assert list.map(blows_of_special(spell4_id: 41_004), fn(blow) {
      #(blow.spell4_effects_id, blow.damage_type, is_by_target(blow.damage))
    })
    == [#(91_684, 3, True)]
    as "the blow of row 91684 waits for the struck unit's vitals"
  assert list.map(blows_of_special(spell4_id: 55_632), fn(blow) {
      #(blow.spell4_effects_id, is_by_target(blow.damage))
    })
    == [#(132_749, False)]
    as "a row with no target vital keeps the amount worked at load"
}

fn is_by_target(amount amount: hit.Amount) -> Bool {
  case amount {
    hit.ByTarget(..) -> True
    hit.Worked(..) -> False
  }
}

pub fn a_cast_that_strikes_before_its_last_go_loads_test() -> Nil {
  use <- owned_test.run(60_000)
  // Claw Slam 55632: Spell4Effects 132749 (damage, phaseFlags 1) names go 0 of two; the delay
  // row 132750 (NpcExecutionDelay, 1,000 ms, phaseFlags 0xffff0002) names go 1, the last
  // (`table_rows -- Spell4Effects spellId=55632`, `-- SpellPhase spell4IdOwner=55632`).
  let assert Ok(_) =
    creature_kind.select(
      boss_rows: [],
      no_strike: set.new(),
      rows: [default_row],
      special_rows: [special(spell4_id: 55_632)],
      auto_attack_rows: [],
      tables: fixture_tables.shared(),
    )
    as "a cast that strikes before its last go is taken"
  assert loaded_special(spell4_id: 55_632)
    == #([#(2900, Some([132_749])), #(3300, option.None)], 1000)
    as "the blow lands at go 0 and the hold follows go 1"
}

pub fn a_special_the_go_rule_hid_is_refused_for_its_own_row_test() -> Nil {
  use <- owned_test.run(60_000)
  // Spell4 54675 strikes at go 2 of 4 (Spell4Effects 159798, phaseFlags 4) and holds another
  // row, 129708, of effect type 4 (crowd control, 1,500 ms), which the load carries onto the
  // player. With the row's durationTime changed to 0 the load refuses the cast for that row.
  let rule =
    refused_when(spell4_id: 54_675, table: "Spell4Effects", id: 129_708, cells: [
      #("durationTime", Integer(0)),
    ])
  assert string.contains(rule, "129708")
    && string.contains(rule, "durationTime is 0")
    as "the refusal names the crowd-control row and its durationTime"
  assert !string.contains(rule, "last go")
    as "and no go: the cast's gos are no reason to refuse it"
}

pub fn a_special_none_of_whose_strike_gos_has_a_hit_row_drawn_is_refused_by_name_test() -> Nil {
  use <- owned_test.run(60_000)
  // Spell4 47746 is not Multiphase: its one go falls at its cast time, 2,500 ms, and its one
  // hit row, 5529 (phaseFlags -1), ends at 2,000 ms, so no hit row is drawn at the one go its
  // damage row 112217 names (`table_rows -- Spell4Effects spellId=47746`, `-- TelegraphDamage
  // 5529`): the cast strikes nobody, whatever creature casts it.
  let rule = rule_of(row: special(spell4_id: 47_746))
  assert string.contains(rule, "47746")
    && string.contains(rule, "strikes nobody")
    as "the refusal names the spell and says no strike go can strike"
}

pub fn a_special_whose_only_shaped_go_moves_the_creature_strikes_nobody_test() -> Nil {
  use <- owned_test.run(60_000)
  // Synthetic: Spell4 35556's damage rows name gos 2, 3 and 4 and its move row 71867 names go 1
  // (`table_rows -- Spell4Effects spellId=35556`). Its three hit rows drawn at go 1 alone leave no
  // damage a shape, and a go that only moves the creature strikes nobody.
  let rule = {
    use tables <- fixture_tables.changes(
      edits: list.map([624, 625, 626], fn(id) {
        #("TelegraphDamage", id, [#("phaseFlags", Integer(2))])
      }),
    )
    rule_on(tables:, row: special(spell4_id: 35_556))
  }
  assert string.contains(rule, "35556")
    && string.contains(rule, "strikes nobody")
    as "the refusal names the spell and says no strike go can strike"
}

pub fn a_special_with_some_strike_gos_that_can_never_strike_loads_and_strikes_at_its_drawn_gos_test() -> Nil {
  use <- owned_test.run(60_000)
  // Spell4 80315: gos at 0 and 750 ms (SpellPhase rows 21538 and 21539); its one damage row,
  // 212555 (phaseFlags -1), names both. Its one hit row, 15196, names go 1 alone
  // (`table_rows -- Spell4Effects spellId=80315`, `-- TelegraphDamage 15196`), so go 0 has no hit
  // row and can never strike; go 1 does (the server's choice, per go).
  let assert Ok(_) =
    creature_kind.select(
      boss_rows: [],
      no_strike: set.new(),
      rows: [default_row],
      special_rows: [special(spell4_id: 80_315)],
      auto_attack_rows: [],
      tables: fixture_tables.shared(),
    )
    as "a cast with a strike go that can strike is taken"
  assert loaded_special(spell4_id: 80_315)
    == #([#(0, option.None), #(750, Some([212_555]))], 0)
    as "nobody is struck at go 0 and the blow lands at go 1"
}

pub fn a_delay_row_behind_a_prerequisite_is_refused_test() -> Nil {
  use <- owned_test.run(60_000)
  // Synthetic: the client's Spell4Effects 131968 has no prerequisite; the load reads none
  // for a delay row, so a row behind one would hold without it.
  let assert [Refusal(table: "creature_special", row: RowId(12_212), rule:)] = {
    use tables <- fixture_tables.changed(
      table: "Spell4Effects",
      id: 131_968,
      with: [#("prerequisiteIdCasterApply", Integer(30_526))],
    )
    let assert Error(refusals) =
      creature_kind.select(
        boss_rows: [],
        no_strike: set.new(),
        rows: [default_row],
        special_rows: [special(spell4_id: 55_317)],
        auto_attack_rows: [],
        tables:,
      )
      as "the delay row's prerequisite is refused"
    refusals
  }
  assert string.contains(rule, "131968") && string.contains(rule, "30526")
    as "the refusal names the row and its prerequisite"
}

/// The one refusal of Earthen Roar (Spell4 55317) as a special of Rootbrute Grimspore when
/// the client's row `id` of `table` holds `cells` in place of its own.
fn roar_refused_when(
  table table: String,
  id id: Int,
  cells cells: List(#(String, planted_table.Cell)),
) -> String {
  refused_when(spell4_id: 55_317, table:, id:, cells:)
}

/// The one refusal of the special `spell4_id` of Rootbrute Grimspore when the client's row `id`
/// of `table` holds `cells` in place of its own.
fn refused_when(
  spell4_id spell4_id: Int,
  table table: String,
  id id: Int,
  cells cells: List(#(String, planted_table.Cell)),
) -> String {
  use tables <- fixture_tables.changed(table:, id:, with: cells)
  let assert Error([
    Refusal(table: "creature_special", row: RowId(12_212), rule:),
  ]) =
    creature_kind.select(
      boss_rows: [],
      no_strike: set.new(),
      rows: [default_row],
      special_rows: [special(spell4_id:)],
      auto_attack_rows: [],
      tables:,
    )
    as "the changed row is refused by the special's own check"
  rule
}

pub fn a_target_conditions_row_that_masks_no_state_loads_the_special_test() -> Nil {
  use <- owned_test.run(60_000)
  // Synthetic: Earthen Roar (Spell4 55317) names no target conditions row, so its
  // spell4CCConditionsIdTarget is changed to 2, a row of the client's Spell4CCConditions whose
  // ccStateMask is 0 (`table_rows -- Spell4CCConditions`). The client's check of a target
  // (`CheckSpellCCConditions`, `0x1403b2c40`) tests a state only where the mask has its bit, so
  // a row that masks nothing refuses no target, and the special loads.
  let assert Ok(row) =
    spell4_cc_conditions.get(
      tables: fixture_tables.shared(),
      id: Spell4CCConditionsId(2),
    )
    as "the client's Spell4CCConditions table holds row 2"
  assert row.cc_state_mask == 0 as "row 2 masks no state"
  use tables <- fixture_tables.changed(table: "Spell4", id: 55_317, with: [
    #("spell4CCConditionsIdTarget", Integer(2)),
  ])
  let assert Ok(kinds) =
    creature_kind.taken(
      boss_rows: [],
      no_strike: set.new(),
      rows: [default_row],
      special_rows: [special(spell4_id: 55_317)],
      auto_attack_rows: [],
      tables:,
    )
    as "the default row is taken"
  assert creature_kind.kind_of(kinds:, creature2_id: 12_212).specials
    == [creature_special.ordinary(spell4_id: 55_317, cooldown_ms: 10_000)]
    as "a target row that masks no state leaves the special loaded"
  assert refused_over(tables:, creature_id: 12_212, spell4_ids: [55_317]) == []
    as "the load refuses nothing of the special"
}

/// The no-area refusal is a rule of its own (`creature_attack`'s sentence): a cast with no area
/// row that is not aimed at its own target alone stays refused, and the other refusals of the
/// area row are unchanged by the lift.
pub fn a_refused_area_row_special_other_than_the_no_area_case_stays_refused_test() -> Nil {
  use <- owned_test.run(60_000)
  // Spell4 55317 (Earthen Roar): damage row 131967 is targetFlags 4, so with no area row the
  // refusal names that row (Spell4Effects 131967, targetFlags 4).
  let no_area_with_row =
    roar_refused_when(table: "Spell4", id: 55_317, cells: [
      #("spell4AoeTargetConstraintsId", Integer(0)),
    ])
  assert string.contains(
      no_area_with_row,
      "has no area row (spell4AoeTargetConstraintsId 0)",
    )
    && string.contains(
      no_area_with_row,
      "Spell4Effects 131967 has targetFlags 4, not 2",
    )
    as "a roar with no area row stays refused, naming the row that aims at foes around the caster"
}

pub fn the_refusals_each_name_what_the_changed_row_of_earthen_roar_breaks_test() -> Nil {
  use <- owned_test.run(60_000)
  // Synthetic: each change is one cell of a real row of Spell4 55317 (Spell4Effects 131967
  // and 131968, SpellPhase 11192), which the client holds as the other tests read it.
  let masked =
    roar_refused_when(table: "Spell4", id: 55_317, cells: [
      #("spell4CCConditionsIdTarget", Integer(1)),
    ])
  assert string.contains(masked, "target conditions row 1")
    as "a target state the cast needs is one no special reads"
  assert string.contains(masked, "ccStateMask 218960739")
    as "the sentence gives the row's mask: Spell4CCConditions 1 masks 13 states"
  let lacking =
    roar_refused_when(table: "Spell4", id: 55_317, cells: [
      #("spell4CCConditionsIdTarget", Integer(99)),
    ])
  assert string.contains(lacking, "target conditions row 99")
    && string.contains(lacking, "does not hold")
    as "a target row the client's table lacks (it holds 12 rows, none of id 99) is refused by its id"
  assert string.contains(
    roar_refused_when(table: "Spell4", id: 55_317, cells: [
      #("spell4AoeTargetConstraintsId", Integer(0)),
    ]),
    "no area row",
  )
    as "a cast with no area selects nobody"
  // Row a_refused_area_row_special_other_than_the_no_area_case_stays_refused_test: a roar whose
  // area row is kept still names its own area refusal, not the no-area sentence.
  assert !string.contains(
    roar_refused_when(table: "Spell4", id: 55_317, cells: [
      #("spell4CCConditionsIdTarget", Integer(99)),
    ]),
    "has no area row",
  )
    as "a refusal other than the no-area case does not say the area row is missing"
  assert string.contains(
    roar_refused_when(table: "Spell4Effects", id: 131_967, cells: [
      #("phaseFlags", Integer(0)),
    ]),
    "no damage or state row",
  )
    as "a damage row that names no go strikes nobody"
  assert string.contains(
    roar_refused_when(table: "SpellPhase", id: 11_192, cells: [
      #("phaseDelay", Integer(0)),
    ]),
    "no damage or state row",
  )
    as "the plan drops a later phase with no delay (spell_plan phases_by_owner), so the damage row's go 1 is gone"
  assert string.contains(
    roar_refused_when(table: "Spell4Effects", id: 131_968, cells: [
      #("targetFlags", Integer(2)),
    ]),
    "does not apply",
  )
    as "a delay row aimed at the target is one the plan leaves out"
  assert string.contains(
    roar_refused_when(table: "Spell4Effects", id: 131_968, cells: [
      #("phaseFlags", Integer(-1)),
    ]),
    "names go 0 and go 1, and the creature's hold follows the cast's last go, go 1, alone",
  )
    as "a delay row in every phase names a go before the last"
  assert string.contains(
    refused_when(spell4_id: 55_635, table: "Spell4Effects", id: 132_758, cells: [
      #("phaseFlags", Integer(4)),
    ]),
    "names go 2, and the creature's hold follows the cast's last go, go 3, alone",
  )
    as "Ice Breath's delay row moved to go 2 names a go before its last, go 3"
}

pub fn a_special_reading_technology_magic_or_stamina_is_taken_at_the_special_load_test() -> Nil {
  use <- owned_test.run(60_000)
  // Synthetic: Earthen Roar's damage row 131967 reads Strength (1) and Assault Power (12).
  // `0x140566d40` sums parameter x stat for the types 2 (Dexterity), 3 (Technology), 4 (Magic),
  // 5 (Wisdom) and 11 (Stamina) too, for a creature as for a player, so the special is
  // taken with its first parameter moved to each; type 8, the caster's maximum health, is a
  // vital the creature's formula does not read, and the load refuses it with the row.
  list.each([2, 3, 4, 5, 11], fn(kind) {
    use tables <- fixture_tables.changed(
      table: "Spell4Effects",
      id: 131_967,
      with: [#("parameterType00", Integer(kind))],
    )
    let assert Ok(kinds) =
      creature_kind.taken(
        boss_rows: [],
        no_strike: set.new(),
        rows: [default_row],
        special_rows: [special(spell4_id: 55_317)],
        auto_attack_rows: [],
        tables:,
      )
      as "the default row is taken"
    assert creature_kind.kind_of(kinds:, creature2_id: 12_212).specials
      == [creature_special.ordinary(spell4_id: 55_317, cooldown_ms: 10_000)]
      as {
        "Earthen Roar is taken with parameter type "
        <> int.to_string(kind)
        <> " in its damage row"
      }
  })
  let rule =
    roar_refused_when(table: "Spell4Effects", id: 131_967, cells: [
      #("parameterType00", Integer(8)),
    ])
  assert string.contains(rule, "131967")
    && string.contains(rule, "parameter type 8")
    as "a vital kind of the caster is refused with its row and the parameter"
}

pub fn the_kinds_taken_keep_the_specials_the_load_takes_beside_a_refusal_test() -> Nil {
  use <- owned_test.run(60_000)
  let rows = [
    special(spell4_id: 55_317),
    Row(..special(spell4_id: 42_588), creature_id: 13_118),
  ]
  let assert Ok(kinds) =
    creature_kind.taken(
      boss_rows: [],
      no_strike: set.new(),
      rows: [default_row],
      special_rows: rows,
      auto_attack_rows: [],
      tables: fixture_tables.shared(),
    )
    as "the default row is taken"
  assert creature_kind.kind_of(kinds:, creature2_id: 12_212).specials
    == [creature_special.ordinary(spell4_id: 55_317, cooldown_ms: 10_000)]
    as "the row the load takes keeps its special"
  assert creature_kind.kind_of(kinds:, creature2_id: 13_118).specials == []
    as "the refused row leaves none"
}

pub fn every_refused_special_is_collected_test() -> Nil {
  use <- owned_test.run(60_000)
  let refusals =
    refused(rows: [
      Row(..special(spell4_id: 55_317), creature_id: 0),
      Row(..special(spell4_id: 42_588), creature_id: 13_118),
      Row(..special(spell4_id: 5650), creature_id: 13_549),
    ])
  assert list.map(refusals, fn(refusal) { refusal.row })
    == [RowId(0), RowId(13_118), RowId(13_549)]
    as "each bad row beside its neighbours, as the other tables' refusals are"
}

pub fn the_order_and_target_row_lifts_load_63569_70256_and_55846_test() -> Nil {
  use <- owned_test.run(60_000)
  // Spell4 63569: castTime 160, Spell4AoeTargetConstraints 541 (360 degrees, 1 unit, 0 to 70
  // m, targetSelection 3, Random), no Spell4Telegraph row, no target conditions. 70256 (area
  // row 580, Random) names TelegraphDamage 11230 (tt 2, flags 0: it follows its target) and
  // 55846 (area row 116, Closest) 7874 (tt 2, 0x905000: fixed at it). 46696 names 14428 (tt 4,
  // each struck unit) and 39905 a Proxy row (Spell4Effects 90108, effect type 26) beside a
  // target conditions row 2 that masks nothing, which the special's own check refuses before
  // its area is read.
  let charge_of = fn(spell4_id) {
    let spawn =
      spawn_support.special_creature(number: 1, creature_id: 12_212, spell4_id:)
    let assert [loaded] = spawn.combat.specials
      as "the kind lists the one special"
    let assert creature_combat.Charged(area: row, anchor:, ..) =
      loaded.attack.cast
      as "the spell is a charge"
    #(row, anchor)
  }
  let #(row_541, anchor) = charge_of(63_569)
  assert row_541
    == area.Row(
      min_range: 0.0,
      max_range: 70.0,
      degrees: 360.0,
      target_count: 1,
      order: area.Random,
    )
    as "63569 carries the whole of the area row 541"
  assert anchor == area.FollowsCaster
    as "no telegraph row: the hit follows its caster"
  let #(row_580, anchor) = charge_of(70_256)
  assert #(row_580.order, anchor) == #(area.Random, area.FollowsTarget)
  let #(row_116, anchor) = charge_of(55_846)
  assert #(row_116.order, anchor) == #(area.Nearest, area.FixedAtTarget)
  assert string.contains(
    rule_of(row: special(spell4_id: 46_696)),
    "Spell4Effects 113486 has effect type 26",
  )
    as "46696 is a Normal cast, so its damage row 109359 (phaseFlags 30) names its one go; its Proxy row 113486 is then refused before the area is read"
  assert string.contains(
    rule_of(row: special(spell4_id: 39_905)),
    "Spell4Effects 90108 has effect type 26",
  )
    as "its target row 2 masks no state and loads past the target check; its Proxy row is refused before the area is read"
  // No loadable special holds a row on each struck unit, so 55846's row 7874 is changed to tt 4.
  use tables <- fixture_tables.changed(
    table: "TelegraphDamage",
    id: 7874,
    with: [#("targetTypeFlags", Integer(4))],
  )
  assert string.contains(
    rule_on(tables:, row: special(spell4_id: 55_846)),
    "hit telegraph 7874 placed by flags 4, on each unit the strike finds",
  )
    as "a row on each struck unit is refused by its own sentence"
}

/// The refusals of these specials of the creature on the client's own tables.
fn refused_on_the_clients_tables(
  creature_id creature_id: Int,
  spell4_ids spell4_ids: List(Int),
) -> List(String) {
  refused_over(
    tables: client_tables.with_content_tables(),
    creature_id:,
    spell4_ids:,
  )
}

/// The refusals of these specials of the creature over these content tables.
fn refused_over(
  tables tables: table_store.Tables,
  creature_id creature_id: Int,
  spell4_ids spell4_ids: List(Int),
) -> List(String) {
  let rows =
    list.index_map(spell4_ids, fn(spell4_id, index) {
      Row(..special(spell4_id:), creature_id:, order_index: index)
    })
  case
    creature_kind.select(
      boss_rows: [],
      no_strike: set.new(),
      rows: [default_row],
      special_rows: rows,
      auto_attack_rows: [],
      tables:,
    )
  {
    Ok(..) -> []
    Error(refusals) -> list.map(refusals, fn(refusal) { refusal.rule })
  }
}

/// The gos of the special `spell4_id` of the creature `creature_id` over these content tables,
/// each with the blows and the shape it strikes with, or `None` for a go of the cast bar alone.
/// The load must take the pair.
fn strikes_of(
  tables tables: table_store.Tables,
  creature_id creature_id: Int,
  spell4_id spell4_id: Int,
) -> List(option.Option(creature_combat.GoStrike)) {
  let assert Ok(spawn) =
    spawn_support.special_creature_over(
      tables:,
      number: 1,
      creature_id:,
      spell4_id:,
    )
    as {
      "Creature2 "
      <> int.to_string(creature_id)
      <> " takes Spell4 "
      <> int.to_string(spell4_id)
    }
  let assert [loaded] = spawn.combat.specials
    as "the kind lists the one special and the spawn carries it"
  let assert creature_combat.Charged(gos:, ..) = loaded.attack.cast
    as "the spell is a charge"
  list.map(gos, fn(go) { go.strike })
}

/// The load of each pair (Spell4, a Creature2 the retail record pairs with it, the number of gos
/// its damage rows name) over these content tables: the kind load takes the special, the spawn
/// builds it as a charge whose strike gos are that many, each carrying blows and a hit shape;
/// the shape of a spell in `unshaped`, which has no hit row, is its area row. For each pair, the
/// number of gos the plan gives and the number of strike gos.
fn lifted_over(
  tables tables: table_store.Tables,
  pairs pairs: List(#(Int, Int, Int)),
  unshaped unshaped: List(Int),
) -> List(#(Int, Int)) {
  list.map(pairs, fn(pair) {
    let #(spell4_id, creature_id, strike_gos) = pair
    assert refused_over(tables:, creature_id:, spell4_ids: [spell4_id]) == []
      as {
        "the kind load takes Spell4 "
        <> int.to_string(spell4_id)
        <> " for Creature2 "
        <> int.to_string(creature_id)
      }
    let strikes = strikes_of(tables:, creature_id:, spell4_id:)
    let struck =
      list.filter_map(strikes, fn(strike) { option.to_result(strike, Nil) })
    assert list.length(struck) == strike_gos
      as {
        "Spell4 "
        <> int.to_string(spell4_id)
        <> " strikes at the gos its damage rows name, as the measure counts them"
      }
    list.each(struck, fn(strike) {
      assert strike.spell4_effects_ids != []
        as {
          "each strike go of Spell4 "
          <> int.to_string(spell4_id)
          <> " carries blows"
        }
      assert { strike.inside == area.InsideRow }
        == list.contains(unshaped, spell4_id)
        as {
          "each strike go of Spell4 "
          <> int.to_string(spell4_id)
          <> " carries a hit shape, or its area row where the spell has no hit row"
        }
    })
    #(list.length(strikes), list.length(struck))
  })
}

pub fn the_target_row_lift_loads_the_named_specials_and_the_three_it_held_back_test() -> Nil {
  use <- owned_test.run(60_000)
  use <- unitest.tag("world_data")
  use <- whole_data.sweep(needs: [whole_data.client_tables()])
  // The twenty specials the order, shape and placement lifts make loadable, each with the anchor
  // its rows give (`spell_area.area_of_spell`); 63569 has no telegraph row.
  let tables = client_tables.with_content_tables()
  // Retail-record list (the Jabbithole creature pages, Abilities tab, as the import reads
  // them), not values the client's tables derive.
  let following_target = [
    43_989, 46_353, 47_319, 47_518, 47_627, 48_590, 48_591, 61_226, 61_416,
    70_256,
  ]
  let fixed_at_target = [
    39_641, 55_759, 55_760, 55_839, 55_846, 55_847, 55_885, 55_918, 61_275,
  ]
  let anchors = fn(spell4_ids, anchor) {
    list.each(spell4_ids, fn(spell4_id) {
      let assert Ok(Some(spell_area.CreatureArea(anchor: found, ..))) =
        spell_area.area_of_spell(tables:, spell4_id: Spell4Id(spell4_id))
        as { "Spell4 " <> int.to_string(spell4_id) <> " reads" }
      assert found == anchor
        as { "Spell4 " <> int.to_string(spell4_id) <> "'s anchor" }
    })
  }
  anchors(following_target, area.FollowsTarget)
  anchors(fixed_at_target, area.FixedAtTarget)
  assert refused_on_the_clients_tables(
      creature_id: 12_212,
      spell4_ids: list.flatten([[63_569], following_target, fixed_at_target]),
    )
    == []
    as "the twenty load"
  assert refused_on_the_clients_tables(creature_id: 47_430, spell4_ids: [55_846])
    == []
    as "Laser Bolt loads for the Construct of 47430, whose faction keeps it from a fight"
  // Geyser Blast 55840 and 55841 strike at go 0 of two: their one hit row each (7874 and 7875,
  // `table_rows -- TelegraphDamage`) is drawn from the 0x7ff to the last go, so every strike go
  // has its shape.
  list.each([55_840, 55_841], fn(spell4_id) {
    let strikes = strikes_of(tables:, creature_id: 12_212, spell4_id:)
    let shaped =
      list.filter_map(strikes, fn(strike) {
        case strike {
          Some(creature_combat.GoStrike(inside: area.InsideShapes(_), ..)) ->
            Ok(Nil)
          _ -> Error(Nil)
        }
      })
    assert shaped != []
      as { "Spell4 " <> int.to_string(spell4_id) <> " strikes with a shape" }
    assert list.length(shaped)
      == list.length(list.filter(strikes, option.is_some))
      as {
        "each strike go of Spell4 "
        <> int.to_string(spell4_id)
        <> " has its shape"
      }
  })
  // Laser Barrage 41187 strikes at several gos; its damage row 92235 reads parameter type 3
  // (Technology, `table_rows -- Spell4Effects spellId=41187`), which the client sums for a
  // creature caster (`0x140566d40`), so it loads.
  assert refused_over(tables:, creature_id: 12_212, spell4_ids: [41_187]) == []
    as "Laser Barrage loads: a creature's formula reads Technology"
}

pub fn the_multi_hit_lift_loads_the_named_specials_and_leaves_the_rest_refused_by_name_test() -> Nil {
  use <- owned_test.run(60_000)
  use <- unitest.tag("world_data")
  use <- whole_data.sweep(needs: [whole_data.client_tables()])
  // The 63 retail-listed specials that strike at several gos, or before their last go, a
  // creature the retail record pairs each with (the lowest Creature2 id of the Jabbithole
  // pairing the import reads) and the number of gos the measure counts as strike gos (the
  // gos its damage rows name, `~/.genesis-prime/sweep-1106/drawn_at_go.txt`), over the
  // client's own tables. The measure counts 22 that strike at one go and 41 at two or more.
  let tables = client_tables.with_content_tables()
  // Retail-record pairs (the Jabbithole creature pages, Abilities tab), with the strike gos
  // of the measure above; not values the client's tables derive.
  let pairs = [
    #(34_050, 17_908, 3),
    #(34_055, 9598, 3),
    #(34_286, 30_635, 8),
    #(35_487, 30_377, 4),
    #(35_727, 12_930, 4),
    #(39_434, 24_229, 2),
    #(39_943, 24_745, 4),
    #(45_335, 13_639, 2),
    #(45_494, 9593, 5),
    #(45_605, 24_038, 3),
    #(45_746, 24_035, 3),
    #(45_756, 24_035, 7),
    #(45_950, 45_809, 4),
    #(45_951, 45_797, 2),
    #(45_995, 24_266, 4),
    #(46_149, 19_892, 4),
    #(46_692, 9794, 4),
    #(46_933, 9570, 2),
    #(47_033, 9794, 2),
    #(51_329, 20_452, 5),
    #(51_586, 53_175, 4),
    #(52_473, 9606, 5),
    #(52_604, 63_533, 3),
    #(52_658, 21_558, 2),
    #(52_789, 26_193, 3),
    #(53_247, 19_873, 5),
    #(53_272, 2409, 2),
    #(54_241, 12_655, 4),
    #(54_327, 12_925, 5),
    #(54_742, 17_080, 4),
    #(55_185, 14_612, 4),
    #(55_286, 27_449, 1),
    #(55_289, 27_878, 1),
    #(55_290, 30_263, 1),
    #(55_292, 11_071, 1),
    #(55_294, 20_811, 1),
    #(55_302, 25_978, 1),
    #(55_303, 26_362, 1),
    #(55_305, 11_925, 1),
    #(55_306, 30_267, 1),
    #(55_311, 27_876, 1),
    #(55_324, 24_054, 1),
    #(55_366, 12_526, 1),
    #(55_433, 24_140, 1),
    #(55_434, 11_951, 1),
    #(55_439, 24_425, 1),
    #(55_440, 61_523, 1),
    #(55_632, 11_948, 1),
    #(55_635, 11_945, 2),
    #(55_721, 27_451, 1),
    #(55_765, 24_216, 1),
    #(55_766, 11_953, 1),
    #(55_843, 11_910, 1),
    #(56_037, 20_957, 5),
    #(56_425, 20_902, 3),
    #(56_614, 13_008, 3),
    #(57_321, 46_403, 3),
    #(57_350, 38_059, 5),
    #(57_624, 15_263, 5),
    #(65_991, 56_967, 3),
    #(71_293, 26_041, 5),
    #(71_861, 55_000, 1),
    #(72_012, 40_168, 8),
  ]
  let strike_counts =
    list.map(lifted_over(tables:, pairs:, unshaped: []), fn(counts) { counts.1 })
  assert list.length(list.filter(strike_counts, fn(count) { count == 1 })) == 22
    as "22 of the 63 strike at one go"
  assert list.length(list.filter(strike_counts, fn(count) { count > 1 })) == 41
    as "41 strike at two to eight"
  let assert [delay_row] =
    refused_on_the_clients_tables(creature_id: 12_212, spell4_ids: [34_054])
    as "34054 is refused"
  assert string.contains(delay_row, "34054")
    && string.contains(
      delay_row,
      "the creature's hold follows the cast's last go",
    )
    as "34054's delay row names a go before the last"
  // 54675 has a crowd-control row (1,500 ms, carried onto the player) and no area row, every row
  // at targetFlags 2 and its targeting kind 1, so it loads as a cast at its target and is no
  // longer refused for its missing area.
  assert refused_on_the_clients_tables(creature_id: 12_212, spell4_ids: [54_675])
    == []
    as "54675 loads as a cast at its own target"
}

pub fn the_cast_time_0_lift_loads_the_named_specials_on_the_real_tables_test() -> Nil {
  use <- owned_test.run(60_000)
  use <- unitest.tag("world_data")
  use <- whole_data.sweep(needs: [whole_data.client_tables()])
  // The 50 spells of the retail-listed specials with a castTime of 0 that the lift loads, each
  // with the lowest Creature2 id of the Jabbithole pairing the import reads, the number of gos
  // its plan gives and the number of gos its damage rows name at which a hit row is drawn
  // (`table_rows -- SpellPhase spell4IdOwner=N`, `-- Spell4Effects spellId=N`, `--
  // TelegraphDamage`), over the client's own tables. Spell4 72808 takes Creature2 61635: the
  // lowest, 26042, is friendly to both player factions and would not start (both have
  // creature2DifficultyId 5). Its damage row 188167 (phaseFlags 0x7e) names gos 1 to 6, but
  // its hit rows 12150 and 12151 (phaseFlags 0x7c) name gos 2 to 6 and a Multiphase cast
  // compares the phase, so the go at 1,000 ms strikes nobody: 5 of its 7 gos. The counts of
  // 52150 (6) and 72808 (5) rest on `telegraph_window`'s marked guess that a hit row is drawn
  // at a go equal to its end. 52150's hit row
  // 7108 ends at 1,500 ms, so its pulses at 1,750 and 2,000 strike nobody; 48482 and 48497
  // hold a go no hit row is drawn at; 42531 and 42533 name every one of 481 gos (phaseFlags
  // -1). 63724 and 63726 have no hit row and strike inside their area row.
  let tables = client_tables.with_content_tables()
  // Retail-record pairs (the Jabbithole creature pages, Abilities tab), with the gos of the
  // measure above; not values the client's tables derive.
  let pairs = [
    #(33_919, 9573, 5, 5),
    #(34_227, 13_768, 4, 4),
    #(34_252, 26_662, 7, 5),
    #(34_262, 4148, 4, 4),
    #(34_564, 13_759, 5, 3),
    #(35_343, 14_863, 2, 1),
    #(35_963, 13_831, 5, 4),
    #(42_531, 30_635, 481, 481),
    #(42_533, 30_635, 481, 481),
    #(44_634, 51_743, 4, 4),
    #(47_284, 32_858, 10, 10),
    #(47_711, 24_249, 7, 6),
    #(48_482, 17_918, 8, 7),
    #(48_497, 17_918, 8, 7),
    #(48_766, 13_636, 7, 3),
    #(49_888, 17_817, 12, 12),
    #(50_027, 26_419, 5, 3),
    #(50_103, 17_817, 8, 6),
    #(50_317, 49_548, 9, 9),
    #(51_993, 13_728, 9, 8),
    #(52_150, 17_079, 8, 6),
    #(52_235, 13_728, 4, 2),
    #(52_475, 14_863, 3, 1),
    #(52_968, 16_632, 3, 1),
    #(53_415, 24_098, 3, 2),
    #(54_823, 9635, 5, 3),
    #(54_923, 9635, 3, 1),
    #(57_420, 10_440, 4, 1),
    #(58_666, 26_677, 1, 1),
    #(58_775, 32_213, 7, 6),
    #(63_724, 14_612, 1, 1),
    #(63_726, 14_612, 1, 1),
    #(70_015, 24_249, 1, 1),
    #(70_136, 20_775, 1, 1),
    #(70_151, 32_213, 7, 6),
    #(70_152, 32_213, 7, 6),
    #(70_153, 46_462, 7, 6),
    #(70_154, 32_213, 7, 6),
    #(70_412, 41_878, 12, 12),
    #(70_497, 41_877, 5, 3),
    #(70_572, 59_831, 5, 4),
    #(71_203, 30_321, 5, 4),
    #(71_259, 55_000, 6, 5),
    #(71_430, 26_041, 2, 1),
    #(71_903, 26_040, 5, 4),
    #(71_980, 38_207, 5, 4),
    #(72_001, 40_168, 6, 4),
    #(72_036, 48_592, 2, 1),
    #(72_808, 61_635, 7, 5),
    #(73_289, 30_317, 5, 4),
  ]
  let counts =
    lifted_over(
      tables:,
      pairs: list.map(pairs, fn(pair) { #(pair.0, pair.1, pair.3) }),
      unshaped: [63_724, 63_726],
    )
  list.zip(pairs, counts)
  |> list.each(fn(found) {
    let #(#(spell4_id, _, go_count, _), #(planned_gos, _)) = found
    assert planned_gos == go_count
      as {
        "Spell4 "
        <> int.to_string(spell4_id)
        <> " is cast as a charge with the gos of its plan"
      }
  })
  assert list.length(pairs) == 50 as "50 spells"
  assert list.length(list.filter(pairs, fn(pair) { pair.2 == 1 })) == 5
    as "5 of them have one go"
}

/// Whether each go of Spell4 52150 (Creature2 17079) strikes, over the fixture's rows with
/// these cells changed, each change as a table, an id and the cells.
fn strike_gos_of_suppressing_fire(
  changes changes: List(#(String, Int, List(#(String, planted_table.Cell)))),
) -> List(Bool) {
  use tables <- fixture_tables.changes(edits: changes)
  strikes_of(
    tables: character_tables.content_over(tables),
    creature_id: 17_079,
    spell4_id: 52_150,
  )
  |> list.map(option.is_some)
}

pub fn a_channel_special_strikes_at_the_gos_its_phaseflags_1_damage_row_names_in_a_channel_without_bit_1_test() -> Nil {
  use <- owned_test.run(60_000)
  // Spell4 52150 (Creature2 17079, 8 pulses 250 ms apart, spellChannelFlags 0) holds damage
  // row 123152 (phaseFlags -1, no tickTime) and the hit row 7108, drawn from 0 to 1,500 ms, so
  // the pulses at 1,750 and 2,000 strike nobody (`spawn_test`: six strike gos of eight). The
  // phaseFlags 1 cases edit the real row (synthetic).
  let first_six = [True, True, True, True, True, True, False, False]
  let first_only = [True, False, False, False, False, False, False, False]
  let damage_row_to_1 = #("Spell4Effects", 123_152, [
    #("phaseFlags", Integer(1)),
  ])
  let cases = [
    #("the row names every pulse as the client holds it", [], first_six),
    #(
      "a phaseFlags 1 row of a channel without bit 1 names every pulse",
      [damage_row_to_1],
      first_six,
    ),
    #(
      "with spellChannelFlags bit 1 a phaseFlags 1 row names the first pulse alone; the hit row 7108 (phaseFlags -1) still has its shape at every go, so only the row's phase decides",
      [
        damage_row_to_1,
        #("Spell4", 52_150, [#("spellChannelFlags", Integer(1))]),
      ],
      first_only,
    ),
  ]
  list.each(cases, fn(found) {
    let #(reason, changes, expected) = found
    assert strike_gos_of_suppressing_fire(changes:) == expected as reason
  })
}

/// The gos of the special over the client's content tables that strike, each as the load built it.
fn struck_gos_of(spell4_id spell4_id: Int) -> List(creature_combat.GoStrike) {
  assert refused_on_the_clients_tables(creature_id: 12_212, spell4_ids: [
      spell4_id,
    ])
    == []
    as { "the kind load takes Spell4 " <> int.to_string(spell4_id) }
  strikes_of(
    tables: client_tables.with_content_tables(),
    creature_id: 12_212,
    spell4_id:,
  )
  |> list.filter_map(fn(strike) { option.to_result(strike, Nil) })
}

pub fn a_special_with_a_timed_state_row_aimed_at_a_foe_loads_with_its_state_on_the_go_test() -> Nil {
  use <- owned_test.run(60_000)
  use <- unitest.guard(client_tables.present())
  // Spell4 71531: damage row 183538 and a Stun row 183539 (CCStateSet, targetFlags 6, 3,500 ms,
  // no flags, delay or prerequisite), both with phaseFlags -1, so in the cast's one go
  // (`table_rows -- Spell4Effects spellId=71531`).
  let assert [strike] = struck_gos_of(spell4_id: 71_531)
    as "the cast strikes at one go"
  assert strike.spell4_effects_ids == [183_538]
    as "the strike keeps the damage row"
  assert strike.states
    == [
      creature_combat.GoState(
        keeps_full_length: False,
        effect_id: 183_539,
        row: crowd_control.Row(
          state: crowd_control_state.Stun,
          delay_ms: 0,
          lasts: lasts.For(duration_ms: 3500),
          armor_removed: 0,
        ),
      ),
    ]
    as "the strike names the state row beside the damage row"
}

/// The edits that turn the damage row 123152 of Spell4 52150 (Creature2 17079) into a Knockdown
/// row: effectType 4, aimed at a foe, 2,000 ms, no delay, no flags. The special then has no
/// damage row; its strike rows are the state row alone (synthetic: the real spell with a changed
/// row, because none of the loadable retail specials has a state and no damage row).
fn damage_row_made_a_knockdown() -> List(
  #(String, Int, List(#(String, planted_table.Cell))),
) {
  [
    #("Spell4Effects", 123_152, [
      #("effectType", Integer(4)),
      #("targetFlags", Integer(4)),
      #("dataBits00", Integer(8)),
      #("durationTime", Integer(2000)),
      #("delayTime", Integer(0)),
      #("flags", Integer(0)),
      #("dataBits02", Integer(0)),
      #("dataBits03", Integer(0)),
    ]),
  ]
}

pub fn a_special_whose_only_strike_row_is_a_state_still_has_a_strike_go_test() -> Nil {
  use <- owned_test.run(60_000)
  use tables <- fixture_tables.changes(edits: damage_row_made_a_knockdown())
  assert refused_over(
      tables: character_tables.content_over(tables),
      creature_id: 17_079,
      spell4_ids: [52_150],
    )
    == []
    as "the load takes a special whose only strike row is a state: the damage-and-delay-only check does not refuse it"
}

pub fn a_state_row_whose_data_bits_02_has_flag_2_is_told_as_keeping_its_full_length_test() -> Nil {
  use <- owned_test.run(60_000)
  let edits =
    list.map(damage_row_made_a_knockdown(), fn(edit) {
      let #(table, id, cells) = edit
      #(table, id, [
        #("dataBits02", Integer(2)),
        ..list.filter(cells, fn(cell) { cell.0 != "dataBits02" })
      ])
    })
  use tables <- fixture_tables.changes(edits:)
  let flags =
    strikes_of(
      tables: character_tables.content_over(tables),
      creature_id: 17_079,
      spell4_id: 52_150,
    )
    |> list.filter_map(fn(strike) { option.to_result(strike, Nil) })
    |> list.flat_map(fn(strike) { strike.states })
    |> list.map(fn(state) { state.keeps_full_length })
  assert flags != [] && list.all(flags, fn(flag) { flag })
    as "each state row of the changed spell names the flag, which the client reads as the full durationTime (CCStateSetEffectLifetime)"
}

pub fn a_go_with_states_and_no_damage_row_still_strikes_test() -> Nil {
  use <- owned_test.run(60_000)
  use tables <- fixture_tables.changes(edits: damage_row_made_a_knockdown())
  let strikes =
    strikes_of(
      tables: character_tables.content_over(tables),
      creature_id: 17_079,
      spell4_id: 52_150,
    )
  assert list.map(strikes, option.is_some)
    == [True, True, True, True, True, True, False, False]
    as "the six gos the hit row 7108 draws strike, as with the damage row"
  assert list.filter_map(strikes, fn(strike) { option.to_result(strike, Nil) })
    |> list.map(fn(strike) {
      #(
        strike.spell4_effects_ids,
        list.map(strike.states, fn(state) { state.effect_id }),
      )
    })
    == list.repeat(#([], [123_152]), 6)
    as "each strike go carries no blow and the one state row"
}

pub fn a_forced_move_row_on_a_player_carries_no_throw_test() -> Nil {
  use <- owned_test.run(60_000)
  use <- unitest.guard(client_tables.present())
  // Spell4 49813 holds row 118256, effectType 3 (a forced move), targetFlags 4 (a foe), no delay
  // and no prerequisite, named by go 1 (phaseFlags -65534), beside the damage row 118258
  // (`table_rows -- Spell4Effects spellId=49813`). The client has a forced move for a player
  // only as the server's own throw (`Spell4Effects.effectType.3.player`), which this load does
  // not build: the row is skipped, so the strike carries no state and no throw for it.
  let tables = client_tables.with_content_tables()
  assert creature_attack.states_named(
      reading: creature_attack.Ordinary,
      tables:,
      spell4_id: 49_813,
      go: 1,
    )
    == Ok([])
    as "the move row aimed at a foe adds no state to its go"
  let strikes =
    strikes_of(tables:, creature_id: 12_212, spell4_id: 49_813)
    |> list.filter_map(fn(strike) { option.to_result(strike, Nil) })
  assert list.all(strikes, fn(strike) { strike.states == [] })
    as "no strike carries a state for the move row"
  assert list.any(strikes, fn(strike) {
    list.contains(strike.spell4_effects_ids, 118_258)
  })
    as "the strike still carries the damage row beside it"
}

pub fn a_state_or_move_row_the_load_does_not_read_is_refused_naming_it_test() -> Nil {
  use <- owned_test.run(60_000)
  use <- unitest.guard(client_tables.present())
  let tables = client_tables.with_content_tables()
  // One row per decision of the load, each the first refused row of a spell of the retail
  // record's list (the Jabbithole creature pages, Abilities tab) that holds it, as the row's own
  // columns decide it (`table_rows -- Spell4Effects spellId=N`): the spell, the go its phaseFlags
  // name, the row and the refusal.
  let table = [
    // targetFlags 1: aimed at the caster, not at a foe.
    #(63_550, 0, 159_781, creature_attack.StateAimedElsewhere),
    // flags 2: lasts until its cast's effects end.
    #(62_905, 0, 154_870, creature_attack.StateUntilRemoved),
    // prerequisiteIdTargetApply 3773.
    #(25_123, 0, 40_271, creature_attack.StateBehindPrerequisite(3773)),
    // delayTime 1166: the client never applies a state whose go effect has a delay
    // (`opcode.0x87f.effect_delay`).
    #(32_513, 0, 61_366, creature_attack.StateDelayed(1166)),
    // durationTime 0: the client's treatment is a stated gap
    // (`Spell4Effects.effectType.4.zero_duration`).
    #(30_693, 0, 56_250, creature_attack.StateWithoutDuration),
    // state 20 (Tether): no client rule is read for it.
    #(38_250, 0, 81_780, creature_attack.StateNotRead(20)),
  ]
  list.each(table, fn(decision) {
    let #(spell4_id, go, row_id, why) = decision
    assert creature_attack.states_named(
        reading: creature_attack.Ordinary,
        tables:,
        spell4_id:,
        go:,
      )
      == Error(creature_attack.StateRowRefused(spell4_effects_id: row_id, why:))
      as {
        "Spell4 "
        <> int.to_string(spell4_id)
        <> " go "
        <> int.to_string(go)
        <> " refuses row "
        <> int.to_string(row_id)
        <> " for its own reason"
      }
  })
}

/// The refusal of the state row 123152 of Spell4 52150 (`damage_row_made_a_knockdown`) with
/// these cells changed, at its go 0.
fn knockdown_row_refused_with(
  cells cells: List(#(String, planted_table.Cell)),
) -> Result(List(creature_combat.GoState), creature_attack.Unevaluated) {
  let edits =
    list.map(damage_row_made_a_knockdown(), fn(edit) {
      let #(table, id, own) = edit
      #(
        table,
        id,
        list.append(
          cells,
          list.filter(own, fn(cell) {
            !list.any(cells, fn(changed) { changed.0 == cell.0 })
          }),
        ),
      )
    })
  use tables <- fixture_tables.changes(edits:)
  creature_attack.states_named(
    reading: creature_attack.Ordinary,
    tables: character_tables.content_over(tables),
    spell4_id: 52_150,
    go: 0,
  )
}

pub fn a_state_row_of_state_19_is_refused_as_a_state_the_load_does_not_read_test() -> Nil {
  use <- owned_test.run(60_000)
  // No retail row of state 19 (Tether) that a foe-aimed state row could carry has a duration
  // (`table_rows -- Spell4Effects dataBits00=19`: the rows of type 4 all hold durationTime 0), so
  // the knockdown row of the changed Spell4 52150 is given state 19 instead.
  assert knockdown_row_refused_with(cells: [#("dataBits00", Integer(19))])
    == Error(creature_attack.StateRowRefused(
      spell4_effects_id: 123_152,
      why: creature_attack.StateNotRead(19),
    ))
    as "state 19 has no client rule read, as state 20"
}

pub fn a_state_row_aimed_by_a_targetflags_no_aim_reads_is_refused_naming_it_test() -> Nil {
  use <- owned_test.run(60_000)
  // 8 is a value no aim reads (`spell_plan.aim_of` reads 1 to 7); no retail state row has one
  // without bit 1 (`table_rows -- Spell4Effects effectType=4`: 1 to 7 and one row of 9).
  assert knockdown_row_refused_with(cells: [#("targetFlags", Integer(8))])
    == Error(creature_attack.StateRowRefused(
      spell4_effects_id: 123_152,
      why: creature_attack.StateAimNotRead(target_flags: 8),
    ))
    as "a state row with a targetFlags the plan does not read is refused by name, not carried"
}

/// The spells of the client's tables of the class the lift of the state and move rows opens:
/// every effect row is damage (8), delay (35), a state (4) or a move (3), one at least is a
/// state or a move, and each state or move row is aimed at a foe alone (targetFlags without
/// bit 1), behind no prerequisite and with no delay. The class is read from the rows alone
/// (the Map's measure took the retail-listed ones of it, from the Jabbithole creature pages).
fn plain_specials(tables tables: table_store.Tables) -> List(Int) {
  spell_plan.effects_by_spell(tables:)
  |> dict.to_list
  |> list.filter_map(fn(spell) {
    let #(spell4_id, effects) = spell
    let is_plain_row = fn(effect: spell4_effects.Spell4Effects) {
      case effect.effect_type {
        8 | 35 -> True
        4 | 3 ->
          !spell_effect.has_flag(flags: effect.target_flags, bit: 1)
          && effect.delay_time == 0
          && list.all(
            [
              effect.prerequisite_id_caster_apply,
              effect.prerequisite_id_target_apply,
              effect.prerequisite_id_caster_persistence,
              effect.prerequisite_id_target_persistence,
              effect.prerequisite_id_target_suspend,
            ],
            fn(prerequisite_id) { prerequisite_id == 0 },
          )
        _ -> False
      }
    }
    case
      list.all(effects, is_plain_row)
      && list.any(effects, fn(effect) {
        effect.effect_type == 4 || effect.effect_type == 3
      })
    {
      True -> Ok(spell4_id)
      False -> Error(Nil)
    }
  })
  |> list.sort(int.compare)
}

/// Whether the row holds the cause `why` names, read from the row's own columns and the plan's
/// aims (`Spell4Effects.effectType.4`, `Spell4Effects.targetFlags`): the aim a targetFlags does
/// not read, an aim at the caster (a state: aimed at a unit the strike does not name; a move:
/// the creature moves itself, so the move is refused only beside others, targetFlags above 1),
/// a row that holds no move, a move measured from the caster (dataBits05 bit 1) with a
/// distance, a second move of the creature itself in its go, flag 2 of the effect's `flags` on
/// a state, a prerequisite in one of the five columns, a delay, a duration of 0 on a state, or
/// a state the rules do not read.
fn holds_the_cause(
  effect effect: spell4_effects.Spell4Effects,
  why why: creature_attack.StateRefusal,
) -> Bool {
  let is_move = effect.effect_type == 3
  let reaches_caster =
    result.map(spell_plan.aim_of(target_flags: effect.target_flags), fn(aim) {
      spell_plan.reaches_caster(aim:)
    })
  case why {
    creature_attack.StateAimNotRead(target_flags:) ->
      target_flags == effect.target_flags && result.is_error(reaches_caster)
    creature_attack.StateAimedElsewhere ->
      !is_move && reaches_caster == Ok(True)
    creature_attack.MoveAimedAtCasterAndOthers ->
      is_move && reaches_caster == Ok(True) && effect.target_flags != 1
    creature_attack.MoveRowNotRead(error:) ->
      is_move && forced_move.of_row(row: effect) == Error(error)
    creature_attack.MoveReferredToCaster ->
      is_move
      && effect.target_flags == 1
      && spell_effect.has_flag(flags: effect.data_bits05, bit: 1)
    creature_attack.SecondMoveInGo(go:) ->
      is_move
      && effect.target_flags == 1
      && spell_effect.names_phase(phase_flags: effect.phase_flags, phase: go)
    creature_attack.StateUntilRemoved ->
      !is_move && spell_effect.has_flag(flags: effect.flags, bit: 2)
    creature_attack.StateBehindPrerequisite(prerequisite_id:) ->
      prerequisite_id != 0
      && list.contains(
        [
          effect.prerequisite_id_caster_apply,
          effect.prerequisite_id_target_apply,
          effect.prerequisite_id_caster_persistence,
          effect.prerequisite_id_target_persistence,
          effect.prerequisite_id_target_suspend,
        ],
        prerequisite_id,
      )
    creature_attack.StateDelayed(delay_ms:) ->
      delay_ms > 0 && delay_ms == effect.delay_time
    creature_attack.StateWithoutDuration ->
      !is_move && effect.duration_time == 0
    creature_attack.StateNotRead(state:) ->
      !is_move
      && state == effect.data_bits00
      && { state < 0 || state > 27 || state == 19 || state == 20 }
  }
}

/// The cause a state refusal cites, as the name of its rule.
fn cause_name(why: creature_attack.StateRefusal) -> String {
  case why {
    creature_attack.StateAimNotRead(..) -> "StateAimNotRead"
    creature_attack.StateAimedElsewhere -> "StateAimedElsewhere"
    creature_attack.MoveAimedAtCasterAndOthers -> "MoveAimedAtCasterAndOthers"
    creature_attack.MoveRowNotRead(..) -> "MoveRowNotRead"
    creature_attack.MoveReferredToCaster -> "MoveReferredToCaster"
    creature_attack.SecondMoveInGo(..) -> "SecondMoveInGo"
    creature_attack.StateUntilRemoved -> "StateUntilRemoved"
    creature_attack.StateBehindPrerequisite(..) -> "StateBehindPrerequisite"
    creature_attack.StateDelayed(..) -> "StateDelayed"
    creature_attack.StateWithoutDuration -> "StateWithoutDuration"
    creature_attack.StateNotRead(..) -> "StateNotRead"
  }
}

/// How many specials of the plain class these tables refuse for a state or move row, and the
/// refusals whose row does not hold the cause the rule names: each as the spell, the row and the
/// cause.
fn state_refusals_without_their_cause(
  tables tables: table_store.Tables,
) -> #(Int, List(String)) {
  let sources = spell_plan.sources_of(tables:)
  let refused =
    list.filter_map(plain_specials(tables:), fn(spell4_id) {
      case
        creature_attack.special_checked(
          reading: creature_attack.Ordinary,
          tables:,
          sources:,
          spell4_id:,
        )
      {
        Error(creature_attack.StateRowRefused(spell4_effects_id:, why:)) ->
          Ok(#(spell4_id, spell4_effects_id, why))
        Ok(Nil) | Error(_) -> Error(Nil)
      }
    })
  #(
    list.length(refused),
    list.filter_map(refused, fn(found) {
      let #(spell4_id, spell4_effects_id, why) = found
      let rows =
        spell_plan.effects_of(sources:, spell4_id:)
        |> list.filter(fn(effect) { effect.id == spell4_effects_id })
      case rows {
        [effect] ->
          case holds_the_cause(effect:, why:) {
            True -> Error(Nil)
            False ->
              Ok(
                "Spell4 "
                <> int.to_string(spell4_id)
                <> " row "
                <> int.to_string(spell4_effects_id)
                <> " is refused as "
                <> cause_name(why)
                <> " and holds no such cause",
              )
          }
        _ ->
          Ok(
            "Spell4 "
            <> int.to_string(spell4_id)
            <> " has no one row "
            <> int.to_string(spell4_effects_id),
          )
      }
    }),
  )
}

pub fn a_state_row_is_refused_only_when_it_holds_the_cited_cause_test() -> Nil {
  use <- owned_test.run(60_000)
  use <- unitest.tag("world_data")
  use <- whole_data.sweep(needs: [whole_data.client_tables()])
  let #(refused, uncaused) =
    state_refusals_without_their_cause(
      tables: client_tables.with_content_tables(),
    )
  assert refused > 0
    as "the load refuses some of the plain class for a state row"
  assert uncaused == [] as "every refusal's cause is held by the row it names"
}

/// The test reads the whole class from the client's rows, which holds every spell of that shape,
/// the retail-listed ones among them; the count of those that open is the coverage run's.
pub fn every_special_of_the_plain_class_loads_or_is_refused_naming_its_row_test() -> Nil {
  use <- owned_test.run(60_000)
  use <- unitest.tag("world_data")
  use <- whole_data.sweep(needs: [whole_data.client_tables()])
  let tables = client_tables.with_content_tables()
  let sources = spell_plan.sources_of(tables:)
  let outcomes =
    list.map(plain_specials(tables:), fn(spell4_id) {
      #(
        spell4_id,
        creature_special.refusal_of(
          reading: creature_attack.Ordinary,
          row: Row(..special(spell4_id:), creature_id: 12_212),
          tables:,
          sources:,
        ),
      )
    })
  assert outcomes != [] as "the client's tables hold spells of the plain class"
  // A blow that reads the target's maximum health (type 7) or its shield (type 15) waits for the
  // struck unit, so no special is refused for reading one of them.
  list.each(outcomes, fn(outcome) {
    let #(spell4_id, refusal) = outcome
    let rule = result.unwrap(refusal, or: "")
    assert !string.contains(rule, "reads parameter type 7,")
      && !string.contains(rule, "reads parameter type 15,")
      as {
        "Spell4 "
        <> int.to_string(spell4_id)
        <> " is refused for a target vital: "
        <> rule
      }
  })
  list.each(outcomes, fn(outcome) {
    let #(spell4_id, refusal) = outcome
    let state_rows =
      spell_plan.effects_of(sources:, spell4_id:)
      |> list.filter(fn(effect) { effect.effect_type == 4 })
    case refusal {
      // A refused special names the spell or one of its rows: the sentence of the rule it breaks.
      Ok(rule) -> {
        assert list.any(
          [
            spell4_id,
            ..list.map(spell_plan.effects_of(sources:, spell4_id:), fn(effect) {
              effect.id
            })
          ],
          fn(id) { string.contains(rule, int.to_string(id)) },
        )
          as {
            "the refusal of Spell4 "
            <> int.to_string(spell4_id)
            <> " names the spell or a row of it: "
            <> rule
          }
      }
      // A taken special carries each state row that names a go of its cast, and no other.
      Error(Nil) -> {
        let assert Ok(spell) =
          spell_plan.spell_alone(tables:, sources:, spell4_id:, chain: [])
        let gos =
          spell_plan.go_numbers(
            go_count: list.length(spell_plan.go_times_ms(spell:)),
          )
        let carried =
          list.flat_map(gos, fn(go) {
            let assert Ok(states) =
              creature_attack.states_named(
                reading: creature_attack.Ordinary,
                tables:,
                spell4_id:,
                go:,
              )
              as {
                "the taken Spell4 "
                <> int.to_string(spell4_id)
                <> " has no refused go"
              }
            list.map(states, fn(state) { state.effect_id })
          })
          |> list.unique
          |> list.sort(int.compare)
        let named =
          list.filter(state_rows, fn(effect) {
            list.any(gos, fn(go) {
              spell_effect.names_phase(
                phase_flags: effect.phase_flags,
                phase: go,
              )
            })
          })
          |> list.map(fn(effect) { effect.id })
          |> list.sort(int.compare)
        assert carried == named
          as {
            "the taken Spell4 "
            <> int.to_string(spell4_id)
            <> " carries the state rows its gos name"
          }
      }
    }
  })
  // The no-area rule: a spell with no area row (spell4AoeTargetConstraintsId 0) is refused for it
  // exactly when it is not aimed at its cast's own target alone, and the sentence then names the
  // row, the kind or the telegraph that says so; one that is aimed so is never refused for its
  // missing area row, but for a telegraph it draws.
  let no_area =
    list.filter(outcomes, fn(outcome) {
      spell_area.area_of_spell(tables:, spell4_id: Spell4Id(outcome.0))
      == Ok(option.None)
    })
  let refused_for_no_area =
    list.filter_map(no_area, fn(outcome) {
      case outcome.1 {
        Ok(rule) ->
          case string.contains(rule, "has no area row") {
            True -> Ok(#(outcome.0, rule))
            False -> Error(Nil)
          }
        Error(Nil) -> Error(Nil)
      }
    })
  // The class of the client's tables that is aimed at its target alone as the rows read: the
  // targeting kind is 1 and every damage, state and move row has targetFlags 2 (the marked
  // guess), counted from the rows with no use of the rule.
  let aimed =
    list.filter(no_area, fn(outcome) {
      let kind_is_1 =
        case spell4.get(tables:, id: Spell4Id(outcome.0)) {
          Ok(row) ->
            target_mechanic.rows_of_base(
              tables:,
              base_id: spell4.spell4_base_id_base_spell(row),
            )
          Error(Nil) -> panic as "the plain class holds spells with a row"
        }
        |> result.map(fn(rows) { { rows.1 }.target_type == 1 })
      kind_is_1 == Ok(True)
      && list.all(
        spell_plan.effects_of(sources:, spell4_id: outcome.0),
        fn(effect) { effect.effect_type == 35 || effect.target_flags == 2 },
      )
    })
  assert list.length(no_area) == 1962
    as "the plain class of the client's tables holds 1,962 spells with no area row"
  assert list.length(aimed) == 1857
    as "1,857 of them are of targeting kind 1 with every row at targetFlags 2"
  assert list.length(refused_for_no_area) == 61
    as "61 of the 1,962 are refused for their missing area row"
  let refused_ids = list.map(refused_for_no_area, fn(refused) { refused.0 })
  assert list.filter(aimed, fn(outcome) {
      list.contains(refused_ids, outcome.0)
    })
    |> list.map(fn(outcome) { outcome.0 })
    == [42_588, 45_263, 81_581, 88_384]
    as "of the aimed ones the four that draw a telegraph are refused for it, and the rest are not refused for the missing area row"
  list.each(refused_for_no_area, fn(refused) {
    let #(spell4_id, rule) = refused
    assert list.any(
      [
        ", not 2",
        "targetType is",
        "its Spell4Base or Spell4TargetMechanics row is missing",
        "Spell4Telegraph",
      ],
      string.contains(rule, _),
    )
      as {
        "the no-area refusal of Spell4 "
        <> int.to_string(spell4_id)
        <> " names the row, the kind or the telegraph that is not aimed: "
        <> rule
      }
  })
  // Rows whose targetFlags is not 2 alone stay refused, each naming its flag: 4 and 6 aim at
  // foes around, and 1 beside 2 aims at the caster too.
  list.each(
    [
      #(37_273, "has targetFlags 4, not 2"),
      #(48_160, "has targetFlags 4, not 2"),
      #(55_542, "has targetFlags 4, not 2"),
      #(63_436, "has targetFlags 4, not 2"),
      #(6225, "has targetFlags 1, not 2"),
      #(77_083, "has targetFlags 1, not 2"),
    ],
    fn(case_) {
      assert list.any(refused_for_no_area, fn(refused) {
        refused.0 == case_.0 && string.contains(refused.1, case_.1)
      })
        as {
          "Spell4 "
          <> int.to_string(case_.0)
          <> " is refused for its missing area row: "
          <> case_.1
        }
    },
  )
  assert list.any(refused_for_no_area, fn(refused) {
    refused.0 == 42_588 && string.contains(refused.1, "Spell4Telegraph 6458")
  })
    as "Spell4 42588 is refused for its missing area row, naming its telegraph"
  assert list.any(outcomes, fn(outcome) { result.is_error(outcome.1) })
    as "the load takes some of the plain class"
  assert list.any(outcomes, fn(outcome) { result.is_ok(outcome.1) })
    as "the load refuses some of the plain class"
}

pub fn a_creature_field_special_is_cast_as_before_test() -> Nil {
  use <- owned_test.run(10_000)
  // A guess: how a creature casts a ChanneledField is not settled, so its plan has no
  // channel and the refusal of a field of cast time 0 stands.
  let rule = rule_of(row: special(spell4_id: 47_977))
  assert string.contains(rule, "47977")
    && string.contains(rule, "ChanneledField")
    as "Forge Lava, a field of cast time 0, is refused by name"
  // Spell4 47518 is a field of cast time 200 ms whose channel is 0/20000/250.
  let tables = fixture_tables.shared()
  let assert Ok(spell) =
    creature_attack.creature_spell(
      tables:,
      sources: spell_plan.sources_of(tables:),
      spell4_id: 47_518,
    )
    as "47518 is planned for a creature"
  assert spell_plan.go_times_ms(spell:) == [200] as "one go, at the cast time"
  let assert Ok(_) =
    creature_kind.select(
      boss_rows: [],
      no_strike: set.new(),
      rows: [default_row],
      special_rows: [special(spell4_id: 47_518)],
      auto_attack_rows: [],
      tables:,
    )
    as "47518 loads as a special"
  Nil
}

pub fn a_special_with_a_caster_only_move_row_loads_the_move_on_the_go_its_phase_flags_name_test() -> Nil {
  use <- owned_test.run(60_000)
  // Spell4 35556, a charge of six gos (its SpellPhase rows). Its row 71867 is type 3 with
  // targetFlags 1 (the caster alone) and phaseFlags 2 (go 1): kind 3 (toward the unit), 13.0 m,
  // 1800 ms, no gravity, no flags (`table_rows -- Spell4Effects spellId=35556`).
  let assert creature_combat.Charged(gos:, ..) =
    cast_of_special(spell4_id: 35_556)
    as "Spell4 35556 has an area row, so it loads as a charge"
  let leap =
    forced_move.Move(
      way: forced_move.Toward,
      mover: forced_move.Flight,
      min_distance: 13.0,
      max_distance: 13.0,
      flight_ms: 1800,
      gravity: 0.0,
      flags: 0,
      height: 0.0,
    )
  assert list.map(gos, fn(go) { go.move })
    == [None, Some(leap), None, None, None, None]
    as "go 1 moves the creature, no other go does"
}

pub fn a_go_named_only_by_a_move_row_is_a_go_of_the_cast_test() -> Nil {
  use <- owned_test.run(60_000)
  // Spell4 44189, no area row, three gos: row 101895 (type 3, targetFlags 1, phaseFlags -65535:
  // go 0; kind 9, to the unit, 0.0 m from it, 200 ms) is all that names go 0; the damage row
  // 101650 and the state row 101898 name go 1 (`table_rows -- Spell4Effects spellId=44189`).
  let assert creature_combat.TargetAlone(gos:, ..) =
    cast_of_special(spell4_id: 44_189)
    as "Spell4 44189 has no area row, so it loads as an aimed cast"
  let pounce =
    forced_move.Move(
      way: forced_move.ToUnit,
      mover: forced_move.Flight,
      min_distance: 0.0,
      max_distance: 0.0,
      flight_ms: 200,
      gravity: 0.0,
      flags: 0,
      height: 0.0,
    )
  assert list.map(gos, fn(go) { #(go.move, option.is_some(go.strike)) })
    == [#(Some(pounce), False), #(None, True), #(None, False)]
    as "go 0 moves and strikes nobody, go 1 strikes"
}

pub fn a_move_row_does_not_stop_an_aimed_cast_loading_test() -> Nil {
  use <- owned_test.run(60_000)
  // Spell4 41906, no area row: the damage row 94422 is aimed at the cast's target
  // (targetFlags 2) and the move row 94423 at the caster alone (targetFlags 1; kind 8, to the
  // unit at once; every go) (`table_rows -- Spell4Effects spellId=41906`). A cast with no area
  // row loads only when what strikes is aimed at its target, and the move strikes nobody.
  let assert creature_combat.TargetAlone(gos:, ..) =
    cast_of_special(spell4_id: 41_906)
    as "Spell4 41906 has no area row, so it loads as an aimed cast"
  let step =
    forced_move.Move(
      way: forced_move.ToUnit,
      mover: forced_move.AtOnce,
      min_distance: 0.0,
      max_distance: 0.0,
      flight_ms: 0,
      gravity: 0.0,
      flags: 0,
      height: 0.0,
    )
  assert list.map(gos, fn(go) { #(go.move, option.is_some(go.strike)) })
    == [#(Some(step), True)]
    as "the one go strikes the target and moves the creature"
}

pub fn a_move_row_the_load_does_not_carry_is_refused_naming_it_test() -> Nil {
  use <- owned_test.run(60_000)
  // Each row is a move of the creature itself (type 3) the load refuses. 69355's row 173758 is
  // retail's: delayTime 400. No listed spell holds the others, so a row of Spell4 35556 (71867)
  // or 42052 (130954, moved to go 1, which 130950 names already) is changed. Flag 1 of
  // dataBits05 measures the move from the caster, so its direction would be dataBits07's: it
  // is refused above 0.001 m (981668463 as the row holds it), and 981668464 is the next
  // distance up.
  let table = [
    #(69_355, 173_758, [], creature_attack.StateDelayed(400)),
    #(
      35_556,
      71_867,
      [#("prerequisiteIdTargetApply", Integer(19))],
      creature_attack.StateBehindPrerequisite(19),
    ),
    #(
      35_556,
      71_867,
      [#("targetFlags", Integer(3))],
      creature_attack.MoveAimedAtCasterAndOthers,
    ),
    #(
      35_556,
      71_867,
      [#("targetFlags", Integer(5))],
      creature_attack.MoveAimedAtCasterAndOthers,
    ),
    #(
      35_556,
      71_867,
      [#("targetFlags", Integer(7))],
      creature_attack.MoveAimedAtCasterAndOthers,
    ),
    #(
      42_052,
      130_954,
      [#("phaseFlags", Integer(2))],
      creature_attack.SecondMoveInGo(1),
    ),
    #(
      35_556,
      71_867,
      [#("dataBits05", Integer(1))],
      creature_attack.MoveReferredToCaster,
    ),
    #(
      35_556,
      71_867,
      from_caster(981_668_464),
      creature_attack.MoveReferredToCaster,
    ),
  ]
  // At 0.001 m the same row loads, and its go (phaseFlags 2) moves nothing.
  use still <- fixture_tables.changed(
    table: "Spell4Effects",
    id: 71_867,
    with: from_caster(981_668_463),
  )
  let still = character_tables.content_over(still)
  assert creature_attack.special_checked(
      reading: creature_attack.Ordinary,
      tables: still,
      sources: spell_plan.sources_of(tables: still),
      spell4_id: 35_556,
    )
    == Ok(Nil)
    as "a move from the caster of 0.001 m loads"
  assert creature_attack.move_named(tables: still, spell4_id: 35_556, go: 1)
    == Ok(None)
    as "and moves nothing"
  list.each(table, fn(decision) {
    let #(spell4_id, row_id, cells, why) = decision
    use tables <- fixture_tables.changed(
      table: "Spell4Effects",
      id: row_id,
      with: cells,
    )
    let tables = character_tables.content_over(tables)
    assert creature_attack.special_checked(
        reading: creature_attack.Ordinary,
        tables:,
        sources: spell_plan.sources_of(tables:),
        spell4_id:,
      )
      == Error(creature_attack.StateRowRefused(spell4_effects_id: row_id, why:))
      as {
        "Spell4 "
        <> int.to_string(spell4_id)
        <> " is refused naming its row "
        <> int.to_string(row_id)
      }
  })
}

/// The cells of a move measured from the caster whose least and most distance are `distance`,
/// the bits of a 32-bit float.
fn from_caster(distance distance: Int) -> List(#(String, planted_table.Cell)) {
  [
    #("dataBits01", Integer(distance)),
    #("dataBits02", Integer(distance)),
    #("dataBits05", Integer(1)),
  ]
}
