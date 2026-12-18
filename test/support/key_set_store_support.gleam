//// What the tests of the saved key bindings on the real store share (`key_set_store_test`,
//// `game_wire_key_set_test`): the request that saves or loads a set, the bindings the tests
//// compare, and the rows of `account.account_key_binding` and `"character".character_key_binding`
//// read straight from the database.

import genesis_prime/platform/store/store.{
  type AccountId, type KeyBinding, type KeySetScope, type KeySetsAnswer,
  KeyBinding,
}
import gleam/dynamic/decode
import gleam/int
import gleam/list
import gleam/string
import platform/store/account_store_support.{type Store}
import pog

/// A binding of the action whose twelve values count up from `first`, so two bindings of
/// different `first` differ in every value; the last value is the largest a 32-bit field holds.
pub fn binding(action_id action_id: Int, first first: Int) -> KeyBinding {
  KeyBinding(
    action_id:,
    words: list.append(
      list.index_map(list.repeat(Nil, 11), fn(_, index) { first + index }),
      [
        4_294_967_295,
      ],
    ),
  )
}

/// The store's answer to saving the whole set of the scope.
pub fn save(
  store store: Store,
  account account: AccountId,
  character_id character_id: store.CharacterId,
  epoch epoch: store.SessionEpoch,
  scope scope: KeySetScope,
  bindings bindings: List(KeyBinding),
) -> KeySetsAnswer {
  ask(
    store:,
    request: store.SaveKeySet(
      account_id: account,
      character_id:,
      session_epoch: epoch,
      scope:,
      bindings:,
    ),
  )
}

/// The store's answer to saving the kind of set the character uses.
pub fn save_kind(
  store store: Store,
  account account: AccountId,
  character_id character_id: store.CharacterId,
  epoch epoch: store.SessionEpoch,
  kind kind: Int,
) -> KeySetsAnswer {
  ask(
    store:,
    request: store.SaveKeySetKind(
      account_id: account,
      character_id:,
      session_epoch: epoch,
      kind:,
    ),
  )
}

/// The bindings the store answers for the scope, `Error` for any other answer.
pub fn loaded(
  store store: Store,
  account account: AccountId,
  character_id character_id: store.CharacterId,
  scope scope: KeySetScope,
) -> Result(List(KeyBinding), KeySetsAnswer) {
  case
    ask(
      store:,
      request: store.LoadKeySet(account_id: account, character_id:, scope:),
    )
  {
    store.KeySetLoaded(bindings:) -> Ok(bindings)
    other -> Error(other)
  }
}

fn ask(
  store store: Store,
  request request: store.KeySetsRequest,
) -> KeySetsAnswer {
  let assert store.ForKeySets(answer:) =
    account_store_support.ask(store:, request: store.KeySets(request:))
    as "a key set request is answered with the answer of the key sets"
  answer
}

/// The rows of the table named `table` (with its schema) as `#(owner id, action id, words)`,
/// ordered by owner and action. `owner_column` names the column of the owner's id.
pub fn rows(
  pool pool: pog.Connection,
  table table: String,
  owner_column owner_column: String,
) -> List(#(Int, Int, List(Int))) {
  let assert Ok(returned) =
    pog.query(
      "select "
      <> owner_column
      <> ", action_id, words::text from "
      <> table
      <> " order by 1, 2",
    )
    |> pog.returning({
      use owner <- decode.field(0, decode.int)
      use action_id <- decode.field(1, decode.int)
      use words <- decode.field(2, decode.string)
      decode.success(#(owner, action_id, numbers(text: words)))
    })
    |> pog.execute(pool)
    as "the key binding rows were read"
  returned.rows
}

/// The numbers of an array's text, such as `{1,2,3}`.
fn numbers(text text: String) -> List(Int) {
  text
  |> string.drop_start(1)
  |> string.drop_end(1)
  |> string.split(",")
  |> list.map(fn(part) {
    let assert Ok(number) = int.parse(part) as "an array element is a number"
    number
  })
}
