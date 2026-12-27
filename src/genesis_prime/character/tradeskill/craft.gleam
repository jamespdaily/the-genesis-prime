//// A plain craft at a station, judged at the cast's last go: the character's rule for the
//// `Crafted` the cast raised (`genesis_prime/unit/cast/cast`, `craft_spell`).
////
//// ```
//// decide(window, station, player, facts, book, known, materials, items, schematic, count)
////   ─▶ Error(why)   the craft makes nothing: nothing is asked, the client is told 0x853 pass 0
////   ─▶ Ok(Crafted)  the store is asked once for the materials, the output and the experience
//// ```
////
//// - **The checks, in order**: the recipe is a row of TradeskillSchematic2; the window held is
////   the one its tradeskill asks for, the engraving station's for a Runecrafting recipe and the
////   crafting station's for any other (`0x1405a1970`), and the station still stands (shown,
////   alive, not Hostile, in reach: `interaction.station_held`); the recipe is plain (`craft_spell.is_plain`), known (the set and the recipes the
////   client learns for itself at the book's tiers) and of a tier the book measures
////   (`tradeskill_book.tiers`: a tradeskill the character does not hold or holds inactive is
////   tier 0); the count is 1 to the recipe's most (`most_at_once`); every material is held;
////   the output has room. Materials, output and experience follow the count. The client checks
////   its own materials before it sends (`opcode.0x852`), so a missing material is a stale or
////   modified client. The station's tradeskill is never compared with the recipe's: neither is
////   it in the client (`0x1403a0e80`, `0x14065f3b0`).
//// - **Where the materials come from** is a marked guess, as no client rule says: each
////   material leaves the supply satchel first, as far as it holds the material, and the bags
////   (location 1, lowest bag index first) give the rest.
//// - **The output** is the row's outputCount of Item2 item2IdOutput, placed as a development
////   command's item is (`vendor_purchase.given`) over the items and the satchel the take left:
////   a material goes to the satchel first, the rest grows a stack or makes one. Bags with no
////   room refuse the whole craft and nothing is taken (a marked guess).
//// - **The experience** is the craftXp of the TradeskillTier row of the recipe's tradeskill and
////   tier (tier 0 takes tier 1), added to the book entry with its `active` unchanged and stopped
////   at the requiredXp of the tradeskill's top tier (bezgelor's cap, `experience_after`).
////   A first craft of a recipe adds nothing more (a marked guess). The client measures the
////   tier from the experience itself (`opcode.0x860`). Several crafts at once give each one's
////   craftXp: a marked guess, as no client rule says.

import genesis_prime/character/interaction
import genesis_prime/character/item/currency.{type Currencies}
import genesis_prime/character/item/inventory
import genesis_prime/character/item/supply_satchel
import genesis_prime/character/tradeskill/tradeskill_book
import genesis_prime/character/vendor/vendor_purchase
import genesis_prime/data/gap
import genesis_prime/data/table/id.{
  type Item2Id, Item2Id, TradeskillSchematic2Id,
}
import genesis_prime/data/table/loader/store as table_store
import genesis_prime/data/table/tradeskill_schematic2.{type TradeskillSchematic2}
import genesis_prime/data/table/tradeskill_tier
import genesis_prime/platform/store/hobby
import genesis_prime/platform/store/store.{
  type HeldItem, type HeldMaterial, type HeldTradeskill,
}
import genesis_prime/shared/spell/craft_spell
import genesis_prime/shared/tradeskill/talent_bonus
import genesis_prime/shared/unit/interaction_player
import genesis_prime/shared/unit/unit_facts.{type Facts}
import gleam/bool
import gleam/dict
import gleam/int
import gleam/list
import gleam/option.{type Option}
import gleam/result
import gleam/set.{type Set}

/// What a craft the rule accepts asks the store for, and what the answer's frames and state
/// follow from.
pub type Crafted {
  Crafted(
    schematic_id: Int,
    tradeskill_id: Int,
    /// The book's active entry of the recipe's tradeskill as it is held, and the experience it
    /// holds after the craft.
    entry: HeldTradeskill,
    experience_after: Int,
    /// The stacks of the bags the materials leave, and the satchel's changes: the materials the
    /// satchel gave, with the output's own change merged in when the output is a satchel material.
    taken: List(store.SoldStack),
    satchel: List(store.MaterialChange),
    placed: store.Placed,
    /// How many crafts this is: one count of an achievement for each, however many items each
    /// makes, a guess of this server.
    crafts: Int,
    logged: Set(String),
  )
}

