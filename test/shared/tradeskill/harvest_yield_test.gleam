//// The content of the harvest nodes over every node of the client's tables
//// (genesis_prime/shared/tradeskill/harvest_yield, migration 0104). The rule of a
//// served node: its TradeskillTier row has a primary yield, and the server reads
//// its TradeskillHarvestingInfo prerequisite (8038 is a type 19 condition, 35190
//// a type 19 and a level condition).

import genesis_prime/data/table/creature2
import genesis_prime/root/content/harvest as content_harvest
import genesis_prime/shared/creature/creature_unit_type
import genesis_prime/shared/creature/harvest_node
import genesis_prime/shared/quest/prerequisite
import genesis_prime/shared/spell/activate
import genesis_prime/shared/tradeskill/harvest_yield
import genesis_prime/unit/cast/press as cast_press
import genesis_prime/unit/cast/state as cast_state
import gleam/dict
import gleam/list
import gleam/result
import support/client_tables
import support/content_support
import support/database_support
import support/whole_data
import tools/owned_test
import unit/cast/cast_support
import unitest

/// The harvest content of a migrated database, checked against the client's tables.
pub fn migrated_harvest(tables tables) -> harvest_yield.Harvest {
  let database = database_support.new_database(on: database_support.shared())
  let db = content_support.connect(database:)
  let assert Ok(yields) = content_harvest.yields(db:) as "the yields query ran"
  let assert Ok(steps) = content_harvest.steps(db:) as "the steps query ran"
  let assert Ok(grants) = content_harvest.grants(db:) as "the grants query ran"
  let assert Ok(harvest) =
    harvest_yield.select(yields:, steps:, grants:, tables:)
    as "every migrated row names rows of the client's tables"
  harvest
}

pub fn every_served_node_has_a_yield_and_a_readable_gate_test() -> Nil {
  use <- owned_test.run(60_000)
  use <- unitest.tag("world_data")
  use <- whole_data.sweep(needs: [whole_data.client_tables()])
  let tables = client_tables.every_table()
  let harvest = migrated_harvest(tables:)
  let activations = activate.activations(tables:)
  let caster = cast_support.caster()
  let gatherer =
    cast_state.Caster(
      ..caster,
      checker: prerequisite.Checker(
        ..caster.checker,
        tradeskill_tiers: dict.from_list([#(13, 1), #(15, 1), #(18, 1)]),
      ),
    )
  let check =
    activate.checker(
      activations:,
      subject: cast_press.subject_for_use(
        cast: cast_state.new(),
        caster: gatherer,
        unit_id: 1,
        checklist_index: -1,
      ),
    )
  let served =
    creature2.all(tables)
    |> list.filter(fn(row) {
      creature_unit_type.of_creation_type(row.creation_type_enum)
      == creature_unit_type.Harvest
    })
    |> list.filter_map(fn(row) {
      harvest_node.of_creature(tables:, creature: row)
      |> result.map(fn(node) { #(row.id, node) })
    })
  assert served != [] as "the client's tables hold nodes"
  assert list.filter(served, fn(found) {
      harvest_yield.tier(harvest:, tradeskill_tier_id: { found.1 }.tier.id)
      == Error(Nil)
    })
    == []
    as "every served node's tier has a yield"
  assert list.filter(served, fn(found) {
      case { found.1 }.prerequisite_id {
        0 -> False
        prerequisite_id ->
          case check(prerequisite_id) {
            prerequisite.Passes | prerequisite.Fails -> False
            prerequisite.NotRead(..) -> True
          }
      }
    })
    == []
    as "the server reads every served node's prerequisite"
}
