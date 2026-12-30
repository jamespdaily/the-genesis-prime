//// The learning of a mount by an item's use, and a rented mount from the use of its licence to
//// its end, from the character's rule to the real store against a migrated database of the
//// test's own (`test/support/database_support.gleam`), and what the next login loads.
//// Expected values come from these places.
//// - Item2 4101 casts Spell4 47437, whose one row is the UnlockMount of Spell4 18990.
//// - The contract of `DeleteItem` (`genesis_prime/platform/store/store`): the item and what
////   its use gives are one transaction.
//// - A character holds a mount once, so a second write of it is refused.
//// - Item2 49979 casts Spell4 77503, whose UnlockMount row 202576 rents the mount 77504 for
////   7,200,000 ms.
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
import genesis_prime/platform/store/item_gives.{type ItemGives}
import genesis_prime/platform/store/store.{
  type HeldItem, CharacterLoaded, CollectedSpell, ForItems, ItemsNotSaved,
  ItemsSaved, SaveRefused,
}
import genesis_prime/shared/deadline_timer.{
  CancelDeadlineTimer, StartDeadlineTimer,
}
import genesis_prime/shared/player/after_save
import genesis_prime/shared/player/place_save
import genesis_prime/shared/spell/ability_book
import genesis_prime/unit/spell/shortcut_spell
import gleam/dynamic/decode
import gleam/list
import gleam/option.{None, Some}
import platform/store/account_store_support.{type Stored}
import pog
import shared/item/item_charge_support
import support/account_friends_support
import support/facts_support
import support/fixture_tables
import support/path_unlock_support
import tools/owned_test

const mount_item = 4101

const unlock_spell = 47_437

const mount = 18_990

const licence_item = 49_979

const licence_spell = 77_503

const rented_mount = 77_504

const rented_base = 53_434

const rental_ms = 7_200_000

/// A character with two of the item in its bags.
fn two_of(item2: Int) -> Stored {
  account_store_support.stored_holding(
    worn: [],
    items: list.map([0, 1], fn(bag_index) {
      item_charge_support.bag_item(item2:, bag_index:, count: 1, charges: 1)
    }),
  )
}

fn load(
  stored stored: Stored,
) -> #(store.SessionEpoch, List(HeldItem), List(store.CollectedSpell)) {
  load_at(stored:, now_unix_ms: world_entry_support.saved_at_entry())
}

/// The character loaded as a login at `now_unix_ms` loads it, with the items of its bags.
fn load_at(
  stored stored: Stored,
  now_unix_ms now_unix_ms: Int,
) -> #(store.SessionEpoch, List(HeldItem), List(store.CollectedSpell)) {
  let assert CharacterLoaded(session_epoch:, items:, collected:, ..) =
    account_store_support.load_character_at(
      store: stored.store,
      account: stored.account,
      character_id: stored.character_id,
      now_unix_ms:,
    )
    as "the account's character loads"
  #(
    session_epoch,
    list.filter(items, fn(item) { item.location == 1 }),
    collected,
  )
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
  let rules =
    Rules(
      ..world_entry_support.character_rules(character: played, tables:),
      account_id: stored.account,
    )
  #(state, rules, entered.address)
}

/// What the use of an item that casts `spell4_id` gives, by the shortcut plan of the spell.
fn gives(spell4_id: Int) -> ItemGives {
  let shortcuts = shortcut_spell.shortcuts(tables: fixture_tables.shared())
  let assert shortcut_spell.PlayedOnUser(gives:, ..) =
    shortcut_spell.item_spell_of(shortcuts:, spell4_id:)
    as "the item's spell is played"
  gives
}

/// The unit's spend of the held `item`, whose spell is `spell4_id`.
fn spend(
  state state: State,
  unit unit: unit_address.UnitAddress,
  item item: HeldItem,
  spell4_id spell4_id: Int,
) -> character_message.Message {
  character_message.Spend(
    from: unit,
    ref: state.spend_answered + 1,
    item_guid: item.item_guid,
    facts: facts_support.none(),
    gives: gives(spell4_id),
  )
}

/// The one store write the input asks at `after_ms`, carried out on the store.
fn written(
  stored stored: Stored,
  state state: State,
  rules rules: Rules,
  after_ms after_ms: Int,
  message message: character_message.Message,
) -> #(State, store.Answer, List(Out)) {
  let #(asking, outs) =
    character_rule.step(
      state:,
      rules:,
      now: world_entry_support.after(ms: after_ms),
      message:,
    )
  let assert [request] = path_unlock_support.asked(outs:) as "one store write"
  #(asking, account_store_support.ask(store: stored.store, request:), outs)
}

