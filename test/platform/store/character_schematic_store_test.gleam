//// The learned crafting recipes on the real store, against a migrated database of the test's own
//// (`test/support/database_support.gleam`). Expected values come from these places.
//// - `priv/migrations/0054_character_schematic.sql`: one row for each character and recipe, deleted
////   with the character, and the check that a recipe id is above 0.
//// - The store's contract in the doc comments of `LearnSchematic` and `SchematicsAnswer`
////   (`genesis_prime/platform/store/store`): the statement changes rows only while the character's
////   epoch is the request's, and a recipe stored again changes nothing.
//// - The character reads the answer as `learn_answered` does: a refused id is an error line and
////   changes nothing (`character_rule`).

import character/world_entry_support
import genesis_prime/character/character_ask
import genesis_prime/character/character_rule.{Ask, Log}
import genesis_prime/character/message as character_message
import genesis_prime/platform/step/step.{LogError}
import genesis_prime/platform/store/store.{
  type AccountId, AccountId, Added, AlreadyStored, CharacterLoaded,
  ForSchematics, ForWorld, LearnSchematic, LoadCharacter, NotHeld,
  SchematicRefused, Schematics, World,
}
import genesis_prime/platform/store/worker
import gleam/dynamic/decode
import gleam/int
import gleam/list
import gleam/result
import gleam/set
import platform/store/account_store_support.{type Store}
import pog
import support/character_rule_driver_support as driver
import support/character_support
import tools/owned_test

const recipe = 374

const id_check = "character_schematic_id_is_positive"

fn characters(store store: Store) -> #(AccountId, Int, Int) {
  let account =
    account_store_support.insert_account(store:, login_name: "login-1")
  let insert = fn(name) {
    character_support.insert(
      pool: store.pool,
      account:,
      name:,
      class_id: 4,
      path: 2,
    )
  }
  #(account, insert("Zed Qu"), insert("Abe Cd"))
}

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
      request: Schematics(LearnSchematic(
        account_id: account,
        character_id: store.character_id(character_id),
        session_epoch: epoch,
        tradeskill_schematic2_id: recipe,
      )),
    )
    as "a learn is answered with the answer of the recipes"
  answer
}

/// The rows of the table for the character, by recipe.
fn rows(store store: Store, character_id character_id: Int) -> List(Int) {
  let assert Ok(returned) =
    pog.query(
      "select tradeskill_schematic2_id from character_schematic where character_id = $1 order by 1",
    )
    |> pog.parameter(pog.int(character_id))
    |> pog.returning(decode.at([0], decode.int))
    |> pog.execute(store.pool)
    as "the rows were read"
  returned.rows
}

pub fn learned_schematics_save_is_idempotent_and_keyed_test() -> Nil {
  use <- owned_test.run(60_000)
  let store = account_store_support.start_store(pool_size: 2)
  let #(account, mine, theirs) = characters(store:)
  let #(epoch, held) = loaded(store:, account:, character_id: mine)
  assert held == [] as "a character that learned none loads none"
  let #(their_epoch, _) = loaded(store:, account:, character_id: theirs)
  assert learn(store:, account:, character_id: mine, epoch:, recipe:) == Added
    as "the first learn stores the recipe"
  assert learn(store:, account:, character_id: mine, epoch:, recipe:)
    == AlreadyStored
    as "the same recipe again is already stored, so a retry is safe"
  assert rows(store:, character_id: mine) == [recipe]
    as "one row, keyed by the character and the recipe"
  assert learn(
      store:,
      account:,
      character_id: theirs,
      epoch: their_epoch,
      recipe:,
    )
    == Added
    as "another character learns the same recipe: the key includes the character"
  assert learn(store:, account:, character_id: mine, epoch:, recipe: 12)
    == Added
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
  assert rows(store:, character_id: mine) == [12, recipe]
    as "a refused id stores nothing"
  assert pog.query("delete from character where character_id = $1")
    |> pog.parameter(pog.int(mine))
    |> pog.execute(store.pool)
    |> result.is_ok
  assert rows(store:, character_id: mine) == []
    as "a deleted character keeps no recipe"
  assert rows(store:, character_id: theirs) == [recipe]
  account_store_support.stop(store)
}

pub fn a_learn_of_a_character_a_later_login_holds_is_not_held_test() -> Nil {
  use <- owned_test.run(60_000)
  let store = account_store_support.start_store(pool_size: 2)
  let #(account, mine, _) = characters(store:)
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
  assert rows(store:, character_id: mine) == []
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
  let #(account, mine, _) = characters(store:)
  let #(epoch, _) = loaded(store:, account:, character_id: mine)
  let refused = learn(store:, account:, character_id: mine, epoch:, recipe: 0)
  assert refused == SchematicRefused(constraint: id_check)
    as "the store answers the check's name"
  account_store_support.stop(store)
  // The character reads that answer: an error line, nothing learned, no frame.
  let #(player, rules) = driver.a_medic_at(level: 3)
  let state = player.character
  let #(asking, outs) =
    character_rule.step(
      state:,
      rules:,
      now: world_entry_support.now(),
      message: character_message.Learn(
        from: state.unit,
        tradeskill_schematic2_id: recipe,
      ),
    )
  let assert [Ask(kind:, ..)] = outs
    as "a learn of a recipe with a row asks the store"
  let assert character_ask.Learning(..) = kind
  let #(after, outs) =
    character_rule.step(
      state: asking,
      rules:,
      now: world_entry_support.now(),
      message: character_message.Answered(
        character_ask.Answered(ForSchematics(refused)),
      ),
    )
  assert after.schematics == set.new() as "nothing was learned"
  assert driver.written_ids(outs) == [] as "no frame was sent"
  let assert [Log(level: LogError, text:)] = outs
    as "one error line, and play goes on"
  assert text
    == "the database refused the recipe 374 by the constraint "
    <> id_check
    <> "; nothing was learned"
}
