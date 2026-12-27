//// The invite that makes two characters neighbours (0x0512, 0x0513, 0x0514): the order it is
//// judged in, the one invite the invited player's character holds, and how it ends (layer: rule
//// of the character; no process). The inviter holds nothing: the registry says whether the
//// invited player is online, and every tell goes by name (genesis_prime/shared/friendship/
//// neighbour_tell).
////
//// ```
//// 0x0512 ─▶ the store (whose home) ─▶ the registry (online) ─▶ `Invite` told
//// `Invite` ─▶ held, 0x0514, timer
//// 0x0513 accept ─▶ the store ─▶ 0x0536, 0x0519, and `Accepted` told
//// 0x0513 decline, the timer, a camp, a failed entry ─▶ the invite ends
//// ```
////
//// - The client keeps only the last invite, and its answer names no inviter, so a character
////   holds one (`opcode.0x513`).
//// - Both need a home; neighbours may be of either faction (official patch notes 1.6.2).
//// - The code of each refusal is one the client has a text for (`opcode.0x536.neighbour`).

import genesis_prime/character/residence/decor
import genesis_prime/character/residence/neighbours.{
  type Effect, type Neighbour, ById, ByName, CancelsTimer, Log, Send,
  StartsTimer, Tell,
}
import genesis_prime/character/residence/visit
import genesis_prime/data/message/bit_stream
import genesis_prime/data/message/neighbour_change
import genesis_prime/data/message/neighbour_invite_request.{
  type NeighbourInviteRequest,
}
import genesis_prime/data/message/neighbour_invited.{NeighbourInvited}
import genesis_prime/data/message/neighbour_level.{type NeighbourLevel}
import genesis_prime/platform/socket/frame.{type Frame, Frame}
import genesis_prime/platform/step/step.{LogWarning}
import genesis_prime/platform/store/store
import genesis_prime/shared/friendship/neighbour_tell.{
  type Sender, type Tell, Sender,
}
import gleam/list
import gleam/option.{type Option, None, Some}

/// How long an invite waits for its answer, in milliseconds: another server's value, a guess, as
/// the client holds none.
pub const timeout_ms = 60_000

/// HousingResult codes (`HousingLib.HousingResult`, `opcode.0x536.neighbour`).
const failed = 1

const offline = 4

const no_such_player = 6

const invalid_player = 7

const already_neighbour = 8

const no_invite = 9

const list_full = 11

const expired = 12

const declined = 13

const accepted = 16

const already_invited = 19

const ignoring = 43

const ignored = 44

/// The invite a character holds: who sent it.
pub type Held {
  Held(from: Sender)
}

/// What a character holds of its neighbours: the list and the one invite waiting for its answer.
pub type State {
  State(neighbours: List(Neighbour), invite: Option(Held))
}

/// What a character holds once loaded: the list the store read, and no invite.
pub fn loaded(held held: List(store.HeldNeighbour)) -> State {
  State(neighbours: neighbours.loaded(held:), invite: None)
}

/// What the client's 0x0512 comes to before the store is asked.
pub type Asked {
  Refused(frame: Frame)
  /// The store is asked whose home `by` names; `name` is what the player typed.
  Finds(by: store.HomeBy, name: String)
}

/// What the store's answer about the named player comes to.
pub type Found {
  Stops(frame: Frame)
  /// The registry says whether `name`, the character `target`, is online.
  LooksUp(name: String, target: Int)
}

/// What the client's answer to the held invite comes to.
pub type Answered {
  Settled(held: Option(Held), effects: List(Effect))
  /// The store is asked to make the link with `inviter`.
  Accepting(inviter: Sender, effects: List(Effect))
}

/// What a tell leaves: the held invite, the list, the card of a neighbour that joined it and
/// the effects.
pub type Told {
  Told(
    held: Option(Held),
    neighbours: List(Neighbour),
    card: Option(store.CharacterInfo),
    effects: List(Effect),
  )
}

fn result(code code: Int, name name: String) -> Effect {
  Send(frame: neighbours.result_frame(code:, name:))
}

/// The client's 0x0512 from the character `own`, which holds a home when `has_home`.
pub fn asked(
  message message: NeighbourInviteRequest,
  own own: Sender,
  has_home has_home: Bool,
  own_realm own_realm: Int,
) -> Asked {
  case
    has_home,
    neighbours.named(
      realm_id: message.realm_id,
      character_id: message.character_id,
      name: message.name,
      own_realm:,
    )
  {
    False, _ -> refused(decor.no_home, "")
    True, Error(Nil) -> refused(invalid_player, "")
    True, Ok(ByName(name:)) ->
      sought(visit.named(name:, own_name: own.name), name)
    True, Ok(ById(character_id:)) ->
      sought(visit.numbered(id: character_id, own_id: own.character_id), "")
  }
}

fn refused(code: Int, name: String) -> Asked {
  Refused(frame: neighbours.result_frame(code:, name:))
}

