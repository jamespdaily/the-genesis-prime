//// The counts a load run's gate judges, and the one rule that fails a run that saw too
//// few of them. A gate that judges what a run measured passes a run that measured nothing
//// unless each event it judges also has a minimum, so every merge-gating measure of
//// `load/load_fight` and `load/load_moves` goes through `judge`.
////
//// ```
//// each gate event's count and the scene's minimum ─┐
//// each other condition the run needs ──────────────┴▶ judge ─▶ Passes | Fails
//// the verdict ─▶ require ─▶ prints the summary, exit status 1 on Fails
//// ```
////
//// - An event is judged by a `Judged` naming it; its line holds its count and its minimum.
//// - The run fails when any event's count is below its minimum, and the summary names each.
//// - A condition that is not a count (the map keeping up, the step's verdict) is a
////   `Condition`; one not held fails the run, so every verdict of a run is this module's
////   (`test/code_rule/judged_count_test` refuses a verdict line in the two tools).
//// - A run that judges no event fails: it measured nothing.
//// - The minimum is the scene's: the fewest of the event that a run which measured the
////   gate's subject would have, so 0 is never enough (`test/code_rule/judged_count_test`
////   checks that every gate of the two runs is judged here).

import gleam/int
import gleam/io
import gleam/list
import gleam/option.{type Option, None, Some}
import gleam/string
import load/load_queue
import load/load_step
import tools/dev_exit

/// An event a load run's gate judges.
pub type Event {
  /// A strike round of a creature the walkers answered, as the recorder counted it.
  StrikeRounds
  /// A strike a walker answered.
  StrikeAnswers
  /// A strike a walker made that a creature answered with `Struck`.
  StrikesAnswered
  /// A removal of a unit and then its next creation, as a walker was sent them.
  Respawns
  /// A move of one probe that another probe read.
  MovesRead
  /// A player's 0x262 that a walker or a probe read, one for each other player.
  PlayersShown
  /// A 0x7ff of a walker's cast that a probe read.
  CastStartsRead
  /// A 0x7fe of a walker's cast that a probe read.
  CastEndsRead
  /// A cast of a walker that a probe read held for at least half its cast time between
  /// its 0x7ff and its 0x7fe, so it was not cut short.
  CastsHeld
  /// A 0x355 of a player that a walker read: the probes leaving.
  RemovalsRead
  /// A buy a buyer sent into a hold of the store (`load/load_wait`) whose answer came.
  BuysAnswered
  /// A buy answered at or after the end of the hold it was sent in: the store waited on
  /// the hold.
  BuysHeld
  /// An add a connection sent that the server answered with 0x03B5, on a connection still open
  /// when its burst was settled (`load/load_friendship`).
  AddsAnswered
  /// A group a pair of players formed and left (`load/load_groups`).
  GroupsFormed
  /// A player sent its guild in time after the guilds service's restart (`load/load_guilds`).
  GuildStandingsHeld
  /// A change or roster request of a guild's member that was answered.
  GuildRequestsAnswered
  /// A bank move asked beside the members' kills that moved its credits
  /// (`load/load_guild_kills`).
  GuildBankAsksAnswered
  /// A player sent the list of all its channels (`load/load_channels`).
  ChannelListsSent
  /// A change or member list of a channel that was answered.
  ChannelRequestsAnswered
  /// The full channel's line or notice of a kick read by a member.
  RoomDeliveries
  /// A /who read from the table and answered.
  WhoAnswers
}

/// Every event.
pub fn all() -> List(Event) {
  [
    StrikeRounds,
    StrikeAnswers,
    StrikesAnswered,
    Respawns,
    MovesRead,
    PlayersShown,
    CastStartsRead,
    CastEndsRead,
    CastsHeld,
    RemovalsRead,
    BuysAnswered,
    BuysHeld,
    AddsAnswered,
    GroupsFormed,
    GuildStandingsHeld,
    GuildRequestsAnswered,
    GuildBankAsksAnswered,
    ChannelListsSent,
    ChannelRequestsAnswered,
    RoomDeliveries,
    WhoAnswers,
  ]
}

