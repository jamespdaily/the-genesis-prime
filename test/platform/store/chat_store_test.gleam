//// The requests of the custom chat channels on the real store, against a migrated database of the
//// test's own (`test/support/database_support.gleam`). The tables, their checks and their cascades
//// are tested in `character_chat_store_test`; these tests cover the requests. Expected values come
//// from these places.
//// - `priv/migrations/0092_chat_channel.sql`: a channel is found by its name whatever the case and
////   keeps the first spelling; at most one member owns it; a member row that goes passes the
////   ownership on (a moderator first, else the member who joined first, the lowest character id on
////   a tie) and a channel left with no member is deleted.
//// - The client's ChatChannelAction numbers and ChatChannelResult numbers, as `client-facts.toml`
////   records them ("lua.ChatSystemLib.ChatChannelAction": 1 PassOwner, 2 AddModerator, 3
////   RemoveModerator, 4 Muted, 5 Unmuted, 6 Kicked, 8 AddPassword, 9 RemovePassword), and the
////   results a refusal stands for (1 does not exist, 2 wrong password, 3 no permission, 12
////   already a member, 14 not a member, 20 invalid target, 23 too many channels).
//// - bezgelor's chat core (`social/chat/core.ex`), a lead the client does not confirm: the owner
////   or a moderator kicks and mutes, the owner alone passes ownership, makes a moderator and
////   sets a password, and a join checks the limit, then the channel, then membership, then the
////   password.
//// - The client's tables, as `client-facts.toml` records them: the flag word of a member is owner
////   1, moderator 2, muted 4, and the client sends no ban.
//// - A decision of this project, marked a guess where the client states none: 20 channels for each
////   player, the channel deleted when its last member leaves, the 1 to 32 limits of a name and
////   a password.
//// A write names no epoch, so the rows are read straight from the tables.

import genesis_prime/platform/store/store.{
  type ChatMember, AlreadyChatMember, CharacterDeleted, ChatChannelDoesNotExist,
  ChatConstraintRefused, ChatDone, ChatJoined, ChatLeft, ChatMember, ChatMembers,
  ChatMemberships, ChatNoPermission, ChatRefused, DeleteCharacter, Deleted,
  ForSelect, InvalidChatTarget, NotChatMember, Select, TooManyChatChannels,
  Unavailable, WrongChatPassword,
}
import gleam/erlang/process
import gleam/int
import gleam/list
import gleam/option.{None, Some}
import gleam/string
import load/load_wait_lock
import platform/store/account_store_support.{type Store}
import platform/store/relay
import pog
import support/character_support
import support/chat_store_support.{type Cast, Answered, Cast, WorkerEnded}
import support/database_support
import support/event_wait
import support/mail_store_support
import support/number_support
import support/table_lock_support
import tools/owned_test

const no_channel = 9_999_999

/// The channel name of the nth room a character fills its places with.
fn room(number: Int) -> String {
  "Room " <> int.to_string(number)
}

/// Makes the character the owner of `count` channels, Room 1 to Room `count`, and gives their
/// ids.
fn fill(
  cast cast: Cast,
  character character: Int,
  count count: Int,
) -> List(Int) {
  list.map(number_support.counting(from: 1, count:), fn(number) {
    chat_store_support.joined(store: cast.store, character:, name: room(number)).channel_id
  })
}

fn count_of(cast cast: Cast, character character: Int) -> Int {
  chat_store_support.rows(store: cast.store)
  |> list.filter(fn(row) { row.character_id == character })
  |> list.length
}

/// The channel with the owner `owner`, the moderator `moderator` and the plain member `plain`
/// (three characters of the cast, by position), and its id.
fn crew(cast cast: Cast) -> Int {
  let store = cast.store
  let owner = chat_store_support.nth(cast:, index: 0)
  let moderator = chat_store_support.nth(cast:, index: 1)
  let plain = chat_store_support.nth(cast:, index: 2)
  let channel =
    chat_store_support.channel_of(store:, name: "Crew", members: [
      owner,
      moderator,
      plain,
    ])
  assert chat_store_support.set_moderator(
      store:,
      asker: owner,
      channel:,
      target: moderator,
      moderator: True,
    )
    == ChatDone
    as "the owner makes the second member a moderator"
  channel
}

// B. Membership kept and loaded

pub fn membership_is_kept_across_a_store_restart_and_a_relog_test() -> Nil {
  use <- owned_test.run(60_000)
  let first = chat_store_support.cast(pool_size: 1, characters: 2)
  let Cast(store:, ..) = first
  let mine = chat_store_support.nth(cast: first, index: 0)
  let theirs = chat_store_support.nth(cast: first, index: 1)
  let channel =
    chat_store_support.channel_of(store:, name: "Guild", members: [mine, theirs])
  assert chat_store_support.set_moderator(
      store:,
      asker: mine,
      channel:,
      target: theirs,
      moderator: True,
    )
    == ChatDone
    as "the owner makes the member a moderator"
  assert chat_store_support.set_mute(
      store:,
      asker: mine,
      channel:,
      target: theirs,
      muted: True,
    )
    == ChatDone
    as "and mutes them"
  let before = chat_store_support.load(store:, characters: [mine, theirs])
  let after_restart = chat_store_support.restart(cast: first, pool_size: 1)
  assert chat_store_support.load(store: after_restart.store, characters: [
      mine,
      theirs,
    ])
    == before
    as "a new store on the same database loads the same places"
  assert before
    == ChatMemberships([
      chat_store_support.membership(
        character: mine,
        channel:,
        name: "Guild",
        owner: True,
        number: 1,
      ),
      store.ChatMembership(
        ..chat_store_support.membership(
          character: theirs,
          channel:,
          name: "Guild",
          owner: False,
          number: 1,
        ),
        is_moderator: True,
        is_muted: True,
      ),
    ])
    as "each with the flags the owner gave"
  account_store_support.stop(after_restart.store)
}

pub fn the_batch_load_returns_only_the_asked_characters_rows_test() -> Nil {
  use <- owned_test.run(60_000)
  let cast = chat_store_support.cast(pool_size: 1, characters: 3)
  let store = cast.store
  let first = chat_store_support.nth(cast:, index: 0)
  let second = chat_store_support.nth(cast:, index: 1)
  let third = chat_store_support.nth(cast:, index: 2)
  let alpha = chat_store_support.joined(store:, character: first, name: "aLPHA")
  let beta = chat_store_support.joined(store:, character: second, name: "Beta")
  let _gamma =
    chat_store_support.joined(store:, character: third, name: "Gamma")
  assert chat_store_support.load(store:, characters: [first, second])
    == ChatMemberships([
      chat_store_support.membership(
        character: first,
        channel: alpha.channel_id,
        name: "aLPHA",
        owner: True,
        number: 1,
      ),
      chat_store_support.membership(
        character: second,
        channel: beta.channel_id,
        name: "Beta",
        owner: True,
        number: 1,
      ),
    ])
    as "the two asked characters' places, each with the channel's name as first typed and the flags, and not the third's"
  account_store_support.stop(store)
}

pub fn the_batch_load_orders_rows_by_joined_at_then_channel_test() -> Nil {
  use <- owned_test.run(60_000)
  let cast = chat_store_support.cast(pool_size: 1, characters: 1)
  let store = cast.store
  let mine = chat_store_support.nth(cast:, index: 0)
  let zulu = chat_store_support.joined(store:, character: mine, name: "Zulu")
  let alpha = chat_store_support.joined(store:, character: mine, name: "Alpha")
  let mike = chat_store_support.joined(store:, character: mine, name: "Mike")
  let channels = fn() {
    let assert ChatMemberships(places) =
      chat_store_support.load(store:, characters: [mine])
      as "a load answers the places"
    list.map(places, fn(place) { place.channel_id })
  }
  assert channels() == [zulu.channel_id, alpha.channel_id, mike.channel_id]
    as "by the moment of the join"
  // Alpha and Mike joined at one moment, before Zulu: they tie, and the channel's id orders them.
  chat_store_support.set_joined_at(
    store:,
    channel: alpha.channel_id,
    character: mine,
    at: "2020-01-01 00:00:00+00",
  )
  chat_store_support.set_joined_at(
    store:,
    channel: mike.channel_id,
    character: mine,
    at: "2020-01-01 00:00:00+00",
  )
  assert channels() == [alpha.channel_id, mike.channel_id, zulu.channel_id]
    as "a tie of the moment is ordered by the channel's id"
  account_store_support.stop(store)
}

pub fn the_batch_load_of_no_characters_returns_nothing_test() -> Nil {
  use <- owned_test.run(60_000)
  let cast = chat_store_support.cast(pool_size: 1, characters: 1)
  let store = cast.store
  let _made =
    chat_store_support.joined(
      store:,
      character: chat_store_support.nth(cast:, index: 0),
      name: "Guild",
    )
  assert chat_store_support.load(store:, characters: []) == ChatMemberships([])
    as "no character asked, no place answered, whatever the tables hold"
  account_store_support.stop(store)
}

pub fn a_character_with_no_channels_loads_no_rows_test() -> Nil {
  use <- owned_test.run(60_000)
  let cast = chat_store_support.cast(pool_size: 1, characters: 2)
  let store = cast.store
  let loner = chat_store_support.nth(cast:, index: 0)
  let member = chat_store_support.nth(cast:, index: 1)
  let made = chat_store_support.joined(store:, character: member, name: "Guild")
  assert chat_store_support.load(store:, characters: [loner])
    == ChatMemberships([])
    as "a character in no channel has no place"
  assert chat_store_support.load(store:, characters: [loner, member])
    == ChatMemberships([
      chat_store_support.membership(
        character: member,
        channel: made.channel_id,
        name: "Guild",
        owner: True,
        number: 1,
      ),
    ])
    as "asked with a member, only the member's place is answered"
  account_store_support.stop(store)
}

pub fn the_batch_load_does_not_carry_the_password_test() -> Nil {
  use <- owned_test.run(60_000)
  let cast = chat_store_support.cast(pool_size: 1, characters: 1)
  let store = cast.store
  let mine = chat_store_support.nth(cast:, index: 0)
  let assert ChatJoined(_) =
    chat_store_support.join(
      store:,
      character: mine,
      name: "Locked",
      password: Some("hunter2"),
    )
    as "the channel is made with a password"
  let assert ChatMemberships([place]) =
    chat_store_support.load(store:, characters: [mine])
    as "the place is loaded"
  assert place
    == chat_store_support.membership(
      character: mine,
      channel: place.channel_id,
      name: "Locked",
      owner: True,
      number: 1,
    )
    as "the place holds the name and the flags and no password, which its type has no field for"
  account_store_support.stop(store)
}

// C. Join or create

