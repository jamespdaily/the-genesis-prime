//// The character's rule for the client's unlock request for an item (`character_rule.step` on
//// `GenericUnlockRequested`, then the store's answer), over the shared fixture tables (the
//// client's GenericUnlockSet and GenericUnlockEntry tables whole, Item2 29004 and 91233). Expected
//// values come from these places.
//// - `0x1404528b0` (the client's sender): the item is the one `0x1403ac780` finds at the place
////   (a location of 0, 1, 2, 5, 8, 9 or 10 with an index below that location's count, else
////   none). No item, or a set id of 0 (offset 0x1d8), is result 2; each of the set's six entry
////   ids that is not 0 is looked up in the account's list, and none left is result 0. The
////   explicit bounds of 0x1403c1460 (the salvage sender) and of 0x1403c1360 (the delete sender)
////   are not in it.
//// - `0x140452a30`: 0x0985 result 0 shows text 0xba77b ("This unlock has already been acquired."),
////   1 shows 0xba787 ("Unlock Granted!"), 2 shows 0xba77c ("This unlock is invalid.").
//// - `tools/table_rows`: Item2 29004 holds GenericUnlockSet 101, one in a stack and one charge;
////   Item2 91233 holds set 210 and stacks to 99 with one charge. Sets 101 and 210 are scope 0
////   with one entry each, the entry of the set's own number (entries 01 to 05 are 0).
//// - `Item.CodeEnumItemUpdateReason`: ConsumeCharge is 1, the reason the client shows a used-up
////   item for (0x0148) and a lowered stack (0x017F).
//// Marked guess: a used dye is used up, one of its stack (the client's sender does not say what
//// the server does with the item after the grant).

import genesis_prime/character/character.{type State, State}
import genesis_prime/character/character_ask
import genesis_prime/character/character_out.{type Out, ToUnit}
import genesis_prime/character/character_rule
import genesis_prime/character/character_settings.{type Rules}
import genesis_prime/character/generic_unlock
import genesis_prime/character/message as character_message
import genesis_prime/data/message/generic_unlock_added
import genesis_prime/data/message/generic_unlock_request.{GenericUnlockRequest}
import genesis_prime/data/message/generic_unlock_result
import genesis_prime/data/message/item_count_changed
import genesis_prime/data/message/item_place.{ItemPlace}
import genesis_prime/data/message/item_removed
import genesis_prime/data/table/generic_unlock_set.{GenericUnlockSet}
import genesis_prime/data/table/id.{Item2Id}
import genesis_prime/data/table/item2
import genesis_prime/data/table/loader/store as table_store
import genesis_prime/platform/socket/frame.{type Frame}
import genesis_prime/platform/step/step.{type Now, Now}
import genesis_prime/platform/store/store.{
  type HeldItem, DeleteItem, ForItems, ItemsSaved, SpendItem,
}
import genesis_prime/shared/unit/copy
import genesis_prime/unit/message as unit_message
import gleam/list
import gleam/set
import shared/item/item_charge_support
import support/character_rule_driver_support
import support/fixture_tables
import support/path_unlock_support
import support/planted_table.{Integer}
import tools/owned_test

/// Item2 29004: set 101, one in a stack.
const single_dye = 29_004

/// Item2 91233: set 210, a stack of up to 99.
const stacking_dye = 91_233

/// An Item2 with no set (the daily login's first day reward).
const item_without_set = 83_615

const in_bags = 1

const result_invalid = 2

const result_already_acquired = 0

const result_granted = 1

const opcode_item_removed = 0x0148

const opcode_item_count_changed = 0x017F

const opcode_unlock_added = 0x0982

const opcode_unlock_result = 0x0985

const consume_charge = 1

fn clock() -> Now {
  Now(monotonic_ms: 1000, filetime: 133_900_000_000_000_000 + 10_000_000)
}

fn dye(
  guid guid: Int,
  item2 item2: Int,
  count count: Int,
  bag_index bag_index: Int,
) -> HeldItem {
  item_charge_support.held(
    guid:,
    item2:,
    location: in_bags,
    bag_index:,
    count:,
    charges: 1,
  )
}

/// A player who holds `items` besides what it entered with, and whose account holds `held`.
fn player_holding(
  items items: List(HeldItem),
  held held: List(Int),
) -> #(State, Rules) {
  let #(player, rules) = character_rule_driver_support.a_player_with(quests: [])
  #(
    State(
      ..player.character,
      items: list.append(player.character.items, items),
      generic_unlocks: set.from_list(held),
    ),
    rules,
  )
}

