//// The boss_ability table's rows and their load (`genesis_prime/shared/creature/boss_ability`,
//// `creature_kind` `select`). Expected values come from these places.
//// - The kits of migration 0115 (its header names each guess): Grond (Creature2 32534) strikes
////   with Spell4 37281 and 37282 and casts Buck 40118; Drokk (32536) strikes with 39183 and
////   39184 and casts Tether 39201 and Homing Barrage 39342; Trogun (32531) strikes with 38793
////   and 38794; Gurka (33049) casts Deadly Defilement 44304 and Arcane Bolt 51965.
//// - The client's rows: Spell4 40118 has a castTime of 400; 42764 has an effect of type 17,
////   which neither reading carries.
//// - A creature_special row's refusals (`creature_special`), which a boss's special takes too.

import genesis_prime/data/content/refusal.{Refusal, RowId}
import genesis_prime/data/table/id.{Spell4Id}
import genesis_prime/shared/creature/boss_ability.{type Row, Auto, Row, Special}
import genesis_prime/shared/creature/creature_attack
import genesis_prime/shared/creature/creature_auto_attack
import genesis_prime/shared/creature/creature_kind
import genesis_prime/shared/creature/creature_special
import gleam/int
import gleam/list
import gleam/option
import gleam/set
import gleam/string
import shared/creature/spawn_support
import support/client_tables
import support/content_support
import support/database_support
import support/fixture_tables
import tools/owned_test
import unitest

const grond = 32_534

const gurka = 33_049

/// The default row as migration 0010 leaves it.
const default_row =
  creature_kind.Row(
    creature_id: 0,
    respawn_ms: 60_000,
    attack_spell4_id: 5649,
    attack_interval_ms: 1500,
    guard: option.None,
  )

fn auto_row(creature_id: Int, spell4_id: Int, order_index: Int) -> Row {
  Row(
    creature_id:,
    spell4_id:,
    slot: Auto,
    order_index:,
    first_ms: 0,
    every_ms: 0,
    health_above: 0,
    health_at_most: 100,
  )
}

fn special_row(
  creature_id: Int,
  spell4_id: Int,
  order_index: Int,
  first_ms: Int,
  every_ms: Int,
) -> Row {
  Row(
    creature_id:,
    spell4_id:,
    slot: Special,
    order_index:,
    first_ms:,
    every_ms:,
    health_above: 0,
    health_at_most: 100,
  )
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
    rows: [default_row],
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
      #([Row(..buck(), spell4_id: 42_764)], grond, "Spell4 42764"),
      #([buck(), Row(..buck(), order_index: 1)], grond, "listed twice"),
      #(
        [buck(), Row(..buck(), spell4_id: 39_342)],
        grond,
        "order_index 0 of another special",
      ),
      #(
        [Row(..buck(), health_above: 80, health_at_most: 80)],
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
  let kit_special = fn(spell4_id, cooldown_ms, first_ms) {
    creature_special.Ref(
      spell4_id:,
      cooldown_ms:,
      first_ms:,
      health_above: 0,
      health_at_most: 100,
      reading: creature_attack.BossKit,
    )
  }
  let boss = creature_kind.kind_of(kinds:, creature2_id: grond)
  assert #(boss.attack_spell4_id, boss.alternate_spell4_ids, boss.specials)
    == #(Spell4Id(37_281), [Spell4Id(37_282)], [
      kit_special(40_118, 22_000, 9000),
    ])
    as "the kit's autos and special, not the creature's other rows"
  let without_autos = creature_kind.kind_of(kinds:, creature2_id: gurka)
  assert #(
      without_autos.attack_spell4_id,
      without_autos.alternate_spell4_ids,
      without_autos.specials,
    )
    == #(Spell4Id(5649), [], [
      kit_special(44_304, 17_500, 14_000),
      kit_special(51_965, 6000, 3000),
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

/// The rows of the migrated database's boss_ability table.
fn committed_rows() -> List(Row) {
  let database = database_support.new_database(on: database_support.shared())
  content_support.psql(
    database:,
    sql: "select creature_id, spell4_id, slot, order_index, first_ms, every_ms, health_above, health_at_most from boss_ability order by creature_id, slot, order_index",
  )
  |> string.trim
  |> string.split("\n")
  |> list.map(fn(line) {
    let assert [creature, spell, slot, order, first, every, above, at_most] =
      string.split(line, "|")
      as "a row of eight columns"
    let number = fn(text) {
      let assert Ok(value) = int.parse(text) as "a number"
      value
    }
    Row(
      creature_id: number(creature),
      spell4_id: number(spell),
      slot: case slot {
        "auto" -> Auto
        _ -> Special
      },
      order_index: number(order),
      first_ms: number(first),
      every_ms: number(every),
      health_above: number(above),
      health_at_most: number(at_most),
    )
  })
}

pub fn every_committed_boss_ability_loads_on_its_boss_test() -> Nil {
  use <- owned_test.run(60_000)
  use <- unitest.tag("real_tables")
  use <- unitest.guard(client_tables.present())
  let tables = client_tables.with_content_tables()
  let rows = committed_rows()
  // Each boss: its autos in turn, and its specials as spell, first cast, cooldown and the
  // health above which and at most which it is cast.
  let kits = [
    #(32_531, [38_793, 38_794], []),
    #(32_534, [37_281, 37_282], [#(40_118, 9000, 22_000, 0, 100)]),
    #(32_536, [39_183, 39_184], [
      #(39_201, 12_000, 70_000, 50, 80),
      #(39_342, 5000, 5000, 0, 100),
    ]),
    #(33_049, [5649], [
      #(44_304, 14_000, 17_500, 0, 100),
      #(51_965, 3000, 6000, 0, 100),
    ]),
  ]
  let assert Ok(kinds) =
    creature_kind.select(
      rows: [default_row],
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
      rows: list.index_map(kits, fn(kit, number) {
        spawn_support.creature_row_of(
          tables:,
          number: number + 1,
          creature_id: kit.0,
        )
      }),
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
  assert found == kits as "each boss starts with its kit and nothing else"
  assert list.length(rows) == 11 as "no committed row is left out of the kits"
}
