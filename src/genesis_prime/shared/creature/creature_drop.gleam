//// The drop lists of creatures: what a creature's death can drop, as items with a weight
//// each, read from the content tables `creature_drop_list` and `creature_drop` at start
//// (genesis_prime/root/content/creature_drop). The client's tables hold no loot table, so
//// the lists are a retail record (Jabbithole's drop counts of each creature's page, chosen
//// by `tools/import_retail_drops`); each row's `source` says where a value came from.
////
//// ```
//// content.load: the query's rows ─▶ select(rows, tables) ─▶ DropLists | refusals (the load stops)
//// ```
////
//// - **A weight is a count of the page's recorded kills that dropped the item,** not a
////   chance per kill: the record gives no chance per kill, so a list is used only as weights
////   between its items. The total is the sum of the weights; `observed_kills` stays as the
////   record's figure.
//// - **What happens at each failure point:**
////
//// | Point | What happens |
//// |---|---|
//// | a list names a Creature2 the client's table lacks | the load stops, naming `creature_drop_list` and the list |
//// | a row names an Item2 the client's table lacks | the load stops, naming `creature_drop` and the list and item |
//// | a list has no row | the load stops, naming `creature_drop_list` and the list |
//// | an item of a list is deprecated (`item_property.is_proxy`) | the row is left out and the other weights stay; a list left with no row is left out, so its creature drops nothing, and the coverage line counts it |

import genesis_prime/data/content/refusal.{type Refusal, Refusal, RowId, RowName}
import genesis_prime/data/gap
import genesis_prime/data/table/creature2
import genesis_prime/data/table/id.{Creature2Id, Item2Id}
import genesis_prime/data/table/item2
import genesis_prime/data/table/loader/store as table_store
import genesis_prime/shared/item/item_property
import gleam/dict.{type Dict}
import gleam/int
import gleam/list
import gleam/option.{type Option, None, Some}
import gleam/result

/// The table's name in a refusal.
pub const table = "creature_drop_list"

/// One result row of the load's query.
pub type Row {
  Row(
    creature_id: Int,
    list_id: Int,
    kills: Int,
    rank_guess: Bool,
    item2_id: Option(Int),
    drops: Option(Int),
  )
}

/// One item of a list and its weight.
pub type Drop {
  Drop(item2_id: Int, weight: Int)
}

/// What a creature drops. `rank_guess` is true when the list is a guess: the page it was
/// read from is of another rank than the creature's.
pub type DropList {
  DropList(
    creature_id: Int,
    observed_kills: Int,
    drops: List(Drop),
    total_weight: Int,
    rank_guess: Bool,
  )
}

/// The drop lists by creature.
pub opaque type DropLists {
  DropLists(by_creature: Dict(Int, DropList))
}

/// No creature has a list.
pub fn none() -> DropLists {
  DropLists(by_creature: dict.new())
}

/// The list of a creature.
pub fn get(
  lists lists: DropLists,
  creature_id creature_id: Int,
) -> Result(DropList, Nil) {
  dict.get(lists.by_creature, creature_id)
}

/// The bytes of entropy one pick takes: one 32-bit word.
pub const pick_bytes = 4

/// The item of the list that the first 32-bit word of `entropy` picks. The word, from 0 to
/// 2^32 - 1, falls at the point `word x total_weight / 2^32` of the weights laid end to end
/// in the list's order, so each item owns its weight's share of the words and no word falls
/// outside the weights, whatever `observed_kills` is. A word of the bytes after the first is
/// not read. `entropy` holds `pick_bytes`, which the caller drew.
pub fn pick(list list: DropList, entropy entropy: BitArray) -> Int {
  chosen(drops: list.drops, total_weight: list.total_weight, entropy:)
}

/// The item of `drops`, which are not empty, that the first word of `entropy` picks, by the
/// same rule as `pick` over the sum of their weights.
pub fn pick_among(drops drops: List(Drop), entropy entropy: BitArray) -> Int {
  let total_weight = list.fold(drops, 0, fn(sum, drop) { sum + drop.weight })
  chosen(drops:, total_weight:, entropy:)
}

fn chosen(
  drops drops: List(Drop),
  total_weight total_weight: Int,
  entropy entropy: BitArray,
) -> Int {
  case entropy {
    <<word:size(32), _:bits>> ->
      walked(drops:, point: word * total_weight / word_range)
    _ -> panic as "the caller drew pick_bytes of entropy"
  }
}

/// The list with the items `keep` refuses removed, and `None` when no item is left (`pick`
/// panics on a list with none). The rest keep their order and their recorded weights, and
/// `total_weight` is their sum, so the words that picked a left-out item spread over the rest
/// by those weights.
pub fn only(
  list whole: DropList,
  keep keep: fn(Int) -> Bool,
) -> Option(DropList) {
  case list.filter(whole.drops, fn(drop) { keep(drop.item2_id) }) {
    [] -> None
    drops ->
      Some(
        DropList(
          ..whole,
          drops:,
          total_weight: list.fold(drops, 0, fn(sum, drop) { sum + drop.weight }),
        ),
      )
  }
}

