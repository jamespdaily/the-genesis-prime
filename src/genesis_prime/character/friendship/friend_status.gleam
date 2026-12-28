//// What a character in the world knows of its friends and neighbours and what its client was
//// last told of them (layer: rule of the character; no process). A friend is an entry of the
//// client's type 0 or 4 (`friendship.is_friend`); a rival or an ignore shows no status, so
//// nothing is held of one. A neighbour is an entry of the neighbour list
//// (genesis_prime/character/residence/neighbours). Every `round_ms` the character reads the who
//// table's rows of both, each once, and sends each window only what differs from what it was
//// last told: to the friends window 0x3CA for one that came or went and 0x3C6 for a level, to
//// the neighbours window one 0x519 that has the client ask again (`opcode.0x519.refresh`). The
//// client's own lookup of one (0x597) and of friends' zones (0x3BF) are answered from the same
//// read.
////
//// ```
//// entered, a first one   ─▶ Start(first delay)
//// the timer fires        ─▶ Start(round_ms), Read(friends and neighbours)
//// the read of a round    ─▶ 0x3CA, 0x3C6, 0x519
//// 0x597 of one           ─▶ Read(it)    ─▶ 0x599, the presence lookup or the store's read
//// 0x3BF                  ─▶ Read(asked) ─▶ 0x3C0
//// ```
////
//// The who table restarts with no row, so a friend with no row is offline only when the table is
//// old enough to have been told every player again (`table_wait_ms`), or when this table held the
//// friend's row and no longer does. A row that hides from the player (an ignore or invisible,
//// genesis_prime/platform/who_index) reads as offline at once, in the rounds, the 0x597, the zones
//// and the presence lookup of any other character (`presence_online`). A table that is gone
//// changes nothing.
////
//// Nothing is held outside the character's process: a map change keeps it, and a camp drops it
//// with the character.

import genesis_prime/character/friendship/friendship
import genesis_prime/character/residence/neighbours.{type Neighbour}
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
import genesis_prime/data/message/neighbour_change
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
import gleam/set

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

/// Whether the player whose row of the who table was read, as the asker is shown it, is online,
/// when the registry says a connection holds its name (`connected`).
pub fn presence_online(
  found found: Result(LookedUp(WhoPlayer), Nil),
  connected connected: Bool,
) -> Bool {
  case found {
    Ok(who_table.LookedUp(hidden: [_, ..], ..)) -> False
    // A missing row is judged as a friend's that this character never read.
    Ok(who_table.LookedUp(players: [], ..)) ->
      connected && !offline(watched: unknown, found:)
    Ok(who_table.LookedUp(..)) | Error(Nil) -> connected
  }
}

/// What the friends' status leaves out, and what it guesses.
pub fn gaps() -> List(gap.Entry) {
  [
    gap.Entry(
      area: "Friend status",
      missing: "the server's choices, marked guesses: a round of the friends' rows every 5 seconds, so that a coming, a going or a level is told up to 5 seconds late; the first round after 1 ms and the character's id modulo 5,000 ms; a friend with no row is offline only once the who table is 120 seconds old or has held the friend's row; and an offline friend was last online at least 1 second ago. For up to 60 seconds after the who table restarts, until a player who hides has told its row again, and for as long as there is no table, a character info can show that player online",
    ),
  ]
}

/// What the client was last told of a friend: in the world at this level, or not in it.
pub type Told {
  ToldOnline(level: Int)
  ToldOffline
}

/// What is held of one friend or neighbour: what the friends window and the neighbours window
/// were told (`None` until a 0x597 is answered), what the character was when last read, and the
/// start of the who table its row was last read from.
type Watched {
  Watched(
    told: Option(Told),
    neighbour_told: Option(Told),
    card: Option(CharacterInfo),
    seen: Option(Int),
  )
}

/// A character nothing is held of.
const unknown = Watched(told: None, neighbour_told: None, card: None, seen: None)

