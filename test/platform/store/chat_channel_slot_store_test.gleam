//// A custom channel member's saved number, the member list's cut and the fence on the channel
//// writes, on the real store against a migrated database of the test's own. Expected values come
//// from these places.
//// - `client-facts.toml` "0x140407990": the client tries a wanted number other than 0 first, and
////   numbers a Custom channel's command from 1 to 99.
//// - `priv/migrations/0092_chat_channel.sql`: a leaving owner passes the channel to a moderator,
////   else to the member who joined first.
//// - `store.chat_member_list_limit`: the members one list carries, so that its frame stays
////   within what the client reads.

import genesis_prime/platform/store/store.{
  type ChatMembership, ChatJoined, ChatLeft, ChatMember, ChatMembers,
  ChatMemberships, ChatSettled, ChatStale, ForGuilds,
}
import gleam/erlang/process
import gleam/int
import gleam/list
import gleam/option.{None, Some}
import load/load_wait_lock
import platform/store/account_store_support.{type Store}
import pog
import support/chat_store_support.{type Cast, Answered}
import support/event_wait
import support/mail_store_support
import support/number_support
import support/table_lock_support
import tools/owned_test
import tools/pad_characters

fn join_wanting(
  cast cast: Cast,
  character character_id: Int,
  name name: String,
  number number: Int,
) -> ChatMembership {
  let assert ChatJoined(membership:) =
    chat_store_support.ask(
      store: cast.store,
      request: join_request(character: character_id, name:, epoch: 0, number:),
    )
    as "the join is taken"
  membership
}

fn join_request(
  character character_id: Int,
  name name: String,
  epoch epoch: Int,
  number number: Int,
) -> store.ChatRequest {
  store.JoinChatChannel(
    epoch:,
    character_id: store.character_id(character_id),
    name:,
    password: None,
    number:,
  )
}