/// The number of values a 32-bit word takes.
const word_range = 4_294_967_296

/// The item whose weights, laid end to end, hold `point`: each drop takes its weight off the
/// point until the point falls inside one.
fn walked(drops drops: List(Drop), point point: Int) -> Int {
  case drops {
    [] -> panic as "a point below the total weight falls in a drop"
    [Drop(item2_id:, weight:), ..rest] ->
      case point < weight {
        True -> item2_id
        False -> walked(drops: rest, point: point - weight)
      }
  }
}

/// The creatures that have a list, in no set order.
pub fn creatures(lists lists: DropLists) -> List(Int) {
  dict.keys(lists.by_creature)
}

/// The lists of the rows over the client's tables, or every refusal: a list whose
/// Creature2 row the tables lack, a row whose Item2 row they lack and a list with no row.
/// A row whose item is deprecated is left out by `only`, so a list left with no row has no list
/// at all and its creature owes no draw. The rows are in creature then item order, as the load's query gives them.
pub fn select(
  rows rows: List(Row),
  tables tables: table_store.Tables,
) -> Result(DropLists, List(Refusal)) {
  let #(lists, refusals) =
    list.chunk(rows, fn(row) { row.list_id })
    |> list.map(fn(chunk) { list_of(chunk:, tables:) })
    |> result.partition
  case list.flatten(list.reverse(refusals)) {
    [] -> Ok(DropLists(by_creature: dict.from_list(option.values(lists))))
    refusals -> Error(refusals)
  }
}

