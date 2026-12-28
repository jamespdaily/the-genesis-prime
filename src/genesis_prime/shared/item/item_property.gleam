//// What one item gives the unit that wears it, by the client's own item
//// formulas: Assault Rating, Support Rating, Armor, Base Health and, for a
//// shield, the shield's capacity, mitigation, regeneration and reboot time. The
//// client builds these for an item's tooltip (BuildItemProperties 0x14040c310)
//// and never adds items into a unit's properties, so the server sums them
//// (`sum`, `player.level1_gear_properties`).
////
//// ```
//// Item2 row ─▶ type, family, category, slot rows ─▶ builder (power level, slot
////              and armor modifiers, shield or not)
////   builder ─▶ ratings 0x14040df10 ─▶ armor 0x14040e340 ─▶ health 0x14040e3d0
////              (a shield item gets 0x14040dbf0 in their place)
//// ```
////
//// - **The builder** reads the Item2 row, its type, family and category rows and
////   the ItemSlot of its type: the slot's armorModifier, the category's times it,
////   the item's power level, and whether it is a shield (0x14040c610).
//// - **Ratings** apply to armor and to any item whose equipped slot flags hold
////   0x10580, never to family 26: the slot's modifier times a curve at the power
////   level (GameFormula 1288's for a weapon, family 2, else 549's) times
////   `(1 - |b|) x GameFormula 1265's first value + 1`, of which Assault Rating
////   takes `1 - (b + 1) / 2` and Support Rating `(b + 1) / 2`, with b the item's
////   supportPowerPercentage (0x14040df10).
//// - **Armor** is armor items' curve times the category's and the slot's
////   modifiers (0x14040e340); **Base Health** is armor items' GameFormula 67
////   curve times the slot's modifier (0x14040e3d0).
//// - **A shield** (the type, category or family flags hold 0x400 and the
////   equipped slot flags 0x8000) gets GameFormula 548's curve times a factor for
////   its capacity, and mitigation, regeneration and reboot time, each read at
////   the middle of its range because the item has no budget (0x14040dbf0).
//// - **A curve** is `f0 x e^(f01 x m) + f02 x m^f03` of the GameFormula row at
////   `m = power level - dataint0` (0x14041da70, 0x14041dc90, 0x14041e450). The
////   armor curve, the budget curve and a rune's budget curve each have three
////   rows by power level (`Bands`), in 32-bit steps (0x14041deb0, 0x14041e670,
////   0x14041f1b0).
//// - **The power level a curve reads** is the item's own, except for a
////   level-scaled item (Item2.flags bit 3), which reads the wearer's level
////   (0x14040f710): the caller gives the level and a level up gives it again.
////   The item's displayed power level stays its Item2.powerLevel.
//// - **An imbued item** gives its unimbued properties: the client's imbuement
////   count is null for every item it is sent, so nothing is added.
//// - **A rune** (Item2Family 33) has no slot, so it gives no ratings, armor or
////   Base Health; its budget reads the rune curve with the slot modifier 1.
//// - **A budget** is the points an item's ItemBudget shares among the entries of
////   its ItemStat (AddItemBudgetProperties 0x14040ca70, which runs before the
////   values above). Each entry of kind 1 names a UnitProperty2 and gives
////   `share x scale x valuePerPoint`, with `scale` the budget curve at the power
////   level (0x14041e670) times the slot's modifier (0x14040d060, 0x14040d3d0,
////   0x14040db30). All of it is 32-bit float arithmetic, step by step, so it is
////   worked out with `genesis_prime/data/message/float32`. A value adds onto the
////   property's own: Base Health, Assault Rating, Support Rating and Armor are
////   the fields above, every other property is in `budget`. On a shield the
////   shares of properties 41, 175, 176 and 178 replace the 0.5 of their
////   factors. An entry the client refuses (a property that is no item property,
////   is off the item's slot, is a shield property on a non-shield) is
////   `Refused`.
//// - **What the code does not read** is a `Gap`: a PvP item (flags 0x8000),
////   a proxy item (flags 0x4000, whose fields FillItemInfo 0x1404445d0 takes
////   from GameFormula 1214's item), a supportPowerPercentage beyond -1 to 1,
////   and a budget entry on a ResourceMax property are items whose properties
////   the client's code gives by branches this code does not follow, so such an
////   item is an `Unread` error, with its `Gap`. A mentored player's level
////   override, the World type's +30 and the match and PvP level caps change the
////   level an item reads; the callers give the character's own level.
//// - **A random stat entry** (kind 2) names an ItemRandomStatGroup, and the
////   item's random-stat word (`genesis_prime/shared/item/random_stat_word`) says which
////   row of it the entry takes, in table order: that row's property is the
////   entry's, with the entry's own share of the budget (0x14040e6d0). A word
////   with no data gives the entry nothing. A word with data whose choice is 0 or
////   past the group is `RandomStatsRefused`: the client fails the whole build
////   and keeps the item without its instance properties. Two entries that take
////   one property add on a non-shield and give one share on a shield.
//// - **A crafting socket** (kind 4) takes the property the word's byte names,
////   less 1, which must be one a socket may take (IsRandomItemProperty
////   0x14040f120); a word with no data gives it nothing. No client row mixes
////   sockets with kind-2 entries.
//// - **A crafted item** (`store.Crafted`) is read with the word of its chosen
////   properties, at its power core's power level (ApplyItemPropertyFlags
////   0x14040d5d0), each kind-1 entry's points times the multiplier of its
////   socket's charge, and its ratings split by its split byte in place of the
////   item's lean (0x14040df10). Its look stays its own row's.

import genesis_prime/data/gap
import genesis_prime/data/message/float32
import genesis_prime/data/table/game_formula
import genesis_prime/data/table/id.{
  type Item2Id, type ItemRandomStatGroupId, type UnitProperty2Id, GameFormulaId,
  Item2CategoryId, Item2FamilyId, Item2Id, Item2TypeId, ItemBudgetId,
  ItemProficiencyId, ItemSlotId, ItemSpecialId, ItemStatId, PrerequisiteId,
  UnitProperty2Id,
}
import genesis_prime/data/table/item2
import genesis_prime/data/table/item2_category
import genesis_prime/data/table/item2_family
import genesis_prime/data/table/item2_type
import genesis_prime/data/table/item_budget
import genesis_prime/data/table/item_proficiency
import genesis_prime/data/table/item_random_stat
import genesis_prime/data/table/item_slot
import genesis_prime/data/table/item_special
import genesis_prime/data/table/item_stat
import genesis_prime/data/table/loader/store as table_store
import genesis_prime/data/table/prerequisite as prerequisite_table
import genesis_prime/data/table/unit_property2
import genesis_prime/platform/store/store
import genesis_prime/shared/item/item_stat_kind
import genesis_prime/shared/item/random_stat_word
import genesis_prime/shared/tradeskill/circuit
import genesis_prime/shared/unit/unit_fields
import genesis_prime/shared/unit/unit_properties
import gleam/bool
import gleam/dict.{type Dict}
import gleam/float
import gleam/int
import gleam/list
import gleam/option.{type Option, None, Some}
import gleam/result

/// A shield item's properties: ShieldCapacityMax (property 41),
/// ShieldMitigationMax (175), ShieldRegenPct (176) and ShieldRebootTime (178),
/// in milliseconds.
pub type Shield {
  Shield(
    capacity_max: Float,
    mitigation_max: Float,
    regen_percent: Float,
    reboot_time_ms: Int,
  )
}

/// What an item, or a set of items, gives: Base Health (property 7), Assault
/// Rating (35), Support Rating (36), Armor (42), the shield, and every other
/// property a budget gives, each with its value.
pub type ItemProperties {
  ItemProperties(
    base_health: Float,
    assault_rating: Float,
    support_rating: Float,
    armor: Float,
    shield: Option(Shield),
    budget: Dict(UnitProperty2Id, Float),
  )
}

/// A branch of the client's code that this code does not follow, so an item that
/// takes it is not read.
pub type Gap {
  /// Item2.flags 0x8000.
  PvpItem
  /// Item2.flags 0x4000: the client takes the item's fields from GameFormula
  /// 1214's item (FillItemInfo 0x1404445d0).
  ProxyItem
  /// A budget entry on a ResourceMax property. The player's class resource sets
  /// that base (`genesis_prime/shared/spell/class_resource`), so the server follows no branch
  /// for it.
  ResourceMaximum
  /// A supportPowerPercentage beyond -1 to 1, which no client row holds.
  SupportBeyondRange
  /// An ItemStat entry of a kind other than 0, 1, 2 and 4, which no client row
  /// holds.
  StatKind(kind: Int)
}

/// The branches of the client's code that the server does not follow and that an item in
/// the tables can take: a PvP item and a proxy item, each with the reason `why` gives. The
/// other `Gap`s are for data no client row holds, or a base the class resource sets.
pub fn gaps() -> List(gap.Entry) {
  [PvpItem, ProxyItem]
  |> list.map(fn(kind) {
    gap.Entry(
      area: "Item properties",
      missing: "the properties of an item, which the server does not give when "
        <> why(gap: kind),
    )
  })
  |> list.append([
    gap.Entry(
      area: "Item properties",
      missing: "the level an item reads for a mentored player, for the World type's +30 and for the match and PvP level caps: the callers give the character's own level",
    ),
    gap.Entry(
      area: "Item properties",
      missing: "the removal of what a destroyed item kept: the row of its crafted core and properties and the row of its runes stay, and no item takes its guid again",
    ),
    gap.Entry(
      area: "Item properties",
      missing: "the properties, spells and set bonuses of the runes in a PvP item, which gives none of its own either, and of every PvP rune, which only a PvP item takes",
    ),
    gap.Entry(
      area: "Item properties",
      missing: "the property of the runes 90633 and 90636, a class resource maximum, which the server does not give",
    ),
    gap.Entry(
      area: "Item properties",
      missing: "the refusal of a unique rune worn in two slots when stats are built (0x14056af20): each gives its properties, its spell and its set power, so a set bonus can be reached that the client does not count",
    ),
    gap.Entry(
      area: "Item properties",
      missing: "a rune slot added to an item, cleared or rolled again",
    ),
    gap.Entry(
      area: "Item properties",
      missing: "the type of a rune slot the item's table leaves open, which the client rolls at random: the server derives one from the item and the slot, a guess",
    ),
  ])
}

