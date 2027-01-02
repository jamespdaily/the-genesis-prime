//// The data the row bot plays by besides its connection (`row_data`). The expected values
//// are the loaded values themselves: the places and creatures of a world are the places
//// and creatures of the spawns and static objects it holds, and the plan's sources are the
//// tables, landings, kinds and scripts the settings hold.

import bots/bot_measure
import bots/row_data
import genesis_prime/character/quest/objective
import genesis_prime/connection/state as connection_state
import genesis_prime/data/message/create_character
import genesis_prime/data/table/character_creation as creation_table
import genesis_prime/data/table/character_customization
import genesis_prime/data/table/character_customization_label
import genesis_prime/data/table/id.{
  CharacterCreationId, CharacterCustomizationLabelId, Creature2Id,
}
import genesis_prime/data/table/loader/store
import genesis_prime/data/world/start_place.{type Place}
import genesis_prime/root/content/creature_kind as content_creature_kind
import genesis_prime/root/server
import genesis_prime/shared/creature/spawn
import genesis_prime/shared/creature/static_object.{StaticObject}
import gleam/dict
import gleam/erlang/process
import gleam/float
import gleam/int
import gleam/list
import gleam/option
import gleam/set
import load/load_player
import pog
import shared/creature/spawn_support
import support/driven_time
import support/fixture_tables
import support/login_support
import support/place_support
import tools/owned_test
import unit/movement/projector_support

/// A place in World 3460's Warfare Woods at the point.
fn at(x x: Float, y y: Float, z z: Float) -> Place {
  place_support.at(
    world_id: 3460,
    world_zone_id: spawn_support.warfare_woods,
    x:,
    y:,
    z:,
  )
}

