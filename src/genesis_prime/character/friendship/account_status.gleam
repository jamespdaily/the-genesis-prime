//// What a character in the world was last told of its account friends' status, and what the next
//// read of the who table changes of it (layer: rule of the character; no process). While the
//// player has account friends, a round reads the rows of their accounts and sends only what
//// differs.
////
//// ```
//// listed, a first one    ─▶ Start(first_delay_ms)
//// the timer fires        ─▶ Start(friend_status.round_ms), Read(the friends' accounts)
//// the read of a round    ─▶ 0x3B1, 0x0399, 0x039A, 0x03B2, 0x03AA, 0x039C, 0x03AD
//// 0x3BF                  ─▶ asked ─▶ the unit's read ─▶ zones: 0x03A4
//// ```
////
//// - A friend comes online by 0x03B1 with 0.0 and then 0x0399 with its character, and goes
////   offline by 0x03B1 below 0 alone, which clears its characters and its state
////   (`0x1405dcee0.offline`).
//// - A change of character is 0x039A and 0x0399, a level 0x03B2, a state 0x03AA, a nickname
////   0x039C and a public note 0x03AD. The list shows a friend with no nickname by its character's
////   name, so that name is sent with 0x039C too. A zone alone and a path alone send nothing.
//// - Whether a friend with no row is offline is judged as a character friend's
////   (genesis_prime/character/friendship/friend_status).
////
//// Nothing is held outside the character's process: a map change keeps it, and a camp drops it
//// with the character.

import genesis_prime/character/character_name
import genesis_prime/character/friendship/friend_status
import genesis_prime/data/gap
import genesis_prime/data/message/account_display_name.{AccountDisplayName}
import genesis_prime/data/message/account_friend_character.{
  AccountFriendCharacter,
}
import genesis_prime/data/message/account_friend_character_offline.{
  AccountFriendCharacterOffline,
}
import genesis_prime/data/message/account_friend_characters_online.{
  AccountFriendCharactersOnline,
}
import genesis_prime/data/message/account_friend_last_online.{
  AccountFriendLastOnline,
}
import genesis_prime/data/message/account_friend_level_changed.{
  AccountFriendLevelChanged,
}
import genesis_prime/data/message/account_friend_zone.{AccountFriendZone}
import genesis_prime/data/message/account_friend_zones.{AccountFriendZones}
import genesis_prime/data/message/account_presence.{AccountPresence}
import genesis_prime/data/message/account_public_note.{AccountPublicNote}
import genesis_prime/data/message/bit_stream.{type EncodeError}
import genesis_prime/data/message/float32
import genesis_prime/data/message/friendship_presence.{type FriendshipPresence}
import genesis_prime/platform/last_online
import genesis_prime/platform/socket/frame.{type Frame, Frame}
import genesis_prime/platform/store/store
import genesis_prime/platform/who_table.{type LookedUp}
import genesis_prime/shared/chat/who.{type WhoPlayer}
import gleam/dict.{type Dict}
import gleam/list
import gleam/option.{type Option, None, Some}
import gleam/result
import gleam/set

/// The wait of the first round after the list was read, in milliseconds. A guess: no client fact
/// sets a delay.
pub const first_delay_ms = 1

/// What the rule carries out, in order.
pub type Effect {
  Send(frame: Frame)
  /// Start the round's timer.
  Start(after_ms: Int)
  /// Read the who table's rows of these accounts, and give them back to `round`.
  Read(account_ids: List(Int))
}

/// What the client was last told of a friend: in the world with this character, or not.
type Told {
  ToldOffline
  ToldOnline(
    character_id: Int,
    character_name: String,
    level: Int,
    presence: FriendshipPresence,
  )
}

/// What is held of one account friend: the name and the public note the client shows, what it was
/// told of the friend's status, and the start of the who table the friend's row was last read
/// from.
type Watched {
  Watched(
    friendship_id: Int,
    name: String,
    public_note: String,
    told: Told,
    seen: Option(Int),
  )
}

