//// The creature_kind table's checks (`genesis_prime/shared/creature/creature_kind`), on
//// the client's committed rows. Expected values come from these places.
//// - Migration 0009 and the shared pattern of the content tables
////   (`genesis_prime/root/content/content`): row 0 is the default every creature without a row
////   takes, a table without it stops the start, a row for a Creature2 id the
////   client does not hold or a respawn time below 1 is refused, and every refusal
////   is collected and named by its table, its id and its rule.
//// - A respawn time below the strike deadline (1000 ms) is refused: a creature that
////   stood again before the round it was struck in closed could take that round's
////   held news (`genesis_prime/shared/combat/strike_tell.deadline_ms`).
//// - The default is 60 000 ms, a server choice: the client holds no respawn time
////   (`death.creature_respawn`).
//// - The Virtual Battle Beast is Creature2 73464 (`Creature2.73464`).
//// - The attack (migration 0010): Spell4 5649, the auto-attack whose two damage
////   effects carry caster prerequisites of type 179, the difficulty
////   (`Spell4Effects.184741`, `0x14049eeb0`), every 1500 ms, a server choice; an
////   interval below the strike deadline would open a second strike round while
////   the first waits.

import genesis_prime/data/content/refusal.{Refusal, RowId}
import genesis_prime/data/message/crowd_control_state
import genesis_prime/data/table/id.{Spell4Id}
import genesis_prime/data/table/spell4
import genesis_prime/root/content/creature_kind as content_creature_kind
import genesis_prime/root/content/sql
import genesis_prime/shared/combat/strike_tell
import genesis_prime/shared/creature/creature_auto_attack
import genesis_prime/shared/creature/creature_guard_spells as guard_spells
import genesis_prime/shared/creature/creature_kind.{Kind, Kinds, Row}
import genesis_prime/shared/creature/creature_special
import gleam/dict
import gleam/list
import gleam/option
import gleam/set
import gleam/string
import support/content_support
import support/database_support
import support/fixture_tables
import support/owned_key
import support/planted_table.{Integer}
import tools/owned_test

/// The selection of the rows against the client's rows (the shared load): the
/// Virtual Battle Beast's Creature2 row and the rows of its attack spell 5649.
fn selected(
  rows rows: List(creature_kind.Row),
) -> Result(creature_kind.Kinds, List(refusal.Refusal)) {
  creature_kind.select(
    boss_rows: [],
    no_strike: set.new(),
    rows:,
    special_rows: [],
    auto_attack_rows: [],
    tables: fixture_tables.shared(),
  )
}

/// The default row, as migration 0010 leaves it.
const default_row =
  Row(
    creature_id: 0,
    respawn_ms: 60_000,
    attack_spell4_id: 5649,
    attack_interval_ms: 1500,
    guard: option.None,
  )

pub fn an_attack_interval_below_the_strike_deadline_is_refused_by_name_test() -> Nil {
  use <- owned_test.run(60_000)
  let assert Error([Refusal(table: "creature_kind", row: RowId(73_464), rule:)]) =
    selected(rows: [
      default_row,
      Row(..default_row, creature_id: 73_464, attack_interval_ms: 999),
    ])
    as "an interval of 999 ms would start a strike round while the last waits for its 1000 ms deadline"
  assert string.contains(rule, "999") && string.contains(rule, "1000")
    as "the refusal names the interval and the deadline"
  let assert Ok(_) =
    selected(rows: [
      default_row,
      Row(..default_row, creature_id: 73_464, attack_interval_ms: 1000),
    ])
    as "an interval of the deadline itself is taken"
  Nil
}

pub fn an_attack_spell_the_client_does_not_hold_is_refused_by_name_test() -> Nil {
  use <- owned_test.run(60_000)
  let assert Error([Refusal(table: "creature_kind", row: RowId(73_464), rule:)]) =
    selected(rows: [
      default_row,
      Row(..default_row, creature_id: 73_464, attack_spell4_id: 5650),
    ])
    as "the client's Spell4 holds no row 5650"
  assert string.contains(rule, "5650") as "the refusal names the spell"
}

pub fn an_attack_effect_whose_caster_prerequisite_the_server_does_not_evaluate_fails_the_load_test() -> Nil {
  use <- owned_test.run(60_000)
  // Synthetic: the client's Prerequisite 30527 is of type 179; type 180 is one
  // the server does not evaluate.
  let assert Error([Refusal(table: "creature_kind", row: RowId(0), rule:)]) = {
    use tables <- fixture_tables.changed(
      table: "Prerequisite",
      id: 30_527,
      with: [
        #("prerequisiteTypeId0", Integer(180)),
        #("prerequisiteComparisonId0", Integer(4)),
        #("objectId0", Integer(7)),
      ],
    )
    creature_kind.select(
      boss_rows: [],
      no_strike: set.new(),
      rows: [default_row],
      special_rows: [],
      auto_attack_rows: [],
      tables:,
    )
  }
    as "effect 184777's prerequisite 30527 is of type 180: the server would apply it to every creature or none (0x14049eeb0 evaluates type 179 only), so the start stops"
  assert string.contains(rule, "184777") && string.contains(rule, "180")
    as "the refusal names the effect and the type"
}