/// `written`, saved and answered to the character: the state after, and what both steps told.
fn carried(
  stored stored: Stored,
  state state: State,
  rules rules: Rules,
  after_ms after_ms: Int,
  message message: character_message.Message,
) -> #(State, List(Out)) {
  let #(asking, answer, outs) =
    written(stored:, state:, rules:, after_ms:, message:)
  assert answer == ForItems(ItemsSaved)
  let #(after, told) =
    character_rule.step(
      state: asking,
      rules:,
      now: world_entry_support.after(ms: after_ms),
      message: character_message.Answered(Answered(answer)),
    )
  #(after, list.append(outs, told))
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

pub fn a_mount_item_teaches_its_mount_and_is_used_up_test() -> Nil {
  use <- owned_test.run(60_000)
  let stored = two_of(mount_item)
  let #(epoch, items, collected) = load(stored:)
  assert collected == []
  assert gives(unlock_spell)
    == item_gives.ItemGives(..item_gives.nothing, collected: [mount])
  let #(state, rules, unit) = playing(stored:, epoch:, items:)
  let assert [first, ..] = items as "the character holds an item"
  let message = spend(state:, unit:, item: first, spell4_id: unlock_spell)
  let #(after, _) = carried(stored:, state:, rules:, after_ms: 0, message:)
  assert list.length(after.items) == 1 as "the item is used up"
  let #(epoch, items, collected) = load(stored:)
  assert collected
    == [CollectedSpell(spell4_id: mount, position: 0, ends_at_unix_ms: None)]
  let assert [second] = items as "one item is left"

  // The store refuses a second write of the mount, so the item stays with it.
  let #(state, rules, unit) = playing(stored:, epoch:, items:)
  let message = spend(state:, unit:, item: second, spell4_id: unlock_spell)
  let assert #(_, ForItems(SaveRefused(..)), _) =
    written(stored:, state:, rules:, after_ms: 0, message:)
    as "a mount held already is refused"
  let #(_, items, collected) = load(stored:)
  assert list.map(items, fn(item) { item.item_guid }) == [second.item_guid]
  assert collected
    == [CollectedSpell(spell4_id: mount, position: 0, ends_at_unix_ms: None)]
  account_store_support.stop(stored.store)
}