/// Why a craft makes nothing.
pub type Refusal {
  StationGone(lost: interaction.StationLost)
  NoSchematicRow(schematic_id: Int)
  NotPlain(schematic_id: Int)
  CountNotAllowed(schematic_id: Int, count: Int, most: Int)
  NotKnown(schematic_id: Int)
  AboveMeasuredTier(schematic_id: Int, tier: Int, measured: Int)
  NoTierRow(tradeskill_id: Int, tier: Int)
  MaterialShort(schematic_id: Int, item2_id: Int, wanted: Int, short: Int)
  MakesNothing(schematic_id: Int)
  OutputHasNoRow(schematic_id: Int, item2_id: Int)
  OutputHasNoRoom(schematic_id: Int, item2_id: Int)
  OutputGrowsTakenStack(schematic_id: Int)
}

/// The log's words for a refusal.
pub fn refusal_text(refusal: Refusal) -> String {
  case refusal {
    StationGone(lost:) -> interaction.station_lost_text(lost)
    NoSchematicRow(schematic_id:) ->
      named(schematic_id) <> " is no row of the table"
    NotPlain(schematic_id:) -> named(schematic_id) <> " is no plain recipe"
    CountNotAllowed(schematic_id:, count:, most:) ->
      named(schematic_id)
      <> " is asked "
      <> int.to_string(count)
      <> " times at once, and may be 1 to "
      <> int.to_string(most)
    NotKnown(schematic_id:) -> named(schematic_id) <> " is not known"
    AboveMeasuredTier(schematic_id:, tier:, measured:) ->
      named(schematic_id)
      <> " is of tier "
      <> int.to_string(tier)
      <> ", above the measured tier "
      <> int.to_string(measured)
    NoTierRow(tradeskill_id:, tier:) ->
      "the tradeskill "
      <> int.to_string(tradeskill_id)
      <> " has no TradeskillTier row of tier "
      <> int.to_string(tier)
    MaterialShort(schematic_id:, item2_id:, wanted:, short:) ->
      named(schematic_id)
      <> " needs "
      <> int.to_string(wanted)
      <> " of the item "
      <> int.to_string(item2_id)
      <> " the satchel and the bags lack by "
      <> int.to_string(short)
    MakesNothing(schematic_id:) -> named(schematic_id) <> " makes no item"
    OutputHasNoRow(schematic_id:, item2_id:) ->
      named(schematic_id)
      <> "'s output, the item "
      <> int.to_string(item2_id)
      <> ", has no row in the client's tables"
    OutputHasNoRoom(schematic_id:, item2_id:) ->
      named(schematic_id)
      <> "'s output, the item "
      <> int.to_string(item2_id)
      <> ", has no room in the bags or is deprecated"
    OutputGrowsTakenStack(schematic_id:) ->
      named(schematic_id) <> "'s output grows a stack its materials leave"
  }
}

/// The log's name of a recipe.
pub fn named(schematic_id: Int) -> String {
  "the schematic " <> int.to_string(schematic_id)
}

/// The craft of `schematic_id` that `count` asks for, or why it makes nothing.
pub fn decide(
  window window: Option(interaction.OpenWindow),
  station station: Int,
  player player: interaction_player.Player,
  facts facts: Facts,
  tables tables: table_store.Tables,
  book book: List(HeldTradeskill),
  known known: Set(Int),
  materials materials: List(HeldMaterial),
  items items: List(HeldItem),
  currencies currencies: Currencies,
  logged logged: Set(String),
  now_unix_ms now_unix_ms: Int,
  schematic_id schematic_id: Int,
  count count: Int,
  bonuses bonuses: talent_bonus.Bonuses,
) -> Result(Crafted, Refusal) {
  use schematic <- result.try(schematic_row(tables:, schematic_id:))
  let opens = case schematic.trade_skill_id == hobby.runecrafting {
    True -> interaction.EngravingStation
    False -> interaction.Station
  }
  use _ <- result.try(station_held(
    window:,
    station:,
    of: opens,
    player:,
    facts:,
    tables:,
  ))
  use <- require(craft_spell.is_plain(schematic:), NotPlain(schematic_id:))
  use <- require(
    knows(known:, book:, tables:, schematic_id:),
    NotKnown(schematic_id:),
  )
  use _ <- result.try(count_allowed(tables:, schematic:, known:, book:, count:))
  use entry <- result.try(usable_entry(book:, tables:, schematic:))
  use award <- result.try(award_of(tables:, schematic:))
  use paid <- result.try(paid(
    tables:,
    schematic:,
    materials:,
    items:,
    count:,
    bonuses:,
  ))
  use #(placed, satchel, logged) <- result.try(placed(
    tables:,
    schematic:,
    paid:,
    materials:,
    items:,
    currencies:,
    logged:,
    now_unix_ms:,
    count:,
  ))
  Ok(Crafted(
    schematic_id:,
    tradeskill_id: schematic.trade_skill_id,
    entry:,
    experience_after: experience_after(
      tables:,
      tradeskill_id: schematic.trade_skill_id,
      held: entry.experience,
      gained: award * count,
    ),
    taken: paid.taken,
    satchel:,
    placed:,
    crafts: count,
    logged:,
  ))
}