/// One list from the rows of one `list_id`, none when every item is deprecated.
fn list_of(
  chunk chunk: List(Row),
  tables tables: table_store.Tables,
) -> Result(Option(#(Int, DropList)), List(Refusal)) {
  case chunk {
    [] -> Error([])
    [first, ..] -> list_of_rows(first:, chunk:, tables:)
  }
}

fn list_of_rows(
  first first: Row,
  chunk chunk: List(Row),
  tables tables: table_store.Tables,
) -> Result(Option(#(Int, DropList)), List(Refusal)) {
  let creature_refusals = case
    creature2.get(tables:, id: Creature2Id(first.creature_id))
  {
    Ok(_) -> []
    Error(Nil) -> [
      Refusal(
        table:,
        row: RowId(first.list_id),
        rule: "Creature2 "
          <> int.to_string(first.creature_id)
          <> " has no row in the client's table",
      ),
    ]
  }
  let items = list.filter_map(chunk, fn(row) { item_of(row:) })
  let looked =
    list.map(items, fn(item) {
      #(item, item2.get(tables:, id: Item2Id(item.1.item2_id)))
    })
  let item_refusals =
    list.filter_map(looked, fn(found) {
      let #(item, row) = found
      case row {
        Ok(_) -> Error(Nil)
        Error(Nil) ->
          Ok(Refusal(
            table: "creature_drop",
            row: RowName(
              int.to_string(first.list_id)
              <> "/"
              <> int.to_string(item.1.item2_id),
            ),
            rule: "Item2 "
              <> int.to_string(item.1.item2_id)
              <> " has no row in the client's table",
          ))
      }
    })
  let empty_refusals = case items {
    [] -> [
      Refusal(table:, row: RowId(first.list_id), rule: "the list has no row"),
    ]
    [_, ..] -> []
  }
  case list.flatten([creature_refusals, item_refusals, empty_refusals]) {
    [] -> {
      let drops = list.map(items, fn(item) { item.1 })
      let deprecated =
        list.filter_map(looked, fn(found) {
          case result.map(found.1, item_property.is_proxy) {
            Ok(True) -> Ok({ found.0.1 }.item2_id)
            _ -> Error(Nil)
          }
        })
      DropList(
        creature_id: first.creature_id,
        observed_kills: first.kills,
        drops:,
        total_weight: list.fold(drops, 0, fn(sum, drop) { sum + drop.weight }),
        rank_guess: first.rank_guess,
      )
      |> only(keep: fn(item2_id) { !list.contains(deprecated, item2_id) })
      |> option.map(fn(list) { #(first.creature_id, list) })
      |> Ok
    }
    refusals -> Error(refusals)
  }
}

/// The item a result row holds, none for the row of a list with no item.
fn item_of(row row: Row) -> Result(#(Int, Drop), Nil) {
  case row.item2_id, row.drops {
    Some(item2_id), Some(weight) -> Ok(#(row.list_id, Drop(item2_id:, weight:)))
    _, _ -> Error(Nil)
  }
}

/// What the drop lists leave undone, for the coverage measure.
pub fn gaps() -> List(gap.Entry) {
  [
    gap.Entry(
      area: "Loot drops",
      missing: "a destructible (unit type 2) drops no items: the retail drop import takes creatures of unit types 0 and 13 alone, and no record says what a destructible gives",
    ),
    gap.Entry(
      area: "Loot drops",
      missing: "a kill drops no cash: the retail record of drops holds none, so no drop sends a pickup unit for cash, though the creature the client chooses for an amount of cash is built (genesis_prime/shared/unit/pinata_look); a take of cash and the vacuum of cash have no producer and run only on a drop edited to cash, since the holder makes every drop an item (genesis_prime/character/loot_holder)",
    ),
    gap.Entry(
      area: "Loot drops",
      missing: "the record gives no count of items for a kill and no rule for a boss: items per kill is the server's choice (the game number loot_items_per_kill) and boss drops are picked as any creature's are, the lists being used only as weights between items",
    ),
    gap.Entry(
      area: "Loot drops",
      missing: "the record gives no stack count for an item, so stack counts are the server's choice (the game number loot_stack_count)",
    ),
    gap.Entry(
      area: "Loot drops",
      missing: "a creature the record's pages give no list drops nothing: creatures with no list are counted apart by the import, class by class",
    ),
    gap.Entry(
      area: "Loot drops",
      missing: "quest items on a list: a quest item that a collect objective names (Item2Family 24) drops only to a player whose open objective still needs it; an item that starts a quest (an activation) is withheld from a player whose faction the quest refuses (CanAcceptQuest's faction check), but the other conditions of CanAcceptQuest (level, prerequisite quests and prerequisiteId, exclusions, repeat period) are not judged, so such an item still drops to a player who fails them; the items of that family that a quest's gate needs (a preq_item), and those with no client tie, still drop to any player, and a quest item stack is the loot_stack_count of an ordinary drop, not capped at the shortage; a quest's turn-in reward is not filtered, so quest 3524 (for either faction) gives item 6484, a reward row the client shows in its reward pane, which starts the Exile-only quest 3522, to a Dominion player who cannot use it",
    ),
    gap.Entry(
      area: "Loot drops",
      missing: "loot rolls: no roll among players for an item",
    ),
    gap.Entry(
      area: "Loot drops",
      missing: "the holder's drops: a drop lives in the holder as long as its corpse (a server guess, no client or retail value is known); the drops are lost without a word at a logout, a map change or a camp (the client removes its units at a world change, so the pickup units go; that it also empties its loot manager then is not read, so the silent clear at a map change, a camp and a logout is a guess; a map change keeps the count of loot ids given, but a camp or a logout followed by a new play starts the ids at the first value again, which would meet an entry the client still holds if the guess is wrong); the roll time is sent as 0 and the master list as empty; whether the client's loot spray needs a parent unit id is open, so the notify's parent unit id is sent as 0, and the pickup unit carries the creature and display the client chooses for the item (its LootPinataInfo row, else Creature2 17512), the display being the first entry by id of the creature's group, a server guess, since the client's weighted pick runs only for units it creates itself and two chest creatures (58320 and 65527) have six entries; the client gives nil for an Item2 row its table load leaves out (0x1404422f0 files only the rows that pass its checks; the item info 0x1400b5df0 gives nil for the rest) and then chooses Creature2 17512, while the server gives the creature of its own Item2 row, and those rows are not counted; what an outfit info and two factions of 0 do for it is open, so each is sent as 0",
    ),
    gap.Entry(
      area: "Loot drops",
      missing: "kinds 6 to 9 of the loot the client's chooser names (a virtual item, a loot spell, an account item and an account currency) have no drop: the server rolls item drops only, so no pickup unit is built for them",
    ),
    gap.Entry(
      area: "Loot drops",
      missing: "a take or a vacuum is not refused for a player under crowd control (a state of CCStates with flag 4) or riding a taxi, which the client's CanPlayerCollect (0x1403ad600) refuses before it sends a click's take, because the server holds no crowd-control or ride state for a player; a vacuum is sent under crowd control, as its sender tests none",
    ),
    gap.Entry(
      area: "Loot drops",
      missing: "a take with the one bit set (the loot window's take of one item) is refused and nothing is taken, since the server builds no loot window and the client's own take of a click sends the bit clear",
    ),
    gap.Entry(
      area: "Loot drops",
      missing: "the range of a take: a click is held to 5.0 between the edges (IsUnitLootableInRange, 0x1403a6440) and a vacuum to 30.0 (GameFormula 326, CanTakeLoot 0x1403a64f0, which sets the client's can-vacuum flag); the pickup unit's radius is taken as 0.0 and the vacuum's range is counted between the same edges, both guesses; only a vacuum takes a drop of currency at any range, a click holds it to 5.0 too",
    ),
    gap.Entry(
      area: "Loot drops",
      missing: "an owed take is judged on arrival only: a player's death and the range are judged when a take arrives, not judged again when it starts behind earlier takes, so a death or a move while earlier takes are owed does not stop it (the owed entry holds no take kind, so a click's range and a vacuum's cannot be told apart then)",
    ),
    gap.Entry(
      area: "Loot drops",
      missing: "a drop that meets a full bag stays in the holder when it is taken, and the take sends nothing, a server choice: the client's own reply to a full bag is not read",
    ),
    gap.Entry(
      area: "Loot drops",
      missing: "the join of a creature to a page (its name, its zone, its rank and the fallback for a rank that differs) is the server's choice: no client table links a creature to a page",
    ),
  ]
}
