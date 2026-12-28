//// The three readers of a store answer of one kind: the login's, character select's and the
//// world entry's.

import genesis_prime/platform/store/store
import gleam/list
import tools/owned_test

pub fn each_store_answer_is_read_only_by_its_own_reader_test() -> Nil {
  use <- owned_test.run(5000)
  let login = store.NoSuchAccount
  let select = store.Deleted(store.CharacterDeleted)
  let world = store.NotTheAccounts
  // Each row: an answer, and what the login's, the select's and the world's reader make of it.
  [
    #(
      "the account's lookup",
      store.ForLogin(login),
      Ok(login),
      Error(Nil),
      Error(Nil),
    ),
    #(
      "character select's answer",
      store.ForSelect(select),
      Error(Nil),
      Ok(select),
      Error(Nil),
    ),
    #(
      "the world entry's answer",
      store.ForWorld(world),
      Error(Nil),
      Error(Nil),
      Ok(world),
    ),
    #(
      "an answer of another kind",
      store.ForMove(store.PlaceSaved),
      Error(Nil),
      Error(Nil),
      Error(Nil),
    ),
  ]
  |> list.each(fn(row) {
    let #(why, answer, for_login, for_select, for_world) = row
    assert store.login_answer(answer:) == for_login as why
    assert store.select_answer(answer:) == for_select as why
    assert store.world_answer(answer:) == for_world as why
  })
}
