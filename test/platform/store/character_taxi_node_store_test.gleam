//// The unlocked taxi nodes on the real store, against a migrated database of the test's own
//// (`test/support/database_support.gleam`). Expected values come from these places.
//// - `priv/migrations/0093_character_taxi_node.sql`: one row for each character and node, deleted
////   with the character, and the check that a node's id fits the 14 bits the client reads
////   (`0x14007a530`).
//// - The store's contract in the doc comments of `SaveTaxiNode` and `TaxiNodesAnswer`
////   (`genesis_prime/platform/store/store`): the statement changes rows only while the character's
////   epoch is the request's, and a node stored again changes nothing.

import genesis_prime/platform/store/store.{
  type AccountId, AccountId, CharacterLoaded, ForTaxiNodes, ForWorld,
  LoadCharacter, SaveTaxiNode, TaxiNodeAlreadyStored, TaxiNodeNotHeld,
  TaxiNodeRefused, TaxiNodeSaved, TaxiNodes, World,
}
import genesis_prime/platform/store/worker
import gleam/int
import gleam/list
import gleam/result
import platform/store/account_store_support.{type Store}
import pog
import tools/owned_test

const id_check = "character_taxi_node_id_fits_14_bits"

/// What a load of the character gives: the epoch it raised and the nodes the rows hold.
fn loaded(
  store store: Store,
  account account: AccountId,
  character_id character_id: Int,
) -> #(store.SessionEpoch, List(Int)) {
  let assert ForWorld(CharacterLoaded(session_epoch:, taxi_nodes:, ..)) =
    account_store_support.ask(
      store:,
      request: World(LoadCharacter(account, store.character_id(character_id), 0)),
    )
    as "the account has the character"
  #(session_epoch, taxi_nodes)
}

fn save(
  store store: Store,
  account account: AccountId,
  character_id character_id: Int,
  epoch epoch: store.SessionEpoch,
  node node: Int,
) -> store.TaxiNodesAnswer {
  let assert ForTaxiNodes(answer) =
    account_store_support.ask(
      store:,
      request: TaxiNodes(SaveTaxiNode(
        account_id: account,
        character_id: store.character_id(character_id),
        session_epoch: epoch,
        taxi_node_id: node,
      )),
    )
    as "a save is answered with the answer of the taxi nodes"
  answer
}

pub fn taxi_unlock_set_survives_relogin_test() -> Nil {
  use <- owned_test.run(60_000)
  let store = account_store_support.start_store(pool_size: 2)
  let #(account, mine, theirs) =
    account_store_support.two_characters(store:, class_id: 4)
  let #(epoch, held) = loaded(store:, account:, character_id: mine)
  assert held == [] as "a character that unlocked none loads none"
  let #(their_epoch, _) = loaded(store:, account:, character_id: theirs)
  assert save(store:, account:, character_id: mine, epoch:, node: 106)
    == TaxiNodeSaved
    as "the first save stores the node"
  assert save(store:, account:, character_id: mine, epoch:, node: 106)
    == TaxiNodeAlreadyStored
    as "the same node again is already stored, so a retry is safe"
  assert save(store:, account:, character_id: mine, epoch:, node: 5)
    == TaxiNodeSaved
  assert account_store_support.taxi_nodes_of(
      pool: store.pool,
      character_id: mine,
    )
    == [5, 106]
    as "one row for each node, keyed by the character and the node"
  assert save(
      store:,
      account:,
      character_id: theirs,
      epoch: their_epoch,
      node: 106,
    )
    == TaxiNodeSaved
    as "another character unlocks the same node: the key includes the character"
  // The relogin: a new load raises the epoch and gives the saved set in id order.
  let #(_, after) = loaded(store:, account:, character_id: mine)
  assert after == [5, 106]
    as "a later login loads the character's nodes, in id order"
  assert loaded(store:, account:, character_id: theirs).1 == [106]
    as "and no one else's"
  list.each([0, -5, 16_384], fn(id) {
    let #(epoch, _) = loaded(store:, account:, character_id: mine)
    assert save(store:, account:, character_id: mine, epoch:, node: id)
      == TaxiNodeRefused(constraint: id_check)
      as { "the id " <> int.to_string(id) <> " is refused by the check" }
  })
  assert save(
      store:,
      account:,
      character_id: mine,
      epoch: loaded(store:, account:, character_id: mine).0,
      node: 16_383,
    )
    == TaxiNodeSaved
    as "the largest id of 14 bits is stored"
  assert pog.query("delete from character where character_id = $1")
    |> pog.parameter(pog.int(mine))
    |> pog.execute(store.pool)
    |> result.is_ok
  assert account_store_support.taxi_nodes_of(
      pool: store.pool,
      character_id: mine,
    )
    == []
    as "a deleted character keeps no node"
  assert account_store_support.taxi_nodes_of(
      pool: store.pool,
      character_id: theirs,
    )
    == [106]
  account_store_support.stop(store)
}

/// Outside the list: a save under an old login or for a character the account lacks changes nothing.
pub fn a_save_of_a_character_a_later_login_holds_is_not_held_test() -> Nil {
  use <- owned_test.run(60_000)
  let store = account_store_support.start_store(pool_size: 2)
  let #(account, mine, _) =
    account_store_support.two_characters(store:, class_id: 4)
  let #(first_epoch, _) = loaded(store:, account:, character_id: mine)
  let #(_, _) = loaded(store:, account:, character_id: mine)
  assert save(store:, account:, character_id: mine, epoch: first_epoch, node: 5)
    == TaxiNodeNotHeld
    as "a later login raised the epoch past the request's"
  assert account_store_support.taxi_nodes_of(
      pool: store.pool,
      character_id: mine,
    )
    == []
  assert save(
      store:,
      account: AccountId(0),
      character_id: mine,
      epoch: first_epoch,
      node: 5,
    )
    == TaxiNodeNotHeld
    as "the account has no such character"
  account_store_support.stop(store)
}

/// Outside the list: the check's name is one the worker maps.
pub fn character_taxi_node_id_check_is_a_mapped_constraint_test() -> Nil {
  use <- owned_test.run(60_000)
  assert list.contains(worker.mapped_constraints(), id_check)
    as "the worker maps the check by its name, which a test reads from the catalogue"
}