pub fn a_join_to_a_new_name_creates_the_channel_with_the_joiner_as_owner_test() -> Nil {
  use <- owned_test.run(60_000)
  let cast = chat_store_support.cast(pool_size: 1, characters: 1)
  let store = cast.store
  let mine = chat_store_support.nth(cast:, index: 0)
  let assert ChatJoined(membership) =
    chat_store_support.join(
      store:,
      character: mine,
      name: "Guild",
      password: None,
    )
    as "the join is taken"
  assert membership
    == chat_store_support.membership(
      character: mine,
      channel: membership.channel_id,
      name: "Guild",
      owner: True,
      number: 1,
    )
    as "the joiner is the owner of the channel named as typed"
  assert chat_store_support.channels(store:)
    == [
      chat_store_support.Channel(
        channel_id: membership.channel_id,
        name: "Guild",
        password: None,
      ),
    ]
    as "one channel row"
  assert chat_store_support.rows(store:)
    == [
      chat_store_support.Row(
        channel_id: membership.channel_id,
        character_id: mine,
        is_owner: True,
        is_moderator: False,
        is_muted: False,
      ),
    ]
    as "one member row, the owner's"
  account_store_support.stop(store)
}

pub fn a_join_to_an_existing_name_adds_a_plain_member_test() -> Nil {
  use <- owned_test.run(60_000)
  let cast = chat_store_support.cast(pool_size: 1, characters: 2)
  let store = cast.store
  let mine = chat_store_support.nth(cast:, index: 0)
  let theirs = chat_store_support.nth(cast:, index: 1)
  let made = chat_store_support.joined(store:, character: mine, name: "Guild")
  let assert ChatJoined(membership) =
    chat_store_support.join(
      store:,
      character: theirs,
      name: "Guild",
      password: None,
    )
    as "the second join is taken"
  assert membership
    == chat_store_support.membership(
      character: theirs,
      channel: made.channel_id,
      name: "Guild",
      owner: False,
      number: 1,
    )
    as "the channel is the same and the member is plain"
  assert list.length(chat_store_support.channels(store:)) == 1
    as "no second channel"
  assert chat_store_support.owners_of(store:, channel: made.channel_id)
    == [mine]
    as "the owner is still the first member"
  assert list.length(chat_store_support.rows_of(
      store:,
      channel: made.channel_id,
    ))
    == 2
    as "two members"
  account_store_support.stop(store)
}

pub fn a_join_reaches_the_channel_whatever_the_case_of_the_name_and_answers_the_stored_spelling_test() -> Nil {
  use <- owned_test.run(60_000)
  let cast = chat_store_support.cast(pool_size: 1, characters: 3)
  let store = cast.store
  let owner = chat_store_support.nth(cast:, index: 0)
  let accented = chat_store_support.nth(cast:, index: 1)
  let other = chat_store_support.nth(cast:, index: 2)
  let made = chat_store_support.joined(store:, character: owner, name: "Guild")
  assert chat_store_support.joined(store:, character: accented, name: "gUILD")
    == chat_store_support.membership(
      character: accented,
      channel: made.channel_id,
      name: "Guild",
      owner: False,
      number: 1,
    )
    as "a join in another case reaches the channel and answers its stored spelling"
  let arzte = chat_store_support.joined(store:, character: owner, name: "Ärzte")
  assert chat_store_support.joined(store:, character: other, name: "äRZTE")
    == chat_store_support.membership(
      character: other,
      channel: arzte.channel_id,
      name: "Ärzte",
      owner: False,
      number: 1,
    )
    as "a letter beyond A to Z folds as the unique index folds it"
  assert list.length(chat_store_support.channels(store:)) == 2
    as "two channels in all"
  account_store_support.stop(store)
}

pub fn an_open_channel_accepts_any_password_test() -> Nil {
  use <- owned_test.run(60_000)
  let cast = chat_store_support.cast(pool_size: 1, characters: 4)
  let store = cast.store
  let owner = chat_store_support.nth(cast:, index: 0)
  let first = chat_store_support.nth(cast:, index: 1)
  let second = chat_store_support.nth(cast:, index: 2)
  let third = chat_store_support.nth(cast:, index: 3)
  // An empty password is none: the channel is made open and the table holds null.
  let assert ChatJoined(open) =
    chat_store_support.join(
      store:,
      character: owner,
      name: "Open",
      password: Some(""),
    )
    as "a channel is made with an empty password"
  assert chat_store_support.channels(store:)
    == [
      chat_store_support.Channel(
        channel_id: open.channel_id,
        name: "Open",
        password: None,
      ),
    ]
    as "the stored password is null"
  let assert ChatJoined(_) =
    chat_store_support.join(
      store:,
      character: first,
      name: "Open",
      password: Some("anything"),
    )
    as "any text joins an open channel"
  let assert ChatJoined(_) =
    chat_store_support.join(
      store:,
      character: second,
      name: "Open",
      password: Some(""),
    )
    as "an empty text does"
  let assert ChatJoined(_) =
    chat_store_support.join(
      store:,
      character: third,
      name: "Open",
      password: None,
    )
    as "so does none"
  assert list.length(chat_store_support.rows_of(
      store:,
      channel: open.channel_id,
    ))
    == 4
    as "four members"
  account_store_support.stop(store)
}

pub fn a_wrong_password_is_refused_with_no_row_test() -> Nil {
  use <- owned_test.run(60_000)
  let cast = chat_store_support.cast(pool_size: 1, characters: 2)
  let store = cast.store
  let owner = chat_store_support.nth(cast:, index: 0)
  let other = chat_store_support.nth(cast:, index: 1)
  let assert ChatJoined(locked) =
    chat_store_support.join(
      store:,
      character: owner,
      name: "Locked",
      password: Some("pw"),
    )
    as "a channel is made with a password"
  let rows = chat_store_support.rows(store:)
  list.each([Some("nope"), Some(""), None, Some("PW")], fn(password) {
    assert chat_store_support.join(
        store:,
        character: other,
        name: "locked",
        password:,
      )
      == ChatRefused(WrongChatPassword)
      as { "a join with " <> string.inspect(password) <> " is refused" }
  })
  assert chat_store_support.rows(store:) == rows as "no member row was made"
  let assert ChatJoined(joined) =
    chat_store_support.join(
      store:,
      character: other,
      name: "Locked",
      password: Some("pw"),
    )
    as "the password joins"
  assert joined.channel_id == locked.channel_id as "the same channel"
  account_store_support.stop(store)
}

pub fn an_existing_member_who_joins_again_is_answered_already_member_before_the_password_is_checked_test() -> Nil {
  use <- owned_test.run(60_000)
  let cast = chat_store_support.cast(pool_size: 1, characters: 1)
  let store = cast.store
  let mine = chat_store_support.nth(cast:, index: 0)
  let assert ChatJoined(_) =
    chat_store_support.join(
      store:,
      character: mine,
      name: "Locked",
      password: Some("pw"),
    )
    as "the channel is made with a password"
  let rows = chat_store_support.rows(store:)
  list.each([Some("pw"), Some("wrong"), None], fn(password) {
    assert chat_store_support.join(
        store:,
        character: mine,
        name: "Locked",
        password:,
      )
      == ChatRefused(AlreadyChatMember)
      as {
        "a second join with "
        <> string.inspect(password)
        <> " is answered already a member"
      }
  })
  assert chat_store_support.rows(store:) == rows as "nothing changed"
  account_store_support.stop(store)
}

pub fn the_twenty_first_channel_is_refused_and_nothing_is_created_test() -> Nil {
  use <- owned_test.run(60_000)
  let cast = chat_store_support.cast(pool_size: 1, characters: 1)
  let store = cast.store
  let mine = chat_store_support.nth(cast:, index: 0)
  let _rooms = fill(cast:, character: mine, count: 20)
  assert chat_store_support.join(
      store:,
      character: mine,
      name: "One More",
      password: None,
    )
    == ChatRefused(TooManyChatChannels)
    as "the twenty-first channel is refused"
  assert list.length(chat_store_support.channels(store:)) == 20
    as "no channel row was made for the new name"
  assert count_of(cast:, character: mine) == 20 as "and no member row"
  account_store_support.stop(store)
}

pub fn a_join_to_an_existing_channel_at_the_limit_is_also_refused_test() -> Nil {
  use <- owned_test.run(60_000)
  let cast = chat_store_support.cast(pool_size: 1, characters: 2)
  let store = cast.store
  let full = chat_store_support.nth(cast:, index: 0)
  let other = chat_store_support.nth(cast:, index: 1)
  let _rooms = fill(cast:, character: full, count: 20)
  let made =
    chat_store_support.joined(store:, character: other, name: "Elsewhere")
  assert chat_store_support.join(
      store:,
      character: full,
      name: "Elsewhere",
      password: None,
    )
    == ChatRefused(TooManyChatChannels)
    as "the limit comes before the lookup, so a channel that exists is refused too"
  assert chat_store_support.rows_of(store:, channel: made.channel_id)
    |> list.map(fn(row) { row.character_id })
    == [other]
    as "the channel has its one member"
  account_store_support.stop(store)
}

pub fn the_twentieth_channel_is_accepted_test() -> Nil {
  use <- owned_test.run(60_000)
  let cast = chat_store_support.cast(pool_size: 1, characters: 1)
  let store = cast.store
  let mine = chat_store_support.nth(cast:, index: 0)
  let _rooms = fill(cast:, character: mine, count: 19)
  let assert ChatJoined(_) =
    chat_store_support.join(
      store:,
      character: mine,
      name: "The Twentieth",
      password: None,
    )
    as "the twentieth channel is accepted"
  assert count_of(cast:, character: mine) == 20 as "twenty places"
  account_store_support.stop(store)
}

pub fn leaving_a_channel_frees_a_place_under_the_limit_test() -> Nil {
  use <- owned_test.run(60_000)
  let cast = chat_store_support.cast(pool_size: 1, characters: 1)
  let store = cast.store
  let mine = chat_store_support.nth(cast:, index: 0)
  let assert [first, ..] = fill(cast:, character: mine, count: 20)
    as "the rooms were made"
  assert chat_store_support.leave(store:, character: mine, channel: first)
    == ChatLeft(new_owner: None)
    as "the leave is taken"
  let assert ChatJoined(_) =
    chat_store_support.join(
      store:,
      character: mine,
      name: "Instead",
      password: None,
    )
    as "a place is free again"
  assert count_of(cast:, character: mine) == 20 as "twenty places again"
  account_store_support.stop(store)
}

pub fn a_join_for_a_missing_character_is_refused_by_name_and_leaves_no_channel_row_test() -> Nil {
  use <- owned_test.run(60_000)
  let cast = chat_store_support.cast(pool_size: 1, characters: 1)
  let store = cast.store
  assert chat_store_support.join(
      store:,
      character: 9_000_000_000,
      name: "Ghosts",
      password: None,
    )
    == ChatConstraintRefused("character_chat_member_character_exists")
    as "the member's foreign key refuses the character that does not exist"
  assert chat_store_support.channels(store:) == []
    as "the channel inserted before it was rolled back"
  assert chat_store_support.rows(store:) == [] as "and no member row stands"
  account_store_support.stop(store)
}

