//// What the tests of the neighbour rules share: a player with a home, its neighbour list and its
//// held invite, the client's four requests as the unit forwards them, the answers of the store,
//// the registry and the other connection, and what a step wrote, told and timed. The frames are
//// read with the generated codecs, whose layouts the message tests check against the client's.

import character/world_entry_support
import genesis_prime/character/character.{type State}
import genesis_prime/character/character_ask
import genesis_prime/character/character_rule.{type Out, type Rules, Ask}
import genesis_prime/character/friendship/friend_invite
import genesis_prime/character/message as character_message
import genesis_prime/character/residence/neighbour_invite
import genesis_prime/character/residence/neighbours.{type Neighbour, Neighbour}
import genesis_prime/data/message/friend_window_asked.{type FriendWindowAsked}
import genesis_prime/data/message/neighbour_change.{type NeighbourChange}
import genesis_prime/data/message/neighbour_changed
import genesis_prime/data/message/neighbour_evict_request.{NeighbourEvictRequest}
import genesis_prime/data/message/neighbour_invite_answer.{NeighbourInviteAnswer}
import genesis_prime/data/message/neighbour_invite_request.{
  NeighbourInviteRequest,
}
import genesis_prime/data/message/neighbour_invited.{type NeighbourInvited}
import genesis_prime/data/message/neighbour_level.{type NeighbourLevel}
import genesis_prime/data/message/neighbour_level_request.{NeighbourLevelRequest}
import genesis_prime/data/table/id.{ClassId}
import genesis_prime/link/message as link_message
import genesis_prime/platform/store/store
import genesis_prime/shared/deadline_timer.{type DeadlineTimer}
import genesis_prime/shared/friendship/friend_tell
import genesis_prime/shared/friendship/neighbour_tell
import gleam/list
import gleam/option.{type Option, None}
import support/character_rule_driver_support as driver
import support/visit_support

/// The other player of the tests: its character id and name.
pub const friend_id = 43

pub const friend_name = "Bea Owner"

/// The name of the player under test.
pub const own_name = "Ab Cd"

/// The medic on its own plot, with its residence, holding no neighbour.
pub fn a_resident() -> #(State, Rules) {
  let #(state, _, rules) = visit_support.a_resident()
  #(state, rules)
}

pub fn own_id(state: State) -> Int {
  store.character_id_number(state.character_id)
}

pub fn neighbour(character_id id: Int, name name: String) -> Neighbour {
  Neighbour(character_id: id, name:, level: neighbour_level.Normal)
}

/// The other player as a neighbour.
pub fn friend() -> Neighbour {
  neighbour(character_id: friend_id, name: friend_name)
}

/// `count` neighbours, none the other player.
pub fn many(count count: Int) -> List(Neighbour) {
  list.repeat(Nil, count)
  |> list.index_map(fn(_, index) {
    neighbour(character_id: 1000 + index, name: "Full House")
  })
}

pub fn listing(
  state state: State,
  neighbours listed: List(Neighbour),
) -> State {
  character.State(
    ..state,
    neighbouring: neighbour_invite.State(
      ..state.neighbouring,
      neighbours: listed,
    ),
  )
}

/// `state` holding the other player's invite.
pub fn invited(state state: State) -> State {
  character.State(
    ..state,
    neighbouring: neighbour_invite.State(
      ..state.neighbouring,
      invite: option.Some(neighbour_invite.Held(from: friend_sender())),
    ),
  )
}

pub fn friend_sender() -> neighbour_tell.Sender {
  neighbour_tell.Sender(character_id: friend_id, name: friend_name)
}

/// The other player's row, as an accept and the tell of one give it.
pub fn friend_card() -> store.CharacterInfo {
  store.CharacterInfo(
    character_id: store.character_id(friend_id),
    name: friend_name,
    faction_id: 167,
    class_id: ClassId(1),
    path: 0,
    level: 9,
    last_saved_ms: 1,
  )
}

// ---- the inputs ----

pub fn invite_named(name name: String) -> FriendWindowAsked {
  invite(realm_id: 0, character_id: 0, name:)
}

pub fn invite(
  realm_id realm_id: Int,
  character_id character_id: Int,
  name name: String,
) -> FriendWindowAsked {
  friend_window_asked.NeighbourInviteRequest(message: NeighbourInviteRequest(
    realm_id:,
    character_id:,
    name:,
  ))
}

pub fn answer(accept accept: Int) -> FriendWindowAsked {
  friend_window_asked.NeighbourInviteAnswer(message: NeighbourInviteAnswer(
    accept:,
  ))
}

pub fn evict(
  realm_id realm_id: Int,
  character_id character_id: Int,
  name name: String,
) -> FriendWindowAsked {
  friend_window_asked.NeighbourEvictRequest(message: NeighbourEvictRequest(
    realm_id:,
    character_id:,
    name:,
  ))
}

pub fn level(
  realm_id realm_id: Int,
  character_id character_id: Int,
  name name: String,
  level level: NeighbourLevel,
) -> FriendWindowAsked {
  friend_window_asked.NeighbourLevelRequest(message: NeighbourLevelRequest(
    realm_id:,
    character_id:,
    name:,
    level:,
  ))
}

/// The step on the store's answer to whose home was asked for.
pub fn home_answered(
  state state: State,
  rules rules: Rules,
  answer answer: store.HomeAnswer,
) -> #(State, List(Out)) {
  visit_support.answered(state:, rules:, answer:)
}

