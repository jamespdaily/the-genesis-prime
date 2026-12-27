//// A character's neighbour list: what the client is sent of it (0x0507, 0x0519), an evict
//// (0x0515) and a level (0x0518) (layer: rule of the character; no process). The store holds
//// the links, each two rows made and deleted together; the character holds its own list from the
//// load (`residence_neighbour`). The invite that makes a link is
//// genesis_prime/character/residence/neighbour_invite.
////
//// ```
//// load ─▶ list ─▶ 0x0507, once for each play
//// 0x0515 ─▶ the store ─▶ 0x0519 removed, and `Removed` told to the other
//// 0x0518 ─▶ the store ─▶ 0x0519 level set
//// ```
////
//// - The client files an entry by its first value and removes by it, so that is the neighbour's
////   character id (`opcode.0x507.entry`).
//// - A target is found by its identity, or by its name without regard to case, among the held
////   entries only (`opcode.0x515`, `opcode.0x518`).
//// - The levels are Normal and Roommate; Account is refused (`HousingLib.NeighborPermissionLevel`).

import genesis_prime/character/character_name
import genesis_prime/character/residence/decor
import genesis_prime/data/gap
import genesis_prime/data/message/bit_stream
import genesis_prime/data/message/neighbour_change.{type NeighbourChange}
import genesis_prime/data/message/neighbour_changed.{NeighbourChanged}
import genesis_prime/data/message/neighbour_entry.{
  type NeighbourEntry, NeighbourEntry,
}
import genesis_prime/data/message/neighbour_evict_request.{
  type NeighbourEvictRequest,
}
import genesis_prime/data/message/neighbour_level.{type NeighbourLevel}
import genesis_prime/data/message/neighbour_level_request.{
  type NeighbourLevelRequest,
}
import genesis_prime/data/message/neighbour_list.{NeighbourList}
import genesis_prime/platform/socket/frame.{type Frame, Frame}
import genesis_prime/platform/step/step.{type LogLevel, LogWarning}
import genesis_prime/platform/store/store.{type HeldNeighbour}
import genesis_prime/shared/friendship/neighbour_tell
import gleam/list
import gleam/result

/// The most neighbours a home holds: the limit a retail record states (IGN's wiki, Housing,
/// 2014), which no client fact gives.
pub const limit = 25

/// HousingResult codes (`HousingLib.HousingResult`, `opcode.0x536.neighbour`).
pub const invalid_player = 7

const bad_level = 14

/// One neighbour as the character holds it: `level` is what the character's own home gives it.
pub type Neighbour {
  Neighbour(character_id: Int, name: String, level: NeighbourLevel)
}

/// The one target of a message of the neighbour list.
pub type Target {
  ByName(name: String)
  ById(character_id: Int)
}

/// What the neighbour rules carry out, in order.
pub type Effect {
  Send(frame: Frame)
  Log(level: LogLevel, text: String)
  /// Tell the character this name is the name of, through a one-shot watch.
  Tell(name: String, tell: neighbour_tell.Tell)
  /// Start the timer of the held invite.
  StartsTimer
  CancelsTimer
}

/// The effect that tells `to` this news from `from`.
pub fn tell(
  to to: neighbour_tell.Sender,
  from from: neighbour_tell.Sender,
  news news: neighbour_tell.News,
) -> Effect {
  Tell(
    name: to.name,
    tell: neighbour_tell.Tell(to: to.character_id, from:, news:),
  )
}

/// What a press that changes the list comes to before the store is asked.
pub type Judged {
  Refused(frame: Frame)
  Evicts(neighbour: Neighbour)
  Sets(neighbour: Neighbour, level: NeighbourLevel)
}

/// The target a message names by its identity (`realm_id`, `character_id`) or by `name`: an
/// error for both, neither, or an identity of another realm.
pub fn target(
  realm_id realm_id: Int,
  character_id character_id: Int,
  name name: String,
  own_realm own_realm: Int,
) -> Result(Target, Nil) {
  case realm_id, character_id, name {
    0, 0, "" -> Error(Nil)
    0, 0, name -> Ok(ByName(name:))
    realm, id, "" if realm == own_realm -> Ok(ById(character_id: id))
    _, _, _ -> Error(Nil)
  }
}

/// The neighbour a character's card and level make.
pub fn of(held held: HeldNeighbour) -> Neighbour {
  Neighbour(
    character_id: store.character_id_number(held.card.character_id),
    name: held.card.name,
    level: held.level,
  )
}