pub fn a_name_or_password_over_the_table_limit_is_refused_by_name_test() -> Nil {
  use <- owned_test.run(60_000)
  let cast = chat_store_support.cast(pool_size: 1, characters: 1)
  let store = cast.store
  let mine = chat_store_support.nth(cast:, index: 0)
  let refused = [
    #("", None, "character_chat_channel_name_fits", "an empty name"),
    #(
      string.repeat("n", 33),
      None,
      "character_chat_channel_name_fits",
      "a name of 33 characters",
    ),
    #(
      "Fine",
      Some(string.repeat("p", 33)),
      "character_chat_channel_password_fits",
      "a password of 33 characters",
    ),
  ]
  list.each(refused, fn(row) {
    let #(name, password, constraint, why) = row
    assert chat_store_support.join(store:, character: mine, name:, password:)
      == ChatConstraintRefused(constraint)
      as why
  })
  assert chat_store_support.channels(store:) == []
    as "a refused create leaves no channel"
  assert chat_store_support.rows(store:) == [] as "and no member"
  let assert ChatJoined(_) =
    chat_store_support.join(
      store:,
      character: mine,
      name: string.repeat("n", 32),
      password: Some(string.repeat("p", 32)),
    )
    as "a name and a password of 32 are taken"
  account_store_support.stop(store)
}

/// Starts the joins together and holds each at the gate of a member insert, so they are in
/// flight at one moment: one waits at the gate, the other for a lock the first holds. Returns
/// their answers, in order, once the gate is let go.
fn joins_in_flight_together(
  cast cast: Cast,
  joins joins: List(store.ChatRequest),
) -> List(store.ChatAnswer) {
  let store = cast.store
  chat_store_support.gate_member_inserts(store:)
  let gate = chat_store_support.hold_gate(store:)
  let started =
    list.map(joins, chat_store_support.start_chat(store:, request: _))
  waits_for_locks(
    cast:,
    count: 2,
    what: "one join at the gate and the other behind its lock",
  )
  table_lock_support.release_lock(gate)
  list.map(started, fn(one) {
    let assert Answered(store.ForChat(answer)) =
      chat_store_support.outcome(started: one)
      as "each join is answered"
    answer
  })
}

pub fn two_creates_of_one_new_name_at_once_make_one_channel_one_owner_test() -> Nil {
  use <- owned_test.run(60_000)
  // The test's gate, the two joins' workers and the test's own queries take four connections.
  let cast = chat_store_support.cast(pool_size: 4, characters: 2)
  let store = cast.store
  let first = chat_store_support.nth(cast:, index: 0)
  let second = chat_store_support.nth(cast:, index: 1)
  let join = fn(character) {
    store.JoinChatChannel(
      epoch: 0,
      character_id: store.character_id(character),
      name: "Race",
      password: None,
      number: 0,
    )
  }
  let answers =
    joins_in_flight_together(cast:, joins: [join(first), join(second)])
  let assert [ChatJoined(one), ChatJoined(other)] = answers
    as "both joins are taken"
  assert one.channel_id == other.channel_id as "in one channel"
  assert [one.is_owner, other.is_owner]
    |> list.filter(fn(owner) { owner })
    |> list.length
    == 1
    as "and one of them made it, the owner"
  assert chat_store_support.owners_of(store:, channel: one.channel_id)
    |> list.length
    == 1
    as "the table holds one owner"
  assert list.length(chat_store_support.channels(store:)) == 1
    as "one channel for the name"
  account_store_support.stop(store)
}

pub fn two_joins_by_one_character_at_nineteen_channels_make_twenty_not_twentyone_test() -> Nil {
  use <- owned_test.run(60_000)
  let cast = chat_store_support.cast(pool_size: 4, characters: 2)
  let store = cast.store
  let busy = chat_store_support.nth(cast:, index: 0)
  let other = chat_store_support.nth(cast:, index: 1)
  let _rooms = fill(cast:, character: busy, count: 19)
  let _one = chat_store_support.joined(store:, character: other, name: "Left")
  let _two = chat_store_support.joined(store:, character: other, name: "Right")
  let join = fn(name) {
    store.JoinChatChannel(
      epoch: 0,
      character_id: store.character_id(busy),
      name:,
      password: None,
      number: 0,
    )
  }
  let answers =
    joins_in_flight_together(cast:, joins: [join("Left"), join("Right")])
  let taken =
    list.filter(answers, fn(answer) {
      case answer {
        ChatJoined(..) -> True
        _ -> False
      }
    })
  assert list.length(taken) == 1 as "one of the two joins is taken"
  assert list.contains(answers, ChatRefused(TooManyChatChannels))
    as "and the other is refused for the limit"
  assert count_of(cast:, character: busy) == 20
    as "twenty places, not twenty-one"
  account_store_support.stop(store)
}

pub fn a_kicked_member_can_join_again_at_once_test() -> Nil {
  use <- owned_test.run(60_000)
  let cast = chat_store_support.cast(pool_size: 1, characters: 2)
  let store = cast.store
  let owner = chat_store_support.nth(cast:, index: 0)
  let member = chat_store_support.nth(cast:, index: 1)
  let channel =
    chat_store_support.channel_of(store:, name: "Guild", members: [
      owner,
      member,
    ])
  assert chat_store_support.kick(store:, asker: owner, channel:, target: member)
    == ChatDone
    as "the owner kicks the member"
  assert chat_store_support.joined(store:, character: member, name: "Guild")
    == chat_store_support.membership(
      character: member,
      channel:,
      name: "Guild",
      owner: False,
      number: 1,
    )
    as "the member joins again at once, as a plain member: nothing bans"
  account_store_support.stop(store)
}

// D. Leave

