//// The learned crafting recipes on the real store, against a migrated database of the test's own
//// (`test/support/database_support.gleam`). Expected values come from these places.
//// - `priv/migrations/0055_character_schematic.sql`: one row for each character and recipe, deleted
////   with the character, and the check that a recipe id is above 0.
//// - The store's contract in the doc comments of `LearnSchematic` and `SchematicsAnswer`
////   (`genesis_prime/platform/store/store`): the statement changes rows only while the character's
////   epoch is the request's, and a recipe stored again changes nothing.
//// - The character reads the answer as `learn_answered` does: a refused id is an error line and
////   changes nothing (`character_rule`).

import genesis_prime/platform/store/store.{
  type AccountId, AccountId, CharacterLoaded, ForSchematics, ForWorld,
  LearnSchematic, Learned, LoadCharacter, NotHeld, SchematicRefused, Schematics,
  World,
}
import genesis_prime/platform/store/worker
import gleam/int
import gleam/list
import gleam/result
import platform/store/account_store_support.{type Store}
import pog
import tools/owned_test

const recipe = 374

const id_check = "character_schematic_id_is_positive"

/// What a load of the character gives: the epoch it raised and the recipes the rows hold.
fn loaded(
  store store: Store,
  account account: AccountId,
  character_id character_id: Int,
) -> #(store.SessionEpoch, List(Int)) {
  let assert ForWorld(CharacterLoaded(session_epoch:, schematics:, ..)) =
    account_store_support.ask(
      store:,
      request: World(LoadCharacter(account, store.character_id(character_id), 0)),
    )
    as "the account has the character"
  #(session_epoch, schematics)
}

fn learn(
  store store: Store,
  account account: AccountId,
  character_id character_id: Int,
  epoch epoch: store.SessionEpoch,
  recipe recipe: Int,
) -> store.SchematicsAnswer {
  let assert ForSchematics(answer) =
    account_store_support.ask(
      store:,
      request: Schematics(
        LearnSchematic(
          account_id: account,
          character_id: store.character_id(character_id),
          session_epoch: epoch,
          tradeskill_schematic2_ids: [recipe],
        ),
      ),
    )
    as "a learn is answered with the answer of the recipes"
  answer
}

fn learn_list(
  store store: Store,
  account account: AccountId,
  character_id character_id: Int,
  epoch epoch: store.SessionEpoch,
  recipes recipes: List(Int),
) -> store.SchematicsAnswer {
  let assert ForSchematics(answer) =
    account_store_support.ask(
      store:,
      request: Schematics(LearnSchematic(
        account_id: account,
        character_id: store.character_id(character_id),
        session_epoch: epoch,
        tradeskill_schematic2_ids: recipes,
      )),
    )
    as "a learn is answered with the answer of the recipes"
  answer
}

/// The list is one statement: the ids it stored come back in id order, one held already is not
/// among them, and a later login's epoch stores none of the list.
pub fn a_list_of_recipes_is_saved_in_one_statement_under_the_epoch_test() -> Nil {
  use <- owned_test.run(60_000)
  let store = account_store_support.start_store(pool_size: 2)
  let #(account, mine, _) =
    account_store_support.two_characters(store:, class_id: 4)
  let #(epoch, _) = loaded(store:, account:, character_id: mine)
  let learn = fn(recipes) {
    learn_list(store:, account:, character_id: mine, epoch:, recipes:)
  }
  assert learn([982, 374]) == Learned(added: [374, 982])
    as "all new: each is stored"
  assert learn([374, 12]) == Learned(added: [12])
    as "one held already: only the other is stored"
  assert learn([374, 982]) == Learned(added: [])
    as "all held: the list is stored and nothing is added, so a retry is safe"
  assert learn([]) == Learned(added: []) as "an empty list adds nothing"
  // Another login raises the epoch.
  let #(_, held) = loaded(store:, account:, character_id: mine)
  assert held == [12, 374, 982]
  assert learn([1, 2]) == NotHeld as "the old login stores nothing"
  assert account_store_support.recipes_of(pool: store.pool, character_id: mine)
    == [12, 374, 982]
    as "none of its list is stored"
  account_store_support.stop(store)
}

