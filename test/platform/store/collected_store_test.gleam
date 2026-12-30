//// The learning of a mount by an item's use, from the character's rule to the real store
//// against a migrated database of the test's own (`test/support/database_support.gleam`), and
//// what the next login loads. Expected values come from these places.
//// - Item2 4101 casts Spell4 47437, whose one row is the UnlockMount of Spell4 18990.
//// - The contract of `DeleteItem` (`genesis_prime/platform/store/store`): the item and what
////   its use gives are one transaction.
//// - A character holds a mount once, so a second write of it is refused.

import character/world_entry_support
import genesis_prime/character/character.{type State}
import genesis_prime/character/character_ask.{Answered}
import genesis_prime/character/character_rule
import genesis_prime/character/character_settings.{Rules}
import genesis_prime/character/message as character_message
import genesis_prime/platform/store/item_gives.{type ItemGives}
import genesis_prime/platform/store/store.{
  type HeldItem, CharacterLoaded, CollectedSpell, ForItems, ItemsSaved,
  SaveRefused,
}
import genesis_prime/shared/spell/ability_book
import genesis_prime/unit/spell/shortcut_spell
import gleam/list
import gleam/option.{None}
import platform/store/account_store_support.{type Stored}
import pog
import shared/item/item_charge_support
import support/facts_support
import support/fixture_tables
import support/path_unlock_support
import tools/owned_test

const mount_item = 4101

const unlock_spell = 47_437

const mount = 18_990

fn two_items() -> Stored {
  account_store_support.stored_holding(
    worn: [],
    items: list.map([0, 1], fn(bag_index) {
      item_charge_support.bag_item(
        item2: mount_item,
        bag_index:,
        count: 1,
        charges: 1,
      )
    }),
  )
}

fn load(
  stored stored: Stored,
) -> #(store.SessionEpoch, List(HeldItem), List(store.CollectedSpell)) {
  let assert CharacterLoaded(session_epoch:, items:, collected:, ..) =
    account_store_support.load_character(
      store: stored.store,
      account: stored.account,
      character_id: stored.character_id,
    )
    as "the account's character loads"
  #(
    session_epoch,
    list.filter(items, fn(item) { item.location == 1 }),
    collected,
  )
}

/// The character in the world with what the store holds, and its rules.
fn playing(
  stored stored: Stored,
  epoch epoch: store.SessionEpoch,
  items items: List(HeldItem),
) -> #(State, character_settings.Rules, character_message.Message) {
  let tables = fixture_tables.shared()
  let #(_, played, entered) =
    world_entry_support.entry_holding_played(
      tables:,
      character: world_entry_support.character(
        class: 4,
        faction: 167,
        level: 12,
      ),
      items:,
    )
  let state =
    character.State(
      ..played,
      items:,
      character_id: stored.character_id,
      saves: character.Saves(..played.saves, session_epoch: epoch),
    )
  let rules =
    Rules(
      ..world_entry_support.character_rules(character: played, tables:),
      account_id: stored.account,
    )
  let assert [first, ..] = items as "the character holds an item"
  #(
    state,
    rules,
    character_message.Spend(
      from: entered.address,
      ref: 1,
      item_guid: first.item_guid,
      facts: facts_support.none(),
      gives: gives(),
    ),
  )
}

/// What the use of the item gives, by the shortcut plan of its spell.
fn gives() -> ItemGives {
  let shortcuts = shortcut_spell.shortcuts(tables: fixture_tables.shared())
  let assert shortcut_spell.PlayedOnUser(gives:, ..) =
    shortcut_spell.item_spell_of(shortcuts:, spell4_id: unlock_spell)
    as "the mount item's spell is played"
  gives
}

/// The one store write the spend asks, carried out on the store.
fn written(
  stored stored: Stored,
  state state: State,
  rules rules: character_settings.Rules,
  spend spend: character_message.Message,
) -> #(State, store.Answer) {
  let #(asking, outs) =
    character_rule.step(
      state:,
      rules:,
      now: world_entry_support.now(),
      message: spend,
    )
  let assert [request] = path_unlock_support.asked(outs:) as "one store write"
  #(asking, account_store_support.ask(store: stored.store, request:))
}

