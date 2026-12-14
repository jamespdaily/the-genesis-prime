//// What a sitting bot says of its hunt (`--hunt`, `--weapons-of`): five checks, each PASS,
//// FAIL or NOT SEEN, judged from what the bot sent and what the server told it.
////
//// ```
//// sent (target, press) ─▶ sent ┐
//// heard (casts, deaths, ───────┼▶ outcome ─▶ line
////        weapons, shown) heard ┘
//// the hunt's end, the connection's end ─▶ ended, closed
//// ```

import bots/sitting_bot/cast_checks.{type Verdict, Fail, NotSeen, Pass}
import bots/sitting_bot/hunt
import gleam/int
import gleam/list
import gleam/option.{type Option, None, Some}
import gleam/string

/// A check of the hunt.
pub type Check {
  Target
  Weapons
  AutoAttack
  Stop
  Kill
}

/// What a check says: a verdict and the reason a person reads.
pub type Outcome {
  Outcome(verdict: Verdict, reason: String)
}

/// What the bot sent that a check judges.
pub type Sent {
  /// 0x0185 naming the unit.
  Targeted(unit_id: Int)
  /// 0x00E3.
  Pressed
}

/// What the server told that a check judges.
pub type Heard {
  /// 0x07FF: a unit starts a cast at a target, a cast of its own and not one a spell it
  /// cast triggered (its parent Spell4 is 0).
  CastStart(caster_unit_id: Int, target_unit_id: Int)
  /// 0x07FC: a press was refused with this result.
  CastRefused(result: Int)
  /// 0x088C dead, or 0x0937 with health 0.
  Died(unit_id: Int)
  /// 0x0938 of stat 15 for a unit other than the bot's own.
  WeaponsOf(unit_id: Int, sheathed: Int)
  /// 0x0262: a player is shown.
  Shown(unit_id: Int, name: String)
}

/// How long after a press its cast start or refusal must have come, in milliseconds
/// (this project's guess: the server answers a press in the same tick).
const answer_within_ms = 2000

/// How long after the last press no cast start may come for the press to have stopped, in
/// milliseconds (this project's guess; the client repeats nothing of its own).
const stop_after_ms = 3000

/// The results the client's CastResult names as cooldowns.
fn is_cooldown(result: Int) -> Bool {
  result >= 14 && result <= 16
}

