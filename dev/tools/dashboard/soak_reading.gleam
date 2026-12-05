//// The soak run as the Overview's Bots card shows it: what the state script
//// printed of the soak launcher's files (`scripts/workflow/play_service/state.sh`'s
//// header lists each `soak` key), judged by one pure rule. The script prints and
//// decides nothing; this rule decides.
////
//// - The lock says whether a launcher runs: `held` (a running `run.sh` owns it),
////   `taking` (its taker is still writing it), or `stale` and `free` (none).
//// - The newest run folder by name is the going run while the lock is held and
////   the folder has no end event. With the lock held and the newest folder ended,
////   the launcher is stopping that run's bots and server (it writes the end event
////   first and removes the lock only when it exits), or has taken the lock for the
////   next run and not yet made its folder: the card shows the ended run.
//// - A run ends at its first end event (`class`): a stop or a failure the
////   launcher wrote. Later events change nothing: the bots write "ended" lines
////   after a stop. A run the launcher is gone from, with no end event, ended
////   without a record.
//// - A going run writes one memory line a minute (`rss.log`, the only heartbeat).
////   Its age is the script's clock reading minus the line's `t=`, both of the
////   host's clock. At most 150 s is running and more is silent. The 150 s is a
////   marked guess: the longest gap measured was 73 s over 1,521 lines in 5 runs.
////   With the lock held and no memory line yet, the run is starting.
//// - Known gap: a run writes no memory line for its first 4 to 5 minutes (252,
////   259, 273, 280 and 317 s from "server started" to the first memory line in 5
////   runs). A run that hangs there shows as starting, with no mark. Closing the
////   gap needs a heartbeat written at the launcher's start, a change to
////   `scripts/workflow/soak/run.sh`; the card cannot tell it from a start.

import gleam/int
import gleam/list
import gleam/option.{type Option, None, Some}
import gleam/result
import gleam/string

/// How long a going run's last memory line may be old and the run still
/// running, in seconds. A guess; see the module's notes.
const silent_after_s = 150

/// How a run ended, from the first end event of its `events.log`.
pub type End {
  RanItsHours
  StoppedForLiveSession
  StoppedBySignal
  Failed(event: String)
  WithoutRecord
}

/// What one ended run came to.
pub type Outcome {
  Outcome(
    run: Option(String),
    end: End,
    length_s: Option(Int),
    alarms: List(String),
    early_ends: Int,
    first_mib: Option(Int),
    last_mib: Option(Int),
  )
}

/// How the soak run stands now.
pub type Standing {
  Starting
  Running(run: String, mib: Int, age_s: Int)
  Silent(run: String, mib: Int, age_s: Int)
  Ended(outcome: Outcome)
}

/// What the Bots card shows.
pub type Bots {
  NoSoak
  Soak(
    standing: Standing,
    last: Option(Outcome),
    cooldown_left_s: Option(Int),
    last_line: String,
  )
}

/// What an event text of `events.log` is to the card.
pub type Class {
  Ends(End)
  Progress
  Unknown
}

/// Why the soak facts of a report cannot be judged.
pub type SoakUnreadable {
  SoakUnreadable(reason: String)
}

/// What the lock says, from the script's `soak_lock` word.
type Lock {
  Held
  Taking
  NotHeld(free: Bool)
}

/// One run folder as the script printed it.
type RunFacts {
  RunFacts(
    id: String,
    events: List(String),
    first_rss: Option(String),
    last_rss: Option(String),
    alarms: List(String),
  )
}

// CLASSES ---------------------------------------------------------------------

/// The class of an event text. The texts are the ones `scripts/workflow/soak/run.sh`
/// writes: its stop reasons (`stop asked: <reason>`), its failures, and the notes of a
/// run going on. A text that is none of them, or a stop for a reason this does not
/// know, is `Unknown`: it never ends a run.
pub fn class(text text: String) -> Class {
  case text {
    "stop asked: server hours" -> Ends(RanItsHours)
    "stop asked: live lock" -> Ends(StoppedForLiveSession)
    "stop asked: launcher signalled" -> Ends(StoppedBySignal)
    "server not ready" | "build failed" -> Ends(Failed(text))
    "server started" | "quiet round begins" | "quiet round ends" -> Progress
    _ ->
      case failure_text(text), bot_note(text) {
        True, _ -> Ends(Failed(text))
        False, Some(_) -> Progress
        False, None -> Unknown
      }
  }
}

/// Whether the text is one of the launcher's failure events with a detail: `build
/// failed: <why>`, `prepare failed for bot <n>`, `server ended (status <n>)`.
fn failure_text(text: String) -> Bool {
  string.starts_with(text, "build failed: ")
  || is_numbered(text, "prepare failed for bot ", "")
  || is_numbered(text, "server ended (status ", ")")
}

/// Whether the text is `before`, digits, `after`.
fn is_numbered(text: String, before: String, after: String) -> Bool {
  string.starts_with(text, before)
  && string.ends_with(text, after)
  && is_digits(
    text
    |> string.drop_start(string.length(before))
    |> string.drop_end(string.length(after)),
  )
}