pub fn ids(neighbours neighbours: List(Neighbour)) -> List(Int) {
  list.map(neighbours, fn(neighbour) { neighbour.character_id })
}

pub fn listed(
  neighbours neighbours: List(Neighbour),
  character_id character_id: Int,
) -> Bool {
  result.is_ok(find(neighbours:, target: ById(character_id:)))
}

/// The held entry `target` names.
pub fn find(
  neighbours neighbours: List(Neighbour),
  target target: Target,
) -> Result(Neighbour, Nil) {
  list.find(neighbours, fn(neighbour) {
    case target {
      ById(character_id:) -> neighbour.character_id == character_id
      ByName(name:) ->
        character_name.fold(name: neighbour.name) == character_name.fold(name:)
    }
  })
}

/// The list with `neighbour` in it, in place of the entry it had.
pub fn joined(
  neighbours neighbours: List(Neighbour),
  neighbour neighbour: Neighbour,
) -> List(Neighbour) {
  list.append(without(neighbours:, character_id: neighbour.character_id), [
    neighbour,
  ])
}

fn without(
  neighbours neighbours: List(Neighbour),
  character_id character_id: Int,
) -> List(Neighbour) {
  list.filter(neighbours, fn(held) { held.character_id != character_id })
}

fn entry(neighbour: Neighbour, realm_id: Int) -> NeighbourEntry {
  NeighbourEntry(
    key: neighbour.character_id,
    unread_2: 0,
    realm_id:,
    character_id: neighbour.character_id,
    level: neighbour.level,
  )
}

/// The 0x0507 of the whole list, sent with a count of 0 too: the client keeps the list of the
/// character it played before.
pub fn list_frame(
  neighbours neighbours: List(Neighbour),
  realm_id realm_id: Int,
) -> Frame {
  Frame(
    message_id: neighbour_list.message_id,
    body: bit_stream.must(
      NeighbourList(neighbours: list.map(neighbours, entry(_, realm_id))),
      neighbour_list.encode,
    ),
  )
}

/// The 0x0519 of one change of the list.
pub fn changed_frame(
  neighbour neighbour: Neighbour,
  change change: NeighbourChange,
  realm_id realm_id: Int,
) -> Frame {
  Frame(
    message_id: neighbour_changed.message_id,
    body: bit_stream.must(
      NeighbourChanged(entry: entry(neighbour, realm_id), change:),
      neighbour_changed.encode,
    ),
  )
}

/// The held entry a message names, or the 0x0536 that refuses it: 7 with the typed name, and an
/// empty name for a target given by identity or one the client cannot send.
fn held_target(
  neighbours: List(Neighbour),
  realm_id: Int,
  character_id: Int,
  name: String,
  own_realm: Int,
) -> Result(Neighbour, Frame) {
  case target(realm_id:, character_id:, name:, own_realm:) {
    Error(Nil) ->
      Error(decor.named_result_frame(code: invalid_player, name: ""))
    Ok(target) ->
      find(neighbours:, target:)
      |> result.replace_error(decor.named_result_frame(
        code: invalid_player,
        name:,
      ))
  }
}

/// The client's 0x0515.
pub fn evict_asked(
  neighbours neighbours: List(Neighbour),
  message message: NeighbourEvictRequest,
  own_realm own_realm: Int,
) -> Judged {
  case
    held_target(
      neighbours,
      message.realm_id,
      message.character_id,
      message.name,
      own_realm,
    )
  {
    Ok(neighbour) -> Evicts(neighbour:)
    Error(frame) -> Refused(frame:)
  }
}

/// The client's 0x0518.
pub fn level_asked(
  neighbours neighbours: List(Neighbour),
  message message: NeighbourLevelRequest,
  own_realm own_realm: Int,
) -> Judged {
  case
    held_target(
      neighbours,
      message.realm_id,
      message.character_id,
      message.name,
      own_realm,
    )
  {
    Error(frame) -> Refused(frame:)
    Ok(neighbour) ->
      case message.level {
        neighbour_level.Normal | neighbour_level.Roommate ->
          Sets(neighbour:, level: message.level)
        neighbour_level.Account | neighbour_level.Other(..) ->
          Refused(frame: decor.named_result_frame(code: bad_level, name: ""))
      }
  }
}

/// The log line of a write the store refused to a login a later one replaced.
pub fn old_login(what what: String) -> Effect {
  Log(
    level: LogWarning,
    text: "a later login holds the character, so nothing was " <> what,
  )
}

