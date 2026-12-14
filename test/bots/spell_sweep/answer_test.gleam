//// How the sweep reads what the server answered to one press: the frames inside the reply
//// window, each stamped with the bot's clock when it was read.

import bots/sitting_bot/cast_checks
import bots/sitting_bot/effects.{PressConfirmed, PressRefused}
import bots/spell_sweep/answer.{
  Cast, Confirmed, NoAnswer, NoTargetInReach, Refused, Timed,
}
import gleam/option.{Some}
import support/sitting_effect_support
import tools/owned_test

/// The player's unit, the press's client id and server id, and Spell4 32820, the spell cast.
const player = 0x3001

const client_cast_id = 50

const server_cast_id = 7

const spell = 32_820

const sent_ms = 10_000

fn started(at_ms at_ms: Int) -> answer.Timed {
  Timed(
    at_ms:,
    effect: sitting_effect_support.cast_started(
      cast_id: server_cast_id,
      spell4_id: spell,
      caster_unit_id: player,
    ),
  )
}

fn went(at_ms at_ms: Int, units units: List(Int)) -> answer.Timed {
  Timed(
    at_ms:,
    effect: sitting_effect_support.cast_went(
      cast_id: server_cast_id,
      spell4_id: spell,
      rows: list_of_rows(units:),
    ),
  )
}

fn list_of_rows(units units: List(Int)) -> List(#(Int, List(effects.Row))) {
  case units {
    [] -> []
    [unit, ..rest] -> [
      #(unit, [
        sitting_effect_support.hit(
          amount: 10,
          overkill: 0,
          absorbed: 0,
          shield_absorbed: 0,
        ),
      ]),
      ..list_of_rows(units: rest)
    ]
  }
}

fn finished(at_ms at_ms: Int) -> answer.Timed {
  Timed(
    at_ms:,
    effect: effects.CastFinished(
      cast_id: server_cast_id,
      spell4_id: spell,
      caster_unit_id: player,
    ),
  )
}

fn confirmed(at_ms at_ms: Int) -> answer.Timed {
  Timed(at_ms:, effect: PressConfirmed(client_cast_id:, server_cast_id:))
}

fn classified(seen seen: List(answer.Timed)) -> answer.Answer {
  answer.classify(client_cast_id:, spell4_id: spell, sent_ms:, seen:)
}

/// A 0x07FF, then a 0x07F4 with two target rows, then a 0x07FE read inside the window give
/// "cast started, went (2 rows), finished" (the client's readers of the three messages,
/// 0x7ff start, 0x7f4 go, 0x7fe finish).
pub fn answer_cast_started_went_finished_test() -> Nil {
  use <- owned_test.run(10_000)
  let seen = [
    confirmed(at_ms: 10_020),
    started(at_ms: 10_030),
    went(at_ms: 11_280, units: [0x2001, 0x2002]),
    finished(at_ms: 11_290),
  ]
  let heard = classified(seen:)
  assert heard == Cast(went_rows: Some(2), finished: True)
    as "a cast that started, went on two units and finished"
  assert answer.describe(answer: heard)
    == "cast started, went (2 rows), finished"
    as "the line a person reads"
  assert answer.word(answer: heard) == "cast" as "the word the baseline holds"
  assert answer.complete(answer: heard)
    as "the answer is whole, so the bot need not wait out the window"
}

/// A 0x07FC read inside the window is "refused with result R", R named by the client's cast
/// result list: 15 is SpellCooldown, 91 NoTarget.
pub fn answer_refused_names_result_test() -> Nil {
  use <- owned_test.run(10_000)
  let refusal = fn(result) {
    classified(seen: [
      Timed(
        at_ms: 10_040,
        effect: PressRefused(client_cast_id:, spell4_id: spell, result:),
      ),
    ])
  }
  assert refusal(15) == Refused(result: 15)
    as "the refusal keeps the client's result number"
  assert answer.describe(answer: refusal(15))
    == "refused with result 15 (SpellCooldown)"
    as "15 is named by the client's cast result list"
  assert answer.describe(answer: refusal(91))
    == "refused with result 91 (NoTarget)"
    as "91 is named by the client's cast result list"
  assert answer.word(answer: refusal(15)) == "refused 15"
    as "the word the baseline holds"
  // A refusal of another press is not this press's answer.
  assert classified(seen: [
      Timed(
        at_ms: 10_040,
        effect: PressRefused(client_cast_id: 51, spell4_id: 1, result: 15),
      ),
    ])
    == NoAnswer
    as "a refusal of the press 51 says nothing of the press 50"
}

/// No frame inside the reply window is "no answer": none read at all, or one read after the
/// window (`cast_checks.reply_window_ms`, 5000 ms, a marked guess) ended.
pub fn answer_no_frame_in_window_is_no_answer_test() -> Nil {
  use <- owned_test.run(10_000)
  assert cast_checks.reply_window_ms == 5000
    as "the window is 5000 ms, this project's marked guess"
  assert classified(seen: []) == NoAnswer as "nothing was read"
  assert classified(seen: [started(at_ms: sent_ms + 5001)]) == NoAnswer
    as "a start read after the window ended is no answer"
  assert classified(seen: [started(at_ms: sent_ms - 1)]) == NoAnswer
    as "a start read before the press was sent is not its answer"
  let heard = classified(seen: [])
  assert answer.describe(answer: heard) == "no answer"
    as "the line a person reads"
  assert answer.word(answer: heard) == "none" as "the word the baseline holds"
  assert !answer.complete(answer: heard)
    as "nothing is whole yet, so the bot waits out the window"
}

/// A 0x07FD confirm and a go with no 0x07FF start is an instant spell: "confirmed, went".
pub fn answer_confirm_only_instant_spell_test() -> Nil {
  use <- owned_test.run(10_000)
  let heard =
    classified(seen: [
      confirmed(at_ms: 10_020),
      went(at_ms: 10_030, units: [player]),
    ])
  assert heard == Confirmed(went: True)
    as "the press was confirmed and its go came with no start"
  assert answer.describe(answer: heard) == "confirmed, went"
    as "the line a person reads"
  assert answer.word(answer: heard) == "effect" as "the word the baseline holds"
}

/// A go with no row on a caster-kind area spell is "no target in reach", not a failure: the
/// area struck nobody.
pub fn answer_empty_go_is_no_target_in_reach_test() -> Nil {
  use <- owned_test.run(10_000)
  let heard =
    classified(seen: [
      confirmed(at_ms: 10_020),
      started(at_ms: 10_030),
      went(at_ms: 10_040, units: []),
    ])
  assert heard == NoTargetInReach as "a go that names no unit struck nobody"
  assert answer.describe(answer: heard) == "no target in reach"
    as "the line a person reads"
  assert answer.word(answer: heard) == "no target"
    as "the word the baseline holds"
}