pub fn the_shared_places_join_spawn_rows_and_static_objects_by_creature_test() -> Nil {
  use <- owned_test.run(5000)
  let beast = 73_464
  let holoring = 73_416
  let first = at(x: 10.0, y: 1.0, z: 2.0)
  let second = at(x: 20.0, y: 3.0, z: 4.0)
  let third = at(x: 30.0, y: 5.0, z: 6.0)

  // A creature with two spawns: its places list both.
  let two_spawns =
    spawn.world_spawns(
      spawns: [
        spawn_support.beast_at(number: 1, place: first),
        spawn_support.beast_at(number: 2, place: second),
      ],
      objects: [],
    )
  assert row_data.creatures_of(world: two_spawns) == set.from_list([beast])
    as "the creatures of a world with two spawns of one creature are that creature"
  let assert Ok(beast_places) =
    dict.get(row_data.places_of(world: two_spawns), beast)
    as "the places hold the creature of the two spawns"
  assert list.sort(beast_places, fn(left, right) {
      float.compare(left.0, right.0)
    })
    == [#(10.0, 1.0, 2.0), #(20.0, 3.0, 4.0)]
    as "the places of a creature with two spawns list both"
  assert dict.size(row_data.places_of(world: two_spawns)) == 1
    as "the places of two spawns of one creature hold no other creature"

  // A creature with a spawn and a static object: its places join them, the spawn's first.
  let spawn_and_object =
    spawn.world_spawns(
      spawns: [spawn_support.beast_at(number: 1, place: first)],
      objects: [
        StaticObject(
          ..spawn_support.holoring(number: 3, place: second),
          creature_id: Creature2Id(beast),
        ),
        spawn_support.holoring(number: 4, place: third),
      ],
    )
  assert row_data.creatures_of(world: spawn_and_object)
    == set.from_list([beast, holoring])
    as "the creatures of a world hold the creatures of its spawns and of its static objects"
  let places = row_data.places_of(world: spawn_and_object)
  assert dict.get(places, beast) == Ok([#(10.0, 1.0, 2.0), #(20.0, 3.0, 4.0)])
    as "a creature's spawn and static object join in its places, the spawn's first"
  assert dict.get(places, holoring) == Ok([#(30.0, 5.0, 6.0)])
    as "a creature with a static object alone has that object's place"

  // A world with no spawns: no creature, no place.
  assert row_data.creatures_of(world: spawn.no_spawns()) == set.new()
    as "a world with no spawns holds no creature"
  assert row_data.places_of(world: spawn.no_spawns()) == dict.new()
    as "a world with no spawns holds no place"
}

pub fn the_shared_sources_hold_the_tables_landings_kinds_and_scripts_of_the_given_settings_test() -> Nil {
  use <- owned_test.run(5000)
  let tables = fixture_tables.shared()
  let assert Ok(veteran_landing) =
    row_data.veteran_landing_of(tables:, creation_id: 477)
    as "the fixture's tables hold the Exile Medic's start"
  // Settings whose sets differ, so a field read from another one's place is told apart.
  let scripts =
    objective.ScriptRows(
      kills: set.from_list([1]),
      clicks: set.from_list([2]),
      tools: set.from_list([3]),
      virtual_panes: set.from_list([4]),
      virtual_presses: set.from_list([6]),
      uncountable_hidden: set.from_list([5]),
      stored_places: dict.new(),
      touches: [],
    )
  let served =
    login_support.settings(
      pool: pog.default_config(process.new_name("pool")),
      time: driven_time.new(),
    )
  let settings =
    server.Settings(
      ..served,
      game: server.Served(..served.game, settings: fn() {
        connection_state.Settings(
          ..served.game.settings(),
          projector_landings: projector_support.landings(),
          arrival_objectives: set.from_list([21_325]),
          held_objectives: set.from_list([21_356]),
          script_rows: scripts,
          reused_unit_objectives: set.from_list([4470]),
        )
      }),
    )

  let sources = row_data.sources(tables:, settings:, veteran_landing:)

  assert sources.tables == tables as "the sources hold the tables given"
  assert sources.landings == projector_support.landings()
    as "the sources hold the projector landings of the settings"
  assert sources.kinds == content_creature_kind.kinds(settings.world.spawns)
    as "the sources hold the creature kinds the settings' content loaded"
  assert sources.veteran_landing == veteran_landing
    as "the sources hold the Veteran landing given"
  assert sources.zone_family == option.None
    as "the sources hold no starting zone's family: the caller that goes on past the landing sets it"
  assert sources.scripts.arrivals == set.from_list([21_325])
    as "the sources' arrival scripts are the settings' arrival objectives"
  assert sources.scripts.held == set.from_list([21_356])
    as "the sources' held scripts are the settings' held objectives"
  assert sources.scripts.rows == scripts
    as "the sources' script rows are the settings' script rows"
  assert sources.reused == set.from_list([4470])
    as "the sources' reused objectives are the settings' reused unit objectives"
}

/// The faction a CharacterCustomizationLabel row belongs to (faction2Id; 0 for a label of no
/// faction), by label id.
fn faction_of_label(
  tables tables: store.Tables,
  label_id label_id: Int,
) -> Int {
  let assert Ok(label) =
    character_customization_label.get(
      tables:,
      id: CharacterCustomizationLabelId(label_id),
    )
    as "the tables hold the label the customization row names"
  label.faction2_id
}

/// The labels the client's tables give the look of a row's character, in label-id order (the
/// request's labels strictly increase, opcode.0x25b.counts): the CharacterCustomization row of
/// the character's race and sex that holds both values at 1 and whose labels are the row's
/// faction's and one of no faction (603 holds 22, the Exile's, and 2; 4004 holds 21, the
/// Dominion's, and 2; CharacterCustomizationLabel 21 is faction2Id 166, 22 is 167 and 2 is 0).
fn look_labels_of(
  tables tables: store.Tables,
  row row: bot_measure.Row,
) -> List(Int) {
  let assert Ok(creation) =
    creation_table.get(tables:, id: CharacterCreationId(row.creation_id))
    as "the tables hold the CharacterCreation row"
  let held =
    list.filter(character_customization.all(tables), fn(customization) {
      customization.race_id == creation.race_id
      && customization.gender == creation.sex
      && customization.value00 == 1
      && customization.value01 == 1
      && faction_of_label(
        tables:,
        label_id: customization.character_customization_label_id00,
      )
      == row.faction_id
      && faction_of_label(
        tables:,
        label_id: customization.character_customization_label_id01,
      )
      == 0
    })
  let assert [look] = held
    as { row.key <> ": one CharacterCustomization row is the row's look" }
  list.sort(
    [
      look.character_customization_label_id00,
      look.character_customization_label_id01,
    ],
    int.compare,
  )
}

pub fn a_row_asks_for_the_look_of_its_factions_skin_label_and_its_own_creation_row_test() -> Nil {
  use <- owned_test.run(5000)
  let tables = fixture_tables.shared()
  let rows = bot_measure.rows(creations: creation_table.all(tables))
  assert list.any(rows, fn(row) {
      row.faction_id == bot_measure.dominion_faction
    })
    && list.any(rows, fn(row) { row.faction_id == bot_measure.exile_faction })
    as "the measure's rows hold both factions"
  list.each(rows, fn(row) {
    let body =
      load_player.create_request(
        name: "Zed Qu",
        creation_id: row.creation_id,
        labels: row_data.labels(row:),
      )
    let assert Ok(request) = create_character.decode(body)
      as "the request decodes as the client's own"
    assert request.creation_id == row.creation_id
      as { row.key <> ": the request names the row's CharacterCreation row" }
    assert request.customisation_labels == look_labels_of(tables:, row:)
      as {
        row.key <> ": the request asks for the look of its faction's skin label"
      }
  })
}
