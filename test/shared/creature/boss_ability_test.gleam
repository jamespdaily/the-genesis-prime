//// The boss_ability table's rows and their load (`genesis_prime/shared/creature/boss_ability`,
//// `creature_kind` `select`). Expected values come from these places.
//// - The kits of migration 0115 (its header names each guess): Grond (Creature2 32534) strikes
////   with Spell4 37281 and 37282 and casts Buck 40118; Drokk (32536) strikes with 39183 and
////   39184 and casts Tether 39201 and Homing Barrage 39342; Trogun (32531) strikes with 38793
////   and 38794; Gurka (33049) casts Deadly Defilement 44304 and Arcane Bolt 51965.
//// - The client's rows: Spell4 40118 has a castTime of 400; 32828 has a damage row with a
////   tickTime, which neither reading carries.
//// - The kits of migration 0141, which replaces those of Grond, Drokk, Trogun and Gurka: the
////   times are bezgelor's Normal times where it has them, else guesses (the migration names
////   each).
//// - The kits of migration 0142, which replaces those of 0130 for Skullcano (its header names
////   each time's source): Thunderfoot (24475), Octog (24486), Mordechai (24489), Gruh'ar
////   (24490) and Tugga (24493).
//// - A creature_special row's refusals (`creature_special`), which a boss's special takes too.

import genesis_prime/data/content/refusal.{Refusal, RowId}
import genesis_prime/data/table/id.{Spell4Id}
import genesis_prime/root/content/boss_ability as content_boss_ability
import genesis_prime/shared/creature/boss_ability.{type Row, Auto, Row, Special}
import genesis_prime/shared/creature/creature_attack
import genesis_prime/shared/creature/creature_auto_attack
import genesis_prime/shared/creature/creature_combat
import genesis_prime/shared/creature/creature_kind
import genesis_prime/shared/creature/creature_special
import genesis_prime/shared/spell/spell_plan
import gleam/dict
import gleam/list
import gleam/set
import gleam/string
import shared/creature/spawn_support
import support/client_tables
import support/content_support
import support/database_support
import support/fixture_tables
import support/planted_table
import tools/owned_test
import unitest

const grond = 32_534

const gurka = 33_049

fn auto_row(creature_id: Int, spell4_id: Int, order_index: Int) -> Row {
  Row(creature_id:, spell4_id:, slot: Auto, order_index:)
}

fn special_row(
  creature_id: Int,
  spell4_id: Int,
  order_index: Int,
  first_ms: Int,
  every_ms: Int,
) -> Row {
  let slot = Special(first_ms:, every_ms:, health_above: 0, health_at_most: 100)
  Row(creature_id:, spell4_id:, slot:, order_index:)
}

/// Grond's Buck, which the load takes.
fn buck() -> Row {
  special_row(grond, 40_118, 0, 9000, 22_000)
}

fn selected(
  boss_rows boss_rows: List(Row),
  special_rows special_rows: List(creature_special.Row),
  auto_attack_rows auto_attack_rows: List(creature_auto_attack.Row),
) -> Result(creature_kind.Kinds, List(refusal.Refusal)) {
  creature_kind.select(
    rows: [spawn_support.default_kind_row],
    special_rows:,
    auto_attack_rows:,
    boss_rows:,
    no_strike: set.new(),
    tables: fixture_tables.shared(),
  )
}

pub fn a_boss_ability_row_the_load_cannot_take_refuses_the_start_test() -> Nil {
  use <- owned_test.run(60_000)
  list.each(
    [
      #(
        [Row(..buck(), creature_id: 999_999)],
        999_999,
        "the client's Creature2 table has no creature 999999",
      ),
      #([Row(..buck(), spell4_id: 32_828)], grond, "Spell4 32828"),
      #([buck(), Row(..buck(), order_index: 1)], grond, "listed twice"),
      #(
        [buck(), Row(..buck(), spell4_id: 39_342)],
        grond,
        "order_index 0 of another special",
      ),
      #(
        [Row(..buck(), slot: Special(9000, 22_000, 80, 80))],
        grond,
        "health window",
      ),
      #([auto_row(grond, 40_118, 0)], grond, "cast time of 400 ms"),
    ],
    fn(case_) {
      let #(rows, creature_id, fragment) = case_
      let assert Error([
        Refusal(table: "boss_ability", row: RowId(refused), rule:),
      ]) = selected(boss_rows: rows, special_rows: [], auto_attack_rows: [])
        as { "one refusal of boss_ability for " <> fragment }
      assert refused == creature_id as fragment
      assert string.contains(rule, fragment) as { fragment <> ": " <> rule }
    },
  )
}