/// Refuses a count of crafts that one request may not ask for: below 1, or above the most for
/// what the character knows (`most_at_once`).
pub fn count_allowed(
  tables tables: table_store.Tables,
  schematic schematic: TradeskillSchematic2,
  known known: Set(Int),
  book book: List(HeldTradeskill),
  count count: Int,
) -> Result(Nil, Refusal) {
  let most =
    most_at_once(tables:, schematic:, knows: knows(
      known:,
      book:,
      tables:,
      schematic_id: _,
    ))
  use <- require(
    count >= 1 && count <= most,
    CountNotAllowed(schematic_id: schematic.id, count:, most:),
  )
  Ok(Nil)
}

/// The most crafts of the recipe that one request may ask for, as the client counts it
/// (`0x1405e47c0`): GameFormula 1091's for a tradeskill that crafts by coordinates, when the
/// character knows every variant of the recipe or it has none, else 1.
pub fn most_at_once(
  tables tables: table_store.Tables,
  schematic schematic: TradeskillSchematic2,
  knows knows: fn(Int) -> Bool,
) -> Int {
  let every_variant_known = fn() {
    variants(tables:, base: schematic)
    |> list.all(fn(variant) { knows(variant.id) })
  }
  case
    craft_spell.has_coordinates(tables:, schematic:) && every_variant_known()
  {
    True -> craft_spell.most_crafts(tables:)
    False -> 1
  }
}

/// The variants of a base recipe.
pub fn variants(
  tables tables: table_store.Tables,
  base base: TradeskillSchematic2,
) -> List(TradeskillSchematic2) {
  tradeskill_schematic2.all(tables)
  |> list.filter(fn(variant) {
    variant.tradeskill_schematic2_id_parent == base.id
  })
}

/// Whether the window held is the one `of` opens on the station and the station still stands
/// (`interaction.station_held`).
pub fn station_held(
  window window: Option(interaction.OpenWindow),
  station station: Int,
  of opens: fn(Int) -> interaction.OpenWindow,
  player player: interaction_player.Player,
  facts facts: Facts,
  tables tables: table_store.Tables,
) -> Result(Nil, Refusal) {
  interaction.station_held(
    window:,
    unit_id: station,
    of: opens,
    player:,
    facts:,
    tables:,
  )
  |> result.map_error(StationGone)
}

/// The recipe's row of TradeskillSchematic2.
pub fn schematic_row(
  tables tables: table_store.Tables,
  schematic_id schematic_id: Int,
) -> Result(TradeskillSchematic2, Refusal) {
  tradeskill_schematic2.get(tables:, id: TradeskillSchematic2Id(schematic_id))
  |> result.replace_error(NoSchematicRow(schematic_id:))
}

/// Whether the character knows the recipe: it is in the set, or the client learns it for itself
/// at the book's tiers.
pub fn knows(
  known known: Set(Int),
  book book: List(HeldTradeskill),
  tables tables: table_store.Tables,
  schematic_id schematic_id: Int,
) -> Bool {
  set.contains(known, schematic_id)
  || set.contains(tradeskill_book.auto_recipes(book:, tables:), schematic_id)
}

/// The tier a recipe is of: tier 0 takes tier 1.
pub fn tier_of(schematic schematic: TradeskillSchematic2) -> Int {
  int.max(1, schematic.tier)
}

