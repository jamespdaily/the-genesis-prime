//// The group finder's matches: a pure part of the finder's rule
//// (genesis_prime/platform/groups/finder_rule), which holds them. A match has a number, a map
//// and its players, each with how it came in (`came`, the finder's). A player is in at most
//// one match, and a match ends with its last player.

import gleam/dict.{type Dict}
import gleam/list
import gleam/result

/// Why a vote to kick is refused.
pub type KickRefusal {
  /// The asker is in no match.
  KickUnmatched
  /// The match is finished, or has too few players.
  KickDisabled
  KickOneself
  /// The target is not in the asker's match.
  KickStranger
  /// A vote of either kind runs.
  KickRunning
  /// The asker waits after a vote to kick it started.
  KickStarterWaits(left_ms: Int)
  /// The match waits after its last vote to kick.
  KickMatchWaits(left_ms: Int)
}

/// Why a vote to disband is refused.
pub type DisbandRefusal {
  DisbandUnmatched
  DisbandFinished
  DisbandRunning
  /// The asker waits after a failed vote to disband it started.
  DisbandStarterWaits(left_ms: Int)
}

/// One match, its players in the order of its ready check.
pub type Match(id, came) {
  Match(number: Int, map: Int, players: List(#(id, came)))
}

/// The matches by number, and the number of each player's.
pub opaque type Matches(id, came) {
  Matches(by_number: Dict(Int, Match(id, came)), number_of: Dict(id, Int))
}

pub fn new() -> Matches(id, came) {
  Matches(by_number: dict.new(), number_of: dict.new())
}

/// The new match, none of whose players is in another.
pub fn started(
  matches matches: Matches(id, came),
  match match: Match(id, came),
) -> Matches(id, came) {
  let number_of =
    list.fold(match.players, matches.number_of, fn(number_of, player) {
      dict.insert(number_of, player.0, match.number)
    })
  Matches(
    by_number: dict.insert(matches.by_number, match.number, match),
    number_of:,
  )
}

/// The match the player is in.
pub fn of(
  matches matches: Matches(id, came),
  player player: id,
) -> Result(Match(id, came), Nil) {
  use number <- result.try(dict.get(matches.number_of, player))
  dict.get(matches.by_number, number)
}

/// How the player came into the match.
pub fn came(
  match match: Match(id, came),
  player player: id,
) -> Result(came, Nil) {
  list.key_find(match.players, player)
}

/// The player is out of its match.
pub fn removed(
  matches matches: Matches(id, came),
  player player: id,
) -> Matches(id, came) {
  case of(matches:, player:) {
    Error(Nil) -> matches
    Ok(match) -> {
      let players = list.filter(match.players, fn(held) { held.0 != player })
      let by_number = case players {
        [] -> dict.delete(matches.by_number, match.number)
        _ ->
          dict.insert(matches.by_number, match.number, Match(..match, players:))
      }
      Matches(by_number:, number_of: dict.delete(matches.number_of, player))
    }
  }
}