pub fn a_creature_with_boss_abilities_attacks_with_them_alone_test() -> Nil {
  use <- owned_test.run(60_000)
  let roar = fn(creature_id, cooldown_ms) {
    creature_special.Row(
      creature_id:,
      spell4_id: 55_317,
      order_index: 0,
      cooldown_ms:,
    )
  }
  let punch = fn(creature_id) {
    creature_auto_attack.Row(creature_id:, spell4_id: 33_251, order_index: 0)
  }
  let assert Ok(kinds) =
    selected(
      boss_rows: [
        auto_row(grond, 37_282, 1),
        auto_row(grond, 37_281, 0),
        buck(),
        special_row(gurka, 51_965, 1, 3000, 6000),
        special_row(gurka, 44_304, 0, 14_000, 17_500),
      ],
      special_rows: [roar(grond, 10_000), roar(gurka, 10_000)],
      auto_attack_rows: [punch(grond), punch(gurka)],
    )
    as "the rows load"
  let kit_special = fn(spell4_id, cooldown_ms, first_ms, casts) {
    creature_special.Ref(
      spell4_id:,
      cooldown_ms:,
      first_ms:,
      health_above: 0,
      health_at_most: 100,
      reading: creature_attack.BossKit(casts:),
    )
  }
  let boss = creature_kind.kind_of(kinds:, creature2_id: grond)
  assert #(boss.attack_spell4_id, boss.alternate_spell4_ids, boss.specials)
    == #(Spell4Id(37_281), [Spell4Id(37_282)], [
      kit_special(40_118, 22_000, 9000, [37_282, 37_281, 40_118]),
    ])
    as "the kit's autos and special, not the creature's other rows"
  let without_autos = creature_kind.kind_of(kinds:, creature2_id: gurka)
  assert #(
      without_autos.attack_spell4_id,
      without_autos.alternate_spell4_ids,
      without_autos.specials,
    )
    == #(Spell4Id(5649), [], [
      kit_special(44_304, 17_500, 14_000, [51_965, 44_304]),
      kit_special(51_965, 6000, 3000, [51_965, 44_304]),
    ])
    as "a kit with no auto keeps the default attack, not the creature's auto-attack row"
  let assert Error([Refusal(table: "creature_special", ..)]) =
    selected(
      boss_rows: [buck()],
      special_rows: [roar(grond, 500)],
      auto_attack_rows: [],
    )
    as "the creature's other rows are still checked"
  Nil
}