fn requesting(
  state state: State,
  rules rules: Rules,
  location location: Int,
  bag_index bag_index: Int,
) -> #(State, List(Out)) {
  character_rule.step(
    state:,
    rules:,
    now: clock(),
    message: character_message.GenericUnlockRequested(
      request: GenericUnlockRequest(place: ItemPlace(location:, bag_index:)),
    ),
  )
}

fn saved(state state: State, rules rules: Rules) -> #(State, List(Out)) {
  character_rule.step(
    state:,
    rules:,
    now: clock(),
    message: character_message.Answered(
      outcome: character_ask.Answered(answer: ForItems(answer: ItemsSaved)),
    ),
  )
}

fn frames_of(outs outs: List(Out)) -> List(Frame) {
  character_rule_driver_support.link_frames(outs:)
}

fn results_of(outs outs: List(Out)) -> List(Int) {
  list.filter_map(frames_of(outs:), fn(frame) {
    case frame.message_id == opcode_unlock_result {
      True -> {
        let assert Ok(message) = generic_unlock_result.decode(frame.body)
        Ok(message.result)
      }
      False -> Error(Nil)
    }
  })
}

fn entries_of_frames(outs outs: List(Out)) -> List(Int) {
  list.filter_map(frames_of(outs:), fn(frame) {
    case frame.message_id == opcode_unlock_added {
      True -> {
        let assert Ok(message) = generic_unlock_added.decode(frame.body)
        Ok(message.entry_id)
      }
      False -> Error(Nil)
    }
  })
}

pub fn dye_use_grants_every_entry_of_its_set_test() -> Nil {
  use <- owned_test.run(60_000)
  // A set row of six entry ids gives each one that is not 0, in column order.
  assert generic_unlock.entries_of(set: GenericUnlockSet(
      id: 1,
      generic_unlock_scope_enum: 0,
      generic_unlock_entry_id00: 5,
      generic_unlock_entry_id01: 0,
      generic_unlock_entry_id02: 7,
      generic_unlock_entry_id03: 0,
      generic_unlock_entry_id04: 0,
      generic_unlock_entry_id05: 9,
    ))
    == [5, 7, 9]
    as "each non-zero entry id of the six columns, in order"
  let #(state, rules) =
    player_holding(
      items: [dye(guid: 9001, item2: stacking_dye, count: 5, bag_index: 40)],
      held: [],
    )
  let decision =
    generic_unlock.decide(
      tables: rules.tables,
      items: state.items,
      held: state.generic_unlocks,
      place: ItemPlace(location: in_bags, bag_index: 40),
    )
  assert decision
    == generic_unlock.Grants(
      item: dye(guid: 9001, item2: stacking_dye, count: 5, bag_index: 40),
      entries: [210],
    )
    as "Item2 91233's set 210 gives its one entry, 210"
  // The request asks the store to give the account the entries together with the spend.
  let #(_, outs) = requesting(state:, rules:, location: in_bags, bag_index: 40)
  let assert [store.Items(SpendItem(gives:, ..))] =
    path_unlock_support.asked(outs:)
    as "the request asks the store once, for the spend of the stack"
  assert gives.account_unlocks == [210]
}

pub fn dye_use_sends_entry_then_granted_result_test() -> Nil {
  use <- owned_test.run(60_000)
  let #(state, rules) =
    player_holding(
      items: [dye(guid: 9001, item2: single_dye, count: 1, bag_index: 40)],
      held: [],
    )
  let #(asked, outs) =
    requesting(state:, rules:, location: in_bags, bag_index: 40)
  assert frames_of(outs:) == []
    as "nothing is told before the store has saved the grant"
  let #(done, outs) = saved(state: asked, rules:)
  assert entries_of_frames(outs:) == [101]
    as "0x0982 gives the entry id of set 101"
  assert results_of(outs:) == [result_granted]
    as "then 0x0985 with the result 1, Unlock Granted"
  let ids =
    list.filter(character_rule_driver_support.written_ids(outs:), fn(id) {
      id == opcode_unlock_added || id == opcode_unlock_result
    })
  assert ids == [opcode_unlock_added, opcode_unlock_result]
    as "the entry is sent before the result"
  assert done.generic_unlocks == set.from_list([101])
    as "the account holds the entry"
}

