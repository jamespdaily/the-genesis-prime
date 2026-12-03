//// Facts about the client's own files that tests of the committed and planted
//// tables rely on: the labels and genders the client holds, the content tables
//// the content load reads from the committed rows, and the spawns they select
//// against the client's. Skipped where `GENESIS_NO_CLIENT=1`, as
//// every test of the real files is.

import genesis_prime/data/table/character_customization
import genesis_prime/data/table/character_customization_label
import genesis_prime/data/table/creature2
import genesis_prime/data/table/creature2_outfit_info
import genesis_prime/data/table/faction2
import genesis_prime/data/table/faction2_relationship
import genesis_prime/data/table/id.{
  CharacterCustomizationLabelId, Creature2Id, Spell4Id,
}
import genesis_prime/data/table/spell4
import genesis_prime/data/table/world
import genesis_prime/data/world/spawn_id.{SpawnId}
import genesis_prime/shared/creature/creature_faction
import genesis_prime/shared/creature/spawn
import gleam/dict
import gleam/list
import gleam/set
import shared/combat/rating_support
import shared/creature/spawn_support
import support/character_tables
import support/client_tables
import tools/owned_test
import unitest

pub fn the_clients_labels_end_at_27_and_its_customization_rows_hold_genders_0_and_1_only_test() -> Nil {
  use <- owned_test.run(60_000)
  use <- unitest.guard(client_tables.present())
  let real = client_tables.shared()
  assert character_customization_label.get(
      tables: real,
      id: CharacterCustomizationLabelId(28),
    )
    == Error(Nil)
    as "the client's CharacterCustomizationLabel has no row 28, which tests use as a label with no row"
  assert list.all(character_customization.all(real), fn(row) { row.gender < 2 })
    as "the client's CharacterCustomization table has rows for genders 0 and 1 only"
}

// T3c-1 test 2
pub fn the_content_tables_are_the_content_load_of_the_committed_files_over_the_shared_load_test() -> Nil {
  use <- owned_test.run(60_000)
  use <- unitest.tag("registry")
  let content = character_tables.content_tables()
  // The client's Faction2 holds 1189 rows and Faction2Relationship 1964, and the
  // tests' maps run in, and the quest rows' zones are in, the Worlds the fixture keeps
  // (`fixture_tables_test`, against the client's own tables).
  assert list.length(faction2.all(content)) == 1189
    as "the content load read the committed Faction2 file"
  assert list.length(faction2_relationship.all(content)) == 1964
    as "the content load read the committed Faction2Relationship file"
  assert list.map(world.all(content), fn(row) { world.id(row).value })
    == [
      22,
      51,
      426,
      625,
      790,
      825,
      860,
      870,
      930,
      983,
      990,
      1061,
      1068,
      1138,
      1149,
      1181,
      1229,
      1232,
      1233,
      1263,
      1319,
      1323,
      1333,
      1387,
      1393,
      1421,
      1437,
      1463,
      1537,
      1606,
      1627,
      1629,
      1634,
      1658,
      1833,
      1892,
      1894,
      1895,
      1901,
      1982,
      2149,
      2161,
      2166,
      2173,
      2183,
      2188,
      2189,
      2352,
      2967,
      2979,
      2988,
      2997,
      3009,
      3023,
      3045,
      3094,
      3173,
      3176,
      3180,
      3335,
      3404,
      3406,
      3460,
    ]
    as "the content load read the committed World file: the fixture's World ids"
  assert character_tables.content_worlds()
    == [
      22,
      51,
      426,
      625,
      790,
      825,
      860,
      870,
      930,
      983,
      990,
      1061,
      1068,
      1138,
      1149,
      1181,
      1229,
      1232,
      1233,
      1263,
      1319,
      1323,
      1333,
      1387,
      1393,
      1421,
      1437,
      1463,
      1537,
      1606,
      1627,
      1629,
      1634,
      1658,
      1833,
      1892,
      1894,
      1895,
      1901,
      1982,
      2149,
      2161,
      2166,
      2173,
      2183,
      2188,
      2189,
      2352,
      2967,
      2979,
      2988,
      2997,
      3009,
      3023,
      3045,
      3094,
      3173,
      3176,
      3180,
      3335,
      3404,
      3406,
      3460,
    ]
    as "the worlds a test's map may run in are the fixture's World ids"
  assert list.map(creature2_outfit_info.all(content), fn(row) {
      creature2_outfit_info.id(row).value
    })
    == [
      7475, 7480, 7491, 7594, 7799, 7800, 7801, 7803, 7804, 7805, 7806, 7807,
      7891, 7909, 7912, 7915, 7943, 7978, 7980, 8009, 8078, 8155, 8201, 8563,
      8599, 8612, 8632, 8774, 8775, 8832, 8843, 8952, 8978, 8979, 8980, 8981,
      8983, 8984, 8985, 8991, 8998, 9000, 9003, 9004, 9005, 9006, 9016, 9018,
      9024, 9027, 9029, 9035, 9039, 9040, 9042, 9043, 9052, 9054, 9057, 9058,
      9063, 9064, 9065, 9066, 9068, 9073, 9074, 9075, 9077, 9078, 9080, 9082,
      9086, 9094, 9103, 9104, 9107, 9114, 9134, 9137, 9149, 9152, 9154, 9160,
      9170, 9171, 9178, 9179, 9182, 9183, 9184, 9194, 9195, 9197, 9201, 9203,
      9204, 9252, 9253, 9285, 9350, 9351, 9361, 9374, 9382, 9410, 9411, 9422,
      9424, 9430, 9432, 9480, 9481, 9482, 9488, 9497, 9527, 9548, 9549, 9559,
      9659, 9700, 9739, 9777, 9796, 9804, 9806, 9824, 9909, 10_101, 10_104,
      10_231, 10_329, 10_342, 10_372, 10_596,
    ]
    as "Creature2OutfitInfo holds the rows the committed outfit groups point to, 8952 being the one Dorian Walker's group points to, 9029 the one Supplier Ingavak's group 9725 points to, 9064 the one group 9756 points to (Creature2 11063, 12959 and 16622), 9065 the one Creature2 11066's group 9757 points to, 9074 the one Creature2 57050's group 9766 points to, 9080 the one Creature2 74861's group 9772 points to, and 9057 the one Creature2 74778's group points to (Chancellor Juro Takigurian, the talk of objective 21347), and 9777 the one group 10505 points to, which Mazzu, Razzu and Darru share, 9739 and 9824 the two group 10539 points to (Creature2 73492 and 73567), 9796 the one group 10572 points to (Creature2 73473 and 73566), 8009 the one group 8704 points to (Creature2 53445), and the one each creature of the type 23 objectives' groups points to: Creature2 52900 to 52905 (9258, 9470, 9307, 9327, 8896 and 9294, the captives of quest 9122's group 8374), 16645 to 16647 (9024, group 9720), 24310 (9003, group 9699), and 30826 and 30827 (9659, group 10408), and the one each creature of the cast objectives' groups points to: Creature2 34081 (9052, group 9747) and 41604 (9152, group 9839), and the one Creature2 17107's group 8604 points to (7909), and the one Creature2 73604's group 9809 points to (9114), and the one Creature2 32852's group 9770 points to (9078), and the four Creature2 28112's group 10250 points to (8983, 9480, 9481 and 9482), and the ones the groups of the creatures that receive the fixture's quests point to, and the ones the groups of the kill table's pane creatures and their quests' receivers point to, and the ones the groups of the click table's pane creatures and their quests' receivers point to, and 7800, 7804 and 7805 the ones the groups of the Crash Site bodies (Creature2 13277, 50716 and 50717) point to, and the ones the groups of the creatures with a spawn row in the landing worlds 426 and 1387 (the bot measure's spawn fixtures) and of the creatures that give, receive or animate the starting zones' quests point to"
  let shared = character_tables.shared()
  assert creature2.get(tables: content, id: Creature2Id(73_464))
    == creature2.get(tables: shared, id: Creature2Id(73_464))
    as "the shared load's rows are in the content load's tables as they were"
  assert spell4.get(tables: content, id: Spell4Id(5649))
    == spell4.get(tables: shared, id: Spell4Id(5649))
    as "the shared load's spell rows are in the content load's tables as they were"
}