fn sought(whom: visit.Whom, name: String) -> Asked {
  case whom {
    visit.Oneself -> refused(invalid_player, "")
    visit.Unnameable -> refused(no_such_player, name)
    visit.Another(by:) -> Finds(by:, name:)
  }
}

/// The store's answer to whose home was asked for, `None` when it gave none, judged against the
/// list and the characters `ignoring_ids` the player ignores.
pub fn found(
  answer answer: Option(store.HomeAnswer),
  by by: store.HomeBy,
  name name: String,
  neighbours held: List(Neighbour),
  ignored_ids ignored_ids: List(Int),
) -> Found {
  let stops = fn(code, name) {
    Stops(frame: neighbours.result_frame(code:, name:))
  }
  case answer {
    None -> stops(failed, "")
    Some(store.NoOwner) ->
      case by {
        store.ByName(..) -> stops(no_such_player, name)
        store.ByCharacter(..) | store.ByResidence(..) ->
          stops(invalid_player, "")
      }
    Some(store.NoHome(owner_name:)) -> stops(decor.no_home, owner_name)
    Some(store.HomeFound(home:, ignored: True)) ->
      stops(ignored, home.owner_name)
    Some(store.HomeFound(home:, ignored: False)) -> {
      let target = store.character_id_number(home.owner)
      case
        neighbours.listed(neighbours: held, character_id: target),
        list.contains(ignored_ids, target),
        list.length(held) >= neighbours.limit
      {
        True, _, _ -> stops(already_neighbour, home.owner_name)
        False, True, _ -> stops(ignoring, home.owner_name)
        False, False, True -> stops(list_full, "")
        False, False, False -> LooksUp(name: home.owner_name, target:)
      }
    }
    Some(store.HomeRead(..)) ->
      panic as "the store answered whose home with a read of one"
  }
}

/// The registry's answer: the invite is told, or the player is not online.
pub fn looked_up(
  name name: String,
  target target: Int,
  online online: Bool,
  own own: Sender,
) -> List(Effect) {
  case online {
    True -> [
      tell(to: name, id: target, own:, news: neighbour_tell.Invite(name:)),
    ]
    False -> [result(offline, name)]
  }
}

fn tell(
  to name: String,
  id id: Int,
  own own: Sender,
  news news: neighbour_tell.News,
) -> Effect {
  Tell(name:, tell: neighbour_tell.Tell(to: id, from: own, news:))
}

/// The answer to an `Invite` that reaches no character of its name, or nothing for another
/// tell: the player is not online.
pub fn not_here(tell tell: Tell) -> List(Effect) {
  case tell.news {
    neighbour_tell.Invite(name:) -> [
      Tell(
        name: tell.from.name,
        tell: neighbour_tell.Tell(
          to: tell.from.character_id,
          from: Sender(character_id: tell.to, name:),
          news: neighbour_tell.Refused(code: offline, name:),
        ),
      ),
    ]
    neighbour_tell.Refused(..)
    | neighbour_tell.Accepted(..)
    | neighbour_tell.Declined
    | neighbour_tell.Expired
    | neighbour_tell.Removed -> []
  }
}

/// A tell of the neighbour links that reaches the character `own`, holding `held` and the list
/// `listed`.
pub fn told(
  tell incoming: Tell,
  held held: Option(Held),
  neighbours listed: List(Neighbour),
  own own: Sender,
  realm_id realm_id: Int,
) -> Told {
  let kept = fn(effects) {
    Told(held:, neighbours: listed, card: None, effects:)
  }
  case incoming.to == own.character_id, incoming.news {
    False, neighbour_tell.Invite(..) -> kept(not_here(incoming))
    False, _ ->
      kept([
        Log(
          level: LogWarning,
          text: "a tell of a neighbour link is for another character, and is dropped",
        ),
      ])
    True, neighbour_tell.Invite(..) ->
      invited(from: incoming.from, held:, neighbours: listed, own:, realm_id:)
    True, neighbour_tell.Refused(code:, name:) -> kept([result(code, name)])
    True, neighbour_tell.Accepted(card:, level:) ->
      accepted_by(
        from: incoming.from,
        card:,
        level:,
        held:,
        neighbours: listed,
        realm_id:,
      )
    True, neighbour_tell.Declined ->
      kept([result(declined, incoming.from.name)])
    True, neighbour_tell.Expired -> kept([result(expired, "")])
    True, neighbour_tell.Removed -> {
      let #(listed, effects) =
        neighbours.removed(
          neighbours: listed,
          from: incoming.from.character_id,
          realm_id:,
        )
      Told(held:, neighbours: listed, card: None, effects:)
    }
  }
}