/// The event in words, as the run's lines name it.
pub fn name(event: Event) -> String {
  case event {
    StrikeRounds -> "strike rounds"
    StrikeAnswers -> "strike answers"
    StrikesAnswered -> "strikes answered"
    Respawns -> "respawns"
    MovesRead -> "moves read by a probe"
    PlayersShown -> "players shown"
    CastStartsRead -> "cast starts read by a probe"
    CastEndsRead -> "cast ends read by a probe"
    CastsHeld -> "casts held by a probe's read"
    RemovalsRead -> "removals read by a walker"
    BuysAnswered -> "buys answered"
    BuysHeld -> "buys held by the store"
    AddsAnswered -> "adds answered"
    GroupsFormed -> "groups formed"
    GuildStandingsHeld -> "guild standings held"
    GuildRequestsAnswered -> "guild requests answered"
    GuildBankAsksAnswered -> "guild bank asks answered"
    ChannelListsSent -> "channel lists sent"
    ChannelRequestsAnswered -> "channel requests answered"
    RoomDeliveries -> "deliveries to the full channel"
    WhoAnswers -> "who answers"
  }
}

/// An event's count in a run and the fewest the scene needs.
pub type Judged {
  Judged(event: Event, count: Int, minimum: Int)
}

/// A condition of a run that is not a count: whether it held, and the sentence for the
/// state it is in.
pub type Condition {
  Condition(held: Bool, said: String)
}

/// What the judged counts and conditions say of a run: the line of each count, and the
/// summary line, which names what failed.
pub type Verdict {
  Passes(lines: List(String), summary: String)
  Fails(lines: List(String), summary: String)
}

/// The condition that no answer was lost to a deadline: `lost` is how many answers were
/// sent before their round's deadline fell due and the round closed without them
/// (`load/load_round`).
pub fn nothing_lost(lost lost: Int) -> Condition {
  case lost {
    0 -> Condition(held: True, said: "no answer was lost to the deadline")
    _ ->
      Condition(
        held: False,
        said: "answers were lost to the deadline: "
          <> int.to_string(lost)
          <> " sent before it fell due, and their round closed without them",
      )
  }
}

/// The condition that the longest answer of a run was read within `limit_ms`, in milliseconds
/// from the write. A run that read no answer has no longest one, so its time is not known.
pub fn answers_within_limit(
  longest_ms longest_ms: Option(Int),
  limit_ms limit_ms: Int,
) -> Condition {
  case longest_ms {
    None ->
      Condition(
        held: False,
        said: "no answer was read, so the time of the longest is not known",
      )
    Some(longest_ms) -> {
      let held = longest_ms <= limit_ms
      Condition(
        held:,
        said: "the longest answer was read "
          <> case held {
          True -> "within"
          False -> "after"
        }
          <> " the limit: at "
          <> int.to_string(longest_ms)
          <> " ms, the limit of "
          <> int.to_string(limit_ms)
          <> " ms",
      )
    }
  }
}

/// The condition that the map keeps up over a whole step: its mean queue stays below one
/// round of moves, one from each of `players`, and its queue in the last second of the
/// window the run is judged on (`last_second`, the longest queue any sample showed in it) is
/// no longer than one round. `queued` is the sum of the queue of each sample. A map's share of
/// the samples that found it running is printed and not judged: a map that is running often
/// with its queue short keeps up. A map that was never sampled, or not in the last second, is
/// not known to keep up.
pub fn map_keeps_up(
  queued queued: Int,
  samples samples: Int,
  last_second last_second: Result(Int, Nil),
  players players: Int,
) -> Condition {
  case samples, last_second {
    0, _ ->
      Condition(
        held: False,
        said: "the map was never sampled, so it is not known to keep up",
      )
    _, Error(Nil) ->
      Condition(
        held: False,
        said: "the last second was never sampled, so the map is not known to keep up",
      )
    _, Ok(longest) -> {
      let mean_held = queued < players * samples
      let last_held = longest <= players
      Condition(held: mean_held && last_held, said: case mean_held, last_held {
        True, True ->
          "the map keeps up: its mean queue stays below one round of moves ("
          <> int.to_string(players)
          <> ") and its queue in the last second reaches "
          <> int.to_string(longest)
          <> ", no more than one round"
        False, True ->
          "the map falls behind: its mean queue reached one round of moves ("
          <> int.to_string(players)
          <> ")"
        True, False ->
          "the map falls behind: its queue in the last second reaches "
          <> int.to_string(longest)
          <> ", more than one round of moves ("
          <> int.to_string(players)
          <> ")"
        False, False ->
          "the map falls behind: its mean queue reached one round of moves ("
          <> int.to_string(players)
          <> ") and its queue in the last second reaches "
          <> int.to_string(longest)
      })
    }
  }
}

/// How much longer than the paired baseline run's the delay's 99th percentile may be, in
/// microseconds.
const delay_guard_us = 50_000