/// What the checks have read. Lists hold the newest first.
///
/// - `last_ms` is the latest time the bot sent or read something: once the connection is
///   closed, a check is judged no later than it.
pub opaque type State {
  State(
    own_unit_id: Int,
    creature_id: Option(Int),
    watching: Option(String),
    targeted: List(Int),
    presses: List(Int),
    starts: List(#(Int, Int)),
    refusals: List(#(Int, Int)),
    killed: Bool,
    ending: Option(hunt.Ending),
    hunter_unit: Option(Int),
    weapons: List(Int),
    closed: Option(String),
    last_ms: Int,
  )
}

/// The checks of a bot with this own unit id that hunts the creature (when it does) and
/// watches the player named (when it does).
pub fn new(
  own_unit_id own_unit_id: Int,
  creature_id creature_id: Option(Int),
  watching watching: Option(String),
) -> State {
  State(
    own_unit_id:,
    creature_id:,
    watching:,
    targeted: [],
    presses: [],
    starts: [],
    refusals: [],
    killed: False,
    ending: None,
    hunter_unit: None,
    weapons: [],
    closed: None,
    last_ms: 0,
  )
}

/// The checks after the bot sent something at `at_ms` since the sitting began.
pub fn sent(state state: State, sent sent: Sent, at_ms at_ms: Int) -> State {
  let state = State(..state, last_ms: int.max(state.last_ms, at_ms))
  case sent {
    Targeted(unit_id:) ->
      State(..state, targeted: list.append(state.targeted, [unit_id]))
    Pressed -> State(..state, presses: [at_ms, ..state.presses])
  }
}

/// The checks after the server told something at `at_ms` since the sitting began.
pub fn heard(
  state state: State,
  heard heard: Heard,
  at_ms at_ms: Int,
) -> State {
  let state = State(..state, last_ms: int.max(state.last_ms, at_ms))
  case heard {
    CastStart(caster_unit_id:, target_unit_id:) ->
      case caster_unit_id == state.own_unit_id {
        True ->
          State(..state, starts: [#(target_unit_id, at_ms), ..state.starts])
        False -> state
      }
    CastRefused(result:) ->
      State(..state, refusals: [#(result, at_ms), ..state.refusals])
    Died(unit_id:) ->
      case list.any(state.starts, fn(start) { start.0 == unit_id }) {
        True -> State(..state, killed: True)
        False -> state
      }
    WeaponsOf(unit_id:, sheathed:) ->
      case state.hunter_unit == Some(unit_id) {
        True -> State(..state, weapons: [sheathed, ..state.weapons])
        False -> state
      }
    Shown(unit_id:, name:) ->
      case state.watching == Some(name), state.hunter_unit {
        True, None -> State(..state, hunter_unit: Some(unit_id))
        _, _ -> state
      }
  }
}

/// The checks after the hunt ended.
pub fn ended(
  state state: State,
  ending ending: hunt.Ending,
  at_ms at_ms: Int,
) -> State {
  State(..state, ending: Some(ending), last_ms: int.max(state.last_ms, at_ms))
}

/// The checks after the server closed the connection, for this reason.
pub fn closed(state state: State, reason reason: String) -> State {
  State(..state, closed: Some(reason))
}

/// What the check says at `now_ms` since the sitting began. A closed connection stops the
/// clock at the last thing the bot sent or read, and a check still open says NOT SEEN with
/// the closing reason.
pub fn outcome(
  state state: State,
  check check: Check,
  now_ms now_ms: Int,
) -> Outcome {
  let now_ms = case state.closed {
    Some(_) -> int.min(now_ms, state.last_ms)
    None -> now_ms
  }
  let judged = case check {
    Target -> target_outcome(state)
    Weapons -> weapons_outcome(state)
    AutoAttack -> auto_attack_outcome(state, now_ms)
    Stop -> stop_outcome(state, now_ms)
    Kill -> kill_outcome(state)
  }
  case judged.verdict, state.closed {
    NotSeen, Some(reason) ->
      Outcome(..judged, reason: judged.reason <> "; " <> reason)
    _, _ -> judged
  }
}

/// The hunted Creature2 id as text.
fn creature_text(state: State) -> String {
  case state.creature_id {
    Some(id) -> int.to_string(id)
    None -> ""
  }
}

fn target_outcome(state: State) -> Outcome {
  case state.targeted {
    [] ->
      Outcome(
        NotSeen,
        "no creature " <> creature_text(state) <> " was targeted",
      )
    targeted ->
      case
        list.find(state.starts, fn(start) { list.contains(targeted, start.0) })
      {
        Ok(#(unit_id, _)) ->
          Outcome(
            Pass,
            "the bot's cast started at the target, unit "
              <> int.to_string(unit_id),
          )
        Error(Nil) ->
          case list.any(state.refusals, fn(refusal) { refusal.0 == 91 }) {
            True ->
              Outcome(
                Fail,
                "refused with 91 (no target) after the target was sent",
              )
            False ->
              Outcome(
                NotSeen,
                "the target was sent and no cast has started at it",
              )
          }
      }
  }
}

/// The answers to the presses, oldest first: the bot's own cast starts and every refusal
/// read from the first press on.
fn answers(state: State) -> List(#(Int, Option(Int))) {
  case list.last(state.presses) {
    Error(Nil) -> []
    Ok(first) ->
      list.append(
        list.map(state.starts, fn(start) { #(start.1, None) }),
        list.map(state.refusals, fn(refusal) { #(refusal.1, Some(refusal.0)) }),
      )
      |> list.filter(fn(answer) { answer.0 >= first })
      |> list.sort(fn(a, b) { int.compare(a.0, b.0) })
  }
}

fn count_of(count: Int, singular: String) -> String {
  case count {
    1 -> "1 " <> singular
    _ -> int.to_string(count) <> " " <> singular <> "s"
  }
}

fn auto_attack_outcome(state: State, now_ms: Int) -> Outcome {
  let presses = list.reverse(state.presses)
  let answers = answers(state)
  let started = list.count(answers, fn(answer) { answer.1 == None })
  let cooled =
    list.count(answers, fn(answer) {
      case answer.1 {
        Some(result) -> is_cooldown(result)
        None -> False
      }
    })
  let hard =
    list.find_map(answers, fn(answer) {
      case answer.1 {
        Some(result) ->
          case is_cooldown(result) {
            True -> Error(Nil)
            False -> Ok(result)
          }
        None -> Error(Nil)
      }
    })
  let oldest_unanswered = list.drop(presses, list.length(answers)) |> list.first
  case presses, hard, oldest_unanswered {
    [], _, _ -> Outcome(NotSeen, "no press was sent")
    _, Ok(result), _ ->
      Outcome(
        Fail,
        "a press was refused with "
          <> int.to_string(result)
          <> ", no cooldown"
          <> case result {
          // The client's check of the target's range (opcode.0xe3, CheckSpellPress) refuses
          // out of range before it sends; the bot does not measure the range.
          105 ->
            "; the client sends nothing out of range, and the bot does not measure the range, so this press may be one the client would not send"
          _ -> ""
        },
      )
    _, _, Ok(sent_ms) if now_ms - sent_ms >= answer_within_ms ->
      Outcome(Fail, "a press had no cast start and no refusal in 2 s")
    _, _, Ok(_) -> Outcome(NotSeen, "a press is waiting for its answer")
    _, _, Error(Nil) ->
      case started {
        0 ->
          Outcome(
            Fail,
            "only cooldown refusals followed the presses: "
              <> count_of(cooled, "cooldown refusal"),
          )
        _ ->
          Outcome(
            Pass,
            count_of(list.length(presses), "press")
              <> " answered by "
              <> count_of(started, "cast start")
              <> ", "
              <> count_of(cooled, "cooldown refusal"),
          )
      }
  }
}

fn stop_outcome(state: State, now_ms: Int) -> Outcome {
  case state.presses {
    [] -> Outcome(NotSeen, "no press was sent")
    [last, ..] -> {
      let after = list.count(state.starts, fn(start) { start.1 >= last })
      case after >= 2 {
        True ->
          Outcome(
            Fail,
            "the server repeats: "
              <> count_of(after, "cast start")
              <> " followed the last press",
          )
        False ->
          case now_ms - last >= stop_after_ms {
            True ->
              Outcome(
                Pass,
                "no second cast started in 3 s after the last press",
              )
            False ->
              Outcome(NotSeen, "3 s have not passed since the last press")
          }
      }
    }
  }
}

fn kill_outcome(state: State) -> Outcome {
  case state.killed, state.ending {
    True, _ -> Outcome(Pass, "the target died after the bot's cast at it")
    False, Some(hunt.TimedOut) ->
      case state.targeted {
        [] -> Outcome(NotSeen, "the deadline came with no creature targeted")
        _ -> Outcome(Fail, "the deadline came with the target alive")
      }
    False, Some(hunt.OwnDeath) -> Outcome(NotSeen, "the bot died first")
    False, _ ->
      Outcome(NotSeen, "the target has not died after a cast of the bot's")
  }
}

fn weapons_outcome(state: State) -> Outcome {
  case state.watching, state.hunter_unit {
    None, _ ->
      Outcome(
        NotSeen,
        "the server tells only other players' weapons state: run a second bot with --weapons-of",
      )
    Some(name), None ->
      Outcome(NotSeen, "the player " <> name <> " was never shown")
    Some(name), Some(_) -> {
      let reads = list.reverse(state.weapons)
      let drawn_then_sheathed = case
        list.drop_while(reads, fn(read) { read != 0 })
      {
        [] -> False
        [_, ..later] -> list.any(later, fn(read) { read != 0 })
      }
      case drawn_then_sheathed, reads, state.closed {
        True, _, _ ->
          Outcome(Pass, name <> "'s weapons were drawn, then sheathed")
        False, [], Some(_) ->
          Outcome(NotSeen, "no weapons state of " <> name <> " was read")
        False, _, _ ->
          Outcome(
            Fail,
            name
              <> "'s weapons states read: ["
              <> string.join(list.map(reads, int.to_string), ", ")
              <> "], with no draw before a sheathe",
          )
      }
    }
  }
}

/// The line a check prints: its name, its verdict, then its reason.
pub fn line(name name: String, outcome outcome: Outcome) -> String {
  name
  <> ": "
  <> cast_checks.word(verdict: outcome.verdict)
  <> ". "
  <> outcome.reason
}

/// The lines the sitting ends with: the five checks for a bot that hunts, the weapons check
/// alone for one that only watches.
pub fn lines(state state: State, now_ms now_ms: Int) -> List(String) {
  let of = fn(check) { outcome(state:, check:, now_ms:) }
  let weapons = line("hunt weapons", of(Weapons))
  case state.creature_id {
    None -> [weapons]
    Some(_) -> [
      line("hunt target", of(Target)),
      weapons,
      line("hunt auto-attack", of(AutoAttack)),
      line("hunt stop", of(Stop)),
      line("hunt kill", of(Kill)),
    ]
  }
}
