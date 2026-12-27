//// What the server answered to one press, read from the frames inside the reply window.

import bots/sitting_bot/cast_checks
import bots/sitting_bot/effects.{type Effect}
import genesis_prime/data/message/cast_result
import gleam/int
import gleam/list
import gleam/option.{type Option, None, Some}
import gleam/result
import gleam/string

/// A message of the server and the milliseconds, on the bot's clock, at which the bot read it.
pub type Timed {
  Timed(at_ms: Int, effect: Effect)
}

/// The server's answer to a press.
pub type Answer {
  /// A cast started (0x7ff), went with rows (0x7f4) or not yet, and finished (0x7fe) or not.
  Cast(went_rows: Option(Int), finished: Bool)
  /// The press was confirmed (0x7fd) and no cast started; whether a go followed.
  Confirmed(went: Bool)
  /// The press was refused (0x7fc) with this result.
  Refused(result: Int)
  /// A go with no row: no unit was in reach.
  NoTargetInReach
  /// No frame for the press inside the reply window.
  NoAnswer
}

/// The units a press can reach: the caster, the grouped ally and the creatures.
pub type Units {
  Units(caster: Int, ally: Option(Int), foes: List(Int))
}

/// Whom everything a press's casts did reached: a creature, the grouped ally, the caster, and
/// whether a unit was made for the caster.
pub type Reach {
  Reach(foe: Bool, ally: Bool, self: Bool, summon: Bool)
}

/// The reach of the press. A stub: it reaches nobody.
pub fn reach(
  units _units: Units,
  client_cast_id _client_cast_id: Int,
  spell4_id _spell4_id: Int,
  seen _seen: List(Timed),
  summoned _summoned: List(Int),
) -> Reach {
  Reach(foe: False, ally: False, self: False, summon: False)
}

/// The word the baseline holds for a press. A stub: the answer's own word.
pub fn baseline_word(answer answer: Answer, reach _reach: Reach) -> String {
  word(answer:)
}

/// The answer the frames give to the press `client_cast_id` of the spell `spell4_id` sent at
/// `sent_ms`: only the frames read inside the reply window count. The press's casts are the
/// server cast id its 0x7fd gives and any cast the 0x7ff names the spell for (a spell may start
/// the cast under its own id or as the root of another). A refusal names the press by its client
/// cast id, so another press's refusal is not this answer.
pub fn classify(
  client_cast_id client_cast_id: Int,
  spell4_id spell4_id: Int,
  sent_ms sent_ms: Int,
  seen seen: List(Timed),
) -> Answer {
  let inside =
    list.filter_map(seen, fn(timed) {
      case cast_checks.inside_window(sent_ms:, at_ms: timed.at_ms) {
        True -> Ok(timed.effect)
        False -> Error(Nil)
      }
    })
  let refused =
    list.find_map(inside, fn(effect) {
      case effect {
        effects.PressRefused(client_cast_id: refused, result:, ..)
          if refused == client_cast_id
        -> Ok(result)
        _ -> Error(Nil)
      }
    })
  let confirmed_ids =
    list.filter_map(inside, fn(effect) {
      case effect {
        effects.PressConfirmed(client_cast_id: confirmed, server_cast_id:)
          if confirmed == client_cast_id
        -> Ok(server_cast_id)
        _ -> Error(Nil)
      }
    })
  let started_ids =
    list.filter_map(inside, fn(effect) {
      case effect {
        effects.CastStarted(
          cast_id:,
          spell4_id: started,
          root_spell4_id: root,
          ..,
        )
          if started == spell4_id || root == spell4_id
        -> Ok(cast_id)
        _ -> Error(Nil)
      }
    })
  let ours = list.append(confirmed_ids, started_ids)
  let went =
    list.find_map(inside, fn(effect) {
      case effect {
        effects.CastWent(cast_id:, rows:, ..) ->
          case list.contains(ours, cast_id) {
            True -> Ok(list.length(rows))
            False -> Error(Nil)
          }
        _ -> Error(Nil)
      }
    })
    |> option.from_result
  let finished =
    list.any(inside, fn(effect) {
      case effect {
        effects.CastFinished(cast_id:, ..) -> list.contains(ours, cast_id)
        _ -> False
      }
    })
  case refused, started_ids, confirmed_ids, went {
    Ok(result), _, _, _ -> Refused(result:)
    _, _, _, Some(0) -> NoTargetInReach
    _, [_, ..], _, _ -> Cast(went_rows: went, finished:)
    _, [], [_, ..], _ -> Confirmed(went: option.is_some(went))
    _, [], [], _ -> NoAnswer
  }
}