pub fn learned_schematics_save_is_idempotent_and_keyed_test() -> Nil {
  use <- owned_test.run(60_000)
  let store = account_store_support.start_store(pool_size: 2)
  let #(account, mine, theirs) =
    account_store_support.two_characters(store:, class_id: 4)
  let #(epoch, held) = loaded(store:, account:, character_id: mine)
  assert held == [] as "a character that learned none loads none"
  let #(their_epoch, _) = loaded(store:, account:, character_id: theirs)
  assert learn(store:, account:, character_id: mine, epoch:, recipe:)
    == Learned(added: [recipe])
    as "the first learn stores the recipe"
  assert learn(store:, account:, character_id: mine, epoch:, recipe:)
    == Learned(added: [])
    as "the same recipe again is already stored, so a retry is safe"
  assert account_store_support.recipes_of(pool: store.pool, character_id: mine)
    == [recipe]
    as "one row, keyed by the character and the recipe"
  assert learn(
      store:,
      account:,
      character_id: theirs,
      epoch: their_epoch,
      recipe:,
    )
    == Learned(added: [recipe])
    as "another character learns the same recipe: the key includes the character"
  assert learn(store:, account:, character_id: mine, epoch:, recipe: 12)
    == Learned(added: [12])
  assert loaded(store:, account:, character_id: mine).1 == [12, recipe]
    as "a load gives the character's recipes in id order"
  assert loaded(store:, account:, character_id: theirs).1 == [recipe]
    as "and no one else's"
  list.each([0, -5], fn(id) {
    let #(epoch, _) = loaded(store:, account:, character_id: mine)
    assert learn(store:, account:, character_id: mine, epoch:, recipe: id)
      == SchematicRefused(constraint: id_check)
      as { "the id " <> int.to_string(id) <> " is refused by the check" }
  })
  assert account_store_support.recipes_of(pool: store.pool, character_id: mine)
    == [12, recipe]
    as "a refused id stores nothing"
  assert pog.query("delete from character where character_id = $1")
    |> pog.parameter(pog.int(mine))
    |> pog.execute(store.pool)
    |> result.is_ok
  assert account_store_support.recipes_of(pool: store.pool, character_id: mine)
    == []
    as "a deleted character keeps no recipe"
  assert account_store_support.recipes_of(
      pool: store.pool,
      character_id: theirs,
    )
    == [recipe]
  account_store_support.stop(store)
}

pub fn a_learn_of_a_character_a_later_login_holds_is_not_held_test() -> Nil {
  use <- owned_test.run(60_000)
  let store = account_store_support.start_store(pool_size: 2)
  let #(account, mine, _) =
    account_store_support.two_characters(store:, class_id: 4)
  let #(first_epoch, _) = loaded(store:, account:, character_id: mine)
  let #(_, _) = loaded(store:, account:, character_id: mine)
  assert learn(
      store:,
      account:,
      character_id: mine,
      epoch: first_epoch,
      recipe:,
    )
    == NotHeld
    as "a later login raised the epoch past the request's"
  assert account_store_support.recipes_of(pool: store.pool, character_id: mine)
    == []
  assert learn(
      store:,
      account: AccountId(0),
      character_id: mine,
      epoch: first_epoch,
      recipe:,
    )
    == NotHeld
    as "the account has no such character"
  account_store_support.stop(store)
}

pub fn character_schematic_id_check_is_a_mapped_constraint_test() -> Nil {
  use <- owned_test.run(60_000)
  assert list.contains(worker.mapped_constraints(), id_check)
    as "the worker maps the check by its name, which a test reads from the catalogue"
  let store = account_store_support.start_store(pool_size: 2)
  let #(account, mine, _) =
    account_store_support.two_characters(store:, class_id: 4)
  let #(epoch, _) = loaded(store:, account:, character_id: mine)
  let refused = learn(store:, account:, character_id: mine, epoch:, recipe: 0)
  assert refused == SchematicRefused(constraint: id_check)
    as "the store answers the check's name"
  account_store_support.stop(store)
}