pub fn a_member_who_leaves_loses_only_their_row_test() -> Nil {
  use <- owned_test.run(60_000)
  let cast = chat_store_support.cast(pool_size: 1, characters: 3)
  let store = cast.store
  let owner = chat_store_support.nth(cast:, index: 0)
  let stays = chat_store_support.nth(cast:, index: 1)
  let leaves = chat_store_support.nth(cast:, index: 2)
  let channel =
    chat_store_support.channel_of(store:, name: "Guild", members: [
      owner,
      stays,
      leaves,
    ])
  assert chat_store_support.leave(store:, character: leaves, channel:)
    == ChatLeft(new_owner: None)
    as "the leave is taken"
  assert chat_store_support.rows_of(store:, channel:)
    |> list.map(fn(row) { #(row.character_id, row.is_owner) })
    == [#(owner, True), #(stays, False)]
    as "only the leaver's row went"
  assert chat_store_support.leave(store:, character: leaves, channel:)
    == ChatRefused(NotChatMember)
    as "a second leave finds the character no member"
  account_store_support.stop(store)
}

pub fn the_last_member_who_leaves_deletes_the_channel_and_frees_the_name_test() -> Nil {
  use <- owned_test.run(60_000)
  let cast = chat_store_support.cast(pool_size: 1, characters: 2)
  let store = cast.store
  let mine = chat_store_support.nth(cast:, index: 0)
  let theirs = chat_store_support.nth(cast:, index: 1)
  let assert ChatJoined(old) =
    chat_store_support.join(
      store:,
      character: mine,
      name: "Solo",
      password: Some("pw"),
    )
    as "a channel with a password"
  assert chat_store_support.leave(
      store:,
      character: mine,
      channel: old.channel_id,
    )
    == ChatLeft(new_owner: None)
    as "its only member leaves"
  assert chat_store_support.channels(store:) == [] as "the channel is deleted"
  let assert ChatJoined(new) =
    chat_store_support.join(
      store:,
      character: theirs,
      name: "SOLO",
      password: None,
    )
    as "the name is free: another character joins with no password"
  assert new.is_owner as "and owns a new channel"
  assert new.channel_id != old.channel_id as "with an id never used before"
  assert new.name == "SOLO" as "and the name as that character typed it"
  account_store_support.stop(store)
}

pub fn an_owner_who_leaves_passes_ownership_to_a_moderator_test() -> Nil {
  use <- owned_test.run(60_000)
  let cast = chat_store_support.cast(pool_size: 1, characters: 3)
  let store = cast.store
  let owner = chat_store_support.nth(cast:, index: 0)
  let plain = chat_store_support.nth(cast:, index: 1)
  let moderator = chat_store_support.nth(cast:, index: 2)
  // The plain member joined before the moderator, so only the moderator's flag chooses.
  let channel =
    chat_store_support.channel_of(store:, name: "Guild", members: [
      owner,
      plain,
      moderator,
    ])
  assert chat_store_support.set_moderator(
      store:,
      asker: owner,
      channel:,
      target: moderator,
      moderator: True,
    )
    == ChatDone
    as "the owner makes the last member a moderator"
  assert chat_store_support.leave(store:, character: owner, channel:)
    == ChatLeft(
      new_owner: Some(listed_member(store:, channel:, character: moderator)),
    )
    as "the owner leaves"
  assert chat_store_support.rows_of(store:, channel:)
    |> list.map(fn(row) { #(row.character_id, row.is_owner, row.is_moderator) })
    == [#(plain, False, False), #(moderator, True, False)]
    as "the moderator owns the channel, and is no moderator as well"
  account_store_support.stop(store)
}

pub fn an_owner_who_leaves_with_no_moderator_passes_ownership_to_the_earliest_joined_test() -> Nil {
  use <- owned_test.run(60_000)
  let cast = chat_store_support.cast(pool_size: 1, characters: 3)
  let store = cast.store
  let owner = chat_store_support.nth(cast:, index: 0)
  let lower_id = chat_store_support.nth(cast:, index: 1)
  let earlier = chat_store_support.nth(cast:, index: 2)
  let channel =
    chat_store_support.channel_of(store:, name: "Guild", members: [
      owner,
      lower_id,
      earlier,
    ])
  // The third joined first by the clock, though its id is the highest and its row the last.
  chat_store_support.set_joined_at(
    store:,
    channel:,
    character: earlier,
    at: "2020-01-01 00:00:00+00",
  )
  assert chat_store_support.leave(store:, character: owner, channel:)
    == ChatLeft(
      new_owner: Some(listed_member(store:, channel:, character: earlier)),
    )
    as "the owner leaves"
  assert chat_store_support.owners_of(store:, channel:) == [earlier]
    as "the member who joined first owns the channel, not the lowest id"
  account_store_support.stop(store)
}

pub fn two_members_joined_at_one_instant_tie_on_the_lowest_character_id_test() -> Nil {
  use <- owned_test.run(60_000)
  let cast = chat_store_support.cast(pool_size: 1, characters: 3)
  let store = cast.store
  let owner = chat_store_support.nth(cast:, index: 0)
  let lower_id = chat_store_support.nth(cast:, index: 1)
  let higher_id = chat_store_support.nth(cast:, index: 2)
  // The higher id joins first, so its row stands before the lower id's.
  let channel =
    chat_store_support.channel_of(store:, name: "Guild", members: [
      owner,
      higher_id,
      lower_id,
    ])
  list.each([lower_id, higher_id], fn(character) {
    chat_store_support.set_joined_at(
      store:,
      channel:,
      character:,
      at: "2020-01-01 00:00:00+00",
    )
  })
  assert chat_store_support.leave(store:, character: owner, channel:)
    == ChatLeft(
      new_owner: Some(listed_member(store:, channel:, character: lower_id)),
    )
    as "the owner leaves"
  assert chat_store_support.owners_of(store:, channel:) == [lower_id]
    as "of two that joined at one instant the lowest character id owns the channel"
  account_store_support.stop(store)
}

pub fn ownership_passes_in_either_row_order_test() -> Nil {
  use <- owned_test.run(60_000)
  let cast = chat_store_support.cast(pool_size: 1, characters: 2)
  let store = cast.store
  let first = chat_store_support.nth(cast:, index: 0)
  let second = chat_store_support.nth(cast:, index: 1)
  let channel =
    chat_store_support.channel_of(store:, name: "Guild", members: [
      first,
      second,
    ])
  // The new owner's row stands after the old owner's, then before it.
  assert chat_store_support.pass_owner(
      store:,
      asker: first,
      channel:,
      target: second,
    )
    == ChatDone
    as "ownership passes to the later row"
  assert chat_store_support.owners_of(store:, channel:) == [second]
    as "one owner, the later row's"
  assert chat_store_support.pass_owner(
      store:,
      asker: second,
      channel:,
      target: first,
    )
    == ChatDone
    as "ownership passes back to the earlier row"
  assert chat_store_support.owners_of(store:, channel:) == [first]
    as "one owner, the earlier row's"
  // The owner leaves while the successor's row stands before its own.
  assert chat_store_support.pass_owner(
      store:,
      asker: first,
      channel:,
      target: second,
    )
    == ChatDone
    as "ownership passes to the later row again"
  assert chat_store_support.leave(store:, character: second, channel:)
    == ChatLeft(
      new_owner: Some(listed_member(store:, channel:, character: first)),
    )
    as "the owner, whose row is the later one, leaves"
  assert chat_store_support.owners_of(store:, channel:) == [first]
    as "the earlier row's character owns the channel"
  account_store_support.stop(store)
}

/// The member's row as the channel's list shows it now.
fn listed_member(
  store store: Store,
  channel channel: Int,
  character character: Int,
) -> ChatMember {
  let assert ChatMembers(members) =
    chat_store_support.list_members(store:, channel:, asker: character)
  let assert Ok(member) =
    list.find(members, fn(member) {
      member.character_id == store.character_id(character)
    })
    as "the character is a member"
  member
}

pub fn a_leave_answer_names_the_member_who_became_owner_test() -> Nil {
  use <- owned_test.run(60_000)
  let cast = chat_store_support.cast(pool_size: 1, characters: 4)
  let store = cast.store
  let owner = chat_store_support.nth(cast:, index: 0)
  let plain = chat_store_support.nth(cast:, index: 1)
  let moderator = chat_store_support.nth(cast:, index: 2)
  let latest = chat_store_support.nth(cast:, index: 3)
  // The moderator joined after the plain member, so only the moderator's flag chooses.
  let channel =
    chat_store_support.channel_of(store:, name: "Guild", members: [
      owner,
      plain,
      moderator,
      latest,
    ])
  assert chat_store_support.set_moderator(
      store:,
      asker: owner,
      channel:,
      target: moderator,
      moderator: True,
    )
    == ChatDone
    as "the owner makes a member a moderator"
  assert chat_store_support.leave(store:, character: plain, channel:)
    == ChatLeft(new_owner: None)
    as "a plain member who leaves names no new owner"
  assert chat_store_support.leave(store:, character: owner, channel:)
    == ChatLeft(
      new_owner: Some(listed_member(store:, channel:, character: moderator)),
    )
    as "the owner who leaves names the moderator, as the list shows them after the leave"
  let successor = listed_member(store:, channel:, character: moderator)
  assert successor.is_owner && !successor.is_moderator
    as "the moderator owns the channel and is no moderator"
  assert chat_store_support.leave(store:, character: moderator, channel:)
    == ChatLeft(
      new_owner: Some(listed_member(store:, channel:, character: latest)),
    )
    as "with no moderator left the owner who leaves names the earliest joined"
  assert chat_store_support.leave(store:, character: latest, channel:)
    == ChatLeft(new_owner: None)
    as "the last member, the owner, names none"
  assert chat_store_support.channels(store:) == [] as "the channel is gone"
  account_store_support.stop(store)
}

pub fn a_moderator_who_leaves_leaves_the_owner_unchanged_test() -> Nil {
  use <- owned_test.run(60_000)
  let cast = chat_store_support.cast(pool_size: 1, characters: 3)
  let store = cast.store
  let channel = crew(cast:)
  let owner = chat_store_support.nth(cast:, index: 0)
  let moderator = chat_store_support.nth(cast:, index: 1)
  let plain = chat_store_support.nth(cast:, index: 2)
  assert chat_store_support.leave(store:, character: moderator, channel:)
    == ChatLeft(new_owner: None)
    as "the moderator leaves"
  assert chat_store_support.rows_of(store:, channel:)
    |> list.map(fn(row) { #(row.character_id, row.is_owner, row.is_moderator) })
    == [#(owner, True, False), #(plain, False, False)]
    as "the owner is unchanged"
  account_store_support.stop(store)
}

pub fn a_leave_by_a_non_member_answers_not_member_and_changes_nothing_test() -> Nil {
  use <- owned_test.run(60_000)
  let cast = chat_store_support.cast(pool_size: 1, characters: 2)
  let store = cast.store
  let owner = chat_store_support.nth(cast:, index: 0)
  let outsider = chat_store_support.nth(cast:, index: 1)
  let channel =
    chat_store_support.channel_of(store:, name: "Guild", members: [owner])
  let rows = chat_store_support.rows(store:)
  assert chat_store_support.leave(store:, character: outsider, channel:)
    == ChatRefused(NotChatMember)
    as "a character that is not in the channel is answered not a member"
  assert chat_store_support.rows(store:) == rows as "nothing changed"
  account_store_support.stop(store)
}

pub fn a_leave_that_times_out_halfway_rolls_back_test() -> Nil {
  use <- owned_test.run(60_000)
  let cast = chat_store_support.cast(pool_size: 3, characters: 2)
  let store = cast.store
  let owner = chat_store_support.nth(cast:, index: 0)
  let successor = chat_store_support.nth(cast:, index: 1)
  let channel =
    chat_store_support.channel_of(store:, name: "Guild", members: [
      owner,
      successor,
    ])
  let rows = chat_store_support.rows(store:)
  // A transaction of the test holds the successor's row, which the leave's pass of ownership
  // must change, so the leave waits for it until its time is out.
  let lock =
    table_lock_support.hold_open(pool: store.pool, work: fn(connection) {
      let assert Ok(_) =
        pog.query(
          "select 1 from \"character\".character_chat_member where channel_id = $1 and character_id = $2 for update",
        )
        |> pog.parameter(pog.int(channel))
        |> pog.parameter(pog.int(successor))
        |> pog.execute(connection)
        as "the successor's row was locked"
      Nil
    })
  assert chat_store_support.ask_within(
      store:,
      request: store.LeaveChatChannel(
        epoch: 0,
        character_id: store.character_id(owner),
        channel_id: channel,
      ),
      within_ms: 2000,
    )
    == Unavailable
    as "the leave that waited too long is unavailable"
  table_lock_support.release_lock(lock)
  assert chat_store_support.rows(store:) == rows
    as "the owner's row still stands and the channel has its one owner"
  assert chat_store_support.owners_of(store:, channel:) == [owner]
    as "one owner, the old one"
  account_store_support.stop(store)
}

// E. Moderation

pub fn kick_and_mute_are_allowed_to_the_owner_and_a_moderator_and_refused_to_a_plain_member_test() -> Nil {
  use <- owned_test.run(60_000)
  let cast = chat_store_support.cast(pool_size: 1, characters: 4)
  let store = cast.store
  let channel = crew(cast:)
  let owner = chat_store_support.nth(cast:, index: 0)
  let moderator = chat_store_support.nth(cast:, index: 1)
  let plain = chat_store_support.nth(cast:, index: 2)
  let target = chat_store_support.nth(cast:, index: 3)
  let _joined =
    chat_store_support.joined(store:, character: target, name: "Crew")
  let kick = fn(asker) {
    chat_store_support.kick(store:, asker:, channel:, target:)
  }
  let mute = fn(asker) {
    chat_store_support.set_mute(store:, asker:, channel:, target:, muted: True)
  }
  // The asker, what it asks and what the store answers, in the order they are asked.
  let table = [
    #(
      "a plain member kicks",
      fn() { kick(plain) },
      ChatRefused(ChatNoPermission),
    ),
    #(
      "a plain member mutes",
      fn() { mute(plain) },
      ChatRefused(ChatNoPermission),
    ),
    #("the owner mutes", fn() { mute(owner) }, ChatDone),
    #("a moderator mutes", fn() { mute(moderator) }, ChatDone),
    #("a moderator kicks", fn() { kick(moderator) }, ChatDone),
  ]
  list.each(table, fn(row) {
    let #(who, ask, expected) = row
    let before = chat_store_support.rows(store:)
    assert ask() == expected as who
    case expected {
      ChatRefused(_) -> {
        assert chat_store_support.rows(store:) == before
          as { who <> ": the rows are unchanged" }
        Nil
      }
      _ -> Nil
    }
  })
  assert list.map(chat_store_support.rows_of(store:, channel:), fn(row) {
      row.character_id
    })
    == [owner, moderator, plain]
    as "the moderator's kick removed the target"
  let _again =
    chat_store_support.joined(store:, character: target, name: "Crew")
  assert kick(owner) == ChatDone as "the owner kicks"
  assert list.length(chat_store_support.rows_of(store:, channel:)) == 3
    as "and the target's row went"
  account_store_support.stop(store)
}

pub fn pass_owner_add_moderator_and_remove_moderator_are_the_owners_alone_test() -> Nil {
  use <- owned_test.run(60_000)
  let cast = chat_store_support.cast(pool_size: 1, characters: 4)
  let store = cast.store
  let channel = crew(cast:)
  let owner = chat_store_support.nth(cast:, index: 0)
  let moderator = chat_store_support.nth(cast:, index: 1)
  let plain = chat_store_support.nth(cast:, index: 2)
  let other = chat_store_support.nth(cast:, index: 3)
  let _joined =
    chat_store_support.joined(store:, character: other, name: "Crew")
  let add = fn(asker) {
    chat_store_support.set_moderator(
      store:,
      asker:,
      channel:,
      target: other,
      moderator: True,
    )
  }
  let remove = fn(asker) {
    chat_store_support.set_moderator(
      store:,
      asker:,
      channel:,
      target: other,
      moderator: False,
    )
  }
  let pass = fn(asker) {
    chat_store_support.pass_owner(store:, asker:, channel:, target: other)
  }
  let refused = ChatRefused(ChatNoPermission)
  let table = [
    #("a moderator makes a moderator", fn() { add(moderator) }, refused),
    #("a moderator removes a moderator", fn() { remove(moderator) }, refused),
    #("a moderator passes ownership", fn() { pass(moderator) }, refused),
    #("a plain member makes a moderator", fn() { add(plain) }, refused),
    #("a plain member removes a moderator", fn() { remove(plain) }, refused),
    #("a plain member passes ownership", fn() { pass(plain) }, refused),
    #("the owner makes a moderator", fn() { add(owner) }, ChatDone),
    #("the owner removes a moderator", fn() { remove(owner) }, ChatDone),
    #("the owner passes ownership", fn() { pass(owner) }, ChatDone),
  ]
  list.each(table, fn(row) {
    let #(who, ask, expected) = row
    let before = chat_store_support.rows(store:)
    assert ask() == expected as who
    case expected {
      ChatRefused(_) -> {
        assert chat_store_support.rows(store:) == before
          as { who <> ": the rows are unchanged" }
        Nil
      }
      _ -> Nil
    }
  })
  account_store_support.stop(store)
}

pub fn passing_ownership_leaves_exactly_one_owner_and_the_old_owner_plain_test() -> Nil {
  use <- owned_test.run(60_000)
  let cast = chat_store_support.cast(pool_size: 1, characters: 3)
  let store = cast.store
  let channel = crew(cast:)
  let owner = chat_store_support.nth(cast:, index: 0)
  let moderator = chat_store_support.nth(cast:, index: 1)
  assert chat_store_support.pass_owner(
      store:,
      asker: owner,
      channel:,
      target: moderator,
    )
    == ChatDone
    as "the owner passes ownership to the moderator"
  assert chat_store_support.owners_of(store:, channel:) == [moderator]
    as "exactly one owner, the new one"
  let assert chat_store_support.Row(is_owner: False, is_moderator: False, ..) =
    chat_store_support.row_of(store:, channel:, character: owner)
    as "the old owner is a plain member"
  let assert chat_store_support.Row(is_owner: True, is_moderator: False, ..) =
    chat_store_support.row_of(store:, channel:, character: moderator)
    as "the new owner is no moderator, as an owner never is"
  assert chat_store_support.pass_owner(
      store:,
      asker: owner,
      channel:,
      target: moderator,
    )
    == ChatRefused(ChatNoPermission)
    as "a second pass by the old owner is refused for no permission"
  account_store_support.stop(store)
}

pub fn a_target_who_is_not_in_the_channel_is_answered_not_member_test() -> Nil {
  use <- owned_test.run(60_000)
  let cast = chat_store_support.cast(pool_size: 1, characters: 3)
  let store = cast.store
  let channel = crew(cast:)
  let owner = chat_store_support.nth(cast:, index: 0)
  let moderator = chat_store_support.nth(cast:, index: 1)
  let outsider = chat_store_support.nth(cast:, index: 2)
  assert chat_store_support.leave(store:, character: outsider, channel:)
    == ChatLeft(new_owner: None)
    as "the third character leaves"
  let before = chat_store_support.rows(store:)
  let table = [
    #(
      "kick",
      chat_store_support.kick(store:, asker: owner, channel:, target: outsider),
    ),
    #(
      "mute",
      chat_store_support.set_mute(
        store:,
        asker: owner,
        channel:,
        target: outsider,
        muted: True,
      ),
    ),
    #(
      "make a moderator",
      chat_store_support.set_moderator(
        store:,
        asker: owner,
        channel:,
        target: outsider,
        moderator: True,
      ),
    ),
    #(
      "pass ownership",
      chat_store_support.pass_owner(
        store:,
        asker: owner,
        channel:,
        target: outsider,
      ),
    ),
    #(
      "a moderator's kick",
      chat_store_support.kick(
        store:,
        asker: moderator,
        channel:,
        target: outsider,
      ),
    ),
  ]
  list.each(table, fn(row) {
    assert row.1 == ChatRefused(NotChatMember)
      as { "a target not in the channel: " <> row.0 }
  })
  assert chat_store_support.rows(store:) == before as "nothing changed"
  account_store_support.stop(store)
}

pub fn an_asker_who_is_not_in_the_channel_is_answered_not_member_test() -> Nil {
  use <- owned_test.run(60_000)
  let cast = chat_store_support.cast(pool_size: 1, characters: 4)
  let store = cast.store
  let channel = crew(cast:)
  let member = chat_store_support.nth(cast:, index: 2)
  let outsider = chat_store_support.nth(cast:, index: 3)
  let before = chat_store_support.rows(store:)
  let table = [
    #(
      "kick",
      chat_store_support.kick(store:, asker: outsider, channel:, target: member),
    ),
    #(
      "mute",
      chat_store_support.set_mute(
        store:,
        asker: outsider,
        channel:,
        target: member,
        muted: True,
      ),
    ),
    #(
      "make a moderator",
      chat_store_support.set_moderator(
        store:,
        asker: outsider,
        channel:,
        target: member,
        moderator: True,
      ),
    ),
    #(
      "pass ownership",
      chat_store_support.pass_owner(
        store:,
        asker: outsider,
        channel:,
        target: member,
      ),
    ),
    #(
      "set a password",
      chat_store_support.set_password(
        store:,
        asker: outsider,
        channel:,
        password: Some("pw"),
      ),
    ),
  ]
  list.each(table, fn(row) {
    assert row.1 == ChatRefused(NotChatMember)
      as { "an asker not in the channel: " <> row.0 }
  })
  assert chat_store_support.rows(store:) == before as "nothing changed"
  assert chat_store_support.channels(store:)
    |> list.map(fn(channel) { channel.password })
    == [None]
    as "and the password is as it was"
  account_store_support.stop(store)
}