/// The channel and number of each place the store loads for the character.
fn numbers_of(
  cast cast: Cast,
  character character_id: Int,
) -> List(#(Int, Int)) {
  let assert ChatMemberships(memberships:) =
    chat_store_support.load(store: cast.store, characters: [character_id])
    as "the places are loaded"
  list.map(memberships, fn(one) { #(one.channel_id, one.number) })
}

pub fn a_join_takes_the_wanted_number_or_the_lowest_free_one_test() -> Nil {
  use <- owned_test.run(60_000)
  let cast = chat_store_support.cast(pool_size: 2, characters: 1)
  let character = chat_store_support.first(cast:)
  // The channel's name, the number the join asks for and the number the member gets, in order
  // on one character, so each row finds the places the rows before it took.
  [
    #("None wanted", 0, 1),
    #("Free", 5, 5),
    #("Taken", 5, 2),
    #("Zero", 0, 3),
    #("Past the last", 100, 4),
  ]
  |> list.each(fn(row) {
    let #(name, wanted, number) = row
    let got = join_wanting(cast:, character:, name:, number: wanted).number
    assert #(name, got) == #(name, number)
  })
  assert list.map(numbers_of(cast:, character:), fn(place) { place.1 })
    == [1, 5, 2, 3, 4]
  account_store_support.stop(cast.store)
}

pub fn a_member_keeps_its_number_when_it_leaves_a_lower_one_test() -> Nil {
  use <- owned_test.run(60_000)
  let cast = chat_store_support.cast(pool_size: 2, characters: 1)
  let character = chat_store_support.first(cast:)
  let first = join_wanting(cast:, character:, name: "One", number: 0)
  let second = join_wanting(cast:, character:, name: "Two", number: 0)
  assert #(first.number, second.number) == #(1, 2)
  let assert ChatLeft(..) =
    chat_store_support.leave(
      store: cast.store,
      character:,
      channel: first.channel_id,
    )
    as "the leave is taken"
  assert numbers_of(cast:, character:) == [#(second.channel_id, 2)]
  let third = join_wanting(cast:, character:, name: "Three", number: 0)
  assert third.number == 1
  account_store_support.stop(cast.store)
}

/// How many characters `crowd` puts between the channel's first and last members.
const crowded = 1000

/// A channel of 1,002 members: `owner` joined first, then `crowded` characters `insert_pads`
/// makes, in their numbers' order, then `last`. The channel's id.
fn crowd(cast cast: Cast, owner owner: Int, last last: Int) -> Int {
  let store = cast.store
  let channel =
    chat_store_support.joined(store:, character: owner, name: "Crowd")
  chat_store_support.set_joined_at(
    store:,
    channel: channel.channel_id,
    character: owner,
    at: "2000-01-01 00:00:00+00",
  )
  chat_store_support.insert_pads(store:, account: cast.account, count: crowded)
  chat_store_support.run(
    store:,
    sql: "insert into \"character\".character_chat_member (channel_id, character_id, slot, joined_at) select "
      <> int.to_string(channel.channel_id)
      <> ", character_id, 1, timestamptz '2001-01-01 00:00:00+00' + "
      <> pad_characters.number_sql
      <> " * interval '1 millisecond' from character where name like 'Pad %'",
  )
  let _joined =
    chat_store_support.joined(store:, character: last, name: "Crowd")
  assert list.length(chat_store_support.rows(store:)) == crowded + 2
  channel.channel_id
}

pub fn a_long_member_list_is_cut_and_keeps_the_asker_test() -> Nil {
  use <- owned_test.run(60_000)
  let cast = chat_store_support.cast(pool_size: 2, characters: 3)
  let owner = chat_store_support.nth(cast:, index: 0)
  let last = chat_store_support.nth(cast:, index: 1)
  let outsider = chat_store_support.nth(cast:, index: 2)
  let channel = crowd(cast:, owner:, last:)

  // The first 1,000 by when they joined are the owner and the pads 1 to 999; the asker
  // joined last and is listed after them, and pad 1,000 is left out.
  let assert ChatMembers(members:) =
    chat_store_support.list_members(store: cast.store, channel:, asker: last)
    as "the list is read"
  let pads =
    number_support.counting(from: 1, count: store.chat_member_list_limit - 1)
    |> list.map(pad_characters.name)
  assert list.map(members, fn(member) { member.name })
    == list.flatten([["Zed Qu"], pads, ["Abe Cd"]])

  // One who is no member of the channel is told no names.
  assert chat_store_support.list_members(
      store: cast.store,
      channel:,
      asker: outsider,
    )
    == ChatMembers(members: [])
  account_store_support.stop(cast.store)
}

pub fn an_owners_leave_finds_a_new_owner_past_the_list_cut_test() -> Nil {
  use <- owned_test.run(60_000)
  let cast = chat_store_support.cast(pool_size: 2, characters: 2)
  let owner = chat_store_support.nth(cast:, index: 0)
  let moderator = chat_store_support.nth(cast:, index: 1)
  let channel = crowd(cast:, owner:, last: moderator)
  chat_store_support.run(
    store: cast.store,
    sql: "update \"character\".character_chat_member set is_moderator = true where character_id = "
      <> int.to_string(moderator),
  )

  assert chat_store_support.leave(store: cast.store, character: owner, channel:)
    == ChatLeft(
      new_owner: Some(ChatMember(
        character_id: store.character_id(moderator),
        name: "Abe Cd",
        is_owner: True,
        is_moderator: False,
        is_muted: False,
      )),
    )
  account_store_support.stop(cast.store)
}

/// Returns once `count` statements wait for a lock, and fails when the request ended first.
fn waits_unanswered(
  cast cast: Cast,
  started started: chat_store_support.Started,
  count count: Int,
) -> Nil {
  event_wait.until("the request to end or to wait for a lock", fn() {
    !process.is_alive(started.worker)
    || load_wait_lock.waiting(pool: cast.store.pool) >= count
  })
  assert process.is_alive(started.worker)
    as "the request waits and has not answered"
}

pub fn a_settle_waits_for_a_join_in_progress_and_reads_it_test() -> Nil {
  use <- owned_test.run(60_000)
  // The test's lock, the join's and the settle's workers and the test's own queries take four
  // connections.
  let cast = chat_store_support.cast(pool_size: 4, characters: 1)
  let character = chat_store_support.first(cast:)
  let lock =
    table_lock_support.hold_open(pool: cast.store.pool, work: fn(connection) {
      let assert Ok(_) =
        pog.query("select 1 from character where character_id = $1 for update")
        |> pog.parameter(pog.int(character))
        |> pog.execute(connection)
        as "the character's row was locked"
      Nil
    })
  let join =
    chat_store_support.start_chat(
      store: cast.store,
      request: join_request(character:, name: "Held", epoch: 0, number: 0),
    )
  event_wait.until("the join to wait for the character's row", fn() {
    load_wait_lock.waiting(pool: cast.store.pool) >= 1
  })
  let settle =
    chat_store_support.start_chat(
      store: cast.store,
      request: store.SettleChatChannels(
        character_ids: [store.character_id(character)],
        channel_ids: [],
      ),
    )
  waits_unanswered(cast:, started: settle, count: 2)
  table_lock_support.release_lock(lock)

  let assert Answered(store.ForChat(ChatJoined(membership:))) =
    chat_store_support.outcome(started: join)
    as "the join is taken"
  assert chat_store_support.outcome(started: settle)
    == Answered(
      store.ForChat(
        ChatSettled(epoch: 1, memberships: [membership], owners: []),
      ),
    )
  account_store_support.stop(cast.store)
}

/// Raises the writer epoch of the channels service, or of the guilds service for a write of the
/// channels that must still be taken.
fn raise_writer_epoch(store store: Store, channels channels: Bool) -> Nil {
  case channels {
    True -> {
      let assert ChatSettled(epoch: 1, ..) =
        chat_store_support.ask(
          store:,
          request: store.SettleChatChannels(character_ids: [], channel_ids: []),
        )
        as "the settle is taken"
      Nil
    }
    False -> {
      let assert ForGuilds(store.GuildsSettled(..)) =
        account_store_support.ask(
          store:,
          request: store.Guilds(store.SettleGuilds(characters: [])),
        )
        as "the guild settle is taken"
      Nil
    }
  }
}

/// The five changes of a channel, each on a channel of its own made before the epoch is raised,
/// with the epoch from before it.
fn changes_before_the_raise(
  settle settle: String,
  refused refused: Bool,
) -> Nil {
  let cast = chat_store_support.cast(pool_size: 2, characters: 2)
  let store = cast.store
  let owner = chat_store_support.nth(cast:, index: 0)
  let other = chat_store_support.nth(cast:, index: 1)
  let asker = store.character_id(owner)
  let target = mail_store_support.name_of(store:, character_id: other)
  let changes = [
    #("Kick", fn(channel_id) {
      store.KickChatMember(epoch: 0, character_id: asker, channel_id:, target:)
    }),
    #("Pass", fn(channel_id) {
      store.PassChatOwner(epoch: 0, character_id: asker, channel_id:, target:)
    }),
    #("Moderator", fn(channel_id) {
      store.SetChatModerator(
        epoch: 0,
        character_id: asker,
        channel_id:,
        target:,
        moderator: True,
      )
    }),
    #("Mute", fn(channel_id) {
      store.SetChatMute(
        epoch: 0,
        character_id: asker,
        channel_id:,
        target:,
        muted: True,
      )
    }),
    #("Password", fn(channel_id) {
      store.SetChatPassword(
        epoch: 0,
        character_id: asker,
        channel_id:,
        password: Some("pw"),
      )
    }),
  ]
  let made =
    list.map(changes, fn(change) {
      let #(name, request) = change
      let channel_id =
        chat_store_support.channel_of(store:, name:, members: [owner, other])
      #(name, request(channel_id))
    })
  raise_writer_epoch(store:, channels: refused)
  list.each(made, fn(one) {
    let #(name, request) = one
    let rows = chat_store_support.rows(store:)
    let channels = chat_store_support.channels(store:)
    let answer = chat_store_support.ask(store:, request:)
    let unchanged =
      chat_store_support.rows(store:) == rows
      && chat_store_support.channels(store:) == channels
    assert #(settle, name, answer == ChatStale, unchanged)
      == #(settle, name, refused, refused)
  })
  account_store_support.stop(store)
}

