//// The rule of the client's unlock request for an item (0x0400): which entries a used item gives
//// the account and the frames that answer it.
////
//// ```
//// 0x0400 (the item's place) ─▶ decide ─▶ NotSent   the place is none the client's lookup finds an item at
////                                      ├ Invalid   no item, no Item2 row or no set: 0x0985 with 2
////                                      ├ AlreadyHeld every entry held: 0x0985 with 0
////                                      └ Grants    the store spends one of the item and gives the entries,
////                                                  then 0x0982 for each entry and 0x0985 with 1
//// ```
////
//// - The client's sender `0x1404528b0` looks the item up with `0x1403ac780`, which finds an item
////   only at a location of 0, 1, 2, 5, 8, 9 or 10 (`opcode.0x400`, `0x1404528b0`). It answers 2
////   itself for no item, no Item2 row, an Item2 genericUnlockSetId of 0 (offset 0x1d8) or a set
////   with no entry it has a record for, and 0 when the account holds every entry of the set, and
////   sends 0x0400 only otherwise. The explicit bounds of the salvage sender 0x1403c1460 and of the
////   delete sender 0x1403c1360 are not in it.
//// - Every set of the client's table is of account scope (genericUnlockScopeEnum 0) with one
////   entry (`derivation` fails the load of any other), so the held entries are the account's and
////   no request is partial: the client's confirm of a partial unlock (result 3), the character's
////   list of entries (0x0983) and the refresh of an entry (0x0984) are not built.
//// - Marked guess: a used dye is used up, one of its stack, in the same store write that gives
////   the entries; the client's sender does not say what the server does with the item. An item
////   whose row holds no charges has nothing to use up and is answered as invalid.

import genesis_prime/data/message/bit_stream
import genesis_prime/data/message/generic_unlock_added.{GenericUnlockAdded}
import genesis_prime/data/message/generic_unlock_list.{GenericUnlockList}
import genesis_prime/data/message/generic_unlock_result.{GenericUnlockResult}
import genesis_prime/data/message/item_place.{type ItemPlace}
import genesis_prime/data/table/generic_unlock_entry
import genesis_prime/data/table/generic_unlock_set.{type GenericUnlockSet}
import genesis_prime/data/table/id.{type Item2Id, GenericUnlockEntryId}
import genesis_prime/data/table/item2
import genesis_prime/data/table/loader/store as table_store
import genesis_prime/platform/socket/frame.{type Frame, Frame}
import genesis_prime/platform/store/store.{type HeldItem}
import genesis_prime/shared/item/item_lookup
import gleam/dict.{type Dict}
import gleam/int
import gleam/list
import gleam/result

/// The result 0 of 0x0985: the account holds every entry of the item's set.
pub const result_already_acquired = 0

/// The result 1 of 0x0985: the entries were given.
pub const result_granted = 1

/// The result 2 of 0x0985: the item has no set, or the place holds no item.
pub const result_invalid = 2

/// The locations `0x1403ac780` finds a held item at: equipped, bags, bank, shared realm bank and
/// the three it names by their counts.
const searched_locations = [0, 1, 2, 5, 8, 9, 10]

/// What the rule makes of a request.
pub type Decision {
  /// The place is one the client's own lookup never finds an item at, so the client does not send
  /// it: the request ends with no effect.
  NotSent
  /// The place holds no item, or the item's set gives no entry: the result is `result_invalid`.
  Invalid
  /// The account holds every entry of the item's set: the result is `result_already_acquired`.
  AlreadyHeld
  /// The item gives these entries, none of them held yet.
  Grants(item: HeldItem, entries: List(Int))
}

const sets_key: table_store.DerivedKey(Dict(Int, List(Int))) =
  table_store.DerivedKey("GenericUnlockSets")