pub fn a_self_target_is_refused_with_invalid_character_name_test() -> Nil {
  use <- owned_test.run(60_000)
  let cast = chat_store_support.cast(pool_size: 1, characters: 3)
  let store = cast.store
  let channel = crew(cast:)
  let owner = chat_store_support.nth(cast:, index: 0)
  let moderator = chat_store_support.nth(cast:, index: 1)
  let before = chat_store_support.rows(store:)
  let table = [
    #(
      "the owner kicks themself",
      chat_store_support.kick(store:, asker: owner, channel:, target: owner),
    ),
    #(
      "the owner mutes themself",
      chat_store_support.set_mute(
        store:,
        asker: owner,
        channel:,
        target: owner,
        muted: True,
      ),
    ),
    #(
      "the owner makes themself a moderator",
      chat_store_support.set_moderator(
        store:,
        asker: owner,
        channel:,
        target: owner,
        moderator: True,
      ),
    ),
    #(
      "the owner passes ownership to themself",
      chat_store_support.pass_owner(
        store:,
        asker: owner,
        channel:,
        target: owner,
      ),
    ),
    #(
      "a moderator kicks themself",
      chat_store_support.kick(
        store:,
        asker: moderator,
        channel:,
        target: moderator,
      ),
    ),
  ]
  list.each(table, fn(row) {
    assert row.1 == ChatRefused(InvalidChatTarget) as row.0
  })
  assert chat_store_support.rows(store:) == before as "nothing changed"
  account_store_support.stop(store)
}

pub fn a_moderator_who_kicks_the_owner_runs_the_owner_pass_rule_test() -> Nil {
  use <- owned_test.run(60_000)
  let cast = chat_store_support.cast(pool_size: 1, characters: 3)
  let store = cast.store
  let owner = chat_store_support.nth(cast:, index: 0)
  let earlier = chat_store_support.nth(cast:, index: 1)
  let kicker = chat_store_support.nth(cast:, index: 2)
  let channel =
    chat_store_support.channel_of(store:, name: "Guild", members: [
      owner,
      earlier,
      kicker,
    ])
  list.each([earlier, kicker], fn(target) {
    assert chat_store_support.set_moderator(
        store:,
        asker: owner,
        channel:,
        target:,
        moderator: True,
      )
      == ChatDone
      as "the owner makes a moderator"
  })
  assert chat_store_support.kick(store:, asker: kicker, channel:, target: owner)
    == ChatDone
    as "a moderator kicks the owner"
  assert chat_store_support.rows_of(store:, channel:)
    |> list.map(fn(row) { #(row.character_id, row.is_owner, row.is_moderator) })
    == [#(earlier, True, False), #(kicker, False, True)]
    as "the owner's row went and the earliest joined moderator owns the channel"
  account_store_support.stop(store)
}

pub fn a_kick_removes_the_row_and_the_last_member_kicked_deletes_the_channel_test() -> Nil {
  use <- owned_test.run(60_000)
  let cast = chat_store_support.cast(pool_size: 1, characters: 2)
  let store = cast.store
  let owner = chat_store_support.nth(cast:, index: 0)
  let member = chat_store_support.nth(cast:, index: 1)
  let channel =
    chat_store_support.channel_of(store:, name: "Guild", members: [
      owner,
      member,
    ])
  assert chat_store_support.kick(store:, asker: owner, channel:, target: member)
    == ChatDone
    as "the owner kicks the last other member"
  assert chat_store_support.rows(store:)
    == [
      chat_store_support.Row(
        channel_id: channel,
        character_id: owner,
        is_owner: True,
        is_moderator: False,
        is_muted: False,
      ),
    ]
    as "the kicked member's row went, the owner's stays and so does the channel"
  assert list.length(chat_store_support.channels(store:)) == 1
    as "the channel stays"
  assert chat_store_support.kick(store:, asker: owner, channel:, target: member)
    == ChatRefused(NotChatMember)
    as "a second kick of the same member finds none"
  account_store_support.stop(store)
}

pub fn mute_and_unmute_set_and_clear_the_stored_flag_and_the_list_shows_it_test() -> Nil {
  use <- owned_test.run(60_000)
  let cast = chat_store_support.cast(pool_size: 1, characters: 2)
  let store = cast.store
  let owner = chat_store_support.nth(cast:, index: 0)
  let member = chat_store_support.nth(cast:, index: 1)
  let channel =
    chat_store_support.channel_of(store:, name: "Guild", members: [
      owner,
      member,
    ])
  let listed = fn(muted) {
    ChatMembers([
      ChatMember(
        character_id: store.character_id(owner),
        name: "Zed Qu",
        is_owner: True,
        is_moderator: False,
        is_muted: False,
      ),
      ChatMember(
        character_id: store.character_id(member),
        name: "Abe Cd",
        is_owner: False,
        is_moderator: False,
        is_muted: muted,
      ),
    ])
  }
  assert chat_store_support.set_mute(
      store:,
      asker: owner,
      channel:,
      target: member,
      muted: True,
    )
    == ChatDone
    as "the owner mutes the member"
  assert chat_store_support.row_of(store:, channel:, character: member).is_muted
    as "the flag is stored"
  assert chat_store_support.list_members(store:, channel:, asker: owner)
    == listed(True)
    as "and the list shows it"
  assert chat_store_support.set_mute(
      store:,
      asker: owner,
      channel:,
      target: member,
      muted: False,
    )
    == ChatDone
    as "the owner lets the member speak"
  assert !chat_store_support.row_of(store:, channel:, character: member).is_muted
    as "the flag is cleared"
  assert chat_store_support.list_members(store:, channel:, asker: owner)
    == listed(False)
    as "and the list shows it"
  account_store_support.stop(store)
}

pub fn a_channel_that_is_not_there_is_answered_does_not_exist_test() -> Nil {
  use <- owned_test.run(60_000)
  let cast = chat_store_support.cast(pool_size: 1, characters: 2)
  let store = cast.store
  let mine = chat_store_support.nth(cast:, index: 0)
  let theirs = chat_store_support.nth(cast:, index: 1)
  let channel = no_channel
  let table = [
    #("leave", chat_store_support.leave(store:, character: mine, channel:)),
    #(
      "kick",
      chat_store_support.kick(store:, asker: mine, channel:, target: theirs),
    ),
    #(
      "mute",
      chat_store_support.set_mute(
        store:,
        asker: mine,
        channel:,
        target: theirs,
        muted: True,
      ),
    ),
    #(
      "make a moderator",
      chat_store_support.set_moderator(
        store:,
        asker: mine,
        channel:,
        target: theirs,
        moderator: True,
      ),
    ),
    #(
      "pass ownership",
      chat_store_support.pass_owner(
        store:,
        asker: mine,
        channel:,
        target: theirs,
      ),
    ),
    #(
      "set a password",
      chat_store_support.set_password(
        store:,
        asker: mine,
        channel:,
        password: Some("pw"),
      ),
    ),
  ]
  list.each(table, fn(row) {
    assert row.1 == ChatRefused(ChatChannelDoesNotExist)
      as { "a channel that is not there: " <> row.0 }
  })
  assert chat_store_support.rows(store:) == [] as "nothing was made"
  account_store_support.stop(store)
}