/// Whether the round's timer runs: `Away` while the character is not in the world or is paused,
/// when none may start.
type Timer {
  Away
  Idle
  Running
}

/// The friends and neighbours held by character id, and the round's timer.
pub opaque type State {
  State(watched: Dict(Int, Watched), timer: Timer)
}

/// What a read of the who table is for.
pub type Reading {
  /// A round of the timer.
  ForRound
  /// The client's 0x597 `asked`, of a friend or a neighbour.
  ForInfo(asked: CharacterInfoRequest)
  /// The client's 0x3BF: the friendship id and character id of each character friend asked,
  /// and the friendship id and account of each account friend, read after these.
  ForLocations(asked: List(#(Int, Int)), accounts: List(#(Int, Int)))
  /// A round of the account friends' timer (genesis_prime/character/friendship/account_status).
  ForAccountRound
  /// The client's 0x3BF, of account friends: the friendship id and account of each.
  ForAccountLocations(asked: List(#(Int, Int)))
}

/// What the rule carries out, in order.
pub type Effect {
  Send(frame: Frame)
  /// Start the round's timer.
  Start(after_ms: Int)
  /// Read the who table's rows of these characters, and give them back with `reading`.
  Read(character_ids: List(Int), reading: Reading)
}

/// How a 0x597 of a friend or a neighbour is answered.
pub type Answer {
  /// The 0x599 is written now.
  Answered(row: CharacterInfo, online: Bool)
  /// The registry says whether the character of this row is online.
  Lookup(row: CharacterInfo)
  /// No row is held of the character: the store reads it.
  Unread
}

/// The state of a character that has just been loaded, with the rows of its friends and
/// neighbours the store read.
pub fn loaded(cards cards: List(CharacterInfo)) -> State {
  list.fold(cards, State(watched: dict.new(), timer: Away), carded)
}

/// The state with the row of a character that has just become a neighbour.
pub fn carded(state state: State, card card: CharacterInfo) -> State {
  let character_id = store.character_id_number(card.character_id)
  held_as(
    state:,
    character_id:,
    watched: Watched(..watched_of(state:, character_id:), card: Some(card)),
  )
}

/// The name of the friend or neighbour `character_id` as its row was last read, empty when no
/// row is held.
pub fn named(state state: State, character_id character_id: Int) -> String {
  case watched_of(state:, character_id:).card {
    Some(card) -> card.name
    None -> ""
  }
}

/// The character ids of the friends the held list has.
fn friend_ids(held held: List(HeldFriendship)) -> List(Int) {
  friendship.others(held:, such_as: friendship.is_friend)
}

/// The character ids of the friends and the neighbours, each once.
fn watched_ids(
  held held: List(HeldFriendship),
  neighbours listed: List(Neighbour),
) -> List(Int) {
  list.unique(list.append(friend_ids(held:), neighbours.ids(neighbours: listed)))
}

/// Whether the character is a friend or a neighbour.
pub fn is_watched(
  held held: List(HeldFriendship),
  neighbours listed: List(Neighbour),
  character_id character_id: Int,
) -> Bool {
  list.contains(friend_ids(held:), character_id)
  || neighbours.listed(neighbours: listed, character_id:)
}

/// The wait of the first round of the character `own`: its id spreads the characters that entered
/// together over one period. A guess.
pub fn first_delay_ms(own own: Int) -> Int {
  1 + own % round_ms
}

/// The character is in the world, holding `held` and the neighbours `listed`: the rounds start
/// when it has one.
pub fn entered(
  state state: State,
  own own: Int,
  held held: List(HeldFriendship),
  neighbours listed: List(Neighbour),
) -> #(State, List(Effect)) {
  held_changed(
    state: State(..state, timer: Idle),
    own:,
    held:,
    neighbours: listed,
  )
}

/// The held list or the neighbour list is now this. A character that is neither a friend nor a
/// neighbour any more loses what was held of it, a window it left loses what it was told, and
/// the first one of a character in the world starts the rounds.
pub fn held_changed(
  state state: State,
  own own: Int,
  held held: List(HeldFriendship),
  neighbours listed: List(Neighbour),
) -> #(State, List(Effect)) {
  let ids = watched_ids(held:, neighbours: listed)
  let friends = set.from_list(friend_ids(held:))
  let kept =
    dict.take(state.watched, ids)
    |> dict.map_values(fn(character_id, watched) {
      Watched(
        ..watched,
        told: case set.contains(friends, character_id) {
          True -> watched.told
          False -> None
        },
        neighbour_told: case
          neighbours.listed(neighbours: listed, character_id:)
        {
          True -> watched.neighbour_told
          False -> None
        },
      )
    })
  let state = State(..state, watched: kept)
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

/// The round's timer fired: while a friend or a neighbour remains, the next one starts and
/// their rows are read.
pub fn fired(
  state state: State,
  held held: List(HeldFriendship),
  neighbours listed: List(Neighbour),
) -> #(State, List(Effect)) {
  case state.timer, watched_ids(held:, neighbours: listed) {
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

fn watched_of(state state: State, character_id character_id: Int) -> Watched {
  dict.get(state.watched, character_id)
  |> result.unwrap(unknown)
}

fn held_as(
  state state: State,
  character_id character_id: Int,
  watched watched: Watched,
) -> State {
  State(..state, watched: dict.insert(state.watched, character_id, watched))
}

/// The state with the card and `seen` of each row the read found. A row kept from the player is
/// there too, so its character is offline at once, as one whose row the table held and lost
/// (`offline`), however young the table; its card is not read.
fn rows_read(
  state state: State,
  found found: Result(LookedUp(WhoPlayer), Nil),
  now_ms now_ms: Int,
) -> State {
  case found {
    Error(Nil) -> state
    Ok(found) -> {
      let state =
        list.fold(found.hidden, state, fn(state, character_id) {
          let watched = watched_of(state:, character_id:)
          held_as(
            state:,
            character_id:,
            watched: Watched(..watched, seen: Some(found.start)),
          )
        })
      list.fold(found.players, state, fn(state, player) {
        let watched = watched_of(state:, character_id: player.character_id)
        held_as(
          state:,
          character_id: player.character_id,
          watched: Watched(
            ..watched,
            card: Some(card_of(player:, now_ms:)),
            seen: Some(found.start),
          ),
        )
      })
    }
  }
}

/// The rows read, by `key`: none for a table that is gone.
pub fn rows_by(
  found found: Result(LookedUp(WhoPlayer), Nil),
  key key: fn(WhoPlayer) -> Int,
) -> Dict(Int, WhoPlayer) {
  case found {
    Error(Nil) -> dict.new()
    Ok(found) ->
      list.fold(found.players, dict.new(), fn(rows, player) {
        dict.insert(rows, key(player), player)
      })
  }
}

fn rows_by_id(
  found found: Result(LookedUp(WhoPlayer), Nil),
) -> Dict(Int, WhoPlayer) {
  rows_by(found:, key: fn(player) { player.character_id })
}

/// Whether a friend or neighbour with no row in the table read is offline.
fn offline(
  watched watched: Watched,
  found found: Result(LookedUp(WhoPlayer), Nil),
) -> Bool {
  case found {
    Error(Nil) -> False
    Ok(found) -> missing_row_is_offline(seen: watched.seen, found:)
  }
}

/// Whether the player with no row in the table read is offline: the table is old enough to have
/// been told every player again, or it is the one of the start `seen`, which held the row.
pub fn missing_row_is_offline(
  seen seen: Option(Int),
  found found: LookedUp(WhoPlayer),
) -> Bool {
  found.age_ms >= table_wait_ms() || seen == Some(found.start)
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

/// The read of a round, at `now_ms`: what differs from what a window was told is sent.
pub fn round(
  state state: State,
  held held: List(HeldFriendship),
  neighbours listed: List(Neighbour),
  found found: Result(LookedUp(WhoPlayer), Nil),
  now_ms now_ms: Int,
  realm_id realm_id: Int,
) -> #(State, List(Effect)) {
  let state = rows_read(state:, found:, now_ms:)
  let rows = rows_by_id(found:)
  let friends = set.from_list(friend_ids(held:))
  let #(state, sent) =
    list.map_fold(
      watched_ids(held:, neighbours: listed),
      state,
      fn(state, character_id) {
        let before = watched_of(state:, character_id:)
        let read = case dict.get(rows, character_id) {
          Ok(player) -> Some(ToldOnline(level: player.level))
          Error(Nil) ->
            case offline(watched: before, found:) {
              True -> Some(ToldOffline)
              False -> None
            }
        }
        let #(watched, to_friends) = case
          set.contains(friends, character_id),
          read
        {
          True, Some(read) ->
            friend_round(
              watched: before,
              read:,
              character_id:,
              realm_id:,
              now_ms:,
            )
          True, None | False, _ -> #(before, [])
        }
        let #(watched, to_neighbours) = case
          neighbours.find(
            neighbours: listed,
            target: neighbours.ById(character_id:),
          ),
          read
        {
          Ok(neighbour), Some(read) ->
            neighbour_round(watched:, read:, neighbour:, realm_id:, now_ms:)
          Ok(_), None | Error(Nil), _ -> #(watched, [])
        }
        // Most rounds change nothing: what is held is written back only when it does.
        let state = case watched == before {
          True -> state
          False -> held_as(state:, character_id:, watched:)
        }
        #(state, list.append(to_friends, to_neighbours))
      },
    )
  #(state, list.flatten(sent))
}

/// What is held once a window that was told `before` is told `read`: a character that was
/// online and has gone was last there now.
fn gone(
  watched watched: Watched,
  before before: Told,
  read read: Told,
  now_ms now_ms: Int,
) -> Watched {
  case before, read {
    ToldOnline(..), ToldOffline ->
      Watched(..watched, card: option.map(watched.card, last_there(_, now_ms:)))
    ToldOnline(..), ToldOnline(..) | ToldOffline, _ -> watched
  }
}

/// What the friends window is sent of a friend the round read as `read`.
fn friend_round(
  watched watched: Watched,
  read read: Told,
  character_id character_id: Int,
  realm_id realm_id: Int,
  now_ms now_ms: Int,
) -> #(Watched, List(Effect)) {
  case watched.told {
    None -> #(watched, [])
    Some(before) if before == read -> #(watched, [])
    Some(before) -> {
      let sent = case before, read {
        ToldOffline, ToldOnline(..) -> [
          online_changed(realm_id:, character_id:, days: 0.0),
        ]
        ToldOnline(level: was), ToldOnline(level:) if was != level -> [
          Send(Frame(
            message_id: friendship_level_changed.message_id,
            body: bit_stream.must(
              FriendshipLevelChanged(realm_id:, character_id:, level:),
              friendship_level_changed.encode,
            ),
          )),
        ]
        ToldOnline(..), ToldOffline -> [
          online_changed(
            realm_id:,
            character_id:,
            days: last_online.offline_days(last_saved_ms: now_ms, now_ms:),
          ),
        ]
        ToldOnline(..), ToldOnline(..) | ToldOffline, ToldOffline -> []
      }
      #(
        Watched(..gone(watched:, before:, read:, now_ms:), told: Some(read)),
        sent,
      )
    }
  }
}

/// What the neighbours window is sent of a neighbour the round read as `read`: one 0x519 that
/// has the client ask again, when that differs from what it was told.
fn neighbour_round(
  watched watched: Watched,
  read read: Told,
  neighbour neighbour: Neighbour,
  realm_id realm_id: Int,
  now_ms now_ms: Int,
) -> #(Watched, List(Effect)) {
  case watched.neighbour_told {
    None -> #(watched, [])
    Some(before) if before == read -> #(watched, [])
    Some(before) -> #(
      Watched(
        ..gone(watched:, before:, read:, now_ms:),
        neighbour_told: Some(read),
      ),
      [
        Send(neighbours.changed_frame(
          neighbour:,
          change: neighbour_change.AskAgain,
          realm_id:,
        )),
      ],
    )
  }
}

