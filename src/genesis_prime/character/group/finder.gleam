//// A character's side of the group finder.

import genesis_prime/data/message/finder_asked.{type FinderAsked}
import genesis_prime/data/table/loader/store as table_store
import genesis_prime/platform/address/map_id.{type MapId}
import genesis_prime/platform/groups/finder_rule
import genesis_prime/platform/socket/frame.{type Frame}
import genesis_prime/platform/step/step.{type LogLevel}
import gleam/option.{type Option}

/// What the client holds of the finder.
pub type State {
  Nowhere
  Queued
  Checking
  Matched(match: Match)
}

/// The match the player is in: its MatchingGameMap row and dungeon copy, whether the player
/// stands in it, whether it is leaving it by the match panel and whether a move into it is owed.
pub type Match {
  Match(
    matching_game_map_id: Int,
    copy: MapId,
    inside: Bool,
    leaving: Bool,
    owed: Bool,
  )
}

/// What the feature reads of the player as the client asks something.
pub type Player {
  Player(
    tables: table_store.Tables,
    level: Int,
    class_id: Int,
    dead: Bool,
    stands: Option(MapId),
  )
}

pub type Effect {
  Log(level: LogLevel, text: String)
  Send(frame: Frame)
  ToService(ask: finder_rule.Ask)
  /// The player is moved into the match's copy `copy`, after the copy is asked to reset when
  /// `reset`.
  Enters(copy: MapId, reset: Bool)
  MovesOut
}

pub fn new() -> State {
  Nowhere
}

pub fn asked(
  state state: State,
  player _player: Player,
  up _up: Bool,
  asked _asked: FinderAsked,
) -> #(State, List(Effect)) {
  #(state, [])
}

pub fn delivered(
  state state: State,
  notice _notice: finder_rule.Notice,
  group_id _group_id: Int,
  character_id _character_id: Int,
  stands _stands: Option(MapId),
) -> #(State, List(Effect)) {
  #(state, [])
}

pub fn arrived(state state: State, map _map: MapId) -> #(State, List(Effect)) {
  #(state, [])
}

pub fn lost(state _state: State) -> #(State, List(Effect)) {
  #(Nowhere, [])
}

pub fn owes(state state: State) -> State {
  state
}

/// Whether the player is leaving, by the match panel, the match whose copy is `map`.
pub fn leaves_by_panel(state _state: State, map _map: MapId) -> Bool {
  False
}
