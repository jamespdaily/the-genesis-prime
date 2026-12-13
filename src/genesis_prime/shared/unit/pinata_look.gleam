//// The creature and display a loot's pickup unit is sent with, which the client chooses from its
//// LootPinataInfo table (chooser 0x1403da850).
////
//// - An item: the Item2 row (0x1400b5df0) is looked up, and the maps are searched in the order
////   item id, Item2 type, category, family (0x1403d8d00). An item with no Item2 row, or that
////   no map names, takes Creature2 17512.
//// - Cash: the creature of the highest of the amounts 1, 100, 10000 and 1000000 the amount
////   reaches (19830, 19828, 19829, 19831); an amount below 1 takes the first.
//// - The display is the creature's first Creature2DisplayGroupEntry by id. This is a server
////   guess: the client's weighted pick runs only for units it creates itself
////   (0x1404846c0), and 58320 and 65527 are the only chest creatures whose group has several
////   entries.
//// - Each LootPinataInfo row is filed under one key only, its first non-zero column of item,
////   virtual item, item type, category, family and currency, and a row whose key is already
////   filed is skipped, so the first row in table order keeps it (the client's table builder
////   0x1404422f0).
//// - A chest creature of 0 fails the load, though the client would use the default 17512 for it;
////   no row of the client's tables has it, so do not copy this rule.

import genesis_prime/data/table/creature2
import genesis_prime/data/table/creature2_display_info
import genesis_prime/data/table/id.{
  type Item2Id, Creature2DisplayInfoId, Creature2Id,
}
import genesis_prime/data/table/item2
import genesis_prime/data/table/loader/store as table_store
import genesis_prime/data/table/loot_pinata_info.{type LootPinataInfo}
import genesis_prime/shared/creature/spawn
import gleam/dict.{type Dict}
import gleam/int
import gleam/list
import gleam/result

/// The creature and the display a pickup unit is sent with.
pub type Look {
  Look(creature_id: Int, display_info_id: Int)
}

/// What a pickup unit stands for.
pub type Loot {
  Item(item2_id: Item2Id)
  Cash(amount: Int)
}

/// The column a LootPinataInfo row is filed under.
type Key {
  ItemKey
  VirtualItemKey
  TypeKey
  CategoryKey
  FamilyKey
  CurrencyKey
}

/// The one key the client's table builder files a row under (0x1404422f0): the first non-zero
/// column of item, virtual item, item type, category, family and currency. A row with all of
/// them 0 is filed nowhere.
fn filed_under(row: LootPinataInfo) -> Result(#(Key, Int), Nil) {
  [
    #(ItemKey, row.item2_id),
    #(VirtualItemKey, row.virtual_item_id),
    #(TypeKey, row.item2_type_id),
    #(CategoryKey, row.item2_category_id),
    #(FamilyKey, row.item2_family_id),
    #(CurrencyKey, row.account_currency_type_id),
  ]
  |> list.find(fn(column) { column.1 != 0 })
}

