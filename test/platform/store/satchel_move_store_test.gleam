//// The moves of crafting material between the bags and the supply satchel on the real store,
//// against a migrated database of the test's own (`test/support/database_support.gleam`).
//// Expected values come from these places.
//// - The store's contract in the doc comments of `MoveToSatchel`, `MoveFromSatchel` and
////   `MaterialChange` (`genesis_prime/platform/store/store`): a move is saved whole or not at
////   all, in one statement that changes the items and the satchel's count together, and writes
////   only while the character's epoch is the request's and the rows hold what the request was
////   made over (the stack's count, the satchel's count); a move out is answered `Bought` with
////   the satchel's count after it and the stacks it made.
//// - Each login raises the session epoch (`loot_save_test`), so a request is made under the
////   epoch of the login just before it.
//// - A move the store did not save leaves the items and the counts as they were and writes no
////   0x0199: the rule's answer to `ItemsNotSaved` and `SaveRefused` is the log line and the
////   0x056A with code 5, DbFailure (`opcode.0x56a`, as the inventory's own moves).
//// The material of Item2 14781 is TradeskillMaterial 11.

import genesis_prime/character/item/inventory
import genesis_prime/character/item/satchel_move.{In, Moving, Out}
import genesis_prime/data/message/item_action_failed.{ItemActionFailed}
import genesis_prime/data/table/id.{Item2Id}
import genesis_prime/platform/store/store.{
  type AccountId, type CharacterId, type HeldItem, type HeldMaterial, Bought,
  CharacterCreated, CharacterLoaded, ForItems, HeldItem, HeldMaterial,
  ItemsNotSaved, ItemsSaved, MaterialChange, NewItem, NewStack, SaveRefused,
  StackGrowth,
}
import gleam/list
import platform/store/account_store_support.{type Store}
import support/character_support
import tools/owned_test

const omni_plasm = 14_781

/// A character holding the Novice set and these stacks of Item2 14781, each `#(bag index,
/// count)`, in the inventory.
fn holding(
  store store: Store,
  stacks stacks: List(#(Int, Int)),
) -> #(AccountId, CharacterId) {
  let account =
    account_store_support.insert_account(store:, login_name: "login-1")
  let assert CharacterCreated(character_id:) =
    account_store_support.create_holding(
      store:,
      account:,
      name: "Ab Cd",
      slots: 1,
      items: list.append(
        character_support.row_466_items(),
        list.map(stacks, fn(stack) {
          NewItem(
            item2_id: Item2Id(omni_plasm),
            location: 1,
            bag_index: stack.0,
            stack_count: stack.1,
            charges: 0,
          )
        }),
      ),
    )
    as "a character holding the Novice set and the stacks"
  #(account, character_id)
}

/// The items and the satchel's counts a load of the character gives.
fn loaded(
  store store: Store,
  account account: AccountId,
  character_id character_id: CharacterId,
) -> #(List(HeldItem), List(HeldMaterial)) {
  let assert CharacterLoaded(items:, materials:, ..) =
    account_store_support.load_character(store:, account:, character_id:)
  #(list.filter(items, fn(item) { item.location == 1 }), materials)
}

/// The store's answer to a move, asked under the epoch of a login of its own.
fn saved(
  store store: Store,
  account account: AccountId,
  character_id character_id: CharacterId,
  change change: satchel_move.Change,
) -> store.ItemsAnswer {
  let epoch = account_store_support.login_epoch(store:, account:, character_id:)
  asked(store:, account:, character_id:, epoch:, change:)
}

fn asked(
  store store: Store,
  account account: AccountId,
  character_id character_id: CharacterId,
  epoch epoch: store.SessionEpoch,
  change change: satchel_move.Change,
) -> store.ItemsAnswer {
  let assert ForItems(answer) =
    account_store_support.ask(
      store:,
      request: satchel_move.request(
        moving: Moving(guid: 0, change:),
        account_id: account,
        character_id:,
        session_epoch: epoch,
      ),
    )
    as "a move is answered with the answer of the items"
  answer
}

fn stack_of(
  items items: List(HeldItem),
  index index: Int,
) -> Result(HeldItem, Nil) {
  list.find(items, fn(item) { item.bag_index == index })
}

fn made_stack(index index: Int, count count: Int) -> store.NewStack {
  NewStack(
    location: 1,
    bag_index: index,
    stack_count: count,
    words: store.plain_words,
  )
}

