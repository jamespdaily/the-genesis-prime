//// The status of a character's friends: what a round sends, what a friend's 0x0597 and 0x03BF are
//// answered with, and when the round's timer runs.
//// The frames are read with the codecs of `opcode.0x3ca`, `opcode.0x3c6` and `opcode.0x3c0`; the
//// friend types are the client's 0 and 4 (`lua.FriendshipLib.CharacterFriendshipType`). The 5 s
//// round, the first delay and the two resend periods a who table waits are the server's guesses.

import character/character_take_support
import character/world_entry_support
import genesis_prime/character/character.{type State}
import genesis_prime/character/character_ask
import genesis_prime/character/character_out.{type Out}
import genesis_prime/character/character_rule
import genesis_prime/character/character_settings.{type Rules}
import genesis_prime/character/friendship/friend_status
import genesis_prime/character/friendship/friendship
import genesis_prime/character/intent/character as intent_character
import genesis_prime/character/message as character_message
import genesis_prime/character/residence/neighbours
import genesis_prime/data/message/character_info_request.{
  type CharacterInfoRequest,
}
import genesis_prime/data/message/client_request
import genesis_prime/data/message/friend_window_asked
import genesis_prime/data/message/friendship_level_changed
import genesis_prime/data/message/friendship_locations
import genesis_prime/data/message/friendship_locations_request.{
  FriendshipLocationsRequest,
}
import genesis_prime/data/message/friendship_online_changed
import genesis_prime/data/message/group_identity.{GroupIdentity}
import genesis_prime/data/message/neighbour_level
import genesis_prime/link/message as link_message
import genesis_prime/platform/socket/frame.{type Frame}
import genesis_prime/platform/store/store.{
  type CharacterInfo, type HeldFriendship,
}
import genesis_prime/platform/who_table.{type LookedUp, LookedUp}
import genesis_prime/shared/chat/who.{type WhoPlayer, WhoPlayer}
import gleam/dict.{type Dict}
import gleam/list
import gleam/option.{Some}
import gleam/result
import gleam/set.{type Set}
import qcheck
import support/account_friends_support
import support/character_info_support
import support/facts_support
import support/friendship_support
import support/who_support
import tools/owned_test

const now = 1_000_000_000_000

const realm = 3

/// The character that holds the friends.
const own = 1

/// A table old enough to have been told every player again.
const old = 200_000

fn friend(id: Int) -> HeldFriendship {
  friendship_support.entry(id: 100 + id, other: id, number: 0, note: "")
}

fn typed(id: Int, number: Int) -> HeldFriendship {
  friendship_support.entry(id: 100 + id, other: id, number:, note: "")
}

fn card(id: Int, level level: Int) -> CharacterInfo {
  store.CharacterInfo(
    ..character_info_support.row(
      character_id: id,
      name: "Friend",
      faction_id: 166,
      class_id: 1,
      path: 0,
      level:,
    ),
    last_saved_ms: 5,
  )
}

fn player(id: Int, level level: Int, zone zone: Int) -> WhoPlayer {
  WhoPlayer(
    ..who_support.player(character: id, name: "Friend"),
    level:,
    world_zone_id: zone,
  )
}

fn table(
  players: List(WhoPlayer),
  start start: Int,
  age age_ms: Int,
) -> Result(LookedUp(WhoPlayer), Nil) {
  Ok(LookedUp(..who_support.looked_up(players:), start:, age_ms:))
}

/// A table that holds `players`' rows and, kept from the asker, those of `hidden`.
fn hiding(
  players: List(WhoPlayer),
  hidden hidden: List(Int),
  age age_ms: Int,
) -> Result(LookedUp(WhoPlayer), Nil) {
  table(players, start: 1, age: age_ms)
  |> result.map(fn(found) { LookedUp(..found, hidden:) })
}

/// The 0x0597 the client's friend entry sends: the kind 2 of the types 0 and 4 (`opcode.0x597`).
fn entry_asks(id: Int) -> CharacterInfoRequest {
  character_info_support.request(kind: 2, realm:, character_id: id)
}

/// The friend 7, told online at level 10 by the answer to its 0x0597 from a row of no start the
/// later reads use.
fn told_online() -> friend_status.State {
  told(online: True)
}

fn told_offline() -> friend_status.State {
  told(online: False)
}

fn told(online online: Bool) -> friend_status.State {
  friend_status.presented(
    neighbours: [],
    state: friend_status.loaded(cards: [card(7, level: 10)]),
    held: [friend(7)],
    asked: entry_asks(7),
    row: card(7, level: 10),
    online:,
  )
}

/// What one frame of a round or an answer tells the client.
type News {
  Came(id: Int)
  Went(id: Int)
  Grew(id: Int, level: Int)
  Zones(friendship_ids: List(Int), world_zone_ids: List(Int))
}

