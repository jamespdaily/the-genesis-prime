//// What gathering gives: the items of each tradeskill tier's nodes, the health step by which
//// a node's size is read and the quest objective at which each gathering tool is given. Read
//// from the content tables `harvest_yield`, `harvest_node_step` and `harvest_tool_grant` at
//// start (genesis_prime/root/content/harvest); the client's tables hold no yield, so each row
//// has its `source`.
////
//// ```
//// content.load: the queries' rows ─▶ select(yields, steps, grants, tables) ─▶ Harvest | refusals
//// ```
////
//// - **Secondaries** each roll alone, with chance `drops` of `of`.
//// - **The counts** are a marked guess: wood gives 2 to 4 of its primary. Ore and relic give
////   2 to 5 by the node's size, its maximum health over its step: size 2 gives 2, 3 gives 3 or
////   4, 4 gives 4 or 5, 5 gives 5. A node whose health is no multiple of 2 to 5 steps gives 2
////   to 4. A secondary gives 1.
////
//// | Point | What happens |
//// |---|---|
//// | a row names a TradeskillTier, Item2, Creature2 or QuestObjective the client's table lacks | the load stops, naming the table and the row |
//// | a tier has secondaries and no primary | the load stops, naming the tier |
//// | a served node's tier has no rows | it gives nothing; `every_served_node_has_a_yield_and_a_readable_gate_test` names it |

import genesis_prime/data/content/refusal.{type Refusal, Refusal, RowId}
import genesis_prime/data/table/creature2
import genesis_prime/data/table/id.{
  type Item2Id, Creature2Id, Item2Id, QuestObjectiveId, TradeskillTierId,
}
import genesis_prime/data/table/item2
import genesis_prime/data/table/loader/store as table_store
import genesis_prime/data/table/quest_objective
import genesis_prime/data/table/tradeskill_tier
import genesis_prime/platform/random
import genesis_prime/shared/creature/harvest_node.{
  type Gathering, Mining, RelicHunter, Survivalist,
}
import gleam/bool
import gleam/dict.{type Dict}
import gleam/int
import gleam/list
import gleam/result

/// The yields table's name in a refusal.
pub const yield_table = "harvest_yield"

/// The node steps table's name in a refusal.
pub const step_table = "harvest_node_step"

/// The tool grants table's name in a refusal.
pub const grant_table = "harvest_tool_grant"

/// The role of a yield row whose item every node of its tier gives.
pub const primary_role = "primary"

/// One row of the yields' query.
pub type YieldRow {
  YieldRow(
    tradeskill_tier_id: Int,
    item2_id: Int,
    role: String,
    drops: Int,
    of: Int,
  )
}

/// One row of the node steps' query.
pub type StepRow {
  StepRow(creature_id: Int, level: Int, health_step: Int)
}

/// One row of the tool grants' query.
pub type GrantRow {
  GrantRow(quest_objective_id: Int, item2_id: Int)
}

/// One item of a tier given by chance: `drops` of `of`.
pub type Secondary {
  Secondary(item2_id: Item2Id, drops: Int, of: Int)
}

/// What the nodes of one tier give.
pub type TierYield {
  TierYield(primary: Item2Id, secondaries: List(Secondary))
}

/// The gathering content the load read.
pub opaque type Harvest {
  Harvest(
    tiers: Dict(Int, TierYield),
    steps: Dict(#(Int, Int), Int),
    grants: Dict(Int, Item2Id),
  )
}

/// No tier yields, no node has a step and no objective gives a tool.
pub fn none() -> Harvest {
  Harvest(tiers: dict.new(), steps: dict.new(), grants: dict.new())
}

/// The content the rows make, or every refusal of them.
pub fn select(
  yields yields: List(YieldRow),
  steps steps: List(StepRow),
  grants grants: List(GrantRow),
  tables tables: table_store.Tables,
) -> Result(Harvest, List(Refusal)) {
  let item_known = fn(item2_id) {
    result.is_ok(item2.get(tables:, id: Item2Id(item2_id)))
  }
  let yield_refusals =
    list.filter_map(yields, fn(row) {
      case
        result.is_ok(tradeskill_tier.get(
          tables:,
          id: TradeskillTierId(row.tradeskill_tier_id),
        )),
        item_known(row.item2_id)
      {
        True, True -> Error(Nil)
        False, _ ->
          Ok(Refusal(
            table: yield_table,
            row: RowId(row.tradeskill_tier_id),
            rule: "TradeskillTier has no row of the id",
          ))
        True, False ->
          Ok(Refusal(
            table: yield_table,
            row: RowId(row.tradeskill_tier_id),
            rule: "Item2 has no row " <> int.to_string(row.item2_id),
          ))
      }
    })
  let by_tier = list.group(yields, by: fn(row) { row.tradeskill_tier_id })
  let #(tiers, tier_refusals) =
    dict.fold(by_tier, #(dict.new(), []), fn(found, tier_id, rows) {
      let #(tiers, refusals) = found
      case list.find(rows, fn(row) { row.role == primary_role }) {
        Ok(primary) -> {
          let secondaries =
            rows
            |> list.filter(fn(row) { row.role != primary_role })
            |> list.sort(fn(a, b) { int.compare(a.item2_id, b.item2_id) })
            |> list.map(fn(row) {
              Secondary(
                item2_id: Item2Id(row.item2_id),
                drops: row.drops,
                of: row.of,
              )
            })
          #(
            dict.insert(
              tiers,
              tier_id,
              TierYield(primary: Item2Id(primary.item2_id), secondaries:),
            ),
            refusals,
          )
        }
        Error(Nil) -> #(tiers, [
          Refusal(
            table: yield_table,
            row: RowId(tier_id),
            rule: "the tier has no primary item",
          ),
          ..refusals
        ])
      }
    })
  let step_refusals =
    list.filter_map(steps, fn(row) {
      case creature2.get(tables:, id: Creature2Id(row.creature_id)) {
        Ok(_) -> Error(Nil)
        Error(Nil) ->
          Ok(Refusal(
            table: step_table,
            row: RowId(row.creature_id),
            rule: "Creature2 has no row of the id",
          ))
      }
    })
  let grant_refusals =
    list.filter_map(grants, fn(row) {
      case
        result.is_ok(quest_objective.get(
          tables:,
          id: QuestObjectiveId(row.quest_objective_id),
        )),
        item_known(row.item2_id)
      {
        True, True -> Error(Nil)
        _, _ ->
          Ok(Refusal(
            table: grant_table,
            row: RowId(row.quest_objective_id),
            rule: "QuestObjective has no row of the id, or Item2 none of the tool",
          ))
      }
    })
  case
    list.flatten([
      yield_refusals,
      tier_refusals,
      step_refusals,
      grant_refusals,
    ])
  {
    [] ->
      Ok(Harvest(
        tiers:,
        steps: list.fold(steps, dict.new(), fn(found, row) {
          dict.insert(found, #(row.creature_id, row.level), row.health_step)
        }),
        grants: list.fold(grants, dict.new(), fn(found, row) {
          dict.insert(found, row.quest_objective_id, Item2Id(row.item2_id))
        }),
      ))
    refusals -> Error(refusals)
  }
}