/// Whether the round's timer runs: `Away` while the character is not in the world or is paused,
/// when none may start.
type Timer {
  Away
  Idle
  Running
}

/// The account friends held by account id, and the round's timer.
pub opaque type State {
  State(watched: Dict(Int, Watched), timer: Timer)
}

/// What the account friends' status leaves out, and what it guesses.
pub fn gaps() -> List(gap.Entry) {
  list.map(
    [
      "at login an account friend who hides or plays reads as last online a short time ago until the first round, since the list gives the last save of its character",
      "after a login that took an account over with another character, the friend can read as offline for up to 60 seconds",
      "a change of an account friend's path reaches the client at the friend's next character or the player's next login",
      "a change of an account friend's status reaches the client up to 5 seconds late",
      "the server's own choices, marked guesses: a round of the account friends' rows every 5 seconds, the first 1 ms after the list is read; an ordinary whisper when the receiver's client does not know the sender's character; and the result 5 for a private note on a friend not held",
    ],
    fn(missing) { gap.Entry(area: "Account friends", missing:) },
  )
}

/// The state of a character that has just been loaded.
pub fn new() -> State {
  State(watched: dict.new(), timer: Away)
}

fn account_of(friend: store.AccountFriend) -> Int {
  let store.AccountId(account_id) = friend.account_id
  account_id
}

/// The read of the account's list gave these friends. One held under the same friendship keeps
/// what the client was told, as the client passes over a friend it holds; a new one is offline,
/// as the list says; any other is forgotten. The first one of a character in the world starts the
/// rounds.
pub fn listed(
  state state: State,
  friends friends: List(store.AccountFriend),
) -> #(State, List(Effect)) {
  let watched =
    list.fold(friends, dict.new(), fn(watched, friend) {
      let account_id = account_of(friend)
      let held = case dict.get(state.watched, account_id) {
        Ok(held) if held.friendship_id == friend.friendship_id -> held
        Ok(_) | Error(Nil) ->
          Watched(
            friendship_id: friend.friendship_id,
            name: friend.name,
            public_note: friend.public_note,
            told: ToldOffline,
            seen: None,
          )
      }
      dict.insert(watched, account_id, held)
    })
  started(State(..state, watched:))
}

/// The friendships the client still holds are these: any other is forgotten, before the list is
/// read again.
pub fn kept(
  state state: State,
  friendship_ids friendship_ids: List(Int),
) -> State {
  let held = set.from_list(friendship_ids)
  State(
    ..state,
    watched: dict.filter(state.watched, fn(_, watched) {
      set.contains(held, watched.friendship_id)
    }),
  )
}

fn started(state: State) -> #(State, List(Effect)) {
  case state.timer, dict.is_empty(state.watched) {
    Idle, False -> #(State(..state, timer: Running), [
      Start(after_ms: first_delay_ms),
    ])
    Idle, True | Away, _ | Running, _ -> #(state, [])
  }
}

/// The character is in the world: the rounds start when it has an account friend.
pub fn entered(state state: State) -> #(State, List(Effect)) {
  started(State(..state, timer: Idle))
}

/// The character left the world, or its stay is paused: the host cancels the timer, and what the
/// client was told is kept.
pub fn left(state state: State) -> State {
  State(..state, timer: Away)
}

/// The round's timer fired: while an account friend remains, the next one starts and their rows
/// are read.
pub fn fired(state state: State) -> #(State, List(Effect)) {
  case state.timer, dict.keys(state.watched) {
    Away, _ -> #(state, [])
    Idle, [] | Running, [] -> #(State(..state, timer: Idle), [])
    Idle, account_ids | Running, account_ids -> #(
      State(..state, timer: Running),
      [Start(after_ms: friend_status.round_ms), Read(account_ids:)],
    )
  }
}