pub fn a_boss_kit_with_a_facility_modification_row_still_loads_test() -> Nil {
  use <- owned_test.run(60_000)
  // Buck 40118 with a FacilityModification row added: a copy of one of its own rows with the
  // effect type 71, which no creature's strike carries, so a boss's kit goes without it
  // (`creature_attack` `omitted`).
  let assert Ok([first, ..]) =
    dict.get(
      spell_plan.effects_by_spell(tables: fixture_tables.shared()),
      40_118,
    )
    as "Buck has effect rows"
  use tables <- fixture_tables.added(
    table: "Spell4Effects",
    copy_of: first.id,
    id: 999_071,
    with: [#("effectType", planted_table.Integer(71))],
  )
  let assert Ok(_) =
    creature_kind.select(
      rows: [spawn_support.default_kind_row],
      special_rows: [],
      auto_attack_rows: [],
      boss_rows: [buck()],
      no_strike: set.new(),
      tables:,
    )
    as "the kit loads with the row left out"
  Nil
}

/// The rows of the database's boss_ability table, read as the load reads them.
fn committed_rows(database database: String) -> List(Row) {
  let assert Ok(rows) =
    content_boss_ability.rows(db: content_support.connect(database:))
    as "the query ran"
  rows
}

pub fn every_committed_boss_ability_loads_on_its_boss_test() -> Nil {
  use <- owned_test.run(60_000)
  use <- unitest.tag("real_tables")
  use <- unitest.guard(client_tables.present())
  let tables = client_tables.with_content_tables()
  let database = database_support.new_database(on: database_support.shared())
  let rows = committed_rows(database:)
  // The creatures whose kit this project chose. A kit of another mark is judged by the load
  // and the starts alone.
  let chosen =
    content_support.ids(
      database:,
      sql: "select creature_id from boss_ability where source = 'server_choice'",
    )
  // Each chosen kit: its autos in turn, and its specials as spell, first cast, cooldown and
  // the health above which and at most which it is cast.
  let kits = [
    #(17_160, [38_818], [
      #(39_935, 6000, 8000, 0, 100),
      #(63_233, 15_000, 30_000, 0, 100),
    ]),
    #(17_163, [39_579], [
      #(39_596, 7000, 10_000, 0, 100),
      #(39_641, 14_000, 35_000, 0, 100),
      #(77_340, 14_000, 35_000, 0, 100),
      #(77_339, 14_000, 35_000, 0, 100),
      #(39_796, 19_000, 35_000, 0, 50),
      #(39_826, 58_000, 60_000, 0, 100),
    ]),
    #(17_166, [70_404, 70_405, 35_474, 35_475], [
      #(34_969, 5000, 30_000, 0, 100),
      #(36_042, 9000, 16_000, 0, 100),
      #(39_730, 10_000, 32_000, 0, 100),
      #(39_684, 20_000, 40_000, 0, 100),
      #(39_682, 0, 60_000, 0, 75),
    ]),
    #(24_475, [5649], [
      #(36_283, 17_000, 30_000, 0, 100),
      #(36_341, 8000, 17_000, 0, 100),
      #(36_309, 4000, 12_000, 0, 100),
      #(36_310, 8000, 12_000, 0, 100),
    ]),
    #(24_486, [36_628, 36_650], [
      #(31_283, 12_000, 32_000, 0, 100),
      #(41_443, 20_000, 26_000, 0, 100),
      #(41_850, 10_000, 20_000, 0, 100),
    ]),
    #(24_489, [38_458, 38_459], [
      #(39_481, 16_000, 30_000, 0, 100),
      #(38_465, 22_000, 38_000, 0, 100),
      #(39_493, 30_000, 45_000, 0, 100),
    ]),
    #(24_490, [70_211, 70_210], [
      #(70_217, 14_000, 26_000, 0, 100),
      #(41_899, 9000, 22_000, 0, 100),
      #(41_901, 6000, 22_000, 0, 100),
    ]),
    #(24_493, [5649], [
      #(36_172, 7000, 24_000, 0, 75),
      #(41_016, 9000, 26_000, 0, 100),
      #(36_097, 3000, 4500, 75, 100),
    ]),
    #(28_600, [42_008], [
      #(42_116, 0, 30_000, 0, 75),
      #(42_345, 2000, 30_000, 0, 75),
      #(42_043, 7000, 7000, 0, 75),
      #(42_039, 12_000, 20_000, 0, 100),
      #(42_095, 30_000, 40_000, 0, 100),
    ]),
    #(28_721, [34_235, 34_236], [
      #(42_420, 9000, 24_000, 0, 100),
      #(43_316, 15_000, 30_000, 0, 100),
    ]),
    #(28_727, [42_063, 42_064], [
      #(42_056, 10_000, 20_000, 0, 100),
      #(63_469, 14_000, 40_000, 0, 100),
    ]),
    #(28_733, [42_051], [
      #(42_059, 12_000, 26_000, 0, 100),
      #(75_935, 16_000, 30_000, 0, 100),
    ]),
    #(28_735, [42_378, 42_379], [
      #(64_823, 0, 600_000, 0, 100),
      #(42_472, 14_000, 28_000, 0, 100),
      #(42_434, 20_000, 30_000, 0, 100),
      #(42_478, 30_000, 60_000, 0, 100),
      #(42_675, 40_000, 60_000, 0, 100),
      #(42_494, 45_000, 45_000, 0, 100),
    ]),
    #(32_531, [38_793, 38_794], [
      #(52_512, 22_000, 33_000, 0, 100),
      #(51_970, 12_000, 17_000, 0, 100),
    ]),
    #(32_534, [37_281, 37_282], [
      #(37_315, 12_000, 30_000, 0, 100),
      #(37_585, 64_000, 30_000, 0, 100),
      #(40_118, 9000, 22_000, 0, 100),
      #(40_117, 21_000, 34_000, 0, 100),
    ]),
    #(32_536, [39_183, 39_184], [
      #(39_201, 12_000, 70_000, 50, 80),
      #(59_041, 13_000, 25_000, 0, 80),
      #(39_342, 5000, 5000, 0, 100),
    ]),
    #(33_049, [5649], [
      #(44_315, 60_000, 60_000, 0, 100),
      #(44_304, 14_000, 17_500, 0, 100),
      #(51_965, 3000, 6000, 0, 100),
    ]),
  ]
  let assert Ok(kinds) =
    creature_kind.select(
      rows: [spawn_support.default_kind_row],
      special_rows: [],
      auto_attack_rows: [],
      boss_rows: rows,
      no_strike: set.new(),
      tables:,
    )
    as "every committed row is taken"
  let spawned =
    spawn_support.started_over_kinds(
      tables:,
      rows: list.index_map(
        boss_ability.creature_ids(rows:),
        fn(creature_id, number) {
          spawn_support.creature_row_of(
            tables:,
            number: number + 1,
            creature_id:,
          )
        },
      ),
      kinds:,
    )
  let found =
    list.map(spawned, fn(spawn) {
      let combat = spawn.combat
      #(
        spawn.creature_id.value,
        list.map([combat.attack, ..combat.alternates], fn(attack) {
          attack.spell4_id.value
        }),
        list.map(combat.specials, fn(special) {
          #(
            special.attack.spell4_id.value,
            special.first_ms,
            special.cooldown_ms,
            special.health_above,
            special.health_at_most,
          )
        }),
      )
    })
  assert list.filter(found, fn(kit) { list.contains(chosen, kit.0) }) == kits
    as "each boss starts with its kit and nothing else"
  list.each(spawned, fn(spawn) {
    let listed =
      list.map(spawn.combat.specials, fn(special) { special.attack.spell4_id })
    let started =
      list.flat_map(spawn.combat.specials, fn(special) {
        creature_combat.gos_of(cast: special.attack.cast)
        |> list.flat_map(fn(go) { go.starts })
        |> list.map(fn(child) { child.attack.spell4_id })
      })
    assert !list.any(started, list.contains(listed, _))
      as "no kit lists a spell another of its spells starts"
  })
  assert list.filter(boss_ability.creature_ids(rows:), list.contains(chosen, _))
    == list.map(kits, fn(kit) { kit.0 })
    as "no chosen row is of a creature left out of the kits"
}
