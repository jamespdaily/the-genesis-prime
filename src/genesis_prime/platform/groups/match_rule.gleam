//// The group finder's matches and their votes: a pure part of the finder's rule
//// (genesis_prime/platform/groups/finder_rule), which holds them, numbers their timers and
//// tells the players. A match has a number, a map and its players, each with how it came in
//// (`came`, the finder's). A player is in at most one match, a match ends with its last
//// player, and it has at most one vote at a time.
////
//// ```
//// start_disband, cast ──▶ Open, Passed, Failed
//// start_kick ──▶ cast;  timed_out, removed, finished ──▶ the vote is over
//// ```
////
//// - **A vote to kick** takes 3 players and asks all but its target; its starter then waits 5
////   minutes and the match 1. **A vote to disband** asks those in the world as it starts, and
////   its starter waits 5 minutes after a failed one. Both start with the starter's yes, pass
////   with more than half of the voters and last 30 seconds: bezgelor's values.

import gleam/bool
import gleam/dict.{type Dict}
import gleam/list
import gleam/option.{type Option, None, Some}
import gleam/result

/// How long a vote lasts.
pub const vote_ms = 30_000

/// How long the starter of a vote waits for another of the kind: after a vote to kick, and
/// after a vote to disband that failed.
pub const starter_wait_ms = 300_000

/// How long a match waits for another vote to kick.
pub const match_wait_ms = 60_000

/// The fewest players of a match with a vote to kick.
const smallest_kick = 3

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

pub type Kind(id) {
  Kick(target: id)
  Disband
}

/// A vote that runs; `number` numbers its timer.
pub type Vote(id) {
  Vote(
    number: Int,
    kind: Kind(id),
    starter: id,
    voters: List(id),
    answers: Dict(id, Bool),
  )
}

/// A player's answer to the vote it names.
pub type Ballot(id) {
  OnKick(target: id, yes: Bool)
  OnDisband(yes: Bool)
}

/// Why an answer counts for nothing.
pub type Miscast {
  /// No vote of that kind and target runs, or the player is no voter of it or has answered.
  NoSuchVote
  /// The starter of a vote to disband, whose client asks it too: its yes stands.
  StartersOwn
}

/// What a vote has come to.
pub type Tally(id) {
  Open
  Passed(vote: Vote(id))
  Failed(vote: Vote(id))
}