/// The rows read, by account id.
fn rows_by_account(found: LookedUp(WhoPlayer)) -> Dict(Int, WhoPlayer) {
  found.players
  |> list.map(fn(player) { #(player.account_id, player) })
  |> dict.from_list
}

/// The read of a round, at `now_ms`: what differs from what the client was told is sent. A table
/// that is gone changes nothing.
pub fn round(
  state state: State,
  found found: Result(LookedUp(WhoPlayer), Nil),
  now_ms now_ms: Int,
  realm_id realm_id: Int,
) -> #(State, List(Effect)) {
  case found {
    Error(Nil) -> #(state, [])
    Ok(found) -> {
      let rows = rows_by_account(found)
      let hidden = set.from_list(found.hidden)
      let #(watched, sent) =
        dict.fold(
          state.watched,
          #(state.watched, []),
          fn(held, account_id, one) {
            let #(watched, sent) = held
            let read = case
              set.contains(hidden, account_id),
              dict.get(rows, account_id)
            {
              True, _ -> Ok(#(Watched(..one, seen: Some(found.start)), None))
              False, Ok(player) ->
                Ok(#(Watched(..one, seen: Some(found.start)), Some(player)))
              False, Error(Nil) ->
                case
                  friend_status.missing_row_is_offline(seen: one.seen, found:)
                {
                  True -> Ok(#(one, None))
                  False -> Error(Nil)
                }
            }
            case read {
              Error(Nil) -> held
              Ok(#(one, player)) -> {
                let #(one, frames) =
                  changed(one:, account_id:, player:, now_ms:, realm_id:)
                #(dict.insert(watched, account_id, one), [frames, ..sent])
              }
            }
          },
        )
      #(State(..state, watched:), list.flatten(sent))
    }
  }
}

fn send(
  message_id: Int,
  message: message,
  encode: fn(message) -> Result(BitArray, EncodeError),
) -> Effect {
  Send(Frame(message_id:, body: bit_stream.must(message, encode)))
}

fn last_online(account_id: Int, days: Float) -> Effect {
  send(
    account_friend_last_online.message_id,
    AccountFriendLastOnline(
      account_id:,
      days_since_online: float32.to_bits(value: days),
    ),
    account_friend_last_online.encode,
  )
}

fn characters_online(
  account_id account_id: Int,
  player player: WhoPlayer,
  realm_id realm_id: Int,
) -> Effect {
  send(
    account_friend_characters_online.message_id,
    AccountFriendCharactersOnline(
      account_id:,
      presence: player.presence,
      characters: [
        AccountFriendCharacter(
          name: player.name,
          realm_id:,
          character_id: player.character_id,
          class_id: player.class_id,
          race_id: player.race_id,
          path_id: player.path,
          level: player.level,
          world_zone_id: player.world_zone_id,
          faction_id: player.faction_id,
        ),
      ],
    ),
    account_friend_characters_online.encode,
  )
}

/// What the client is sent of a friend the round read as in the world as `player`, or as not in
/// it, and what is held once it is.
fn changed(
  one one: Watched,
  account_id account_id: Int,
  player player: Option(WhoPlayer),
  now_ms now_ms: Int,
  realm_id realm_id: Int,
) -> #(Watched, List(Effect)) {
  case player {
    None ->
      case one.told {
        ToldOffline -> #(one, [])
        ToldOnline(..) -> #(Watched(..one, told: ToldOffline), [
          last_online(
            account_id,
            last_online.offline_days(last_saved_ms: now_ms, now_ms:),
          ),
        ])
      }
    Some(player) -> {
      let name = case player.nickname {
        "" -> player.name
        nickname -> nickname
      }
      let status = case one.told {
        ToldOffline -> [
          last_online(account_id, 0.0),
          characters_online(account_id:, player:, realm_id:),
        ]
        ToldOnline(character_id:, level:, presence:, ..) ->
          case character_id == player.character_id {
            False -> [
              send(
                account_friend_character_offline.message_id,
                AccountFriendCharacterOffline(
                  account_id:,
                  realm_id:,
                  character_id:,
                ),
                account_friend_character_offline.encode,
              ),
              characters_online(account_id:, player:, realm_id:),
            ]
            True ->
              list.flatten([
                case level == player.level {
                  True -> []
                  False -> [
                    send(
                      account_friend_level_changed.message_id,
                      AccountFriendLevelChanged(
                        account_id:,
                        realm_id:,
                        character_id:,
                        level: player.level,
                      ),
                      account_friend_level_changed.encode,
                    ),
                  ]
                },
                case presence == player.presence {
                  True -> []
                  False -> [
                    send(
                      account_presence.message_id,
                      AccountPresence(account_id:, presence: player.presence),
                      account_presence.encode,
                    ),
                  ]
                },
              ])
          }
      }
      let renamed = case name == one.name {
        True -> []
        False -> [
          send(
            account_display_name.message_id,
            AccountDisplayName(account_id:, name:),
            account_display_name.encode,
          ),
        ]
      }
      let noted = case player.public_note == one.public_note {
        True -> []
        False -> [
          send(
            account_public_note.message_id,
            AccountPublicNote(account_id:, note: player.public_note),
            account_public_note.encode,
          ),
        ]
      }
      #(
        Watched(
          ..one,
          name:,
          public_note: player.public_note,
          told: ToldOnline(
            character_id: player.character_id,
            character_name: player.name,
            level: player.level,
            presence: player.presence,
          ),
        ),
        list.flatten([status, renamed, noted]),
      )
    }
  }
}