pub fn a_saved_move_in_changes_the_item_and_the_satchel_count_together_test() -> Nil {
  use <- owned_test.run(60_000)
  let store = account_store_support.start_store(pool_size: 2)
  let #(account, character_id) = holding(store:, stacks: [#(1, 100), #(2, 30)])
  let #(held, _) = loaded(store:, account:, character_id:)
  let assert Ok(first) = stack_of(held, 1)
  let assert Ok(second) = stack_of(held, 2)
  // Part of a stack: the stack is lowered and the satchel gets the count.
  assert saved(
      store:,
      account:,
      character_id:,
      change: In(
        item: first,
        count: 40,
        material: MaterialChange(material_id: 11, held: 0, after: 40),
      ),
    )
    == ItemsSaved
  let #(held, materials) = loaded(store:, account:, character_id:)
  assert stack_of(held, 1) == Ok(HeldItem(..first, stack_count: 60))
    as "the stack holds what the move left"
  assert materials == [HeldMaterial(material_id: 11, count: 40)]
    as "the satchel holds what the move took"
  // A whole stack: the item is deleted.
  assert saved(
      store:,
      account:,
      character_id:,
      change: In(
        item: second,
        count: 30,
        material: MaterialChange(material_id: 11, held: 40, after: 70),
      ),
    )
    == ItemsSaved
  let #(held, materials) = loaded(store:, account:, character_id:)
  assert stack_of(held, 2) == Error(Nil) as "the stack moved whole is gone"
  assert stack_of(held, 1) == Ok(HeldItem(..first, stack_count: 60))
  assert materials == [HeldMaterial(material_id: 11, count: 70)]
  account_store_support.stop(store)
}

pub fn a_saved_move_out_makes_the_items_and_lowers_the_count_together_test() -> Nil {
  use <- owned_test.run(60_000)
  let store = account_store_support.start_store(pool_size: 2)
  let #(account, character_id) = holding(store:, stacks: [#(1, 100), #(2, 200)])
  let #(held, _) = loaded(store:, account:, character_id:)
  let assert Ok(first) = stack_of(held, 1)
  let assert Ok(full) = stack_of(held, 2)
  // The stack at index 1 goes into the satchel whole, so the slot is free.
  assert saved(
      store:,
      account:,
      character_id:,
      change: In(
        item: first,
        count: 100,
        material: MaterialChange(material_id: 11, held: 0, after: 100),
      ),
    )
    == ItemsSaved
  // 60 come out: 50 fill the stack at index 2 to its 250 and 10 make a stack at index 1.
  let epoch = account_store_support.login_epoch(store:, account:, character_id:)
  let assert Bought(amount:, made:) =
    asked(
      store:,
      account:,
      character_id:,
      epoch:,
      change: Out(
        material: MaterialChange(material_id: 11, held: 100, after: 40),
        item2_id: Item2Id(omni_plasm),
        grow: [
          StackGrowth(
            item_guid: full.item_guid,
            held_count: 200,
            new_count: 250,
          ),
        ],
        make: [made_stack(index: 1, count: 10)],
      ),
    )
    as "a move out is answered with the satchel's count and the stacks it made"
  assert amount == 40
  let #(held, materials) = loaded(store:, account:, character_id:)
  assert stack_of(held, 2) == Ok(HeldItem(..full, stack_count: 250))
    as "the stack grew"
  let assert Ok(new) = stack_of(held, 1)
  assert new.item2_id == Item2Id(omni_plasm) && new.stack_count == 10
    as "the stack is made"
  assert made == [new]
    as "the answer carries the stack with the guid the store gave it"
  assert materials == [HeldMaterial(material_id: 11, count: 40)]
    as "the satchel holds what the move left"
  account_store_support.stop(store)
}