/// What the nodes of the tier give, or none when no row names the tier.
pub fn tier(
  harvest harvest: Harvest,
  tradeskill_tier_id tradeskill_tier_id: Int,
) -> Result(TierYield, Nil) {
  dict.get(harvest.tiers, tradeskill_tier_id)
}

/// The health step of the node of the creature and level, or none.
pub fn health_step(
  harvest harvest: Harvest,
  creature_id creature_id: Int,
  level level: Int,
) -> Result(Int, Nil) {
  dict.get(harvest.steps, #(creature_id, level))
}

/// The tool the objective gives, or none.
pub fn tool_of(
  harvest harvest: Harvest,
  quest_objective_id quest_objective_id: Int,
) -> Result(Item2Id, Nil) {
  dict.get(harvest.grants, quest_objective_id)
}

/// Every tool an objective gives, with the objective's id, in id order.
pub fn grants(harvest harvest: Harvest) -> List(#(Int, Item2Id)) {
  dict.to_list(harvest.grants)
  |> list.sort(fn(a, b) { int.compare(a.0, b.0) })
}

/// The least and most of its primary item a node gives.
pub fn primary_range(
  gathering gathering: Gathering,
  health_step health_step: Result(Int, Nil),
  max_health max_health: Int,
) -> #(Int, Int) {
  let plain = #(2, 4)
  case gathering {
    Survivalist -> plain
    Mining | RelicHunter -> {
      use step <- with_step(health_step, plain)
      use <- bool.guard(when: max_health % step != 0, return: plain)
      case max_health / step {
        2 -> #(2, 2)
        3 -> #(3, 4)
        4 -> #(4, 5)
        5 -> #(5, 5)
        _ -> plain
      }
    }
  }
}

fn with_step(
  step: Result(Int, Nil),
  otherwise: #(Int, Int),
  then: fn(Int) -> #(Int, Int),
) -> #(Int, Int) {
  case step {
    Ok(step) if step > 0 -> then(step)
    Ok(_) | Error(Nil) -> otherwise
  }
}

/// The bytes of entropy the roll of a tier's node takes: one word for the primary's count and
/// one for each secondary.
pub fn draw_bytes(yield yield: TierYield) -> Int {
  { 1 + list.length(yield.secondaries) } * random.word_bytes
}

/// The items a node gives and the count of each, each Item2 once: the primary within `range`,
/// then each secondary its word lands within, in the order of the item ids. `entropy` holds
/// `draw_bytes`, which the caller drew; with no word there is nothing to give.
pub fn roll(
  yield yield: TierYield,
  range range: #(Int, Int),
  entropy entropy: BitArray,
) -> List(#(Item2Id, Int)) {
  case random.words(bytes: entropy) {
    [] -> []
    [first, ..rest] -> rolled(yield:, range:, first:, rest:)
  }
}

fn rolled(
  yield yield: TierYield,
  range range: #(Int, Int),
  first first: Int,
  rest rest: List(Int),
) -> List(#(Item2Id, Int)) {
  let #(least, most) = range
  let primary = #(
    yield.primary,
    least + random.scaled(word: first, count: most - least + 1),
  )
  let secondaries =
    list.zip(yield.secondaries, rest)
    |> list.filter_map(fn(pair) {
      let #(secondary, word) = pair
      case random.scaled(word:, count: secondary.of) < secondary.drops {
        True -> Ok(#(secondary.item2_id, 1))
        False -> Error(Nil)
      }
    })
  list.fold(secondaries, [primary], fn(given, one) {
    case list.key_find(given, one.0) {
      Ok(count) -> list.key_set(given, one.0, count + one.1)
      Error(Nil) -> list.append(given, [one])
    }
  })
}