fn news_of(frame: Frame) -> News {
  case frame.message_id {
    0x03CA -> {
      let assert Ok(sent) = friendship_online_changed.decode(frame.body)
      assert sent.realm_id == realm
      let days = character_info_support.days(word: sent.last_online_days)
      case days == 0.0 {
        True -> Came(sent.character_id)
        False -> {
          assert days <. 0.0 as "a friend that is offline has a time below 0"
          Went(sent.character_id)
        }
      }
    }
    0x03C6 -> {
      let assert Ok(sent) = friendship_level_changed.decode(frame.body)
      assert sent.realm_id == realm
      Grew(sent.character_id, sent.level)
    }
    0x03C0 -> {
      let assert Ok(sent) = friendship_locations.decode(frame.body)
      Zones(sent.friendship_ids, sent.world_zone_ids)
    }
    _ -> panic as "the friends' status writes 0x03CA, 0x03C6 and 0x03C0 only"
  }
}

fn news(effects: List(friend_status.Effect)) -> List(News) {
  list.map(effects, fn(effect) {
    let assert friend_status.Send(frame:) = effect
      as "a round and a 0x03BF only send"
    news_of(frame)
  })
}

fn round(
  state: friend_status.State,
  held: List(HeldFriendship),
  found: Result(LookedUp(WhoPlayer), Nil),
) -> #(friend_status.State, List(News)) {
  let #(state, effects) =
    friend_status.round(
      neighbours: [],
      state:,
      held:,
      found:,
      now_ms: now,
      realm_id: realm,
    )
  #(state, news(effects))
}

pub fn a_round_sends_only_what_differs_from_what_was_told_test() -> Nil {
  use <- owned_test.run(10_000)
  let here = table([player(7, level: 10, zone: 1)], start: 1, age: old)
  let gone = table([], start: 1, age: old)
  let held = [friend(7)]

  assert round(told_offline(), held, here).1 == [Came(7)]
  assert round(told_online(), held, gone).1 == [Went(7)]
  assert round(
      told_online(),
      held,
      table([player(7, level: 11, zone: 1)], start: 1, age: old),
    ).1
    == [Grew(7, 11)]
  assert round(told_online(), held, here).1 == []
  // Nothing told yet: the client has asked no 0x0597 that was answered.
  let loaded = friend_status.loaded(cards: [card(7, level: 9)])
  assert round(loaded, held, here).1 == []
  assert round(loaded, held, gone).1 == []

  // Each change is sent once.
  let #(came, _) = round(told_offline(), held, here)
  assert round(came, held, here).1 == []
  let #(went, _) = round(told_online(), held, gone)
  assert round(went, held, gone).1 == []

  // A rival (3) and an ignore (1) show no status; a friend that is a rival too (4) does.
  assert round(told_offline(), [typed(7, 3)], here).1 == []
  assert round(told_offline(), [typed(7, 1)], here).1 == []
  assert round(told_offline(), [typed(7, 4)], here).1 == [Came(7)]

  // The friend that went takes the time it went as its last time.
  let #(_, answer) =
    friend_status.informed(
      state: went,
      asked: entry_asks(7),
      found: gone,
      now_ms: now + 60_000,
    )
  let assert friend_status.Answered(row:, online: False) = answer
  assert row.last_saved_ms == now

  // A removed entry is told nothing, and the same friend added again is told nothing until the
  // client has asked about it.
  let #(removed, effects) =
    friend_status.held_changed(
      neighbours: [],
      state: told_offline(),
      own:,
      held: [],
    )
  assert effects == []
  assert round(removed, [], here).1 == []
  let #(added, _) =
    friend_status.held_changed(neighbours: [], state: removed, own:, held:)
  assert round(added, held, here).1 == []

  // A second login: the new one enters before the old one ends, so the row never leaves.
  let #(seen, _) = round(told_online(), held, here)
  assert round(seen, held, here).1 == []
  // The old one ends first: offline, then online.
  let #(ended, sent) = round(seen, held, table([], start: 1, age: 1000))
  assert sent == [Went(7)]
  assert round(ended, held, here).1 == [Came(7)]
}

pub fn a_missing_row_is_offline_only_from_an_old_enough_table_or_one_that_held_it_test() -> Nil {
  use <- owned_test.run(10_000)
  let held = [friend(7)]
  let here = table([player(7, level: 10, zone: 1)], start: 1, age: 1000)
  assert friend_status.table_wait_ms() == 120_000

  // A young table that never held the row.
  assert round(told_online(), held, table([], start: 1, age: 1000)).1 == []
  // A young table that held the row and no longer does.
  let #(seen, _) = round(told_online(), held, here)
  assert round(seen, held, table([], start: 1, age: 1001)).1 == [Went(7)]
  // 120 s: every player still in the world has told the table again.
  assert round(told_online(), held, table([], start: 1, age: 119_999)).1 == []
  assert round(told_online(), held, table([], start: 1, age: 120_000)).1
    == [Went(7)]

  // The table restarts with the friend online: its row comes back and nothing is sent.
  let #(restarted, sent) = round(seen, held, table([], start: 2, age: 0))
  assert sent == []
  let #(waiting, sent) = round(restarted, held, table([], start: 2, age: 5000))
  assert sent == []
  assert round(
      waiting,
      held,
      table([player(7, level: 10, zone: 1)], start: 2, age: 30_000),
    ).1
    == []

  // A table that is gone changes nothing.
  let #(kept, sent) = round(seen, held, Error(Nil))
  assert sent == []
  assert round(kept, held, here).1 == []
}

