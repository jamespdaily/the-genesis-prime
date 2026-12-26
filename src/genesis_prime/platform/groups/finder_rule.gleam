//// The group finder's queue, ready checks and matches: a pure part of the groups service's
//// rule (genesis_prime/platform/groups/groups_rule), which holds its state.

import gleam/option.{type Option, None}

/// What a player asks of the finder.
pub type Ask {
  /// Queue for the map of the MatchingGameMap row, with the roles the message gave.
  Queue(matching_game_map_id: Int, roles: Int)
  LeaveQueue
  /// The answer to the ready window.
  Answer(accept: Bool)
  LeaveMatch
}

/// Why the service refuses a queue.
pub type Refusal {
  AlreadyQueued
  InParty
  AlreadyMatched
}

/// Why a player is out of a ready check.
pub type Dropped {
  /// It refused, or did not answer in time.
  Declined
  /// It left the queue, joined a party or left the world.
  Withdrew
}

/// What one player is told of its place in the finder.
pub type Notice {
  Queued(matching_game_map_id: Int, roles: Int)
  Refused(refusal: Refusal)
  LeftQueue
  MatchFound(players: Int)
  MemberAccepted
  DroppedFromCheck(why: Dropped)
  CheckCancelled
  MatchStarted(matching_game_map_id: Int)
  /// The match it is in, shown to a player who enters the world.
  MatchShown(matching_game_map_id: Int)
  MatchLeft
}

/// Where the finder holds a player.
pub type Held {
  Nowhere
  InQueue
  InCheck(number: Int)
  Matched(alone: Bool)
}

/// The most players of a match, how long the ready window stays open and how long the queue
/// waits for a full team.
pub type Settings {
  Settings(team_size: Int, ready_ms: Int, short_ms: Int)
}

pub type Effect(id, card) {
  Tell(to: id, notice: Notice)
  StartTimer(number: Int, after_ms: Int)
  CancelTimer(number: Int)
  /// The players of a match that starts, whom the groups service puts in one party.
  Form(cards: List(card))
  Ignored(why: String)
}

pub opaque type State(id, card) {
  State(settings: Settings, next_number: Int, unused: Option(#(id, card)))
}

pub fn new(settings: Settings) -> State(id, card) {
  State(settings:, next_number: 1, unused: None)
}

pub fn numbering(state: State(id, card), next: Int) -> State(id, card) {
  State(..state, next_number: next)
}

pub fn next_number(state: State(id, card)) -> Int {
  state.next_number
}

pub fn held(state _state: State(id, card), player _player: id) -> Held {
  Nowhere
}

pub fn ask(
  state state: State(id, card),
  player _player: id,
  card _card: card,
  ask _ask: Ask,
  grouped _grouped: Bool,
) -> #(State(id, card), List(Effect(id, card))) {
  #(state, [])
}
