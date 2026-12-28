//// The status of a character's account friends, through the character's rule: what a round sends,
//// what a 0x03BF of account friendship ids is answered with, the private note and the account
//// whisper.
////
//// Expected values come from these places.
//// - `0x1405dcee0.offline`: a friend comes online by 0x03B1 with 0.0 and then 0x0399, and goes
////   offline by 0x03B1 below 0 alone.
//// - `opcode.0x399`, `opcode.0x39a`, `opcode.0x39c`, `opcode.0x3aa`, `opcode.0x3ad`,
////   `opcode.0x3b2`, `opcode.0x3a3.adds`: what each message changes of a friend the client holds.
//// - `opcode.0x3bf`, `opcode.0x3a4`: the zones.
//// - `opcode.0x39d`, `opcode.0x3ae`, `0x1403e0b60.account_rules`: the private note.
//// - `opcode.0x1d4.account`, `opcode.0x1c8`, `opcode.0x1d9`, `0x140402f20`: the account whisper.
//// - The 5 s round, the first one after 1 ms, the two resend periods a who table waits, the
////   ordinary whisper for a sender the receiver's client does not know and the result 5 for a
////   note on a friend not held are the server's guesses.

import genesis_prime/character/character.{type State}
import genesis_prime/character/character_ask
import genesis_prime/character/character_rule.{
  type Out, type Rules, ReadFriends, StartsAccountRound, ToLink,
}
import genesis_prime/character/chat/chat
import genesis_prime/character/friendship/account_status
import genesis_prime/character/friendship/friend_status
import genesis_prime/character/message as character_message
import genesis_prime/data/message/account_display_name
import genesis_prime/data/message/account_friend_character.{
  type AccountFriendCharacter, AccountFriendCharacter,
}
import genesis_prime/data/message/account_friend_character_offline
import genesis_prime/data/message/account_friend_characters_online
import genesis_prime/data/message/account_friend_last_online
import genesis_prime/data/message/account_friend_level_changed
import genesis_prime/data/message/account_friend_private_note
import genesis_prime/data/message/account_friend_private_note_set.{
  AccountFriendPrivateNoteSet,
}
import genesis_prime/data/message/account_friend_zone.{AccountFriendZone}
import genesis_prime/data/message/account_friend_zones
import genesis_prime/data/message/account_presence
import genesis_prime/data/message/account_public_note
import genesis_prime/data/message/bit_stream
import genesis_prime/data/message/chat_line
import genesis_prime/data/message/friend_window_asked
import genesis_prime/data/message/friendship_locations
import genesis_prime/data/message/friendship_locations_request.{
  FriendshipLocationsRequest,
}
import genesis_prime/data/message/friendship_presence.{
  type FriendshipPresence, Available, Away, Busy,
}
import genesis_prime/data/message/group_identity.{GroupIdentity}
import genesis_prime/data/message/send_whisper.{SendWhisper}
import genesis_prime/data/message/whisper_failed
import genesis_prime/link/message as link_message
import genesis_prime/platform/socket/frame.{type Frame}
import genesis_prime/platform/step/step.{ConnectionId}
import genesis_prime/platform/store/store
import genesis_prime/platform/who_table.{type LookedUp, LookedUp}
import genesis_prime/shared/chat/chat_channel.{type ChannelType}
import genesis_prime/shared/chat/chat_tell.{AutoReply, Line, Speaker}
import genesis_prime/shared/chat/who.{type WhoPlayer, WhoPlayer}
import gleam/dict.{type Dict}
import gleam/int
import gleam/list
import gleam/option.{Some}
import gleam/result
import gleam/string
import qcheck
import support/account_friends_support as support
import support/character_rule_driver_support as driver
import support/chat_support
import support/friendship_support
import support/own_status_support
import support/who_support
import tools/owned_test

/// A table old enough to have been told every player again.
const old = 200_000

/// A table just made.
const young = 1000

/// What the who table holds of one account friend.
type Row {
  Row(
    character: Int,
    level: Int,
    presence: FriendshipPresence,
    nickname: String,
    note: String,
    zone: Int,
  )
}

type Seen {
  Absent
  Hidden
  Here(row: Row)
}

/// The `number`th account friend of `support.friend`: its account and its name.
fn account(number: Int) -> Int {
  let store.AccountId(id) = support.friend(number:).account_id
  id
}

fn name_of(number: Int) -> String {
  support.friend(number:).name
}

fn friendship_of(number: Int) -> Int {
  support.friend(number:).friendship_id
}

