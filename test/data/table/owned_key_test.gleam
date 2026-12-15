//// A test body that ends with persistent terms stored under the keys it made
//// fails (`owned_test.run`), so no test takes room in the literal area for the
//// rest of the run.

import genesis_prime/data/table/loader/store
import gleam/erlang/process.{type Pid}
import root/ask_support
import support/event_wait
import support/owned_key
import tools/open_wait
import tools/owned_test

/// Starts a process that makes a key, writes one content term under it and
/// stays alive; gives the process and the key.
fn owner_with_a_term() -> #(Pid, store.Key) {
  let reply = process.new_subject()
  let owner =
    process.spawn_unlinked(fn() {
      let key = owned_key.new_key()
      store.put_content(key:, table: "Planted", id: 1, value: "a value")
      process.send(reply, key)
      process.sleep_forever()
    })
  let key = open_wait.received(from: reply, what: "the key the owner made")
  #(owner, key)
}

pub fn a_term_stored_under_a_key_a_process_made_is_counted_as_left_behind_test() -> Nil {
  use <- owned_test.run(10_000)
  let #(owner, key) = owner_with_a_term()
  assert owned_key.left_behind(owner) == 1
    as "one content term was written under the owner's key"
  owned_key.erase_left(owner)
  assert owned_key.terms_under(key) == 0
    as "erasing what the owner left removes its term"
  assert owned_key.left_behind(owner) == 0
    as "nothing is left once it is erased"
  process.kill(owner)
}

pub fn a_term_under_a_key_no_process_made_through_owned_key_is_not_counted_test() -> Nil {
  use <- owned_test.run(10_000)
  let key = store.new_key()
  store.put_content(key:, table: "Planted", id: 1, value: "a value")
  assert owned_key.left_behind(process.self()) == 0
    as "the key was not made through owned_key, so no body is asked about it"
  assert owned_key.terms_under(key) == 1
  owned_key.erase(key)
  assert owned_key.terms_under(key) == 0
}

/// Runs a body of `owned_test.run` in a process of its own and gives how it
/// ended: whether that process crashed.
fn crashes(body: fn() -> Nil) -> Bool {
  let monitor =
    process.spawn_unlinked(fn() { owned_test.run(10_000, body) })
    |> process.monitor
  case ask_support.ended(watched: monitor, what: "the test process to end") {
    process.Normal -> False
    process.Killed | process.Abnormal(_) -> True
  }
}

pub fn a_body_that_ends_with_terms_under_its_keys_fails_and_its_terms_are_erased_test() -> Nil {
  use <- owned_test.run(10_000)
  let reply = process.new_subject()
  let failed =
    crashes(fn() {
      let key = owned_key.new_key()
      store.put_content(key:, table: "Planted", id: 1, value: "a value")
      process.send(reply, key)
    })
  assert failed as "the body left a term behind"
  let key = open_wait.received(from: reply, what: "the key the body made")
  assert owned_key.terms_under(key) == 0
    as "the failed test's term was erased so the tests after it do not carry it"
}

pub fn a_body_that_ends_with_terms_under_a_fixture_key_passes_and_its_terms_are_erased_test() -> Nil {
  use <- owned_test.run(10_000)
  let reply = process.new_subject()
  let failed =
    crashes(fn() {
      let key = owned_key.new_fixture_key()
      store.put_content(key:, table: "Planted", id: 1, value: "a value")
      process.send(reply, key)
    })
  assert !failed as "a fixture key is erased by the test run, not by the body"
  let key = open_wait.received(from: reply, what: "the key the body made")
  assert owned_key.terms_under(key) == 0
    as "the terms of a fixture key are erased when the body ends"
}

pub fn a_body_that_erases_the_terms_under_its_keys_passes_test() -> Nil {
  use <- owned_test.run(10_000)
  let failed =
    crashes(fn() {
      let key = owned_key.new_key()
      store.put_content(key:, table: "Planted", id: 1, value: "a value")
      owned_key.erase(key)
    })
  assert !failed as "the body erased what it wrote"
}

pub fn a_body_that_crashes_after_putting_terms_under_a_key_has_them_erased_test() -> Nil {
  use <- owned_test.run(10_000)
  let reply = process.new_subject()
  let failed =
    crashes(fn() {
      let key = owned_key.new_fixture_key()
      store.put_content(key:, table: "Planted", id: 1, value: "a value")
      process.send(reply, key)
      panic as "the planted crash of the body"
    })
  assert failed as "a body that panics fails its test"
  let key = open_wait.received(from: reply, what: "the key the body made")
  assert owned_key.terms_under(key) == 0
    as "the body died before its terms were counted, and they were erased all the same"
}

pub fn a_timed_out_body_does_not_leave_its_terms_for_the_next_test_test() -> Nil {
  use <- owned_test.run(60_000)
  // The runner ends a test that passed its limit by killing the process the test
  // function runs in. The body runs in a process of its own (`owned_test.run`), which
  // that kill does not reach: it must end with the test, and its terms be erased.
  let reply = process.new_subject()
  let test_process =
    process.spawn_unlinked(fn() {
      owned_test.run(60_000, fn() {
        let key = owned_key.new_key()
        store.put_content(key:, table: "Planted", id: 1, value: "a value")
        process.send(reply, #(process.self(), key))
        process.sleep_forever()
      })
    })
  let #(body, key) =
    open_wait.received(from: reply, what: "the body's process and its key")
  process.kill(test_process)
  event_wait.until("the body's process has ended", fn() {
    !process.is_alive(body)
  })
  event_wait.until("the body's terms are erased", fn() {
    owned_key.terms_under(key) == 0
  })
  owned_key.erase(key)
}