pub fn a_mount_item_teaches_its_mount_and_is_used_up_test() -> Nil {
  use <- owned_test.run(60_000)
  let stored = two_items()
  let #(epoch, items, collected) = load(stored:)
  assert collected == []
  assert gives()
    == item_gives.ItemGives(..item_gives.nothing, collected: [mount])
  let #(state, rules, spend) = playing(stored:, epoch:, items:)
  let #(asking, answer) = written(stored:, state:, rules:, spend:)
  assert answer == ForItems(ItemsSaved)
  let #(after, _) =
    character_rule.step(
      state: asking,
      rules:,
      now: world_entry_support.now(),
      message: character_message.Answered(Answered(answer)),
    )
  assert list.length(after.items) == 1 as "the item is used up"
  let #(epoch, items, collected) = load(stored:)
  assert collected
    == [CollectedSpell(spell4_id: mount, position: 0, ends_at_unix_ms: None)]
  let assert [second] = items as "one item is left"

  // The store refuses a second write of the mount, so the item stays with it.
  let #(state, rules, spend) = playing(stored:, epoch:, items:)
  let assert #(_, ForItems(SaveRefused(..))) =
    written(stored:, state:, rules:, spend:)
    as "a mount held already is refused"
  let #(_, items, collected) = load(stored:)
  assert list.map(items, fn(item) { item.item_guid }) == [second.item_guid]
  assert collected
    == [CollectedSpell(spell4_id: mount, position: 0, ends_at_unix_ms: None)]
  account_store_support.stop(stored.store)
}

pub fn a_lost_answer_shows_the_mount_at_the_next_login_test() -> Nil {
  use <- owned_test.run(60_000)
  let stored = two_items()
  let #(epoch, items, _) = load(stored:)
  let assert [first, second] = items as "the character holds two items"
  let request =
    store.Items(store.DeleteItem(
      account_id: stored.account,
      character_id: stored.character_id,
      session_epoch: epoch,
      item: first,
      gives: item_gives.ItemGives(..item_gives.nothing, collected: [mount]),
    ))
  // The write commits, and the character never takes its answer.
  let assert ForItems(ItemsSaved) =
    account_store_support.ask(store: stored.store, request:)
    as "the write commits"
  let #(_, items, collected) = load(stored:)
  assert collected
    == [CollectedSpell(spell4_id: mount, position: 0, ends_at_unix_ms: None)]
  assert list.map(items, fn(item) { item.item_guid }) == [second.item_guid]
  account_store_support.stop(stored.store)
}

pub fn a_mount_takes_the_place_the_rule_tells_the_client_test() -> Nil {
  use <- owned_test.run(60_000)
  // The rule works the place out for the client's bag index, and the insert works it out for
  // the row: both take the one after the highest, over a gap too.
  let stored = two_items()
  let assert Ok(_) =
    pog.query(
      "insert into character_collected_spell (character_id, spell4_id, position) values ($1, 66663, 3)",
    )
    |> pog.parameter(pog.int(store.character_id_number(stored.character_id)))
    |> pog.execute(stored.store.pool)
    as "the character holds a mount at place 3"
  let #(epoch, items, held) = load(stored:)
  let assert [first, ..] = items as "the character holds the item"
  let assert ForItems(ItemsSaved) =
    account_store_support.ask(
      store: stored.store,
      request: store.Items(store.DeleteItem(
        account_id: stored.account,
        character_id: stored.character_id,
        session_epoch: epoch,
        item: first,
        gives: gives(),
      )),
    )
    as "the write commits"
  let #(_, _, after) = load(stored:)
  let tables = fixture_tables.shared()
  let assert Ok(told) = ability_book.collected_of(tables:, stored: held)
    as "the held mount has a row"
  let assert Ok([gained]) =
    ability_book.collected_added(
      tables:,
      held: told,
      spell4_ids: [mount],
      ends_at_unix_ms: None,
    )
    as "the rule adds the mount"
  assert after
    == list.append(held, [
      CollectedSpell(
        spell4_id: mount,
        position: gained.position,
        ends_at_unix_ms: None,
      ),
    ])
  assert gained.position == 4
  account_store_support.stop(stored.store)
}