/// Why the client refuses a budget entry (0x95 from 0x14040db30) or the property
/// of a crafting socket (0x14040e6d0).
pub type Refusal {
  /// A shield property (41, 175, 176, 178) on an item that is no shield.
  ShieldPropertyOnNonShield
  /// A property whose UnitProperty2.flags lack 4, so it is no item property.
  NotAnItemProperty
  /// A property whose UnitProperty2.equippedSlotFlags share no bit with the
  /// item's slot flags.
  OffTheItemsSlot
  /// A crafting socket's property that no socket may take (`is_socket_property`),
  /// which a socket with no property is.
  NotASocketProperty
}

/// Why an item's properties cannot be given.
pub type ItemPropertyError {
  /// A table the formulas read has no row with this id.
  NoRow(table: String, id: Int)
  /// An item whose properties the client's code gives by a branch this code does
  /// not follow (see the module's last point).
  Unread(item2_id: Int, gap: Gap)
  /// An item whose budget has an entry the client refuses (AddItemBudgetProperties
  /// 0x14040ca70 fails with 0x95, a crafting socket's property 0x14040e6d0 with
  /// 0x50): the server gives this error in place of the
  /// item's properties.
  Refused(item2_id: Int, property_id: Int, why: Refusal)
  /// A GameFormula row's curve has no value at the power level: a negative
  /// offset to a fractional power.
  NoCurveValue(formula: Int, level: Int)
  /// A set holds two shield items, whose properties would share one property
  /// each.
  TwoShields
  /// An item whose random-stat word has data and a choice the client refuses for
  /// its kind-2 entry `entry` (0 to 4): 0, or past its group's rows (0x14040e6d0
  /// fails the build with 0x70).
  RandomStatsRefused(item2_id: Int, random_stats: Int, entry: Int)
}

/// A sentence that says why, for the load's message: the table and the row
/// that is missing, or the item that is not read.
pub fn describe(error error: ItemPropertyError) -> String {
  case error {
    NoRow(table:, id:) ->
      "the table " <> table <> " has no row " <> int.to_string(id)
    Unread(item2_id:, gap:) ->
      "the item " <> int.to_string(item2_id) <> " is not read: " <> why(gap:)
    Refused(item2_id:, property_id:, why:) ->
      "the item "
      <> int.to_string(item2_id)
      <> " has a budget entry on property "
      <> int.to_string(property_id)
      <> " that the client refuses: "
      <> case why {
        ShieldPropertyOnNonShield -> "it is a shield property on a non-shield"
        NotAnItemProperty -> "the property's flags lack 4"
        OffTheItemsSlot -> "the property is for another slot than the item's"
        NotASocketProperty -> "a crafting socket may not take it"
      }
    NoCurveValue(formula:, level:) ->
      "the curve of GameFormula "
      <> int.to_string(formula)
      <> " has no value at power level "
      <> int.to_string(level)
    TwoShields -> "a set holds two shield items"
    RandomStatsRefused(item2_id:, random_stats:, entry:) ->
      "the item "
      <> int.to_string(item2_id)
      <> " has the random-stat word "
      <> int.to_string(random_stats)
      <> ", whose choice for entry "
      <> int.to_string(entry)
      <> " is 0 or past its group's rows, which the client refuses"
  }
}

fn why(gap gap: Gap) -> String {
  case gap {
    PvpItem -> "it is a PvP item"
    ProxyItem ->
      "its flags hold 0x4000, so the client takes its fields from a proxy item"
    ResourceMaximum ->
      "its budget gives a ResourceMax property, whose base the player's class resource sets"
    SupportBeyondRange -> "its supportPowerPercentage is beyond -1 to 1"
    StatKind(kind:) ->
      "its ItemStat has an entry of kind " <> int.to_string(kind)
  }
}

/// No properties.
fn none() -> ItemProperties {
  ItemProperties(
    base_health: 0.0,
    assault_rating: 0.0,
    support_rating: 0.0,
    armor: 0.0,
    shield: None,
    budget: dict.new(),
  )
}

/// The properties of the items together: each of the ratings, the armor, the
/// health and the budget properties added, and the one shield an item gives, which
/// is none when no item is a shield.
pub fn sum(
  items items: List(ItemProperties),
) -> Result(ItemProperties, ItemPropertyError) {
  let shields =
    list.filter_map(items, fn(item) { option.to_result(item.shield, Nil) })
  use shield <- result.try(case shields {
    [] -> Ok(None)
    [shield] -> Ok(Some(shield))
    [_, _, ..] -> Error(TwoShields)
  })
  Ok(ItemProperties(
    base_health: sum_in_32_bits(items:, field: fn(item) { item.base_health }),
    assault_rating: sum_in_32_bits(items:, field: fn(item) {
      item.assault_rating
    }),
    support_rating: sum_in_32_bits(items:, field: fn(item) {
      item.support_rating
    }),
    armor: sum_in_32_bits(items:, field: fn(item) { item.armor }),
    shield:,
    budget: list.fold(items, dict.new(), fn(total, item) {
      dict.combine(total, item.budget, float32.sum)
    }),
  ))
}

/// One field of the items added in order, each addition rounded to 32 bits as the
/// client's entry adds (0x14040db30).
fn sum_in_32_bits(
  items items: List(ItemProperties),
  field field: fn(ItemProperties) -> Float,
) -> Float {
  list.fold(items, 0.0, fn(total, item) { float32.sum(total, field(item)) })
}