/// The step on an ask that got this outcome.
pub fn outcome(
  state state: State,
  rules rules: Rules,
  outcome outcome: character_ask.Outcome,
) -> #(State, List(Out)) {
  step(state:, rules:, message: character_message.Answered(outcome:))
}

/// The step on the store's answer to a write of the neighbour links.
pub fn written(
  state state: State,
  rules rules: Rules,
  answer answer: store.NeighbourAnswer,
) -> #(State, List(Out)) {
  outcome(
    state:,
    rules:,
    outcome: character_ask.Answered(store.ForNeighbours(answer)),
  )
}

/// The step on a tell of the neighbour links from the other player, for the character `to`.
pub fn told_for(
  state state: State,
  rules rules: Rules,
  to to: Int,
  news news: neighbour_tell.News,
) -> #(State, List(Out)) {
  step(
    state:,
    rules:,
    message: character_message.FriendTold(
      tell: friend_tell.Neighbour(tell: neighbour_tell.Tell(
        to:,
        from: friend_sender(),
        news:,
      )),
    ),
  )
}

/// `told_for` the player under test.
pub fn told(
  state state: State,
  rules rules: Rules,
  news news: neighbour_tell.News,
) -> #(State, List(Out)) {
  told_for(state:, rules:, to: own_id(state), news:)
}

pub fn step(
  state state: State,
  rules rules: Rules,
  message message: character_message.Message,
) -> #(State, List(Out)) {
  character_rule.step(state:, rules:, now: world_entry_support.now(), message:)
}

/// The invite's timer fired.
pub fn timed_out(
  state state: State,
  rules rules: Rules,
) -> #(State, List(Out)) {
  step(
    state:,
    rules:,
    message: character_message.Timer(character_message.NeighbourInviteTimer),
  )
}

// ---- what a step did ----

/// The 0x0536 codes and names the outs write.
pub fn results(outs outs: List(Out)) -> List(#(Int, String)) {
  visit_support.results(outs:)
}

/// The 0x0519 messages the outs write, as the change, the character and its level.
pub fn changes(
  outs outs: List(Out),
) -> List(#(NeighbourChange, Int, NeighbourLevel)) {
  list.filter_map(driver.all_frames(outs), fn(frame) {
    case frame.message_id == neighbour_changed.message_id {
      True -> {
        let assert Ok(changed) = neighbour_changed.decode(frame.body)
          as "a change the rule wrote decodes"
        Ok(#(changed.change, changed.entry.character_id, changed.entry.level))
      }
      False -> Error(Nil)
    }
  })
}

/// The 0x0514 invites the outs write.
pub fn shown(outs outs: List(Out)) -> List(NeighbourInvited) {
  list.filter_map(driver.all_frames(outs), fn(frame) {
    case frame.message_id == neighbour_invited.message_id {
      True -> {
        let assert Ok(invite) = neighbour_invited.decode(frame.body)
          as "an invite the rule wrote decodes"
        Ok(invite)
      }
      False -> Error(Nil)
    }
  })
}

/// The tells of the neighbour links the outs send.
pub fn tells(outs outs: List(Out)) -> List(neighbour_tell.Tell) {
  list.filter_map(outs, fn(out) {
    case out {
      character_rule.Invited(effect: friend_invite.TellWatched(
        tell: friend_tell.Neighbour(tell:),
        ..,
      )) -> Ok(tell)
      _ -> Error(Nil)
    }
  })
}

/// A tell of the player under test to the other player with this news.
pub fn telling(
  state state: State,
  news news: neighbour_tell.News,
) -> neighbour_tell.Tell {
  neighbour_tell.Tell(
    to: friend_id,
    from: neighbour_tell.Sender(character_id: own_id(state), name: own_name),
    news:,
  )
}

/// What the outs do with the invite's timer.
pub fn timers(outs outs: List(Out)) -> List(DeadlineTimer) {
  list.filter_map(outs, fn(out) {
    case out {
      character_rule.MovesDeadline(
        timer: character_rule.OfNeighbourInvite,
        move:,
      ) -> Ok(move)
      _ -> Error(Nil)
    }
  })
}

/// The writes of the neighbour links the outs ask.
pub fn writes(outs outs: List(Out)) -> List(store.NeighbourRequest) {
  list.filter_map(outs, fn(out) {
    case out {
      Ask(request: store.Neighbours(request:), ..) -> Ok(request)
      _ -> Error(Nil)
    }
  })
}

/// Whose home the outs ask.
pub fn finds(outs outs: List(Out)) -> List(store.HomeBy) {
  list.filter_map(outs, fn(out) {
    case out {
      Ask(request: store.Homes(store.FindHome(by:, ..)), ..) -> Ok(by)
      _ -> Error(Nil)
    }
  })
}

/// Whether the client's intent is settled by the outs.
pub fn settled(outs outs: List(Out)) -> Bool {
  list.any(outs, fn(out) {
    case out {
      character_rule.ToLink(link_message.Settled(seq: 1, ..)) -> True
      _ -> False
    }
  })
}

/// Whether the outs end the connection.
pub fn ends(outs outs: List(Out)) -> Bool {
  driver.ends(outs:)
}

/// The invite held, as the id of its sender.
pub fn holds(state state: State) -> Option(Int) {
  case state.neighbouring.invite {
    option.Some(neighbour_invite.Held(from:)) -> option.Some(from.character_id)
    None -> None
  }
}
