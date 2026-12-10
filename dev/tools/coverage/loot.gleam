//// The coverage measure's row for loot: how many of the fighting creatures have a drop list
//// and how many have none, how many of the lists are a rank guess, with the gaps the lists leave (`creature_drop.gaps`).
////
//// - **The population** is each creature with a `spawn` row of a unit type the server
////   fights with (0 and 13, `creature_unit_type`), a Creature2 row, and a Creature2Difficulty
////   row of groupValue 0 (the solo ranks Fodder to Prime).
//// - **A creature has a list** when an unretired `creature_drop_list` row names it, of any
////   source; a list of a creature outside the population counts nowhere.
//// - **The list counts** cover every fighting creature with a list, of any rank: the lists
////   that agree with the client's rank, apart from the lists marked `rank_guess` (the page's
////   rank differs and no creature of the name fits it).
//// - **The quest items** are counted by class over the unretired lists' items: gated (an item of
////   Item2Family 24 that a type 4 objective names, which a drop gives only to a player an open
////   objective needs: `collect_source.quest_item`) and ungated (family 24 with no such link, so
////   a start or gate item or one no row ties, which still drops to any player). An item counts
////   once however many lists hold it, and each class says on how many lists it is.
//// - **The withheld quest-start items** are counted per faction (`quest_start_item.withheld_from`):
////   the list items, the distinct items and their lists, and the lists a faction would find
////   empty; with the items of a quest for either faction and every quest-start item on a list,
////   locked or for either faction, whose quest also needs the player's state, which a drop does
////   not judge.
//// - **The deprecated items left out** (`item_property.is_deprecated`) are counted where the load or
////   the turn-in skips them: on the drop lists the list items, the distinct items and their
////   lists, and the lists left with no row; in the vendors' stock the same, each vendor's stock
////   counting as a list, so a vendor left with an empty window is counted; and the quest
////   reward item rows. Each says its unit.
//// - **No reason is given per creature:** why a creature has no list is the import run's
////   `--list` report.
////
//// The play database's spawns and lists are read (`PGHOST`, `PGPORT`, `PGUSER`, `PGPASSWORD`
//// and `PGDATABASE`); when they cannot be read the row says so.

import genesis_prime/character/quest/collect_source
import genesis_prime/character/quest/quest_reward_kind
import genesis_prime/character/quest/quest_start_item
import genesis_prime/data/table/creature2
import genesis_prime/data/table/creature2_difficulty
import genesis_prime/data/table/id.{type Item2Id, Creature2Id, Item2Id}
import genesis_prime/data/table/loader/store.{type Tables}
import genesis_prime/data/table/quest2_reward
import genesis_prime/root/content/creature_drop as content_creature_drop
import genesis_prime/root/content/vendor as content_vendor
import genesis_prime/shared/creature/creature_drop
import genesis_prime/shared/creature/creature_unit_type
import genesis_prime/shared/item/item_property
import genesis_prime/shared/unit/faction_level
import gleam/dict
import gleam/int
import gleam/list
import gleam/option
import gleam/result
import gleam/set
import pog
import tools/coverage/gaps
import tools/coverage/play_row
import tools/coverage/sql

/// The row of the measure for the play database, or why it cannot be measured.
pub fn report(tables tables: Tables) -> String {
  play_row.report(
    what: "loot",
    reads: "read the spawns and the drop lists",
    tables: "spawn and drop list tables",
    row: fn(db) { row(db:, tables:) },
  )
}