pub fn a_channel_write_with_an_old_epoch_changes_nothing_test() -> Nil {
  use <- owned_test.run(60_000)
  // What raises a writer epoch before the writes, and whether those writes, which name the
  // epoch from before it, are refused.
  [#("channels settle", True), #("guild settle", False)]
  |> list.each(fn(row) {
    let #(settle, refused) = row
    let cast = chat_store_support.cast(pool_size: 2, characters: 2)
    let store = cast.store
    let holder = chat_store_support.nth(cast:, index: 0)
    let other = chat_store_support.nth(cast:, index: 1)
    let held =
      chat_store_support.joined(store:, character: holder, name: "Held")
    raise_writer_epoch(store:, channels: refused)
    let before = chat_store_support.rows(store:)

    let join =
      chat_store_support.join(
        store:,
        character: other,
        name: "Held",
        password: None,
      )
    let leave =
      chat_store_support.leave(
        store:,
        character: holder,
        channel: held.channel_id,
      )
    case refused {
      True -> {
        assert #(settle, join, leave) == #(settle, ChatStale, ChatStale)
        assert chat_store_support.rows(store:) == before
      }
      False -> {
        let assert ChatJoined(..) = join as settle
        let assert ChatLeft(..) = leave as settle
        assert list.map(chat_store_support.rows(store:), fn(member) {
            member.character_id
          })
          == [other]
      }
    }
    account_store_support.stop(store)
    changes_before_the_raise(settle:, refused:)
  })
}
