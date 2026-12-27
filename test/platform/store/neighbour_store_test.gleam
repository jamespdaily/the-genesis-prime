//// The writes and the load of the neighbour links on the real store, against a migrated database
//// of the test's own. Expected values come from these places.
//// - `priv/migrations/0140_residence_neighbour.sql`: one row for each home and neighbour, deleted
////   with the home or the character; the level 0 when made.
//// - The doc comments of `NeighbourRequest` and `NeighbourAnswer`
////   (`genesis_prime/platform/store/store`): a link is both rows or none; only the login of the
////   character that writes is tested; an accept counts each home against the request's limit; an
////   accept of a link that is stored changes nothing.
//// - `HousingLib.NeighborPermissionLevel`: 0 Normal, 1 Roommate.

import genesis_prime/data/message/neighbour_level
import genesis_prime/platform/store/store.{
  type AccountId, type NeighbourAnswer, type SessionEpoch, AcceptNeighbour,
  Accepter, DeleteCharacter, EvictNeighbour, ForNeighbours, Inviter,
  NeighbourAccepted, NeighbourEvicted, NeighbourGone, NeighbourLevelSet,
  NeighbourListFull, NeighbourMissing, NeighbourNotHeld, Neighbours, Select,
  SetNeighbourLevel,
}
import gleam/dynamic/decode
import gleam/erlang/process
import gleam/int
import gleam/list
import platform/store/account_store_support.{type Store}
import pog
import support/account_race_support.{type Scene, Scene}
import support/character_support
import support/table_lock_support
import tools/owned_test

const limit = 25

/// A character with a home, logged in.
type Party {
  Party(account: AccountId, id: Int, home: Int, epoch: SessionEpoch)
}

fn party(store: Store, account: AccountId, name: String) -> Party {
  let id =
    character_support.insert(
      pool: store.pool,
      account:,
      name:,
      class_id: 1,
      path: 2,
    )
  let home =
    character_support.give_residence(
      pool: store.pool,
      character_id: id,
      housing_property_info_id: 35,
    )
  Party(account:, id:, home:, epoch: login(store, account, id))
}

fn login(store: Store, account: AccountId, id: Int) -> SessionEpoch {
  account_store_support.login_epoch(
    store:,
    account:,
    character_id: store.character_id(id),
  )
}

/// A store and two characters with a home each, on two accounts. Characters with no home are
/// stored first, so no home's id is its owner's.
fn pair(pool_size pool_size: Int) -> #(Store, Party, Party) {
  let store = account_store_support.start_store(pool_size:)
  let #(account, _, _) =
    account_store_support.two_characters(store:, class_id: 1)
  let other =
    account_store_support.insert_account(store:, login_name: "login-2")
  let mine = party(store, account, "Ab Cd")
  let eve = party(store, other, "Eve Ef")
  assert mine.home != mine.id && eve.home != eve.id
  #(store, mine, eve)
}

fn neighbour_answer(answer: store.Answer) -> NeighbourAnswer {
  let assert ForNeighbours(answer) = answer
    as "a neighbour request is answered with the neighbours' answer"
  answer
}

fn ask(store: Store, request: store.NeighbourRequest) -> NeighbourAnswer {
  neighbour_answer(account_store_support.ask(
    store:,
    request: Neighbours(request),
  ))
}

fn accepting(
  accepter: Party,
  inviter: Party,
  limit: Int,
) -> store.NeighbourRequest {
  AcceptNeighbour(
    account_id: accepter.account,
    character_id: store.character_id(accepter.id),
    session_epoch: accepter.epoch,
    inviter: store.character_id(inviter.id),
    limit:,
  )
}

fn accept(
  store: Store,
  accepter: Party,
  inviter: Party,
  limit: Int,
) -> NeighbourAnswer {
  ask(store, accepting(accepter, inviter, limit))
}

fn evicting(mine: Party, theirs: Party) -> store.NeighbourRequest {
  EvictNeighbour(
    account_id: mine.account,
    character_id: store.character_id(mine.id),
    session_epoch: mine.epoch,
    neighbour: store.character_id(theirs.id),
  )
}

fn evict(store: Store, mine: Party, theirs: Party) -> NeighbourAnswer {
  ask(store, evicting(mine, theirs))
}

/// The requests of `party`'s store raced for a row the test holds.
fn racing(store: Store, party: Party) -> Scene {
  Scene(
    store:,
    account: party.account,
    characters: [],
    arrivals: process.new_subject(),
  )
}