/// The book's entry of the recipe's tradeskill, when its measure reaches the recipe's tier. An
/// entry that is not held active measures tier 0 (`tradeskill_book.tiers`), so the one refusal
/// covers it as it covers a tier above the measure.
pub fn usable_entry(
  book book: List(HeldTradeskill),
  tables tables: table_store.Tables,
  schematic schematic: TradeskillSchematic2,
) -> Result(HeldTradeskill, Refusal) {
  let schematic_id = schematic.id
  let tier = tier_of(schematic:)
  use entry <- result.try(
    list.find(book, fn(held) {
      held.tradeskill_id == schematic.trade_skill_id && held.active
    })
    |> result.replace_error(AboveMeasuredTier(schematic_id:, tier:, measured: 0)),
  )
  let measured =
    dict.get(
      tradeskill_book.tiers(book: [entry], tables:),
      schematic.trade_skill_id,
    )
    |> result.unwrap(0)
  use <- require(
    tier <= measured,
    AboveMeasuredTier(schematic_id:, tier:, measured:),
  )
  Ok(entry)
}

/// The craftXp of the TradeskillTier row of the recipe's tradeskill and tier.
pub fn award_of(
  tables tables: table_store.Tables,
  schematic schematic: TradeskillSchematic2,
) -> Result(Int, Refusal) {
  tier_row(tables:, schematic:) |> result.map(fn(row) { row.craft_xp })
}

/// The TradeskillTier row of the recipe's tradeskill and tier.
pub fn tier_row(
  tables tables: table_store.Tables,
  schematic schematic: TradeskillSchematic2,
) -> Result(tradeskill_tier.TradeskillTier, Refusal) {
  let tier = tier_of(schematic:)
  tradeskill_tier.all(tables)
  |> list.find(fn(row) {
    row.trade_skill_id == schematic.trade_skill_id && row.tier == tier
  })
  |> result.replace_error(NoTierRow(
    tradeskill_id: schematic.trade_skill_id,
    tier:,
  ))
}

/// The experience held after `gained` is added, stopped at the requiredXp of the tradeskill's top
/// tier. The cap is bezgelor's (`tradeskills/rules.ex`, `max_xp` and `add_xp`: the client's
/// progress bar stops at the top tier); what the client holds or shows above that is unread. An
/// entry already above the cap keeps what it holds.
pub fn experience_after(
  tables tables: table_store.Tables,
  tradeskill_id tradeskill_id: Int,
  held held: Int,
  gained gained: Int,
) -> Int {
  let top =
    tradeskill_tier.all(tables)
    |> list.filter(fn(row) { row.trade_skill_id == tradeskill_id })
    |> list.fold(0, fn(top, row) { int.max(top, row.required_xp) })
  int.max(held, int.min(held + gained, top))
}

/// What the materials cost: the bags' stacks and the satchel's changes.
pub type Paid {
  Paid(taken: List(store.SoldStack), satchel: List(store.MaterialChange))
}