pub fn a_hidden_friend_is_offline_at_once_test() -> Nil {
  use <- owned_test.run(10_000)
  let held = [friend(7)]
  let here = table([player(7, level: 10, zone: 1)], start: 1, age: 1000)
  // A table too young to say that a missing row is offline: the row is there, so it is.
  let hidden = hiding([], hidden: [7], age: 1000)

  let #(went, sent) = round(told_online(), held, hidden)
  assert sent == [Went(7)] as "told online"
  assert round(went, held, hidden).1 == [] as "once"
  assert round(told_offline(), held, hidden).1 == [] as "told offline"
  assert round(friend_status.loaded(cards: [card(7, level: 9)]), held, hidden).1
    == []
    as "nothing told"
  assert round(went, held, here).1 == [Came(7)] as "shown again"

  // The row gone after: nothing more is sent, and the friend's info is offline with no lookup.
  let gone = table([], start: 1, age: 1000)
  assert round(went, held, gone).1 == []
  let #(never_shown, _) =
    round(friend_status.loaded(cards: [card(7, level: 9)]), held, hidden)
  let assert #(_, friend_status.Answered(online: False, ..)) =
    friend_status.informed(
      state: never_shown,
      asked: entry_asks(7),
      found: gone,
      now_ms: now,
    )

  // The zones of the asked friends leave a hidden one out.
  let #(_, effects) =
    friend_status.locations(
      state: told_online(),
      asked: [#(107, 7), #(108, 8)],
      found: hiding([player(8, level: 1, zone: 6)], hidden: [7], age: 1000),
      now_ms: now,
    )
  assert news(effects) == [Zones([108], [6])]

  // A held card answers offline, at the card's time when the client was told offline already
  // or nothing, and at this time when it was told online.
  let ask = fn(state) {
    friend_status.informed(
      state:,
      asked: entry_asks(7),
      found: hidden,
      now_ms: now,
    ).1
  }
  assert ask(friend_status.loaded(cards: [card(7, level: 9)]))
    == friend_status.Answered(row: card(7, level: 9), online: False)
  assert ask(told_online())
    == friend_status.Answered(
      row: store.CharacterInfo(..card(7, level: 10), last_saved_ms: now),
      online: False,
    )
  let assert friend_status.Answered(row:, online: False) = ask(went)
  assert row.last_saved_ms == now as "the card took the time the friend went"

  // A neighbour reads as a friend does: its window is told to ask again.
  let neighbour =
    neighbours.Neighbour(
      character_id: 7,
      name: "Friend",
      level: neighbour_level.Roommate,
    )
  let told =
    friend_status.presented(
      neighbours: [neighbour],
      state: friend_status.loaded(cards: [card(7, level: 10)]),
      held: [],
      asked: character_info_support.request(kind: 4, realm:, character_id: 7),
      row: card(7, level: 10),
      online: True,
    )
  let #(_, effects) =
    friend_status.round(
      neighbours: [neighbour],
      state: told,
      held: [],
      found: hidden,
      now_ms: now,
      realm_id: realm,
    )
  let assert [friend_status.Send(frame:)] = effects
  assert frame.message_id == 0x0519
}

pub fn the_presence_lookup_follows_the_who_row_test() -> Nil {
  use <- owned_test.run(10_000)
  let here = player(7, level: 10, zone: 1)
  [
    #("hidden in a young table", hiding([], hidden: [7], age: 0), True, False),
    #("hidden in an old table", hiding([], hidden: [7], age: old), True, False),
    #("no row, 120 s", hiding([], hidden: [], age: 120_000), True, False),
    #("no row, 119 s", hiding([], hidden: [], age: 119_000), True, True),
    #("no row, 119 s, gone", hiding([], hidden: [], age: 119_000), False, False),
    #("a shown row", hiding([here], hidden: [], age: old), True, True),
    #("a shown row, gone", hiding([here], hidden: [], age: old), False, False),
    #("no table", Error(Nil), True, True),
    #("no table, gone", Error(Nil), False, False),
  ]
  |> list.each(fn(row) {
    let #(what, found, connected, online) = row
    assert friend_status.presence_online(found:, connected:) == online as what
  })
}

pub fn a_friends_info_is_answered_from_the_table_or_the_card_test() -> Nil {
  use <- owned_test.run(10_000)
  let held = [friend(7)]
  let loaded = friend_status.loaded(cards: [card(7, level: 9)])
  let here = table([player(7, level: 10, zone: 1)], start: 1, age: old)
  let ask = fn(state, found) {
    friend_status.informed(state:, asked: entry_asks(7), found:, now_ms: now)
  }

  // A row in the table: online, with the row's level.
  let #(online, answer) = ask(loaded, here)
  assert answer
    == friend_status.Answered(
      row: store.CharacterInfo(..card(7, level: 10), last_saved_ms: now),
      online: True,
    )
  // No row and a table too young to say: the registry says, for the card.
  assert ask(loaded, table([], start: 1, age: 1000)).1
    == friend_status.Lookup(row: card(7, level: 9))
  // No row in an old table: offline, with the card.
  let #(offline, answer) = ask(loaded, table([], start: 1, age: old))
  assert answer == friend_status.Answered(row: card(7, level: 9), online: False)
  // No row in the young table that held it: offline, at the time the row was read.
  let assert #(_, friend_status.Answered(online: False, ..)) =
    ask(online, table([], start: 1, age: 1000))
  // Nothing held of the friend: the store reads it.
  assert ask(friend_status.loaded(cards: []), table([], start: 1, age: old)).1
    == friend_status.Unread
  // A table that is gone: the registry says for the card, or the store reads.
  assert ask(loaded, Error(Nil)).1
    == friend_status.Lookup(row: card(7, level: 9))
  assert ask(friend_status.loaded(cards: []), Error(Nil)).1
    == friend_status.Unread

  // What the first answer says is what the client was told.
  assert round(online, held, here).1 == []
  assert round(
      online,
      held,
      table([player(7, level: 11, zone: 1)], start: 1, age: old),
    ).1
    == [Grew(7, 11)]
  assert round(offline, held, here).1 == [Came(7)]
  // The friend comes back between the 0x03CA and the client's 0x0597.
  let #(went, sent) = round(told_online(), held, table([], start: 1, age: old))
  assert sent == [Went(7)]
  let assert #(_, friend_status.Answered(online: True, ..)) = ask(went, here)

  // The kind 4 of a housing neighbour (`opcode.0x597.kinds`) is answered alike, but the friend's
  // entry in the window did not ask, so the next round still tells it.
  let neighbour_asks =
    character_info_support.request(kind: 4, realm:, character_id: 7)
  let #(looked_up, answer) =
    friend_status.informed(
      state: told_offline(),
      asked: neighbour_asks,
      found: here,
      now_ms: now,
    )
  let assert friend_status.Answered(online: True, ..) = answer
  assert round(looked_up, held, here).1 == [Came(7)]
  let presented =
    friend_status.presented(
      neighbours: [],
      state: told_offline(),
      held:,
      asked: neighbour_asks,
      row: card(7, level: 10),
      online: True,
    )
  assert round(presented, held, here).1 == [Came(7)]

  // In the character: a friend's 0x0597 reads the table, a rival's and an ignore's the store.
  let #(state, rules) = friendship_support.a_player()
  let asked = entry_asks(7)
  let informed = fn(number) {
    character_info_support.informed(
      state: friendship_support.holding(state:, entries: [typed(7, number)]),
      rules:,
      asked:,
      own_realm: realm,
    )
  }
  let #(_, outs) = informed(0)
  assert outs
    == [
      character_out.ReadFriends(
        named: who_table.Characters(ids: [7]),
        reading: friend_status.ForInfo(asked:),
      ),
    ]
  list.each([1, 3], fn(number) {
    let #(after, outs) = informed(number)
    let assert [character_out.Ask(request: store.Info(..), ..)] = outs
    let assert Some(character_ask.Informing(..)) = after.asking
  })
  // The read of the friend's row is answered with a 0x0599: online is 0 days.
  let #(holding, _) = informed(0)
  let #(_, outs) =
    read(
      holding,
      rules,
      friend_status.ForInfo(asked:),
      table([player(7, level: 12, zone: 1)], start: 1, age: old),
    )
  let assert [answer] = character_info_support.written_answers(outs:)
  assert answer.level == 12
  assert character_info_support.days_of(answer:) == 0.0
}

/// The character's step on the who table's rows the host read for `reading`.
fn read(
  state: State,
  rules: Rules,
  reading: friend_status.Reading,
  found: Result(LookedUp(WhoPlayer), Nil),
) -> #(State, List(Out)) {
  stepped(state, rules, character_message.FriendsRead(reading:, found:))
}