pub fn the_committed_creature_and_faction_rows_select_the_spawns_the_clients_rows_select_test() -> Nil {
  use <- owned_test.run(120_000)
  use <- unitest.guard(client_tables.present())
  // Every faction a test names (the player factions 166 and 167, 189, 174, 219,
  // 1441, 1442 and no faction) for both training creatures, selected against the
  // committed content tables and against the client's own: the spawns that start
  // carry the same values, and the coverage is the same.
  let rows =
    list.index_map([0, 166, 167, 189, 174, 219, 1441, 1442], fn(faction, index) {
      list.map([73_464, 73_465], fn(creature) {
        spawn.Row(
          ..spawn_support.beast_row(number: index * 2 + creature - 73_463),
          creature_id: creature,
          display_info_id: case creature {
            73_464 -> 26_565
            _ -> 26_578
          },
          faction_id: faction,
          base_faction_id: faction,
        )
      })
    })
    |> list.flatten
  let formulas = rating_support.formulas()
  let kinds = spawn_support.kinds()
  let planted =
    spawn.select(
      rows:,
      tables: character_tables.content_tables(),
      formulas:,
      kinds:,
      vendor_creatures: set.new(),
      factions: creature_faction.none(),
    )
  let real =
    spawn.select(
      rows:,
      tables: client_tables.every_table(),
      formulas:,
      kinds:,
      vendor_creatures: set.new(),
      factions: creature_faction.none(),
    )
  assert planted.refusals == [] && real.refusals == []
    as "no row is refused by either"
  assert planted.coverage == real.coverage
    as "the same rows start and are left out, for the same reasons"
  let assert Ok(planted_world) = dict.get(planted.worlds, 3460)
  let assert Ok(real_world) = dict.get(real.worlds, 3460)
  assert planted_world.by_id == real_world.by_id
    as "the spawns that start carry the same values: Base Health, level, faction, display"
  assert dict.has_key(planted_world.by_id, SpawnId(1))
    && dict.has_key(real_world.by_id, SpawnId(1))
    as "faction 0 starts in both: the client reads it as Neutral to both player factions (`0x14045a950.faction_zero`)"
}