pub fn an_attack_spell_with_an_innate_cost_emm_id_fails_the_load_test() -> Nil {
  use <- owned_test.run(60_000)
  // Synthetic: the client's Spell4 5649 has innateCostEMMId0 0.
  let assert Error([Refusal(table: "creature_kind", row: RowId(0), rule:)]) = {
    use tables <- fixture_tables.changed(table: "Spell4", id: 5649, with: [
      #("innateCostEMMId0", Integer(4)),
    ])
    creature_kind.select(
      boss_rows: [],
      no_strike: set.new(),
      rows: [default_row],
      special_rows: [],
      auto_attack_rows: [],
      tables:,
    )
  }
    as "Spell4.innateCostEMMId0: a spell with an EMM id chooses its effects by the points spent, which a creature's attack does not spend, so applying all its tagged damage effects would be a guess and the start stops"
  assert string.contains(rule, "Spell4 5649")
    && string.contains(rule, "EMM id 4")
    as "the refusal names the spell and the id"
}

pub fn a_creature_attack_with_a_periodic_damage_row_is_refused_test() -> Nil {
  use <- owned_test.run(60_000)
  // Synthetic: the client's Spell4Effects 184741 has tickTime 0; a tickTime makes it
  // strike every tick for its duration (`Spell4Effects.tickTime`), where a creature's
  // attack applies one blow for each damage effect.
  let assert Error([Refusal(table: "creature_kind", row: RowId(0), rule:)]) = {
    use tables <- fixture_tables.changed(
      table: "Spell4Effects",
      id: 184_741,
      with: [#("tickTime", Integer(1500))],
    )
    creature_kind.select(
      boss_rows: [],
      no_strike: set.new(),
      rows: [default_row],
      special_rows: [],
      auto_attack_rows: [],
      tables:,
    )
  }
    as "a creature's blow strikes once at delayTime, so a periodic damage row would strike once instead of every tick and the start stops"
  assert string.contains(rule, "184741") && string.contains(rule, "1500")
    as "the refusal names the effect and the tick"
}

pub fn an_attack_with_a_cast_time_loads_with_it_test() -> Nil {
  use <- owned_test.run(60_000)
  // Creature2 73494, the Sim-Turret the Exiles fight, attacks with its charge Spell4
  // 85469: castTime 8000 and prerequisiteIdCasterCast 41722, one condition of type 15.
  let tables = fixture_tables.shared()
  let assert Ok(spell) = spell4.get(tables:, id: Spell4Id(85_469))
    as "the client's Spell4 holds the Sim-Turret's charge"
  assert spell.cast_time == 8000
    as "Spell4 85469 has castTime 8000: the cast time the server reads for the charge"
  let assert Ok(kinds) =
    selected(rows: [
      default_row,
      Row(
        creature_id: 73_494,
        respawn_ms: 60_000,
        attack_spell4_id: 85_469,
        attack_interval_ms: 3000,
        guard: option.None,
      ),
    ])
    as "a spell with a cast time and a type 15 cast prerequisite loads"
  assert creature_kind.kind_of(kinds:, creature2_id: 73_494)
    == Kind(
      respawn_ms: 60_000,
      attack_spell4_id: Spell4Id(85_469),
      alternate_spell4_ids: [],
      attack_interval_ms: 3000,
      guard: option.None,
      specials: [],
    )
    as "the creature takes its charge as its attack"
}

pub fn an_attack_whose_cast_prerequisite_the_creature_cannot_answer_is_refused_test() -> Nil {
  use <- owned_test.run(60_000)
  // Synthetic: the client's Prerequisite 41722, Spell4 85469's cast prerequisite, is of
  // type 15; type 180 is a state a creature does not have.
  let assert Error([Refusal(table: "creature_kind", row: RowId(73_494), rule:)]) = {
    use tables <- fixture_tables.changed(
      table: "Prerequisite",
      id: 41_722,
      with: [#("prerequisiteTypeId0", Integer(180))],
    )
    creature_kind.select(
      boss_rows: [],
      no_strike: set.new(),
      rows: [
        default_row,
        Row(
          creature_id: 73_494,
          respawn_ms: 60_000,
          attack_spell4_id: 85_469,
          attack_interval_ms: 3000,
          guard: option.None,
        ),
      ],
      special_rows: [],
      auto_attack_rows: [],
      tables:,
    )
  }
    as "Spell4 85469's cast prerequisite 41722 is of type 180: a creature would cast as if it passed, so the load refuses the row"
  assert string.contains(rule, "85469")
    && string.contains(rule, "41722")
    && string.contains(rule, "type 180")
    as "the refusal names the spell, the prerequisite and the type"
}

// T3c-1 test 3
pub fn rows_load_into_the_kinds_a_creature_reads_test() -> Nil {
  use <- owned_test.run(60_000)
  let assert Ok(kinds) =
    selected(rows: [
      Row(
        creature_id: 0,
        respawn_ms: 60_000,
        attack_spell4_id: 5649,
        attack_interval_ms: 1500,
        guard: option.None,
      ),
      Row(
        creature_id: 73_464,
        respawn_ms: 5000,
        attack_spell4_id: 5649,
        attack_interval_ms: 1500,
        guard: option.None,
      ),
    ])
  assert kinds
    == Kinds(
      default: Kind(
        respawn_ms: 60_000,
        attack_spell4_id: Spell4Id(5649),
        alternate_spell4_ids: [],
        attack_interval_ms: 1500,
        guard: option.None,
        specials: [],
      ),
      no_strike: set.new(),
      by_creature: dict.from_list([
        #(
          73_464,
          Kind(
            respawn_ms: 5000,
            attack_spell4_id: Spell4Id(5649),
            alternate_spell4_ids: [],
            attack_interval_ms: 1500,
            guard: option.None,
            specials: [],
          ),
        ),
      ]),
    )
  assert creature_kind.kind_of(kinds:, creature2_id: 73_464)
    == Kind(
      respawn_ms: 5000,
      attack_spell4_id: Spell4Id(5649),
      alternate_spell4_ids: [],
      attack_interval_ms: 1500,
      guard: option.None,
      specials: [],
    )
    as "a creature with a row of its own takes it"
  assert creature_kind.kind_of(kinds:, creature2_id: 73_465)
    == Kind(
      respawn_ms: 60_000,
      attack_spell4_id: Spell4Id(5649),
      alternate_spell4_ids: [],
      attack_interval_ms: 1500,
      guard: option.None,
      specials: [],
    )
    as "any other creature takes the default row 0"
}

pub fn a_table_with_no_default_row_is_refused_test() -> Nil {
  use <- owned_test.run(60_000)
  let assert Error([Refusal(table: "creature_kind", row: RowId(0), rule:)]) =
    selected(rows: [
      Row(
        creature_id: 73_464,
        respawn_ms: 5000,
        attack_spell4_id: 5649,
        attack_interval_ms: 1500,
        guard: option.None,
      ),
    ])
    as "the start stops: a creature must always have a kind"
  assert rule != "" as "the refusal says which rule"
}

pub fn a_row_for_a_creature_the_client_does_not_hold_is_refused_by_name_test() -> Nil {
  use <- owned_test.run(60_000)
  let assert Error([Refusal(table: "creature_kind", row: RowId(99), ..)]) =
    selected(rows: [
      Row(
        creature_id: 0,
        respawn_ms: 60_000,
        attack_spell4_id: 5649,
        attack_interval_ms: 1500,
        guard: option.None,
      ),
      Row(
        creature_id: 99,
        respawn_ms: 5000,
        attack_spell4_id: 5649,
        attack_interval_ms: 1500,
        guard: option.None,
      ),
    ])
    as "Creature2 99 has no row in the client's table"
  // The no-strike ids are checked the same way: a creature the client does not hold is no
  // creature that never strikes, and the refusal names its id.
  let assert Error([Refusal(table: "creature_kind", row: RowId(99), rule:)]) =
    creature_kind.select(
      boss_rows: [],
      rows: [default_row],
      special_rows: [],
      auto_attack_rows: [],
      no_strike: set.from_list([73_464, 99]),
      tables: fixture_tables.shared(),
    )
    as "a no-strike id with no Creature2 row is refused by its id"
  assert string.contains(rule, "99") as "the refusal's sentence names the id"
  let assert Ok(..) =
    creature_kind.select(
      boss_rows: [],
      rows: [default_row],
      special_rows: [],
      auto_attack_rows: [],
      no_strike: set.from_list([73_464]),
      tables: fixture_tables.shared(),
    )
    as "an id the client holds is taken"
  Nil
}

pub fn a_respawn_time_below_one_is_refused_by_name_test() -> Nil {
  use <- owned_test.run(60_000)
  let assert Error([Refusal(table: "creature_kind", row: RowId(73_464), ..)]) =
    selected(rows: [
      Row(
        creature_id: 0,
        respawn_ms: 60_000,
        attack_spell4_id: 5649,
        attack_interval_ms: 1500,
        guard: option.None,
      ),
      Row(
        creature_id: 73_464,
        respawn_ms: 0,
        attack_spell4_id: 5649,
        attack_interval_ms: 1500,
        guard: option.None,
      ),
    ])
    as "a creature that respawns in no time has no corpse: migration 0009 refuses it too"
  Nil
}

pub fn a_respawn_time_below_the_strike_deadline_is_refused_by_name_and_the_deadline_itself_is_taken_test() -> Nil {
  use <- owned_test.run(60_000)
  let assert Error([Refusal(table: "creature_kind", row: RowId(73_464), rule:)]) =
    selected(rows: [
      Row(
        creature_id: 0,
        respawn_ms: 60_000,
        attack_spell4_id: 5649,
        attack_interval_ms: 1500,
        guard: option.None,
      ),
      Row(
        creature_id: 73_464,
        respawn_ms: strike_tell.deadline_ms - 1,
        attack_spell4_id: 5649,
        attack_interval_ms: 1500,
        guard: option.None,
      ),
    ])
    as "a creature that stands again before the round it was struck in has closed would take the held news of its earlier unit"
  assert string.contains(rule, "1000")
    as "the refusal names the strike deadline, 1000 ms"
  let assert Ok(_) =
    selected(rows: [
      Row(
        creature_id: 0,
        respawn_ms: 60_000,
        attack_spell4_id: 5649,
        attack_interval_ms: 1500,
        guard: option.None,
      ),
      Row(
        creature_id: 73_464,
        respawn_ms: strike_tell.deadline_ms,
        attack_spell4_id: 5649,
        attack_interval_ms: 1500,
        guard: option.None,
      ),
    ])
    as "a respawn time of the deadline itself is taken"
  Nil
}

pub fn every_refused_row_is_collected_test() -> Nil {
  use <- owned_test.run(60_000)
  let assert Error(refusals) =
    selected(rows: [
      Row(
        creature_id: 99,
        respawn_ms: 5000,
        attack_spell4_id: 5649,
        attack_interval_ms: 1500,
        guard: option.None,
      ),
      Row(
        creature_id: 73_464,
        respawn_ms: -1,
        attack_spell4_id: 5649,
        attack_interval_ms: 1500,
        guard: option.None,
      ),
    ])
  assert list.map(refusals, fn(refused) { refused.row })
    == [RowId(0), RowId(99), RowId(73_464)]
    as "one bad row shows its neighbours: the missing default, the unknown creature and the bad time, in id order"
}

/// The rows of the creature_kind table of a migrated database of the test's own.
fn rows_of_a_migrated_database(
  database database: String,
) -> List(creature_kind.Row) {
  let assert Ok(rows) =
    content_creature_kind.rows(db: content_support.connect(database:))
    as "the query ran"
  rows
}

pub fn a_migrated_database_holds_the_60_second_default_row_and_the_sim_turrets_charges_test() -> Nil {
  use <- owned_test.run(60_000)
  let database = database_support.new_database(on: database_support.shared())
  assert rows_of_a_migrated_database(database:)
    == [
      Row(
        creature_id: 0,
        respawn_ms: 60_000,
        attack_spell4_id: 5649,
        attack_interval_ms: 1500,
        guard: option.None,
      ),
      Row(
        creature_id: 73_494,
        respawn_ms: 60_000,
        attack_spell4_id: 85_469,
        attack_interval_ms: 3000,
        guard: option.Some(creature_kind.GuardSpells(
          guard_spell4_id: 85_474,
          opening_spell4_id: 85_472,
        )),
      ),
      Row(
        creature_id: 74_862,
        respawn_ms: 60_000,
        attack_spell4_id: 86_978,
        attack_interval_ms: 3000,
        guard: option.Some(creature_kind.GuardSpells(
          guard_spell4_id: 85_474,
          opening_spell4_id: 85_472,
        )),
      ),
    ]
    as "migration 0009 seeds row 0, the server's choice of 60 000 ms, migration 0029 the Sim-Turrets' charges, Spell4 85469 and 86978, and migration 0030 their guard 85474 and opening 85472"
  assert content_support.psql(
      database:,
      sql: "select source from creature_kind where creature_id = 0",
    )
    == "server_choice"
    as "no table holds a respawn time for a creature (death.creature_respawn) or links an attack to it (Spell4.5649), so the row is the server's choice"
}

pub fn the_database_refuses_each_bad_row_under_its_own_constraint_test() -> Nil {
  use <- owned_test.run(60_000)
  let database = database_support.new_database(on: database_support.shared())
  list.each(
    [
      #(
        "insert into creature_kind (creature_id, respawn_ms, attack_spell4_id, attack_interval_ms, source) values (73464, 0, 5649, 1500, 'server_choice')",
        "creature_kind_respawn_ms_is_positive",
      ),
      #(
        "insert into creature_kind (creature_id, respawn_ms, attack_spell4_id, attack_interval_ms, source, source_row) values (73464, 5000, 5649, 1500, 'world_database', null)",
        "creature_kind_world_database_row_has_a_source_row",
      ),
      #(
        "insert into creature_kind (creature_id, respawn_ms, attack_spell4_id, attack_interval_ms, source, source_row) values (73464, 5000, 5649, 1500, 'world_database', 1), (73465, 5000, 5649, 1500, 'world_database', 1)",
        "creature_kind_source_row_is_unique",
      ),
      #(
        "insert into creature_kind (creature_id, respawn_ms, attack_spell4_id, attack_interval_ms, source, source_row) values (73464, 5000, 5649, 1500, 'world_database', 0)",
        "creature_kind_source_row_is_positive",
      ),
      #(
        "insert into creature_kind (creature_id, respawn_ms, attack_spell4_id, attack_interval_ms, source) values (0, 5000, 5649, 1500, 'server_choice')",
        "creature_kind_pkey",
      ),
      #(
        "insert into creature_kind (creature_id, respawn_ms, attack_spell4_id, attack_interval_ms, source) values (262144, 5000, 5649, 1500, 'server_choice')",
        "creature_kind_creature_id_is_in_18_bits",
      ),
      #(
        "insert into creature_kind (creature_id, respawn_ms, attack_spell4_id, attack_interval_ms, source) values (73464, 5000, 5649, 1500, 'nobody')",
        "creature_kind_source_is_a_content_source",
      ),
      #(
        "insert into creature_kind (creature_id, respawn_ms, attack_spell4_id, attack_interval_ms, source) values (73464, 5000, 0, 1500, 'server_choice')",
        "creature_kind_attack_spell4_id_is_positive",
      ),
      #(
        "insert into creature_kind (creature_id, respawn_ms, attack_spell4_id, attack_interval_ms, source) values (73464, 5000, 5649, 0, 'server_choice')",
        "creature_kind_attack_interval_ms_is_positive",
      ),
      #(
        "insert into creature_kind (creature_id, respawn_ms, source) values (73464, 5000, 'server_choice')",
        "attack_spell4_id",
      ),
    ],
    fn(bad) {
      let assert Error(failed) =
        database_support.psql(
          with: database_support.settings(),
          database:,
          arguments: ["-c", bad.0],
        )
        as "the database refuses the row"
      assert string.contains(failed.output, bad.1)
        as "the refusal names its constraint"
    },
  )
}