/// Takes the lock lock_neighbours.sql takes on the party's character. Not `for update`: the
/// foreign key check of an accept's insert would wait for that too, and hide a missing lock.
fn lock_the_character(party: Party) -> fn(pog.Connection) -> Nil {
  fn(connection) {
    let assert Ok(_) =
      pog.query(
        "select character_id from character where character_id = $1 for no key update",
      )
      |> pog.parameter(pog.int(party.id))
      |> pog.execute(connection)
      as "the character's row was locked"
    Nil
  }
}

/// The answers to both requests, started while the test holds the row of `shared`, the lower of
/// the pair's ids: both wait for it together, and either may go first.
fn at_once(
  store: Store,
  shared: Party,
  one: store.NeighbourRequest,
  other: store.NeighbourRequest,
) -> List(NeighbourAnswer) {
  account_race_support.asked_over(
    scene: racing(store, shared),
    lock: lock_the_character(shared),
    requests: [Neighbours(one), Neighbours(other)],
  )
  |> list.map(neighbour_answer)
}

/// `at_once`, with `second` started when `first` waits: the database serves a row's waiters in
/// the order they came.
fn in_turn(
  store: Store,
  shared: Party,
  first: store.NeighbourRequest,
  second: store.NeighbourRequest,
) -> #(NeighbourAnswer, NeighbourAnswer) {
  let scene = racing(store, shared)
  let open =
    table_lock_support.hold_open(
      pool: store.pool,
      work: lock_the_character(shared),
    )
  let firsts = account_race_support.start(scene:, request: Neighbours(first))
  account_race_support.await_waiting(scene:, count: 1)
  let seconds = account_race_support.start(scene:, request: Neighbours(second))
  account_race_support.await_waiting(scene:, count: 2)
  table_lock_support.release_lock(open)
  #(
    neighbour_answer(account_race_support.answered(firsts)),
    neighbour_answer(account_race_support.answered(seconds)),
  )
}

fn set_level(store: Store, mine: Party, theirs: Party) -> NeighbourAnswer {
  ask(
    store,
    SetNeighbourLevel(
      account_id: mine.account,
      character_id: store.character_id(mine.id),
      session_epoch: mine.epoch,
      neighbour: store.character_id(theirs.id),
      level: neighbour_level.Roommate,
    ),
  )
}

