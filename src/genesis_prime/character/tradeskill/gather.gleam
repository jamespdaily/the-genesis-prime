//// What a player's broken harvest node gives: the items rolled from its tier's yield
//// (genesis_prime/shared/tradeskill/harvest_yield) and the experience of one craft of its tier
//// (TradeskillTier.craftXp), capped as a craft's. A pure decision; the character rule asks the
//// store for it as one write and tells the client when it is saved.
////
//// ```
//// Gathered ─▶ draw_bytes ─▶ (the host draws) ─▶ decide ─▶ Gain ─▶ one CraftItem with nothing taken
//// ```
////
//// | Point | What happens |
//// |---|---|
//// | an item does not fit: the satchel is full for it and the bags cannot take the rest | that item is left out whole and logged (the loot rule, a marked guess); the others and the experience are given |
//// | the node's tier has no yield, or its creature row makes no served node | nothing is given, one warning |
//// | the character holds no active row of the tradeskill | nothing is given, one warning: the unit refuses the gather, so only a tradeskill dropped since reaches this |

import genesis_prime/character/item/currency.{type Currencies}
import genesis_prime/character/item/inventory
import genesis_prime/character/item/supply_satchel
import genesis_prime/character/tradeskill/craft
import genesis_prime/character/vendor/vendor_purchase
import genesis_prime/character/vendor/vendor_trade
import genesis_prime/data/gap
import genesis_prime/data/table/creature2
import genesis_prime/data/table/id.{type Item2Id}
import genesis_prime/data/table/loader/store as table_store
import genesis_prime/platform/store/store.{
  type HeldItem, type HeldMaterial, type HeldTradeskill,
}
import genesis_prime/shared/creature/harvest_node.{type Gathered, type Node}
import genesis_prime/shared/tradeskill/harvest_yield.{
  type Harvest, type TierYield,
}
import gleam/int
import gleam/list
import gleam/result
import gleam/set.{type Set}

/// What one gather asks the store for: the experience held before (`entry`) and after, the
/// satchel's counts and the stacks of the bags.
pub type Gain {
  Gain(
    entry: HeldTradeskill,
    experience_after: Int,
    satchel: List(store.MaterialChange),
    placed: List(store.Placed),
  )
}

/// What the character holds that a gather reads.
pub type Held {
  Held(
    book: List(HeldTradeskill),
    materials: List(HeldMaterial),
    items: List(HeldItem),
    currencies: Currencies,
    logged: Set(String),
  )
}

/// Why a broken node gives nothing.
pub type Nothing {
  /// The node's creature has no Creature2 row.
  NoCreatureRow(creature_id: Int)
  /// Its row makes no node the server serves.
  NotServed(creature_id: Int)
  /// No yield row names its tier.
  NoYield(creature_id: Int)
  /// The character holds no active row of the node's tradeskill.
  NotHeld(tradeskill_id: Int)
}

pub fn describe(nothing nothing: Nothing) -> String {
  let node = fn(creature_id, why) {
    "the node of Creature2 " <> int.to_string(creature_id) <> " " <> why
  }
  case nothing {
    NoCreatureRow(creature_id:) -> node(creature_id, "has no row")
    NotServed(creature_id:) -> node(creature_id, "is no node the server serves")
    NoYield(creature_id:) -> node(creature_id, "has no yield")
    NotHeld(tradeskill_id:) ->
      "the tradeskill " <> int.to_string(tradeskill_id) <> " is not held"
  }
}

/// A decided gather, the lines its left-out items log and the log keys the character has used.
pub type Decided {
  Decided(gain: Gain, lines: List(String), logged: Set(String))
}

fn node_yield(
  tables tables: table_store.Tables,
  harvest harvest: Harvest,
  gathered gathered: Gathered,
) -> Result(#(Node, TierYield), Nothing) {
  let creature_id = gathered.creature_id.value
  use creature <- result.try(
    creature2.get(tables:, id: gathered.creature_id)
    |> result.replace_error(NoCreatureRow(creature_id:)),
  )
  use node <- result.try(
    harvest_node.of_creature(tables:, creature:)
    |> result.replace_error(NotServed(creature_id:)),
  )
  use yield <- result.map(
    harvest_yield.tier(harvest:, tradeskill_tier_id: node.tier.id)
    |> result.replace_error(NoYield(creature_id:)),
  )
  #(node, yield)
}

/// The bytes of entropy the roll of the node takes, or why it gives nothing.
pub fn draw_bytes(
  tables tables: table_store.Tables,
  harvest harvest: Harvest,
  gathered gathered: Gathered,
) -> Result(Int, Nothing) {
  use #(_, yield) <- result.map(node_yield(tables:, harvest:, gathered:))
  harvest_yield.draw_bytes(yield:)
}