pub fn generic_unlock_grant_sends_the_new_entry_test() -> Nil {
  use <- owned_test.run(60_000)
  // The unit decides a dye-gated spell by its copy of the account's entries, so the copy the
  // store's answer sends carries the entry the grant gave, with the entries held before it.
  let #(state, rules) =
    player_holding(
      items: [dye(guid: 9001, item2: single_dye, count: 1, bag_index: 40)],
      held: [7],
    )
  let #(asked, _) = requesting(state:, rules:, location: in_bags, bag_index: 40)
  let #(done, outs) = saved(state: asked, rules:)
  assert done.generic_unlocks == set.from_list([101, 7])
    as "the account holds the entry it had and the new one"
  let copies =
    list.filter_map(outs, fn(out) {
      case out {
        ToUnit(unit_message.Copy(
          change: copy.ItemsChanged(generic_unlocks:, ..),
          ..,
        )) -> Ok(generic_unlocks)
        _ -> Error(Nil)
      }
    })
  assert copies == [set.from_list([7, 101])]
    as "one items copy, carrying both entries"
}

pub fn dye_use_when_account_already_has_it_sends_already_acquired_test() -> Nil {
  use <- owned_test.run(60_000)
  let held_dye = dye(guid: 9001, item2: single_dye, count: 1, bag_index: 40)
  let #(state, rules) = player_holding(items: [held_dye], held: [101])
  let #(after, outs) =
    requesting(state:, rules:, location: in_bags, bag_index: 40)
  assert path_unlock_support.asked(outs:) == [] as "the store is not asked"
  assert results_of(outs:) == [result_already_acquired]
    as "0x0985 with the result 0, already acquired"
  assert entries_of_frames(outs:) == []
  assert after == state as "the item is left and the account is as it was"
}

pub fn dye_use_uses_up_one_from_the_stack_test() -> Nil {
  use <- owned_test.run(60_000)
  // A stack of 5 loses one: SpendItem to 4, and 0x017F with the count 4 and reason 1.
  let stack = dye(guid: 9001, item2: stacking_dye, count: 5, bag_index: 40)
  let #(state, rules) = player_holding(items: [stack], held: [])
  let #(asked, outs) =
    requesting(state:, rules:, location: in_bags, bag_index: 40)
  assert list.length(path_unlock_support.asked(outs:)) == 1
    as "a stack of 5 asks the store once"
  let assert [store.Items(SpendItem(item:, stack_count:, gives:, ..))] =
    path_unlock_support.asked(outs:)
    as "a stack of 5 is lowered"
  assert item == stack
  assert stack_count == 4
  assert gives.account_unlocks == [210]
  let #(done, outs) = saved(state: asked, rules:)
  assert list.find(done.items, fn(held) { held.item_guid == 9001 })
    == Ok(dye(guid: 9001, item2: stacking_dye, count: 4, bag_index: 40))
    as "the character holds the lowered stack"
  let assert [count_frame] =
    list.filter(frames_of(outs:), fn(frame) {
      frame.message_id == opcode_item_count_changed
    })
  let assert Ok(count_changed) = item_count_changed.decode(count_frame.body)
  assert count_changed.item_guid == 9001
  assert count_changed.count == 4
  assert count_changed.reason == consume_charge
    as "the reason is ConsumeCharge, 1"
  // The last of a stack is removed: DeleteItem, and 0x0148 with reason 1.
  let single = dye(guid: 9002, item2: single_dye, count: 1, bag_index: 41)
  let #(state, rules) = player_holding(items: [single], held: [])
  let #(asked, outs) =
    requesting(state:, rules:, location: in_bags, bag_index: 41)
  let assert [store.Items(DeleteItem(item:, gives:, ..))] =
    path_unlock_support.asked(outs:)
    as "the last of a stack is deleted"
  assert item == single
  assert gives.account_unlocks == [101]
  let #(done, outs) = saved(state: asked, rules:)
  assert list.find(done.items, fn(held) { held.item_guid == 9002 })
    == Error(Nil)
    as "the character no longer holds it"
  let assert [removed_frame] =
    list.filter(frames_of(outs:), fn(frame) {
      frame.message_id == opcode_item_removed
    })
  let assert Ok(removed) = item_removed.decode(removed_frame.body)
  assert removed.item_guid == 9002
  assert removed.reason == consume_charge as "the reason is ConsumeCharge, 1"
}

