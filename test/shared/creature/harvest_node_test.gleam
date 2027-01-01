//// Harvest nodes as spawns (genesis_prime/shared/creature/harvest_node,
//// genesis_prime/shared/creature/spawn). Expected values come from these places.
//// - Creature2 18563 and 24518 (Iron Node, faction 876), 24861 (a tree, faction
////   995) and 26369 (a relic node, faction 996) are CreationTypeEnum 5 and name
////   TradeskillHarvestingInfo rows 1, 2, 9 and 17, whose tiers are of
////   tradeskills 13, 15 and 18.
//// - A creature of health 0 is created dead by the client (`opcode.0x262.creature`).
//// - The reasons a node is not served: no harvesting info, no tier row, the
////   tradeskills 20 (Farmer) and 19 (Fishing), and no health.
//// - A plant is a harvest node no tradeskill gathers: TradeskillHarvestingInfo rows 158 and
////   159 (Creature2 38681 and 38682, Farside) and 120, 166 and 167 (30796, 30798 and 30799,
////   World 51) name no tier and no prerequisite. Row 80 (30872) has prerequisite 10971, row
////   10 names tier 27, which has no TradeskillTier row, and rows 11 and 25 name tiers 58
////   (tradeskill 20, Farmer) and 52 (19, Fishing).
//// - A plant's health: a recorded health is used as it is. Without one it is the formula's.
////   The formula for 38681 at level 15 (`0x1404585c0`) is Base Health 6062.697 x 1.405
////   (archetype 29) x 0.387 (difficulty 1) + 14 x Stamina 98.583 x 0.387 = 3830. The Fallen
////   Trees 30796 to 30799 hold a Base Health of 200 (Creature2OverrideProperties 12013 to
////   12015), and their recorded 416 is the formula's value with it.
//// Loads the client's committed rows, so it runs in CI, but for the whole sweep.

import genesis_prime/data/table/creature2
import genesis_prime/data/table/id.{Creature2Id}
import genesis_prime/data/table/loader/store
import genesis_prime/data/world/spawn_id.{SpawnId}
import genesis_prime/shared/combat/hit
import genesis_prime/shared/creature/creature_faction
import genesis_prime/shared/creature/creature_unit_type
import genesis_prime/shared/creature/harvest_node
import genesis_prime/shared/creature/spawn.{type Row, type Selection}
import gleam/dict
import gleam/int
import gleam/list
import gleam/option.{type Option, None, Some}
import gleam/pair
import gleam/result
import gleam/set
import shared/combat/rating_support
import shared/creature/spawn_support
import support/character_tables
import support/client_tables
import support/fixture_tables
import support/planted_table
import support/whole_data
import tools/owned_test
import unitest

fn selected(rows rows: List(Row), tables tables: store.Tables) -> Selection {
  spawn.select(
    kills: set.new(),
    rows:,
    tables:,
    formulas: rating_support.formulas(),
    kinds: spawn_support.kinds(),
    vendor_creatures: set.new(),
    factions: creature_faction.none(),
  )
}

fn node_row(
  number number: Int,
  creature_id creature_id: Int,
  display display: Int,
  faction faction: Int,
  health health: Option(Float),
) -> Row {
  spawn.Row(
    ..spawn_support.beast_row(number:),
    entity_type: 5,
    creature_id:,
    display_info_id: display,
    faction_id: faction,
    base_faction_id: faction,
    health:,
    level: None,
  )
}

fn unserved(
  selection selection: Selection,
  why why: harvest_node.Unserved,
) -> Int {
  list.flat_map(selection.coverage, fn(world) { world.left_out })
  |> list.filter(fn(entry) { entry.0 == spawn.UnservedNode(why:) })
  |> list.fold(0, fn(sum, entry) { sum + entry.1 })
}

