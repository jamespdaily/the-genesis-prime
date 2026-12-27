//// What a character in the world knows of its friends and what its client was last told of them
//// (layer: rule of the character; no process). A friend is an entry of the client's type 0 or 4
//// (`friendship.is_friend`); a rival or an ignore shows no status, so nothing is held of one.
//// Every `round_ms` the character reads its friends' rows of the who table and sends only what
//// differs from what its client was last told: 0x3CA for one that came or went, 0x3C6 for a
//// level. The client's own lookup of a friend (0x597) and of friends' zones (0x3BF) are answered
//// from the same read.
////
//// ```
//// entered, a first friend ─▶ Start(first delay)
//// the timer fires         ─▶ Start(round_ms), Read(friends)
//// the read of a round     ─▶ 0x3CA, 0x3C6
//// 0x597 of a friend       ─▶ Read(it)    ─▶ 0x599, the presence lookup or the store's read
//// 0x3BF                   ─▶ Read(asked) ─▶ 0x3C0
//// ```
////
//// The who table restarts with no row, so a friend with no row is offline only when the table is
//// old enough to have been told every player again (`table_wait_ms`), or when this table held the
//// friend's row and no longer does. A table that is gone changes nothing.
////
//// Nothing is held outside the character's process: a map change keeps it, and a camp drops it
//// with the character.

import genesis_prime/character/friendship/friendship
import genesis_prime/data/gap
import genesis_prime/data/message/bit_stream
import genesis_prime/data/message/character_info_request.{
  type CharacterInfoRequest,
}
import genesis_prime/data/message/float32
import genesis_prime/data/message/friendship_level_changed.{
  FriendshipLevelChanged,
}
import genesis_prime/data/message/friendship_locations.{FriendshipLocations}
import genesis_prime/data/message/friendship_online_changed.{
  FriendshipOnlineChanged,
}
import genesis_prime/data/message/group_identity.{type GroupIdentity}
import genesis_prime/data/table/id.{ClassId}
import genesis_prime/platform/last_online
import genesis_prime/platform/socket/frame.{type Frame, Frame}
import genesis_prime/platform/store/store.{
  type CharacterInfo, type HeldFriendship,
}
import genesis_prime/platform/who_index
import genesis_prime/platform/who_table.{type LookedUp}
import genesis_prime/shared/chat/who.{type WhoPlayer}
import gleam/bool
import gleam/dict.{type Dict}
import gleam/list
import gleam/option.{type Option, None, Some}
import gleam/result

/// The time between two rounds, in milliseconds: the most a friend's coming, going or level is
/// late. A guess: no client fact sets a delay.
pub const round_ms = 5000

/// How old a who table must be before a friend with no row in it is offline, in milliseconds:
/// two resend periods, the wait the who index itself gives a row it held at its start
/// (genesis_prime/platform/who_index), so that a player still in the world has been told again.
/// That wait is itself a guess.
pub fn table_wait_ms() -> Int {
  2 * who_index.resend_ms
}

/// What the friends' status leaves out, and what it guesses.
pub fn gaps() -> List(gap.Entry) {
  [
    gap.Entry(
      area: "Friend status",
      missing: "the zones of account friends: the server holds no account friends, so the account friendship ids of a 0x03BF are passed over and the 0x03C0 has no zone for them. The server's choices, marked guesses: a round of the friends' rows every 5 seconds, so that a coming, a going or a level is told up to 5 seconds late; the first round after 1 ms and the character's id modulo 5,000 ms; a friend with no row is offline only once the who table is 120 seconds old or has held the friend's row; and an offline friend was last online at least 1 second ago",
    ),
  ]
}

/// What the client was last told of a friend: in the world at this level, or not in it.
pub type Told {
  ToldOnline(level: Int)
  ToldOffline
}

/// What is held of one friend: what the client was told (`None` until a 0x597 is answered), what
/// the character was when last read, and the start of the who table its row was last read from.
type Friend {
  Friend(told: Option(Told), card: Option(CharacterInfo), seen: Option(Int))
}

/// Whether the round's timer runs: `Away` while the character is not in the world or is paused,
/// when none may start.
type Timer {
  Away
  Idle
  Running
}

/// The friends held by character id, and the round's timer.
pub opaque type State {
  State(friends: Dict(Int, Friend), timer: Timer)
}

