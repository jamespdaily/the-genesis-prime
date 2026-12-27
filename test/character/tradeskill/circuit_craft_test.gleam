//// A circuit craft's arithmetic and its tables (`genesis_prime/character/tradeskill/circuit_craft`).
//// Expected values come from these places.
//// - `0x140592140` and `0x140592020`: the failure chance is (used points / full budget scale -
////   1) x 5.0 (GameFormula 1246 datafloat04) x the core factor, held to 0..1, then times 1 less
////   the risk reduction. Used points are the entries' points after their charge plus 0.25
////   (datafloat0) of a socket's points for a property that is not of its element. The core
////   factor is 1 below quality 3, else 1 - 0.05 x (quality - 2) (GameFormula 1247).
//// - `0x140591f30`: the highest chance allowed is 0.3 (datafloat01), times 1 less the risk
////   reduction.
//// - `0x1405e6480`: 1 percent for each count of Entitlement 39 and 15 percent (GameFormula
////   1316) when Entitlement 22 is held.
//// - `0x1405a0660.cost`: an eighth (GameFormula 1257) of the vendor buy price of the item at
////   the core's level. Item2 81404 at level 18 is 10,206 copper, so 1,275.
//// - `opcode.0x854.circuit_words` and `UnitProperty2.itemCraftingGroupFlagBitMask`: property 32
////   is of Air (group 1), 34 of Fire (group 4). Recipe 5617 makes Item2 81404, whose two
////   entries are sockets of share 0.5.
//// - Item2 84107 is a power core of level 18 and quality 2, 82641 of level 10 and quality 3.

import character/character_loot_support
import genesis_prime/character/item/currency
import genesis_prime/character/item/supply_satchel
import genesis_prime/character/tradeskill/circuit_craft
import genesis_prime/character/tradeskill/craft
import genesis_prime/data/message/tradeskill_circuit_finish.{
  type TradeskillCircuitFinish, TradeskillCircuitFinish,
}
import genesis_prime/data/table/id.{Item2Id}
import genesis_prime/data/table/item2
import genesis_prime/data/table/item_stat
import genesis_prime/data/table/tradeskill_schematic2
import genesis_prime/shared/item/item_property
import genesis_prime/shared/spell/craft_spell
import genesis_prime/shared/tradeskill/circuit
import genesis_prime/shared/tradeskill/talent_bonus
import gleam/dict.{type Dict}
import gleam/float
import gleam/int
import gleam/list
import gleam/set
import support/client_tables
import support/fixture_tables
import support/whole_data
import tools/owned_test
import unitest

const output_item = 81_404

const weak_core = 84_107

const rare_core = 82_641

/// Air on entry 0 and Fire on entry 1: 1 + 4 x 8.
const air_fire = 33

/// Air on both entries.
const air_air = 9

/// Properties 32 (Air) on entry 0 and 34 (Fire) on entry 1: the bytes 33 and 35.
const air_and_fire = 0x0100000000002321

fn press(
  core core: Int,
  charges charges: List(Int),
) -> TradeskillCircuitFinish {
  TradeskillCircuitFinish(
    client_cast_id: 7,
    station_unit_id: 40,
    schematic_id: 5617,
    property_word: air_and_fire,
    core_item2_id: core,
    split_step: 0,
    charges: list.map(charges, int.bitwise_and(_, 0xFFFF_FFFF)),
  )
}

fn figures(
  core core: Int,
  charges charges: List(Int),
  groups groups: Int,
  entitlements entitlements: Dict(Int, Int),
) -> circuit_craft.Figures {
  let assert Ok(figures) =
    circuit_craft.figures(
      tables: fixture_tables.shared(),
      output_item2_id: fixture_tables.root("Item2", output_item),
      press: press(core:, charges:),
      socket_groups: groups,
      entitlements:,
      values: untalented(),
    )
    as "the window shows figures for these inputs"
  figures
}

fn close(value value: Float, to to: Float) -> Bool {
  float.loosely_equals(value, with: to, tolerating: 0.00001)
}

