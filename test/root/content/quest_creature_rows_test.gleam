//// The creatures that start because a quest's goal names them
//// (genesis_prime/data/world/quest_creature), counted over the whole world database with every
//// place's rows, the rows the load places at the goals' markers and the client's tables. Expected
//// values come from these places.
//// - `QuestObjective.type.3` and `.type.11`: the goals, and the panes of the cast goals.
//// - Factions 219 and 363 are Friendly to both player factions (Faction2Relationship), so a row
//// of such a creature that nothing else needs does not start.
//// - The list is a measurement of those rows and tables, held so that a change to it is seen.

import envoy
import genesis_prime/character/quest/click_objective
import genesis_prime/character/quest/kill_objective
import genesis_prime/data/table/id.{Creature2Id}
import genesis_prime/data/table/loader/store as table_store
import genesis_prime/data/table/quest2
import genesis_prime/data/world/quest_creature
import genesis_prime/data/world/spawn_id.{type SpawnId}
import genesis_prime/data/world/start_place
import genesis_prime/map/objective_spawn
import genesis_prime/root/content/creature_faction as content_creature_faction
import genesis_prime/root/content/creature_set as content_creature_set
import genesis_prime/root/content/vendor as content_vendor
import genesis_prime/shared/combat/rating
import genesis_prime/shared/creature/creature_attack
import genesis_prime/shared/creature/creature_faction
import genesis_prime/shared/creature/creature_set
import genesis_prime/shared/creature/creature_spawn
import genesis_prime/shared/creature/spawn
import genesis_prime/shared/spell/telegraph_entries
import genesis_prime/shared/unit/unit_properties
import gleam/dict.{type Dict}
import gleam/int
import gleam/list
import gleam/option
import gleam/order
import gleam/set
import shared/creature/spawn_support
import support/client_tables
import support/content_support
import support/database_support
import support/whole_data
import tools/import_world_data
import tools/owned_test
import unitest

/// What the two selections over the same rows found: with the goals' creatures, and with the
/// quests taken out of the tables, so that no goal names a creature.
type Measured {
  Measured(
    tables: table_store.Tables,
    with_goals: spawn.Selection,
    without_quests: spawn.Selection,
  )
}

/// A database with the whole world database imported and no place's rows deleted.
fn whole_database() -> String {
  database_support.once("quest_creature_database", fn() {
    let assert Ok(world_data) = envoy.get("GENESIS_WORLD_DATA")
      as "the guard saw GENESIS_WORLD_DATA"
    let database = database_support.new_database(on: database_support.shared())
    let assert Ok(_) =
      import_world_data.import_spawns(
        db: content_support.connect(database:),
        folder: world_data,
      )
      as "the world database imports"
    database
  })
}

fn measured() -> Measured {
  database_support.once("quest_creature_measured", fn() {
    let database = whole_database()
    let db = content_support.connect(database:)
    let tables = client_tables.with_content_tables()
    let assert Ok(set_rows) = content_creature_set.rows(db)
    let assert Ok(sets) = creature_set.select(rows: set_rows, tables:)
    let assert Ok(faction_rows) = content_creature_faction.rows(db)
    let factions = creature_faction.taken_of(rows: faction_rows, tables:)
    let assert Ok(vendor_rows) = content_vendor.vendor_rows(db)
    let vendor_creatures =
      set.from_list(
        list.map(vendor_rows, fn(row) { Creature2Id(row.creature_id) }),
      )
    let kills = content_support.objective_ids(table: kill_objective.table)
    let clicks = content_support.objective_ids(table: click_objective.table)
    let stored = content_support.stored_spawns(database:)
    let placed =
      objective_spawn.place(
        tables:,
        stored:,
        factions:,
        kinds: spawn_support.kinds(),
        kills:,
        clicks:,
        grounds: dict.new(),
      )
    let rows = list.append(stored, objective_spawn.rows_of(placed))
    let formulas = rating.formulas(tables:)
    let select = fn(tables) {
      spawn.select_routed(
        rows:,
        tables:,
        kills:,
        formulas:,
        kinds: spawn_support.kinds(),
        factions:,
        sets:,
        vendor_creatures:,
        bound_of: spawn.no_bound,
        grounds: dict.new(),
      )
    }
    Measured(
      tables:,
      with_goals: select(tables),
      without_quests: select(without_quests(tables)),
    )
  })
}