/// What a read of the who table is for.
pub type Reading {
  /// A round of the timer.
  ForRound
  /// The client's 0x597 `asked`, of a friend.
  ForInfo(asked: CharacterInfoRequest)
  /// The client's 0x3BF: the friendship id and character id of each friend asked.
  ForLocations(asked: List(#(Int, Int)))
}

/// What the rule carries out, in order.
pub type Effect {
  Send(frame: Frame)
  /// Start the round's timer.
  Start(after_ms: Int)
  /// Read the who table's rows of these characters, and give them back with `reading`.
  Read(character_ids: List(Int), reading: Reading)
}

/// How a 0x597 of a friend is answered.
pub type Answer {
  /// The 0x599 is written now.
  Answered(row: CharacterInfo, online: Bool)
  /// The registry says whether the character of this row is online.
  Lookup(row: CharacterInfo)
  /// No row is held of the friend: the store reads it.
  Unread
}

/// The state of a character that has just been loaded, with the friends' rows the store read.
pub fn loaded(cards cards: List(CharacterInfo)) -> State {
  let friends =
    list.fold(cards, dict.new(), fn(friends, card) {
      dict.insert(
        friends,
        store.character_id_number(card.character_id),
        Friend(told: None, card: Some(card), seen: None),
      )
    })
  State(friends:, timer: Away)
}

/// The character ids of the friends the held list has.
fn friend_ids(held held: List(HeldFriendship)) -> List(Int) {
  friendship.others(held:, such_as: friendship.is_friend)
}

/// Whether the held list lists the character as a friend.
pub fn is_friend(
  held held: List(HeldFriendship),
  character_id character_id: Int,
) -> Bool {
  list.contains(friend_ids(held:), character_id)
}

/// The wait of the first round of the character `own`: its id spreads the characters that entered
/// together over one period. A guess.
pub fn first_delay_ms(own own: Int) -> Int {
  1 + own % round_ms
}

/// The character is in the world, holding `held`: the rounds start when it has a friend.
pub fn entered(
  state state: State,
  own own: Int,
  held held: List(HeldFriendship),
) -> #(State, List(Effect)) {
  held_changed(state: State(..state, timer: Idle), own:, held:)
}

/// The held list is now `held`. An entry that is no friend any more loses what was held of it,
/// and the first friend of a character in the world starts the rounds.
pub fn held_changed(
  state state: State,
  own own: Int,
  held held: List(HeldFriendship),
) -> #(State, List(Effect)) {
  let ids = friend_ids(held:)
  let state = State(..state, friends: dict.take(state.friends, ids))
  case state.timer, ids {
    Idle, [_, ..] -> #(State(..state, timer: Running), [
      Start(after_ms: first_delay_ms(own:)),
    ])
    Idle, [] | Away, _ | Running, _ -> #(state, [])
  }
}

/// The character left the world, or its stay is paused: the host cancels the timer, and what the
/// client was told is kept.
pub fn left(state state: State) -> State {
  State(..state, timer: Away)
}

/// The round's timer fired: while a friend remains, the next one starts and the friends are read.
pub fn fired(
  state state: State,
  held held: List(HeldFriendship),
) -> #(State, List(Effect)) {
  case state.timer, friend_ids(held:) {
    Away, _ -> #(state, [])
    Idle, [] | Running, [] -> #(State(..state, timer: Idle), [])
    Idle, ids | Running, ids -> #(State(..state, timer: Running), [
      Start(after_ms: round_ms),
      Read(character_ids: ids, reading: ForRound),
    ])
  }
}

/// The card of the player of a row of the who table: a character in the world now was last there
/// now.
fn card_of(player player: WhoPlayer, now_ms now_ms: Int) -> CharacterInfo {
  store.CharacterInfo(
    character_id: store.character_id(number: player.character_id),
    name: player.name,
    faction_id: player.faction_id,
    class_id: ClassId(player.class_id),
    path: player.path,
    level: player.level,
    last_saved_ms: now_ms,
  )
}

fn friend_of(state state: State, character_id character_id: Int) -> Friend {
  dict.get(state.friends, character_id)
  |> result.unwrap(Friend(told: None, card: None, seen: None))
}

fn held_as(
  state state: State,
  character_id character_id: Int,
  friend friend: Friend,
) -> State {
  State(..state, friends: dict.insert(state.friends, character_id, friend))
}