/// The condition that the delay's 99th percentile, in microseconds, is at most
/// `delay_guard_us` above the paired baseline run's. With no baseline given it holds and says
/// the delay is printed and not judged, since a constant would not follow the machine.
pub fn delay_within_guard(
  p99_us p99_us: Int,
  baseline_p99_us baseline_p99_us: Option(Int),
) -> Condition {
  within_guard(
    p99: p99_us,
    baseline: baseline_p99_us,
    guard: delay_guard_us,
    named: Guarded(
      plain: "the delay",
      of: "the delay's",
      unit: "us",
      guard_ms: delay_guard_us / 1000,
    ),
  )
}

/// How much older than the paired baseline run's the 99th percentile of the age of the
/// message at the head of a mailbox may be, in milliseconds.
const age_guard_ms = 50

/// The condition that the 99th percentile of the age of the message at the head of a
/// mailbox, in milliseconds, is at most `age_guard_ms` above the paired baseline run's. With no
/// baseline given it holds and says the age is printed and not judged.
pub fn mailbox_within_guard(
  p99_ms p99_ms: Int,
  baseline_p99_ms baseline_p99_ms: Option(Int),
) -> Condition {
  within_guard(
    p99: p99_ms,
    baseline: baseline_p99_ms,
    guard: age_guard_ms,
    named: Guarded(
      plain: "the age",
      of: "the mailbox age's",
      unit: "ms",
      guard_ms: age_guard_ms,
    ),
  )
}

/// What a 99th percentile is called in a line, the unit it is in and its guard in milliseconds.
type Guarded {
  Guarded(plain: String, of: String, unit: String, guard_ms: Int)
}

/// The condition that a 99th percentile is at most `guard` (in the percentile's unit)
/// above the baseline's, and printed and not judged with no baseline.
fn within_guard(
  p99 p99: Int,
  baseline baseline: Option(Int),
  guard guard: Int,
  named named: Guarded,
) -> Condition {
  case baseline {
    None ->
      Condition(
        held: True,
        said: named.plain <> " is printed and not judged: no baseline was given",
      )
    Some(baseline) ->
      case p99 <= baseline + guard {
        True ->
          Condition(
            held: True,
            said: named.of
              <> " 99th percentile is within "
              <> int.to_string(named.guard_ms)
              <> " ms of the baseline's",
          )
        False ->
          Condition(
            held: False,
            said: named.of
              <> " 99th percentile is more than "
              <> int.to_string(named.guard_ms)
              <> " ms above the baseline's: "
              <> int.to_string(p99)
              <> " "
              <> named.unit
              <> " against "
              <> int.to_string(baseline)
              <> " "
              <> named.unit,
          )
      }
  }
}

/// The condition that no sample of a mailbox with a queue went unread: `unread` is how many
/// were over the cap, so the ages are of every sample.
pub fn age_read_in_every_sample(unread unread: Int) -> Condition {
  case unread {
    0 ->
      Condition(
        held: True,
        said: "the age was read in every sample with a queue",
      )
    _ ->
      Condition(
        held: False,
        said: "the age was not read in every sample with a queue: "
          <> int.to_string(unread)
          <> " were over the cap",
      )
  }
}