/// The friendship id and account of each account friend the client's 0x3BF names
/// (`opcode.0x3bf`): an id the player does not hold is left out.
pub fn asked(
  state state: State,
  friendship_ids friendship_ids: List(Int),
) -> List(#(Int, Int)) {
  let accounts =
    dict.fold(state.watched, dict.new(), fn(accounts, account_id, watched) {
      dict.insert(accounts, watched.friendship_id, account_id)
    })
  list.filter_map(friendship_ids, fn(friendship_id) {
    dict.get(accounts, friendship_id)
    |> result.map(fn(account_id) { #(friendship_id, account_id) })
  })
}

/// The 0x3A4 that answers a 0x3BF, from the read of the asked friends' rows: the zone of each
/// that has a row and is in a zone (0 is none).
pub fn zones(
  asked asked: List(#(Int, Int)),
  found found: Result(LookedUp(WhoPlayer), Nil),
  realm_id realm_id: Int,
) -> List(Effect) {
  let rows =
    found
    |> result.map(rows_by_account)
    |> result.unwrap(dict.new())
  let zones =
    list.filter_map(asked, fn(friend) {
      let #(friendship_id, account_id) = friend
      case dict.get(rows, account_id) {
        Ok(player) if player.world_zone_id != 0 ->
          Ok(AccountFriendZone(
            friendship_id:,
            realm_id:,
            character_id: player.character_id,
            world_zone_id: player.world_zone_id,
          ))
        Ok(..) | Error(Nil) -> Error(Nil)
      }
    })
  [
    send(
      account_friend_zones.message_id,
      AccountFriendZones(zones:),
      account_friend_zones.encode,
    ),
  ]
}

/// Whether the client was told that an account friend is in the world with a character for which
/// `meets` holds.
fn told_online(state: State, meets: fn(Int, String) -> Bool) -> Bool {
  list.any(dict.values(state.watched), fn(watched) {
    case watched.told {
      ToldOnline(character_id:, character_name:, ..) ->
        meets(character_id, character_name)
      ToldOffline -> False
    }
  })
}

/// Whether the name the client whispers, in UTF-16 units, is that of a character it was told for
/// an account friend, without regard to case.
pub fn shows_name(state state: State, name name: List(Int)) -> Bool {
  bit_stream.from_utf16(name)
  |> result.map(fn(name) {
    let folded = character_name.fold(name:)
    told_online(state, fn(_, held) { character_name.fold(name: held) == folded })
  })
  |> result.unwrap(False)
}

/// Whether the client was told the character `character_id` for an account friend.
pub fn shows_character(
  state state: State,
  character_id character_id: Int,
) -> Bool {
  told_online(state, fn(held, _) { held == character_id })
}