/// The state with the card and `seen` of each row the read found.
fn rows_read(
  state state: State,
  found found: Result(LookedUp(WhoPlayer), Nil),
  now_ms now_ms: Int,
) -> State {
  case found {
    Error(Nil) -> state
    Ok(found) ->
      list.fold(found.players, state, fn(state, player) {
        let friend = friend_of(state:, character_id: player.character_id)
        held_as(
          state:,
          character_id: player.character_id,
          friend: Friend(
            ..friend,
            card: Some(card_of(player:, now_ms:)),
            seen: Some(found.start),
          ),
        )
      })
  }
}

/// The rows read, by character id.
fn rows_by_id(
  found found: Result(LookedUp(WhoPlayer), Nil),
) -> Dict(Int, WhoPlayer) {
  case found {
    Error(Nil) -> dict.new()
    Ok(found) ->
      list.fold(found.players, dict.new(), fn(rows, player) {
        dict.insert(rows, player.character_id, player)
      })
  }
}

/// Whether a friend with no row in the table read is offline.
fn offline(
  friend friend: Friend,
  found found: Result(LookedUp(WhoPlayer), Nil),
) -> Bool {
  case found {
    Error(Nil) -> False
    Ok(found) ->
      found.age_ms >= table_wait_ms() || friend.seen == Some(found.start)
  }
}

/// The card of a character that was last in the world at `now_ms`.
fn last_there(card card: CharacterInfo, now_ms now_ms: Int) -> CharacterInfo {
  store.CharacterInfo(..card, last_saved_ms: now_ms)
}

fn online_changed(
  realm_id realm_id: Int,
  character_id character_id: Int,
  days days: Float,
) -> Effect {
  Send(Frame(
    message_id: friendship_online_changed.message_id,
    body: bit_stream.must(
      FriendshipOnlineChanged(
        realm_id:,
        character_id:,
        last_online_days: float32.to_bits(value: days),
      ),
      friendship_online_changed.encode,
    ),
  ))
}

/// The read of a round, at `now_ms`: what differs from what the client was told is sent.
pub fn round(
  state state: State,
  held held: List(HeldFriendship),
  found found: Result(LookedUp(WhoPlayer), Nil),
  now_ms now_ms: Int,
  realm_id realm_id: Int,
) -> #(State, List(Effect)) {
  let state = rows_read(state:, found:, now_ms:)
  let rows = rows_by_id(found:)
  let #(state, sent) =
    list.map_fold(friend_ids(held:), state, fn(state, character_id) {
      let friend = friend_of(state:, character_id:)
      case dict.get(rows, character_id), friend.told {
        Ok(player), Some(ToldOffline) -> {
          let friend =
            Friend(..friend, told: Some(ToldOnline(level: player.level)))
          #(held_as(state:, character_id:, friend:), [
            online_changed(realm_id:, character_id:, days: 0.0),
          ])
        }
        Ok(player), Some(ToldOnline(level:)) if level != player.level -> {
          let friend =
            Friend(..friend, told: Some(ToldOnline(level: player.level)))
          #(held_as(state:, character_id:, friend:), [
            Send(Frame(
              message_id: friendship_level_changed.message_id,
              body: bit_stream.must(
                FriendshipLevelChanged(
                  realm_id:,
                  character_id:,
                  level: player.level,
                ),
                friendship_level_changed.encode,
              ),
            )),
          ])
        }
        Error(Nil), Some(ToldOnline(..)) ->
          case offline(friend:, found:) {
            True -> {
              let friend =
                Friend(
                  ..friend,
                  told: Some(ToldOffline),
                  card: option.map(friend.card, last_there(_, now_ms:)),
                )
              #(held_as(state:, character_id:, friend:), [
                online_changed(
                  realm_id:,
                  character_id:,
                  days: last_online.offline_days(last_saved_ms: now_ms, now_ms:),
                ),
              ])
            }
            False -> #(state, [])
          }
        Ok(..), Some(ToldOnline(..))
        | Ok(..), None
        | Error(Nil), Some(ToldOffline)
        | Error(Nil), None
        -> #(state, [])
      }
    })
  #(state, list.flatten(sent))
}

/// The kind of the 0x597 the client's friend entry sends (`opcode.0x597`: the types 0 and 4).
const entry_kind = 2