pub fn a_move_with_a_stale_session_epoch_or_a_changed_held_count_changes_nothing_test() -> Nil {
  use <- owned_test.run(60_000)
  let store = account_store_support.start_store(pool_size: 2)
  let #(account, character_id) = holding(store:, stacks: [#(1, 100)])
  let #(held, _) = loaded(store:, account:, character_id:)
  let assert Ok(stack) = stack_of(held, 1)
  let move_in = fn(item: HeldItem, held_count: Int) {
    In(
      item:,
      count: 40,
      material: MaterialChange(
        material_id: 11,
        held: held_count,
        after: held_count + 40,
      ),
    )
  }
  let unchanged = fn(label) {
    let #(after, materials) = loaded(store:, account:, character_id:)
    assert after == held as label
    assert materials == [] as label
  }
  // An older login's request.
  let stale = account_store_support.login_epoch(store:, account:, character_id:)
  let current =
    account_store_support.login_epoch(store:, account:, character_id:)
  assert store.session_epoch_number(current) > store.session_epoch_number(stale)
  assert asked(
      store:,
      account:,
      character_id:,
      epoch: stale,
      change: move_in(stack, 0),
    )
    == ItemsNotSaved
    as "an older login's move in is not saved"
  unchanged("a stale move in changes nothing")
  // A stack that holds another count than the request was made over.
  assert saved(
      store:,
      account:,
      character_id:,
      change: move_in(HeldItem(..stack, stack_count: 99), 0),
    )
    == ItemsNotSaved
    as "a move in over a count the stack does not hold is not saved"
  unchanged("a move in over a wrong stack count changes nothing")
  // A satchel that holds another count than the request was made over.
  assert saved(store:, account:, character_id:, change: move_in(stack, 5))
    == ItemsNotSaved
    as "a move in over a satchel count it does not hold is not saved"
  unchanged("a move in over a wrong satchel count changes nothing")
  // A move out of a count the satchel does not hold.
  assert saved(
      store:,
      account:,
      character_id:,
      change: Out(
        material: MaterialChange(material_id: 11, held: 30, after: 0),
        item2_id: Item2Id(omni_plasm),
        grow: [],
        make: [made_stack(index: 2, count: 30)],
      ),
    )
    == ItemsNotSaved
    as "a move out over a satchel count it does not hold is not saved"
  unchanged("a move out of material the satchel does not hold changes nothing")
  // The same move saved once is not saved again.
  assert saved(store:, account:, character_id:, change: move_in(stack, 0))
    == ItemsSaved
    as "the move over the counts it was made over is saved"
  assert saved(store:, account:, character_id:, change: move_in(stack, 0))
    == ItemsNotSaved
    as "the same request again meets counts it was not made over"
  let #(after, materials) = loaded(store:, account:, character_id:)
  assert stack_of(after, 1) == Ok(HeldItem(..stack, stack_count: 60))
    as "the stack was lowered once"
  assert materials == [HeldMaterial(material_id: 11, count: 40)]
    as "the satchel was raised once"
  account_store_support.stop(store)
}

pub fn a_failed_save_keeps_items_and_counts_and_sends_no_0x199_test() -> Nil {
  use <- owned_test.run(10_000)
  let items = [
    HeldItem(
      item_guid: 1,
      item2_id: Item2Id(omni_plasm),
      location: 1,
      bag_index: 0,
      stack_count: 100,
      words: store.plain_words,
    ),
  ]
  let materials = [HeldMaterial(material_id: 11, count: 20)]
  let moves = [
    Moving(
      guid: 1,
      change: In(
        item: HeldItem(
          item_guid: 1,
          item2_id: Item2Id(omni_plasm),
          location: 1,
          bag_index: 0,
          stack_count: 100,
          words: store.plain_words,
        ),
        count: 40,
        material: MaterialChange(material_id: 11, held: 20, after: 60),
      ),
    ),
    Moving(
      guid: 0,
      change: Out(
        material: MaterialChange(material_id: 11, held: 20, after: 0),
        item2_id: Item2Id(omni_plasm),
        grow: [],
        make: [made_stack(index: 1, count: 20)],
      ),
    ),
  ]
  list.each(moves, fn(moving) {
    list.each([ItemsNotSaved, SaveRefused(constraint: "a_check")], fn(answer) {
      let #(after_items, after_materials, effects) =
        satchel_move.answered(
          items:,
          materials:,
          moving:,
          answer:,
          now_unix_ms: 0,
        )
      assert after_items == items as "the items stay as they were"
      assert after_materials == materials as "the counts stay as they were"
      assert !list.any(effects, fn(effect) {
        case effect {
          inventory.Send(frame:) -> frame.message_id == 0x0199
          inventory.Log(..) -> False
        }
      })
        as "no 0x0199: the satchel did not change"
      assert list.any(effects, fn(effect) {
        case effect {
          inventory.Log(..) -> True
          inventory.Send(..) -> False
        }
      })
        as "the failure is logged"
      assert list.any(effects, fn(effect) {
        case effect {
          inventory.Send(frame:) ->
            frame.message_id == item_action_failed.message_id
            && item_action_failed.decode(frame.body)
            == Ok(ItemActionFailed(unread_1: moving.guid, code: 5))
          inventory.Log(..) -> False
        }
      })
        as "the player is answered with the 0x056A of code 5, DbFailure"
    })
  })
}