/// The entries of every GenericUnlockSet row, by the row's id, built once at the tables' load. The
/// load fails for a set of any scope but 0, one that does not give exactly one entry, or one that
/// names an entry the GenericUnlockEntry table has no row for.
pub fn derivation() -> table_store.Derivation {
  table_store.derivation(key: sets_key, build: fn(tables) {
    generic_unlock_set.all(tables)
    |> list.try_map(fn(set) {
      built(tables:, set:)
      |> result.map(fn(entries) { #(set.id, entries) })
      |> result.map_error(described)
    })
    |> result.map(dict.from_list)
  })
}

/// Why a set row is not built.
type NotBuilt {
  /// The row's scope is not 0, the account.
  ScopeNotBuilt(set_id: Int, scope: Int)
  /// The row gives other than one entry.
  NotOneEntry(set_id: Int, entries: Int)
  /// The row names an entry the GenericUnlockEntry table has no row for.
  EntryHasNoRow(set_id: Int, entry: Int)
}

fn described(why why: NotBuilt) -> String {
  let named = "the GenericUnlockSet row " <> int.to_string(why.set_id)
  case why {
    ScopeNotBuilt(scope:, ..) ->
      named
      <> " has scope "
      <> int.to_string(scope)
      <> ", and only scope 0 (the account) is built"
    NotOneEntry(entries:, ..) ->
      named
      <> " gives "
      <> int.to_string(entries)
      <> " entries, and only one entry is built"
    EntryHasNoRow(entry:, ..) ->
      named
      <> " names the entry "
      <> int.to_string(entry)
      <> ", which the GenericUnlockEntry table has no row for"
  }
}

fn built(
  tables tables: table_store.Tables,
  set set: GenericUnlockSet,
) -> Result(List(Int), NotBuilt) {
  let entries = entries_of(set:)
  case set.generic_unlock_scope_enum, entries {
    0, [entry] ->
      case generic_unlock_entry.get(tables:, id: GenericUnlockEntryId(entry)) {
        Ok(_) -> Ok(entries)
        Error(Nil) -> Error(EntryHasNoRow(set_id: set.id, entry:))
      }
    0, _ -> Error(NotOneEntry(set_id: set.id, entries: list.length(entries)))
    scope, _ -> Error(ScopeNotBuilt(set_id: set.id, scope:))
  }
}

/// The non-zero entry ids of a set row, in column order.
pub fn entries_of(set set: GenericUnlockSet) -> List(Int) {
  list.filter(
    [
      set.generic_unlock_entry_id00,
      set.generic_unlock_entry_id01,
      set.generic_unlock_entry_id02,
      set.generic_unlock_entry_id03,
      set.generic_unlock_entry_id04,
      set.generic_unlock_entry_id05,
    ],
    fn(entry) { entry != 0 },
  )
}

/// What the request for the item at `place` is, judged against the items held and the entries the
/// account holds.
pub fn decide(
  tables tables: table_store.Tables,
  items items: List(HeldItem),
  held held: List(Int),
  place place: ItemPlace,
) -> Decision {
  case list.contains(searched_locations, place.location) {
    False -> NotSent
    True ->
      case item_lookup.held_at(items:, place:) {
        Error(Nil) -> Invalid
        Ok(item) -> decided(tables:, item:, held:)
      }
  }
}

fn decided(
  tables tables: table_store.Tables,
  item item: HeldItem,
  held held: List(Int),
) -> Decision {
  case entries_of_item(tables:, item2_id: item.item2_id) {
    Error(Nil) -> Invalid
    Ok(entries) ->
      case list.all(entries, list.contains(held, _)) {
        True -> AlreadyHeld
        False -> Grants(item:, entries:)
      }
  }
}

/// The GenericUnlockEntry ids of the unlock set the item names, an error for an item that names
/// none.
pub fn entries_of_item(
  tables tables: table_store.Tables,
  item2_id item2_id: Item2Id,
) -> Result(List(Int), Nil) {
  use row <- result.try(item2.get(tables:, id: item2_id))
  dict.get(
    table_store.derived(tables:, key: sets_key),
    row.generic_unlock_set_id,
  )
}

/// The frames of a granted unlock: one 0x0982 for each entry, then 0x0985 with the result 1.
pub fn granted_frames(entries entries: List(Int)) -> List(Frame) {
  list.append(
    list.map(entries, fn(entry_id) {
      Frame(
        message_id: generic_unlock_added.message_id,
        body: bit_stream.must(
          GenericUnlockAdded(entry_id:),
          generic_unlock_added.encode,
        ),
      )
    }),
    [result_frame(result: result_granted)],
  )
}

/// The frame of a 0x0985 with the result.
pub fn result_frame(result result: Int) -> Frame {
  Frame(
    message_id: generic_unlock_result.message_id,
    body: bit_stream.must(
      GenericUnlockResult(result:),
      generic_unlock_result.encode,
    ),
  )
}

/// The frame of the 0x0981 that lists the entries the account holds.
pub fn list_frame(entries entry_ids: List(Int)) -> Frame {
  Frame(
    message_id: generic_unlock_list.message_id,
    body: bit_stream.must(
      GenericUnlockList(entry_ids:),
      generic_unlock_list.encode,
    ),
  )
}