/// The row of the friend's first character, whose nickname and note are those of the list, so
/// that nothing but what a test changes differs.
fn row(number: Int) -> Row {
  Row(
    character: 100 * number + 1,
    level: 10,
    presence: Available,
    nickname: name_of(number),
    note: "note",
    zone: 1,
  )
}

fn character_name_of(character: Int) -> String {
  "Char " <> string.repeat("x", character % 100) <> int.to_string(character)
}

fn player(number: Int, row: Row) -> WhoPlayer {
  WhoPlayer(
    ..who_support.player(
      character: row.character,
      name: character_name_of(row.character),
    ),
    level: row.level,
    world_zone_id: row.zone,
    account_id: account(number),
    nickname: row.nickname,
    public_note: row.note,
    presence: row.presence,
  )
}

/// The read of the accounts of the friends `seen` names, from a table of the start `start`.
fn table(
  seen: List(#(Int, Seen)),
  start start: Int,
  age age_ms: Int,
) -> Result(LookedUp(WhoPlayer), Nil) {
  let players =
    list.filter_map(seen, fn(each) {
      case each.1 {
        Here(row) -> Ok(player(each.0, row))
        Absent | Hidden -> Error(Nil)
      }
    })
  let hidden =
    list.filter_map(seen, fn(each) {
      case each.1 {
        Hidden -> Ok(account(each.0))
        Absent | Here(..) -> Error(Nil)
      }
    })
  Ok(LookedUp(players:, hidden:, start:, age_ms:))
}

/// What one frame of the account friends' status tells the client.
type News {
  LastOnline(account: Int, online: Bool)
  Online(
    account: Int,
    presence: FriendshipPresence,
    characters: List(AccountFriendCharacter),
  )
  Offline(account: Int, character: Int)
  Level(account: Int, character: Int, level: Int)
  StateChanged(account: Int, presence: FriendshipPresence)
  Name(account: Int, name: String)
  Note(account: Int, note: String)
}

fn news_of(frame: Frame) -> News {
  case frame.message_id {
    0x03B1 -> {
      let assert Ok(sent) = account_friend_last_online.decode(frame.body)
      let days = float32_of(sent.days_since_online)
      case days == 0.0 {
        True -> LastOnline(sent.account_id, online: True)
        False -> {
          // One second in days, as a 32-bit float holds it.
          assert days <=. -0.999 /. 86_400.0
            as "a friend that is offline was last online at least a second ago"
          LastOnline(sent.account_id, online: False)
        }
      }
    }
    0x0399 -> {
      let assert Ok(sent) = account_friend_characters_online.decode(frame.body)
      Online(sent.account_id, sent.presence, sent.characters)
    }
    0x039A -> {
      let assert Ok(sent) = account_friend_character_offline.decode(frame.body)
      Offline(sent.account_id, sent.character_id)
    }
    0x03B2 -> {
      let assert Ok(sent) = account_friend_level_changed.decode(frame.body)
      Level(sent.account_id, sent.character_id, sent.level)
    }
    0x03AA -> {
      let assert Ok(sent) = account_presence.decode(frame.body)
      StateChanged(sent.account_id, sent.presence)
    }
    0x039C -> {
      let assert Ok(sent) = account_display_name.decode(frame.body)
      Name(sent.account_id, sent.name)
    }
    0x03AD -> {
      let assert Ok(sent) = account_public_note.decode(frame.body)
      Note(sent.account_id, sent.note)
    }
    id ->
      panic as {
        "the account friends' round wrote the message " <> int.to_string(id)
      }
  }
}

fn float32_of(bits: Int) -> Float {
  let assert <<value:float-size(32)>> = <<bits:size(32)>> as "a finite number"
  value
}

fn news(outs: List(Out)) -> List(News) {
  list.map(support.frames(outs:), news_of)
}

/// The character the news of `number`'s coming names.
fn shown(rules: Rules, number: Int, row: Row) -> AccountFriendCharacter {
  let player = player(number, row)
  AccountFriendCharacter(
    name: player.name,
    realm_id: rules.realm_id,
    character_id: player.character_id,
    class_id: player.class_id,
    race_id: player.race_id,
    path_id: player.path,
    level: player.level,
    world_zone_id: player.world_zone_id,
    faction_id: player.faction_id,
  )
}

fn came(rules: Rules, number: Int, row: Row) -> List(News) {
  [
    LastOnline(account(number), online: True),
    Online(account(number), row.presence, [shown(rules, number, row)]),
  ]
}

/// A character in the world whose entry read these account friends, and what that read wrote
/// and started.
fn holding(numbers: List(Int)) -> #(State, Rules, List(Out)) {
  let #(state, rules) = support.a_player()
  let #(state, _) =
    support.step(
      state: state,
      rules:,
      message: character_message.FriendsEntered,
    )
  let #(state, outs) =
    support.holding(
      state:,
      rules:,
      friends: list.map(numbers, fn(number) { support.friend(number:) }),
      invites: [],
    )
  #(state, rules, outs)
}