/// The materials of the recipe with the count each, less what the talents save of it, which
/// makes it free when it is the whole cost (`0x1405e5b90`); an item named by two slots counted
/// once.
fn needs(
  tables tables: table_store.Tables,
  schematic schematic: TradeskillSchematic2,
  count count: Int,
  bonuses bonuses: talent_bonus.Bonuses,
) -> List(#(Item2Id, Int)) {
  [
    #(schematic.item2_id_material00, schematic.material_cost00),
    #(schematic.item2_id_material01, schematic.material_cost01),
    #(schematic.item2_id_material02, schematic.material_cost02),
    #(schematic.item2_id_material03, schematic.material_cost03),
    #(schematic.item2_id_material04, schematic.material_cost04),
  ]
  |> list.map(fn(slot) {
    let saved =
      material_saved(tables:, schematic:, material_item2_id: slot.0, bonuses:)
    #(slot.0, slot.1 - saved)
  })
  |> list.filter(fn(slot) { slot.0 != 0 && slot.1 > 0 })
  |> list.fold([], fn(found, slot) {
    case list.key_find(found, slot.0) {
      Ok(held) -> list.key_set(found, slot.0, held + slot.1)
      Error(Nil) -> list.append(found, [slot])
    }
  })
  |> list.map(fn(slot) { #(Item2Id(slot.0), slot.1 * count) })
}

/// What the talents save of a material: kind 6, asked for the recipe's tradeskill, the output's
/// item type and the material's. 0 for an item with no row, as a type of 0 would ask every entry.
fn material_saved(
  tables tables: table_store.Tables,
  schematic schematic: TradeskillSchematic2,
  material_item2_id material_item2_id: Int,
  bonuses bonuses: talent_bonus.Bonuses,
) -> Int {
  let types = {
    use output_type_id <- result.try(talent_bonus.item_type(
      tables:,
      item2_id: schematic.item2_id_output,
    ))
    use material_type_id <- result.map(talent_bonus.item_type(
      tables:,
      item2_id: material_item2_id,
    ))
    #(output_type_id, material_type_id)
  }
  case types {
    Ok(#(output_type_id, material_type_id)) ->
      talent_bonus.sum(
        bonuses:,
        amount: talent_bonus.MaterialSaved,
        tradeskill_id: schematic.trade_skill_id,
        output_type_id:,
        material_type_id:,
      )
    Error(Nil) -> 0
  }
}

/// Every material of the recipe taken from the satchel first and then the bags, or the material
/// that is not held.
pub fn paid(
  tables tables: table_store.Tables,
  schematic schematic: TradeskillSchematic2,
  materials materials: List(HeldMaterial),
  items items: List(HeldItem),
  count count: Int,
  bonuses bonuses: talent_bonus.Bonuses,
) -> Result(Paid, Refusal) {
  list.try_fold(
    needs(tables:, schematic:, count:, bonuses:),
    Paid(taken: [], satchel: []),
    fn(paid, need) {
      let #(item2_id, wanted) = need
      let #(from_satchel, changes) = case
        supply_satchel.material_of(tables:, item2_id:)
      {
        Ok(material_id) -> {
          let held = supply_satchel.held_of(held: materials, material_id:)
          let given = int.min(held, wanted)
          case given {
            0 -> #(0, [])
            _ -> #(given, [
              store.MaterialChange(material_id:, held:, after: held - given),
            ])
          }
        }
        Error(Nil) -> #(0, [])
      }
      use stacks <- result.try(from_bags(
        items:,
        item2_id:,
        wanted: wanted - from_satchel,
        schematic_id: schematic.id,
      ))
      Ok(Paid(
        taken: list.append(paid.taken, stacks),
        satchel: list.append(paid.satchel, changes),
      ))
    },
  )
}

/// `wanted` of an Item2 from the stacks of the usable inventory, lowest bag index first.
fn from_bags(
  items items: List(HeldItem),
  item2_id item2_id: Item2Id,
  wanted wanted: Int,
  schematic_id schematic_id: Int,
) -> Result(List(store.SoldStack), Refusal) {
  let #(stacks, short) = inventory.drawn_from_bags(items:, item2_id:, wanted:)
  case short {
    0 -> Ok(stacks)
    _ ->
      Error(MaterialShort(
        schematic_id:,
        item2_id: item2_id.value,
        wanted:,
        short:,
      ))
  }
}

/// The recipe's output placed over what the take left, with the satchel's changes of the
/// materials and of the output merged, or why it has no place.
pub fn placed(
  tables tables: table_store.Tables,
  schematic schematic: TradeskillSchematic2,
  paid paid: Paid,
  materials materials: List(HeldMaterial),
  items items: List(HeldItem),
  currencies currencies: Currencies,
  logged logged: Set(String),
  now_unix_ms now_unix_ms: Int,
  count count: Int,
) -> Result(#(store.Placed, List(store.MaterialChange), Set(String)), Refusal) {
  use <- require(
    schematic.output_count > 0,
    MakesNothing(schematic_id: schematic.id),
  )
  placed_item(
    tables:,
    schematic_id: schematic.id,
    item2_id: schematic.item2_id_output,
    count: schematic.output_count * count,
    paid:,
    materials:,
    items:,
    currencies:,
    logged:,
    now_unix_ms:,
  )
}

/// `count` of an item that a craft of `schematic_id` gives, placed over what the take left.
pub fn placed_item(
  tables tables: table_store.Tables,
  schematic_id schematic_id: Int,
  item2_id item2_id: Int,
  count count: Int,
  paid paid: Paid,
  materials materials: List(HeldMaterial),
  items items: List(HeldItem),
  currencies currencies: Currencies,
  logged logged: Set(String),
  now_unix_ms now_unix_ms: Int,
) -> Result(#(store.Placed, List(store.MaterialChange), Set(String)), Refusal) {
  let item2_id = Item2Id(item2_id)
  case
    vendor_purchase.given(
      item2_id:,
      count:,
      materials: supply_satchel.after(held: materials, changes: paid.satchel),
      items: inventory.lowered(items:, taken: paid.taken),
      currencies:,
      tables:,
      now_unix_ms:,
      logged:,
    )
  {
    Error(_) -> Error(OutputHasNoRow(schematic_id:, item2_id: item2_id.value))
    Ok(vendor_purchase.Refused(..)) ->
      Error(OutputHasNoRoom(schematic_id:, item2_id: item2_id.value))
    Ok(vendor_purchase.Asks(purchase:, logged:)) -> {
      use <- require(
        !list.any(purchase.grow, fn(growth) {
          list.any(paid.taken, fn(stack) { stack.item_guid == growth.item_guid })
        }),
        OutputGrowsTakenStack(schematic_id:),
      )
      Ok(#(
        store.Placed(item2_id:, grow: purchase.grow, make: purchase.make),
        merged(taken: paid.satchel, made: purchase.satchel),
        logged,
      ))
    }
  }
}