pub fn a_lost_answer_shows_the_mount_at_the_next_login_test() -> Nil {
  use <- owned_test.run(60_000)
  let stored = two_of(mount_item)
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
  let stored = two_of(mount_item)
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
        gives: gives(unlock_spell),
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

pub fn a_rented_mount_ends_at_its_time_test() -> Nil {
  use <- owned_test.run(60_000)
  let stored = two_of(licence_item)
  let entry = world_entry_support.saved_at_entry()
  let #(epoch, items, _) = load_at(stored:, now_unix_ms: entry)
  let assert [first, second] = items as "the character holds two licences"
  let #(state, rules, unit) = playing(stored:, epoch:, items:)
  let message = spend(state:, unit:, item: first, spell4_id: licence_spell)
  let #(renting, told) = carried(stored:, state:, rules:, after_ms: 0, message:)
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
  let message =
    spend(state: ended, unit:, item: second, spell4_id: licence_spell)
  let #(again, _) =
    carried(stored:, state: ended, rules:, after_ms: rental_ms, message:)
  assert list.map(again.collected, fn(held) { held.spell4_id })
    == [rented_mount]
  let #(_, _, collected) = load_at(stored:, now_unix_ms: entry + rental_ms + 1)
  assert collected
    == [
      CollectedSpell(
        spell4_id: rented_mount,
        position: 0,
        ends_at_unix_ms: Some(entry + 2 * rental_ms),
      ),
    ]

  // A stay that ended with no save and went over the end: the load deletes the row.
  saved_at(stored:, unix_ms: entry + 2 * rental_ms)
  let #(_, _, collected) = load_at(stored:, now_unix_ms: entry + 2 * rental_ms)
  assert collected == []
  assert rows_stored(stored:) == 0
  account_store_support.stop(stored.store)
}

/// A rental's time stops while the player is away. The last save is 1 minute after the rental
/// began, so 1 minute is used however long the player stays away and however often it loads.
pub fn a_rentals_time_stops_while_the_player_is_away_test() -> Nil {
  use <- owned_test.run(60_000)
  let minute = 60_000
  let day = 86_400_000
  let stored = two_of(licence_item)
  let entry = world_entry_support.saved_at_entry()
  let #(epoch, items, _) = load_at(stored:, now_unix_ms: entry)
  let assert [first, ..] = items as "the character holds a licence"
  let #(state, rules, unit) = playing(stored:, epoch:, items:)
  let message = spend(state:, unit:, item: first, spell4_id: licence_spell)
  let #(_, told) = carried(stored:, state:, rules:, after_ms: 0, message:)
  assert rental_timers(told) == [StartDeadlineTimer(after_ms: rental_ms)]
  let end_at = fn(now_unix_ms) {
    let #(_, _, collected) = load_at(stored:, now_unix_ms:)
    let assert [CollectedSpell(ends_at_unix_ms: Some(ends_at_unix_ms), ..)] =
      collected
      as "the rental still runs"
    ends_at_unix_ms - now_unix_ms
  }

  let left = rental_ms - minute
  saved_at(stored:, unix_ms: entry + minute)
  assert end_at(entry + day) == left as "a day away uses none of it"
  assert end_at(entry + day + minute) == left
    as "a load after one with no save counts from that load, not from the save"
  saved_at(stored:, unix_ms: entry + day + 2 * minute)
  assert end_at(entry + 3 * day) == left - minute
    as "the minute played before the save is used"
  assert end_at(entry + 2 * day) == left - minute + day
    as "a clock set back moves no end"
  account_store_support.stop(stored.store)
}

/// The character was last saved at this Unix millisecond.
fn saved_at(stored stored: Stored, unix_ms unix_ms: Int) -> Nil {
  let assert Ok(_) =
    pog.query(
      "update character set last_saved_at = 'epoch'::timestamptz + ($2::bigint::text || ' milliseconds')::interval where character_id = $1",
    )
    |> pog.parameter(pog.int(store.character_id_number(stored.character_id)))
    |> pog.parameter(pog.int(unix_ms))
    |> pog.execute(stored.store.pool)
    as "the character's last save is set"
  Nil
}

/// Nothing is asked of the store for a player who is paused or camps: the claim made again
/// starts the timer, and the next entry's load deletes the row.
pub fn a_rentals_end_asks_nothing_for_a_stay_that_is_held_test() -> Nil {
  use <- owned_test.run(60_000)
  let stored = two_of(licence_item)
  let entry = world_entry_support.saved_at_entry()
  let #(epoch, items, _) = load_at(stored:, now_unix_ms: entry)
  let assert [first, ..] = items as "the character holds a licence"
  let #(state, rules, unit) = playing(stored:, epoch:, items:)
  let message = spend(state:, unit:, item: first, spell4_id: licence_spell)
  let #(renting, _) = carried(stored:, state:, rules:, after_ms: 0, message:)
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

/// A delete the store does not make, or gives no answer to, leaves the mount held and tells the
/// client nothing; the timer asks again after a save period.
pub fn a_rentals_end_that_is_not_stored_is_asked_again_test() -> Nil {
  use <- owned_test.run(60_000)
  let stored = two_of(licence_item)
  let entry = world_entry_support.saved_at_entry()
  let #(epoch, items, _) = load_at(stored:, now_unix_ms: entry)
  let assert [first, ..] = items as "the character holds a licence"
  let #(state, rules, unit) = playing(stored:, epoch:, items:)
  let message = spend(state:, unit:, item: first, spell4_id: licence_spell)
  let #(renting, _) = carried(stored:, state:, rules:, after_ms: 0, message:)

  // A later login takes the character, so the store refuses this one's delete.
  let #(_, _, held) = load_at(stored:, now_unix_ms: entry)
  assert list.length(held) == 1 as "the rental still runs at that login"
  let #(asking, refused, _) =
    written(
      stored:,
      state: renting,
      rules:,
      after_ms: rental_ms,
      message: character_message.Timer(timer: character_message.RentalTimer),
    )
  assert refused == ForItems(ItemsNotSaved)
  assert rows_stored(stored:) == 1
  list.each(
    [
      Answered(refused),
      Answered(ForItems(SaveRefused(constraint: "a_constraint"))),
      character_ask.NoAnswerInTime,
    ],
    fn(outcome) {
      let #(after, outs) =
        character_rule.step(
          state: asking,
          rules:,
          now: world_entry_support.after(ms: rental_ms),
          message: character_message.Answered(outcome),
        )
      assert list.map(after.collected, fn(held) { held.spell4_id })
        == [rented_mount]
      assert account_friends_support.frames(outs:) == []
      assert rental_timers(outs)
        == [
          CancelDeadlineTimer,
          StartDeadlineTimer(after_ms: place_save.save_period_ms),
        ]
    },
  )
  account_store_support.stop(stored.store)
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
        spell4_base_id: rented_base,
        tier: 0,
        action_set_index: 4,
        activated: 0,
      ),
      spell_update.encode,
    ),
  )
}
