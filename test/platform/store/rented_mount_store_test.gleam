//// A rented mount from the use of its licence to its end, the character's rule against the real
//// store on a migrated database of the test's own. Expected values come from these places.
//// - Item2 49979 casts Spell4 77503, whose UnlockMount row 202576 rents the mount 77504 for
////   7,200,000 ms. Item2 49854 and Spell4 77357 are the second such row.
//// - Spell4 77504 is of Spell4Base 53434.
//// - 0x17b with the flag 0 makes an ability inactive, and the action set index 4 means every
////   set (`opcode.0x17b`), so the client's own check takes the licence again (`0x1403b1f40`).

import character/world_entry_support
import genesis_prime/character/character.{type State}
import genesis_prime/character/character_ask.{Answered}
import genesis_prime/character/character_out.{type Out, MovesDeadline, OfRentals}
import genesis_prime/character/character_rule
import genesis_prime/character/character_settings.{type Rules, Rules}
import genesis_prime/character/message as character_message
import genesis_prime/data/message/bit_stream
import genesis_prime/data/message/spell_update.{SpellUpdate}
import genesis_prime/platform/address/unit_address
import genesis_prime/platform/socket/frame.{type Frame, Frame}
import genesis_prime/platform/store/store.{
  type HeldItem, CharacterLoaded, CollectedSpell, ForItems, ForWorld, ItemsSaved,
  LoadCharacter, World,
}
import genesis_prime/shared/deadline_timer.{StartDeadlineTimer}
import genesis_prime/shared/player/after_save
import genesis_prime/unit/spell/shortcut_spell
import gleam/dynamic/decode
import gleam/list
import gleam/option.{Some}
import platform/store/account_store_support.{type Stored}
import pog
import shared/item/item_charge_support
import support/account_friends_support
import support/facts_support
import support/fixture_tables
import support/path_unlock_support
import tools/owned_test

const licence_item = 49_979

const licence_spell = 77_503

const mount = 77_504

const mount_base = 53_434

const rental_ms = 7_200_000

fn two_licences() -> Stored {
  account_store_support.stored_holding(
    worn: [],
    items: list.map([0, 1], fn(bag_index) {
      item_charge_support.bag_item(
        item2: licence_item,
        bag_index:,
        count: 1,
        charges: 1,
      )
    }),
  )
}

fn load_at(
  stored stored: Stored,
  now_unix_ms now_unix_ms: Int,
) -> #(store.SessionEpoch, List(HeldItem), List(store.CollectedSpell)) {
  let assert ForWorld(CharacterLoaded(session_epoch:, items:, collected:, ..)) =
    account_store_support.ask(
      store: stored.store,
      request: World(LoadCharacter(
        stored.account,
        stored.character_id,
        now_unix_ms,
      )),
    )
    as "the account's character loads"
  #(
    session_epoch,
    list.filter(items, fn(item) { item.location == 1 }),
    collected,
  )
}

fn rows_stored(stored stored: Stored) -> Int {
  let assert Ok(pog.Returned(rows: [count], ..)) =
    pog.query(
      "select count(*)::int from character_collected_spell where character_id = $1",
    )
    |> pog.parameter(pog.int(store.character_id_number(stored.character_id)))
    |> pog.returning(decode.at([0], decode.int))
    |> pog.execute(stored.store.pool)
    as "the rows are counted"
  count
}

/// The character in the world with what the store holds, its rules and its unit's address.
fn playing(
  stored stored: Stored,
  epoch epoch: store.SessionEpoch,
  items items: List(HeldItem),
) -> #(State, Rules, unit_address.UnitAddress) {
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
  #(
    state,
    Rules(
      ..world_entry_support.character_rules(character: played, tables:),
      account_id: stored.account,
    ),
    entered.address,
  )
}

/// The input, and the one store write it asks carried out and answered: the state after, and
/// what both steps told.
fn carried(
  stored stored: Stored,
  state state: State,
  rules rules: Rules,
  after_ms after_ms: Int,
  message message: character_message.Message,
) -> #(State, List(Out)) {
  let now = world_entry_support.after(ms: after_ms)
  let #(asking, outs) = character_rule.step(state:, rules:, now:, message:)
  let assert [request] = path_unlock_support.asked(outs:) as "one store write"
  let answer = account_store_support.ask(store: stored.store, request:)
  assert answer == ForItems(ItemsSaved)
  let #(after, told) =
    character_rule.step(
      state: asking,
      rules:,
      now:,
      message: character_message.Answered(Answered(answer)),
    )
  #(after, list.append(outs, told))
}