/// The two Sim-Turrets' guard as the client's rows give it: Spell4 85474 holds one effect, 224666
/// (type 79, dataBits00 8: immune to Damage), and Spell4 85472 holds the rows of
/// `Spell4Effects` 224652, 224713, 224705, 224716, 224715 and 225189, which the creature applies
/// in the order of their orderIndex (0, 2, 3, 3, 4, 5, ties by id): the states 9 and 12 and the
/// Fluff are listed in the go, each for 15000 ms, and the Proxy 224716 puts 85474 back after
/// 15000 ms (`gleam run -m tools/table_rows -- Spell4Effects 224666 224705 225189 224713
/// 224715 224716 224652`).
fn the_turrets_guard() -> guard_spells.Guard {
  guard_spells.Guard(
    spell4_id: 85_474,
    effect_id: 224_666,
    opening: guard_spells.Opening(
      spell4_id: 85_472,
      effects: [
        guard_spells.OpeningEffect(
          effect_id: 224_705,
          state: option.Some(crowd_control_state.Vulnerability),
          lifetime_ms: 15_000,
        ),
        guard_spells.OpeningEffect(
          effect_id: 224_715,
          state: option.None,
          lifetime_ms: 15_000,
        ),
        guard_spells.OpeningEffect(
          effect_id: 225_189,
          state: option.Some(crowd_control_state.Disable),
          lifetime_ms: 15_000,
        ),
      ],
      ends_after_ms: 15_000,
    ),
  )
}