/// Each property an item gives with its value, by its UnitProperty2 id; a property of 0 is
/// left out.
pub fn by_property_id(
  properties properties: ItemProperties,
) -> List(#(Int, Float)) {
  let ItemProperties(
    base_health:,
    assault_rating:,
    support_rating:,
    armor:,
    shield:,
    budget:,
  ) = properties
  let own = [
    #(base_health_property, base_health),
    #(assault_rating_property, assault_rating),
    #(support_rating_property, support_rating),
    #(armor_property, armor),
  ]
  let shield = case shield {
    None -> []
    Some(Shield(capacity_max:, mitigation_max:, regen_percent:, reboot_time_ms:)) -> [
      #(shield_capacity_property, capacity_max),
      #(shield_mitigation_property, mitigation_max),
      #(shield_regen_property, regen_percent),
      #(shield_reboot_property, int.to_float(reboot_time_ms)),
    ]
  }
  let budget =
    dict.to_list(budget)
    |> list.map(fn(entry) { #({ entry.0 }.value, entry.1) })
  list.flatten([own, shield, budget])
  |> list.filter(fn(property) { property.1 != 0.0 })
}

/// The flags the type, the category and the family of an item hold, joined,
/// that mark an item that may take a slot, and with the slot's the shield
/// (FillItemInfo 0x1404445d0, PrepareItemPropertyBuilder 0x14040c610).
const slotted_flag = 0x400

/// The flags of an item's type, category and family, joined, that mark an item
/// that stacks (0x1406d50f0).
const stackable_flag = 0x4

/// The flags of an item's type, category and family, joined, that mark a bag
/// (`Item2.bags`).
const bag_flag = 0x100

/// The flags of an item's type, category and family, joined, that let a vendor buy the item
/// (`0x14040d160.sell_cleared`).
const sellable_flag = 0x20

/// The Item2Family of quest items, which no vendor buys (`0x14040d160.sell_cleared`).
const quest_item_family = 24

/// Item2.flags 0x10000: the item cannot be destroyed (0x1403c1360).
const undeletable_flag = 0x10000

/// Item2.flags bit 18: bound to the account (`0x14056a2b0`).
const account_bound_flag = 0x40000

/// What `is_always_soulbound` reads (`0x14056a3f0`): Item2.bindFlags bit 3, Item2.flags bits 6
/// and 7, and the joined flags' 0x80, without which no item of the row is bindable by its own
/// flags.
const bind_on_pickup_flag = 8

const never_bindable_flags = 0xC0

const bindable_flag = 0x80

/// Item2.bindFlags bit 0: the item is unique (`0x140672150.unique`).
const unique_flag = 1

/// Item2.bindFlags bit 1: only one of the item may be equipped (0x1403ad100,
/// `Item2.bindFlags`).
const unique_equipped_flag = 2

/// Item2.bindFlags bit 4: the item binds to the player who equips it
/// (`0x14066f750`, `Item2.bindFlags.bind_on_equip_rows`).
const bind_on_equip_flag = 16

/// Item2.flags bit 0: the item needs level 1 whatever its required level says
/// (FillItemInfo 0x1404445d0 stores the required level only when this bit is clear
/// and the level is not 0; CheckEquipRequirements 0x1403b4710 reads the stored level).
const no_level_flag = 1

/// The equipped slot flags of the shield slot, ArmorShields.
const shield_slot_flags = 0x8000

/// The equipped slot flags an item has when the ratings apply to it though it is
/// not armor: 0x10580, of which bit 16 is WeaponPrimary (0x14040df10).
const rated_slot_flags = 0x10580

/// The equipped slot flags of WeaponPrimary, bit 16, in which a weapon is
/// equipped (`equipped_slot_flags`).
const weapon_slot_flags = 0x10000

const armor_family = 1

const weapon_family = 2

/// Whether the Item2Family is armor or weapons.
pub fn is_armor_or_weapon(family family: Int) -> Bool {
  family == armor_family || family == weapon_family
}

const unrated_family = 26

/// Item2.flags bit 3: the item scales with the wearer's level.
const level_scaled_flag = 8

/// Whether Item2.flags scale the item with the wearer's level (bit 3).
pub fn is_level_scaled(flags flags: Int) -> Bool {
  int.bitwise_and(flags, level_scaled_flag) != 0
}

/// Item2.flags 0x8000: a PvP item.
const pvp_flag = 0x8000

/// Whether Item2.flags make the item a PvP one (0x8000).
pub fn is_pvp(item: item2.Item2) -> Bool {
  int.bitwise_and(item.flags, pvp_flag) != 0
}

/// Item2.flags 0x4000: an item whose fields the client takes from the proxy item
/// of GameFormula 1214 (FillItemInfo 0x1404445d0).
const proxy_flag = 0x4000

/// The GameFormula row whose dataint0 is the Item2 a proxy item takes its fields from
/// (`0x1404445d0.proxy`).
const proxy_formula = 1214

/// The Item2Family of runes: the client never looks their slot up (0x14040c610)
/// and reads their budget on another curve (0x14041f1b0).
pub const rune_family = 33

const family_without_slot = rune_family

/// The Item2Category of an item the slot is never looked up for (0x14040c610).
const category_without_slot = 143

/// What the builder knows of an item: its row, power level, the modifiers, the
/// equipped slot flags of its ItemSlot row (`None` for an item with no ItemSlot) and
/// whether it is a shield (PrepareItemPropertyBuilder 0x14040c610).
type Builder {
  Builder(
    item: item2.Item2,
    curve_level: Int,
    slot_modifier: Float,
    armor_modifier: Float,
    slot_row_flags: Option(Int),
    equipped_slot_flags: Int,
    is_shield: Bool,
    /// The five multipliers of a crafted item's entries; none for any other item.
    multipliers: List(Float),
    /// A crafted item's split byte; `None` for any other item.
    split: Option(Int),
  )
}

/// The rows an item's slot comes from: its own, the category's and the slot's
/// modifiers, the ItemSlot row's equipped slot flags (`None` when the client looks
/// no slot up), whether it may take a slot and its equipped slot flags. Only a
/// missing row is an error: the slot does not depend on the item's budget, stat
/// or flags (FillItemInfo 0x1404445d0, PrepareItemPropertyBuilder 0x14040c610).
type Slotting {
  Slotting(
    item: item2.Item2,
    category_armor_modifier: Float,
    slot_modifier: Float,
    slot_row_flags: Option(Int),
    slotted: Bool,
    equipped_slot_flags: Int,
  )
}

/// An Item2 row with the rows of its type, category and family, and the flags of
/// those three joined (0x1403c1360 and 0x1406d50f0 join them the same way).
type Rows {
  Rows(
    item: item2.Item2,
    type_row: item2_type.Item2Type,
    category: item2_category.Item2Category,
    joined_flags: Int,
  )
}

/// The item's own Item2 row; a missing one is `NoRow`.
pub fn item_row(
  tables tables: table_store.Tables,
  item2_id item2_id: Int,
) -> Result(item2.Item2, ItemPropertyError) {
  item2.get(tables:, id: Item2Id(item2_id))
  |> result.replace_error(NoRow(table: "Item2", id: item2_id))
}

fn rows(
  tables tables: table_store.Tables,
  item2_id item2_id: Int,
) -> Result(Rows, ItemPropertyError) {
  use item <- result.try(item_row(tables:, item2_id:))
  use type_row <- result.try(
    item2_type.get(tables:, id: Item2TypeId(item.item2_type_id))
    |> result.replace_error(NoRow(table: "Item2Type", id: item.item2_type_id)),
  )
  use family <- result.try(
    item2_family.get(tables:, id: Item2FamilyId(item.item2_family_id))
    |> result.replace_error(NoRow(
      table: "Item2Family",
      id: item.item2_family_id,
    )),
  )
  use category <- result.try(
    item2_category.get(tables:, id: Item2CategoryId(item.item2_category_id))
    |> result.replace_error(NoRow(
      table: "Item2Category",
      id: item.item2_category_id,
    )),
  )
  Ok(Rows(
    item:,
    type_row:,
    category:,
    joined_flags: int.bitwise_or(
      int.bitwise_or(type_row.flags, category.flags),
      family.flags,
    ),
  ))
}

fn slotting(
  tables tables: table_store.Tables,
  item2_id item2_id: Int,
) -> Result(Slotting, ItemPropertyError) {
  use Rows(item:, type_row:, category:, joined_flags:) <- result.try(rows(
    tables:,
    item2_id:,
  ))
  let proxy = is_proxy(item)
  let slotted = !proxy && int.bitwise_and(joined_flags, slotted_flag) != 0
  let has_slot =
    item.item2_family_id != family_without_slot
    && item.item2_category_id != category_without_slot
  use slot <- result.try(case has_slot {
    True ->
      item_slot.get(tables:, id: ItemSlotId(type_row.item_slot_id))
      |> result.replace_error(NoRow(
        table: "ItemSlot",
        id: type_row.item_slot_id,
      ))
      |> result.map(Some)
    False -> Ok(None)
  })
  let slot_flags = case slot, slotted {
    Some(slot), True -> slot.equipped_slot_flags
    Some(_), False | None, _ -> 0
  }
  Ok(
    Slotting(
      item:,
      category_armor_modifier: category.armor_modifier,
      slot_modifier: case slot {
        Some(slot) -> slot.armor_modifier
        None -> 1.0
      },
      slot_row_flags: option.map(slot, fn(slot) { slot.equipped_slot_flags }),
      slotted:,
      equipped_slot_flags: case proxy {
        True -> 0
        False -> int.bitwise_or(slot_flags, item.equipped_slot_flags)
      },
    ),
  )
}

/// Whether the item is a proxy: the client gives it the joined flags 0x10004 and
/// no equipped slot flags, whatever its type, category and family hold
/// (FillItemInfo 0x1404445d0, `0x1404445d0.proxy`).
pub fn is_proxy(item: item2.Item2) -> Bool {
  int.bitwise_and(item.flags, proxy_flag) != 0
}

/// Whether the item is deprecated: an Item2 row that holds the proxy flag 0x4000, which the
/// client calls deprecated (its method `Item:IsDeprecated`) and builds as a proxy
/// (`0x1404445d0.proxy`), which fits no equipped slot. It tests the
/// flag `is_proxy` tests and `ProxyItem` names, by id; an item with no row is none. No drop, vendor
/// stock or quest reward hands a player such an item, and a grant of one is refused.
pub fn is_deprecated(
  tables tables: table_store.Tables,
  item item: Item2Id,
) -> Bool {
  case item2.get(tables:, id: item) {
    Ok(row) -> is_proxy(row)
    Error(Nil) -> False
  }
}

fn builder(
  tables tables: table_store.Tables,
  item2_id item2_id: Int,
  crafted crafted: Option(store.Crafted),
  level level: Int,
) -> Result(Builder, ItemPropertyError) {
  use builder <- result.try(slot_builder(tables:, item2_id:))
  use builder <- result.try(case crafted {
    None -> Ok(builder)
    Some(made) ->
      level_row(tables:, item: builder.item, crafted:)
      |> result.map_error(NoRow(table: "Item2", id: _))
      |> result.map(fn(source) {
        Builder(
          ..builder,
          curve_level: source.power_level,
          multipliers: circuit.multipliers(tables:, crafted: made),
          split: Some(made.split),
        )
      })
  })
  let item = builder.item
  use <- bool.guard(is_pvp(item), Error(Unread(item2_id:, gap: PvpItem)))
  use <- bool.guard(is_proxy(item), Error(Unread(item2_id:, gap: ProxyItem)))
  Ok(case is_level_scaled(flags: item.flags) {
    True -> Builder(..builder, curve_level: level)
    False -> builder
  })
}

/// What a circuit craft's arithmetic reads of the item built with `crafted`: the scale of its
/// budget, and the points each of its five entries holds after its charge.
pub type CraftPoints {
  CraftPoints(scale: Float, points: List(Float))
}

/// The points of a crafted item's entries: the ItemBudget row's share times the scale at the
/// core's power level, times the charge's multiplier, 1.0 for an entry with no charge
/// (`0x14040d060`, `0x1405917b0`). It reads no property: `of_item` refuses one the item may not
/// take.
pub fn craft_points(
  tables tables: table_store.Tables,
  item2_id item2_id: Int,
  crafted crafted: store.Crafted,
) -> Result(CraftPoints, ItemPropertyError) {
  use core <- result.try(item_row(
    tables:,
    item2_id: crafted.core_item2_id.value,
  ))
  use builder <- result.try(builder(
    tables:,
    item2_id:,
    crafted: Some(crafted),
    level: core.power_level,
  ))
  use #(_, shares) <- result.try(budget_entries(tables:, item: builder.item))
  use scale <- result.map(scale(tables:, builder:))
  CraftPoints(
    scale:,
    points: list.map2(shares, builder.multipliers, fn(share, multiplier) {
      float32.product(float32.product(share, scale), multiplier)
    }),
  )
}

/// The crafting groups of the property, a bit for each element (`0x14040f160`).
pub fn crafting_groups_of(
  tables tables: table_store.Tables,
  property_id property_id: Int,
) -> Result(Int, ItemPropertyError) {
  unit_property2.get(tables:, id: UnitProperty2Id(property_id))
  |> result.replace_error(NoRow(table: "UnitProperty2", id: property_id))
  |> result.map(fn(row) { row.item_crafting_group_flag_bit_mask })
}

/// The builder's view of the item's slot and power level, whatever its flags: only a
/// missing row is an error.
fn slot_builder(
  tables tables: table_store.Tables,
  item2_id item2_id: Int,
) -> Result(Builder, ItemPropertyError) {
  use slotting <- result.map(slotting(tables:, item2_id:))
  Builder(
    item: slotting.item,
    curve_level: slotting.item.power_level,
    slot_modifier: slotting.slot_modifier,
    armor_modifier: float32.product(
      slotting.category_armor_modifier,
      slotting.slot_modifier,
    ),
    slot_row_flags: slotting.slot_row_flags,
    equipped_slot_flags: slotting.equipped_slot_flags,
    is_shield: slotting.slotted
      && int.bitwise_and(slotting.equipped_slot_flags, shield_slot_flags) != 0,
    multipliers: [],
    split: None,
  )
}

/// The equipped slot flags of the item: its slot's and its own, joined
/// (FillItemInfo 0x1404445d0). A weapon's hold 0x10000, bit 16, WeaponPrimary,
/// the slot a weapon is equipped in. Only a missing row is an error: an item
/// with a budget, a stat or scaled flags has its slot all the same.
pub fn equipped_slot_flags(
  tables tables: table_store.Tables,
  item2_id item2_id: Int,
) -> Result(Int, ItemPropertyError) {
  slotting(tables:, item2_id:)
  |> result.map(fn(slotting) { slotting.equipped_slot_flags })
}

/// Whether the item may take an equipped slot at all: the flags of its type,
/// category and family, joined, hold 0x400. The client refuses an item that
/// lacks it at every equipped slot of location 0, whatever equipped slot flags
/// its own row holds (CheckItemEquipSlot 0x1403b11b0). Only a missing row is an
/// error.
pub fn is_slotted(
  tables tables: table_store.Tables,
  item2_id item2_id: Int,
) -> Result(Bool, ItemPropertyError) {
  use rows <- result.map(rows(tables:, item2_id:))
  !is_proxy(rows.item) && int.bitwise_and(rows.joined_flags, slotted_flag) != 0
}

/// Whether the item may take an equipped slot, as the client's own question has it
/// (Item:IsEquippable 0x140417f60): `is_slotted`, and equipped slot flags other than 0. Only a
/// missing row is an error.
pub fn is_equippable(
  tables tables: table_store.Tables,
  item2_id item2_id: Int,
) -> Result(Bool, ItemPropertyError) {
  use slotted <- result.try(is_slotted(tables:, item2_id:))
  use <- bool.guard(when: !slotted, return: Ok(False))
  use flags <- result.map(equipped_slot_flags(tables:, item2_id:))
  flags != 0
}

/// Whether only one of the item may be equipped: Item2.bindFlags holds bit 1
/// (CheckItemMove 0x1403ad100, `Item2.bindFlags`). Only a missing row is an
/// error.
pub fn is_unique_equipped(
  tables tables: table_store.Tables,
  item2_id item2_id: Int,
) -> Result(Bool, ItemPropertyError) {
  use item <- result.map(item_row(tables:, item2_id:))
  int.bitwise_and(item.bind_flags, unique_equipped_flag) != 0
}

/// Whether the item's row binds it to the account: Item2.flags holds 0x40000
/// (`0x14056a2b0`). Only a missing row is an error.
pub fn is_account_bound(
  tables tables: table_store.Tables,
  item2_id item2_id: Int,
) -> Result(Bool, ItemPropertyError) {
  use item <- result.map(item_row(tables:, item2_id:))
  int.bitwise_and(item.flags, account_bound_flag) != 0
}

/// Bit 0 of a held item's own flags byte: the item is bound to its owner
/// (`opcode.0x111.shared_item_unnamed`).
pub const soulbound_bit = 1

/// Whether a held item's flags byte holds the soulbound bit.
pub fn is_soulbound(item_flags item_flags: Int) -> Bool {
  int.bitwise_and(item_flags, soulbound_bit) != 0
}

/// Whether the client holds an item of this row soulbound whatever the item's own flags say
/// (`0x14056a3f0`): bindFlags bit 3 (bind on pickup), Item2.flags bit 6 or 7, an expiry time, or
/// joined type, category and family flags without 0x80. A proxy row is read as the row
/// GameFormula 1214 names, which binds on pickup (`0x1404445d0.proxy`). Only a missing row is
/// an error.
pub fn is_always_soulbound(
  tables tables: table_store.Tables,
  item2_id item2_id: Int,
) -> Result(Bool, ItemPropertyError) {
  use Rows(item:, joined_flags:, ..) <- result.map(rows(tables:, item2_id:))
  is_proxy(item)
  || int.bitwise_and(item.bind_flags, bind_on_pickup_flag) != 0
  || int.bitwise_and(item.flags, never_bindable_flags) != 0
  || item.expiration_time_minutes > 0
  || int.bitwise_and(joined_flags, bindable_flag) == 0
}

/// The row an item's power and required levels come from: its own, `item`, or
/// for a crafted item its power core's (ApplyItemPropertyFlags 0x14040d5d0). The
/// error is the Item2 id of a core with no row.
pub fn level_row(
  tables tables: table_store.Tables,
  item item: item2.Item2,
  crafted crafted: Option(store.Crafted),
) -> Result(item2.Item2, Int) {
  case crafted {
    None -> Ok(item)
    Some(made) ->
      item2.get(tables:, id: made.core_item2_id)
      |> result.replace_error(made.core_item2_id.value)
  }
}

/// The level the item asks of its wearer, that of its `level_row`. Only a
/// missing Item2 row, the item's or the core's, is an error.
pub fn required_level(
  tables tables: table_store.Tables,
  item2_id item2_id: Int,
  crafted crafted: Option(store.Crafted),
) -> Result(Int, ItemPropertyError) {
  use item <- result.try(item_row(tables:, item2_id:))
  level_row(tables:, item:, crafted:)
  |> result.map(required_level_of)
  |> result.map_error(NoRow(table: "Item2", id: _))
}

/// The level a row asks of its wearer: Item2.requiredLevel, or 1 when it is 0 or
/// the row's flags hold bit 0 (FillItemInfo 0x1404445d0).
pub fn required_level_of(item: item2.Item2) -> Int {
  case
    item.required_level == 0 || int.bitwise_and(item.flags, no_level_flag) != 0
  {
    True -> 1
    False -> item.required_level
  }
}

/// The joined flag of an item the commodity exchange takes (`0x1406197b0`).
const commodity_flag = 0x8000

/// The joined flags, beside `commodity_flag`, of an item no auction takes (`0x1406198c0`).
const unauctioned_flags = 0x18000

/// Whether the commodity exchange takes the item (`0x1406197b0`): joined type, category and
/// family flags with 0x8000, and `is_tradeable`.
pub fn is_commodity(
  tables tables: table_store.Tables,
  item2_id item2_id: Int,
) -> Bool {
  is_tradeable(tables:, item2_id:, takes: fn(joined_flags) {
    int.bitwise_and(joined_flags, commodity_flag) != 0
  })
}

/// Whether the auction house takes the item's row (`0x1406198c0`): joined flags with neither
/// 0x8000 nor 0x10000, and `is_tradeable`.
pub fn is_auctionable(
  tables tables: table_store.Tables,
  item2_id item2_id: Int,
) -> Bool {
  is_tradeable(tables:, item2_id:, takes: fn(joined_flags) {
    int.bitwise_and(joined_flags, unauctioned_flags) == 0
  })
}

/// What both markets ask of a row: joined flags with 0x80, bindFlags bit 3 (bind on pickup)
/// clear, Item2.flags bits 6 and 7 clear, no expiry time, and the market's own test of the
/// joined flags. A proxy row is read as the row that binds on pickup (`0x1404445d0.proxy`), so
/// it is none, and an item with no row is none.
fn is_tradeable(
  tables tables: table_store.Tables,
  item2_id item2_id: Int,
  takes takes: fn(Int) -> Bool,
) -> Bool {
  rows(tables:, item2_id:)
  |> result.map(fn(found) {
    let Rows(item:, joined_flags:, ..) = found
    !is_proxy(item)
    && takes(joined_flags)
    && int.bitwise_and(joined_flags, bindable_flag) != 0
    && int.bitwise_and(item.bind_flags, bind_on_pickup_flag) == 0
    && int.bitwise_and(item.flags, never_bindable_flags) == 0
    && item.expiration_time_minutes == 0
  })
  |> result.unwrap(False)
}

/// What the client's equip check reads of an item (CheckEquipRequirements
/// 0x1403b4710): masks of the races and classes that may wear it, the faction
/// it needs, the prerequisites its own row and its ItemSpecial give and the mask
/// of its proficiency.
pub type EquipRequirements {
  EquipRequirements(
    /// Item2.raceRequired: bit race - 1 for each race; 0 for any.
    race_mask: Int,
    /// Item2.classRequired: bit class - 1 for each class; 0 for any.
    class_mask: Int,
    /// Item2.faction2IdRequired; 0 for any.
    faction_id: Int,
    /// The Prerequisite ids that must all pass, those that are 0 left out: the
    /// item's own, then its ItemSpecial's when that special has a spell to
    /// activate.
    prerequisite_ids: List(Int),
    /// ItemProficiency.bitMask of the item's category; 0 for none.
    proficiency_mask: Int,
  )
}

/// The equip spell an item row's special names (`ItemSpecial.spell4IdOnEquip`), or none; a
/// special row the table lacks behind a non-zero `itemSpecialId00` is an error.
pub fn spell_on_equip(
  tables tables: table_store.Tables,
  row row: item2.Item2,
) -> Result(Option(Int), ItemPropertyError) {
  case row.item_special_id00 {
    0 -> Ok(None)
    special_id ->
      case item_special.get(tables:, id: ItemSpecialId(special_id)) {
        Error(Nil) -> Error(NoRow(table: "ItemSpecial", id: special_id))
        Ok(special) if special.spell4_id_on_equip == 0 -> Ok(None)
        Ok(special) -> Ok(Some(special.spell4_id_on_equip))
      }
  }
}

/// The Spell4 ids the client's items cast when used (`ItemSpecial.spell4IdOnActivate`),
/// each once; an ItemSpecial row with none casts nothing.
pub fn spells_on_activate(tables tables: table_store.Tables) -> List(Int) {
  item_special.all(tables)
  |> list.map(fn(row) { row.spell4_id_on_activate })
  |> list.filter(fn(spell4_id) { spell4_id != 0 })
  |> list.unique
}

/// The item's equip requirements. Only a missing Item2, category or ItemSpecial
/// row is an error; a category with no ItemProficiency row needs no proficiency
/// (HasItemProficiency 0x1403ca2b0).
pub fn equip_requirements(
  tables tables: table_store.Tables,
  item2_id item2_id: Int,
) -> Result(EquipRequirements, ItemPropertyError) {
  use rows <- result.try(rows(tables:, item2_id:))
  let item = rows.item
  use special_prerequisite <- result.map(case item.item_special_id00 {
    0 -> Ok(0)
    special_id ->
      item_special.get(tables:, id: ItemSpecialId(special_id))
      |> result.replace_error(NoRow(table: "ItemSpecial", id: special_id))
      |> result.map(fn(special) {
        case special.spell4_id_on_activate {
          0 -> 0
          _ -> special.prerequisite_id_generic00
        }
      })
  })
  let proficiency_mask = case
    item_proficiency.get(
      tables:,
      id: ItemProficiencyId(rows.category.item_proficiency_id),
    )
  {
    Ok(proficiency) -> proficiency.bit_mask
    Error(Nil) -> 0
  }
  EquipRequirements(
    race_mask: item.race_required,
    class_mask: item.class_required,
    faction_id: item.faction2_id_required,
    prerequisite_ids: list.filter(
      [item.prerequisite_id, special_prerequisite],
      fn(id) { id != 0 },
    ),
    proficiency_mask:,
  )
}

/// The load's checks that the rows an item's equip check reads exist, so a
/// table without them fails the server's start and not a player's equip: the
/// Prerequisite row of each Item2 and ItemSpecial that names one, and the
/// ItemSpecial row of each Item2 that names one (CheckEquipRequirements
/// 0x1403b4710 reads all three; an id of 0 names none).
pub fn requirements() -> List(table_store.Requirement) {
  list.append(budget_requirements(), equip_requirement_rows())
  |> list.append(property_slot_requirements())
}

/// The load's checks that no UnitProperty2 row an item reaches has an id the client has
/// no slot for (`unit_properties.client_property_slots`): the property of an ItemStat
/// entry of kind 1, and a row of the budget list, which `gear.bases` sends in 0x93a
/// (`opcode.0x93a`).
fn property_slot_requirements() -> List(table_store.Requirement) {
  let beyond = fn(ids: List(Int)) {
    list.filter(ids, fn(id) { id >= unit_properties.client_property_slots })
  }
  [
    table_store.Requirement(
      from_table: "UnitProperty2",
      column: "flags",
      to_table: "the client's property slots",
      missing: fn(tables) {
        budget_properties(tables:) |> list.map(fn(id) { id.value }) |> beyond
      },
    ),
    ..list.index_map(stat_data_columns, fn(column, index) {
      table_store.Requirement(
        from_table: "ItemStat",
        column:,
        to_table: "the client's property slots",
        missing: fn(tables) { stat_property_ids(tables:, index:) |> beyond },
      )
    })
  ]
}

/// The property each ItemStat names in its `index`th entry, for the entries of kind 1.
fn stat_property_ids(
  tables tables: table_store.Tables,
  index index: Int,
) -> List(Int) {
  item_stat.all(tables)
  |> list.filter_map(fn(stat) {
    item_stat_kind.of_stat(stat) |> list.drop(index) |> list.first
  })
  |> list.filter_map(fn(kind) {
    item_stat_kind.property_of(kind) |> result.map(fn(id) { id.value })
  })
}

/// The load's checks that the rows an item's budget reads exist: the ItemBudget
/// and ItemStat rows of each Item2 that names one, and the UnitProperty2 row of
/// each ItemStat entry of kind 1 (AddItemBudgetProperties 0x14040ca70 fails the
/// whole branch without one; an id of 0 names none).
fn budget_requirements() -> List(table_store.Requirement) {
  [
    table_store.Requirement(
      from_table: "Item2",
      column: "itemBudgetId",
      to_table: "ItemBudget",
      missing: fn(tables) {
        item2.all(tables)
        |> list.map(fn(item) { item.item_budget_id })
        |> list.filter(fn(budget_id) {
          budget_id != 0
          && result.is_error(item_budget.get(
            tables:,
            id: ItemBudgetId(budget_id),
          ))
        })
      },
    ),
    table_store.Requirement(
      from_table: "Item2",
      column: "itemStatId",
      to_table: "ItemStat",
      missing: fn(tables) {
        item2.all(tables)
        |> list.map(fn(item) { item.item_stat_id })
        |> list.filter(fn(stat_id) {
          stat_id != 0
          && result.is_error(item_stat.get(tables:, id: ItemStatId(stat_id)))
        })
      },
    ),
  ]
  |> list.append(
    list.index_map(stat_data_columns, fn(column, index) {
      stat_property_requirement(column:, index:)
    }),
  )
}

/// The columns of an ItemStat's five entries' data, in the order of
/// `item_stat_kind.of_stat`.
const stat_data_columns = [
  "itemStatData00", "itemStatData01", "itemStatData02", "itemStatData03",
  "itemStatData04",
]

/// The check that the UnitProperty2 row the `index`th entry of an ItemStat names
/// exists, for the entries of kind 1, the data of which is a property.
fn stat_property_requirement(
  column column: String,
  index index: Int,
) -> table_store.Requirement {
  table_store.Requirement(
    from_table: "ItemStat",
    column:,
    to_table: "UnitProperty2",
    missing: fn(tables) {
      stat_property_ids(tables:, index:)
      |> list.filter(fn(id) {
        result.is_error(unit_property2.get(tables:, id: UnitProperty2Id(id)))
      })
    },
  )
}

fn equip_requirement_rows() -> List(table_store.Requirement) {
  [
    table_store.Requirement(
      from_table: "Item2",
      column: "prerequisiteId",
      to_table: "Prerequisite",
      missing: fn(tables) {
        item2.all(tables)
        |> list.map(fn(item) { item.prerequisite_id })
        |> missing_prerequisites(tables:)
      },
    ),
    table_store.Requirement(
      from_table: "Item2",
      column: "itemSpecialId00",
      to_table: "ItemSpecial",
      missing: fn(tables) {
        item2.all(tables)
        |> list.map(fn(item) { item.item_special_id00 })
        |> list.filter(fn(special_id) {
          special_id != 0
          && result.is_error(item_special.get(
            tables:,
            id: ItemSpecialId(special_id),
          ))
        })
      },
    ),
    table_store.Requirement(
      from_table: "ItemSpecial",
      column: "prerequisiteIdGeneric00",
      to_table: "Prerequisite",
      missing: fn(tables) {
        item_special.all(tables)
        |> list.map(fn(special) { special.prerequisite_id_generic00 })
        |> missing_prerequisites(tables:)
      },
    ),
  ]
}

/// The ids of these that name a Prerequisite row the tables lack; 0 names none.
fn missing_prerequisites(
  ids ids: List(Int),
  tables tables: table_store.Tables,
) -> List(Int) {
  list.filter(ids, fn(id) {
    id != 0
    && result.is_error(prerequisite_table.get(tables:, id: PrerequisiteId(id)))
  })
}

/// The most the item's stack holds, for an item that stacks: Item2.maxStackCount
/// when the flags of its type, category and family, joined, hold 0x4 (the drop
/// handler 0x1406d50f0 merges a drop only onto such an item), `None` for an item
/// that does not stack. Only a missing row is an error. A proxy item (Item2.flags 0x4000)
/// has the joined flags 0x10004, which hold 0x4, and keeps its own maxStackCount
/// (`0x1404445d0.proxy`).
pub fn stack_limit(
  tables tables: table_store.Tables,
  item2_id item2_id: Int,
) -> Result(Option(Int), ItemPropertyError) {
  use rows <- result.map(rows(tables:, item2_id:))
  case
    is_proxy(rows.item)
    || int.bitwise_and(rows.joined_flags, stackable_flag) != 0
  {
    True -> Some(rows.item.max_stack_count)
    False -> None
  }
}

/// The most of a unique item a player may hold, `None` for an item that is not unique: a row
/// (for a proxy item its source row) whose bindFlags hold bit 0 allows 1 of a bag and else
/// the item's own maxStackCount (`0x140672150.unique`, `Item2.bindFlags`). The client also
/// reads no limit from a stack word of 0 and cuts it to 1 for an item that does not stack or
/// has charges too; each of the table's 1,603 unique rows has the same limit without those two
/// steps. Only a missing row is an error.
pub fn unique_limit(
  tables tables: table_store.Tables,
  item2_id item2_id: Int,
) -> Result(Option(Int), ItemPropertyError) {
  use source <- result.try(source_row(tables:, item2_id:))
  use <- bool.guard(
    int.bitwise_and(source.bind_flags, unique_flag) == 0,
    Ok(None),
  )
  use bag <- result.try(bag_size(tables:, item2_id:))
  case bag {
    Some(_) -> Ok(Some(1))
    None ->
      item_row(tables:, item2_id:)
      |> result.map(fn(item) { Some(item.max_stack_count) })
  }
}

/// The charges an item is made with: the client's effective maxCharges of its row. A proxy
/// item (Item2.flags 0x4000) takes it from the Item2 row GameFormula 1214's dataint0 names
/// (FillItemInfo 0x1404445d0, `0x1404445d0.proxy`), any other item from its own row. A row
/// whose maxCharges is below 0 (one row holds -1, which the client reads as 0xffffffff) is
/// made with 0, because a stored count is 0 or more. Only a missing row is an error.
pub fn max_charges(
  tables tables: table_store.Tables,
  item2_id item2_id: Int,
) -> Result(Int, ItemPropertyError) {
  use source <- result.map(source_row(tables:, item2_id:))
  int.max(0, source.max_charges)
}

/// The minutes a timed item lasts after it is made: its own Item2 row's expirationTimeMinutes
/// (`Item2.expirationTimeMinutes`; 0 for an item that does not run out, which is every row but
/// 37). The proxy rows (Item2.flags 0x4000) hold 0 and their source row 74201 does too, so the
/// own row is the client's value. Only a missing row is an error.
pub fn expiration_minutes(
  tables tables: table_store.Tables,
  item2_id item2_id: Int,
) -> Result(Int, ItemPropertyError) {
  use item <- result.map(item_row(tables:, item2_id:))
  item.expiration_time_minutes
}

/// The Item2 row the client reads an item's own fields (maxCharges, bindFlags) from: the
/// item's row, or for a proxy item the row `proxy_source` names.
fn source_row(
  tables tables: table_store.Tables,
  item2_id item2_id: Int,
) -> Result(item2.Item2, ItemPropertyError) {
  use item <- result.try(item_row(tables:, item2_id:))
  proxy_source(tables:, item:)
  |> result.map_error(fn(missing) {
    NoRow(table: missing.table, id: missing.id)
  })
}

/// Whether the item binds to the player who equips it: bindFlags bit 4 of the row the
/// client reads, the item's own or for a proxy item (Item2.flags 0x4000) the row
/// GameFormula 1214 names, whose bindFlags bind on pickup (`0x1404445d0.proxy`,
/// `Item2.bindFlags.bind_on_equip_rows`). Only a missing row is an error.
pub fn binds_on_equip(
  tables tables: table_store.Tables,
  item2_id item2_id: Int,
) -> Result(Bool, ItemPropertyError) {
  use source <- result.map(source_row(tables:, item2_id:))
  int.bitwise_and(source.bind_flags, bind_on_equip_flag) != 0
}

/// The table row a proxy item's source lookup did not find.
pub type SourceRowMissing {
  SourceRowMissing(table: String, id: Int)
}

/// The Item2 row the client reads the item's fields from: the item itself, or for a proxy
/// item (Item2.flags 0x4000) the row GameFormula 1214's dataint0 names (FillItemInfo
/// 0x1404445d0, `0x1404445d0.proxy`). Only a missing GameFormula or Item2 row is an error.
pub fn proxy_source(
  tables tables: table_store.Tables,
  item item: item2.Item2,
) -> Result(item2.Item2, SourceRowMissing) {
  use <- bool.guard(when: !is_proxy(item), return: Ok(item))
  use formula <- result.try(
    game_formula.get(tables:, id: GameFormulaId(proxy_formula))
    |> result.replace_error(SourceRowMissing(
      table: "GameFormula",
      id: proxy_formula,
    )),
  )
  item2.get(tables:, id: Item2Id(formula.dataint0))
  |> result.replace_error(SourceRowMissing(table: "Item2", id: formula.dataint0))
}

/// The number of inventory slots the item opens when it is worn in a bag slot:
/// Item2.maxStackCount for a bag, `None` for any other item; the size is 1
/// when maxStackCount and maxCharges are both above 1 (FillItemInfo
/// 0x140444a27 to 0x140444a45). A bag is an item whose joined flags hold 0x100
/// and whose Item2.flags lack 0x4000, because the client gives a proxy the
/// joined flags 0x10004 (FillItemInfo 0x1404445d0, `0x1404445d0.proxy`,
/// `Item2.bags`). Only a missing row is an error.
pub fn bag_size(
  tables tables: table_store.Tables,
  item2_id item2_id: Int,
) -> Result(Option(Int), ItemPropertyError) {
  use rows <- result.map(rows(tables:, item2_id:))
  case
    !is_proxy(rows.item) && int.bitwise_and(rows.joined_flags, bag_flag) != 0
  {
    True ->
      case rows.item.max_stack_count > 1 && rows.item.max_charges > 1 {
        True -> Some(1)
        False -> Some(rows.item.max_stack_count)
      }
    False -> None
  }
}

/// Whether the client lets the item be sold at all: the rule of BuildItemPrices, which keeps a
/// sell price only when the joined flags hold 0x20 and the family is not Quest Item.
pub fn sellable(
  tables tables: table_store.Tables,
  item2_id item2_id: Int,
) -> Result(Bool, ItemPropertyError) {
  use rows <- result.map(rows(tables:, item2_id:))
  // A proxy's joined flags are 0x10004 (`is_proxy`), which lack 0x20.
  !is_proxy(rows.item)
  && int.bitwise_and(rows.joined_flags, sellable_flag) != 0
  && rows.item.item2_family_id != quest_item_family
}

/// Whether the player may destroy the item: Item2.flags lacks 0x10000
/// (SendItemDelete 0x1403c1360 refuses with Item_CannotBeDeleted when it holds
/// it). A proxy item's flags are its proxy row's (`0x1404445d0.proxy`).
pub fn deletable(
  tables tables: table_store.Tables,
  item2_id item2_id: Int,
) -> Result(Bool, ItemPropertyError) {
  use item <- result.map(source_row(tables:, item2_id:))
  int.bitwise_and(item.flags, undeletable_flag) == 0
}

/// The bag index an item is equipped at: the index of the lowest bit set in its
/// equipped slot flags, below bit 31 (GetSlot 0x140418a50, `ItemSlot.
/// equippedSlotFlags`). `Error(Nil)` for flags with no such bit.
pub fn equipped_slot_index(slot_flags slot_flags: Int) -> Result(Int, Nil) {
  lowest_slot_bit(slot_flags:, index: 0)
}

fn lowest_slot_bit(
  slot_flags slot_flags: Int,
  index index: Int,
) -> Result(Int, Nil) {
  use <- bool.guard(index >= slot_bits, Error(Nil))
  case int.bitwise_and(slot_flags, 1) {
    1 -> Ok(index)
    _ ->
      lowest_slot_bit(
        slot_flags: int.bitwise_shift_right(slot_flags, 1),
        index: index + 1,
      )
  }
}

/// How many bits of the equipped slot flags name a bag index: the client takes
/// an index below 31 (GetSlot 0x140418a50, `opcode.0x111.shared_item_unnamed`).
const slot_bits = 31

/// Whether the equipped slot flags are a weapon's, WeaponPrimary.
pub fn is_weapon(slot_flags slot_flags: Int) -> Bool {
  int.bitwise_and(slot_flags, weapon_slot_flags) != 0
}

/// The properties one item gives, by the client's formulas.
pub fn of_item(
  tables tables: table_store.Tables,
  item2_id item2_id: Int,
  random_stats random_stats: Int,
  crafted crafted: Option(store.Crafted),
  level level: Int,
) -> Result(ItemProperties, ItemPropertyError) {
  use builder <- result.try(builder(tables:, item2_id:, crafted:, level:))
  // A crafted item stores no rolled word: its word is that of its choices.
  let random_stats = case crafted {
    Some(made) ->
      circuit.property_word(property_ids: made.property_ids, split: made.split)
    None -> random_stats
  }
  use given <- result.try(budget(tables:, builder:, random_stats:))
  use properties <- result.map(case innate(builder:), builder.is_shield {
    False, _ -> Ok(none())
    True, True -> shield(tables:, builder:, shares: given.shares)
    True, False -> worn(tables:, builder:)
  })
  with_budget(properties:, values: given.values)
}

/// Whether the item has the properties its own formulas give, its ratings, armor,
/// Base Health or shield: BuildItemProperties adds them only when the builder has an
/// ItemSlot and the curve level is not 0 (0x14040c310).
fn innate(builder builder: Builder) -> Bool {
  option.is_some(builder.slot_row_flags) && builder.curve_level != 0
}

/// What an item's budget gives: the value of each property it gives, in the
/// order of the entries, and the shares a shield's properties name.
type Given {
  Given(values: List(#(Int, Float)), shares: Dict(Int, Float))
}

/// The properties of a shield, which a budget's shares set and no value is given
/// for (0x14040db30).
const shield_properties = [
  shield_capacity_property,
  shield_mitigation_property,
  shield_regen_property,
  shield_reboot_property,
]

const shield_capacity_property = 41

const shield_mitigation_property = 175

const shield_regen_property = 176

const shield_reboot_property = 178

/// The properties an item's own formulas give, which a budget's value is added to
/// or, for a shield's, which the shield gives: Base Health, Assault Rating,
/// Support Rating, Armor and the four of a shield.
const base_health_property = 7

const assault_rating_property = 35

const support_rating_property = 36

const armor_property = 42

/// UnitProperty2.flags bit 2: the property is one an item may give (0x14040db30).
const item_property_flag = 4

/// UnitProperty2.flags bit 9: a crafting socket may take the property (0x14040f120).
const socket_property_flag = 0x200

/// The seven crafting groups of UnitProperty2.itemCraftingGroupFlagBitMask (0x14040f120).
pub const crafting_groups = 0x7f

const resource_slots = [0, 1, 2, 3, 4, 5, 6, 7, 8, 9, 10]

/// Whether a property is the maximum of one of the client's resource slots 0 to 10
/// (`unit_fields.resource_max_property`), whose base the player's class resource sets
/// (`genesis_prime/shared/spell/class_resource`).
fn is_resource_maximum(property_id property_id: Int) -> Bool {
  list.any(resource_slots, fn(slot) {
    unit_fields.resource_max_property(slot:) == property_id
  })
}

/// Whether a UnitProperty2 row is a property a budget gives that is in none of the
/// fields above: an item property worth something per point, that is no resource
/// maximum. The base of each is its default plus what the worn items give.
fn is_budget_property(row row: unit_property2.UnitProperty2) -> Bool {
  int.bitwise_and(row.flags, item_property_flag) != 0
  && row.value_per_point != 0.0
  && !is_resource_maximum(property_id: row.id)
  && !list.contains(
    [
      base_health_property,
      assault_rating_property,
      support_rating_property,
      armor_property,
      ..shield_properties
    ],
    row.id,
  )
}

/// The properties a budget may give that no field above holds, in id order.
pub fn budget_properties(
  tables tables: table_store.Tables,
) -> List(UnitProperty2Id) {
  unit_property2.all(tables)
  |> list.filter(fn(row) { is_budget_property(row:) })
  |> list.map(unit_property2.id)
}

/// The value each entry of the item's budget gives, and the shares of a shield's
/// properties: the points of the ItemBudget row's share times the scale, times the
/// property's valuePerPoint, in 32-bit steps (AddItemBudgetProperties 0x14040ca70,
/// 0x14040d060, 0x14040d3d0, 0x14040db30). An item with neither an ItemStat nor an ItemBudget gives nothing;
/// one with only one of them has no row for the other, which is `NoRow` (id 0).
fn budget(
  tables tables: table_store.Tables,
  builder builder: Builder,
  random_stats random_stats: Int,
) -> Result(Given, ItemPropertyError) {
  let item = builder.item
  let none = Given(values: [], shares: dict.new())
  use <- bool.guard(
    item.item_stat_id == 0 && item.item_budget_id == 0,
    Ok(none),
  )
  use #(stat, shares) <- result.try(budget_entries(tables:, item:))
  use scale <- result.try(scale(tables:, builder:))
  list.try_fold(
    list.index_map(entries(stat:, shares:), fn(entry, index) { #(index, entry) }),
    none,
    fn(given, indexed) {
      let #(index, entry) = indexed
      give_entry(
        tables:,
        builder:,
        scale:,
        given:,
        entry:,
        multiplier: builder.multipliers
          |> list.drop(index)
          |> list.first
          |> result.unwrap(1.0),
        choice: random_choice(random_stats:, entry: index),
      )
    },
  )
  |> result.map(fn(given) { Given(..given, values: list.reverse(given.values)) })
}

/// The item's ItemStat row and the five shares of its ItemBudget row.
fn budget_entries(
  tables tables: table_store.Tables,
  item item: item2.Item2,
) -> Result(#(item_stat.ItemStat, List(Float)), ItemPropertyError) {
  use stat <- result.try(
    item_stat.get(tables:, id: ItemStatId(item.item_stat_id))
    |> result.replace_error(NoRow(table: "ItemStat", id: item.item_stat_id)),
  )
  use row <- result.map(
    item_budget.get(tables:, id: ItemBudgetId(item.item_budget_id))
    |> result.replace_error(NoRow(table: "ItemBudget", id: item.item_budget_id)),
  )
  #(stat, [row.budget00, row.budget01, row.budget02, row.budget03, row.budget04])
}

/// The entries of an ItemStat: each kind and share of the ItemBudget.
fn entries(
  stat stat: item_stat.ItemStat,
  shares shares: List(Float),
) -> List(#(item_stat_kind.Kind, Float)) {
  list.zip(item_stat_kind.of_stat(stat), shares)
}

/// What the item's random-stat word chooses for one entry: nothing when the word
/// holds no data, else the entry's 1-based row in its group, 0 for none.
type Choice {
  NoData
  Chosen(entry: Int, row: Int, word: Int)
}

fn random_choice(random_stats random_stats: Int, entry entry: Int) -> Choice {
  use <- bool.guard(!random_stat_word.has_data(word: random_stats), NoData)
  Chosen(
    entry:,
    row: random_stat_word.choice(word: random_stats, entry:),
    word: random_stats,
  )
}

/// What one ItemStat entry adds to what the earlier ones gave (0x14040e6d0).
fn give_entry(
  tables tables: table_store.Tables,
  builder builder: Builder,
  scale scale: Float,
  given given: Given,
  entry entry: #(item_stat_kind.Kind, Float),
  multiplier multiplier: Float,
  choice choice: Choice,
) -> Result(Given, ItemPropertyError) {
  let #(kind, share) = entry
  case kind {
    // None.
    item_stat_kind.NoStat -> Ok(given)
    // A crafting socket: the word's byte is the chosen property plus 1.
    item_stat_kind.CraftingSocket ->
      case choice {
        NoData -> Ok(given)
        Chosen(row:, ..) ->
          case is_socket_property(tables:, property_id: row - 1) {
            True ->
              give_property(
                tables:,
                builder:,
                scale:,
                given:,
                property_id: row - 1,
                share:,
                multiplier:,
              )
            False ->
              Error(Refused(
                item2_id: builder.item.id,
                property_id: row - 1,
                why: NotASocketProperty,
              ))
          }
      }
    // A random stat group: the word's choice picks the row.
    item_stat_kind.RandomGroup(item_random_stat_group_id: group_id) ->
      case choice {
        NoData -> Ok(given)
        Chosen(entry: index, row:, word:) ->
          case list.drop(random_group(tables:, group_id:), row - 1) {
            [picked, ..] if row >= 1 ->
              give_picked(
                tables:,
                builder:,
                scale:,
                given:,
                share:,
                multiplier:,
                picked:,
              )
            _ ->
              Error(RandomStatsRefused(
                item2_id: builder.item.id,
                random_stats: word,
                entry: index,
              ))
          }
      }
    // A property.
    item_stat_kind.Property(unit_property2_id:) ->
      give_property(
        tables:,
        builder:,
        scale:,
        given:,
        property_id: unit_property2_id.value,
        share:,
        multiplier:,
      )
    item_stat_kind.Unread(kind_number:) ->
      Error(Unread(item2_id: builder.item.id, gap: StatKind(kind: kind_number)))
  }
}

fn give_picked(
  tables tables: table_store.Tables,
  builder builder: Builder,
  scale scale: Float,
  given given: Given,
  share share: Float,
  multiplier multiplier: Float,
  picked picked: item_random_stat.ItemRandomStat,
) -> Result(Given, ItemPropertyError) {
  let kind = item_stat_kind.of_random_row(picked)
  case item_stat_kind.property_of(kind) {
    Ok(unit_property2_id) ->
      give_property(
        tables:,
        builder:,
        scale:,
        given:,
        property_id: unit_property2_id.value,
        share:,
        multiplier:,
      )
    Error(Nil) ->
      Error(Unread(
        item2_id: builder.item.id,
        gap: StatKind(kind: item_stat_kind.number_of(kind)),
      ))
  }
}

fn give_property(
  tables tables: table_store.Tables,
  builder builder: Builder,
  scale scale: Float,
  given given: Given,
  property_id property_id: Int,
  share share: Float,
  multiplier multiplier: Float,
) -> Result(Given, ItemPropertyError) {
  entry_gives(tables:, builder:, scale:, property_id:, share:, multiplier:)
  |> result.map(fn(gives) { add_entry(given:, property_id:, gives:) })
}

/// The rows of an ItemRandomStatGroup in table order, which is the order the client keeps
/// them in: the row a choice b names is the b-th (`ItemRandomStat.itemRandomStatGroupId`).
pub fn random_group(
  tables tables: table_store.Tables,
  group_id group_id: ItemRandomStatGroupId,
) -> List(item_random_stat.ItemRandomStat) {
  item_random_stat.all(tables)
  |> list.filter(fn(row) { row.item_random_stat_group_id == group_id.value })
}

/// The kind of each of an item's five ItemStat entries, none for an item with no
/// ItemStat.
pub fn stat_entries_of(
  tables tables: table_store.Tables,
  item2_id item2_id: Int,
) -> Result(List(item_stat_kind.Kind), ItemPropertyError) {
  use item <- result.try(
    item2.get(tables:, id: Item2Id(item2_id))
    |> result.replace_error(NoRow(table: "Item2", id: item2_id)),
  )
  use <- bool.guard(item.item_stat_id == 0, Ok([]))
  item_stat.get(tables:, id: ItemStatId(item.item_stat_id))
  |> result.replace_error(NoRow(table: "ItemStat", id: item.item_stat_id))
  |> result.map(item_stat_kind.of_stat)
}

/// Which of an item's five ItemStat entries are crafting sockets, none for an item with no
/// ItemStat.
pub fn crafting_sockets_of(
  tables tables: table_store.Tables,
  item2_id item2_id: Int,
) -> Result(List(Bool), ItemPropertyError) {
  stat_entries_of(tables:, item2_id:)
  |> result.map(list.map(_, fn(kind) { kind == item_stat_kind.CraftingSocket }))
}

/// Whether the client's builder accepts the property for an entry of the item: `False`
/// for the refusals `entry_gives` makes with 0x95 in the client (a shield property on a
/// non-shield, a property that is no item property or is off the item's slot). Any other
/// error, a missing row or a resource maximum this code does not read, is returned. It
/// looks at the item's slot only, so an item this code leaves unread for its flags still
/// has its roll made.
pub fn takes_property(
  tables tables: table_store.Tables,
  item2_id item2_id: Int,
  property_id property_id: Int,
) -> Result(Bool, ItemPropertyError) {
  use builder <- result.try(slot_builder(tables:, item2_id:))
  case
    entry_gives(
      tables:,
      builder:,
      scale: 1.0,
      property_id:,
      share: 1.0,
      multiplier: 1.0,
    )
  {
    Ok(_) -> Ok(True)
    Error(Refused(..)) -> Ok(False)
    Error(error) -> Error(error)
  }
}

/// Whether a crafting socket may take the property (IsRandomItemProperty
/// 0x14040f120): an item property, one of those a craft offers, of a crafting
/// group.
fn is_socket_property(
  tables tables: table_store.Tables,
  property_id property_id: Int,
) -> Bool {
  case unit_property2.get(tables:, id: UnitProperty2Id(property_id)) {
    Ok(row) ->
      int.bitwise_and(row.flags, item_property_flag) != 0
      && int.bitwise_and(row.flags, socket_property_flag) != 0
      && int.bitwise_and(row.item_crafting_group_flag_bit_mask, crafting_groups)
      != 0
    Error(Nil) -> False
  }
}

/// What one entry gives.
type EntryGives {
  /// A shield property: the share the shield reads.
  ShieldShare(share: Float)
  /// A property worth something: its value.
  Value(Float)
  /// A property worth 0, which the client adds no entry for.
  Nothing
}

fn add_entry(
  given given: Given,
  property_id property_id: Int,
  gives gives: EntryGives,
) -> Given {
  case gives {
    ShieldShare(share:) ->
      Given(..given, shares: dict.insert(given.shares, property_id, share))
    Value(value) ->
      Given(..given, values: [#(property_id, value), ..given.values])
    Nothing -> given
  }
}

/// The budget's scale: its curve at the power level times the slot's
/// armorModifier times the factor, which is 1 for an item built from its record
/// (0x14040d060).
fn scale(
  tables tables: table_store.Tables,
  builder builder: Builder,
) -> Result(Float, ItemPropertyError) {
  let bands = case builder.item.item2_family_id == rune_family {
    True -> rune_budget_bands
    False -> budget_bands
  }
  use curve <- result.map(banded_curve(
    tables:,
    bands:,
    level: builder.curve_level,
  ))
  float32.product(float32.product(curve, builder.slot_modifier), 1.0)
}

/// Whether a property's equippedSlotFlags rule the item out: they are not 0 and
/// share no bit with the equipped slot flags of the item's ItemSlot row alone, not
/// the item's own. An item with no ItemSlot is never ruled out (0x14040db30).
fn off_the_slot(
  property_flags property_flags: Int,
  builder builder: Builder,
) -> Bool {
  case builder.slot_row_flags {
    Some(slot_flags) ->
      property_flags != 0 && int.bitwise_and(property_flags, slot_flags) == 0
    None -> False
  }
}

/// What one kind-1 entry gives, or why the client refuses it (0x14040db30, 0x95).
fn entry_gives(
  tables tables: table_store.Tables,
  builder builder: Builder,
  scale scale: Float,
  property_id property_id: Int,
  share share: Float,
  multiplier multiplier: Float,
) -> Result(EntryGives, ItemPropertyError) {
  let item2_id = builder.item.id
  let refused = fn(why) { Error(Refused(item2_id:, property_id:, why:)) }
  use <- bool.lazy_guard(list.contains(shield_properties, property_id), fn() {
    case builder.is_shield {
      True -> Ok(ShieldShare(share:))
      False -> refused(ShieldPropertyOnNonShield)
    }
  })
  use row <- result.try(
    unit_property2.get(tables:, id: UnitProperty2Id(property_id))
    |> result.replace_error(NoRow(table: "UnitProperty2", id: property_id)),
  )
  use <- bool.guard(
    int.bitwise_and(row.flags, item_property_flag) == 0,
    refused(NotAnItemProperty),
  )
  use <- bool.guard(
    off_the_slot(property_flags: row.equipped_slot_flags, builder:),
    refused(OffTheItemsSlot),
  )
  use <- bool.guard(
    is_resource_maximum(property_id:),
    Error(Unread(item2_id:, gap: ResourceMaximum)),
  )
  let points = float32.product(share, scale)
  case
    float32.product(float32.product(points, multiplier), row.value_per_point)
  {
    0.0 -> Ok(Nothing)
    value -> Ok(Value(value))
  }
}

/// The properties with the budget's values added: onto an item's own Base Health,
/// ratings and armor in 32 bits as the client's entry adds (0x14040db30), and into
/// `budget` for every other property.
fn with_budget(
  properties properties: ItemProperties,
  values values: List(#(Int, Float)),
) -> ItemProperties {
  list.fold(values, properties, fn(properties, entry) {
    let #(property_id, value) = entry
    let add = fn(own) { float32.sum(value, float32.rounded(own)) }
    case property_id {
      7 ->
        ItemProperties(..properties, base_health: add(properties.base_health))
      35 ->
        ItemProperties(
          ..properties,
          assault_rating: add(properties.assault_rating),
        )
      36 ->
        ItemProperties(
          ..properties,
          support_rating: add(properties.support_rating),
        )
      42 -> ItemProperties(..properties, armor: add(properties.armor))
      _ ->
        ItemProperties(
          ..properties,
          budget: dict.upsert(
            properties.budget,
            UnitProperty2Id(property_id),
            fn(held) {
              case held {
                Some(held) -> float32.sum(held, value)
                None -> value
              }
            },
          ),
        )
    }
  })
}

/// An armor piece's or a weapon's properties: ratings, armor and health.
fn worn(
  tables tables: table_store.Tables,
  builder builder: Builder,
) -> Result(ItemProperties, ItemPropertyError) {
  let family = builder.item.item2_family_id
  let is_armor = family == armor_family
  use #(assault_rating, support_rating) <- result.try(
    case
      family != unrated_family
      && {
        is_armor
        || int.bitwise_and(builder.equipped_slot_flags, rated_slot_flags) != 0
      }
    {
      True -> ratings(tables:, builder:)
      False -> Ok(#(0.0, 0.0))
    },
  )
  use armor <- result.try(case is_armor {
    True -> armor(tables:, builder:)
    False -> Ok(0.0)
  })
  use base_health <- result.try(case is_armor {
    True ->
      formula(tables:, id: base_health_formula)
      |> result.try(fn(row) { curve(row:, level: builder.curve_level) })
      |> result.map(fn(curve) { curve *. builder.slot_modifier })
    False -> Ok(0.0)
  })
  Ok(ItemProperties(
    base_health:,
    assault_rating:,
    support_rating:,
    armor:,
    shield: None,
    budget: dict.new(),
  ))
}

/// The GameFormula row of Base Health's curve (0x14040e3d0).
const base_health_formula = 67

/// The GameFormula rows of the armor curve by power level: 547 below 1286's
/// dataint0 (50), 1286 from it, 1287 from its own dataint0 (120)
/// (0x14041deb0).
const armor_bands = Bands(early: 547, middle: 1286, late: 1287)

/// The GameFormula row of a shield's capacity curve (0x14041d850).
const shield_capacity_formula = 548

/// The GameFormula row of a weapon's rating curve (0x14041dc90).
const weapon_rating_formula = 1288

/// The GameFormula row of the rating curve of every other item (0x14041da70).
const item_rating_formula = 549

/// The GameFormula row that holds the first factor of the ratings' ratio
/// (0x14040df10).
const rating_factor_formula = 1265

/// The GameFormula row of a shield's capacity and regeneration factors
/// (0x14041d420, 0x14041d540).
const shield_factor_formula = 1260

/// The GameFormula row of a shield's mitigation and reboot-time factors
/// (0x14041d660, 0x14041d780).
const shield_reboot_formula = 1261

fn formula(
  tables tables: table_store.Tables,
  id id: Int,
) -> Result(game_formula.GameFormula, ItemPropertyError) {
  game_formula.get(tables:, id: GameFormulaId(id))
  |> result.replace_error(NoRow(table: "GameFormula", id:))
}

/// A GameFormula row's curve at a power level: `f0 x e^(f01 x m) + f02 x
/// m^f03` with `m = level - dataint0` (0x14041da70).
pub fn curve(
  row row: game_formula.GameFormula,
  level level: Int,
) -> Result(Float, ItemPropertyError) {
  let offset = int.to_float(level - row.dataint0)
  use power <- result.try(
    float.power(offset, row.datafloat03)
    |> result.replace_error(NoCurveValue(formula: row.id, level:)),
  )
  Ok(
    row.datafloat0
    *. float.exponential(row.datafloat01 *. offset)
    +. row.datafloat02
    *. power,
  )
}

/// The three GameFormula rows of a curve that changes with the power level: the
/// late row from its dataint0, else the middle row from its dataint0, else the
/// early row. Each is read at the level less its own dataint0.
type Bands {
  Bands(early: Int, middle: Int, late: Int)
}

/// The budget's curve: 1255 from its dataint0 (130), 1027 from its dataint0
/// (50), 1028 below (0x14041e670).
const budget_bands = Bands(early: 1028, middle: 1027, late: 1255)

/// A rune's budget curve: 253 from its dataint0 (130), 65 from its dataint0
/// (50), 991 below (0x14041f1b0).
const rune_budget_bands = Bands(early: 991, middle: 65, late: 253)

/// The 32-bit float the client's curve raises to the power f01 x m: 2.7182817
/// (0x14041e670), whose exact value is this 64-bit float.
const single_precision_e = 2.7182817459106445

/// The client's powf (0x1408fbfc0) of the 32-bit e, as a 32-bit float: `Error(Nil)` when it
/// has no value.
pub fn power_of_e(exponent exponent: Float) -> Result(Float, Nil) {
  float.power(single_precision_e, exponent) |> result.map(float32.rounded)
}

/// A curve of three bands at a power level (0x14041e670, 0x14041f1b0,
/// 0x14041deb0): `f0 x e^(f01 x m) + f02 x m^f03` of the row the level selects,
/// at `m = level - dataint0`, with each step rounded to 32 bits as the client's
/// single-precision arithmetic gives. The growth term is the client's powf
/// (0x1408fbfc0) of the 32-bit e, not the exponential function: the two differ
/// by one or two ulps at some levels, and 0x14040db30 gives the values of item
/// 8441 at levels 75 and 129.
fn banded_curve(
  tables tables: table_store.Tables,
  bands bands: Bands,
  level level: Int,
) -> Result(Float, ItemPropertyError) {
  use late <- result.try(formula(tables:, id: bands.late))
  use middle <- result.try(formula(tables:, id: bands.middle))
  use row <- result.try(case level >= late.dataint0, level >= middle.dataint0 {
    True, _ -> Ok(late)
    False, True -> Ok(middle)
    False, False -> formula(tables:, id: bands.early)
  })
  let offset = int.to_float(level - row.dataint0)
  let no_value = NoCurveValue(formula: row.id, level:)
  use power <- result.try(
    float.power(offset, row.datafloat03) |> result.replace_error(no_value),
  )
  use growth <- result.map(
    power_of_e(float32.product(row.datafloat01, offset))
    |> result.replace_error(no_value),
  )
  float32.sum(
    float32.product(row.datafloat0, growth),
    float32.product(row.datafloat02, float32.rounded(power)),
  )
}

/// A rune's budget curve at a power level (0x14041f1b0): the family-33 curve
/// `EvaluateEffectToken` raises a type 18 parameter by (0x1404de840).
pub fn rune_budget_curve(
  tables tables: table_store.Tables,
  level level: Int,
) -> Result(Float, ItemPropertyError) {
  banded_curve(tables:, bands: rune_budget_bands, level:)
}

/// The Assault Rating and Support Rating of an item (0x14040df10).
fn ratings(
  tables tables: table_store.Tables,
  builder builder: Builder,
) -> Result(#(Float, Float), ItemPropertyError) {
  let item = builder.item
  let support = item.support_power_percentage
  use <- bool.guard(
    support <. -1.0 || support >. 1.0,
    Error(Unread(item2_id: item.id, gap: SupportBeyondRange)),
  )
  use curve_row <- result.try(
    formula(tables:, id: case item.item2_family_id == weapon_family {
      True -> weapon_rating_formula
      False -> item_rating_formula
    }),
  )
  use curve <- result.try(curve(row: curve_row, level: builder.curve_level))
  use factor_row <- result.try(formula(tables:, id: rating_factor_formula))
  let support = case builder.split {
    Some(split) -> split_lean(support:, split:)
    None -> support
  }
  let value =
    builder.slot_modifier
    *. curve
    *. {
      { 1.0 -. float.absolute_value(support) } *. factor_row.datafloat0 +. 1.0
    }
  let support_share = { support +. 1.0 } /. 2.0
  Ok(#({ 1.0 -. support_share } *. value, support_share *. value))
}

/// A crafted item's lean toward Support: as far as its row's supportPowerPercentage
/// is from 0, toward the side its split byte says, from all the way to Assault at 0
/// to all the way to Support at 255 (0x14040df10).
fn split_lean(support support: Float, split split: Int) -> Float {
  let share = float32.product(int.to_float(split), float32.quotient(1.0, 255.0))
  float32.product(
    float.absolute_value(support),
    float32.difference(float32.product(share, 2.0), 1.0),
  )
}

/// The Armor of an armor item (0x14040e340): the armor curve at the power level
/// times the category's and the slot's modifiers, rounded to 32 bits.
fn armor(
  tables tables: table_store.Tables,
  builder builder: Builder,
) -> Result(Float, ItemPropertyError) {
  use curve <- result.map(banded_curve(
    tables:,
    bands: armor_bands,
    level: builder.curve_level,
  ))
  float32.product(curve, builder.armor_modifier)
}

/// A shield item's properties (0x14040dbf0), each factor read at the share its
/// budget gives the property, or 0.5, the middle of its range, when the budget
/// gives it none.
fn shield(
  tables tables: table_store.Tables,
  builder builder: Builder,
  shares shares: Dict(Int, Float),
) -> Result(ItemProperties, ItemPropertyError) {
  let share = fn(property_id) {
    result.unwrap(dict.get(shares, property_id), 0.5)
  }
  use capacity_row <- result.try(formula(tables:, id: shield_capacity_formula))
  use capacity_curve <- result.try(curve(
    row: capacity_row,
    level: builder.curve_level,
  ))
  use factors <- result.try(formula(tables:, id: shield_factor_formula))
  use reboot <- result.try(formula(tables:, id: shield_reboot_formula))
  Ok(
    ItemProperties(
      ..none(),
      shield: Some(Shield(
        capacity_max: capacity_curve
          *. between(
          low: factors.datafloat0,
          high: factors.datafloat01,
          share: share(shield_capacity_property),
        ),
        mitigation_max: between(
          low: reboot.datafloat0,
          high: reboot.datafloat01,
          share: share(shield_mitigation_property),
        ),
        regen_percent: between(
          low: factors.datafloat02,
          high: factors.datafloat03,
          share: share(shield_regen_property),
        ),
        reboot_time_ms: whole_number_between(
          first: reboot.dataint0,
          second: reboot.dataint01,
          share: share(shield_reboot_property),
        ),
      )),
    ),
  )
}

/// The value a share of the way from `low` to `high`, floored at 0 (0x14041d420).
fn between(low low: Float, high high: Float, share share: Float) -> Float {
  float.max(0.0, low +. { high -. low } *. share)
}

/// The whole number a share of the way between two bounds, as the client cuts it:
/// with the bounds put low to high, `low + (high - low) x share + 0.00001`
/// truncated, the share taken from the high end when the first bound is above the
/// second (0x14041fac0).
fn whole_number_between(
  first first: Int,
  second second: Int,
  share share: Float,
) -> Int {
  let low = int.min(first, second)
  let high = int.max(first, second)
  let share = case first > second {
    True -> 1.0 -. share
    False -> share
  }
  float.truncate(
    int.to_float(low) +. int.to_float(high - low) *. share +. 0.00001,
  )
}