/// The use of the held licence `item`, as the unit spends it: what the use gives is read from the
/// shortcut plan of the licence's spell.
fn rented(
  stored stored: Stored,
  state state: State,
  rules rules: Rules,
  unit unit: unit_address.UnitAddress,
  item item: HeldItem,
  after_ms after_ms: Int,
) -> #(State, List(Out)) {
  let shortcuts = shortcut_spell.shortcuts(tables: fixture_tables.shared())
  let assert shortcut_spell.PlayedOnUser(gives:, ..) =
    shortcut_spell.item_spell_of(shortcuts:, spell4_id: licence_spell)
    as "the licence's spell is played"
  carried(
    stored:,
    state:,
    rules:,
    after_ms:,
    message: character_message.Spend(
      from: unit,
      ref: state.spend_answered + 1,
      item_guid: item.item_guid,
      facts: facts_support.none(),
      gives:,
    ),
  )
}

fn rental_timers(outs outs: List(Out)) -> List(deadline_timer.DeadlineTimer) {
  list.filter_map(outs, fn(out) {
    case out {
      MovesDeadline(timer: OfRentals, move:) -> Ok(move)
      _ -> Error(Nil)
    }
  })
}

fn made_inactive() -> Frame {
  Frame(
    message_id: spell_update.message_id,
    body: bit_stream.must(
      SpellUpdate(
        spell4_base_id: mount_base,
        tier: 0,
        action_set_index: 4,
        activated: 0,
      ),
      spell_update.encode,
    ),
  )
}

pub fn a_rented_mount_ends_at_its_time_test() -> Nil {
  use <- owned_test.run(60_000)
  let stored = two_licences()
  let entry = world_entry_support.saved_at_entry()
  let #(epoch, items, _) = load_at(stored:, now_unix_ms: entry)
  let assert [first, second] = items as "the character holds two licences"
  let #(state, rules, unit) = playing(stored:, epoch:, items:)
  let #(renting, told) =
    rented(stored:, state:, rules:, unit:, item: first, after_ms: 0)
  assert rental_timers(told) == [StartDeadlineTimer(after_ms: rental_ms)]
    as "the timer is set for the rental's end"
  assert rows_stored(stored:) == 1

  // The time is over: the row goes, and the client is told the mount is no longer active.
  let #(ended, told) =
    carried(
      stored:,
      state: renting,
      rules:,
      after_ms: rental_ms,
      message: character_message.Timer(timer: character_message.RentalTimer),
    )
  assert ended.collected == []
  assert rows_stored(stored:) == 0
  assert list.contains(
    account_friends_support.frames(outs: told),
    made_inactive(),
  )

  // The same mount is rented again, for two hours from now.
  let #(again, _) =
    rented(
      stored:,
      state: ended,
      rules:,
      unit:,
      item: second,
      after_ms: rental_ms,
    )
  assert list.map(again.collected, fn(held) { held.spell4_id }) == [mount]
  let #(_, _, collected) = load_at(stored:, now_unix_ms: entry + rental_ms + 1)
  assert collected
    == [
      CollectedSpell(
        spell4_id: mount,
        position: 0,
        ends_at_unix_ms: Some(entry + 2 * rental_ms),
      ),
    ]

  // A load at its end, after it ran out while the player was away, gives no mount.
  let #(_, _, collected) = load_at(stored:, now_unix_ms: entry + 2 * rental_ms)
  assert collected == []
  assert rows_stored(stored:) == 0
  account_store_support.stop(stored.store)
}

/// Nothing is asked of the store for a player who is paused or camps: the claim made again
/// starts the timer, and the next entry's load deletes the row.
pub fn a_rentals_end_asks_nothing_for_a_stay_that_is_held_test() -> Nil {
  use <- owned_test.run(60_000)
  let stored = two_licences()
  let entry = world_entry_support.saved_at_entry()
  let #(epoch, items, _) = load_at(stored:, now_unix_ms: entry)
  let assert [first, ..] = items as "the character holds a licence"
  let #(state, rules, unit) = playing(stored:, epoch:, items:)
  let #(renting, _) =
    rented(stored:, state:, rules:, unit:, item: first, after_ms: 0)
  let step = fn(state, message) {
    character_rule.step(
      state:,
      rules:,
      now: world_entry_support.after(ms: rental_ms),
      message:,
    )
  }
  let fired = character_message.Timer(timer: character_message.RentalTimer)
  list.each(
    [character_message.Pause, character_message.Save(then: after_save.Camped)],
    fn(held_by) {
      let #(held, _) = step(renting, held_by)
      let #(_, outs) = step(held, fired)
      assert path_unlock_support.asked(outs:) == []
    },
  )
  let #(_, outs) = step(renting, fired)
  assert list.length(path_unlock_support.asked(outs:)) == 1
    as "a player who plays is asked"
  account_store_support.stop(stored.store)
}