pub fn a_moderator_and_a_plain_member_may_not_set_or_remove_the_password_test() -> Nil {
  use <- owned_test.run(60_000)
  let cast = chat_store_support.cast(pool_size: 1, characters: 4)
  let store = cast.store
  let channel = crew(cast:)
  let owner = chat_store_support.nth(cast:, index: 0)
  let moderator = chat_store_support.nth(cast:, index: 1)
  let plain = chat_store_support.nth(cast:, index: 2)
  let late = chat_store_support.nth(cast:, index: 3)
  assert chat_store_support.set_password(
      store:,
      asker: owner,
      channel:,
      password: Some("secret"),
    )
    == ChatDone
    as "the owner sets the password"
  let rows = chat_store_support.rows(store:)
  list.each(
    [
      #("a moderator sets a password", moderator, Some("other")),
      #("a moderator removes the password", moderator, None),
      #("a plain member sets a password", plain, Some("other")),
      #("a plain member removes the password", plain, None),
    ],
    fn(row) {
      let #(who, asker, password) = row
      assert chat_store_support.set_password(
          store:,
          asker:,
          channel:,
          password:,
        )
        == ChatRefused(ChatNoPermission)
        as who
    },
  )
  assert chat_store_support.rows(store:) == rows as "the rows are unchanged"
  assert chat_store_support.join(
      store:,
      character: late,
      name: "Crew",
      password: Some("other"),
    )
    == ChatRefused(WrongChatPassword)
    as "the password the moderator tried to set was not set"
  assert chat_store_support.join(
      store:,
      character: late,
      name: "Crew",
      password: None,
    )
    == ChatRefused(WrongChatPassword)
    as "and the owner's password was not removed"
  let assert ChatJoined(_) =
    chat_store_support.join(
      store:,
      character: late,
      name: "Crew",
      password: Some("secret"),
    )
    as "the owner's password still opens the channel"
  account_store_support.stop(store)
}

pub fn a_new_password_is_used_by_the_next_join_and_an_empty_one_removes_it_test() -> Nil {
  use <- owned_test.run(60_000)
  let cast = chat_store_support.cast(pool_size: 1, characters: 5)
  let store = cast.store
  let owner = chat_store_support.nth(cast:, index: 0)
  let first = chat_store_support.nth(cast:, index: 1)
  let second = chat_store_support.nth(cast:, index: 2)
  let third = chat_store_support.nth(cast:, index: 3)
  let plain = chat_store_support.nth(cast:, index: 4)
  let channel =
    chat_store_support.channel_of(store:, name: "Guild", members: [owner, plain])
  let password = fn() {
    let assert [chat_store_support.Channel(password:, ..)] =
      chat_store_support.channels(store:)
      as "the channel is the only one"
    password
  }
  assert chat_store_support.set_password(
      store:,
      asker: plain,
      channel:,
      password: Some("pw"),
    )
    == ChatRefused(ChatNoPermission)
    as "a plain member may not set a password"
  assert password() == None as "and none was set"
  assert chat_store_support.set_password(
      store:,
      asker: owner,
      channel:,
      password: Some("pw"),
    )
    == ChatDone
    as "the owner sets a password"
  assert password() == Some("pw") as "it is stored"
  assert chat_store_support.join(
      store:,
      character: first,
      name: "Guild",
      password: None,
    )
    == ChatRefused(WrongChatPassword)
    as "the next join without it is refused"
  let assert ChatJoined(_) =
    chat_store_support.join(
      store:,
      character: first,
      name: "Guild",
      password: Some("pw"),
    )
    as "and with it is taken"
  assert chat_store_support.set_password(
      store:,
      asker: owner,
      channel:,
      password: Some(""),
    )
    == ChatDone
    as "an empty password removes it"
  assert password() == None as "the table holds null"
  let assert ChatJoined(_) =
    chat_store_support.join(
      store:,
      character: second,
      name: "Guild",
      password: None,
    )
    as "the next join needs none"
  assert chat_store_support.set_password(
      store:,
      asker: owner,
      channel:,
      password: Some("again"),
    )
    == ChatDone
    as "the owner sets one again"
  assert chat_store_support.set_password(
      store:,
      asker: owner,
      channel:,
      password: None,
    )
    == ChatDone
    as "and no password removes it too"
  assert password() == None as "the table holds null again"
  let assert ChatJoined(_) =
    chat_store_support.join(
      store:,
      character: third,
      name: "Guild",
      password: None,
    )
    as "so a join needs none"
  account_store_support.stop(store)
}

pub fn setting_a_password_over_the_limit_is_refused_by_name_and_leaves_the_old_one_test() -> Nil {
  use <- owned_test.run(60_000)
  let cast = chat_store_support.cast(pool_size: 1, characters: 1)
  let store = cast.store
  let owner = chat_store_support.nth(cast:, index: 0)
  let assert ChatJoined(made) =
    chat_store_support.join(
      store:,
      character: owner,
      name: "Guild",
      password: Some("old"),
    )
    as "a channel with a password"
  assert chat_store_support.set_password(
      store:,
      asker: owner,
      channel: made.channel_id,
      password: Some(string.repeat("p", 33)),
    )
    == ChatConstraintRefused("character_chat_channel_password_fits")
    as "a password of 33 characters is refused by the check's name"
  assert chat_store_support.channels(store:)
    == [
      chat_store_support.Channel(
        channel_id: made.channel_id,
        name: "Guild",
        password: Some("old"),
      ),
    ]
    as "the old password stands"
  account_store_support.stop(store)
}

// F. Characters deleted and the database away

pub fn deleting_the_owners_character_passes_ownership_test() -> Nil {
  use <- owned_test.run(60_000)
  let cast = chat_store_support.cast(pool_size: 1, characters: 2)
  let store = cast.store
  let owner = chat_store_support.nth(cast:, index: 0)
  let member = chat_store_support.nth(cast:, index: 1)
  let channel =
    chat_store_support.channel_of(store:, name: "Guild", members: [
      owner,
      member,
    ])
  assert account_store_support.ask(
      store:,
      request: store.Select(DeleteCharacter(
        cast.account,
        store.character_id(owner),
      )),
    )
    == ForSelect(Deleted(CharacterDeleted))
    as "the store deletes the owner's character"
  assert chat_store_support.owners_of(store:, channel:) == [member]
    as "the channel has one owner after the delete, the member left"
  account_store_support.stop(store)
}

pub fn deleting_the_last_members_character_deletes_the_channel_test() -> Nil {
  use <- owned_test.run(60_000)
  let cast = chat_store_support.cast(pool_size: 1, characters: 1)
  let store = cast.store
  let only = chat_store_support.nth(cast:, index: 0)
  let _channel =
    chat_store_support.channel_of(store:, name: "Guild", members: [only])
  assert account_store_support.ask(
      store:,
      request: Select(DeleteCharacter(cast.account, store.character_id(only))),
    )
    == ForSelect(Deleted(CharacterDeleted))
    as "the store deletes the character"
  assert chat_store_support.channels(store:) == []
    as "the channel with no member is deleted"
  assert chat_store_support.rows(store:) == [] as "and no member stands"
  account_store_support.stop(store)
}

/// A transaction of the test's own that takes the channel's row lock, as a leave, a kick or a
/// join does, runs `work` and holds what it took until released.
fn hold_channel(
  cast cast: Cast,
  channel channel: Int,
  work work: fn(pog.Connection) -> Nil,
) -> table_lock_support.Lock {
  table_lock_support.hold_open(pool: cast.store.pool, work: fn(connection) {
    let assert Ok(_) =
      pog.query(
        "select channel_id from \"character\".character_chat_channel where channel_id = $1 for no key update",
      )
      |> pog.parameter(pog.int(channel))
      |> pog.execute(connection)
      as "the channel's row was locked"
    work(connection)
  })
}

/// The delete of the character, started and not waited for.
fn start_delete(
  cast cast: Cast,
  character character: Int,
) -> chat_store_support.Started {
  chat_store_support.start(
    store: cast.store,
    request: Select(DeleteCharacter(cast.account, store.character_id(character))),
  )
}