/// How long the press's cast took, from its start to its last go. The cast starts when the
/// server confirms the press (0x7fd) and its goes (0x7f4) carry the cast id the confirm gives;
/// with no confirm (a spell that casts under its own start) it is the 0x7ff that names the
/// spell, its own or as a root. The finish (0x7fe) is no mark: an effect that lasts after the
/// last go holds the cast open (a go at 1900 ms finishes at 2900 ms, a damage over time for
/// much longer), so the cast time shows in the last go.
pub fn span_ms(
  seen seen: List(Timed),
  client_cast_id client_cast_id: Int,
  spell4_id spell4_id: Int,
) -> Option(Int) {
  case start_of(seen:, client_cast_id:, spell4_id:) {
    Error(Nil) -> None
    Ok(#(cast_id, started_ms)) ->
      list.filter_map(seen, fn(timed) {
        case timed.effect {
          effects.CastWent(cast_id: went, ..) if went == cast_id ->
            Ok(timed.at_ms - started_ms)
          _ -> Error(Nil)
        }
      })
      |> list.reduce(int.max)
      |> option.from_result
  }
}

/// Whether the press's cast has finished (0x7fe) in the frames seen.
pub fn finished(
  seen seen: List(Timed),
  client_cast_id client_cast_id: Int,
  spell4_id spell4_id: Int,
) -> Bool {
  case start_of(seen:, client_cast_id:, spell4_id:) {
    Error(Nil) -> False
    Ok(#(cast_id, _)) ->
      list.any(seen, fn(timed) {
        case timed.effect {
          effects.CastFinished(cast_id: finished, ..) -> finished == cast_id
          _ -> False
        }
      })
  }
}

/// The cast the press starts and when the bot read its start: the server's cast id from the
/// confirm of the press, else the cast the 0x7ff names the spell for.
fn start_of(
  seen seen: List(Timed),
  client_cast_id client_cast_id: Int,
  spell4_id spell4_id: Int,
) -> Result(#(Int, Int), Nil) {
  result.lazy_or(confirmed_start(seen:, client_cast_id:), fn() {
    list.find_map(seen, fn(timed) {
      case timed.effect {
        effects.CastStarted(
          cast_id:,
          spell4_id: named,
          root_spell4_id: root,
          ..,
        )
          if named == spell4_id || root == spell4_id
        -> Ok(#(cast_id, timed.at_ms))
        _ -> Error(Nil)
      }
    })
  })
}

/// The server's cast id the confirm (0x7fd) of the press gives and when the bot read the confirm.
pub fn confirmed_start(
  seen seen: List(Timed),
  client_cast_id client_cast_id: Int,
) -> Result(#(Int, Int), Nil) {
  list.find_map(seen, fn(timed) {
    case timed.effect {
      effects.PressConfirmed(client_cast_id: confirmed, server_cast_id:)
        if confirmed == client_cast_id
      -> Ok(#(server_cast_id, timed.at_ms))
      _ -> Error(Nil)
    }
  })
}

/// Whether the frames seen already hold the whole answer, so the bot need not wait out the window.
pub fn complete(answer answer: Answer) -> Bool {
  case answer {
    Cast(went_rows: Some(_), finished: True) -> True
    Cast(..) -> False
    Confirmed(went:) -> went
    Refused(..) | NoTargetInReach -> True
    NoAnswer -> False
  }
}

/// The answer as a person reads it.
pub fn describe(answer answer: Answer) -> String {
  case answer {
    Cast(went_rows:, finished:) ->
      string.join(
        list.flatten([
          ["cast started"],
          case went_rows {
            Some(1) -> ["went (1 row)"]
            Some(rows) -> ["went (" <> int.to_string(rows) <> " rows)"]
            None -> []
          },
          case finished {
            True -> ["finished"]
            False -> []
          },
        ]),
        ", ",
      )
    Confirmed(went: True) -> "confirmed, went"
    Confirmed(went: False) -> "confirmed, no go"
    Refused(result:) ->
      "refused with result "
      <> int.to_string(result)
      <> " ("
      <> string.inspect(cast_result.from_value(result))
      <> ")"
    NoTargetInReach -> "no target in reach"
    NoAnswer -> "no answer"
  }
}

/// The answer as the baseline file holds it.
pub fn word(answer answer: Answer) -> String {
  case answer {
    Cast(went_rows: Some(_), ..) -> "cast"
    Cast(went_rows: None, ..) -> "started"
    Confirmed(went: True) -> "effect"
    Confirmed(went: False) -> "confirmed"
    Refused(result:) -> "refused " <> int.to_string(result)
    NoTargetInReach -> "no target"
    NoAnswer -> "none"
  }
}
