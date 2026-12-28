//// How the sweep reads what the server answered to one press: the frames inside the reply
//// window, each stamped with the bot's clock when it was read.

import bots/sitting_bot/cast_checks
import bots/sitting_bot/effects.{PressConfirmed, PressRefused}
import bots/spell_sweep/answer.{
  Cast, Confirmed, NoAnswer, NoTargetInReach, Refused, Timed,
}
import gleam/list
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
  list.map(units, fn(unit) {
    #(unit, [
      sitting_effect_support.hit(
        amount: 10,
        overkill: 0,
        absorbed: 0,
        shield_absorbed: 0,
      ),
    ])
  })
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

/// The units of the near scene: the player, its grouped ally and the creature.
const ally = 0x3002

const creature = 0x2001

const scene = answer.Units(caster: player, ally: Some(ally), foe: creature)

/// The cast id of a child of the press's cast, and its Spell4.
const child_cast_id = 8

const child_spell = 42_908

fn child_started(at_ms at_ms: Int) -> answer.Timed {
  Timed(
    at_ms:,
    effect: effects.CastStarted(
      cast_id: child_cast_id,
      spell4_id: child_spell,
      root_spell4_id: spell,
      parent_spell4_id: spell,
      caster_unit_id: player,
    ),
  )
}

fn gone(
  cast_id cast_id: Int,
  phase phase: Int,
  units units: List(Int),
) -> answer.Timed {
  Timed(
    at_ms: 11_000,
    effect: effects.CastWent(
      cast_id:,
      spell4_id: spell,
      phase:,
      rows: list_of_rows(units:),
    ),
  )
}

fn ticked(cast_id cast_id: Int, unit_id unit_id: Int) -> answer.Timed {
  Timed(
    at_ms: 12_000,
    effect: effects.CastTicked(
      cast_id:,
      spell4_id: spell,
      effect_id: 1,
      unit_id:,
      rows: [],
    ),
  )
}

fn word_of(
  seen seen: List(answer.Timed),
  summoned summoned: List(Int),
) -> String {
  let reach =
    answer.reach(
      units: scene,
      client_cast_id:,
      spell4_id: spell,
      seen:,
      summoned:,
    )
  answer.baseline_word(answer: classified(seen:), reach:)
}

/// A go (0x7f4) reaches a unit only when it lists an effect row on it: a unit it only names is
/// not reached, though a later go, a child's go or a tick on it still reaches it.
pub fn a_unit_a_go_names_with_no_effect_is_not_reached_test() -> Nil {
  use <- owned_test.run(10_000)
  let opened = [confirmed(at_ms: 10_020), started(at_ms: 10_030)]
  let named = fn(cast_id, targets) {
    Timed(
      at_ms: 11_000,
      effect: sitting_effect_support.cast_went(
        cast_id:,
        spell4_id: spell,
        rows: targets,
      ),
    )
  }
  let no_row = named(server_cast_id, [#(creature, [])])
  list.each(
    [
      #("the creature alone", [no_row], "nothing"),
      #("the ally alone", [named(server_cast_id, [#(ally, [])])], "nothing"),
      #(
        "the creature with none and the caster with one",
        [
          named(server_cast_id, [
            #(creature, []),
            ..list_of_rows(units: [player])
          ]),
        ],
        "self",
      ),
      #(
        "then a later go on the creature",
        [no_row, gone(cast_id: server_cast_id, phase: 1, units: [creature])],
        "foe",
      ),
      #(
        "then a tick on the creature",
        [no_row, ticked(cast_id: server_cast_id, unit_id: creature)],
        "foe",
      ),
      #(
        "then a child's go with a row on it",
        [
          no_row,
          child_started(at_ms: 10_500),
          gone(cast_id: child_cast_id, phase: 0, units: [creature]),
        ],
        "foe",
      ),
    ],
    fn(row) {
      let #(what, more, word) = row
      assert word_of(seen: list.append(opened, more), summoned: []) == word
        as { what <> " reads " <> word }
    },
  )
}