/// Returns once `count` statements of the database wait for a lock.
fn waits_for_locks(
  cast cast: Cast,
  count count: Int,
  what what: String,
) -> Nil {
  event_wait.until(what, fn() {
    load_wait_lock.waiting(pool: cast.store.pool) >= count
  })
}

fn waits_for_a_lock(cast cast: Cast, what what: String) -> Nil {
  waits_for_locks(cast:, count: 1, what:)
}

pub fn a_delete_waits_for_a_leave_in_flight_and_leaves_no_empty_channel_test() -> Nil {
  use <- owned_test.run(60_000)
  // The test's holder, the delete's worker and the test's own count take three connections.
  let cast = chat_store_support.cast(pool_size: 3, characters: 2)
  let store = cast.store
  let owner = chat_store_support.nth(cast:, index: 0)
  let member = chat_store_support.nth(cast:, index: 1)
  let channel =
    chat_store_support.channel_of(store:, name: "Guild", members: [
      owner,
      member,
    ])
  // The member's leave is in flight: it holds the channel and has deleted the member's row.
  let leave =
    hold_channel(cast:, channel:, work: fn(connection) {
      let assert Ok(_) =
        pog.query(
          "delete from \"character\".character_chat_member where channel_id = $1 and character_id = $2",
        )
        |> pog.parameter(pog.int(channel))
        |> pog.parameter(pog.int(member))
        |> pog.execute(connection)
        as "the member's row was deleted"
      Nil
    })
  let deleted = start_delete(cast:, character: owner)
  waits_for_a_lock(cast:, what: "the delete to wait for the leave")
  table_lock_support.release_lock(leave)
  assert chat_store_support.outcome(started: deleted)
    == Answered(store.ForSelect(Deleted(CharacterDeleted)))
    as "the owner's character is deleted"
  assert chat_store_support.channels(store:) == []
    as "the channel the two of them left has no member and is gone, its name free"
  assert chat_store_support.rows(store:) == [] as "and no member row stands"
  account_store_support.stop(store)
}

pub fn a_join_in_flight_is_not_lost_when_the_last_members_character_is_deleted_test() -> Nil {
  use <- owned_test.run(60_000)
  let cast = chat_store_support.cast(pool_size: 3, characters: 2)
  let store = cast.store
  let last = chat_store_support.nth(cast:, index: 0)
  let joiner = chat_store_support.nth(cast:, index: 1)
  let channel =
    chat_store_support.channel_of(store:, name: "Guild", members: [last])
  // The joiner's join is in flight: it holds the channel and has added the member's row.
  let join =
    hold_channel(cast:, channel:, work: fn(connection) {
      let assert Ok(_) =
        pog.query(
          "insert into \"character\".character_chat_member (channel_id, character_id, slot) values ($1, $2, 1)",
        )
        |> pog.parameter(pog.int(channel))
        |> pog.parameter(pog.int(joiner))
        |> pog.execute(connection)
        as "the joiner's row was added"
      Nil
    })
  let deleted = start_delete(cast:, character: last)
  waits_for_a_lock(cast:, what: "the delete to wait for the join")
  table_lock_support.release_lock(join)
  assert chat_store_support.outcome(started: deleted)
    == Answered(store.ForSelect(Deleted(CharacterDeleted)))
    as "the last member's character is deleted"
  assert chat_store_support.rows(store:)
    == [
      chat_store_support.Row(
        channel_id: channel,
        character_id: joiner,
        is_owner: True,
        is_moderator: False,
        is_muted: False,
      ),
    ]
    as "the joiner, told they joined, is in the channel and owns it"
  account_store_support.stop(store)
}

pub fn a_pass_to_a_character_being_deleted_is_answered_not_a_crash_test() -> Nil {
  use <- owned_test.run(60_000)
  // The test's gate, the pass's worker, the delete's worker and the test's own count take four
  // connections.
  let cast = chat_store_support.cast(pool_size: 4, characters: 2)
  let store = cast.store
  let owner = chat_store_support.nth(cast:, index: 0)
  let target = chat_store_support.nth(cast:, index: 1)
  let channel =
    chat_store_support.channel_of(store:, name: "Guild", members: [
      owner,
      target,
    ])
  chat_store_support.gate_member_updates(store:, character: owner)
  // The gate holds the pass after its first statement has read the target's row and before it
  // changes the owner's.
  let gate = chat_store_support.hold_gate(store:)
  let passed =
    chat_store_support.start_chat(
      store:,
      request: store.PassChatOwner(
        epoch: 0,
        character_id: store.character_id(owner),
        channel_id: channel,
        target: mail_store_support.name_of(store:, character_id: target),
      ),
    )
  waits_for_a_lock(cast:, what: "the pass to wait at the gate")
  let deleted = start_delete(cast:, character: target)
  // The delete either waits for the pass, which holds the channel, or goes through.
  event_wait.until("the delete to wait or to be through", fn() {
    load_wait_lock.waiting(pool: store.pool) >= 2
    || !chat_store_support.character_exists(store:, character: target)
  })
  table_lock_support.release_lock(gate)
  let pass = chat_store_support.outcome(started: passed)
  let done = case pass {
    Answered(store.ForChat(store.ChatPassed(..))) -> True
    _ -> False
  }
  assert done || pass == Answered(store.ForChat(ChatRefused(NotChatMember)))
    as "the pass is answered, done if it came first and not a member if the delete did"
  assert pass != WorkerEnded as "the pass's worker did not crash"
  assert chat_store_support.outcome(started: deleted)
    == Answered(store.ForSelect(Deleted(CharacterDeleted)))
    as "the target's character is deleted"
  assert chat_store_support.owners_of(store:, channel:) == [owner]
    as "the channel has one owner, the old one, whichever came first"
  assert list.length(chat_store_support.rows_of(store:, channel:)) == 1
    as "and the deleted character has no row"
  account_store_support.stop(store)
}

// Failure table: a request killed halfway, and a request that times out halfway

/// A request that is held in the middle of its transaction by a lock of the test's own, and the
/// state before it.
type Midway {
  Midway(
    cast: Cast,
    request: store.ChatRequest,
    lock: table_lock_support.Lock,
    rows: List(chat_store_support.Row),
    channels: List(chat_store_support.Channel),
  )
}

/// Sets up the request of the kind and holds it in the middle of its transaction, after it has
/// changed something a later statement of the same transaction waits behind:
/// - "join": a join that makes a new channel waits at the gate of the member insert, after the
///   channel row is made;
/// - "leave": the leave of the owner waits for the successor's row, which the pass of ownership
///   changes;
/// - "pass": the pass waits for the target's row, which its second statement changes, after the
///   first has cleared the owner's flag;
/// - "kick": the kick waits for the target's row, which it deletes.
fn held_midway(kind kind: String) -> Midway {
  // The test's lock, the request's worker and the test's own queries take three connections.
  let cast = chat_store_support.cast(pool_size: 3, characters: 2)
  let store = cast.store
  let owner = chat_store_support.nth(cast:, index: 0)
  let other = chat_store_support.nth(cast:, index: 1)
  let character = store.character_id(owner)
  let target = mail_store_support.name_of(store:, character_id: other)
  case kind {
    "join" -> {
      chat_store_support.gate_member_inserts(store:)
      let lock = chat_store_support.hold_gate(store:)
      Midway(
        cast:,
        request: store.JoinChatChannel(
          epoch: 0,
          character_id: character,
          name: "Guild",
          password: None,
          number: 0,
        ),
        lock:,
        rows: [],
        channels: [],
      )
    }
    _ -> {
      let channel =
        chat_store_support.channel_of(store:, name: "Guild", members: [
          owner,
          other,
        ])
      let request = case kind {
        "leave" ->
          store.LeaveChatChannel(
            epoch: 0,
            character_id: character,
            channel_id: channel,
          )
        "pass" ->
          store.PassChatOwner(
            epoch: 0,
            character_id: character,
            channel_id: channel,
            target:,
          )
        "kick" ->
          store.KickChatMember(
            epoch: 0,
            character_id: character,
            channel_id: channel,
            target:,
          )
        _ -> panic as { "an unknown kind of request: " <> kind }
      }
      Midway(
        cast:,
        request:,
        lock: chat_store_support.hold_member_row(
          store:,
          channel:,
          character: other,
        ),
        rows: chat_store_support.rows(store:),
        channels: chat_store_support.channels(store:),
      )
    }
  }
}

/// Returns once no session of the database is left in an open transaction doing nothing, as a
/// worker's connection would be if its transaction had not been rolled back.
fn no_transaction_is_left_open(cast cast: Cast) -> Nil {
  event_wait.until("no session to be left in a transaction", fn() {
    chat_store_support.open_transactions(store: cast.store) == 0
  })
}

pub fn a_request_killed_halfway_leaves_its_rows_as_they_were_test() -> Nil {
  use <- owned_test.run(60_000)
  list.each(["join", "leave", "pass", "kick"], fn(kind) {
    let held = held_midway(kind:)
    let store = held.cast.store
    let started = chat_store_support.start_chat(store:, request: held.request)
    waits_for_a_lock(
      cast: held.cast,
      what: "the " <> kind <> " to wait halfway",
    )
    process.kill(started.worker)
    assert chat_store_support.outcome(started:) == WorkerEnded
      as { "the " <> kind <> "'s worker ended before an answer" }
    table_lock_support.release_lock(held.lock)
    no_transaction_is_left_open(cast: held.cast)
    assert chat_store_support.rows(store:) == held.rows
      as { "the " <> kind <> " left no member row changed" }
    assert chat_store_support.channels(store:) == held.channels
      as { "the " <> kind <> " left no channel changed" }
    account_store_support.stop(store)
  })
}

pub fn a_join_a_pass_and_a_kick_that_time_out_halfway_change_nothing_test() -> Nil {
  use <- owned_test.run(60_000)
  // A leave that times out is `a_leave_that_times_out_halfway_rolls_back_test`.
  list.each(["join", "pass", "kick"], fn(kind) {
    let held = held_midway(kind:)
    let store = held.cast.store
    assert chat_store_support.ask_within(
        store:,
        request: held.request,
        within_ms: 2000,
      )
      == Unavailable
      as { "the " <> kind <> " that waited too long is unavailable" }
    table_lock_support.release_lock(held.lock)
    no_transaction_is_left_open(cast: held.cast)
    assert chat_store_support.rows(store:) == held.rows
      as { "the " <> kind <> " left no member row changed" }
    assert chat_store_support.channels(store:) == held.channels
      as { "the " <> kind <> " left no channel changed" }
    account_store_support.stop(store)
  })
}