fn stepped(
  state: State,
  rules: Rules,
  message: character_message.Message,
) -> #(State, List(Out)) {
  character_rule.step(state:, rules:, now: world_entry_support.now(), message:)
}

/// The outs of the friends' status among these: the timer's starts and the table's reads.
fn friend_outs(outs: List(Out)) -> List(Out) {
  list.filter(outs, fn(out) {
    case out {
      character_out.StartsFriendRound(..) | character_out.ReadFriends(..) ->
        True
      _ -> False
    }
  })
}

pub fn the_friend_round_runs_only_while_there_are_friends_test() -> Nil {
  use <- owned_test.run(10_000)
  // The first round's delay is the character's id over one period.
  assert friend_status.first_delay_ms(own: 1) == 2
  assert friend_status.first_delay_ms(own: 4999) == 5000
  assert friend_status.first_delay_ms(own: 5000) == 1
  assert friend_status.round_ms == 5000

  let held = [friend(7)]
  let read_round =
    friend_status.Read(character_ids: [7], reading: friend_status.ForRound)
  let none = friend_status.loaded(cards: [])

  // No friend, no timer.
  let #(idle, effects) =
    friend_status.entered(neighbours: [], state: none, own:, held: [typed(8, 3)])
  assert effects == []
  assert friend_status.fired(neighbours: [], state: idle, held: [typed(8, 3)]).1
    == []

  // The first friend added starts it, a second does not start another.
  let #(running, effects) =
    friend_status.held_changed(neighbours: [], state: idle, own:, held:)
  assert effects == [friend_status.Start(after_ms: 2)]
  assert friend_status.held_changed(neighbours: [], state: running, own:, held: [
      friend(7),
      friend(8),
    ]).1
    == []
  let #(running, effects) =
    friend_status.fired(neighbours: [], state: running, held:)
  assert effects == [friend_status.Start(after_ms: 5000), read_round]

  // The last friend removed: the timer fires once more and no other starts.
  let #(removed, effects) =
    friend_status.held_changed(neighbours: [], state: running, own:, held: [])
  assert effects == []
  let #(stopped, effects) =
    friend_status.fired(neighbours: [], state: removed, held: [])
  assert effects == []
  assert friend_status.held_changed(neighbours: [], state: stopped, own:, held:).1
    == [friend_status.Start(after_ms: 2)]

  // A map change leaves the world and enters it: what was told is kept.
  let left = friend_status.left(state: told_online())
  assert friend_status.fired(neighbours: [], state: left, held:).1 == []
  assert friend_status.held_changed(neighbours: [], state: left, own:, held:).1
    == []
  let #(entered, effects) =
    friend_status.entered(neighbours: [], state: left, own:, held:)
  assert effects == [friend_status.Start(after_ms: 2)]
  assert round(entered, held, table([], start: 1, age: old)).1 == [Went(7)]
  // A camp ends the character: the next one was told nothing.
  let next = friend_status.loaded(cards: [card(7, level: 10)])
  assert round(next, held, table([], start: 1, age: old)).1 == []

  // The character: the round starts when it is in the world, stops while its stay is paused and
  // starts again when the stay goes on.
  let #(state, rules) = friendship_support.a_player()
  let number = friendship_support.own_number(state:)
  let first =
    character_out.StartsFriendRound(after_ms: friend_status.first_delay_ms(
      own: number,
    ))
  let fired = character_message.Timer(timer: character_message.FriendRoundTimer)
  let state = friendship_support.holding(state:, entries: held)
  let #(state, outs) = stepped(state, rules, character_message.FriendsEntered)
  assert friend_outs(outs) == [first]
  let #(state, outs) = stepped(state, rules, fired)
  assert friend_outs(outs)
    == [
      character_out.StartsFriendRound(after_ms: 5000),
      character_out.ReadFriends(
        named: who_table.Characters(ids: [7]),
        reading: friend_status.ForRound,
      ),
    ]
  let ending =
    character_settings.Rules(
      ..rules,
      ending_by_ms: Some(world_entry_support.now().monotonic_ms),
    )
  assert friend_outs(stepped(state, ending, fired).1) == []
    as "a round of a connection that is ending reads nothing"
  let #(paused, _) = stepped(state, rules, character_message.Pause)
  assert friend_outs(stepped(paused, rules, fired).1) == []
  let #(_, outs) = stepped(paused, rules, character_message.Resume)
  assert friend_outs(outs) == [first]

  // The first friend the store adds starts the round of a character that had none.
  let #(alone, rules) = friendship_support.a_player()
  let #(alone, outs) = stepped(alone, rules, character_message.FriendsEntered)
  assert friend_outs(outs) == []
  let adding =
    character.State(
      ..alone,
      asking: Some(
        character_ask.Listing(change: friendship.Add(
          request: friendship.Request(
            name: "Friend",
            mark: friendship.Friend,
            note: "",
            own_realm: realm,
          ),
          other: store.character_id(number: 7),
        )),
      ),
    )
  let #(added, outs) =
    friendship_support.answered(
      state: adding,
      rules:,
      answer: store.FriendshipSaved(friendship_id: friendship_support.first_id),
    )
  assert friend_outs(outs) == [first]
  let #(_, outs) = stepped(added, rules, fired)
  assert list.length(friend_outs(outs)) == 2
}