pub fn the_guard_and_opening_columns_load_test() -> Nil {
  use <- owned_test.run(60_000)
  let database = database_support.new_database(on: database_support.shared())
  let assert Ok(kinds) = selected(rows: rows_of_a_migrated_database(database:))
    as "the migrated rows, with the guard and opening columns, are taken by the load"
  assert creature_kind.kind_of(kinds:, creature2_id: 73_494).guard
    == option.Some(the_turrets_guard())
    as "the Exile's Sim-Turret takes the guard of Spell4 85474 and the opening of 85472, as the client's rows give them"
  assert creature_kind.kind_of(kinds:, creature2_id: 74_862).guard
    == option.Some(the_turrets_guard())
    as "the Dominion's Sim-Turret takes the same pair: its charge Spell4 86978's caster prerequisite 41722 names 85472 too (Spell4.85469, Spell4.86978)"
  assert creature_kind.kind_of(kinds:, creature2_id: 0).guard == option.None
    as "a creature with no row of its own has no guard"
  assert content_support.psql(
      database:,
      sql: "select source from creature_kind where creature_id = 73494",
    )
    == "server_choice"
    as "the client links neither spell to the creature, so the row is the server's choice"
}

pub fn a_guard_with_an_effect_other_than_immunity_is_refused_test() -> Nil {
  use <- owned_test.run(60_000)
  let turret_row =
    Row(
      creature_id: 73_494,
      respawn_ms: 60_000,
      attack_spell4_id: 85_469,
      attack_interval_ms: 3000,
      guard: option.Some(creature_kind.GuardSpells(
        guard_spell4_id: 85_469,
        opening_spell4_id: 85_472,
      )),
    )
  // The charge Spell4 85469 holds a Fluff (17) and a Damage (8) effect and no type 79.
  let assert Error([Refusal(table: "creature_kind", row: RowId(73_494), rule:)]) =
    selected(rows: [default_row, turret_row])
    as "Spell4 85469 as a guard has no effect of type 79"
  assert string.contains(rule, "85469") && string.contains(rule, "type 79")
    as "the refusal names the spell and the type the guard needs"
  // Synthetic: Spell4Effects 224666 immune to another type (dataBits00 7) than Damage (8).
  let assert Error([Refusal(table: "creature_kind", row: RowId(73_494), rule:)]) = {
    use tables <- fixture_tables.changed(
      table: "Spell4Effects",
      id: 224_666,
      with: [#("dataBits00", Integer(7))],
    )
    creature_kind.select(
      boss_rows: [],
      no_strike: set.new(),
      rows: [
        default_row,
        Row(
          ..turret_row,
          guard: option.Some(creature_kind.GuardSpells(
            guard_spell4_id: 85_474,
            opening_spell4_id: 85_472,
          )),
        ),
      ],
      special_rows: [],
      auto_attack_rows: [],
      tables:,
    )
  }
    as "an immunity to type 7 is not one to Damage: the creature would take no damage from nothing it is told"
  assert string.contains(rule, "85474") && string.contains(rule, "Damage")
    as "the refusal names the spell and Damage"
}

pub fn a_guard_spell_is_immune_only_for_type_79_with_data_8_test() -> Nil {
  use <- owned_test.run(60_000)
  // The client's Spell4Effects 224666 of Spell4 85474 is type 79 with dataBits00 8
  // (`Spell4Effects.effectType.79`, enum `0x140c34140`: 8 is Damage).
  let guard_of = fn(tables) {
    guard_spells.guard_of(
      guard_spell4_id: 85_474,
      opening_spell4_id: 85_472,
      tables:,
    )
  }
  let assert Ok(guard) = guard_of(fixture_tables.shared())
    as "type 79 with data 8 is the immunity to Damage"
  assert guard.effect_id == 224_666
  // Synthetic: the same row immune to another type (7), then of another type (8) with
  // data 8, neither of which is an immunity to Damage.
  {
    use tables <- fixture_tables.changed(
      table: "Spell4Effects",
      id: 224_666,
      with: [#("dataBits00", Integer(7))],
    )
    assert guard_of(tables) == Error(guard_spells.NoImmunityToDamage(85_474))
      as "type 79 with data 7 is no immunity to Damage"
  }
  use tables <- fixture_tables.changed(
    table: "Spell4Effects",
    id: 224_666,
    with: [#("effectType", Integer(8))],
  )
  assert guard_of(tables) == Error(guard_spells.NoImmunityToDamage(85_474))
    as "a type 8 effect with data 8 is a Damage, not an immunity"
}

pub fn an_opening_whose_proxy_names_the_guard_by_its_base_still_puts_it_back_test() -> Nil {
  use <- owned_test.run(60_000)
  // Synthetic: Spell4Effects 224716, the Proxy of the opening 85472 that names the guard
  // Spell4 85474, made to name the guard by its Spell4Base 60621 (dataBits08 1), which the
  // planner reads as the base's tier 1 row, Spell4 85474 (`spell_plan.proxy_named`).
  use tables <- fixture_tables.changed(
    table: "Spell4Effects",
    id: 224_716,
    with: [#("dataBits00", Integer(60_621)), #("dataBits08", Integer(1))],
  )
  let assert Ok(guard) =
    guard_spells.guard_of(
      guard_spell4_id: 85_474,
      opening_spell4_id: 85_472,
      tables:,
    )
    as "a Proxy that names the base of the guard puts the guard back, as one that names its Spell4 id does"
  assert guard.opening.ends_after_ms == 15_000
    as "the opening lasts the delay of that Proxy, 15000 ms"
}

pub fn an_opening_with_an_effect_kind_the_creature_does_not_apply_is_refused_test() -> Nil {
  use <- owned_test.run(60_000)
  let turret_row =
    Row(
      creature_id: 73_494,
      respawn_ms: 60_000,
      attack_spell4_id: 85_469,
      attack_interval_ms: 3000,
      guard: option.Some(creature_kind.GuardSpells(
        guard_spell4_id: 85_474,
        opening_spell4_id: 85_472,
      )),
    )
  // Synthetic: Spell4Effects 224652 is a RavelSignal (81); type 8 is a Damage, which the
  // creature does not apply to itself.
  let assert Error([Refusal(table: "creature_kind", row: RowId(73_494), rule:)]) = {
    use tables <- fixture_tables.changed(
      table: "Spell4Effects",
      id: 224_652,
      with: [#("effectType", Integer(8))],
    )
    creature_kind.select(
      boss_rows: [],
      no_strike: set.new(),
      rows: [default_row, turret_row],
      special_rows: [],
      auto_attack_rows: [],
      tables:,
    )
  }
    as "an opening with a Damage effect would hurt the creature it opens: the load refuses it"
  assert string.contains(rule, "85472")
    && string.contains(rule, "224652")
    && string.contains(rule, "type 8")
    as "the refusal names the spell, the effect and its type"
  // Synthetic: with the Proxy 224716 made a Fluff, nothing puts the guard back.
  let assert Error([Refusal(table: "creature_kind", row: RowId(73_494), rule:)]) = {
    use tables <- fixture_tables.changed(
      table: "Spell4Effects",
      id: 224_716,
      with: [#("effectType", Integer(17))],
    )
    creature_kind.select(
      boss_rows: [],
      no_strike: set.new(),
      rows: [default_row, turret_row],
      special_rows: [],
      auto_attack_rows: [],
      tables:,
    )
  }
    as "an opening without its Proxy never ends"
  assert string.contains(rule, "85472") && string.contains(rule, "Proxy")
    as "the refusal names the spell and the effect it lacks"
}

pub fn a_guard_without_an_opening_is_refused_by_the_database_test() -> Nil {
  use <- owned_test.run(60_000)
  let database = database_support.new_database(on: database_support.shared())
  list.each(
    [
      "insert into creature_kind (creature_id, respawn_ms, attack_spell4_id, attack_interval_ms, guard_spell4_id, source) values (73464, 5000, 5649, 1500, 85474, 'server_choice')",
      "insert into creature_kind (creature_id, respawn_ms, attack_spell4_id, attack_interval_ms, opening_spell4_id, source) values (73464, 5000, 5649, 1500, 85472, 'server_choice')",
    ],
    fn(bad) {
      let assert Error(failed) =
        database_support.psql(
          with: database_support.settings(),
          database:,
          arguments: ["-c", bad],
        )
        as "the database refuses a guard without an opening and an opening without a guard"
      assert string.contains(
        failed.output,
        "creature_kind_guard_and_opening_together",
      )
        as "the refusal names its constraint"
    },
  )
}

pub fn kinds_put_under_a_key_are_read_back_test() -> Nil {
  use <- owned_test.run(60_000)
  let key = owned_key.new_key()
  let kinds =
    Kinds(
      default: Kind(
        respawn_ms: 60_000,
        attack_spell4_id: Spell4Id(5649),
        alternate_spell4_ids: [],
        attack_interval_ms: 1500,
        guard: option.None,
        specials: [],
      ),
      no_strike: set.new(),
      by_creature: dict.from_list([
        #(
          73_464,
          Kind(
            respawn_ms: 5000,
            attack_spell4_id: Spell4Id(5649),
            alternate_spell4_ids: [],
            attack_interval_ms: 1500,
            guard: option.None,
            specials: [],
          ),
        ),
      ]),
    )
  content_creature_kind.put(key:, kinds:)
  assert content_creature_kind.kinds(key:) == kinds
    as "one term for the whole table, put once"
  assert content_creature_kind.table == "creature_kind"
  owned_key.erase(key)
  // The no-strike set the kinds are selected with survives the put and the read.
  let assert Ok(selected_kinds) =
    creature_kind.select(
      boss_rows: [],
      rows: [default_row],
      special_rows: [],
      auto_attack_rows: [],
      no_strike: set.from_list([73_464, 73_499]),
      tables: fixture_tables.shared(),
    )
  let no_strike_key = owned_key.new_key()
  content_creature_kind.put(key: no_strike_key, kinds: selected_kinds)
  let read = content_creature_kind.kinds(key: no_strike_key)
  assert read.no_strike == set.from_list([73_464, 73_499])
    as "the no-strike set comes back from the term"
  assert creature_kind.never_strikes(kinds: read, creature2_id: 73_499)
  owned_key.erase(no_strike_key)
}

pub fn a_creature_kind_row_holds_its_guard_and_opening_spells_both_or_neither_test() -> Nil {
  use <- owned_test.run(5000)
  let returned =
    sql.LoadCreatureKindsRow(
      creature_id: 73_464,
      respawn_ms: 5000,
      attack_spell4_id: 5649,
      attack_interval_ms: 1500,
      guard_spell4_id: option.None,
      opening_spell4_id: option.None,
    )
  let half_set =
    Error(Refusal(
      table: "creature_kind",
      row: RowId(73_464),
      rule: "a guard and an opening are both set or both left out",
    ))
  list.each(
    [
      #(
        "a guard and no opening",
        sql.LoadCreatureKindsRow(
          ..returned,
          guard_spell4_id: option.Some(85_474),
        ),
        half_set,
      ),
      #(
        "an opening and no guard",
        sql.LoadCreatureKindsRow(
          ..returned,
          opening_spell4_id: option.Some(85_472),
        ),
        half_set,
      ),
      #(
        "a guard and an opening",
        sql.LoadCreatureKindsRow(
          ..returned,
          guard_spell4_id: option.Some(85_474),
          opening_spell4_id: option.Some(85_472),
        ),
        Ok(Row(
          creature_id: 73_464,
          respawn_ms: 5000,
          attack_spell4_id: 5649,
          attack_interval_ms: 1500,
          guard: option.Some(creature_kind.GuardSpells(
            guard_spell4_id: 85_474,
            opening_spell4_id: 85_472,
          )),
        )),
      ),
      #(
        "neither",
        returned,
        Ok(Row(
          creature_id: 73_464,
          respawn_ms: 5000,
          attack_spell4_id: 5649,
          attack_interval_ms: 1500,
          guard: option.None,
        )),
      ),
    ],
    fn(row) {
      let #(reason, returned, expected) = row
      assert content_creature_kind.row_of(row: returned) == expected as reason
    },
  )
}

pub fn the_kind_load_names_the_creatures_with_their_own_attack_row_for_the_fight_rule_test() -> Nil {
  use <- owned_test.run(10_000)
  // 73464 has a kind row, 73465 an auto-attack row and 73494 a special row; 73499 has none.
  let assert Ok(kinds) =
    creature_kind.select(
      boss_rows: [],
      no_strike: set.new(),
      rows: [default_row, Row(..default_row, creature_id: 73_464)],
      special_rows: [
        creature_special.Row(
          creature_id: 73_494,
          spell4_id: 55_317,
          order_index: 0,
          cooldown_ms: 10_000,
        ),
      ],
      auto_attack_rows: [
        creature_auto_attack.Row(
          creature_id: 73_465,
          spell4_id: 5649,
          order_index: 0,
        ),
      ],
      tables: fixture_tables.shared(),
    )
  assert creature_kind.has_row(kinds:, creature2_id: 73_464) as "a kind row"
  assert creature_kind.has_row(kinds:, creature2_id: 73_465)
    as "an auto-attack row"
  assert creature_kind.has_row(kinds:, creature2_id: 73_494) as "a special row"
  assert !creature_kind.has_row(kinds:, creature2_id: 73_499)
    as "no row of its own"
  assert !creature_kind.has_row(kinds:, creature2_id: 0)
    as "the default row 0 is no creature's own"
  // The creatures the plan judges to never strike are named for the fight rule the same way.
  let never = fn(no_strike) {
    let assert Ok(kinds) =
      creature_kind.select(
        boss_rows: [],
        no_strike:,
        rows: [default_row],
        special_rows: [],
        auto_attack_rows: [],
        tables: fixture_tables.shared(),
      )
    kinds
  }
  let none = never(set.new())
  let some = never(set.from_list([73_499, 73_465]))
  assert list.all([0, 73_464, 73_465, 73_494, 73_499], fn(creature2_id) {
    !creature_kind.never_strikes(kinds: none, creature2_id:)
  })
    as "an empty set answers false for every creature"
  assert creature_kind.never_strikes(kinds: some, creature2_id: 73_499)
    && creature_kind.never_strikes(kinds: some, creature2_id: 73_465)
    as "a member answers true"
  assert !creature_kind.never_strikes(kinds: some, creature2_id: 73_464)
    && !creature_kind.never_strikes(kinds: some, creature2_id: 0)
    as "a creature outside the set answers false"
}