/// The condition that the mailbox of the service named `service` never held over `bound`
/// messages: `series` is (ms, messages waiting) since the sampler started. A service that was
/// never sampled is not known to be bounded.
pub fn mailbox_bounded(
  series series: List(#(Int, Int)),
  bound bound: Int,
  service service: String,
) -> Condition {
  case load_queue.peak(series:) {
    Error(Nil) ->
      Condition(held: False, said: service <> "'s mailbox was never sampled")
    Ok(load_queue.Second(second:, longest:)) -> {
      let held = longest <= bound
      Condition(
        held:,
        said: service
          <> "'s mailbox is "
          <> case held {
          True -> "bounded"
          False -> "unbounded"
        }
          <> ": longest "
          <> int.to_string(longest)
          <> " messages, in second "
          <> int.to_string(second)
          <> " of the run, against a bound of "
          <> int.to_string(bound),
      )
    }
  }
}

/// The condition that the sampler found at least `needed` processes of `kind` in every one of
/// its samples, `fewest` being the fewest it found in one: a finder that finds none, or too few,
/// has measured nothing however short the queues it then reads.
pub fn processes_found_in_every_sample(
  kind kind: String,
  fewest fewest: Int,
  needed needed: Int,
) -> Condition {
  case fewest >= needed {
    True ->
      Condition(
        held: True,
        said: "every sample found at least "
          <> int.to_string(needed)
          <> " "
          <> kind
          <> "s",
      )
    False ->
      Condition(
        held: False,
        said: "the sampler found "
          <> int.to_string(fewest)
          <> " "
          <> kind
          <> "s in its poorest sample, "
          <> int.to_string(needed)
          <> " needed",
      )
  }
}

/// The condition of a run asked not to read the age (`noage`): it holds, and says the queues
/// were counted and no message copied out.
pub fn age_not_read() -> Condition {
  Condition(
    held: True,
    said: "the age was not read, by request: the queues were counted and no message copied",
  )
}

/// The condition of a locked run that the store was slow in every one of its `holds`:
/// `slow` is in how many a statement was seen waiting on a lock. No hold at all fails it.
pub fn store_slow_in_every_hold(holds holds: Int, slow slow: Int) -> Condition {
  case holds {
    0 ->
      Condition(
        held: False,
        said: "no hold was made, so the store was not shown to be slow",
      )
    _ ->
      Condition(held: slow == holds, said: case slow == holds {
        True -> "the store was slow in every hold"
        False ->
          "the store was slow in "
          <> int.to_string(slow)
          <> " of "
          <> int.to_string(holds)
          <> " holds"
      })
  }
}

/// The condition of a run with no lock that the store was never slow: `slow` is in how many
/// holds a statement was seen waiting on a lock.
pub fn store_not_slow(slow slow: Int) -> Condition {
  case slow {
    0 -> Condition(held: True, said: "the store was never slow")
    _ ->
      Condition(
        held: False,
        said: "the store was slow in "
          <> int.to_string(slow)
          <> " holds of a run with no lock",
      )
  }
}

/// The condition that the step's verdict is not a failure: the players, the buyers and the
/// server held through the step (`load/load_step`).
pub fn step_verdict(verdict verdict: load_step.Verdict) -> Condition {
  Condition(
    held: case verdict {
      load_step.Failed(..) -> False
      load_step.Kept | load_step.ClientsLimited -> True
    },
    said: "the step's verdict is " <> load_step.describe(verdict),
  )
}

/// The condition that no frame was read for a unit after its removal: `violations` is how
/// many were, and `removals` how many removals the clients read, since a run that read none
/// checked no order.
pub fn no_frame_after_removal(
  violations violations: Int,
  removals removals: Int,
) -> Condition {
  case violations, removals {
    _, 0 ->
      Condition(
        held: False,
        said: "no removal was read, so no frame was checked against one",
      )
    0, _ ->
      Condition(held: True, said: "no frame was read after its unit's removal")
    _, _ ->
      Condition(
        held: False,
        said: "frames were read after their unit's removal: "
          <> int.to_string(violations),
      )
  }
}

/// The verdict on a run: it fails when an event is below its minimum, when a condition is
/// not held, or when it judged no event.
pub fn judge(
  judged judged: List(Judged),
  conditions conditions: List(Condition),
) -> Verdict {
  let lines = list.map(judged, line)
  let reasons =
    list.flatten([
      case judged {
        [] -> ["nothing was judged"]
        [_, ..] -> []
      },
      case list.filter(judged, below) {
        [] -> []
        short -> [
          "a judged count is below its minimum: "
          <> string.join(list.map(short, shortfall), ", "),
        ]
      },
      list.filter(conditions, fn(condition) { !condition.held })
        |> list.map(fn(condition) { condition.said }),
    ])
  case reasons {
    [] ->
      Passes(
        lines:,
        summary: "pass: "
          <> string.join(
          list.append(list.map(conditions, fn(condition) { condition.said }), [
            "every judged count is at or above its minimum",
          ]),
          "; ",
        ),
      )
    [_, ..] -> Fails(lines:, summary: "fail: " <> string.join(reasons, "; "))
  }
}

/// Prints the verdict's summary and ends the run with the exit status 1 when the verdict
/// fails, after the run's lines are written.
pub fn require(verdict verdict: Verdict) -> Nil {
  io.println(verdict.summary)
  case verdict {
    Passes(..) -> Nil
    Fails(..) -> dev_exit.halt(1)
  }
}

fn below(judged: Judged) -> Bool {
  judged.count < judged.minimum
}

fn line(judged: Judged) -> String {
  name(judged.event)
  <> ": "
  <> int.to_string(judged.count)
  <> case below(judged) {
    True -> ", below its minimum of " <> int.to_string(judged.minimum)
    False -> " (minimum " <> int.to_string(judged.minimum) <> ")"
  }
}

fn shortfall(judged: Judged) -> String {
  name(judged.event)
  <> " "
  <> int.to_string(judged.count)
  <> " of at least "
  <> int.to_string(judged.minimum)
}