pub fn friend_locations_test() -> Nil {
  use <- owned_test.run(10_000)
  let held = [
    friend(7),
    typed(8, 4),
    friend(9),
    friend(10),
    typed(11, 3),
    typed(12, 1),
  ]
  // The client names a character friend by its identity (`opcode.0x3bf`). 99 is no entry of the
  // player's, and 7 of another realm is another character.
  let here = fn(id) { GroupIdentity(realm_id: realm, character_id: id) }
  let asked =
    friend_status.asked_friends(held:, own_realm: realm, identities: [
      here(7),
      here(8),
      here(9),
      here(10),
      here(11),
      here(12),
      here(99),
      GroupIdentity(realm_id: realm + 1, character_id: 7),
    ])
  assert asked == [#(107, 7), #(108, 8), #(109, 9), #(110, 10)]
  // 9 is in no zone and 10 has no row.
  let found =
    table(
      [
        player(7, level: 1, zone: 5),
        player(8, level: 1, zone: 6),
        player(9, level: 1, zone: 0),
        player(11, level: 1, zone: 7),
        player(12, level: 1, zone: 8),
      ],
      start: 1,
      age: old,
    )
  let loaded = friend_status.loaded(cards: [])
  let #(_, effects) =
    friend_status.locations(state: loaded, asked:, found:, now_ms: now)
  assert news(effects) == [Zones([107, 108], [5, 6])]
  let #(_, effects) =
    friend_status.locations(
      state: loaded,
      asked:,
      found: Error(Nil),
      now_ms: now,
    )
  assert news(effects) == [Zones([], [])]

  // The character reads the rows of the identities alone: the ids the 0x03BF also names are
  // account friendships', which the server does not hold, also when one equals the friendship id
  // of an entry (107).
  let #(state, rules) = friendship_support.a_player()
  let state = friendship_support.holding(state:, entries: held)
  let #(_, outs) =
    stepped(
      state,
      rules,
      character_take_support.forwarded(
        intent: intent_character.AfterUnit(
          client_request.FriendWindow(
            asked: friend_window_asked.FriendshipLocationsRequest(
              message: FriendshipLocationsRequest(
                identities: [
                  GroupIdentity(realm_id: rules.realm_id, character_id: 8),
                ],
                account_friendship_ids: [107],
              ),
            ),
          ),
        ),
        facts: facts_support.none(),
      ),
    )
  // The forwarded message is settled ahead of the read, so the link holds nothing back.
  assert outs
    == [
      character_out.ToLink(link_message.Settled(seq: 1, frames: [])),
      character_out.ReadFriends(
        named: who_table.Characters(ids: [8]),
        reading: friend_status.ForLocations(asked: [#(108, 8)], accounts: []),
      ),
    ]

  // The id of an account friendship the player holds goes with the read, to be read by its
  // account once the character friends' rows are answered.
  let account_friend = account_friends_support.friend(number: 1)
  let #(state, _) =
    account_friends_support.holding(
      state:,
      rules:,
      friends: [account_friend],
      invites: [],
    )
  let #(_, outs) =
    account_friends_support.asked(
      state:,
      rules:,
      asked: friend_window_asked.FriendshipLocationsRequest(
        message: FriendshipLocationsRequest(
          identities: [
            GroupIdentity(realm_id: rules.realm_id, character_id: 8),
          ],
          account_friendship_ids: [account_friend.friendship_id],
        ),
      ),
    )
  let store.AccountId(account) = account_friend.account_id
  assert list.filter(outs, fn(out) {
      case out {
        character_out.ReadFriends(..) -> True
        _ -> False
      }
    })
    == [
      character_out.ReadFriends(
        named: who_table.Characters(ids: [8]),
        reading: friend_status.ForLocations(asked: [#(108, 8)], accounts: [
          #(account_friend.friendship_id, account),
        ]),
      ),
    ]
}

/// What happens to the world, to the list and between the server and the client, one at a time.
type Step {
  Enters(Int)
  Leaves(Int)
  Grows(Int)
  Adds(Int)
  Removes(Int)
  Retypes(Int)
  Looks(Int)
  Answers
  Rounds
  Restarts
  Loses
  Resends(Int)
  Waits(Int)
  Hides(Int)
  Shows(Int)
}

/// The world the server reads, the list of the player and what its client shows of each friend.
type Model {
  Model(
    online: Set(Int),
    levels: Dict(Int, Int),
    /// The start of the who table and the time it began, or `Error(Nil)` while there is none.
    table: Result(#(Int, Int), Nil),
    /// The players a table younger than its wait has been told of.
    resent: Set(Int),
    starts: Int,
    now: Int,
    held: List(HeldFriendship),
    state: friend_status.State,
    /// Whether the client shows each friend online, and at what level.
    view: Dict(Int, #(Bool, Int)),
    /// The 0x0597 the client has sent that are not answered yet.
    pending: List(Int),
    /// The players that hide from this one.
    hidden: Set(Int),
  )
}

fn a_step() -> qcheck.Generator(Step) {
  let friend_step = fn(make: fn(Int) -> Step) {
    qcheck.map(qcheck.bounded_int(from: 2, to: 4), make)
  }
  qcheck.from_generators(friend_step(Enters), [
    friend_step(Leaves),
    friend_step(Grows),
    friend_step(Adds),
    friend_step(Removes),
    friend_step(Retypes),
    friend_step(Looks),
    friend_step(Resends),
    friend_step(Hides),
    friend_step(Shows),
    qcheck.return(Answers),
    qcheck.return(Answers),
    qcheck.return(Rounds),
    qcheck.return(Rounds),
    qcheck.return(Restarts),
    qcheck.return(Loses),
    qcheck.map(qcheck.bounded_int(from: 1, to: 200_000), Waits),
  ])
}

fn start_model() -> Model {
  let ids = [2, 3, 4]
  Model(
    online: set.new(),
    levels: dict.from_list(list.map(ids, fn(id) { #(id, 1) })),
    table: Ok(#(0, now - old)),
    resent: set.new(),
    starts: 1,
    now:,
    held: list.map(ids, friend),
    state: friend_status.loaded(cards: list.map(ids, card(_, level: 1))),
    view: dict.new(),
    pending: ids,
    hidden: set.new(),
  )
}

fn level_of(model: Model, id: Int) -> Int {
  let assert Ok(level) = dict.get(model.levels, id)
  level
}

/// Whether the list holds an entry of the client's type 0 or 4 about the character, read here
/// from the entries so the model does not rest on the rule it checks.
fn listed_in(held: List(HeldFriendship), id: Int) -> Bool {
  list.any(held, fn(entry) {
    entry.other_character_id == id
    && { entry.friendship_type == 0 || entry.friendship_type == 4 }
  })
}

fn is_listed(model: Model, id: Int) -> Bool {
  listed_in(model.held, id)
}

/// The rows a read of these characters gives.
fn rows_of(model: Model, ids: List(Int)) -> Result(LookedUp(WhoPlayer), Nil) {
  use #(start, began) <- result.try(model.table)
  let age_ms = model.now - began
  let #(hidden, shown) =
    list.filter(ids, fn(id) {
      let told =
        age_ms >= friend_status.table_wait_ms()
        || set.contains(model.resent, id)
      set.contains(model.online, id) && told
    })
    |> list.partition(set.contains(model.hidden, _))
  let players =
    list.map(shown, fn(id) { player(id, level: level_of(model, id), zone: 1) })
  Ok(LookedUp(..who_support.looked_up(players:), hidden:, start:, age_ms:))
}

/// Whether the player is shown this friend: in the world and not hidden from it.
fn shown_online(model: Model, id: Int) -> Bool {
  set.contains(model.online, id) && !set.contains(model.hidden, id)
}

fn relisted(model: Model, held: List(HeldFriendship)) -> Model {
  let #(state, _) =
    friend_status.held_changed(neighbours: [], state: model.state, own:, held:)
  let listed = listed_in(held, _)
  Model(
    ..model,
    held:,
    state:,
    view: dict.filter(model.view, fn(id, _) { listed(id) }),
    pending: list.filter(model.pending, listed),
  )
}

fn asks(model: Model, id: Int) -> Model {
  case is_listed(model, id) && !list.contains(model.pending, id) {
    True -> Model(..model, pending: list.append(model.pending, [id]))
    False -> model
  }
}

/// The oldest 0x0597 is answered, as the character answers it.
fn answered_one(model: Model) -> Model {
  case model.pending {
    [] -> model
    [id, ..pending] -> {
      let model = Model(..model, pending:)
      let #(state, answer) =
        friend_status.informed(
          state: model.state,
          asked: entry_asks(id),
          found: rows_of(model, [id]),
          now_ms: model.now,
        )
      let online = shown_online(model, id)
      let presence = fn(row: CharacterInfo) {
        let state =
          friend_status.presented(
            neighbours: [],
            state:,
            held: model.held,
            asked: entry_asks(id),
            row:,
            online:,
          )
        Model(
          ..model,
          state:,
          view: dict.insert(model.view, id, #(online, row.level)),
        )
      }
      case answer {
        friend_status.Answered(row:, online:) ->
          Model(
            ..model,
            state:,
            view: dict.insert(model.view, id, #(online, row.level)),
          )
        friend_status.Lookup(row:) -> presence(row)
        friend_status.Unread -> presence(card(id, level: level_of(model, id)))
      }
    }
  }
}

/// The client takes one frame of a round: it asks about a friend that came.
fn taken(model: Model, sent: News) -> Model {
  let shown = fn(id) {
    let assert Ok(shown) = dict.get(model.view, id)
      as "news is sent only about a friend the client was answered about"
    shown
  }
  let show = fn(id, value) {
    Model(..model, view: dict.insert(model.view, id, value))
  }
  case sent {
    Came(id) -> asks(show(id, #(True, shown(id).1)), id)
    Went(id) -> show(id, #(False, shown(id).1))
    Grew(id, level) -> show(id, #(shown(id).0, level))
    Zones(..) -> panic as "a round sends no zones"
  }
}

fn rounded(model: Model) -> Model {
  let ids =
    list.map(model.held, fn(entry) { entry.other_character_id })
    |> list.filter(is_listed(model, _))
  let #(state, effects) =
    friend_status.round(
      neighbours: [],
      state: model.state,
      held: model.held,
      found: rows_of(model, ids),
      now_ms: model.now,
      realm_id: realm,
    )
  list.fold(news(effects), Model(..model, state:), taken)
}

fn applied(model: Model, step: Step) -> Model {
  case step {
    Enters(id) ->
      case set.contains(model.online, id) {
        True -> model
        False ->
          Model(
            ..model,
            online: set.insert(model.online, id),
            resent: case model.table {
              Ok(..) -> set.insert(model.resent, id)
              Error(Nil) -> model.resent
            },
          )
      }
    Leaves(id) ->
      Model(
        ..model,
        online: set.delete(model.online, id),
        resent: set.delete(model.resent, id),
      )
    Grows(id) ->
      case set.contains(model.online, id) {
        False -> model
        True ->
          Model(
            ..model,
            levels: dict.insert(model.levels, id, level_of(model, id) + 1),
          )
      }
    Adds(id) ->
      case list.any(model.held, fn(entry) { entry.other_character_id == id }) {
        True -> model
        False ->
          asks(relisted(model, list.append(model.held, [friend(id)])), id)
      }
    Removes(id) ->
      relisted(
        model,
        list.filter(model.held, fn(entry) { entry.other_character_id != id }),
      )
    Retypes(id) ->
      asks(
        relisted(
          model,
          list.map(model.held, fn(entry) {
            case entry.other_character_id == id, entry.friendship_type {
              True, 0 -> typed(id, 3)
              True, _ -> friend(id)
              False, _ -> entry
            }
          }),
        ),
        id,
      )
    Looks(id) -> asks(model, id)
    Answers -> answered_one(model)
    Rounds -> rounded(model)
    Restarts ->
      Model(
        ..model,
        table: Ok(#(model.starts, model.now)),
        starts: model.starts + 1,
        resent: set.new(),
      )
    Loses -> Model(..model, table: Error(Nil), resent: set.new())
    Resends(id) ->
      case set.contains(model.online, id), model.table {
        True, Ok(..) -> Model(..model, resent: set.insert(model.resent, id))
        True, Error(Nil) | False, _ -> model
      }
    Waits(ms) -> Model(..model, now: model.now + ms)
    Hides(id) -> Model(..model, hidden: set.insert(model.hidden, id))
    Shows(id) -> Model(..model, hidden: set.delete(model.hidden, id))
  }
}

fn drained(model: Model) -> Model {
  case model.pending {
    [] -> model
    _ -> drained(answered_one(model))
  }
}

/// A table is there and has been told every player again, every 0x0597 is answered and a round
/// has run.
fn quiet(model: Model) -> Model {
  let model = case model.table {
    Ok(..) -> model
    Error(Nil) -> applied(model, Restarts)
  }
  applied(model, Waits(friend_status.table_wait_ms()))
  |> drained
  |> rounded
  |> drained
  |> rounded
}

pub fn what_the_client_was_told_equals_the_table_after_a_quiet_round_test() -> Nil {
  use <- owned_test.run(60_000)
  qcheck.run(
    qcheck.default_config() |> qcheck.with_test_count(500),
    qcheck.list_from(a_step()),
    fn(steps) {
      let model = quiet(list.fold(steps, start_model(), applied))
      list.each([2, 3, 4], fn(id) {
        case is_listed(model, id) {
          False -> Nil
          True -> {
            let assert Ok(#(online, level)) = dict.get(model.view, id)
              as "the client asks about every friend and is answered"
            assert online == shown_online(model, id)
              as "the client shows the friend online when it is and does not hide"
            case online {
              True -> {
                assert level == level_of(model, id)
                  as "the client shows the level of a friend online"
              }
              False -> Nil
            }
          }
        }
      })
    },
  )
}