/// Every row of the table: the home, the neighbour and the level.
fn rows(store: Store) -> List(#(Int, Int, Int)) {
  let row = {
    use home <- decode.field(0, decode.int)
    use neighbour <- decode.field(1, decode.int)
    use permission <- decode.field(2, decode.int)
    decode.success(#(home, neighbour, permission))
  }
  let assert Ok(returned) =
    pog.query(
      "select residence_id, character_id, permission from residence_neighbour order by 1, 2",
    )
    |> pog.returning(row)
    |> pog.execute(store.pool)
  returned.rows
}

/// The two rows of the link of the two, both of level 0, in the table's order.
fn linked(one: Party, other: Party) -> List(#(Int, Int, Int)) {
  in_order([#(one.home, other.id, 0), #(other.home, one.id, 0)])
}

fn in_order(rows: List(#(Int, Int, Int))) -> List(#(Int, Int, Int)) {
  list.sort(rows, fn(left, right) { int.compare(left.0, right.0) })
}

/// The neighbours a load of the character gives, as each one's id, name and level.
fn loaded(
  store: Store,
  party: Party,
) -> List(#(Int, String, neighbour_level.NeighbourLevel)) {
  let assert store.CharacterLoaded(neighbours:, ..) =
    account_store_support.load_character(
      store:,
      account: party.account,
      character_id: store.character_id(party.id),
    )
  list.map(neighbours, fn(held) {
    #(
      store.character_id_number(held.card.character_id),
      held.card.name,
      held.level,
    )
  })
}

/// The accept is judged against the accepter's epoch only, keeps a stored link, and counts
/// each home against the limit.
fn assert_accepts() -> Nil {
  let #(store, mine, eve) = pair(pool_size: 2)
  let stale = Party(..mine, epoch: login(store, mine.account, mine.id))
  assert accept(store, mine, eve, limit) == NeighbourNotHeld
    as "a later login holds the accepter"
  assert rows(store) == []
  // The inviter logged out, or in again, since it invited.
  let _later = login(store, eve.account, eve.id)
  let assert NeighbourAccepted(neighbour:, their_level: neighbour_level.Normal) =
    accept(store, stale, eve, limit)
  assert #(
      store.character_id_number(neighbour.card.character_id),
      neighbour.card.name,
      neighbour.level,
    )
    == #(eve.id, "Eve Ef", neighbour_level.Normal)
  assert rows(store) == linked(mine, eve)
  let assert NeighbourAccepted(..) = accept(store, stale, eve, 1)
    as "a second accept of a stored link finds its rows, full homes or not"
  assert rows(store) == linked(mine, eve)
  account_store_support.stop(store)
}

fn assert_limits() -> Nil {
  let #(store, mine, eve) = pair(pool_size: 2)
  let third = party(store, mine.account, "Cy Dee")
  let assert NeighbourAccepted(..) = accept(store, mine, third, limit)
  assert accept(store, mine, eve, 1) == NeighbourListFull(role: Accepter)
  assert accept(store, eve, mine, 1) == NeighbourListFull(role: Inviter)
  assert rows(store) == linked(mine, third) as "neither home took a row"
  let assert NeighbourAccepted(..) = accept(store, mine, eve, 2)
  account_store_support.stop(store)
}

/// Two accepts at once by one character whose home takes one more: one is refused.
fn assert_two_at_the_limit() -> Nil {
  let #(store, mine, eve) = pair(pool_size: 4)
  let third = party(store, eve.account, "Cy Dee")
  let received =
    at_once(store, mine, accepting(mine, eve, 1), accepting(mine, third, 1))
  assert list.count(received, fn(answer) {
      answer == NeighbourListFull(role: Accepter)
    })
    == 1
  assert list.length(rows(store)) == 2 as "one link, two rows"
  account_store_support.stop(store)
}

fn assert_evicts_and_levels() -> Nil {
  let #(store, mine, eve) = pair(pool_size: 4)
  assert set_level(store, mine, eve) == NeighbourMissing
    as "no row holds the level"
  assert evict(store, mine, eve) == NeighbourEvicted
    as "an evict of a link that is gone deletes nothing"
  let assert NeighbourAccepted(..) = accept(store, mine, eve, limit)
  let old = Party(..mine, epoch: login(store, mine.account, mine.id))
  assert set_level(store, mine, eve) == NeighbourNotHeld
  assert evict(store, mine, eve) == NeighbourNotHeld
  assert rows(store) == linked(mine, eve)
  assert set_level(store, old, eve) == NeighbourLevelSet
  assert rows(store)
    == in_order([#(mine.home, eve.id, 1), #(eve.home, mine.id, 0)])
    as "the level is that of the home of the one who set it"
  assert loaded(store, eve) == [#(mine.id, "Ab Cd", neighbour_level.Normal)]
  let mine = Party(..mine, epoch: login(store, mine.account, mine.id))
  assert loaded(store, mine) == [#(eve.id, "Eve Ef", neighbour_level.Roommate)]
  let mine = Party(..mine, epoch: login(store, mine.account, mine.id))
  let eve = Party(..eve, epoch: login(store, eve.account, eve.id))
  // Two evicts of one pair at once take the two locks in one order.
  assert at_once(store, mine, evicting(mine, eve), evicting(eve, mine))
    == [NeighbourEvicted, NeighbourEvicted]
  assert rows(store) == []
  account_store_support.stop(store)
}

/// An accept and an evict of one pair at once: the later one wins, and both rows or none are
/// left, never one.
fn assert_evict_against_accept() -> Nil {
  let #(store, mine, eve) = pair(pool_size: 4)
  let accept = accepting(mine, eve, limit)
  let evict = evicting(eve, mine)
  let assert #(NeighbourAccepted(..), NeighbourEvicted) =
    in_turn(store, mine, accept, evict)
  assert rows(store) == []
  let assert #(NeighbourEvicted, NeighbourAccepted(..)) =
    in_turn(store, mine, evict, accept)
  assert rows(store) == linked(mine, eve)
  account_store_support.stop(store)
}

/// A character that is deleted leaves no row, in its own home or another, and an accept of its
/// invite finds it gone.
fn assert_deleted() -> Nil {
  let #(store, mine, eve) = pair(pool_size: 2)
  let assert NeighbourAccepted(..) = accept(store, mine, eve, limit)
  let assert store.ForSelect(store.Deleted(store.CharacterDeleted)) =
    account_store_support.ask(
      store:,
      request: Select(DeleteCharacter(eve.account, store.character_id(eve.id))),
    )
  assert rows(store) == []
  assert accept(store, mine, eve, limit) == NeighbourGone
  assert rows(store) == []
  account_store_support.stop(store)
}

pub fn neighbour_links_are_stored_in_pairs_test() -> Nil {
  use <- owned_test.run(60_000)
  assert_accepts()
  assert_limits()
  assert_two_at_the_limit()
  assert_evicts_and_levels()
  assert_evict_against_accept()
  assert_deleted()
}