/// The invite of `from` held and shown, or refused: a character that holds one already, or
/// whose list is full.
fn invited(
  from from: Sender,
  held held: Option(Held),
  neighbours listed: List(Neighbour),
  own own: Sender,
  realm_id realm_id: Int,
) -> Told {
  let refused = fn(code) {
    Told(held:, neighbours: listed, card: None, effects: [
      tell(
        to: from.name,
        id: from.character_id,
        own:,
        news: neighbour_tell.Refused(code:, name: own.name),
      ),
    ])
  }
  case held, list.length(listed) >= neighbours.limit {
    Some(_), _ -> refused(already_invited)
    None, True -> refused(list_full)
    None, False ->
      Told(held: Some(Held(from:)), neighbours: listed, card: None, effects: [
        Send(frame: invited_frame(from:, realm_id:)),
        StartsTimer,
      ])
  }
}

fn invited_frame(from from: Sender, realm_id realm_id: Int) -> Frame {
  Frame(
    message_id: neighbour_invited.message_id,
    body: bit_stream.must(
      NeighbourInvited(
        realm_id:,
        character_id: from.character_id,
        name: from.name,
      ),
      neighbour_invited.encode,
    ),
  )
}

/// The invited player accepted: the neighbour joins the list, and an invite the inviter holds
/// from it ends, since the two are neighbours.
fn accepted_by(
  from from: Sender,
  card card: store.CharacterInfo,
  level level: NeighbourLevel,
  held held: Option(Held),
  neighbours listed: List(Neighbour),
  realm_id realm_id: Int,
) -> Told {
  let neighbour = neighbours.of(held: store.HeldNeighbour(card:, level:))
  let #(held, crossed) = case held {
    Some(Held(from: other)) if other.character_id == from.character_id -> #(
      None,
      [CancelsTimer, result(accepted, "")],
    )
    Some(_) | None -> #(held, [])
  }
  Told(
    held:,
    neighbours: neighbours.joined(neighbours: listed, neighbour:),
    card: Some(card),
    effects: [
      result(accepted, from.name),
      Send(frame: neighbours.changed_frame(
        neighbour:,
        change: neighbour_change.Added,
        realm_id:,
      )),
      ..crossed
    ],
  )
}

/// The client's 0x0513.
pub fn answered(
  accept accept: Int,
  held held: Option(Held),
  own own: Sender,
) -> Answered {
  case held, accept {
    None, _ -> Settled(held: None, effects: [result(no_invite, "")])
    Some(Held(from:)), 1 -> Accepting(inviter: from, effects: [CancelsTimer])
    Some(Held(from:)), _ ->
      Settled(held: None, effects: [
        CancelsTimer,
        result(declined, ""),
        tell(
          to: from.name,
          id: from.character_id,
          own:,
          news: neighbour_tell.Declined,
        ),
      ])
  }
}

/// The store's answer to the accept of the invite `inviter` sent, or `Error` when the answer is
/// none an accept has. `card` is the accepter, as the inviter is told of it.
pub fn accept_answered(
  answer answer: store.NeighbourAnswer,
  neighbours listed: List(Neighbour),
  inviter inviter: Sender,
  card card: store.CharacterInfo,
  realm_id realm_id: Int,
) -> Result(#(List(Neighbour), Option(store.CharacterInfo), List(Effect)), Nil) {
  let own =
    Sender(
      character_id: store.character_id_number(card.character_id),
      name: card.name,
    )
  let told = fn(news) {
    tell(to: inviter.name, id: inviter.character_id, own:, news:)
  }
  let kept = fn(effects) { Ok(#(listed, None, effects)) }
  case answer {
    store.NeighbourAccepted(neighbour: held, their_level:) -> {
      let neighbour = neighbours.of(held:)
      Ok(
        #(neighbours.joined(neighbours: listed, neighbour:), Some(held.card), [
          result(accepted, ""),
          Send(frame: neighbours.changed_frame(
            neighbour:,
            change: neighbour_change.Added,
            realm_id:,
          )),
          told(neighbour_tell.Accepted(card:, level: their_level)),
        ]),
      )
    }
    store.NeighbourListFull(role: store.Accepter) ->
      kept([result(list_full, "")])
    store.NeighbourListFull(role: store.Inviter) ->
      kept([
        result(list_full, inviter.name),
        told(neighbour_tell.Refused(code: list_full, name: "")),
      ])
    store.NeighbourGone -> kept([result(no_such_player, inviter.name)])
    store.NeighbourNotHeld -> kept([neighbours.old_login("accepted")])
    store.NeighbourEvicted | store.NeighbourLevelSet | store.NeighbourMissing ->
      Error(Nil)
  }
}

/// The invite ran out: both are told.
pub fn due(held held: Option(Held), own own: Sender) -> List(Effect) {
  case held {
    None -> []
    Some(Held(from:)) -> [
      result(expired, ""),
      tell(
        to: from.name,
        id: from.character_id,
        own:,
        news: neighbour_tell.Expired,
      ),
    ]
  }
}

/// The character camps, or no map takes it: the invite ends, its timer too, and the inviter is
/// told it expired.
pub fn left(held held: Option(Held), own own: Sender) -> List(Effect) {
  case held {
    None -> []
    Some(Held(from:)) -> [
      CancelsTimer,
      tell(
        to: from.name,
        id: from.character_id,
        own:,
        news: neighbour_tell.Expired,
      ),
    ]
  }
}