/// The chooser's looks: each filed key's creature with its display, the default and the cash
/// steps.
type Chooser {
  Chooser(
    filed: Dict(#(Key, Int), Look),
    default: Look,
    cash_steps: List(#(Int, Look)),
    cash_floor: Look,
  )
}

const chooser_key: table_store.DerivedKey(Chooser) =
  table_store.DerivedKey("PinataLooks")

/// The creature of an item no map names (0x1403da850).
const default_creature = 17_512

/// The creature of an amount of cash below 1, the creature of the lowest step (0x1403da850).
const cash_floor_creature = 19_830

/// The cash creatures from the highest step down, as the chooser tests them
/// (0x1403da850): an amount of 1000000 or more, 10000, 100, and 1.
const cash_creatures = [
  #(1_000_000, 19_831),
  #(10_000, 19_829),
  #(100, 19_828),
  #(1, cash_floor_creature),
]

/// The chest creature of each LootPinataInfo row must have a Creature2 row, or the load fails.
pub fn requirements() -> List(table_store.Requirement) {
  [
    table_store.Requirement(
      from_table: "LootPinataInfo",
      column: "creature2IdChest",
      to_table: "Creature2",
      missing: fn(tables) {
        loot_pinata_info.all(tables)
        |> list.map(fn(row) { row.creature2_id_chest })
        |> list.unique
        |> list.filter(fn(creature_id) {
          result.is_error(creature2.get(tables:, id: Creature2Id(creature_id)))
        })
      },
    ),
  ]
}

/// The looks of the chest creatures, built once when the tables load. It fails when a chest
/// creature, the default or a cash creature has no Creature2 row, no display group entry or no
/// DisplayInfo row, since its pickup unit would then be sent with display 0, which crashes the
/// client's toss (0x14045f080).
pub fn derivation() -> table_store.Derivation {
  table_store.derivation(key: chooser_key, build: fn(tables) {
    build_chooser(tables:) |> result.map_error(describe)
  })
}

fn build_chooser(tables tables: table_store.Tables) -> Result(Chooser, NoLook) {
  let displays = spawn.looks(tables:)
  let look = fn(creature_id) { look_of(tables:, displays:, creature_id:) }
  use default <- result.try(look(default_creature))
  use cash_floor <- result.try(look(cash_floor_creature))
  use cash_steps <- result.try(
    list.try_map(cash_creatures, fn(step) {
      use look <- result.map(look(step.1))
      #(step.0, look)
    }),
  )
  use filed <- result.map(
    list.try_fold(loot_pinata_info.all(tables), dict.new(), fn(filed, row) {
      use look <- result.map(look(row.creature2_id_chest))
      case filed_under(row) {
        Ok(key) ->
          case dict.has_key(filed, key) {
            True -> filed
            False -> dict.insert(filed, key, look)
          }
        Error(Nil) -> filed
      }
    }),
  )
  Chooser(filed:, default:, cash_steps:, cash_floor:)
}

/// Why a creature has no look.
type NoLook {
  NoCreatureRow(creature_id: Int)
  NoGroupEntry(creature_id: Int, group_id: Int)
  NoDisplayInfoRow(creature_id: Int, display_info_id: Int)
}

fn describe(no_look: NoLook) -> String {
  case no_look {
    NoCreatureRow(creature_id:) ->
      "Creature2 " <> int.to_string(creature_id) <> " has no row"
    NoGroupEntry(creature_id:, group_id:) ->
      "Creature2 "
      <> int.to_string(creature_id)
      <> " has no Creature2DisplayGroupEntry for its group "
      <> int.to_string(group_id)
    NoDisplayInfoRow(creature_id:, display_info_id:) ->
      "Creature2 "
      <> int.to_string(creature_id)
      <> " names Creature2DisplayInfo "
      <> int.to_string(display_info_id)
      <> ", which has no row"
  }
}

fn look_of(
  tables tables: table_store.Tables,
  displays displays: spawn.Looks,
  creature_id creature_id: Int,
) -> Result(Look, NoLook) {
  use row <- result.try(
    creature2.get(tables:, id: Creature2Id(creature_id))
    |> result.replace_error(NoCreatureRow(creature_id:)),
  )
  use display <- result.try(
    spawn.first_display(looks: displays, group: row.creature2_display_group_id)
    |> result.replace_error(NoGroupEntry(
      creature_id:,
      group_id: row.creature2_display_group_id,
    )),
  )
  use _ <- result.map(
    creature2_display_info.get(tables:, id: Creature2DisplayInfoId(display))
    |> result.replace_error(NoDisplayInfoRow(
      creature_id:,
      display_info_id: display,
    )),
  )
  Look(creature_id:, display_info_id: display)
}

/// The look the client's chooser gives the loot.
pub fn choose(tables tables: table_store.Tables, loot loot: Loot) -> Look {
  let chooser = table_store.derived(tables:, key: chooser_key)
  case loot {
    Cash(amount:) ->
      list.find(chooser.cash_steps, fn(step) { amount >= step.0 })
      |> result.map(fn(step) { step.1 })
      |> result.unwrap(chooser.cash_floor)
    Item(item2_id:) ->
      case item2.get(tables:, id: item2_id) {
        Error(Nil) -> chooser.default
        Ok(row) ->
          [
            #(ItemKey, item2_id.value),
            #(TypeKey, row.item2_type_id),
            #(CategoryKey, row.item2_category_id),
            #(FamilyKey, row.item2_family_id),
          ]
          |> list.find_map(dict.get(chooser.filed, _))
          |> result.unwrap(chooser.default)
      }
  }
}