fn is_digits(text: String) -> Bool {
  text != ""
  && list.all(string.to_graphemes(text), fn(character) {
    string.contains("0123456789", character)
  })
}

/// What a bot's note says, for `bot <n> started`, `bot <n> ended` and `bot <n> ended
/// early`: the words after the number.
fn bot_note(text: String) -> Option(String) {
  case string.split(text, " ") {
    ["bot", number, ..words] ->
      case is_digits(number), words {
        True, ["started"] -> Some("started")
        True, ["ended"] -> Some("ended")
        True, ["ended", "early"] -> Some("ended early")
        _, _ -> None
      }
    _ -> None
  }
}

// READING ---------------------------------------------------------------------

/// The soak facts of a state script's report, in the order printed, judged. Lines
/// of other keys are ignored.
pub fn read(
  lines lines: List(#(String, String)),
) -> Result(Bots, SoakUnreadable) {
  case list.key_find(lines, "soak") {
    Error(Nil) -> Error(SoakUnreadable("the report has no soak line"))
    Ok("missing") -> Ok(NoSoak)
    Ok("unreadable") ->
      case list.key_find(lines, "soak_reason") {
        Ok(reason) if reason != "" -> Error(SoakUnreadable(reason))
        Ok(_) | Error(Nil) ->
          Error(SoakUnreadable("the soak could not be read"))
      }
    Ok("read") -> read_soak(lines)
    Ok(other) -> Error(SoakUnreadable("the soak is \"" <> other <> "\""))
  }
}

fn read_soak(lines: List(#(String, String))) -> Result(Bots, SoakUnreadable) {
  use now <- result.try(
    list.key_find(lines, "soak_now")
    |> result.replace_error(SoakUnreadable("the report has no soak_now line"))
    |> result.try(fn(text) {
      int.parse(text)
      |> result.replace_error(SoakUnreadable(
        "the soak clock is not a time: \"" <> text <> "\"",
      ))
    }),
  )
  use lock <- result.try(lock_of(lines))
  use cooldown_left_s <- result.try(cooldown_left(lines, now))
  let last_line = list.key_find(lines, "soak_last_line") |> result.unwrap("")
  let runs = runs_of(lines)
  case standing(lock:, runs:, now:) {
    Error(Nil) -> Ok(NoSoak)
    Ok(#(standing, last)) ->
      Ok(Soak(standing:, last:, cooldown_left_s:, last_line:))
  }
}

fn lock_of(lines: List(#(String, String))) -> Result(Lock, SoakUnreadable) {
  case list.key_find(lines, "soak_lock") {
    Error(Nil) -> Error(SoakUnreadable("the report has no soak_lock line"))
    Ok("held") -> Ok(Held)
    Ok("taking") -> Ok(Taking)
    Ok("stale") -> Ok(NotHeld(free: False))
    Ok("free") -> Ok(NotHeld(free: True))
    Ok(other) -> Error(SoakUnreadable("the soak lock is \"" <> other <> "\""))
  }
}

/// The seconds left of the cooldown, the file holding the epoch it ends at; none when
/// there is no cooldown or it has passed.
fn cooldown_left(
  lines: List(#(String, String)),
  now: Int,
) -> Result(Option(Int), SoakUnreadable) {
  case list.key_find(lines, "soak_cooldown") {
    Error(Nil) -> Ok(None)
    Ok(text) ->
      case int.parse(text) {
        Error(Nil) ->
          Error(SoakUnreadable(
            "the soak cooldown is not a time: \"" <> text <> "\"",
          ))
        Ok(until) if until > now -> Ok(Some(until - now))
        Ok(_) -> Ok(None)
      }
  }
}

/// The run folders of the report, newest first: each `soak_run` line opens one, and
/// the event, memory and alarm lines after it belong to it.
fn runs_of(lines: List(#(String, String))) -> List(RunFacts) {
  list.fold(lines, [], fn(runs, line) {
    case line, runs {
      #("soak_run", id), _ -> [
        RunFacts(id:, events: [], first_rss: None, last_rss: None, alarms: []),
        ..runs
      ]
      #("soak_event", text), [run, ..rest] -> [
        RunFacts(..run, events: [text, ..run.events]),
        ..rest
      ]
      #("soak_rss_first", text), [run, ..rest] -> [
        RunFacts(..run, first_rss: Some(text)),
        ..rest
      ]
      #("soak_rss_last", text), [run, ..rest] -> [
        RunFacts(..run, last_rss: Some(text)),
        ..rest
      ]
      #("soak_alarm", text), [run, ..rest] -> [
        RunFacts(..run, alarms: [text, ..run.alarms]),
        ..rest
      ]
      _, _ -> runs
    }
  })
  |> list.reverse
  |> list.map(fn(run) {
    RunFacts(
      ..run,
      events: list.reverse(run.events),
      alarms: list.reverse(run.alarms),
    )
  })
}

/// How the soak stands and the last result shown beside it, from the lock and the run
/// folders (newest first); `Error` when there is no run and no launcher to name one.
fn standing(
  lock lock: Lock,
  runs runs: List(RunFacts),
  now now: Int,
) -> Result(#(Standing, Option(Outcome)), Nil) {
  case lock, runs {
    // run.sh writes a run's end event first, stops its bots and server after it, and
    // removes the lock only when it exits: a held lock over an ended newest run is that
    // stop, or the next launch before it makes its folder. Both show the ended run.
    Held, [newest, ..older] ->
      case ended(newest) {
        True -> Ok(#(Ended(outcome(newest)), None))
        False ->
          Ok(#(
            going(newest, now),
            list.first(older) |> option.from_result |> option.map(outcome),
          ))
      }
    Held, [] -> Ok(#(Starting, None))
    Taking, [newest, ..] -> Ok(#(Starting, Some(outcome(newest))))
    Taking, [] -> Ok(#(Starting, None))
    NotHeld(..), [newest, ..] -> Ok(#(Ended(outcome(newest)), None))
    NotHeld(free: False), [] -> Ok(#(Ended(no_run()), None))
    NotHeld(free: True), [] -> Error(Nil)
  }
}

/// What there is of a run the launcher left no folder for.
fn no_run() -> Outcome {
  Outcome(
    run: None,
    end: WithoutRecord,
    length_s: None,
    alarms: [],
    early_ends: 0,
    first_mib: None,
    last_mib: None,
  )
}

/// A run the launcher holds the lock for: running or silent by the age of its
/// last memory line, starting when it has written none.
fn going(run: RunFacts, now: Int) -> Standing {
  case run.last_rss |> option.then(memory_line) {
    None -> Starting
    Some(#(t, mib)) -> {
      let age_s = int.max(0, now - t)
      case age_s > silent_after_s {
        True -> Silent(run: run.id, mib:, age_s:)
        False -> Running(run: run.id, mib:, age_s:)
      }
    }
  }
}

/// The time and the memory of a memory line `rss t=<seconds> mib=<number>`.
fn memory_line(line: String) -> Option(#(Int, Int)) {
  case string.split(line, " ") {
    ["rss", "t=" <> seconds, "mib=" <> mib] ->
      case int.parse(seconds), int.parse(mib) {
        Ok(t), Ok(mib) -> Some(#(t, mib))
        _, _ -> None
      }
    _ -> None
  }
}

/// An event line `t=<seconds> <text>`; anything else is no event.
fn event_of(line: String) -> Result(#(Int, String), Nil) {
  case string.split_once(line, " ") {
    Ok(#("t=" <> seconds, text)) ->
      case int.parse(seconds) {
        Ok(t) -> Ok(#(t, text))
        Error(Nil) -> Error(Nil)
      }
    _ -> Error(Nil)
  }
}

/// Whether the run's events hold an end event.
fn ended(run: RunFacts) -> Bool {
  let #(_, end) = scan(list.filter_map(run.events, event_of), 0)
  option.is_some(end)
}

/// The early bot ends before the first end event, and that event (its time and how
/// it ended) when there is one.
fn scan(
  events: List(#(Int, String)),
  early: Int,
) -> #(Int, Option(#(Int, End))) {
  case events {
    [] -> #(early, None)
    [#(t, text), ..rest] ->
      case class(text) {
        Ends(end) -> #(early, Some(#(t, end)))
        Progress ->
          case bot_note(text) {
            Some("ended early") -> scan(rest, early + 1)
            _ -> scan(rest, early)
          }
        Unknown -> scan(rest, early)
      }
  }
}

/// What a run came to: how it ended at its first end event, after how long, the kinds
/// of alarm that fired, its early bot ends, and its memory at the start and the end.
fn outcome(run: RunFacts) -> Outcome {
  let events = list.filter_map(run.events, event_of)
  let #(early_ends, ending) = scan(events, 0)
  let #(end, length_s) = case ending, events {
    Some(#(t, end)), [#(first, _), ..] -> #(end, Some(t - first))
    Some(#(_, end)), [] -> #(end, None)
    None, _ -> #(WithoutRecord, None)
  }
  Outcome(
    run: Some(run.id),
    end:,
    length_s:,
    alarms: list.map(run.alarms, alarm_kind) |> list.unique,
    early_ends:,
    first_mib: mib_of(run.first_rss),
    last_mib: mib_of(run.last_rss),
  )
}

/// The memory of a memory line, when there is one that reads.
fn mib_of(line: Option(String)) -> Option(Int) {
  line |> option.then(memory_line) |> option.map(fn(line) { line.1 })
}

/// The kind of an alarm line `t=<seconds> <kind>: <text>`: the words before the first
/// colon and space; a line with none is kept whole.
fn alarm_kind(line: String) -> String {
  let text = case string.split_once(line, " ") {
    Ok(#("t=" <> seconds, rest)) ->
      case int.parse(seconds) {
        Ok(_) -> rest
        Error(Nil) -> line
      }
    _ -> line
  }
  case string.split_once(text, ": ") {
    Ok(#(kind, _)) -> kind
    Error(Nil) -> text
  }
}