/// One match, its players in the order of its ready check, with the times before which a vote
/// to kick is refused to its starter and to the match and a vote to disband to its starter.
pub type Match(id, came) {
  Match(
    number: Int,
    map: Int,
    players: List(#(id, came)),
    finished: Bool,
    vote: Option(Vote(id)),
    kick_waits: Dict(id, Int),
    kick_wait_until_ms: Option(Int),
    disband_waits: Dict(id, Int),
  )
}

/// The matches by number, and the number of each player's.
pub opaque type Matches(id, came) {
  Matches(by_number: Dict(Int, Match(id, came)), number_of: Dict(id, Int))
}

pub fn new() -> Matches(id, came) {
  Matches(by_number: dict.new(), number_of: dict.new())
}

/// The new match numbered `number`, none of whose players is in another.
pub fn started(
  matches matches: Matches(id, came),
  number number: Int,
  map map: Int,
  players players: List(#(id, came)),
) -> Matches(id, came) {
  let number_of =
    list.fold(players, matches.number_of, fn(number_of, player) {
      dict.insert(number_of, player.0, number)
    })
  Matches(..matches, number_of:)
  |> put(Match(
    number:,
    map:,
    players:,
    finished: False,
    vote: None,
    kick_waits: dict.new(),
    kick_wait_until_ms: None,
    disband_waits: dict.new(),
  ))
}

/// The match the player is in.
pub fn of(
  matches matches: Matches(id, came),
  player player: id,
) -> Result(Match(id, came), Nil) {
  use number <- result.try(dict.get(matches.number_of, player))
  dict.get(matches.by_number, number)
}

/// How the player came into the match it is in.
pub fn came(
  matches matches: Matches(id, came),
  player player: id,
) -> Result(came, Nil) {
  use match <- result.try(of(matches:, player:))
  list.key_find(match.players, player)
}

pub fn players(match match: Match(id, came)) -> List(id) {
  list.map(match.players, fn(player) { player.0 })
}

/// The player is out of its match, whose vote ends with that: it is given back.
pub fn removed(
  matches matches: Matches(id, came),
  player player: id,
) -> #(Matches(id, came), Option(Vote(id))) {
  case of(matches:, player:) {
    Error(Nil) -> #(matches, None)
    Ok(match) -> {
      let left = list.filter(match.players, fn(held) { held.0 != player })
      let matches = case left {
        [] -> ended(matches:, match:)
        _ ->
          Matches(
            ..put(matches, Match(..match, players: left, vote: None)),
            number_of: dict.delete(matches.number_of, player),
          )
      }
      #(matches, match.vote)
    }
  }
}

/// The whole match is over.
pub fn ended(
  matches matches: Matches(id, came),
  match match: Match(id, came),
) -> Matches(id, came) {
  let number_of = list.fold(players(match), matches.number_of, dict.delete)
  Matches(by_number: dict.delete(matches.by_number, match.number), number_of:)
}

/// The dungeon of the player's match is done: the match, marked finished, and the vote that
/// ends with that. `Error(Nil)` for a player in no match, and for a match marked before.
pub fn finished(
  matches matches: Matches(id, came),
  player player: id,
) -> Result(#(Matches(id, came), Match(id, came), Option(Vote(id))), Nil) {
  use match <- result.try(of(matches:, player:))
  use <- bool.guard(match.finished, Error(Nil))
  let marked = Match(..match, finished: True, vote: None)
  Ok(#(put(matches, marked), marked, match.vote))
}

/// The starter asks to vote `target` out; the vote is numbered `number`.
pub fn start_kick(
  matches matches: Matches(id, came),
  starter starter: id,
  target target: id,
  number number: Int,
  now_ms now_ms: Int,
) -> Result(#(Matches(id, came), Vote(id)), KickRefusal) {
  use match <- result.try(result.replace_error(
    of(matches:, player: starter),
    KickUnmatched,
  ))
  use <- bool.guard(
    match.finished || list.length(match.players) < smallest_kick,
    Error(KickDisabled),
  )
  use <- bool.guard(starter == target, Error(KickOneself))
  use <- bool.guard(!list.contains(players(match), target), Error(KickStranger))
  use <- bool.guard(option.is_some(match.vote), Error(KickRunning))
  let own_wait = left_of(match.kick_waits, starter, now_ms)
  use <- bool.guard(own_wait > 0, Error(KickStarterWaits(own_wait)))
  // No time stands for "no wait": the clock runs below zero.
  let matchs_wait = case match.kick_wait_until_ms {
    Some(until) -> until - now_ms
    None -> 0
  }
  use <- bool.guard(matchs_wait > 0, Error(KickMatchWaits(matchs_wait)))
  let voters = list.filter(players(match), fn(player) { player != target })
  Ok(opened(matches, match, number, Kick(target:), starter, voters))
}

/// The starter asks to vote the match over; those of it that are `connected` are asked. The
/// vote, and what the starter's yes has made of it.
pub fn start_disband(
  matches matches: Matches(id, came),
  starter starter: id,
  connected connected: fn(id) -> Bool,
  number number: Int,
  now_ms now_ms: Int,
) -> Result(#(Matches(id, came), Vote(id), Tally(id)), DisbandRefusal) {
  use match <- result.try(result.replace_error(
    of(matches:, player: starter),
    DisbandUnmatched,
  ))
  use <- bool.guard(match.finished, Error(DisbandFinished))
  use <- bool.guard(option.is_some(match.vote), Error(DisbandRunning))
  let own_wait = left_of(match.disband_waits, starter, now_ms)
  use <- bool.guard(own_wait > 0, Error(DisbandStarterWaits(own_wait)))
  let voters = list.filter(players(match), connected)
  let #(matches, vote) =
    opened(matches, match, number, Disband, starter, voters)
  let #(matches, tally) = tallied(matches, match, vote, now_ms)
  Ok(#(matches, vote, tally))
}

/// The player's answer to the vote of its match, and what the vote has come to with it.
pub fn cast(
  matches matches: Matches(id, came),
  player player: id,
  ballot ballot: Ballot(id),
  now_ms now_ms: Int,
) -> Result(#(Matches(id, came), Tally(id)), Miscast) {
  use match <- result.try(result.replace_error(
    of(matches:, player:),
    NoSuchVote,
  ))
  use vote <- result.try(option.to_result(match.vote, NoSuchVote))
  use yes <- result.try(case vote.kind, ballot {
    Kick(target:), OnKick(target: named, yes:) if named == target -> Ok(yes)
    Disband, OnDisband(yes:) -> Ok(yes)
    Kick(..), OnKick(..) | Kick(..), OnDisband(..) | Disband, OnKick(..) ->
      Error(NoSuchVote)
  })
  use <- bool.guard(
    vote.kind == Disband && player == vote.starter,
    Error(StartersOwn),
  )
  use <- bool.guard(
    !list.contains(vote.voters, player) || dict.has_key(vote.answers, player),
    Error(NoSuchVote),
  )
  let vote = Vote(..vote, answers: dict.insert(vote.answers, player, yes))
  Ok(tallied(matches, match, vote, now_ms))
}

/// What `vote` of `match` has come to: passed with more than half of its voters, failed once
/// that cannot be, and then over.
fn tallied(
  matches: Matches(id, came),
  match: Match(id, came),
  vote: Vote(id),
  now_ms: Int,
) -> #(Matches(id, came), Tally(id)) {
  let yes = list.count(dict.values(vote.answers), fn(answer) { answer })
  let no = dict.size(vote.answers) - yes
  let voters = list.length(vote.voters)
  case yes * 2 > voters, { voters - no } * 2 <= voters {
    True, _ -> #(closed(matches, match, vote, now_ms, Carried), Passed(vote))
    False, True -> #(
      closed(matches, match, vote, now_ms, Defeated),
      Failed(vote),
    )
    False, False -> #(put(matches, Match(..match, vote: Some(vote))), Open)
  }
}

/// The time of the vote numbered `number` ran out: it failed. `Error(Nil)` when no vote has
/// that number.
pub fn timed_out(
  matches matches: Matches(id, came),
  number number: Int,
  now_ms now_ms: Int,
) -> Result(#(Matches(id, came), Vote(id)), Nil) {
  list.find_map(dict.values(matches.by_number), fn(match) {
    case match.vote {
      Some(vote) if vote.number == number ->
        Ok(#(closed(matches, match, vote, now_ms, Defeated), vote))
      Some(_) | None -> Error(Nil)
    }
  })
}

fn put(
  matches: Matches(id, came),
  match: Match(id, came),
) -> Matches(id, came) {
  Matches(
    ..matches,
    by_number: dict.insert(matches.by_number, match.number, match),
  )
}

/// The new vote of `match`, with its starter's yes.
fn opened(
  matches: Matches(id, came),
  match: Match(id, came),
  number: Int,
  kind: Kind(id),
  starter: id,
  voters: List(id),
) -> #(Matches(id, came), Vote(id)) {
  let answers = dict.from_list([#(starter, True)])
  let vote = Vote(number:, kind:, starter:, voters:, answers:)
  #(put(matches, Match(..match, vote: Some(vote))), vote)
}

/// How a vote ended.
type Outcome {
  Carried
  /// Its noes or its time.
  Defeated
}

/// The vote is over, and the waits it leaves begin.
fn closed(
  matches: Matches(id, came),
  match: Match(id, came),
  vote: Vote(id),
  now_ms: Int,
  outcome: Outcome,
) -> Matches(id, came) {
  let until = now_ms + starter_wait_ms
  let match = case vote.kind, outcome {
    Kick(..), _ ->
      Match(
        ..match,
        kick_waits: dict.insert(match.kick_waits, vote.starter, until),
        kick_wait_until_ms: Some(now_ms + match_wait_ms),
      )
    Disband, Defeated ->
      Match(
        ..match,
        disband_waits: dict.insert(match.disband_waits, vote.starter, until),
      )
    Disband, Carried -> match
  }
  put(matches, Match(..match, vote: None))
}

/// What is left of the player's wait, none or less when it has none.
fn left_of(waits: Dict(id, Int), player: id, now_ms: Int) -> Int {
  case dict.get(waits, player) {
    Ok(until) -> until - now_ms
    Error(Nil) -> 0
  }
}