/// The store's answer to the evict of `neighbour` by `own`, or `Error` when the answer is none
/// an evict has. Both lists lose the link, and the other is told.
pub fn evicted(
  neighbours neighbours: List(Neighbour),
  neighbour neighbour: Neighbour,
  own own: neighbour_tell.Sender,
  answer answer: store.NeighbourAnswer,
  realm_id realm_id: Int,
) -> Result(#(List(Neighbour), List(Effect)), Nil) {
  case answer {
    store.NeighbourEvicted -> {
      let #(neighbours, removal) = dropped(neighbours, neighbour, realm_id)
      let other =
        neighbour_tell.Sender(
          character_id: neighbour.character_id,
          name: neighbour.name,
        )
      Ok(
        #(neighbours, [
          removal,
          tell(to: other, from: own, news: neighbour_tell.Removed),
        ]),
      )
    }
    store.NeighbourNotHeld -> Ok(#(neighbours, [old_login("evicted")]))
    store.NeighbourAccepted(..)
    | store.NeighbourListFull(..)
    | store.NeighbourGone
    | store.NeighbourLevelSet
    | store.NeighbourMissing -> Error(Nil)
  }
}

/// The store's answer to the save of the level of `neighbour`. A neighbour that evicted the
/// player, or is deleted, has no row: the entry leaves the list.
pub fn level_saved(
  neighbours neighbours: List(Neighbour),
  neighbour neighbour: Neighbour,
  level level: NeighbourLevel,
  answer answer: store.NeighbourAnswer,
  realm_id realm_id: Int,
) -> Result(#(List(Neighbour), List(Effect)), Nil) {
  case answer {
    store.NeighbourLevelSet -> {
      let neighbour = Neighbour(..neighbour, level:)
      Ok(
        #(joined(neighbours:, neighbour:), [
          Send(frame: changed_frame(
            neighbour:,
            change: neighbour_change.LevelSet,
            realm_id:,
          )),
        ]),
      )
    }
    store.NeighbourMissing -> {
      let #(neighbours, removal) = dropped(neighbours, neighbour, realm_id)
      Ok(
        #(neighbours, [
          Send(frame: decor.named_result_frame(
            code: invalid_player,
            name: neighbour.name,
          )),
          removal,
        ]),
      )
    }
    store.NeighbourNotHeld -> Ok(#(neighbours, [old_login("set")]))
    store.NeighbourAccepted(..)
    | store.NeighbourListFull(..)
    | store.NeighbourGone
    | store.NeighbourEvicted -> Error(Nil)
  }
}

/// The character `from` evicted this one: the entry leaves the list, if it is held.
pub fn removed(
  neighbours neighbours: List(Neighbour),
  from from: Int,
  realm_id realm_id: Int,
) -> #(List(Neighbour), List(Effect)) {
  case find(neighbours:, target: ById(character_id: from)) {
    Error(Nil) -> #(neighbours, [])
    Ok(neighbour) -> {
      let #(neighbours, removal) = dropped(neighbours, neighbour, realm_id)
      #(neighbours, [removal])
    }
  }
}

/// The list without `neighbour`, and the 0x0519 that takes it from the client's.
fn dropped(
  neighbours: List(Neighbour),
  neighbour: Neighbour,
  realm_id: Int,
) -> #(List(Neighbour), Effect) {
  #(
    without(neighbours:, character_id: neighbour.character_id),
    Send(frame: changed_frame(
      neighbour:,
      change: neighbour_change.Removed,
      realm_id:,
    )),
  )
}

/// What the neighbour links leave out, and what they guess.
pub fn gaps() -> List(gap.Entry) {
  list.map(
    [
      "a level is stored and shown, but gives no right on a plot: a roommate cannot decorate",
      "an evicted visitor stays on the plot, since every home is open",
      "the level Account (2) is refused, and a player's own other characters are not made roommates",
      "the achievement for the first neighbour (Achievement 4887, type 109) is not counted",
      "half of a surrogate pair in a typed name ends the connection at the decode, as for a friend's name",
      "a tell to a player who is between two maps finds nobody, so an accept or an evict by the other reaches that player's window only at the next login",
      "the server's choices, marked guesses: an invite waits 60 seconds (another server's value) and an open one is kept over a map change; a decline answers 13 with an empty name, a timeout 12 to both, an invited player who leaves 12 to the inviter; an accept still makes the link when the inviter has left",
    ],
    fn(missing) { gap.Entry(area: "Neighbours", missing:) },
  )
}