/// What the broken node gives the character that holds `held`, rolled from `entropy`, which
/// holds `draw_bytes`, or why it gives nothing.
pub fn decide(
  tables tables: table_store.Tables,
  harvest harvest: Harvest,
  gathered gathered: Gathered,
  held held: Held,
  now_unix_ms now_unix_ms: Int,
  entropy entropy: BitArray,
) -> Result(Decided, Nothing) {
  use #(node, yield) <- result.try(node_yield(tables:, harvest:, gathered:))
  let tradeskill_id = node.tier.trade_skill_id
  use entry <- result.map(
    list.find(held.book, fn(entry) {
      entry.tradeskill_id == tradeskill_id && entry.active
    })
    |> result.replace_error(NotHeld(tradeskill_id:)),
  )
  let range =
    harvest_yield.primary_range(
      gathering: node.gathering,
      health_step: harvest_yield.health_step(
        harvest:,
        creature_id: gathered.creature_id.value,
        level: gathered.level,
      ),
      max_health: gathered.max_health,
    )
  let #(placed, satchel, lines, logged) =
    harvest_yield.roll(yield:, range:, entropy:)
    |> placed_each(tables:, held:, now_unix_ms:)
  Decided(
    gain: Gain(
      entry:,
      experience_after: craft.experience_after(
        tables:,
        tradeskill_id:,
        held: entry.experience,
        gained: node.tier.craft_xp,
      ),
      satchel:,
      placed:,
    ),
    lines:,
    logged:,
  )
}

/// The items after a purchase's stacks grow and its new stacks are made (a made stack has no
/// guid yet, 0).
fn held_after(
  items items: List(HeldItem),
  item2_id item2_id: Item2Id,
  purchase purchase: vendor_purchase.Purchase,
) -> List(HeldItem) {
  list.append(
    inventory.grown(items:, grow: purchase.grow),
    list.map(purchase.make, fn(stack) {
      store.HeldItem(
        item_guid: 0,
        item2_id:,
        location: stack.location,
        bag_index: stack.bag_index,
        stack_count: stack.stack_count,
        words: stack.words,
      )
    }),
  )
}

/// Each item placed by the loot rule against what the earlier ones left: the satchel first,
/// the rest to the bags, and an item that does not fit left out whole with its line.
fn placed_each(
  given: List(#(Item2Id, Int)),
  tables tables: table_store.Tables,
  held held: Held,
  now_unix_ms now_unix_ms: Int,
) -> #(
  List(store.Placed),
  List(store.MaterialChange),
  List(String),
  Set(String),
) {
  let #(placed, satchel, lines, _, _, logged) =
    list.fold(
      given,
      #([], [], [], held.materials, held.items, held.logged),
      fn(found, one) {
        let #(placed, satchel, lines, materials, items, logged) = found
        let #(item2_id, count) = one
        let left_out = fn(logged, why) {
          #(
            placed,
            satchel,
            list.append(lines, [
              "the gathered item "
              <> int.to_string(item2_id.value)
              <> " x"
              <> int.to_string(count)
              <> why,
            ]),
            materials,
            items,
            logged,
          )
        }
        case
          vendor_purchase.looted(
            item2_id:,
            count:,
            materials:,
            items:,
            currencies: held.currencies,
            tables:,
            now_unix_ms:,
            logged:,
          )
        {
          Ok(vendor_purchase.Asks(purchase:, logged:)) -> {
            let row =
              store.Placed(item2_id:, grow: purchase.grow, make: purchase.make)
            #(
              list.append(placed, [row]),
              list.append(satchel, purchase.satchel),
              lines,
              supply_satchel.after(held: materials, changes: purchase.satchel),
              held_after(items:, item2_id:, purchase:),
              logged,
            )
          }
          Ok(vendor_purchase.Refused(logged:, ..)) ->
            left_out(logged, " does not fit and is lost")
          Error(refusal) ->
            left_out(logged, " is lost: " <> vendor_trade.describe(refusal:))
        }
      },
    )
  #(placed, satchel, lines, logged)
}

/// What gathering leaves out.
pub fn gaps() -> List(gap.Entry) {
  list.map(
    [
      "character experience for a gather, which no source gives a number for",
      "damage to a harvest node by an area ability, which passes over it",
      "a Farmer or Fishing harvest node, which no spawn serves",
      "a group's share of a gather: the player whose strike breaks the node gets every item",
      "the housing plot owner's rule for a node on a plot (GameFormula 869)",
      "the count of an ore or relic node with no health step row, which gives 2 to 4",
    ],
    gap.Entry(area: "Gathering", missing: _),
  )
}
