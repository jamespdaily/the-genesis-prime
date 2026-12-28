//// The unit a boss's ground field stands at: its 0x262, what the load makes it of, and its
//// id. A field's Spell4Base names the creature (`creature2IdPositionalAoe`): 39826 names
//// 37388 and 43316 names 43233, each of CreationTypeEnum 10, faction 682 and display group
//// 26126, whose one entry is display 23539 (`table_rows -- Spell4Base`, `-- Creature2`,
//// `-- Creature2DisplayGroupEntry`).

import bots/game_client
import genesis_prime/data/message/static_unit_type
import genesis_prime/data/message/unit_create_static
import genesis_prime/data/table/id.{Creature2Id}
import genesis_prime/shared/creature/creature_combat
import genesis_prime/shared/creature/field_unit.{FieldUnit}
import genesis_prime/shared/creature/spawn
import genesis_prime/shared/creature/static_object
import genesis_prime/shared/unit/unit_id_range
import genesis_prime/shared/unit/unit_news
import genesis_prime/unit/sight/frames as connection_frames
import gleam/list
import gleam/option.{type Option, Some}
import gleam/string
import qcheck
import shared/creature/spawn_support
import support/boss_fight_support
import support/character_tables
import support/fixture_tables
import support/place_support
import support/planted_table.{Integer}
import tools/owned_test

const stormtalon = 17_163

const ondu = 28_721

const storm = 39_826

const splatter = 43_316

/// The display of the one entry of display group 26126.
const invisible_display = 23_539

fn invisible(creature_id: Int) -> field_unit.FieldUnit {
  FieldUnit(
    creature_id: Creature2Id(creature_id),
    display_info_id: invisible_display,
    faction_id: 682,
  )
}

pub fn a_field_unit_has_the_clients_bytes_test() -> Nil {
  use <- owned_test.run(60_000)
  let unit_id = 0x2000_0e01
  let frame =
    connection_frames.object_created_frame(unit: field_unit.create(
      unit: invisible(37_388),
      unit_id:,
      place: place_support.at(
        world_id: 3460,
        world_zone_id: spawn_support.warfare_woods,
        x: 4.0,
        y: 1.0,
        z: -2.0,
      ),
      server_time_estimate_start: 5000,
    ))
  assert frame.message_id == 0x0262
  let assert Ok(made) = unit_create_static.decode(frame.body)
    as "opcode.0x262.simple: a type 10 unit's create"
  assert made.unit_id == unit_id
  assert static_unit_type.to_value(made.unit_type) == 10
  assert made.creature_id == 37_388 && made.checklist_index == 0
  assert made.tail.display_info_id == invisible_display
    && made.tail.faction_id == 682
    && made.tail.base_faction_id == 682
  assert made.tail.stats == [] && made.tail.properties == []
    as "no health and no level: the client never creates a type 10 unit dead"
  let assert Ok(game_client.ObjectCreated(
    unit_id: read,
    unit_type: static_object.Simple,
    ..,
  )) = game_client.created_unit(body: frame.body)
    as "the bot's client reads it"
  assert read == unit_id
  assert static_object.standing_at(created: field_unit.create(
      unit: invisible(37_388),
      unit_id:,
      place: place_support.at(
        world_id: 3460,
        world_zone_id: spawn_support.warfare_woods,
        x: 4.0,
        y: 1.0,
        z: -2.0,
      ),
      server_time_estimate_start: 5000,
    ))
    == Ok(#(4.0, 1.0, -2.0))
}

/// The field unit of the boss's one special.
fn unit_of_the_field(spawn_of: List(Int)) -> Option(field_unit.FieldUnit) {
  let assert [creature_id, spell4_id] = spawn_of
  let boss =
    boss_fight_support.boss_of(rows: [
      boss_fight_support.kit_special(creature_id, spell4_id, 0),
    ])
  let assert [special] = boss.combat.specials
  let assert creature_combat.Charged(field: Some(field), ..) =
    special.attack.cast
    as "the special leaves a field"
  field.unit
}

pub fn a_field_loads_with_the_unit_its_base_names_test() -> Nil {
  use <- owned_test.run(60_000)
  assert unit_of_the_field([stormtalon, storm]) == Some(invisible(37_388))
  assert unit_of_the_field([ondu, splatter]) == Some(invisible(43_233))

  // Synthetic: Stormtalon's base names no creature, so his field keeps the player it is aimed
  // at.
  {
    use tables <- fixture_tables.changed(table: "Spell4Base", id: 24_059, with: [
      #("creature2IdPositionalAoe", Integer(0)),
    ])
    let boss =
      spawn_support.boss_started(
        tables: character_tables.content_over(tables:),
        rows: [boss_fight_support.kit_special(stormtalon, storm, 0)],
      )
    let fight = boss_fight_support.fought_by(spawn: boss)
    let fight = boss_fight_support.run(fight, 1500)
    assert boss_fight_support.one_cast(fight, storm).primary_target_unit_id
      == boss_fight_support.unit_of(1)
    assert list.all(boss_fight_support.news(fight), fn(said) {
      case said.1 {
        unit_news.FieldStood(..) -> False
        _ -> True
      }
    })
  }

  // Synthetic: the creature the base names, or its display, is not in the tables, or the
  // creature is no unit of type 10.
  list.each(
    [
      #("Spell4Base", 24_059, "creature2IdPositionalAoe", 999_999),
      #("Creature2", 37_388, "creature2DisplayGroupId", 999_999),
      #("Creature2", 37_388, "CreationTypeEnum", 0),
    ],
    fn(case_) {
      let #(table, id, column, value) = case_
      use tables <- fixture_tables.changed(table:, id:, with: [
        #(column, Integer(value)),
      ])
      let assert Error(refusal) =
        spawn_support.special_creature_over(
          tables: character_tables.content_over(tables:),
          number: 1,
          creature_id: stormtalon,
          spell4_id: storm,
        )
        as "the load fails"
      assert string.contains(spawn.describe_refusal(refusal:), "Spell4 39826")
        as "and names the spell"
    },
  )
}

/// A creature's unit id, one a map gives.
fn map_unit_id() -> qcheck.Generator(Int) {
  qcheck.bounded_int(from: 1, to: unit_id_range.unit_id_limit - 1)
}

pub fn a_field_units_id_is_no_bots_pets_mounts_or_other_bosss_test() -> Nil {
  use <- owned_test.run(60_000)
  use #(creature, other, cast_number) <- qcheck.given(qcheck.tuple3(
    map_unit_id(),
    map_unit_id(),
    qcheck.bounded_int(from: 0, to: 100_000),
  ))
  let id = unit_id_range.field_unit_id(creature:, cast_number:)
  assert id >= 0x2000_0000 && id < unit_id_range.bot_id_first
    as "above the loot ids and below the bots'"
  assert unit_id_range.bot_owner(unit_id: id) == Error(Nil)
  assert !unit_id_range.is_mount(unit_id: id)
  assert creature == other
    || unit_id_range.field_unit_id(creature: other, cast_number:) != id
    as "no other boss has it"
  assert unit_id_range.field_unit_id(creature:, cast_number: cast_number + 1)
    != id
    as "the next cast's field has its own"
}