pub fn every_chat_request_answers_unavailable_when_the_database_is_away_test() -> Nil {
  use <- owned_test.run(60_000)
  // With the database up the store answers every kind of chat request, so an unavailable answer
  // below means the database is away and not that the request is not handled.
  let live = chat_store_support.cast(pool_size: 1, characters: 1)
  let mine_live = chat_store_support.nth(cast: live, index: 0)
  assert chat_store_support.load(store: live.store, characters: [mine_live])
    == ChatMemberships([])
    as "the store answers a load with the database up"
  account_store_support.stop(live.store)
  let shared = database_support.shared()
  let database = database_support.new_database(on: shared)
  let assert Ok(away) =
    relay.refusing(to: relay.Target(
      host: shared.settings.tcp_host,
      port: shared.settings.port,
    ))
    as "a port with nothing listening"
  let config =
    database_support.config(
      for: shared.settings,
      database:,
      pool_name: process.new_name("account_pool"),
      pool_size: 1,
    )
    |> pog.host(away.host)
    |> pog.port(away.port)
    |> pog.queue_target(50)
    |> pog.queue_interval(100)
  let cut_off = account_store_support.start_store_on(config)
  let mine = store.character_id(1)
  let theirs = "Abe Cd"
  let requests = [
    #(
      "join",
      store.JoinChatChannel(
        epoch: 0,
        character_id: mine,
        name: "Guild",
        password: None,
        number: 0,
      ),
    ),
    #(
      "leave",
      store.LeaveChatChannel(epoch: 0, character_id: mine, channel_id: 1),
    ),
    #(
      "kick",
      store.KickChatMember(
        epoch: 0,
        character_id: mine,
        channel_id: 1,
        target: theirs,
      ),
    ),
    #(
      "pass owner",
      store.PassChatOwner(
        epoch: 0,
        character_id: mine,
        channel_id: 1,
        target: theirs,
      ),
    ),
    #(
      "set moderator",
      store.SetChatModerator(
        epoch: 0,
        character_id: mine,
        channel_id: 1,
        target: theirs,
        moderator: True,
      ),
    ),
    #(
      "set mute",
      store.SetChatMute(
        epoch: 0,
        character_id: mine,
        channel_id: 1,
        target: theirs,
        muted: True,
      ),
    ),
    #(
      "set password",
      store.SetChatPassword(
        epoch: 0,
        character_id: mine,
        channel_id: 1,
        password: None,
      ),
    ),
    #("load", store.LoadChatMemberships(character_ids: [mine])),
    #("list", store.ListChatMembers(channel_id: 1, asker: mine)),
    #(
      "settle",
      store.SettleChatChannels(character_ids: [mine], channel_ids: [1]),
    ),
  ]
  list.each(requests, fn(row) {
    assert account_store_support.ask(
        store: cut_off,
        request: store.Chat(request: row.1),
      )
      == Unavailable
      as { "a " <> row.0 <> " with the database away is unavailable" }
  })
  account_store_support.stop(cut_off)
}

// F. A change names its target and answers what must be told

pub fn a_target_is_found_by_name_whatever_its_case_test() -> Nil {
  use <- owned_test.run(60_000)
  // Migration 0005's index folds a name with ICU's `lower`, so the letters beyond A to Z are
  // folded too. No character here is in the world.
  let cast = chat_store_support.cast(pool_size: 1, characters: 3)
  let store = cast.store
  let owner = chat_store_support.nth(cast:, index: 0)
  let member = chat_store_support.nth(cast:, index: 1)
  let outsider = chat_store_support.nth(cast:, index: 2)
  let accented =
    character_support.insert(
      pool: store.pool,
      account: cast.account,
      name: "Émile Dü",
      class_id: 1,
      path: 2,
    )
  let channel =
    chat_store_support.channel_of(store:, name: "Crew", members: [
      owner,
      member,
      accented,
    ])
  let mute = fn(target) {
    chat_store_support.ask(
      store:,
      request: store.SetChatMute(
        epoch: 0,
        character_id: store.character_id(owner),
        channel_id: channel,
        target:,
        muted: True,
      ),
    )
  }
  let muted = fn(character) {
    chat_store_support.row_of(store:, channel:, character:).is_muted
  }
  let assert store.ChatMemberChanged(target:) = mute("aBE cD")
    as "another case names the member"
  assert target.character_id == store.character_id(member)
  assert muted(member)
  let assert store.ChatMemberChanged(target:) = mute("éMILE dÜ")
    as "a letter beyond A to Z folds as the database folds it"
  assert target.character_id == store.character_id(accented)
  assert muted(accented)
  let before = chat_store_support.rows(store:)
  list.each(
    [
      #(
        "a character outside the channel",
        mail_store_support.name_of(store:, character_id: outsider),
      ),
      #("a name nobody has", "Nob Ody"),
    ],
    fn(row) {
      assert mute(row.1) == ChatRefused(NotChatMember) as row.0
    },
  )
  assert chat_store_support.rows(store:) == before as "nothing changed"
  account_store_support.stop(store)
}

pub fn a_change_answers_what_must_be_told_test() -> Nil {
  use <- owned_test.run(60_000)
  let cast = chat_store_support.cast(pool_size: 1, characters: 4)
  let store = cast.store
  let owner = chat_store_support.nth(cast:, index: 0)
  let second = chat_store_support.nth(cast:, index: 1)
  let third = chat_store_support.nth(cast:, index: 2)
  let fourth = chat_store_support.nth(cast:, index: 3)
  let channel =
    chat_store_support.channel_of(store:, name: "Crew", members: [
      owner,
      second,
      third,
      fourth,
    ])
  let id = store.character_id
  let ask = fn(request) { chat_store_support.ask(store:, request:) }
  // The member with the stored spelling of its name, whatever spelling named it.
  let member = fn(character, name, owner, moderator, muted) {
    ChatMember(
      character_id: id(character),
      name:,
      is_owner: owner,
      is_moderator: moderator,
      is_muted: muted,
    )
  }
  assert ask(store.SetChatModerator(
      epoch: 0,
      character_id: id(owner),
      channel_id: channel,
      target: "abe cd",
      moderator: True,
    ))
    == store.ChatMemberChanged(member(second, "Abe Cd", False, True, False))
    as "a moderator made: the flags after the change"
  assert ask(store.SetChatMute(
      epoch: 0,
      character_id: id(owner),
      channel_id: channel,
      target: "ABE CD",
      muted: True,
    ))
    == store.ChatMemberChanged(member(second, "Abe Cd", False, True, True))
    as "muted, and still a moderator"
  assert ask(store.SetChatMute(
      epoch: 0,
      character_id: id(owner),
      channel_id: channel,
      target: "abe cd",
      muted: False,
    ))
    == store.ChatMemberChanged(member(second, "Abe Cd", False, True, False))
    as "unmuted"
  assert ask(store.SetChatModerator(
      epoch: 0,
      character_id: id(owner),
      channel_id: channel,
      target: "abe cd",
      moderator: False,
    ))
    == store.ChatMemberChanged(member(second, "Abe Cd", False, False, False))
    as "no moderator"
  // Both members of a pass: the new owner as it stands, and whether the old one is muted.
  let assert store.ChatMemberChanged(_) =
    ask(store.SetChatModerator(
      epoch: 0,
      character_id: id(owner),
      channel_id: channel,
      target: "cy dee",
      moderator: True,
    ))
    as "the third member is a moderator, to be made owner"
  assert ask(store.PassChatOwner(
      epoch: 0,
      character_id: id(owner),
      channel_id: channel,
      target: "cy dee",
    ))
    == store.ChatPassed(
      target: member(third, "Cy Dee", True, False, False),
      asker_muted: False,
    )
    as "a pass: the new owner is no moderator"
  // A kick of a member who is not the owner passes nothing on; the owner's does.
  assert ask(store.KickChatMember(
      epoch: 0,
      character_id: id(third),
      channel_id: channel,
      target: "di eff",
    ))
    == store.ChatKicked(
      target: member(fourth, "Di Eff", False, False, False),
      new_owner: None,
    )
    as "a plain member kicked"
  let assert store.ChatMemberChanged(_) =
    ask(store.SetChatModerator(
      epoch: 0,
      character_id: id(third),
      channel_id: channel,
      target: "abe cd",
      moderator: True,
    ))
    as "the second member is a moderator again"
  assert ask(store.KickChatMember(
      epoch: 0,
      character_id: id(second),
      channel_id: channel,
      target: "cy dee",
    ))
    == store.ChatKicked(
      target: member(third, "Cy Dee", True, False, False),
      new_owner: Some(member(second, "Abe Cd", True, False, False)),
    )
    as "the owner kicked: the moderator owns the channel"
  // A muted owner who passes ownership stays muted.
  chat_store_support.run(
    store:,
    sql: "update \"character\".character_chat_member set is_muted = true where is_owner",
  )
  assert ask(store.PassChatOwner(
      epoch: 0,
      character_id: id(second),
      channel_id: channel,
      target: "zed qu",
    ))
    == store.ChatPassed(
      target: member(owner, "Zed Qu", True, False, False),
      asker_muted: True,
    )
    as "the old owner's mute is answered"
  account_store_support.stop(store)
}

// G. The member list

pub fn the_member_list_joins_members_to_character_names_with_their_flags_test() -> Nil {
  use <- owned_test.run(60_000)
  let cast = chat_store_support.cast(pool_size: 1, characters: 3)
  let store = cast.store
  let owner = chat_store_support.nth(cast:, index: 0)
  let moderator = chat_store_support.nth(cast:, index: 1)
  let muted = chat_store_support.nth(cast:, index: 2)
  let channel =
    chat_store_support.channel_of(store:, name: "Guild", members: [
      owner,
      moderator,
      muted,
    ])
  assert chat_store_support.set_moderator(
      store:,
      asker: owner,
      channel:,
      target: moderator,
      moderator: True,
    )
    == ChatDone
    as "a moderator"
  assert chat_store_support.set_mute(
      store:,
      asker: owner,
      channel:,
      target: muted,
      muted: True,
    )
    == ChatDone
    as "a muted member"
  assert chat_store_support.list_members(store:, channel:, asker: owner)
    == ChatMembers([
      ChatMember(
        character_id: store.character_id(owner),
        name: "Zed Qu",
        is_owner: True,
        is_moderator: False,
        is_muted: False,
      ),
      ChatMember(
        character_id: store.character_id(moderator),
        name: "Abe Cd",
        is_owner: False,
        is_moderator: True,
        is_muted: False,
      ),
      ChatMember(
        character_id: store.character_id(muted),
        name: "Cy Dee",
        is_owner: False,
        is_moderator: False,
        is_muted: True,
      ),
    ])
    as "the members in the order they joined, with their names and the three flags"
  assert chat_store_support.list_members(
      store:,
      channel: no_channel,
      asker: owner,
    )
    == ChatMembers([])
    as "a channel that is not there has no members"
  account_store_support.stop(store)
}