/// The kind of the 0x597 the client's friend entry sends (`opcode.0x597`: the types 0 and 4).
const entry_kind = 2

/// The kind of the 0x597 the client's neighbour entry sends (`opcode.0x519.refresh`).
const neighbour_kind = 4

/// What is held once `asked` is answered with `told`: only the answer to a window's own request
/// reaches that window (`0x1405e2a30`), so another kind's leaves it as it was.
fn told_by(
  watched watched: Watched,
  asked asked: CharacterInfoRequest,
  told told: Told,
) -> Watched {
  case asked.kind {
    kind if kind == entry_kind -> Watched(..watched, told: Some(told))
    kind if kind == neighbour_kind ->
      Watched(..watched, neighbour_told: Some(told))
    _ -> watched
  }
}

/// Whether a window was told the character is online.
fn told_online(watched watched: Watched) -> Bool {
  case watched.told, watched.neighbour_told {
    Some(ToldOnline(..)), _ | _, Some(ToldOnline(..)) -> True
    Some(ToldOffline), Some(ToldOffline)
    | Some(ToldOffline), None
    | None, Some(ToldOffline)
    | None, None
    -> False
  }
}

/// How the 0x597 `asked` of a friend or a neighbour is answered, from the read at `now_ms`; what
/// the answer to a window's own request says is what that window is told.
pub fn informed(
  state state: State,
  asked asked: CharacterInfoRequest,
  found found: Result(LookedUp(WhoPlayer), Nil),
  now_ms now_ms: Int,
) -> #(State, Answer) {
  let character_id = asked.character_id
  let state = rows_read(state:, found:, now_ms:)
  let watched = watched_of(state:, character_id:)
  case dict.get(rows_by_id(found:), character_id), watched.card {
    Ok(player), _ -> {
      let watched =
        told_by(watched:, asked:, told: ToldOnline(level: player.level))
      #(
        held_as(state:, character_id:, watched:),
        Answered(row: card_of(player:, now_ms:), online: True),
      )
    }
    Error(Nil), None -> #(state, Unread)
    Error(Nil), Some(card) ->
      case offline(watched:, found:) {
        False -> #(state, Lookup(row: card))
        True -> {
          // One the client was told is online was last there now.
          let row = case told_online(watched:) {
            True -> last_there(card:, now_ms:)
            False -> card
          }
          let watched =
            Watched(
              ..told_by(watched:, asked:, told: ToldOffline),
              card: Some(row),
            )
          #(
            held_as(state:, character_id:, watched:),
            Answered(row:, online: False),
          )
        }
      }
  }
}

/// The 0x599 of `row` that answers `asked` was written with `online` from the registry's answer:
/// for a friend or a neighbour, the row is held, and a window is told this when it asked.
pub fn presented(
  state state: State,
  held held: List(HeldFriendship),
  neighbours listed: List(Neighbour),
  asked asked: CharacterInfoRequest,
  row row: CharacterInfo,
  online online: Bool,
) -> State {
  let character_id = store.character_id_number(row.character_id)
  case is_watched(held:, neighbours: listed, character_id:) {
    False -> state
    True -> {
      let told = case online {
        True -> ToldOnline(level: row.level)
        False -> ToldOffline
      }
      let watched = watched_of(state:, character_id:)
      held_as(
        state:,
        character_id:,
        watched: Watched(..told_by(watched:, asked:, told:), card: Some(row)),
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