fn fire(state: State, rules: Rules) -> #(State, List(Out)) {
  support.step(
    state: state,
    rules:,
    message: character_message.Timer(character_message.AccountRoundTimer),
  )
}

fn round(
  state: State,
  rules: Rules,
  found: Result(LookedUp(WhoPlayer), Nil),
) -> #(State, List(News)) {
  let #(state, outs) =
    support.step(
      state: state,
      rules:,
      message: character_message.FriendsRead(
        reading: friend_status.ForAccountRound,
        found:,
      ),
    )
  #(state, news(outs))
}

fn starts(outs: List(Out)) -> List(Int) {
  list.filter_map(outs, fn(out) {
    case out {
      StartsAccountRound(after_ms:) -> Ok(after_ms)
      _ -> Error(Nil)
    }
  })
}

fn reads(outs: List(Out)) -> List(who_table.Named) {
  list.filter_map(outs, fn(out) {
    case out {
      ReadFriends(named:, ..) -> Ok(named)
      _ -> Error(Nil)
    }
  })
}

pub fn an_account_friend_comes_and_goes_test() -> Nil {
  use <- owned_test.run(20_000)
  let #(state, rules, _) = holding([1])
  let here = table([#(1, Here(row(1)))], start: 1, age: old)
  let gone = table([#(1, Absent)], start: 1, age: old)

  // Online: 0x03B1 with 0.0, then 0x0399.
  let #(online, sent) = round(state, rules, here)
  assert sent == came(rules, 1, row(1))
  // Offline: 0x03B1 alone.
  let #(_, sent) = round(online, rules, gone)
  assert sent == [LastOnline(account(1), online: False)]
  // Offline and online again on the same character inside one round: nothing.
  assert round(online, rules, here).1 == []

  // A friend never read is not offline by a young table, and a table that is gone changes
  // nothing.
  assert round(state, rules, table([#(1, Absent)], start: 1, age: young)).1
    == []
  assert round(online, rules, Error(Nil)).1 == []
  // A table restarted, with no row told again yet, keeps what the client was told.
  assert round(online, rules, table([#(1, Absent)], start: 2, age: young)).1
    == []
  // The table that held the row and lost it: offline, however young.
  let #(_, sent) =
    round(online, rules, table([#(1, Absent)], start: 1, age: young))
  assert sent == [LastOnline(account(1), online: False)]

  // Hidden from the player: offline at once, told once; then shown again.
  let hidden = table([#(1, Hidden)], start: 2, age: young)
  let #(hid, sent) = round(online, rules, hidden)
  assert sent == [LastOnline(account(1), online: False)]
  let #(hid, sent) = round(hid, rules, hidden)
  assert sent == []
  assert round(hid, rules, here).1 == came(rules, 1, row(1))
  // Hidden before the client was ever told it is online: nothing.
  assert round(state, rules, hidden).1 == []
}

pub fn a_change_of_an_account_friend_is_told_once_test() -> Nil {
  use <- owned_test.run(20_000)
  let #(state, rules, _) = holding([1, 2])
  let both = fn(first: Row) {
    table([#(1, Here(first)), #(2, Here(row(2)))], start: 1, age: old)
  }
  let #(online, _) = round(state, rules, both(row(1)))
  let id = account(1)
  let other = Row(..row(1), character: 102)
  [
    #("level", Row(..row(1), level: 11), [Level(id, 101, 11)]),
    #("state", Row(..row(1), presence: Away), [StateChanged(id, Away)]),
    #("nickname", Row(..row(1), nickname: "Nick"), [Name(id, "Nick")]),
    #("no nickname", Row(..row(1), nickname: ""), [
      Name(id, character_name_of(101)),
    ]),
    #("public note", Row(..row(1), note: "new"), [Note(id, "new")]),
    #("zone", Row(..row(1), zone: 2), []),
    #("another character with a nickname", other, [
      Offline(id, 101),
      Online(id, Available, [shown(rules, 1, other)]),
    ]),
    #("another character with none", Row(..other, nickname: ""), [
      Offline(id, 101),
      Online(id, Available, [shown(rules, 1, other)]),
      Name(id, character_name_of(102)),
    ]),
    #("nothing", row(1), []),
  ]
  |> list.each(fn(each) {
    let #(what, changed, expected) = each
    let #(after, sent) = round(online, rules, both(changed))
    assert sent == expected as what
    assert round(after, rules, both(changed)).1 == [] as { what <> ", again" }
  })

  // A path alone has no message.
  let pathed =
    result.map(both(row(1)), fn(found) {
      LookedUp(
        ..found,
        players: list.map(found.players, fn(player) {
          WhoPlayer(..player, path: 2)
        }),
      )
    })
  assert round(online, rules, pathed).1 == []

  // A map change keeps what the client was told.
  let #(paused, _) =
    support.step(state: online, rules:, message: character_message.Pause)
  let #(resumed, _) =
    support.step(state: paused, rules:, message: character_message.Resume)
  assert round(resumed, rules, both(row(1))).1 == []
}

pub fn the_account_round_runs_only_with_account_friends_test() -> Nil {
  use <- owned_test.run(20_000)
  // None: no start, and a timer that fires reads nothing.
  let #(none, rules, outs) = holding([])
  assert starts(outs) == []
  let #(_, outs) = fire(none, rules)
  assert starts(outs) == [] && reads(outs) == []

  // The first one added by a tell starts the rounds.
  let #(asking, _) = support.told(state: none, rules:)
  let #(state, outs) =
    support.answered(
      state: asking,
      rules:,
      answer: store.AccountFriendsListed(
        friends: [support.friend(number: 1)],
        invites: [],
      ),
    )
  assert starts(outs) == [account_status.first_delay_ms]
  let #(state, outs) = fire(state, rules)
  assert starts(outs) == [friend_status.round_ms]
  assert reads(outs) == [who_table.Accounts(ids: [account(1)])]
  // A friend added while online reads as offline in the list, and the next round says online.
  let #(_, sent) =
    round(state, rules, table([#(1, Here(row(1)))], start: 1, age: old))
  assert sent == came(rules, 1, row(1))

  // Paused: the timer's firing does nothing; resumed: the rounds go on.
  let #(paused, _) =
    support.step(state: state, rules:, message: character_message.Pause)
  let #(_, outs) = fire(paused, rules)
  assert starts(outs) == [] && reads(outs) == []
  let #(_, outs) =
    support.step(state: paused, rules:, message: character_message.Resume)
  assert starts(outs) == [account_status.first_delay_ms]

  // The last one removed: nothing is read, and nothing is sent for it by a read that was out.
  let #(asking, _) = support.told(state:, rules:)
  let #(removed, _) =
    support.answered(
      state: asking,
      rules:,
      answer: store.AccountFriendsListed(friends: [], invites: []),
    )
  let #(_, outs) = fire(removed, rules)
  assert starts(outs) == [] && reads(outs) == []
  assert round(removed, rules, table([#(1, Here(row(1)))], start: 1, age: old)).1
    == []
  // Removed by the player's own write: forgotten before the list is read again.
  let #(asking, _) =
    support.asked(state:, rules:, asked: support.remove(friendship_of(1)))
  let #(removed, _) =
    support.answered(
      state: asking,
      rules:,
      answer: store.AccountFriendRemoved(other_names: []),
    )
  let #(removed, _) =
    support.outcome(
      state: removed,
      rules:,
      outcome: character_ask.NoAnswerInTime,
    )
  assert round(removed, rules, table([#(1, Here(row(1)))], start: 1, age: old)).1
    == []

  // A camp: the stay's timers end with it, and the rule left starts and reads nothing.
  let #(status, _) =
    account_status.listed(state: account_status.new(), friends: [
      support.friend(number: 1),
    ])
  let #(status, _) = account_status.entered(state: status)
  let #(_, effects) = account_status.fired(state: account_status.left(status))
  assert effects == []
}

/// The client's view of one account friend, as the messages change it.
type View {
  View(
    online: Bool,
    presence: FriendshipPresence,
    characters: Dict(Int, #(String, Int)),
    name: String,
    note: String,
  )
}

fn listed_view(number: Int) -> View {
  // What 0x03A3 gives: offline, Invisible, no character (`opcode.0x3a3.adds`).
  View(
    online: False,
    presence: friendship_presence.Invisible,
    characters: dict.new(),
    name: name_of(number),
    note: "note",
  )
}

/// The client's handling of one message (`0x1405dcee0.offline`, `opcode.0x399`).
fn applied(views: Dict(Int, View), news: News) -> Dict(Int, View) {
  let change = fn(account, with: fn(View) -> View) {
    let assert Ok(view) = dict.get(views, account)
      as "a message names a friend the client holds"
    dict.insert(views, account, with(view))
  }
  case news {
    LastOnline(account, online: True) ->
      change(account, fn(view) { View(..view, online: True) })
    LastOnline(account, online: False) ->
      change(account, fn(view) {
        View(
          ..view,
          online: False,
          presence: friendship_presence.Invisible,
          characters: dict.new(),
        )
      })
    Online(account, presence, characters) ->
      change(account, fn(view) {
        View(
          ..view,
          presence:,
          characters: list.fold(characters, view.characters, fn(held, each) {
            dict.insert(held, each.character_id, #(each.name, each.level))
          }),
        )
      })
    Offline(account, character) ->
      change(account, fn(view) {
        View(..view, characters: dict.delete(view.characters, character))
      })
    Level(account, character, level) ->
      change(account, fn(view) {
        let assert Ok(#(name, _)) = dict.get(view.characters, character)
          as "a level names a character the client holds"
        View(
          ..view,
          characters: dict.insert(view.characters, character, #(name, level)),
        )
      })
    StateChanged(account, presence) ->
      change(account, fn(view) { View(..view, presence:) })
    Name(account, name) -> change(account, fn(view) { View(..view, name:) })
    Note(account, note) -> change(account, fn(view) { View(..view, note:) })
  }
}

fn seen_generator() -> qcheck.Generator(Seen) {
  qcheck.from_generators(qcheck.return(Absent), [
    qcheck.return(Hidden),
    qcheck.map2(
      qcheck.tuple3(
        qcheck.bounded_int(1, 2),
        qcheck.bounded_int(10, 11),
        qcheck.from_generators(qcheck.return(Available), [
          qcheck.return(Away),
          qcheck.return(Busy),
        ]),
      ),
      qcheck.tuple2(
        qcheck.from_generators(qcheck.return(""), [qcheck.return("Nick")]),
        qcheck.from_generators(qcheck.return("note"), [qcheck.return("")]),
      ),
      fn(who, texts) {
        Here(Row(
          character: who.0,
          level: who.1,
          presence: who.2,
          nickname: texts.0,
          note: texts.1,
          zone: 1,
        ))
      },
    ),
  ])
}

pub fn what_the_client_was_told_of_account_friends_equals_the_table_test() -> Nil {
  use <- owned_test.run(60_000)
  let numbers = [1, 2, 3]
  let rounds =
    qcheck.generic_list(
      elements_from: qcheck.tuple3(
        seen_generator(),
        seen_generator(),
        seen_generator(),
      ),
      length_from: qcheck.bounded_int(1, 6),
    )
  let #(start, rules, _) = holding(numbers)
  qcheck.run(
    qcheck.default_config() |> qcheck.with_test_count(100),
    rounds,
    fn(drawn) {
      // Character numbers are each friend's own.
      let seen =
        list.map(drawn, fn(round) {
          list.map([#(1, round.0), #(2, round.1), #(3, round.2)], fn(each) {
            case each.1 {
              Here(row) -> #(
                each.0,
                Here(Row(..row, character: 100 * each.0 + row.character)),
              )
              Absent | Hidden -> each
            }
          })
        })
      let assert Ok(last) = list.last(seen)
      let views =
        dict.from_list(
          list.map(numbers, fn(number) {
            #(account(number), listed_view(number))
          }),
        )
      // Every drawn read, then the last one again: a quiet round.
      let #(state, views) =
        list.fold(seen, #(start, views), fn(held, read) {
          let #(state, views) = held
          let #(state, sent) =
            round(state, rules, table(read, start: 1, age: old))
          #(state, list.fold(sent, views, applied))
        })
      let #(_, sent) = round(state, rules, table(last, start: 1, age: old))
      assert sent == [] as "a quiet round sends nothing"
      list.each(last, fn(each) {
        let #(number, seen) = each
        let assert Ok(view) = dict.get(views, account(number))
        case seen {
          Absent | Hidden -> {
            assert !view.online || view == listed_view(number)
            assert dict.is_empty(view.characters)
          }
          Here(row) -> {
            let name = character_name_of(row.character)
            assert view
              == View(
                online: True,
                presence: row.presence,
                characters: dict.from_list([
                  #(row.character, #(name, row.level)),
                ]),
                name: case row.nickname {
                  "" -> name
                  nickname -> nickname
                },
                note: row.note,
              )
          }
        }
      })
    },
  )
}

/// The step on the client's 0x03BF of these character identities and account friendship ids.
fn located(
  state: State,
  rules: Rules,
  characters characters: List(Int),
  accounts accounts: List(Int),
) -> #(State, List(Out)) {
  support.asked(
    state:,
    rules:,
    asked: friend_window_asked.FriendshipLocationsRequest(
      message: FriendshipLocationsRequest(
        identities: list.map(characters, fn(id) {
          GroupIdentity(realm_id: rules.realm_id, character_id: id)
        }),
        account_friendship_ids: accounts,
      ),
    ),
  )
}

/// The state after the read the outs ask was answered with `found`, and what that step wrote.
fn answered_read(
  state: State,
  rules: Rules,
  outs: List(Out),
  found: Result(LookedUp(WhoPlayer), Nil),
) -> #(State, List(Out)) {
  let assert [reading] =
    list.filter_map(outs, fn(out) {
      case out {
        ReadFriends(reading:, ..) -> Ok(reading)
        _ -> Error(Nil)
      }
    })
    as "one read is asked"
  support.step(
    state: state,
    rules:,
    message: character_message.FriendsRead(reading:, found:),
  )
}

fn zones_of(outs: List(Out)) -> List(account_friend_zone.AccountFriendZone) {
  let assert [frame] =
    list.filter(support.frames(outs:), fn(frame) {
      frame.message_id == account_friend_zones.message_id
    })
    as "one 0x03A4"
  let assert Ok(sent) = account_friend_zones.decode(frame.body)
  sent.zones
}

pub fn account_friend_zones_are_answered_by_0x3a4_test() -> Nil {
  use <- owned_test.run(20_000)
  let #(state, rules, _) = holding([1, 2, 3, 4])
  let state =
    friendship_support.holding(state:, entries: [
      friendship_support.entry(id: 1, other: 7, number: 0, note: ""),
    ])
  let found =
    table(
      [
        #(1, Here(Row(..row(1), zone: 5))),
        #(2, Absent),
        #(3, Hidden),
        #(4, Here(Row(..row(4), zone: 0))),
      ],
      start: 1,
      age: old,
    )

  // With character friends: theirs are read and answered first, then the account friends'.
  let #(state, outs) =
    located(
      state,
      rules,
      characters: [7],
      // 999 is not held.
      accounts: [
        friendship_of(1),
        friendship_of(2),
        friendship_of(3),
        friendship_of(4),
        999,
      ],
    )
  assert reads(outs) == [who_table.Characters(ids: [7])]
  let #(state, outs) =
    answered_read(
      state,
      rules,
      outs,
      Ok(LookedUp(players: [], hidden: [], start: 1, age_ms: old)),
    )
  assert support.ids(outs:) == [friendship_locations.message_id]
  assert reads(outs)
    == [who_table.Accounts(ids: list.map([1, 2, 3, 4], account))]
  let #(state, outs) = answered_read(state, rules, outs, found)
  assert zones_of(outs)
    == [
      AccountFriendZone(
        friendship_id: friendship_of(1),
        realm_id: rules.realm_id,
        character_id: 101,
        world_zone_id: 5,
      ),
    ]
  assert reads(outs) == []

  // Offline, or no table: a 0x03A4 with no entry.
  let #(state, outs) =
    located(state, rules, characters: [], accounts: [friendship_of(2)])
  let #(state, outs) =
    answered_read(
      state,
      rules,
      outs,
      Ok(LookedUp(players: [], hidden: [], start: 1, age_ms: old)),
    )
  let #(state, outs) = answered_read(state, rules, outs, Error(Nil))
  assert zones_of(outs) == []

  // No id held: nothing more is read.
  let #(state, outs) = located(state, rules, characters: [], accounts: [999])
  let #(_, outs) =
    answered_read(
      state,
      rules,
      outs,
      Ok(LookedUp(players: [], hidden: [], start: 1, age_ms: old)),
    )
  assert reads(outs) == []
  assert support.ids(outs:) == [friendship_locations.message_id]
}

fn noted(
  state: State,
  rules: Rules,
  friendship_id friendship_id: Int,
  kind kind: Int,
  note note: String,
) -> #(State, List(Out)) {
  support.asked(
    state:,
    rules:,
    asked: friend_window_asked.AccountFriendPrivateNoteSet(
      message: AccountFriendPrivateNoteSet(
        friendship_id:,
        private_data_kind: kind,
        note:,
      ),
    ),
  )
}

pub fn a_private_note_is_stored_and_answered_test() -> Nil {
  use <- owned_test.run(20_000)
  let #(state, rules, _) = holding([1])
  let held = friendship_of(1)
  let invalid_note = 10
  let not_held = 5

  // 0 and 64 units are stored; the client is told what the store holds.
  list.each(["", string.repeat("n", 64)], fn(note) {
    let #(asking, outs) =
      noted(state, rules, friendship_id: held, kind: 2, note:)
    assert support.requests(outs:)
      == [
        store.SetAccountFriendNote(
          actor: support.actor(state:, rules:),
          friendship_id: held,
          note:,
        ),
      ]
    assert support.frames(outs:) == []
    let #(_, outs) =
      support.answered(
        state: asking,
        rules:,
        answer: store.AccountFriendNoted(note:),
      )
    let assert [frame] = support.frames(outs:)
    assert frame.message_id == account_friend_private_note.message_id
    assert account_friend_private_note.decode(frame.body)
      == Ok(account_friend_private_note.AccountFriendPrivateNote(
        friendship_id: held,
        note:,
      ))
  })

  // What the client's own rule 19 refuses, and a friendship not held.
  [
    #("65 units", held, string.repeat("n", 65), invalid_note),
    #("a line break", held, "a\nb", invalid_note),
    #("not held", held + 1, "x", not_held),
  ]
  |> list.each(fn(row) {
    let #(what, friendship_id, note, result) = row
    let #(_, outs) = noted(state, rules, friendship_id:, kind: 2, note:)
    assert support.requests(outs:) == [] as what
    assert support.results(outs:) == [#("", result)] as what
  })

  // Another number than 2: unhandled.
  let #(_, outs) = noted(state, rules, friendship_id: held, kind: 1, note: "x")
  assert support.requests(outs:) == []
  assert support.frames(outs:) == []
  let assert [line] = support.lines(outs:)
  assert string.contains(line, "unhandled")

  // No row changed: the friendship was just removed.
  let #(asking, _) =
    noted(state, rules, friendship_id: held, kind: 2, note: "x")
  let #(_, outs) =
    support.answered(state: asking, rules:, answer: store.AccountFriendMissing)
  assert support.results(outs:) == [#("", not_held)]

  // The store is away: the connection ends, as for the character's other saves.
  let #(asking, _) =
    noted(state, rules, friendship_id: held, kind: 2, note: "x")
  let #(_, outs) =
    support.outcome(
      state: asking,
      rules:,
      outcome: character_ask.NoAnswerInTime,
    )
  assert list.any(outs, fn(out) {
    case out {
      character_rule.Ends(..) -> True
      _ -> False
    }
  })
    as "the connection ends"

  // Each 0x039D is settled for the link.
  let #(_, outs) = noted(state, rules, friendship_id: held, kind: 2, note: "x")
  assert list.any(outs, fn(out) {
    case out {
      ToLink(link_message.Settled(..)) -> True
      _ -> False
    }
  })
}

fn units(text: String) -> List(Int) {
  bit_stream.utf16_units(text)
}

/// The step on the client's account whisper "Hi" to `target`.
fn whispered(
  state: State,
  rules: Rules,
  target: String,
  realm: String,
) -> #(State, driver.Seen, List(Frame)) {
  let #(state, outs) =
    driver.steps(state:, rules:, messages: [
      character_message.Chatted(
        asked: chat.WhisperAsked(whisper: SendWhisper(
          target_name: units(target),
          target_realm_name: units(realm),
          text: units("Hi"),
          formats: [],
          chat_message_id: 3,
          account: 1,
        )),
      ),
    ])
  #(state, driver.seen(outs), driver.link_frames(outs:))
}

/// What the chat tells the whisper's target through a watch on its name.
fn told_to_target(seen: driver.Seen) -> List(chat_tell.Tell) {
  list.filter_map(seen.chatted, fn(effect) {
    case effect {
      chat.TellWatched(tell:, ..) -> Ok(tell)
      _ -> Error(Nil)
    }
  })
}

fn not_delivered(frames: List(Frame)) -> Bool {
  case frames {
    [frame] ->
      whisper_failed.decode(frame.body)
      == Ok(whisper_failed.WhisperFailed(
        target_name: units("Cd Ef"),
        account: 1,
        chat_message_id: 3,
      ))
    _ -> False
  }
}

/// A whisper on the channel `channel_type` from the character `character_id`.
fn from(character_id: Int, channel_type: ChannelType) -> chat_tell.Tell {
  chat_tell.Whisper(
    whisper: 1,
    speaker: Speaker(..chat_support.speaker(), character_id:, name: "Zed Other"),
    from: ConnectionId(8),
    line: Line(channel_type:, channel_id: 0, text: units("Hi"), formats: []),
  )
}

/// The channel of the 0x1C8 the receiver writes, and the tell it answers.
fn heard(
  state: State,
  rules: Rules,
  tell: chat_tell.Tell,
) -> #(List(Int), List(chat_tell.Tell)) {
  let #(_, outs) =
    driver.steps(state:, rules:, messages: [character_message.Told(tell:)])
  let channels =
    list.filter_map(driver.link_frames(outs:), fn(frame) {
      chat_line.decode(frame.body)
      |> result.map(fn(line) { line.channel_type })
      |> result.replace_error(Nil)
    })
  let tells =
    list.map(chat_support.tells_of(driver.seen(outs).chatted), fn(tell) {
      tell.1
    })
  #(channels, tells)
}

pub fn an_account_whisper_reaches_the_friends_character_test() -> Nil {
  use <- owned_test.run(20_000)
  let #(state, rules, _) = holding([1])
  // The client's name of the friend's character is the character's own.
  let #(state, _) =
    round(
      state,
      rules,
      table([#(1, Here(Row(..row(1), character: 101)))], start: 1, age: old),
    )
  let name = character_name_of(101)
  let account_channel = chat_channel.id(chat_channel.AccountWhisper)
  let whisper_channel = chat_channel.id(chat_channel.Whisper)

  // To a character the client was told: the ordinary way by its name, marked as an account
  // whisper.
  list.each(["", rules.realm_name], fn(realm) {
    let #(_, seen, frames) = whispered(state, rules, name, realm)
    assert frames == []
    let assert [chat_tell.Whisper(line:, ..)] = told_to_target(seen)
    assert line.channel_type == chat_channel.AccountWhisper
  })
  // The sender's 0x1D9 keeps the account bit, whether the target answers NotHeard or its
  // watch ends.
  let #(asking, seen, _) = whispered(state, rules, name, "")
  let assert [chat_tell.Whisper(whisper:, ..)] = told_to_target(seen)
  let #(_, outs) =
    driver.steps(state: asking, rules:, messages: [
      character_message.Told(tell: chat_tell.NotHeard(whisper:)),
    ])
  let assert [frame] = driver.link_frames(outs:)
  let assert Ok(failed) = whisper_failed.decode(frame.body)
  assert failed.account == 1 && failed.chat_message_id == 3

  // Not an account friend, an offline friend by nickname, another realm, oneself.
  list.each(
    [
      #("Cd Ef", ""),
      #("Cd Ef", "Elsewhere"),
    ],
    fn(row) {
      let #(_, seen, frames) = whispered(state, rules, row.0, row.1)
      assert told_to_target(seen) == []
      assert not_delivered(frames)
    },
  )
  list.each([name_of(1), chat_support.speaker().name], fn(target) {
    let #(_, seen, frames) = whispered(state, rules, target, "")
    assert told_to_target(seen) == [] as target
    let assert [frame] = frames as target
    let assert Ok(failed) = whisper_failed.decode(frame.body)
    assert failed.account == 1 as target
  })

  // The receiver knows the sender's character as an account friend's: channel 34. One it does
  // not know, as before its first round or after a removal: an ordinary whisper.
  assert heard(state, rules, from(101, chat_channel.AccountWhisper)).0
    == [account_channel]
  assert heard(state, rules, from(9, chat_channel.AccountWhisper)).0
    == [whisper_channel]
  assert heard(state, rules, from(101, chat_channel.Whisper)).0
    == [whisper_channel]

  // The automatic reply takes the channel the line was shown on.
  let away =
    own_status_support.holding(
      state:,
      now: Away,
      stored: own_status_support.social(),
    )
  [#(101, chat_channel.AccountWhisper), #(9, chat_channel.Whisper)]
  |> list.each(fn(row) {
    let #(character, channel_type) = row
    let assert [
      chat_tell.Heard(reply: Some(AutoReply(channel_type: on, ..)), ..),
    ] = heard(away, rules, from(character, chat_channel.AccountWhisper)).1
    assert on == channel_type
  })
  // And the sender writes it there.
  let #(asking, seen, _) = whispered(state, rules, name, "")
  let assert [chat_tell.Whisper(whisper:, ..)] = told_to_target(seen)
  let reply =
    AutoReply(
      speaker: Speaker(..chat_support.speaker(), character_id: 101),
      text: units("Gone"),
      channel_type: chat_channel.AccountWhisper,
    )
  let #(_, outs) =
    driver.steps(state: asking, rules:, messages: [
      character_message.Told(tell: chat_tell.Heard(
        whisper:,
        name:,
        reply: Some(reply),
      )),
    ])
  let assert [_, frame] = driver.link_frames(outs:)
  let assert Ok(line) = chat_line.decode(frame.body)
  assert line.channel_type == account_channel && line.auto_response == 1

  // A receiver that hides from the sender does not hear it.
  let ignoring =
    friendship_support.holding(state:, entries: [
      friendship_support.entry(id: 1, other: 101, number: 1, note: ""),
    ])
  assert heard(ignoring, rules, from(101, chat_channel.AccountWhisper))
    == #([], [chat_tell.NotHeard(whisper: 1)])
}