/// The press is judged on everything its casts did: a go of the pressed spell, a child's go
/// after an empty first go, a later go and a tick each reach the unit they name. A tick of a
/// cast an earlier press started is not this press's.
pub fn a_press_reads_foe_when_any_of_its_casts_strikes_the_creature_test() -> Nil {
  use <- owned_test.run(10_000)
  let opened = [confirmed(at_ms: 10_020), started(at_ms: 10_030)]
  let after = fn(more) {
    word_of(seen: list.append(opened, more), summoned: [])
  }
  let empty_first = gone(cast_id: server_cast_id, phase: 0, units: [])
  list.each(
    [
      #(
        "the first go",
        [
          gone(cast_id: server_cast_id, phase: 0, units: [creature]),
        ],
        "foe",
      ),
      #(
        "a child cast's go after an empty first go",
        [
          empty_first,
          child_started(at_ms: 10_500),
          gone(cast_id: child_cast_id, phase: 0, units: [creature]),
        ],
        "foe",
      ),
      #(
        "a later go",
        [
          empty_first,
          gone(cast_id: server_cast_id, phase: 1, units: [creature]),
        ],
        "foe",
      ),
      #(
        "a tick",
        [empty_first, ticked(cast_id: server_cast_id, unit_id: creature)],
        "foe",
      ),
      #(
        "a tick of an earlier press's cast",
        [
          empty_first,
          ticked(cast_id: 6, unit_id: creature),
        ],
        "nothing",
      ),
      #(
        "a go on the ally",
        [
          gone(cast_id: server_cast_id, phase: 0, units: [ally]),
        ],
        "ally",
      ),
      #(
        "a go on the creature and the caster",
        [
          gone(cast_id: server_cast_id, phase: 0, units: [creature, player]),
        ],
        "foe+self",
      ),
      #(
        "a go on the creature, a tick on the ally",
        [
          gone(cast_id: server_cast_id, phase: 0, units: [creature]),
          ticked(cast_id: server_cast_id, unit_id: ally),
        ],
        "foe+ally",
      ),
    ],
    fn(row) {
      let #(what, more, word) = row
      assert after(more) == word as { what <> " reads " <> word }
    },
  )
}

/// With no foe or ally reached, a press reads what it did to its caster: a row on the caster
/// reads self, a unit made for the caster reads summon, and a go with no row and nothing after
/// reads nothing. A change that names no cast is not read. A refusal reads as before.
pub fn a_press_reads_self_summon_or_nothing_when_no_foe_or_ally_is_reached_test() -> Nil {
  use <- owned_test.run(10_000)
  let opened = [confirmed(at_ms: 10_020), started(at_ms: 10_030)]
  let empty_go = gone(cast_id: server_cast_id, phase: 0, units: [])
  let property =
    Timed(
      at_ms: 10_040,
      effect: effects.PropertiesChanged(unit_id: player, properties: [
        effects.Property(property_id: 100, base: Ok(1.0), value: Ok(2.0)),
      ]),
    )
  let interrupt_armor =
    Timed(
      at_ms: 10_040,
      effect: effects.UnitStat(
        unit_id: player,
        stat: "interrupt armor",
        value: 1,
      ),
    )
  list.each(
    [
      #(
        "a property change of the caster, which names no cast",
        [empty_go, property],
        [],
        "nothing",
      ),
      #(
        "an interrupt armor change of the caster, which names no cast",
        [empty_go, interrupt_armor],
        [],
        "nothing",
      ),
      #(
        "rows on the caster only",
        [
          gone(cast_id: server_cast_id, phase: 0, units: [player]),
        ],
        [],
        "self",
      ),
      #("a unit made for the caster", [empty_go], [0x4001], "summon"),
      #(
        "a unit made for the caster and a row on it",
        [
          gone(cast_id: server_cast_id, phase: 0, units: [player]),
        ],
        [0x4001],
        "self+summon",
      ),
      #("a go with no row and nothing after", [empty_go], [], "nothing"),
      #("a press confirmed with no go", [], [], "started"),
      #(
        "a refusal",
        [
          Timed(
            at_ms: 10_040,
            effect: PressRefused(client_cast_id:, spell4_id: spell, result: 51),
          ),
        ],
        [],
        "refused 51",
      ),
    ],
    fn(row) {
      let #(what, more, summoned, word) = row
      assert word_of(seen: list.append(opened, more), summoned:) == word
        as { what <> " reads " <> word }
    },
  )
}