/// The tables with no quest, so that no quest lists a goal and no goal names a creature.
fn without_quests(tables: table_store.Tables) -> table_store.Tables {
  // No requirement and only the selection's derived values: the server requires some of the
  // quests and derives others of its values from them, which the selection never reads.
  let assert Ok(without) =
    table_store.edit(
      tables:,
      with: [
        table_store.remove_rows(
          quest2.entry(),
          ids: list.map(quest2.all(tables), fn(row) { row.id }),
        ),
      ],
      requirements: [],
      derivations: [
        telegraph_entries.links_derivation(),
        creature_attack.derivation(),
        rating.derivation(),
        unit_properties.derivation(),
      ],
    )
  without
}

/// Every unit of the selection by its spawn row.
fn started(selection: spawn.Selection) -> Dict(SpawnId, creature_spawn.Spawn) {
  dict.values(selection.worlds)
  |> list.flat_map(fn(world) { dict.values(world.by_id) })
  |> list.map(fn(one) { #(one.id, one) })
  |> dict.from_list
}

/// The units that start only with the goals' creatures.
fn added(measured: Measured) -> List(creature_spawn.Spawn) {
  let before = started(measured.without_quests)
  started(measured.with_goals)
  |> dict.filter(fn(id, _) { !dict.has_key(before, id) })
  |> dict.values
}

fn needs() -> List(whole_data.Need) {
  [
    whole_data.client_tables(),
    whole_data.world_content(),
    whole_data.spawn_file_pin(),
  ]
}

pub fn the_creatures_started_because_a_goal_names_them_are_these_test() -> Nil {
  // deadline: the import and two selections over every stored row
  use <- owned_test.run(120_000)
  use <- unitest.tag("world_data")
  use <- whole_data.sweep(needs: needs())
  let measured = measured()
  let goals = quest_creature.named_by_goals(tables: measured.tables)
  let listed =
    added(measured)
    |> list.map(fn(one) {
      #(one.creature_id.value, start_place.world_id(one.place))
    })
    |> list.fold(dict.new(), fn(counts, key) {
      dict.upsert(counts, key, fn(held) { option.unwrap(held, 0) + 1 })
    })
    |> dict.to_list
    |> list.map(fn(entry) {
      let #(#(creature, world), rows) = entry
      let named =
        list.filter_map(goals, fn(goal) {
          case goal.0 == creature {
            True -> Ok(goal.1)
            False -> Error(Nil)
          }
        })
        |> list.sort(int.compare)
      #(creature, named, world, rows)
    })
    |> list.sort(fn(a, b) {
      case int.compare(a.0, b.0) {
        order.Eq -> int.compare(a.2, b.2)
        other -> other
      }
    })
  assert listed
    == [
      #(13_663, [5078], 22, 1),
      #(13_809, [5084], 22, 1),
      #(13_993, [5207], 22, 1),
      #(24_119, [8239], 51, 1),
      #(24_120, [8240], 51, 1),
      #(24_121, [8241], 51, 1),
      #(24_122, [8242], 51, 1),
      #(24_358, [8315], 51, 1),
      #(24_361, [8318], 51, 1),
      #(24_362, [8211], 51, 1),
      #(24_376, [8212, 8322], 51, 1),
      #(26_210, [8857], 51, 1),
      #(26_286, [8933], 51, 16),
      #(26_717, [9047], 51, 1),
      #(30_224, [10_271], 22, 1),
      #(30_808, [10_369, 10_370, 10_371, 10_372], 51, 6),
      #(31_054, [12_521], 51, 20),
      #(31_721, [10_369, 10_370, 10_371, 10_372], 51, 3),
      #(32_970, [12_706], 51, 1),
      #(32_971, [12_708], 51, 1),
      #(32_975, [12_707], 51, 1),
      #(32_994, [12_712], 51, 1),
      #(33_720, [12_840, 12_918], 51, 1),
      #(33_887, [13_061], 51, 1),
      #(34_727, [13_201], 1061, 1),
      #(35_625, [12_987], 51, 1),
      #(37_790, [15_118], 1061, 1),
      #(39_374, [14_405], 22, 1),
      #(41_796, [14_877], 1061, 1),
      #(42_418, [16_114], 1061, 1),
      #(47_030, [16_133], 1061, 1),
      #(48_657, [9793], 22, 1),
      #(51_479, [13_978], 1061, 1),
      #(58_572, [14_703], 22, 1),
      #(58_989, [17_906, 18_045, 18_049], 1061, 2),
      #(62_404, [18_122], 1061, 1),
      #(62_418, [18_267], 1061, 1),
      #(63_359, [18_422, 18_423], 1061, 1),
      #(70_251, [19_002], 1061, 1),
      #(71_582, [19_316], 22, 1),
    ]
    as "the creature, the goals that name it, its world and how many units start"
}