/// The satchel's changes with the output's merged: a material the craft takes and makes holds
/// the count it had before the craft and the count it holds after both.
fn merged(
  taken taken: List(store.MaterialChange),
  made made: List(store.MaterialChange),
) -> List(store.MaterialChange) {
  list.fold(made, taken, fn(changes, change) {
    case list.find(changes, fn(own) { own.material_id == change.material_id }) {
      Ok(own) ->
        list.map(changes, fn(held) {
          case held.material_id == own.material_id {
            True ->
              store.MaterialChange(
                material_id: own.material_id,
                held: own.held,
                after: change.after,
              )
            False -> held
          }
        })
      Error(Nil) -> list.append(changes, [change])
    }
  })
}

/// Continues when `holds`, and ends with `why` otherwise.
pub fn require(
  holds holds: Bool,
  why why: refusal,
  then then: fn() -> Result(a, refusal),
) -> Result(a, refusal) {
  bool.guard(when: !holds, return: Error(why), otherwise: then)
}

/// What a plain craft does not do, for the coverage measure.
pub fn gaps() -> List(gap.Entry) {
  [
    gap.Entry(
      area: "Crafting",
      missing: "a source in play for 26 rune materials (the set focuses 78104 to 78121, the items 91115 to 91118 and the boss items 81196 to 81199): Jabbithole shows no drop, vendor or container for them, so 812 of the 1115 rune recipes cannot be made without a development command",
    ),
    gap.Entry(
      area: "Crafting",
      missing: "the summoned and the store Runecrafting Stations, and the quests that introduce Runecrafting (500162 and its pair)",
    ),
    gap.Entry(
      area: "Crafting",
      missing: "the experience of several crafts at once: the server gives each craft's, a marked guess, as no client rule says",
    ),
    gap.Entry(
      area: "Crafting",
      missing: "the outcome of a craft: a plain craft always passes, as no client rule rolls it, and 10 plain recipes hold a fail item that is never made; a craft earns no first-craft experience, a marked guess, and sends the first-craft list (0x856) as zero words",
    ),
    gap.Entry(
      area: "Crafting",
      missing: "a craft whose output has no room in the bags: the server refuses it and takes nothing, a marked guess, as no client rule says what a full bag does to a craft",
    ),
    gap.Entry(
      area: "Crafting",
      missing: "a random stat roll on a crafted item and any material cost reduction: a crafted item is made with no roll and the materials cost the recipe's count",
    ),
    gap.Entry(
      area: "Crafting",
      missing: "the materials in the bank and the realm's shared bank, which a craft does not count, and the order the satchel and the bags give them, a marked guess",
    ),
    gap.Entry(
      area: "Crafting",
      missing: "an output that grows a stack its materials leave, which a craft refuses",
    ),
    gap.Entry(
      area: "Crafting",
      missing: "what the client does with experience above the requiredXp of a tradeskill's top tier: a craft stops the experience at it, bezgelor's cap, and the client's own handling of more is unread",
    ),
    gap.Entry(
      area: "Crafting",
      missing: "a type 44 achievement tick from a craft: a craft owes none, as the client ticks it on a learned recipe",
    ),
    gap.Entry(
      area: "Crafting",
      missing: "a flow that removes a recipe or lowers a tradeskill level: the tier a craft reaches is never lost",
    ),
    gap.Entry(
      area: "Crafting",
      missing: "the interaction kind 87 of the client's craft check, the MasterCraftsman's, which no recipe the server builds asks for",
    ),
  ]
}