/// What the client was told of the friend once `asked` is answered with `told`: only the answer
/// to the friend entry's own request reaches the friends window (`0x1405e2a30`), so another
/// kind's leaves it as it was.
fn told_by(
  friend friend: Friend,
  asked asked: CharacterInfoRequest,
  told told: Told,
) -> Option(Told) {
  case asked.kind == entry_kind {
    True -> Some(told)
    False -> friend.told
  }
}

/// How the 0x597 `asked` of a friend is answered, from the read at `now_ms`; what the answer to
/// the friend entry's own request says is what the client is told.
pub fn informed(
  state state: State,
  asked asked: CharacterInfoRequest,
  found found: Result(LookedUp(WhoPlayer), Nil),
  now_ms now_ms: Int,
) -> #(State, Answer) {
  let character_id = asked.character_id
  let state = rows_read(state:, found:, now_ms:)
  let friend = friend_of(state:, character_id:)
  case dict.get(rows_by_id(found:), character_id), friend.card {
    Ok(player), _ -> {
      let told = told_by(friend:, asked:, told: ToldOnline(level: player.level))
      #(
        held_as(state:, character_id:, friend: Friend(..friend, told:)),
        Answered(row: card_of(player:, now_ms:), online: True),
      )
    }
    Error(Nil), None -> #(state, Unread)
    Error(Nil), Some(card) ->
      case offline(friend:, found:) {
        False -> #(state, Lookup(row: card))
        True -> {
          // A friend the client was told is online was last there now.
          let row = case friend.told {
            Some(ToldOnline(..)) -> last_there(card:, now_ms:)
            Some(ToldOffline) | None -> card
          }
          let friend =
            Friend(
              ..friend,
              told: told_by(friend:, asked:, told: ToldOffline),
              card: Some(row),
            )
          #(
            held_as(state:, character_id:, friend:),
            Answered(row:, online: False),
          )
        }
      }
  }
}

/// The 0x599 of `row` that answers `asked` was written with `online` from the registry's answer:
/// for a friend, the row is held, and the client is told this when its entry asked.
pub fn presented(
  state state: State,
  held held: List(HeldFriendship),
  asked asked: CharacterInfoRequest,
  row row: CharacterInfo,
  online online: Bool,
) -> State {
  let character_id = store.character_id_number(row.character_id)
  case is_friend(held:, character_id:) {
    False -> state
    True -> {
      let told = case online {
        True -> ToldOnline(level: row.level)
        False -> ToldOffline
      }
      let friend = friend_of(state:, character_id:)
      held_as(
        state:,
        character_id:,
        friend: Friend(
          ..friend,
          told: told_by(friend:, asked:, told:),
          card: Some(row),
        ),
      )
    }
  }
}

/// The friendship id and character id of each friend the client's 0x3BF names by its identity
/// (`opcode.0x3bf`): a character of another realm, or one the player does not hold as a friend,
/// is left out.
pub fn asked_friends(
  held held: List(HeldFriendship),
  own_realm own_realm: Int,
  identities identities: List(GroupIdentity),
) -> List(#(Int, Int)) {
  list.filter_map(identities, fn(identity) {
    use <- bool.guard(when: identity.realm_id != own_realm, return: Error(Nil))
    list.find(held, fn(entry) {
      entry.other_character_id == identity.character_id
      && friendship.is_friend(entry:)
    })
    |> result.map(fn(entry) { #(entry.friendship_id, entry.other_character_id) })
  })
}

/// The 0x3C0 that answers a 0x3BF, from the read at `now_ms`: the zone of each asked friend that
/// has a row and is in a zone (0 is none).
pub fn locations(
  state state: State,
  asked asked: List(#(Int, Int)),
  found found: Result(LookedUp(WhoPlayer), Nil),
  now_ms now_ms: Int,
) -> #(State, List(Effect)) {
  let state = rows_read(state:, found:, now_ms:)
  let rows = rows_by_id(found:)
  let #(friendship_ids, world_zone_ids) =
    list.filter_map(asked, fn(friend) {
      let #(friendship_id, character_id) = friend
      case dict.get(rows, character_id) {
        Ok(player) if player.world_zone_id != 0 ->
          Ok(#(friendship_id, player.world_zone_id))
        Ok(..) | Error(Nil) -> Error(Nil)
      }
    })
    |> list.unzip
  #(state, [
    Send(Frame(
      message_id: friendship_locations.message_id,
      body: bit_stream.must(
        FriendshipLocations(friendship_ids:, world_zone_ids:),
        friendship_locations.encode,
      ),
    )),
  ])
}