/// The row of the measure from the database's spawns and lists over the client's tables.
pub fn row(
  db db: pog.Connection,
  tables tables: Tables,
) -> Result(String, pog.QueryError) {
  use returned <- result.try(sql.loot_creatures(db))
  use drop_rows <- result.try(content_creature_drop.rows(db))
  use vendor_rows <- result.map(content_vendor.item_rows(db))
  let fighting =
    list.filter(returned.rows, fn(row) {
      result.is_ok(creature_unit_type.of_entity_type(
        entity_type: row.entity_type,
      ))
    })
    |> list.map(fn(row) { #(row.creature_id, #(row.has_list, row.has_guess)) })
    |> dict.from_list
    |> dict.to_list
  let solo_ids = solo_difficulties(tables:)
  let solo =
    list.filter(fighting, fn(entry) {
      is_solo(tables:, solo_ids:, creature_id: entry.0)
    })
  let with_list = list.count(solo, fn(entry) { entry.1.0 })
  let without_list = list.length(solo) - with_list
  let listed = list.filter(solo, fn(entry) { entry.1.0 })
  let guessed = list.count(listed, fn(entry) { entry.1.1 })
  let held = held_items(rows: drop_rows)
  let stocked =
    list.map(vendor_rows, fn(row) { #(row.creature_id, Item2Id(row.item_id)) })
    |> list.unique
  "Loot: "
  <> int.to_string(with_list)
  <> " of "
  <> int.to_string(list.length(solo))
  <> " fighting creatures have a drop list, "
  <> int.to_string(without_list)
  <> " have none\n"
  <> "Drop lists: agree "
  <> int.to_string(list.length(listed) - guessed)
  <> ", rank guess "
  <> int.to_string(guessed)
  <> "\n"
  <> quest_item_line(tables:, held:)
  <> withheld_line(tables:, held:)
  <> deprecated_line(tables:, held:, stocked:)
  <> gaps.render(entries: creature_drop.gaps())
}

/// The distinct (list, item) pairs the lists hold.
fn held_items(rows rows: List(creature_drop.Row)) -> List(#(Int, Item2Id)) {
  list.filter_map(rows, fn(row) {
    option.to_result(row.item2_id, Nil)
    |> result.map(fn(item) { #(row.list_id, Item2Id(item)) })
  })
  |> list.unique
}

/// The line that counts the quest items on the lists by class: the distinct items and the
/// lists that hold at least one.
fn quest_item_line(
  tables tables: Tables,
  held held: List(#(Int, Item2Id)),
) -> String {
  let gated =
    list.filter(held, fn(pair) {
      collect_source.quest_item(tables:, item: pair.1)
    })
  let ungated =
    list.filter(held, fn(pair) {
      collect_source.of_quest_family(tables:, item: pair.1)
      && !collect_source.quest_item(tables:, item: pair.1)
    })
  "Quest items on drop lists: gated items "
  <> class_count(gated)
  <> ", ungated items "
  <> class_count(ungated)
  <> "\n"
}

/// "Quest-start items withheld by faction: Dominion players: <count>; Exile players: <count>;
/// items of a quest for either faction withheld from none: N; quest-start items whose quest also needs
/// the player's state, not judged: M".
fn withheld_line(
  tables tables: Tables,
  held held: List(#(Int, Item2Id)),
) -> String {
  let withheld_dominion =
    quest_start_item.withheld_from(
      tables:,
      faction: faction_level.dominion_faction,
    )
  let withheld_exile =
    quest_start_item.withheld_from(
      tables:,
      faction: faction_level.exile_faction,
    )
  let on_a_list =
    list.map(held, fn(pair) { pair.1.value })
    |> set.from_list
  let either =
    set.intersection(quest_start_item.open_to_either(tables:), on_a_list)
  let not_judged =
    on_a_list
    |> set.filter(fn(item) {
      quest_start_item.conditions(tables:, item: Item2Id(item)) != []
    })
  "Quest-start items withheld by faction: Dominion players: "
  <> withheld_count(held:, leaves_out: fn(item) {
    set.contains(withheld_dominion, item.value)
  })
  <> "; Exile players: "
  <> withheld_count(held:, leaves_out: fn(item) {
    set.contains(withheld_exile, item.value)
  })
  <> "; items of a quest for either faction withheld from none: "
  <> int.to_string(set.size(either))
  <> "; quest-start items whose quest also needs the player's state, not judged: "
  <> int.to_string(set.size(not_judged))
  <> "\n"
}

/// "Deprecated items left out: drop lists: list items N, items M (on L lists), lists left empty E;
/// vendor stock: <the same, a vendor's stock as a list>; quest reward item rows: R".
fn deprecated_line(
  tables tables: Tables,
  held held: List(#(Int, Item2Id)),
  stocked stocked: List(#(Int, Item2Id)),
) -> String {
  let deprecated = fn(item) { item_property.is_deprecated(tables:, item:) }
  let rewards =
    list.count(quest2_reward.all(tables), fn(row) {
      case quest_reward_kind.given_item(quest_reward_kind.of_row(row)) {
        Ok(item) -> deprecated(item)
        Error(Nil) -> False
      }
    })
  "Deprecated items left out: drop lists: "
  <> withheld_count(held:, leaves_out: deprecated)
  <> "; vendor stock: "
  <> withheld_count(held: stocked, leaves_out: deprecated)
  <> "; quest reward item rows: "
  <> int.to_string(rewards)
  <> "\n"
}

/// "list items N, items M (on L lists), lists left empty E" for the items a faction is withheld.
fn withheld_count(
  held held: List(#(Int, Item2Id)),
  leaves_out leaves_out: fn(Item2Id) -> Bool,
) -> String {
  let kept = list.filter(held, fn(pair) { leaves_out(pair.1) })
  let empty =
    list.group(held, fn(pair) { pair.0 })
    |> dict.filter(fn(_, items) {
      list.all(items, fn(pair) { leaves_out(pair.1) })
    })
    |> dict.size
  "list items "
  <> int.to_string(list.length(kept))
  <> ", items "
  <> class_count(kept)
  <> ", lists left empty "
  <> int.to_string(empty)
}

/// "N (on M lists)": the distinct items of the class and the distinct lists that hold one.
fn class_count(held: List(#(Int, Item2Id))) -> String {
  let items = list.map(held, fn(pair) { pair.1 }) |> list.unique
  let lists = list.map(held, fn(pair) { pair.0 }) |> list.unique
  int.to_string(list.length(items))
  <> " (on "
  <> int.to_string(list.length(lists))
  <> " lists)"
}

/// The Creature2Difficulty ids of the solo ranks: the rows with groupValue 0.
fn solo_difficulties(tables tables: Tables) -> List(Int) {
  creature2_difficulty.all(tables)
  |> list.filter(fn(row) { row.group_value == 0 })
  |> list.map(fn(row) { row.id })
}

fn is_solo(
  tables tables: Tables,
  solo_ids solo_ids: List(Int),
  creature_id creature_id: Int,
) -> Bool {
  case creature2.get(tables:, id: Creature2Id(creature_id)) {
    Ok(creature) -> list.contains(solo_ids, creature.creature2_difficulty_id)
    Error(Nil) -> False
  }
}