pub fn a_mining_wood_or_relic_spawn_starts_as_a_harvest_node_test() -> Nil {
  use <- owned_test.run(10_000)
  let selection =
    selected(tables: character_tables.content_tables(), rows: [
      node_row(1, 18_563, 27_356, 876, Some(7700.0)),
      node_row(2, 24_861, 24_914, 995, Some(498.0)),
      node_row(3, 26_369, 25_967, 996, Some(616.0)),
      node_row(4, 24_518, 27_356, 876, Some(0.0)),
    ])
  let spawns =
    dict.values(selection.worlds)
    |> list.flat_map(fn(world) { dict.values(world.by_id) })
    |> list.sort(fn(a, b) { int.compare(a.health, b.health) })
  assert list.map(spawns, fn(one) { #(one.id, one.unit_type, one.health) })
    == [
      #(SpawnId(2), creature_unit_type.Harvest, 498),
      #(SpawnId(3), creature_unit_type.Harvest, 616),
      #(SpawnId(1), creature_unit_type.Harvest, 7700),
    ]
    as "the three nodes start with their rows' health and the row of health 0 does not"
  assert list.all(spawns, fn(one) {
    !one.combat.fights && !one.combat.area_pickable
  })
    as "a node never fights and an area ability passes over it"
  assert unserved(selection:, why: harvest_node.NoHealth) == 1
}

const prickly_cactus = 38_681

const iron_node = 18_563

/// Whether the creature's row makes a plant, its TradeskillHarvestingInfo row replaced by
/// `info` where one is given: the rule reads that row and the creation type alone.
fn plant(id id: Int, info info: Option(Int)) -> Bool {
  let read = fn(tables) {
    let assert Ok(creature) = creature2.get(tables:, id: Creature2Id(id))
      as "the fixture holds the creature"
    harvest_node.is_plant(tables:, creature:)
  }
  case info {
    None -> read(fixture_tables.shared())
    Some(row) ->
      fixture_tables.changed(
        table: "Creature2",
        id:,
        with: [#("tradeskillHarvestingInfoId", planted_table.Integer(row))],
        body: read,
      )
  }
}

pub fn a_node_with_no_tradeskill_and_no_prerequisite_is_a_plant_test() -> Nil {
  use <- owned_test.run(60_000)
  let rows = [
    #(prickly_cactus, None, True, "the Prickly Cactus, info row 158"),
    #(38_682, None, True, "the Valo Alera, info row 159"),
    #(30_796, None, True, "a Fallen Tree, info row 120"),
    #(30_798, None, True, "a Fallen Tree, info row 166"),
    #(30_799, None, True, "a Fallen Tree, info row 167"),
    #(30_872, None, False, "no tier, but a prerequisite (info row 80)"),
    #(prickly_cactus, Some(10), False, "tier 27, which has no row"),
    #(prickly_cactus, Some(11), False, "a Farmer node"),
    #(prickly_cactus, Some(25), False, "a Fishing node"),
    #(iron_node, None, False, "an Iron Node"),
  ]
  list.each(rows, fn(row) {
    let #(id, info, expected, why) = row
    assert plant(id:, info:) == expected as why
  })
}

pub fn a_plant_starts_with_and_without_a_recorded_health_test() -> Nil {
  use <- owned_test.run(60_000)
  let selection =
    selected(tables: character_tables.content_tables(), rows: [
      node_row(1, prickly_cactus, 27_950, 988, None),
      node_row(2, 30_796, 27_585, 988, Some(416.0)),
      node_row(3, iron_node, 27_356, 876, None),
      node_row(4, 30_872, 29_587, 692, Some(416.0)),
    ])
  let spawns =
    dict.values(selection.worlds)
    |> list.flat_map(fn(world) { dict.values(world.by_id) })
    |> list.sort(fn(a, b) { int.compare(a.health, b.health) })
  assert list.map(spawns, fn(one) {
      #(one.id, one.unit_type, one.health, one.max_health)
    })
    == [
      #(SpawnId(2), creature_unit_type.Plant, 416, 416),
      #(SpawnId(1), creature_unit_type.Plant, 3830, 3830),
    ]
    as "the tree keeps its recorded health, the cactus gets the formula's, and neither the ore node with none nor the deposit starts"
  assert list.all(spawns, fn(one) {
    !one.combat.fights
    && one.combat.area_pickable
    && one.combat.defence != hit.unprotected
  })
    as "a plant never fights, an area picks it and it keeps its defence"
  assert unserved(selection:, why: harvest_node.NoHealth) == 1
    as "the ore node with no health"
  assert unserved(selection:, why: harvest_node.NoTradeskillTier) == 1
    as "the deposit with a prerequisite"
}

pub fn every_harvest_spawn_starts_or_is_left_out_with_its_reason_test() -> Nil {
  use <- owned_test.run(60_000)
  use <- unitest.tag("world_data")
  use <- whole_data.sweep(needs: [whole_data.client_tables()])
  let tables = client_tables.every_table()
  let looks = spawn.looks(tables:)
  // A creature whose display group has no entry gets no row here: a row names its display, and
  // there is none to name.
  let shown =
    creature2.all(tables)
    |> list.filter(fn(row) {
      creature_unit_type.of_creation_type(row.creation_type_enum)
      == creature_unit_type.Harvest
    })
    |> list.filter_map(fn(creature) {
      spawn.first_display(looks:, group: creature.creature2_display_group_id)
      |> result.map(fn(display) { #(creature, display) })
    })
  let nodes = list.map(shown, pair.first)
  let rows =
    list.index_map(shown, fn(node, index) {
      let #(creature, display) = node
      node_row(
        number: index + 1,
        creature_id: creature.id,
        display:,
        faction: creature.faction_id,
        health: Some(100.0),
      )
    })
  let selection = selected(tables:, rows:)
  let started =
    dict.values(selection.worlds)
    |> list.fold(0, fn(sum, world) { sum + dict.size(world.by_id) })
  let served =
    list.count(nodes, fn(creature) {
      result.is_ok(harvest_node.of_creature(tables:, creature:))
      || harvest_node.is_plant(tables:, creature:)
    })
  assert selection.refusals == [] as "no node row fails the load"
  assert started == served
    as "every node of a served tradeskill and every plant starts"
  list.each(
    [
      harvest_node.NoHarvestingInfo,
      harvest_node.NoTradeskillTier,
      harvest_node.Farming,
      harvest_node.Fishing,
    ],
    fn(why) {
      assert unserved(selection:, why:)
        == list.count(nodes, fn(creature) {
          harvest_node.of_creature(tables:, creature:) == Error(why)
          && !harvest_node.is_plant(tables:, creature:)
        })
        as "each other node is counted under its reason"
    },
  )
  assert unserved(selection:, why: harvest_node.OtherTradeskill) == 0
    as "no node names a tradeskill the design does not list"
}