pub fn a_circuits_failure_chance_is_the_windows_test() -> Nil {
  use <- owned_test.run(60_000)
  let cases = [
    #("no charge", weak_core, [0, 0, 0, 0, 0], air_fire, 0.0),
    #("one click", weak_core, [1, 0, 0, 0, 0], air_fire, 0.15625),
    #("two clicks", weak_core, [2, 0, 0, 0, 0], air_fire, 0.3125),
    #("one up, one down", weak_core, [1, -1, 0, 0, 0], air_fire, 0.0),
    #("one wrong element", weak_core, [0, 0, 0, 0, 0], air_air, 0.625),
    #("a quality 3 core", rare_core, [1, 0, 0, 0, 0], air_fire, 0.1484375),
    #("two clicks, quality 3", rare_core, [2, 0, 0, 0, 0], air_fire, 0.296875),
  ]
  list.each(cases, fn(row) {
    let #(what, core, charges, groups, chance) = row
    let shown = figures(core:, charges:, groups:, entitlements: dict.new())
    assert close(shown.chance, to: chance) as what
    assert close(shown.highest, to: 0.3) as what
  })
  // Both entitlements: 10 percent for ten counts of 39 and 15 percent for 22.
  let lowered =
    figures(
      core: weak_core,
      charges: [1, 0, 0, 0, 0],
      groups: air_fire,
      entitlements: dict.from_list([#(22, 1), #(39, 10)]),
    )
  assert close(lowered.chance, to: 0.1171875)
    as "a quarter less than 0.15625 with both entitlements"
  assert close(lowered.highest, to: 0.225) as "a quarter less than 0.3"
}

pub fn a_circuits_cost_is_an_eighth_of_the_price_at_the_cores_level_test() -> Nil {
  use <- owned_test.run(60_000)
  let shown =
    figures(
      core: weak_core,
      charges: [0, 0, 0, 0, 0],
      groups: air_fire,
      entitlements: dict.new(),
    )
  assert shown.cost == 1275 as "an eighth of 10,206 copper"
}

/// The word that gives element `group`, at its lowest and highest.
fn words_of(group group: Int) -> #(Int, Int) {
  #(
    character_loot_support.first_word_at(point: group - 1, total: 6),
    character_loot_support.first_word_at(point: group, total: 6) - 1,
  )
}

pub fn the_elements_are_drawn_evenly_over_all_six_test() -> Nil {
  use <- owned_test.run(10_000)
  let sockets = [True, True, False, False, False]
  assert circuit_craft.draw_bytes(sockets:) == 8 as "one word for each socket"
  list.each([1, 2, 3, 4, 5, 6], fn(group) {
    let #(low, high) = words_of(group:)
    assert circuit_craft.elements(sockets:, blocked: [], entropy: <<low:32, high:32>>)
      == group + group * 8
      as "a sixth of the words give each element"
  })
  // The six spans cover every word and are one word apart at most.
  let widths =
    list.map([1, 2, 3, 4, 5, 6], fn(group) {
      let #(low, high) = words_of(group:)
      high - low + 1
    })
  assert int.sum(widths) == 4_294_967_296
  assert list.all(widths, fn(width) { width >= 715_827_882 })
}

pub fn every_circuit_recipe_has_leading_sockets_of_six_elements_and_a_fail_item_test() -> Nil {
  use <- owned_test.run(60_000)
  use <- unitest.tag("world_data")
  use <- whole_data.sweep(needs: [whole_data.client_tables()])
  let tables = client_tables.shared()
  let recipes =
    tradeskill_schematic2.all(tables)
    |> list.filter(fn(schematic) { craft_spell.is_circuit(tables:, schematic:) })
  assert list.length(recipes) == 432
  list.each(recipes, fn(schematic) {
    let label = craft.named(schematic.id)
    let item2_id = schematic.item2_id_output
    let assert Ok(sockets) =
      item_property.crafting_sockets_of(tables:, item2_id:)
      as label
    let #(leading, rest) = list.split_while(sockets, fn(socket) { socket })
    assert leading != [] && !list.contains(rest, True) as label
    let assert Ok(item) = item2.get(tables:, id: Item2Id(item2_id)) as label
    let assert Ok(stat) = item_stat.get(tables:, id: item2.item_stat_id(item))
      as label
    let data = [
      stat.item_stat_data00,
      stat.item_stat_data01,
      stat.item_stat_data02,
      stat.item_stat_data03,
      stat.item_stat_data04,
    ]
    assert list.take(data, list.length(leading))
      == list.map(leading, fn(_) { 63 })
      as label
    assert schematic.item2_id_output_fail != 0 as label
    // The finish finds the tier's row and a place for the item and for the fail item before its
    // roll, so one missing would refuse every finish once the start took the materials.
    let assert Ok(_) = craft.tier_row(tables:, schematic:) as label
    list.each([item2_id, schematic.item2_id_output_fail], fn(item2_id) {
      let assert Ok(_) =
        craft.placed_item(
          tables:,
          schematic_id: schematic.id,
          item2_id:,
          count: 1,
          paid: craft.Paid(taken: [], satchel: []),
          materials: [],
          items: [],
          currencies: currency.from_held(held: []),
          logged: set.new(),
          now_unix_ms: 1_745_526_400_000,
        )
        as label
    })
    // The finish makes the recipe once: no character may ask for more.
    assert craft.most_at_once(tables:, schematic:, knows: fn(_) { True }) == 1
      as label
    assert schematic.output_count == 1 as label
  })
  let cores =
    item2.all(tables)
    |> list.filter(fn(item) {
      item.item2_category_id == circuit_craft.core_category
    })
  assert list.length(cores) == 35
  list.each(cores, fn(core) {
    assert core.equipped_slot_flags == 0 as "a core fits every slot"
    let assert Ok(_) =
      supply_satchel.material_of(tables:, item2_id: Item2Id(core.id))
      as "a core is a satchel material"
  })
}

/// A Weaponsmith's figures for its weapon with no talent.
fn untalented() -> circuit.Values {
  circuit.values(
    tables: fixture_tables.shared(),
    bonuses: talent_bonus.none(),
    tradeskill_id: 1,
    output_type_id: 51,
  )
}