pub fn unlock_request_for_item_without_a_set_is_refused_test() -> Nil {
  use <- owned_test.run(60_000)
  let #(_, rules) = player_holding(items: [], held: [])
  let assert Ok(row) =
    item2.get(tables: rules.tables, id: Item2Id(item_without_set))
  assert row.generic_unlock_set_id == 0
    as "the item's row holds no set (offset 0x1d8 of the client's item)"
  let plain = dye(guid: 9003, item2: item_without_set, count: 1, bag_index: 42)
  let #(state, rules) = player_holding(items: [plain], held: [])
  // An item with no set, and places of a listed location that hold no item. The client's own
  // lookup `0x1403ac780` refuses a bag index past its count before it sends, so the server's
  // answer of result 2 for the largest 32-bit index is its own choice for a request the client
  // never sends.
  list.each(
    [
      #("an item with set 0", 42),
      #("an empty place", 77),
      #("the largest 32-bit bag index", 4_294_967_295),
    ],
    fn(case_) {
      let #(name, bag_index) = case_
      let #(after, outs) =
        requesting(state:, rules:, location: in_bags, bag_index:)
      assert results_of(outs:) == [result_invalid] as { name <> ": result 2" }
      assert path_unlock_support.asked(outs:) == []
        as { name <> ": no store request" }
      assert after == state as { name <> ": nothing changes" }
      assert character_rule_driver_support.written_ids(outs:)
        == [opcode_unlock_result]
        as { name <> ": only the result is sent" }
    },
  )
}

pub fn unlock_request_beyond_the_clients_item_place_is_refused_test() -> Nil {
  use <- owned_test.run(60_000)
  let held_dye = dye(guid: 9001, item2: single_dye, count: 1, bag_index: 40)
  let #(state, rules) = player_holding(items: [held_dye], held: [])
  // The client's lookup `0x1403ac780` finds an item only at a location of 0, 1, 2, 5, 8, 9 or
  // 10, so its sender `0x1404528b0` never sends another one (the bounds of 0x1403c1460 and
  // 0x1403c1360, a location of 300 or more, are not part of this sender).
  list.each(
    [
      #("location 3, which the lookup does not list", 3, 40),
      #("location 300", 300, 40),
      #("location 511, the largest of 9 bits", 511, 40),
    ],
    fn(case_) {
      let #(name, location, bag_index) = case_
      let #(after, outs) = requesting(state:, rules:, location:, bag_index:)
      assert frames_of(outs:) == [] as { name <> ": nothing is sent" }
      assert path_unlock_support.asked(outs:) == []
        as { name <> ": the store is not asked" }
      assert after == state as { name <> ": nothing changes" }
      assert character_rule_driver_support.warnings(outs:) != []
        as { name <> ": the refusal is logged" }
    },
  )
}

pub fn every_shipped_set_has_one_account_scope_entry_test() -> Nil {
  use <- owned_test.run(60_000)
  // Every set of the client's table is scope 0 with one entry, so the load holds them.
  let tables = fixture_tables.shared()
  let sets = generic_unlock_set.all(tables)
  assert sets != []
  list.each(sets, fn(set) {
    assert set.generic_unlock_scope_enum == 0
      as "the shipped sets are all of account scope"
    assert list.length(generic_unlock.entries_of(set:)) == 1
      as "the shipped sets give one entry each"
  })
  let planted = fn(changes) {
    let assert Ok(rows) =
      fixture_tables.change(
        rows: fixture_tables.rows(),
        table: "GenericUnlockSet",
        id: 101,
        with: changes,
      )
    let assert Error(table_store.DerivationFailed(name:, reason:)) =
      fixture_tables.load(rows:)
      as "a set the rule cannot give fails the load"
    assert name == "GenericUnlockSets"
    reason
  }
  assert planted([#("genericUnlockScopeEnum", Integer(1))])
    == "the GenericUnlockSet row 101 has scope 1, and only scope 0 (the account) is built"
  assert planted([#("genericUnlockEntryId01", Integer(5))])
    == "the GenericUnlockSet row 101 gives 2 entries, and only one entry is built"
  assert planted([#("genericUnlockEntryId00", Integer(0))])
    == "the GenericUnlockSet row 101 gives 0 entries, and only one entry is built"
}

/// Every Item2 row with a GenericUnlockSet holds a charge (all 418 are type 332 with maxCharges
/// 1), which the use of one takes: Item2 29004 with no charge is a changed row.
pub fn the_load_refuses_a_dye_item_with_no_charge_test() -> Nil {
  use <- owned_test.run(60_000)
  let assert Ok(rows) =
    fixture_tables.change(
      rows: fixture_tables.rows(),
      table: "Item2",
      id: 29_004,
      with: [#("maxCharges", Integer(0))],
    )
  let assert Error(table_store.DerivationFailed(name:, reason:)) =
    fixture_tables.load(rows:)
    as "an item whose unlock takes nothing fails the load"
  assert name == "GenericUnlockSets"
  assert reason
    == "the Item2 row 29004 names a GenericUnlockSet and holds no charge for a use to take"
}
