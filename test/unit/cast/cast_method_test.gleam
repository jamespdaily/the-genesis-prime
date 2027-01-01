//// The cast rule (`genesis_prime/unit/cast/cast`) for the abilities of the Multiphase,
//// Channeled, RapidTap and ChargeRelease methods: what each press sends, on a
//// clock the test drives, as a trace of the frames the caster is written, each cast
//// named k1, k2 and so on in the order its id first appears. The expected traces
//// are the messages the client's own code handles in that order:
//// `opcode.0x7fd`, `opcode.0x7ff.root_parent`, `opcode.0x7f4` with
//// `opcode.0x7f4.phase`, `opcode.0x7fe`, `opcode.0x801`, `opcode.0x814`,
//// `opcode.0x816`, `opcode.0x817`, `cast.stage_root_parent`,
//// `cast.charge_release_base`, `cast.current_cast`, `0x1403bfd60` (the stage a press
//// casts), `0x14053d1f0` (a channel's gos), `0x14053e5a0` and `0x14053e1b0` (the
//// cooldowns of each method) and `Spell4CastResult.vital_cost`. The rows the
//// spells come from are named at each assertion (`spell_tables`); the times of a
//// channel's pulses and of a Multiphase spell's phases are the design's choices,
//// stated where they are asserted.

import genesis_prime/data/message/cast_result.{
  type CastResult, CasterVitalCostResource1, CasterVitalCostResource3,
  CasterVitalCostResource5, Other, SpellCancelled,
}
import genesis_prime/data/message/crowd_control_state.{Silence}
import genesis_prime/data/message/spell_cast_confirmed
import genesis_prime/data/message/spell_cast_refused
import genesis_prime/data/message/spell_go
import genesis_prime/data/message/spell_started
import genesis_prime/data/message/spell_targets_removed
import genesis_prime/data/message/spell_threshold_closed
import genesis_prime/data/message/spell_threshold_index
import genesis_prime/data/message/spell_threshold_opened
import genesis_prime/data/table/id.{Spell4EffectsId}
import genesis_prime/platform/socket/frame.{type Frame}
import genesis_prime/platform/step/step.{type TimerId, LogDebug}
import genesis_prime/shared/combat/cooldown
import genesis_prime/shared/combat/strike_tell
import genesis_prime/shared/spell/class_resource
import genesis_prime/shared/spell/crowd_control
import genesis_prime/shared/spell/spell_plan.{
  type Plans, type Spell, AtFirstGo, CastGate, Spell, Stage,
}
import genesis_prime/shared/spell/target_mechanic.{Targeted, Targeting}
import genesis_prime/shared/unit/unit_news.{CastFinished}
import genesis_prime/shared/unit/unit_properties
import genesis_prime/unit/cast/cost as cast_cost
import genesis_prime/unit/cast/state as cast_state
import genesis_prime/unit/cast/tick as cast_tick
import genesis_prime/unit/spell/strike
import gleam/dict
import gleam/int
import gleam/list
import gleam/option.{type Option, None, Some}
import gleam/string
import shared/combat/rating_support
import support/channel_support
import support/fixture_tables
import support/spell_tables
import tools/owned_test
import unit/cast/cast_support as support
import unit/cast/class_resource_support
import unit/spell/strike_support

/// One step of a scenario: the time and what the rule did then.
type Step =
  #(Int, List(cast_state.Effect))

/// The cast ids of the frames of the steps, in the order they first appear.
fn cast_ids(steps steps: List(Step)) -> List(Int) {
  list.flat_map(steps, fn(step) { support.writes(effects: step.1) })
  |> list.filter_map(cast_id_of)
  |> list.unique
}

fn cast_id_of(frame: Frame) -> Result(Int, Nil) {
  case frame.message_id {
    0x07FD -> {
      let assert Ok(confirmed) = spell_cast_confirmed.decode(frame.body)
      Ok(confirmed.server_cast_id)
    }
    0x07FF -> {
      let assert Ok(started) = spell_started.decode(frame.body)
      Ok(started.cast_id)
    }
    0x07F4 -> {
      let assert Ok(go) = spell_go.decode(frame.body)
      Ok(go.cast_id)
    }
    0x07FE -> Ok(support.finished_cast_id(frame))
    _ -> Error(Nil)
  }
}

/// The frames the caster is written, each as the time and a line: `7fd k1`,
/// `7ff k2 <spell> root <root> parent <parent>`, `7f4 k1 p<phase>`, `7fe k1`,
/// `811 k1` (a cast taken off its targets), `816 <spell> <resolving> <cooldown> k1`, `817 <spell> <index>`,
/// `814 <spell> <bit>` and `7fc <spell> <result>`.
fn trace(steps steps: List(Step)) -> List(#(Int, String)) {
  let ids = cast_ids(steps:)
  let label = fn(id) {
    case
      list.index_map(ids, fn(known, index) { #(known, index) })
      |> list.key_find(id)
    {
      Ok(index) -> "k" <> int.to_string(index + 1)
      Error(Nil) -> "id " <> int.to_string(id)
    }
  }
  list.flat_map(steps, fn(step) {
    list.map(support.writes(effects: step.1), fn(frame) {
      #(step.0, line(frame:, label:))
    })
  })
}

fn line(frame frame: Frame, label label: fn(Int) -> String) -> String {
  case frame.message_id {
    0x07FD -> {
      let assert Ok(confirmed) = spell_cast_confirmed.decode(frame.body)
      "7fd " <> label(confirmed.server_cast_id)
    }
    0x07FF -> {
      let assert Ok(started) = spell_started.decode(frame.body)
      string.join(
        [
          "7ff",
          label(started.cast_id),
          int.to_string(started.spell4_id),
          "root",
          int.to_string(started.root_spell4_id),
          "parent",
          int.to_string(started.parent_spell4_id),
        ],
        " ",
      )
    }
    0x07F4 -> {
      let assert Ok(go) = spell_go.decode(frame.body)
      "7f4 " <> label(go.cast_id) <> " p" <> int.to_string(go.phase)
    }
    0x07FE -> "7fe " <> label(support.finished_cast_id(frame))
    0x0811 -> {
      let assert Ok(removed) = spell_targets_removed.decode(frame.body)
      "811 " <> label(removed.cast_id)
    }
    0x0816 -> {
      let assert Ok(opened) = spell_threshold_opened.decode(frame.body)
      string.join(
        [
          "816",
          int.to_string(opened.spell4_id),
          int.to_string(opened.resolving_spell4_id),
          int.to_string(opened.cooldown_spell4_id),
          label(opened.cancel_cast_id),
        ],
        " ",
      )
    }
    0x0817 -> {
      let assert Ok(index) = spell_threshold_index.decode(frame.body)
      "817 "
      <> int.to_string(index.spell4_id)
      <> " "
      <> int.to_string(index.index)
    }
    0x0814 -> {
      let assert Ok(closed) = spell_threshold_closed.decode(frame.body)
      "814 "
      <> int.to_string(closed.spell4_id)
      <> " "
      <> int.to_string(closed.start_cooldowns)
    }
    0x07FC -> {
      let assert Ok(refused) = spell_cast_refused.decode(frame.body)
      "7fc "
      <> int.to_string(refused.spell4_id)
      <> " "
      <> int.to_string(cast_result.to_value(refused.result))
    }
    other -> "unexpected frame " <> int.to_string(other)
  }
}

/// The lines of a trace at one time.
fn lines(trace trace: List(#(Int, String))) -> List(String) {
  list.map(trace, fn(entry) { entry.1 })
}

/// The press, then every timer it starts and each that starts, at the time each
/// is due: the steps in order, the first being the press at `at`.
fn run(
  state state: cast_state.State,
  pressed pressed: List(cast_state.Effect),
  at ms: Int,
) -> #(cast_state.State, List(Step)) {
  let #(state, fired) =
    support.run_timers(state:, effects: pressed, from_ms: ms)
  #(state, [#(ms, pressed), ..fired])
}

/// The refusal a press at the time gets, as `<spell> <result>`.
fn refusal_line(effects effects: List(cast_state.Effect)) -> String {
  let assert [entry] = trace(steps: [#(0, effects)])
    as "a refused press writes one 0x7fc and nothing else"
  assert support.tells(effects:) == [] && support.started_timers(effects:) == []
  entry.1
}

fn result_value(result: CastResult) -> String {
  int.to_string(cast_result.to_value(result))
}

/// The spell, root and parent of each cast started, as the first viewer is told.
fn started_by_viewer(
  effects effects: List(cast_state.Effect),
) -> List(#(Int, Int, Int)) {
  support.started_told(effects:)
}

fn timers_of(effects effects: List(cast_state.Effect)) -> List(TimerId) {
  list.map(support.started_timers(effects:), fn(started) { started.0 })
}

fn is_accepted(effects effects: List(cast_state.Effect)) -> Bool {
  list.first(support.ids(frames: support.writes(effects:))) == Ok(0x07FD)
}

/// Whether the press was held: nothing is written and one timer waits.
fn is_held(effects effects: List(cast_state.Effect)) -> Bool {
  support.writes(effects:) == [] && list.length(timers_of(effects:)) == 1
}

fn press(
  state state: cast_state.State,
  bag_index bag_index: Int,
  at ms: Int,
) -> #(cast_state.State, List(cast_state.Effect)) {
  support.pressed(state:, bag_index:, target: 0, at: ms)
}

// ---------------------------------------------------------------- Multiphase

pub fn pulse_blast_goes_at_0_and_1250_ms_starts_its_child_in_phase_1_and_finishes_before_the_child_test() -> Nil {
  use <- owned_test.run(10_000)
  let #(state, pressed) =
    press(state: cast_state.new(), bag_index: support.pulse_blast, at: 1000)
  let #(_, steps) = run(state:, pressed:, at: 1000)
  assert trace(steps:)
    == [
      #(1000, "7fd k1"),
      #(1000, "7f4 k1 p0"),
      #(2250, "7f4 k1 p1"),
      #(2250, "7ff k2 37302 root 42276 parent 42276"),
      #(2250, "7f4 k2 p0"),
      #(2250, "7fe k1"),
      #(2251, "7f4 k2 p1"),
      #(2252, "7f4 k2 p2"),
      #(2253, "7f4 k2 p3"),
      #(2253, "7fe k2"),
    ]
    as "SpellPhase 5390 and 5391: Pulse Blast's phases at the running sums 0 and 1250 ms; Spell4Effects 95881 (phaseFlags 2) proxies 37302 in phase 1; SpellPhase 2820 to 2823: 37302's phases at 0, 1, 1 and 1 ms after its start; each Multiphase cast finishes after its last go (the design's sequence)"
}

pub fn quick_draw_goes_in_5_phases_and_starts_the_proxies_whose_caster_gate_passes_test() -> Nil {
  use <- owned_test.run(10_000)
  let #(state, pressed) =
    press(state: cast_state.new(), bag_index: support.quick_draw, at: 1000)
  let #(_, steps) = run(state:, pressed:, at: 1000)
  assert trace(steps:)
    == [
      #(1000, "7fd k1"),
      #(1000, "7f4 k1 p0"),
      #(1366, "7f4 k1 p1"),
      #(1366, "7ff k2 43498 root 43468 parent 43468"),
      #(1366, "7f4 k2 p0"),
      #(1366, "7fe k2"),
      #(1566, "7f4 k1 p2"),
      #(1566, "7ff k3 43499 root 43468 parent 43468"),
      #(1566, "7f4 k3 p0"),
      #(1566, "7fe k3"),
      #(1766, "7f4 k1 p3"),
      #(1766, "7ff k4 43498 root 43468 parent 43468"),
      #(1766, "7f4 k4 p0"),
      #(1766, "7fe k4"),
      #(1766, "7ff k5 43500 root 43468 parent 43468"),
      #(1766, "7f4 k5 p0"),
      #(2000, "7f4 k1 p4"),
      #(2000, "7fe k1"),
      #(2756, "7fe k5"),
    ]
    as "SpellPhase 5882 to 5886: delays 0, 366, 200, 200 and 234, so gos at 0, 366, 566, 766 and 1000 ms with the phase index as the byte (opcode.0x7f4.phase). Spell4Effects 196513 to 196522 have type 26 effects aimed at the caster behind caster apply 17301 (type 15, comparison 2 on 43500: the caster is not under cast 43500) or 17302 (comparison 1: it is); no cast of 43500 is live at a go, so 17301's start and 17302's do not: phase 1 (phaseFlags 2) starts 43498 by 196513, phase 2 (4) 43499 by 196514 and phase 3 (8) 43498 by 196515 and 43500 by 196516; phases 0 and 4 hold only 196522 (17302) and effect 196521 (type 80), which start nothing; 43500 is a Fluff (Spell4Effects 99472, type 17) with durationTime 990, so its cast k5 finishes 990 ms after its start, at 2756, while the others have no duration and finish at their go"
  assert list.flat_map(steps, fn(step) { started_by_viewer(effects: step.1) })
    == [
      #(43_468, 43_468, 0),
      #(43_498, 43_468, 43_468),
      #(43_499, 43_468, 43_468),
      #(43_498, 43_468, 43_468),
      #(43_500, 43_468, 43_468),
    ]
    as "the viewers are told Quick Draw's own start and each child the gates let start"
}

// ------------------------------------------------------------ the current cast

pub fn a_press_during_pulse_blast_is_refused_13_while_more_than_500_ms_of_its_casts_are_left_test() -> Nil {
  use <- owned_test.run(10_000)
  let #(state, pressed) =
    press(state: cast_state.new(), bag_index: support.pulse_blast, at: 1000)
  let assert [#(go_timer, 1250)] = support.started_timers(effects: pressed)
  let #(_, during) = press(state:, bag_index: support.pulse_blast, at: 1500)
  assert refusal_line(effects: during) == "7fc 42276 13"
    as "cast.current_cast: Pulse Blast (Multiphase, cast time 1250) is the current cast from its start and its go does not clear it; Spell4.42276 propertyFlags 0x4000002 has neither 0x1, 0x10 nor 0x40; 750 ms of its bar are left, more than the queue window"
  let #(state, step) = support.fired(state:, timer: go_timer, at: 2250)
  let #(state, held) = press(state:, bag_index: support.pulse_blast, at: 2251)
  assert support.writes(effects: held) == []
    as "cast.current_cast: Pulse Blast's finish at 2250 leaves its child 37302, which shows a cast bar of 3 ms (SpellPhase 2820 to 2823), as the current cast: 2 ms are left, so the press is held"
  let #(_, steps) = support.run_timers(state:, effects: step, from_ms: 2250)
  let assert Ok(#(_, last)) = list.find(steps, fn(step) { step.0 == 2253 })
    as "the child's last phase is at 2253"
  assert list.take(support.written_ids(effects: last), 2) == [0x07F4, 0x07FE]
  assert list.drop(support.written_ids(effects: last), 2) |> list.first
    == Ok(0x07FD)
    as "cast.current_cast: the finish of the child clears the current cast, and the held press is taken then"
}

pub fn quick_draw_is_refused_13_during_a_charge_while_gate_and_shred_pass_a_live_cast_test() -> Nil {
  use <- owned_test.run(10_000)
  let #(state, _) =
    press(state: cast_state.new(), bag_index: support.charged_shot, at: 1000)
  let #(_, quick_draw) = press(state:, bag_index: support.quick_draw, at: 2500)
  assert refusal_line(effects: quick_draw) == "7fc 43468 13"
    as "cast.current_cast: Charged Shot's base cast 34718 has a thresholdTime, so it shows a bar and is current; Spell4.43468 propertyFlags 0x4100002 has neither 0x1, 0x10 nor 0x40"
  let #(_, gate) = press(state:, bag_index: 5, at: 2500)
  assert is_accepted(effects: gate)
    as "Spell4.34355: propertyFlags 0x3 has 0x1, so Gate is never refused 13 (0x1403afb10)"
  let #(_, shred) = press(state:, bag_index: support.shred, at: 2500)
  assert is_accepted(effects: shred)
    as "Spell4.38766 and Spell4.38765: propertyFlags 0x4040003 has 0x1"
}

pub fn a_press_during_discharge_passes_because_discharge_has_the_flag_0x40_test() -> Nil {
  use <- owned_test.run(10_000)
  let #(state, _) =
    press(state: cast_state.new(), bag_index: support.discharge, at: 1000)
  let #(_, kick) = press(state:, bag_index: 3, at: 1100)
  assert is_accepted(effects: kick)
    as "Spell4.58832: propertyFlags 0x4000042 has 0x40, so a live Discharge leaves the caster free (0x1403afb10); Kick has no global cooldown (kind 3)"
  let #(state, _) =
    press(state: cast_state.new(), bag_index: support.pulse_blast, at: 1000)
  let #(_, kick) = press(state:, bag_index: 3, at: 1100)
  assert refusal_line(effects: kick) == "7fc 58591 13"
    as "the same press during Pulse Blast is refused 13"
}

// ------------------------------------------------------------------ Channeled

pub fn discharge_pulses_3_times_each_starting_80382_and_finishes_at_1250_ms_test() -> Nil {
  use <- owned_test.run(10_000)
  let #(state, pressed) =
    press(state: cast_state.new(), bag_index: support.discharge, at: 1000)
  assert support.delays_of(effects: pressed) == [410, 820, 1230, 1250]
    as "Spell4.58832: channelInitialDelay 410, channelPulseTime 410, channelMaxTime 1250: three pulses and the finish (0x14053d1f0; the times are the design's choice)"
  let #(_, steps) = run(state:, pressed:, at: 1000)
  assert trace(steps:)
    == [
      #(1000, "7fd k1"),
      #(1410, "7f4 k1 p0"),
      #(1410, "7ff k2 80382 root 58832 parent 58832"),
      #(1410, "7f4 k2 p0"),
      #(1410, "7ff k3 42569 root 58832 parent 80382"),
      #(1410, "7f4 k3 p0"),
      #(1410, "7fe k2"),
      #(1820, "7f4 k1 p1"),
      #(1820, "7ff k4 80382 root 58832 parent 58832"),
      #(1820, "7f4 k4 p0"),
      #(1820, "7ff k5 42569 root 58832 parent 80382"),
      #(1820, "7f4 k5 p0"),
      #(1820, "7fe k4"),
      #(2230, "7f4 k1 p2"),
      #(2230, "7ff k6 80382 root 58832 parent 58832"),
      #(2230, "7f4 k6 p0"),
      #(2230, "7ff k7 80383 root 58832 parent 80382"),
      #(2230, "7f4 k7 p0"),
      #(2230, "811 k3"),
      #(2230, "811 k5"),
      #(2230, "7ff k8 42568 root 58832 parent 80383"),
      #(2230, "7f4 k8 p0"),
      #(2230, "7fe k8"),
      #(2230, "7fe k7"),
      #(2230, "7fe k6"),
      #(2250, "7fe k1"),
    ]
    as "opcode.0x7f4.phase: the pulse index is the go's phase byte; Spell4Effects 173926 (phaseFlags -1) proxies 80382 in every phase; the cast ends at channelMaxTime. 80382's Proxy 212835 starts Power Charge 42569 behind 33154 (type 59: fewer than 2 stacks of 42569) on pulses 1 and 2 and its Proxy 212838 starts 80383 behind 32921 (exactly 2 stacks) on pulse 3; 80383's row 212836 (type 80) takes both 42569 casts off the caster, oldest first, one 0x811 each (opcode.0x811), and its Proxy 212837 starts 42568, as cast_discharge_test shows. Gap: the effect 141368 (damage, phaseFlags 1: pulse 0 only) is not in any go, since no go of this step names an effect; it lands with the damage step"
  let #(state, _) =
    press(state: cast_state.new(), bag_index: support.discharge, at: 1000)
  let #(_, quick_draw) = press(state:, bag_index: support.quick_draw, at: 1100)
  assert refusal_line(effects: quick_draw) == "7fc 43468 14"
    as "Spell4.58832: kind 0 with SpellCoolDown 159 (1250 ms) starts the global cooldown at the accept, so a kind 0 press 100 ms later is refused 14 (0x14046afc0)"
}

/// Discharge pressed at 1000 ms, its first two gos answered as they go, its third go
/// (phase 2, at 2230 ms) asked and its round left open, and its finish timer (2250 ms)
/// fired: the state, the third go as asked and the steps so far.
fn discharge_finished_with_its_last_round_open() -> #(
  cast_state.State,
  cast_state.GoAsked,
  List(Step),
) {
  let #(state, pressed) =
    press(state: cast_state.new(), bag_index: support.discharge, at: 1000)
  assert support.delays_of(effects: pressed) == [410, 820, 1230, 1250]
    as "Spell4.58832: channelInitialDelay 410, channelPulseTime 410, channelMaxTime 1250: three pulses and the finish (0x14053d1f0; the times are the design's choice)"
  let assert [_, _, last_go, finish] = timers_of(effects: pressed)
  let #(state, early) =
    support.run_timers_until(
      state:,
      effects: pressed,
      from_ms: 1000,
      until_ms: 2229,
    )
  let #(state, last) = support.fired_raw(state:, timer: last_go, at: 2230)
  let assert [asked] = support.goes_asked(effects: last)
    as "the third pulse asks its round and writes nothing until it closes"
  assert asked.phase == 2
  let #(state, ended) = support.fired_raw(state:, timer: finish, at: 2250)
  #(state, asked, [
    #(1000, pressed),
    ..list.append(early, [#(2230, last), #(2250, ended)])
  ])
}

/// The lines of a trace that name the first cast of a test, k1.
fn of_the_first_cast(
  trace trace: List(#(Int, String)),
) -> List(#(Int, String)) {
  list.filter(trace, fn(entry) {
    list.contains(string.split(entry.1, on: " "), "k1")
  })
}

pub fn a_channels_last_go_is_sent_when_its_strike_round_closes_after_the_finish_test() -> Nil {
  use <- owned_test.run(10_000)
  let #(state, asked, steps) = discharge_finished_with_its_last_round_open()
  assert of_the_first_cast(trace: trace(steps:))
    == [
      #(1000, "7fd k1"),
      #(1410, "7f4 k1 p0"),
      #(1820, "7f4 k1 p1"),
    ]
    as "the finish timer fired at 2250 ms while the third go's round was open: the cast does not end before its last go is written"
  let #(_, closed) =
    support.answered_with_no_targets(
      state:,
      effects: [cast_state.Strike(asked:)],
      at: 2300,
    )
  assert of_the_first_cast(
      trace: trace(steps: list.append(steps, [#(2300, closed)])),
    )
    == [
      #(1000, "7fd k1"),
      #(1410, "7f4 k1 p0"),
      #(1820, "7f4 k1 p1"),
      #(2300, "7f4 k1 p2"),
      #(2300, "7fe k1"),
    ]
    as "cast.channel_sequence: the client counts a channel's gos and expects them all before its 0x7fe, so the round that closes at 2300 ms, after the finish timer, writes its 0x7f4 and then the 0x7fe"
}

pub fn a_strike_round_that_never_closes_does_not_hold_the_channel_open_test() -> Nil {
  use <- owned_test.run(10_000)
  let #(state, asked, steps) = discharge_finished_with_its_last_round_open()
  let chosen =
    strike.Selection(
      asked:,
      units: [strike.Aimed(unit_id: 10, life: 3)],
      area: [10],
      blows: [strike_support.damage_effect()],
      controls: [],
      ticking: [],
      gates: [],
      players: [],
      acts_on_each_unit: False,
      leaves_out_primary: False,
      heals: [],
      stacks: [],
      foe: None,
    )
  let #(round, begun) =
    strike.begin(
      strike: strike.new(),
      selection: chosen,
      attacker: strike_support.attacker(),
      formulas: rating_support.formulas(),
      entropy: strike_support.seed_for(selection: chosen),
      gate: strike_support.passes_all(),
      now: support.at(ms: 2230),
    )
  assert closed_rounds(effects: begun) == []
    as "strike: a round with a unit to strike waits for its answer, which the creature never gives here"
  let deadline_ms = 2230 + strike_tell.deadline_ms
  let #(_, timed_out) =
    strike.timer_fired(strike: round, now: support.at(ms: deadline_ms))
  let assert [strike.Went(asked: closed, struck:, ..)] =
    closed_rounds(effects: timed_out)
    as "strike: the round closes at its deadline, 1 s after the go (strike_test), and names the unit that did not answer by leaving it out"
  assert closed == asked
  assert struck == []
  let #(_, written) =
    support.went(
      cast: state,
      caster: support.caster(),
      now: support.at(ms: deadline_ms),
      cast_id: closed.cast_id,
      phase: closed.phase,
      struck:,
    )
  assert of_the_first_cast(
      trace: trace(steps: list.append(steps, [#(deadline_ms, written)])),
    )
    == [
      #(1000, "7fd k1"),
      #(1410, "7f4 k1 p0"),
      #(1820, "7f4 k1 p1"),
      #(3230, "7f4 k1 p2"),
      #(3230, "7fe k1"),
    ]
    as "opcode.0x7f4 and cast.channel_sequence: the client counts a channel's gos and expects all before the 0x7fe, so the last go is written when its round closes, at the deadline, and the 0x7fe follows at once; the cast waits for nothing else"
}

/// The rounds the strike rule closed among these effects, as it tells the cast rule.
fn closed_rounds(effects effects: List(strike.Effect)) -> List(strike.Effect) {
  strike_support.only(effects:, kinds: [strike_support.RoundClosed])
}

pub fn electrocute_pulses_6_times_and_finishes_with_its_last_pulse_test() -> Nil {
  use <- owned_test.run(10_000)
  assert support.ability(base: 25_473).spell4_id.value == 41_276
  let costless = Spell(..support.ability(base: 25_473), costs: [])
  let plans = support.with_spells(plans: support.plans(), spells: [costless])
  let #(state, pressed) =
    support.pressed_in(
      plans:,
      state: cast_state.new(),
      caster: support.caster(),
      bag_index: 7,
      target: 0,
      at: 1000,
    )
  assert support.delays_of(effects: pressed)
    == [500, 1000, 1500, 2000, 2500, 3000]
    as "Spell4.41276: channelInitialDelay 500, channelPulseTime 500, channelMaxTime 3000: six pulses, the last at the max time, which ends the cast (0x14053d1f0)"
  let #(_, steps) = run(state:, pressed:, at: 1000)
  let gos =
    list.filter(trace(steps:), fn(entry) { string.starts_with(entry.1, "7f4") })
  assert list.map(gos, fn(entry) { entry.1 })
    == [
      "7f4 k1 p0",
      "7f4 k1 p1",
      "7f4 k1 p2",
      "7f4 k1 p3",
      "7f4 k1 p4",
      "7f4 k1 p5",
    ]
    as "opcode.0x7f4.phase: the phases 0 to 5"
  assert list.last(trace(steps:)) == Ok(#(4000, "7fe k1"))
    as "the finish comes at channelMaxTime, 3000 ms after the accept"
}

pub fn a_0x801_for_a_live_channel_cancels_its_pulses_and_finish_and_ends_it_for_all_test() -> Nil {
  use <- owned_test.run(10_000)
  list.each([#(SpellCancelled, 1), #(Other(11), 1)], fn(cancel) {
    let #(state, pressed) =
      press(state: cast_state.new(), bag_index: support.discharge, at: 1000)
    let id = support.pressed_id(effects: pressed)
    let assert Ok(#(_, effects)) =
      support.cancelled(
        state:,
        cast_id: id,
        reason: cancel.0,
        bit: cancel.1,
        at: 1500,
      )
      as "opcode.0x801: 6 and 11 with the bit 1 are what the client sends for a cast that ends"
    assert list.sort(support.cancelled_timers(effects:), fn(first, second) {
        int.compare(support.timer_number(first), support.timer_number(second))
      })
      == list.sort(timers_of(effects: pressed), fn(first, second) {
        int.compare(support.timer_number(first), support.timer_number(second))
      })
      as "the three pulses and the finish are cancelled"
    assert support.ids(frames: support.writes(effects:)) == [0x07FE]
      as "no go, only the finish"
    assert support.tells(effects:) == [CastFinished(cast_id: id)]
      as "the map is told too"
  })
}

// ------------------------------------------------------------------ cooldowns

pub fn a_channels_cooldown_starts_at_its_count_go_or_at_a_cancels_finish_test() -> Nil {
  use <- owned_test.run(10_000)
  let discharge = Spell(..support.ability(base: 38_201), cooldown_ms: 20_000)
  let plans = support.with_spells(plans: support.plans(), spells: [discharge])
  let press_in = fn(state, bag_index, at) {
    support.pressed_in(
      plans:,
      state:,
      caster: support.caster(),
      bag_index:,
      target: 0,
      at:,
    )
  }
  let #(state, pressed) = press_in(cast_state.new(), support.discharge, 1000)
  let assert [#(first, 410), #(second, 820), #(third, 1230), #(_, 1250)] =
    support.started_timers(effects: pressed)
  let #(state, _) = support.fired(state:, timer: first, at: 1410)
  let #(state, _) = support.fired(state:, timer: second, at: 1820)
  let #(_, before_count) = press_in(state, support.discharge, 2100)
  assert is_held(effects: before_count)
    as "0x14053e5a0: the cooldown starts at the go that reaches the count, so after two of three pulses a press is only held for the global cooldown, not refused 15"
  let #(state, _) = support.fired(state:, timer: third, at: 2230)
  let #(_, after_count) = press_in(state, support.discharge, 2300)
  assert refusal_line(effects: after_count) == "7fc 58832 15"
    as "the third pulse starts the cooldown: 20000 ms from 2230 leaves 19930 at 2300"
  let #(state, pressed) = press_in(cast_state.new(), support.discharge, 1000)
  let id = support.pressed_id(effects: pressed)
  let assert Ok(#(state, _)) =
    support.cancelled(
      state:,
      cast_id: id,
      reason: SpellCancelled,
      bit: 1,
      at: 1500,
    )
  let #(_, after_cancel) = press_in(state, support.discharge, 2000)
  assert refusal_line(effects: after_cancel) == "7fc 58832 15"
    as "0x14053e1b0: a channel's 0x7fe starts its cooldown, so a cancel at 1500 starts 20000 ms that have 19500 ms left at 2000"
}

pub fn a_multiphase_spells_cooldown_starts_at_its_last_phase_with_the_flag_0x200_else_at_phase_0_test() -> Nil {
  use <- owned_test.run(10_000)
  let pulse_blast =
    Spell(
      ..support.ability(base: 26_468),
      cooldown_ms: 20_000,
      ignores_casting: True,
    )
  let press_in = fn(spell, state, at) {
    let plans = support.with_spells(plans: support.plans(), spells: [spell])
    support.pressed_in(
      plans:,
      state:,
      caster: support.caster(),
      bag_index: support.pulse_blast,
      target: 0,
      at:,
    )
  }
  let #(state, pressed) = press_in(pulse_blast, cast_state.new(), 1000)
  let assert [#(last_phase, 1250)] = support.started_timers(effects: pressed)
  let #(_, during) = press_in(pulse_blast, state, 2100)
  assert is_held(effects: during)
    as "0x14053e5a0: with the flag 0x200 on SpellPhase 5391 the cooldown waits for the last phase, so at 2100 only the global cooldown (until 2250) holds the press"
  let #(state, step) = support.fired(state:, timer: last_phase, at: 2250)
  let #(state, _) = support.run_timers(state:, effects: step, from_ms: 2250)
  let #(_, after) = press_in(pulse_blast, state, 3500)
  assert refusal_line(effects: after) == "7fc 42276 15"
    as "the last phase's go at 2250 starts 20000 ms"
  let at_phase_0 = Spell(..pulse_blast, cooldown_start: AtFirstGo)
  let #(state, _) = press_in(at_phase_0, cast_state.new(), 1000)
  let #(_, during) = press_in(at_phase_0, state, 2100)
  assert refusal_line(effects: during) == "7fc 42276 15"
    as "0x14053e5a0: a Multiphase spell with no phase of the flag 0x200 starts its cooldown at phase 0, at 1000"
}

// ------------------------------------------------------------------- RapidTap

pub fn shred_opens_a_threshold_on_its_first_tap_and_its_second_casts_the_stage_and_closes_it_test() -> Nil {
  use <- owned_test.run(10_000)
  let #(state, first) =
    press(state: cast_state.new(), bag_index: support.shred, at: 1000)
  assert trace(steps: [#(1000, first)])
    == [
      #(1000, "7fd k1"),
      #(1000, "816 38765 38765 0 k1"),
      #(1000, "7f4 k1 p0"),
      #(1000, "7ff k2 38767 root 38765 parent 38765"),
      #(1000, "7fe k1"),
    ]
    as "opcode.0x816: the first tap casts 38765 (Spell4.38765 thresholdTime 4000) and opens the threshold with the spell twice, 0 and the cast id k1; Spell4Effects 83776 proxies 38767 in phase 0"
  assert started_by_viewer(effects: first)
    == [#(38_765, 38_765, 0), #(38_767, 38_765, 38_765)]
    as "opcode.0x7ff.root_parent: the base cast has parent 0"
  assert support.delays_of(effects: first) == [4000, 133, 433, 766]
    as "the threshold's time 4000 (Spell4.38765), then the child 38767's phases at 133, 433 and 766 ms (SpellPhase 3712 to 3714)"
  let #(state, second) = press(state:, bag_index: support.shred, at: 2000)
  assert trace(steps: [#(1000, first), #(2000, second)])
    |> list.drop(5)
    == [
      #(2000, "7fd k3"),
      #(2000, "7f4 k3 p0"),
      #(2000, "7ff k4 39467 root 38765 parent 38766"),
      #(2000, "7fe k3"),
      #(2000, "814 38765 1"),
    ]
    as "Spell4Thresholds 238: the second tap casts 38766; it is the last stage, so 0x814 closes the threshold with the cooldown bit; Spell4Effects 83782 proxies 39467"
  assert started_by_viewer(effects: second)
    == [#(38_766, 38_765, 38_765), #(39_467, 38_765, 38_766)]
    as "cast.stage_root_parent: the stage has root 38765 and parent 38765"
  let #(_, third) = press(state:, bag_index: support.shred, at: 3000)
  assert list.map(trace(steps: [#(3000, third)]), fn(entry) { entry.1 })
    |> list.take(2)
    == ["7fd k1", "816 38765 38765 0 k1"]
    as "the closed threshold gives the next tap the base spell and a new threshold"
}

pub fn false_retreat_second_press_casts_return_test() -> Nil {
  use <- owned_test.run(10_000)
  let assert Ok(spell) =
    spell_tables.ability_planned_alone(
      tables: fixture_tables.shared(),
      spell4_id: 39_246,
    )
    as "False Retreat plans as an ability: its Return Proxy opens no threshold"
  let plans = support.plans_with(spell:)
  let caster =
    cast_state.Caster(..support.caster(), abilities: [spell.spell4_base_id])
  let #(state, first) =
    support.pressed_in(
      plans:,
      state: cast_state.new(),
      caster:,
      bag_index: 0,
      target: 0,
      at: 1000,
    )
  assert lines(trace: trace(steps: [#(1000, first)]))
    |> list.take(2)
    == ["7fd k1", "816 39246 39246 0 k1"]
    as "Spell4Thresholds 299 (parent 39246, stage 39252): the first press casts 39246 and opens its threshold (opcode.0x816)"
  let #(_, second) =
    support.pressed_in(
      plans:,
      state:,
      caster:,
      bag_index: 0,
      target: 0,
      at: 3000,
    )
  assert started_by_viewer(effects: second) == [#(39_252, 39_246, 39_246)]
    as "the second press casts the stage 39252 (Spell4Thresholds 299, text 317268; cast.stage_root_parent: root 39246, parent 39246); its Proxy row 85598 aims at the area (targetFlags 4), so the Return Proxy 39254 starts for each unit the area strikes, and the area keeps only the units of TargetGroup 4324 (Spell4Base 23592), which holds only the marker, a summon no player's area looks among: none starts here, where the cast rule sees no picture (`strike.select`'s tests hold the area)"
  assert list.last(lines(trace: trace(steps: [#(3000, second)])))
    == Ok("814 39246 1")
    as "Spell4Thresholds 299 is the only stage, so the second press closes the threshold with the cooldown bit (opcode.0x814)"
}

pub fn a_tap_within_500_ms_of_the_global_cooldowns_end_is_held_and_one_before_is_refused_14_test() -> Nil {
  use <- owned_test.run(10_000)
  let #(state, _) =
    press(state: cast_state.new(), bag_index: support.shred, at: 1000)
  let #(_, early) = press(state:, bag_index: support.shred, at: 1400)
  assert refusal_line(effects: early) == "7fc 38766 14"
    as "Spell4.38766 is kind 0 with SpellCoolDown 115 (1000 ms): at 1400 600 ms are left, more than the queue window of 500 (0x1403b14c0)"
  let #(_, held) = press(state:, bag_index: support.shred, at: 1600)
  assert is_held(effects: held) && support.delays_of(effects: held) == [400]
    as "at 1600 400 ms are left: the press is held until 2000"
  let #(_, none_left) = press(state:, bag_index: support.shred, at: 2000)
  assert is_accepted(effects: none_left)
}

pub fn relentless_strikes_moves_to_its_second_stage_with_0x817_and_closes_after_its_third_tap_test() -> Nil {
  use <- owned_test.run(10_000)
  let #(state, first) =
    press(
      state: cast_state.new(),
      bag_index: support.relentless_strikes,
      at: 1000,
    )
  assert list.take(lines(trace: trace(steps: [#(1000, first)])), 2)
    == ["7fd k1", "816 32078 32078 0 k1"]
  let #(state, second) =
    press(state:, bag_index: support.relentless_strikes, at: 1750)
  assert lines(trace: trace(steps: [#(1750, second)]))
    == ["7fd k1", "817 32078 1", "7f4 k1 p0", "7fe k1"]
    as "Spell4Thresholds 9 and 10: after the tap that casts 32079 the next press casts the row at index 1, which 0x817 sets"
  assert started_by_viewer(effects: second) == [#(32_079, 32_078, 32_078)]
  let #(_, third) =
    press(state:, bag_index: support.relentless_strikes, at: 2500)
  assert lines(trace: trace(steps: [#(2500, third)]))
    == ["7fd k1", "7f4 k1 p0", "7fe k1", "814 32078 1"]
    as "the third tap casts 32080, the last stage, and closes the threshold"
  assert started_by_viewer(effects: third) == [#(32_080, 32_078, 32_078)]
}

pub fn rampage_taps_four_times_with_its_gcds_of_500_333_and_333_ms_and_its_cooldown_starts_at_the_close_test() -> Nil {
  use <- owned_test.run(10_000)
  let #(state, first) =
    press(state: cast_state.new(), bag_index: support.rampage, at: 1000)
  assert lines(trace: trace(steps: [#(1000, first)]))
    == ["7fd k1", "816 58524 58524 0 k1", "7f4 k1 p0", "7fe k1"]
    as "Spell4.58524: thresholdTime 4000, a cooldown of 8000 that no go starts (0x14053e5a0)"
  let #(state, held) = press(state:, bag_index: support.rampage, at: 1000)
  let assert [#(timer, 500)] = support.started_timers(effects: held)
    as "Spell4.58524: kind 0 with SpellCoolDown 103 (500 ms), so the next tap waits for it"
  let #(state, second) = support.fired(state:, timer:, at: 1500)
  assert lines(trace: trace(steps: [#(1500, second)]))
    == ["7fd k1", "817 58524 1", "7f4 k1 p0", "7fe k1"]
  assert started_by_viewer(effects: second) == [#(66_987, 58_524, 58_524)]
    as "Spell4Thresholds 1073: the second tap casts 66987"
  assert support.delays_of(effects: second) == [100]
    as "Spell4Effects 177498: 66987's Proxy to 71392 starts 100 ms after its go, from a timer"
  let #(state, held) = press(state:, bag_index: support.rampage, at: 1500)
  let assert [#(timer, 333)] = support.started_timers(effects: held)
    as "Spell4.66987: SpellCoolDown 107 (333 ms)"
  let #(state, third) = support.fired(state:, timer:, at: 1833)
  assert lines(trace: trace(steps: [#(1833, third)]))
    == ["7fd k1", "817 58524 2", "7f4 k1 p0", "7fe k1"]
  let #(state, held) = press(state:, bag_index: support.rampage, at: 1833)
  let assert [#(timer, 333)] = support.started_timers(effects: held)
    as "Spell4.71125: SpellCoolDown 107 (333 ms)"
  let #(state, fourth) = support.fired(state:, timer:, at: 2166)
  assert list.last(lines(trace: trace(steps: [#(2166, fourth)])))
    == Ok("814 58524 1")
    as "Spell4Thresholds 1075: the fourth tap casts 71126, the last stage, and 0x814 closes the threshold"
  let #(_, soon) = press(state:, bag_index: support.rampage, at: 3166)
  assert refusal_line(effects: soon) == "7fc 58524 15"
    as "Spell4.58524: the 8000 ms cooldown starts at the close (2166), so 1 s later it is refused 15"
  let #(_, later) = press(state:, bag_index: support.rampage, at: 10_100)
  assert is_held(effects: later)
    as "8000 ms from 2166 end at 10166: 66 ms left at 10100 is within the queue window"
}

pub fn the_taps_window_ending_closes_the_threshold_writes_nothing_and_starts_the_cooldown_test() -> Nil {
  use <- owned_test.run(10_000)
  let #(state, first) =
    press(state: cast_state.new(), bag_index: support.rampage, at: 1000)
  let assert [#(window, 4000), ..] = support.started_timers(effects: first)
    as "opcode.0x816: the client's threshold lasts the spell's thresholdTime, 4000 ms for Rampage"
  let #(state, ended) = support.fired(state:, timer: window, at: 5000)
  assert ended == []
    as "the client closes the threshold by itself and starts its cooldowns (opcode.0x816), so the server writes nothing"
  let #(_, refused) = press(state:, bag_index: support.rampage, at: 5500)
  assert refusal_line(effects: refused) == "7fc 58524 15"
    as "Spell4.58524: the 8000 ms cooldown starts when the threshold closes, at 5000"
  let #(_, next) = press(state:, bag_index: support.rampage, at: 13_100)
  assert list.take(lines(trace: trace(steps: [#(13_100, next)])), 2)
    == ["7fd k1", "816 58524 58524 0 k1"]
    as "after the cooldown the next tap casts the base spell and opens a threshold"
  let #(state, first) =
    press(state: cast_state.new(), bag_index: support.shred, at: 1000)
  let assert [#(window, 4000), ..] = support.started_timers(effects: first)
  let #(state, _) = support.fired(state:, timer: window, at: 5000)
  let #(_, again) = press(state:, bag_index: support.shred, at: 6000)
  assert list.take(lines(trace: trace(steps: [#(6000, again)])), 2)
    == ["7fd k1", "816 38765 38765 0 k1"]
    as "a tap after the window casts the base spell again, not the stage"
}

// -------------------------------------------------------------- ChargeRelease

pub fn charged_shots_first_press_opens_a_threshold_and_holds_its_cast_with_no_go_test() -> Nil {
  use <- owned_test.run(20_000)
  let #(state, pressed) =
    press(state: cast_state.new(), bag_index: support.charged_shot, at: 1000)
  assert lines(trace: trace(steps: [#(1000, pressed)]))
    == ["7fd k1", "816 34718 34718 0 k1"]
    as "opcode.0x816 and cast.charge_release_base: the base cast 34718 needs no go before its 0x7fe, and the value is its own id"
  assert started_by_viewer(effects: pressed) == [#(34_718, 34_718, 0)]
  assert support.delays_of(effects: pressed) == [1000]
    as "Spell4Thresholds 123: the charge reaches level 1 after thresholdDuration 1000"
  let #(_, steps) = run(state:, pressed:, at: 1000)
  assert trace(steps:)
    == [
      #(1000, "7fd k1"),
      #(1000, "816 34718 34718 0 k1"),
      #(2000, "817 34718 1"),
      #(3400, "817 34718 2"),
    ]
    as "Spell4Thresholds 123 and 124: level 1 after 1000 ms, level 2 after 1400 ms more, and none past index 2; nothing is sent at the 8.2 s mark, which the client only marks (cast.charge_release_base), and 34718 gets no 0x7f4"
}

pub fn charged_shots_release_casts_the_row_at_the_level_reached_and_ends_the_charge_test() -> Nil {
  use <- owned_test.run(20_000)
  let #(state, pressed) =
    press(state: cast_state.new(), bag_index: support.charged_shot, at: 1000)
  let #(_, early) = press(state:, bag_index: support.charged_shot, at: 1500)
  assert lines(trace: trace(steps: [#(1000, pressed), #(1500, early)]))
    == [
      "7fd k1",
      "816 34718 34718 0 k1",
      "7fd k2",
      "7f4 k2 p0",
      "7fe k2",
      "814 34718 0",
      "7fe k1",
    ]
    as "Spell4Thresholds 125: a release before 1000 ms casts 34720; the stage's 0x7f4 comes before the 0x814 that closes the threshold (cast.stage_root_parent), and the base cast ends last with 0x7fe"
  assert started_by_viewer(effects: early) == [#(34_720, 34_718, 34_718)]
    as "cast.stage_root_parent: root 34718 and parent 34718"
  assert support.tells(effects: early)
    |> list.filter(fn(news) {
      case news {
        CastFinished(..) -> True
        _ -> False
      }
    })
    |> list.length
    == 2
    as "the map is told the stage's finish and the base cast's finish"
  assert support.cancelled_timers(effects: early) == timers_of(effects: pressed)
    as "the charge timer is cancelled with the threshold"
}

pub fn charged_shot_casts_34722_after_level_1_and_36691_after_level_2_and_after_8200_ms_test() -> Nil {
  use <- owned_test.run(20_000)
  let #(state, pressed) =
    press(state: cast_state.new(), bag_index: support.charged_shot, at: 1000)
  let assert [#(level_1, 1000)] = support.started_timers(effects: pressed)
  let #(state_1, level_1_effects) =
    support.fired(state:, timer: level_1, at: 2000)
  let #(_, release_1) =
    press(state: state_1, bag_index: support.charged_shot, at: 2500)
  assert started_by_viewer(effects: release_1) == [#(34_722, 34_718, 34_718)]
    as "Spell4Thresholds 123: a release after 1000 ms and before 2400 ms casts 34722"
  let assert [#(level_2, 1400)] =
    support.started_timers(effects: level_1_effects)
  let #(state_2, level_2_effects) =
    support.fired(state: state_1, timer: level_2, at: 3400)
  assert support.started_timers(effects: level_2_effects) == []
    as "no level is reached past index 2"
  let #(_, release_2) =
    press(state: state_2, bag_index: support.charged_shot, at: 4000)
  assert started_by_viewer(effects: release_2) == [#(36_691, 34_718, 34_718)]
    as "Spell4Thresholds 124: a release after 2400 ms casts 36691"
  let #(_, late) =
    press(state: state_2, bag_index: support.charged_shot, at: 9500)
  assert started_by_viewer(effects: late) == [#(36_691, 34_718, 34_718)]
    as "cast.charge_release_base: a release after the 8.2 s mark still casts the row at the current index"
}

pub fn charged_shots_cooldown_runs_10_s_from_the_stages_go_test() -> Nil {
  use <- owned_test.run(20_000)
  let #(state, pressed) =
    press(state: cast_state.new(), bag_index: support.charged_shot, at: 1000)
  let assert [#(level_1, 1000)] = support.started_timers(effects: pressed)
  let #(state, level_1_effects) =
    support.fired(state:, timer: level_1, at: 2000)
  let assert [#(level_2, 1400)] =
    support.started_timers(effects: level_1_effects)
  let #(state, _) = support.fired(state:, timer: level_2, at: 3400)
  let #(state, release) =
    press(state:, bag_index: support.charged_shot, at: 4000)
  assert started_by_viewer(effects: release) == [#(36_691, 34_718, 34_718)]
    as "Spell4Thresholds 124: a release after 2400 ms casts 36691, which holds no type 73 row (Spell4Effects 77123 is its only row), so nothing changes the cooldown its go starts"
  let #(_, soon) = press(state:, bag_index: support.charged_shot, at: 12_000)
  assert refusal_line(effects: soon) == "7fc 34718 16"
    as "Spell4.34718: spellCoolDown 10000, started by the release's go at 4000 (0x14053e5a0, opcode.0x814) and over at 14000; from the base press at 1000 it would be over at 11000. Its group 133 runs as long (tag 1), so the result is the group's, 16 (0x1403b14c0, queue argument 1)"
  let #(_, near_the_end) =
    press(state:, bag_index: support.charged_shot, at: 13_700)
  assert is_held(effects: near_the_end)
    as "300 ms left is within the queue window"
  let #(_, over) = press(state:, bag_index: support.charged_shot, at: 14_100)
  assert is_accepted(effects: over)
}

pub fn a_cancel_of_the_charge_closes_the_threshold_and_ends_only_the_base_cast_test() -> Nil {
  use <- owned_test.run(20_000)
  list.each([#(Other(0), 0), #(SpellCancelled, 1), #(Other(11), 1)], fn(cancel) {
    let #(state, pressed) =
      press(state: cast_state.new(), bag_index: support.charged_shot, at: 1000)
    let id = support.pressed_id(effects: pressed)
    let assert Ok(#(state, effects)) =
      support.cancelled(
        state:,
        cast_id: id,
        reason: cancel.0,
        bit: cancel.1,
        at: 1500,
      )
      as "opcode.0x801: (0, 0) with the 0x816 value, or (6 or 11, 1) for the base cast"
    assert lines(trace: trace(steps: [#(1000, pressed), #(1500, effects)]))
      == ["7fd k1", "816 34718 34718 0 k1", "814 34718 0", "7fe k1"]
      as "cast.charge_release_base: the server ends 34718 only with 0x7fe, after the 0x814 that closes the threshold"
    assert support.cancelled_timers(effects:) == timers_of(effects: pressed)
      as "the charge timer is cancelled"
    assert support.tells(effects:) == [CastFinished(cast_id: id)]
    let #(_, quick_draw) =
      press(state:, bag_index: support.quick_draw, at: 2500)
    assert is_accepted(effects: quick_draw)
      as "the base cast no longer counts as casting"
    let #(_, again) = press(state:, bag_index: support.charged_shot, at: 2500)
    assert list.take(lines(trace: trace(steps: [#(2500, again)])), 2)
      == ["7fd k1", "816 34718 34718 0 k1"]
      as "the threshold is closed, so the next press casts the base spell"
  })
}

pub fn a_0x801_naming_no_open_threshold_is_a_debug_line_and_no_change_test() -> Nil {
  use <- owned_test.run(20_000)
  let #(state, _) =
    press(state: cast_state.new(), bag_index: support.charged_shot, at: 1000)
  let assert Ok(#(_, effects)) =
    support.cancelled(
      state:,
      cast_id: 12_345,
      reason: Other(0),
      bit: 0,
      at: 1500,
    )
  assert support.writes(effects:) == []
    && support.cancelled_timers(effects:) == []
  assert case effects {
    [cast_state.Log(level: LogDebug, ..)] -> True
    _ -> False
  }
    as "opcode.0x801: an id that is no open charge's gives a debug line"
  let #(_, still_charging) =
    press(state:, bag_index: support.charged_shot, at: 1500)
  assert started_by_viewer(effects: still_charging)
    == [#(34_720, 34_718, 34_718)]
    as "the threshold is still open"
}

// ------------------------------------------------------------------- refusals

pub fn the_four_costed_abilities_are_refused_with_their_slots_by_a_caster_that_holds_none_and_nothing_is_logged_test() -> Nil {
  use <- owned_test.run(10_000)
  // A Warrior at its start: 0 Kinetic Energy in slot 1, and nothing in slot 3. Gamma
  // Rays' cost is a class vital (type 18) the Warrior's slots do not name, so it is
  // pressed by a Medic with its Actuators empty: slots 1 to 5 of the Medic name 18,
  // none holds 2, and the last, slot 5, gives the result (0x1405e7980).
  let warrior =
    support.caster_holding(
      resources: class_resource_support.new(
        resource: class_resource_support.resource_of(1),
      ),
    )
  let medic = support.caster_holding(resources: support.holding(4, 0.0))
  let costed = [
    #(support.impale, "7fc 38779 ", CasterVitalCostResource3, warrior),
    #(7, "7fc 41276 ", CasterVitalCostResource1, warrior),
    #(2, "7fc 32809 ", CasterVitalCostResource1, warrior),
    #(6, "7fc 29874 ", CasterVitalCostResource5, medic),
  ]
  list.each(costed, fn(ability) {
    let #(_, first) =
      support.pressed_by(
        state: cast_state.new(),
        caster: ability.3,
        bag_index: ability.0,
        target: 0,
        at: 1000,
      )
    assert refusal_line_with_logs(effects: first)
      == ability.1 <> result_value(ability.2)
      as "Spell4CastResult.vital_cost: Impale (type 8: 53), Electrocute (type 6: 51), Mind Burst (type 6: 51) and Gamma Rays (type 18: 55) are refused with the client's own result (0x1403b3320, 0x1405e7980)"
    assert count_logs(effects: first) == 0
      as "a cost the caster cannot pay is the client's own refusal, not a cost the server does not hold"
  })
}

fn count_logs(effects effects: List(cast_state.Effect)) -> Int {
  list.filter(effects, fn(effect) {
    case effect {
      cast_state.Log(..) -> True
      _ -> False
    }
  })
  |> list.length
}

fn refusal_line_with_logs(effects effects: List(cast_state.Effect)) -> String {
  let assert [entry] = trace(steps: [#(0, effects)])
    as "a refused press writes one 0x7fc"
  entry.1
}

// ------------------------------------------------------------ leaving the world

pub fn leaving_the_world_with_a_threshold_open_cancels_every_timer_and_writes_nothing_test() -> Nil {
  use <- owned_test.run(10_000)
  let #(state, shred) =
    press(state: cast_state.new(), bag_index: support.shred, at: 1000)
  let #(state, left) = cast_tick.left(cast: state)
  assert list.sort(support.cancelled_timers(effects: left), fn(first, second) {
      int.compare(support.timer_number(first), support.timer_number(second))
    })
    == list.sort(timers_of(effects: shred), fn(first, second) {
      int.compare(support.timer_number(first), support.timer_number(second))
    })
    as "the threshold's time and the child's phases are all cancelled"
  assert support.writes(effects: left) == []
    && support.tells(effects: left) == []
  let #(_, again) = press(state:, bag_index: support.shred, at: 2000)
  assert list.take(lines(trace: trace(steps: [#(2000, again)])), 2)
    == ["7fd k1", "816 38765 38765 0 k1"]
    as "the threshold is gone with the world"
  let #(state, charged) =
    press(state: cast_state.new(), bag_index: support.charged_shot, at: 1000)
  let #(_, left) = cast_tick.left(cast: state)
  assert support.cancelled_timers(effects: left) == timers_of(effects: charged)
    && support.writes(effects: left) == []
    as "a charge's timer is cancelled and nothing is written"
}

// ------------------------------------------------- a press queued behind a cast

pub fn a_press_with_500_ms_or_less_of_the_current_cast_left_is_held_and_starts_at_the_go_that_clears_it_test() -> Nil {
  use <- owned_test.run(10_000)
  let #(state, pressed) = press(state: cast_state.new(), bag_index: 0, at: 1000)
  let assert [#(go_timer, 1250)] = support.started_timers(effects: pressed)
    as "Spell4.32893: Telekinetic Strike's bar is 1250 ms and its go is the one timer"
  let #(_, early) = press(state:, bag_index: support.pulse_blast, at: 1700)
  assert refusal_line(effects: early) == "7fc 42276 13"
    as "550 ms of the cast are left, more than the queue window of 500 (player.abilityQueueMax): refused 13, the server's choice"
  let #(state, queued) = press(state:, bag_index: support.pulse_blast, at: 1800)
  assert support.writes(effects: queued) == []
    && support.started_timers(effects: queued) == []
    as "450 ms are left: the press is held with no timer, since it starts at the go that clears the current cast, not at a time"
  let #(_, second) = press(state:, bag_index: support.quick_draw, at: 1850)
  assert refusal_line(effects: second) == "7fc 43468 13"
    as "a second press while one is held is refused 13"
  let #(state, go) = support.fired(state:, timer: go_timer, at: 2250)
  assert list.take(support.written_ids(effects: go), 2) == [0x07F4, 0x07FE]
    as "cast.current_cast: the go of a Normal cast clears the current cast; Telekinetic Strike's go and its finish come first, and its Proxy 62204 is aimed at the area (targetFlags 4), so it starts a child for each struck unit and none for a go that struck nobody (Spell4Effects.effectType.26)"
  assert list.drop(support.written_ids(effects: go), 2) |> list.take(2)
    == [0x07FD, 0x07F4]
    as "then the held press is taken at the same go: Pulse Blast's 0x7fd and its first go"
  assert support.started_timers(effects: go) |> list.map(fn(timer) { timer.1 })
    == [1250]
    as "the only timer is Pulse Blast's own phase 1 (SpellPhase 5391): none starts the held press"
  let #(_, after) = press(state:, bag_index: support.pulse_blast, at: 2300)
  assert refusal_line(effects: after) == "7fc 42276 13"
    as "the held press is Pulse Blast, now the current cast"
}

pub fn a_held_press_behind_a_multiphase_cast_starts_when_the_last_cast_that_is_current_finishes_test() -> Nil {
  use <- owned_test.run(10_000)
  let #(state, pressed) =
    press(state: cast_state.new(), bag_index: support.pulse_blast, at: 1000)
  let assert [#(phase_1, 1250)] = support.started_timers(effects: pressed)
  let #(state, queued) = press(state:, bag_index: 3, at: 1800)
  assert support.writes(effects: queued) == []
    && support.started_timers(effects: queued) == []
    as "Pulse Blast's bar is 1250 ms: 450 ms are left at 1800, so Kick is held"
  let #(state, at_phase_1) = support.fired(state:, timer: phase_1, at: 2250)
  assert !list.contains(support.written_ids(effects: at_phase_1), 0x07FD)
    as "cast.current_cast: Pulse Blast's finish leaves its child 37302, which shows a bar, as the current cast, so the held press waits"
  let assert [#(second, 1), #(third, 2), #(fourth, 3)] =
    support.started_timers(effects: at_phase_1)
  let #(state, _) = support.fired(state:, timer: second, at: 2251)
  let #(state, _) = support.fired(state:, timer: third, at: 2252)
  let #(_, last) = support.fired(state:, timer: fourth, at: 2253)
  assert support.written_ids(effects: last)
    == [0x07F4, 0x07FE, 0x07FD, 0x07F4, 0x07FE]
    as "the finish of 37302 clears the current cast, and Kick (Spell4.58591: instant) is taken right after"
}

pub fn a_held_press_behind_a_cast_the_client_cancels_starts_after_its_finish_test() -> Nil {
  use <- owned_test.run(10_000)
  let #(state, pressed) = press(state: cast_state.new(), bag_index: 0, at: 1000)
  let id = support.pressed_id(effects: pressed)
  let #(state, _) = press(state:, bag_index: 3, at: 1800)
  let assert Ok(#(_, cancelled)) =
    support.cancelled(
      state:,
      cast_id: id,
      reason: SpellCancelled,
      bit: 1,
      at: 1900,
    )
  assert support.written_ids(effects: cancelled) |> list.take(2)
    == [0x07FE, 0x07FD]
    as "opcode.0x801: the cancel clears the current cast; the 0x7fe comes first and the held press is taken after it"
}

// ------------------------------------------------ the fix round of the review

pub fn a_held_press_does_not_refuse_the_charged_shot_release_test() -> Nil {
  use <- owned_test.run(10_000)
  let #(state, _) =
    press(state: cast_state.new(), bag_index: support.charged_shot, at: 1000)
  let #(state, held) = press(state:, bag_index: support.shred, at: 1600)
  assert is_held(effects: held) && support.delays_of(effects: held) == [400]
    as "Charged Shot's gcd (SpellCoolDown 82, 1000 ms) has 400 ms left: Shred is held"
  let assert [#(waiting, 400)] = support.started_timers(effects: held)
  let #(state, release) =
    press(state:, bag_index: support.charged_shot, at: 1700)
  assert list.first(lines(trace: trace(steps: [#(1700, release)])))
    == Ok("7fd k1")
    as "0x1403bfd60: the release is resolved through the open threshold whatever the caster holds, so it is accepted"
  assert started_by_viewer(effects: release) == [#(34_720, 34_718, 34_718)]
  assert list.contains(support.cancelled_timers(effects: release), waiting)
    as "Spell4Effects 80977 of the stage 34720 changes the running cooldowns, so the held press waits again for its end (cast.hold_repeat)"
  let assert [#(held_timer, 300)] = support.started_timers(effects: release)
  let #(_, shred) = support.fired(state:, timer: held_timer, at: 2000)
  assert is_accepted(effects: shred)
    as "the held press is left alone and starts when its cooldown ends"
}

pub fn a_0x801_for_no_open_threshold_still_clears_the_current_cast_test() -> Nil {
  use <- owned_test.run(10_000)
  let #(state, _) = press(state: cast_state.new(), bag_index: 0, at: 1000)
  let assert Ok(#(state, effects)) =
    support.cancelled(
      state:,
      cast_id: 12_345,
      reason: Other(0),
      bit: 0,
      at: 1100,
    )
  assert support.writes(effects:) == []
  let #(_, kick) = press(state:, bag_index: 3, at: 1200)
  assert is_accepted(effects: kick)
    as "0x14039cc30: the client clears the player's current cast before every 0x801 it sends, so Telekinetic Strike (1250 ms) no longer counts as casting"
}

pub fn a_multiphase_cast_cancelled_after_its_0x200_phase_starts_its_cooldown_at_the_finish_test() -> Nil {
  use <- owned_test.run(10_000)
  let quick_draw =
    Spell(
      ..support.ability(base: 27_638),
      cooldown_ms: 20_000,
      ignores_casting: True,
    )
  let plans = support.with_spells(plans: support.plans(), spells: [quick_draw])
  let press_in = fn(state, at) {
    support.pressed_in(
      plans:,
      state:,
      caster: support.caster(),
      bag_index: support.quick_draw,
      target: 0,
      at:,
    )
  }
  let cancel_after = fn(fired_phases, cancel_at) {
    let #(state, pressed) = press_in(cast_state.new(), 1000)
    let id = support.pressed_id(effects: pressed)
    let state =
      list.fold(
        list.take(support.started_timers(effects: pressed), fired_phases),
        state,
        fn(state, started) {
          support.fired(state:, timer: started.0, at: 1000 + started.1).0
        },
      )
    let assert Ok(#(state, _)) =
      support.cancelled(
        state:,
        cast_id: id,
        reason: SpellCancelled,
        bit: 1,
        at: cancel_at,
      )
    state
  }
  let #(_, after) = press_in(cancel_after(1, 1400), 2500)
  assert refusal_line(effects: after) == "7fc 43468 15"
    as "0x14053e1b0: SpellPhase 5883 (phase 1, flag 0x200) was reached at 1366, so the 0x7fe of a cancel at 1400 starts the cooldown"
  let #(_, before) = press_in(cancel_after(0, 1100), 2500)
  assert is_accepted(effects: before)
    as "a cancel before the phase with the flag starts none"
}

// ------------------------------------------- a refused release of a charge

/// Spell Surge Sustain (Spell4 43398, a ChargeRelease spell of the client's tables that
/// costs 55 Focus) pressed by an Esper of class 7 who holds this much Focus, with the
/// abilities of `cast_support.abilities` after it in the bag (each at its index there plus
/// 1). Its plan is the client's rows as they are, with no row cost lifted to the press.
fn surge_scene_holding(focus focus: Float) -> channel_support.Scene {
  surge_scene_of(spell: spell_tables.client_spell(spell4_id: 43_398), focus:)
}

/// Surge Sustain as the server's plans hold it (a pressed ability, its first stage's row
/// cost lifted to the press), pressed by a caster of class 7 holding 100 Focus.
fn lifted_surge_scene() -> channel_support.Scene {
  let assert Ok(spell) =
    spell_tables.ability_planned_alone(
      tables: fixture_tables.shared(),
      spell4_id: 43_398,
    )
    as "Surge Sustain plans as an ability"
  surge_scene_of(spell:, focus: 100.0)
}

fn surge_scene_of(
  spell spell: Spell,
  focus focus: Float,
) -> channel_support.Scene {
  channel_support.focus_scene(spell:, class_id: 7, focus:)
  |> channel_support.with_the_other_abilities
}

/// A charge opened at 1000 by this caster's press at the target, and its first level
/// reached when the first timer fires at `level_at`: the state, the caster after paying
/// the press and the steps so far.
fn charged(
  plans plans: Plans,
  caster caster: cast_state.Caster,
  bag_index bag_index: Int,
  target target: Int,
  level_at level_at: Option(Int),
) -> #(cast_state.State, cast_state.Caster, List(Step)) {
  let #(state, pressed) =
    support.pressed_in(
      plans:,
      state: cast_state.new(),
      caster:,
      bag_index:,
      target:,
      at: 1000,
    )
  let paid = cast_cost.after_payments(caster:, effects: pressed)
  case level_at, support.started_timers(effects: pressed) {
    Some(at), [#(level, _), ..] -> {
      let #(state, levelled) = support.fired(state:, timer: level, at:)
      #(state, paid, [#(1000, pressed), #(at, levelled)])
    }
    Some(_), [] | None, _ -> #(state, paid, [#(1000, pressed)])
  }
}

/// What a refused release leaves, in the order the client reads it: the refusal, then the
/// 0x814 that closes the threshold and the 0x7fe that ends the base cast `base`, last of
/// the steps; no cast live, no threshold open and no current cast.
fn assert_charge_closed(
  steps steps: List(Step),
  state state: cast_state.State,
  refusal refusal: String,
  base base: Int,
  why why: String,
) -> Nil {
  let closing =
    why
    <> ": opcode.0x814 and opcode.0x7fe: the client closes the threshold and ends the base cast only when the server says so, and sends nothing on a refused release (0x1405a5010 only reports it), so the refusal ends the charge at once; that choice is this project's own (the client is silent)"
  assert lines(trace: trace(steps:))
    |> list.reverse
    |> list.take(3)
    |> list.reverse
    == [refusal, "814 " <> int.to_string(base) <> " 0", "7fe k1"]
    as closing
  assert dict.size(state.casts) == 0 && dict.is_empty(state.thresholds) as why
  assert state.current == None as why
}

/// Surge Sustain charged by `scene`'s press at 1000 with its first level reached at
/// `level_at`, then released at `release_ms`: the scene, the state and the caster after
/// the release, the steps (the press first, the release last) and the release's effects.
fn surge_release(
  scene scene: channel_support.Scene,
  level_at level_at: Option(Int),
  release_ms release_ms: Int,
) -> #(
  channel_support.Scene,
  cast_state.State,
  cast_state.Caster,
  List(Step),
  List(cast_state.Effect),
) {
  let #(state, caster, steps) =
    charged(
      plans: scene.plans,
      caster: scene.caster,
      bag_index: 0,
      target: 0,
      level_at:,
    )
  let #(state, release) =
    support.pressed_in(
      plans: scene.plans,
      state:,
      caster:,
      bag_index: 0,
      target: 0,
      at: release_ms,
    )
  #(scene, state, caster, list.append(steps, [#(release_ms, release)]), release)
}

/// Surge Sustain charged by a caster holding 80 Focus (80 - 55 = 25 is short of the 34 on
/// Spell4Thresholds 418) with its first level reached at 1900, then released at 2500 and
/// refused 167.
fn surge_release_refused() -> #(
  channel_support.Scene,
  cast_state.State,
  cast_state.Caster,
  List(Step),
  List(cast_state.Effect),
) {
  surge_release(
    scene: surge_scene_holding(focus: 80.0),
    level_at: Some(1900),
    release_ms: 2500,
  )
}

pub fn surge_sustain_charged_900_ms_releases_and_pays_34_focus_test() -> Nil {
  use <- owned_test.run(20_000)
  let #(_, _, paid, steps, release) =
    surge_release(
      scene: lifted_surge_scene(),
      level_at: Some(1900),
      release_ms: 2500,
    )
  let assert [#(_, pressed), ..] = steps as "the press is the first step"
  assert list.sort(support.payments(effects: pressed), fn(a, b) {
      int.compare(a.slot, b.slot)
    })
    == [
      class_resource.Payment(slot: class_resource.focus_slot, amount: 55),
      class_resource.Payment(slot: 4, amount: 25),
    ]
    as "Spell4 43398 costs 55 Focus and Spell4Thresholds 417 costs 25 of vital 19 (slot 4 of class 7), both paid by the press"
  assert support.refusal_results(effects: release) == []
    as "Spell4Thresholds 418 costs 34 Focus and the caster holds 45: CheckThresholdRowCosts 0x1403c0620 passes"
  let released = lines(trace: trace(steps:))
  assert list.contains(released, "7fd k2")
    && list.contains(released, "7f4 k2 p0")
    as "stage 43401 is cast: confirmed and gone"
  assert list.drop(released, list.length(released) - 2)
    == ["814 43398 0", "7fe k1"]
    as "then the threshold closes and the base cast ends, as for any released charge"
  assert support.payments(effects: release)
    == [class_resource.Payment(slot: class_resource.focus_slot, amount: 34)]
    as "the row's 34 Focus is paid raw at the release (the project's marked guess: the client only checks it)"
  assert class_resource.focus_held(
      resources: cast_cost.after_payments(caster: paid, effects: release).resources,
    )
    == Some(11.0)
    as "100 - 55 - 34"
}

pub fn a_release_before_the_first_level_pays_no_focus_on_the_row_test() -> Nil {
  use <- owned_test.run(20_000)
  let #(_, _, paid, steps, release) =
    surge_release(scene: lifted_surge_scene(), level_at: None, release_ms: 1500)
  assert support.refusal_results(effects: release) == []
    as "stage 43400 (Spell4Thresholds 417, 0 ms) is released"
  let released = lines(trace: trace(steps:))
  assert list.contains(released, "7f4 k2 p0")
    && list.contains(released, "7fd k2")
    as "the first stage is cast"
  assert support.payments(effects: release) == []
    as "row 417 costs no Focus, and its Spell Power was paid by the press"
  assert class_resource.focus_held(
      resources: cast_cost.after_payments(caster: paid, effects: release).resources,
    )
    == Some(45.0)
    as "100 - 55: no 34 is taken, the row is paid by the stage it names"
}

pub fn a_release_short_of_the_rows_focus_is_refused_167_and_ends_the_charge_test() -> Nil {
  use <- owned_test.run(20_000)
  let #(_, _, caster, steps, release) = surge_release_refused()
  assert class_resource.focus_held(resources: caster.resources) == Some(25.0)
    as "80 - 55 held after the press"
  assert support.refusal_results(effects: release) == [167]
    as "Spell4Thresholds 418: 25 is short of 34 and VitalCostResult 0x1403d3650 case 0xf gives 167"
  assert support.payments(effects: release) == []
    as "a refused release pays nothing"
  assert lines(trace: trace(steps:))
    |> list.drop(1)
    |> list.reverse
    |> list.take(3)
    |> list.reverse
    == ["7fc 43401 167", "814 43398 0", "7fe k1"]
    as "the refusal closes the charge as a refused release does (#2230)"
}

pub fn a_release_the_rule_refuses_closes_the_threshold_and_ends_the_base_cast_test() -> Nil {
  use <- owned_test.run(20_000)
  let #(scene, state, caster, steps, release) = surge_release_refused()
  assert support.refusal_results(effects: release) == [167]
    as "Spell4Thresholds 418 of Spell4 43398 (stage 43401, 900 ms) costs 34 Focus on its row, and the caster holds 80 - 55 = 25: the refusal is 167"
  assert_charge_closed(
    steps:,
    state:,
    refusal: "7fc 43401 167",
    base: 43_398,
    why: "a release refused 167",
  )
  let #(_, quick_draw) =
    support.pressed_in(
      plans: scene.plans,
      state:,
      caster:,
      bag_index: support.quick_draw + 1,
      target: 0,
      at: 4000,
    )
  assert is_accepted(effects: quick_draw)
    as "the base cast no longer counts as casting, so Quick Draw is not refused 13"
}

/// A release that a rule refuses: the plans and the caster that open the charge, what
/// changes before the release (the caster it meets, the target it names, the state), and
/// the closing trace expected after it.
type Release {
  Release(
    reason: String,
    plans: Plans,
    bag_index: Int,
    caster: cast_state.Caster,
    at_release: fn(cast_state.Caster) -> cast_state.Caster,
    target: Int,
    release_target: Int,
    level_at: Option(Int),
    release_ms: Int,
    plant: fn(cast_state.State) -> cast_state.State,
    base: Int,
    refusal: String,
  )
}

/// A release of the fixture Charged Shot (base ability 34718, its first stage 34720 for a
/// release before 1000 ms of charge, Spell4Thresholds 125) refused with `refusal`, changed
/// by the fields a row sets.
fn fixture_release(
  reason reason: String,
  plans plans: Plans,
  refusal refusal: String,
) -> Release {
  Release(
    reason:,
    plans:,
    bag_index: support.charged_shot,
    caster: support.caster(),
    at_release: fn(paid) { paid },
    target: 0,
    release_target: 0,
    level_at: None,
    release_ms: 1500,
    plant: fn(state) { state },
    base: 34_718,
    refusal:,
  )
}

/// The fixture Charged Shot with `change` made to its first stage.
fn charged_shot_whose_first_stage(change change: fn(Spell) -> Spell) -> Plans {
  let shot = support.ability(base: 20_684)
  let assert [first, ..rest] = shot.stages as "Charged Shot's charge has stages"
  support.plans_with(
    spell: Spell(..shot, stages: [
      Stage(..first, spell: change(first.spell)),
      ..rest
    ]),
  )
}

/// The stage a release of the fixture Charged Shot before 1000 ms of charge casts.
fn first_stage_of(plans plans: Plans) -> Spell {
  let assert [first, ..] = support.ability_in(plans:, base: 20_684).stages
    as "Charged Shot's charge has stages"
  first.spell
}

/// A Warrior at its start: 0 Kinetic Energy in slot 1, so no cost of that slot is met.
fn empty_handed() -> cast_state.Caster {
  support.caster_holding(
    resources: class_resource_support.new(
      resource: class_resource_support.resource_of(1),
    ),
  )
}

/// The state with a cooldown of `cooldown_ms` started at `from_ms` on the spell's own
/// Spell4 id.
fn cooling(
  state state: cast_state.State,
  spell spell: Spell,
  cooldown_ms cooldown_ms: Int,
  from_ms from_ms: Int,
) -> cast_state.State {
  cast_state.State(
    ..state,
    cooldowns: cooldown.start(
      book: state.cooldowns,
      keys: cooldown.keys(
        spell4_id: spell.spell4_id,
        spell4_base_id: spell.spell4_base_id,
        spell_groups: [],
        cooldown_groups: [],
      ),
      cooldown_ms:,
      now_ms: from_ms,
    ),
  )
}

/// The state with the caster holding Silence, as a restriction row of a cast of its own
/// would put it there.
fn silenced(state state: cast_state.State) -> cast_state.State {
  cast_state.State(
    ..state,
    restrictions: dict.insert(
      state.restrictions,
      unit_properties.Source(cast_id: 5, effect_id: Spell4EffectsId(1)),
      cast_state.HeldRestriction(state: Silence, instance_id: 1),
    ),
  )
}

pub fn a_release_refused_for_any_reason_closes_the_threshold_and_ends_the_base_cast_test() -> Nil {
  use <- owned_test.run(60_000)
  let surge = surge_scene_holding(focus: 100.0)
  let surge_short = surge_scene_holding(focus: 80.0)
  let silence_bit =
    int.bitwise_shift_left(1, crowd_control_state.to_value(Silence))
  let silence_result =
    int.to_string(crowd_control.caster_result(state: Silence))
  let rows = [
    // Rows of the client's tables.
    Release(
      ..fixture_release(
        reason: "table row: Focus short on the row (Spell4Thresholds 418 of Spell4 43398 costs 34 Focus), by a caster left with 80 - 55 = 25 after the press",
        plans: surge_short.plans,
        refusal: "7fc 43401 167",
      ),
      bag_index: 0,
      caster: surge_short.caster,
      level_at: Some(1900),
      release_ms: 2500,
      base: 43_398,
    ),
    Release(
      ..fixture_release(
        reason: "table row: a vital short on a threshold row (Spell4Thresholds 417 of Spell4 43398 costs 25 of class vital 19), by a caster left with 10 of it; the plan is the unlifted rows, as the server's own plan pays this row at the press",
        plans: surge.plans,
        refusal: "7fc 43400 54",
      ),
      bag_index: 0,
      caster: surge.caster,
      at_release: fn(paid) {
        cast_state.Caster(
          ..paid,
          resources: support.holding(class_id: 7, value: 10.0),
        )
      },
      base: 43_398,
    ),
    // Planted rows on the fixture Charged Shot. A scan of the 231 stage rows of the 309
    // Spell4Thresholds parents in the fixture tables found: no ChargeRelease stage has a
    // CastGate (151) and no caster mask holds the Silence bit; the other reasons below
    // are reached by a table row, named in each reason, but the fixture shot is planted
    // so a cause can be changed alone.
    Release(
      ..fixture_release(
        reason: "planted: an innate slot cost the caster cannot pay (table rows: Spell4 41759 and 41760 of parent 42026)",
        plans: charged_shot_whose_first_stage(change: fn(stage) {
          Spell(..stage, costs: [
            spell_plan.SlotCost(slot: 1, amount: 3, result: 51),
          ])
        }),
        refusal: "7fc 34720 51",
      ),
      at_release: fn(_) { empty_handed() },
    ),
    Release(
      ..fixture_release(
        reason: "planted: Silence held while the stage masks it (no table row masks Silence)",
        plans: charged_shot_whose_first_stage(change: fn(stage) {
          Spell(..stage, caster_cc_mask: silence_bit)
        }),
        refusal: "7fc 34720 " <> silence_result,
      ),
      plant: silenced,
    ),
    Release(
      ..fixture_release(
        reason: "planted: a caster who died while charging (a state of the caster, not of a row)",
        plans: support.plans(),
        refusal: "7fc 34720 57",
      ),
      at_release: fn(_) { support.dead_caster() },
    ),
    fixture_release(
      reason: "planted: a cast condition the caster fails (no ChargeRelease stage has one)",
      plans: charged_shot_whose_first_stage(change: fn(stage) {
        Spell(..stage, caster_cast: CastGate(prerequisite: support.in_combat()))
      }),
      refusal: "7fc 34720 151",
    ),
    Release(
      ..fixture_release(
        reason: "planted: a release that names no unit for a Targeted ability (table row: base 32825 is Targeted)",
        plans: support.plans_with(
          spell: Spell(
            ..support.ability(base: 20_684),
            targeting: Targeting(
              kind: Targeted,
              mechanics_flags: 0,
              valid_targets: 0,
            ),
          ),
        ),
        refusal: "7fc 34718 91",
      ),
      target: support.creature_in_sight_unit_id,
    ),
    Release(
      ..fixture_release(
        reason: "planted: a stage cooldown with 4700 ms left, past the 500 ms queue window (table row: Spell4 41926 has 15000 ms)",
        plans: support.plans(),
        refusal: "7fc 34720 15",
      ),
      plant: fn(state) {
        cooling(
          state:,
          spell: first_stage_of(plans: support.plans()),
          cooldown_ms: 5000,
          from_ms: 1200,
        )
      },
    ),
  ]
  list.each(rows, fn(row) {
    let #(state, paid, steps) =
      charged(
        plans: row.plans,
        caster: row.caster,
        bag_index: row.bag_index,
        target: row.target,
        level_at: row.level_at,
      )
    let #(state, release) =
      support.pressed_in(
        plans: row.plans,
        state: row.plant(state),
        caster: row.at_release(paid),
        bag_index: row.bag_index,
        target: row.release_target,
        at: row.release_ms,
      )
    assert_charge_closed(
      steps: list.append(steps, [#(row.release_ms, release)]),
      state:,
      refusal: row.refusal,
      base: row.base,
      why: row.reason,
    )
  })
}

pub fn a_press_after_a_refused_release_is_not_refused_13_test() -> Nil {
  use <- owned_test.run(20_000)
  let #(scene, state, caster, steps, release) = surge_release_refused()
  assert support.refusal_results(effects: release) == [167]
    as "the release is refused, as in the failing case of the refusal test"
  let #(_, quick_draw) =
    support.pressed_in(
      plans: scene.plans,
      state:,
      caster:,
      bag_index: support.quick_draw + 1,
      target: 0,
      at: 4000,
    )
  assert is_accepted(effects: quick_draw)
    as "a press of another ability is accepted after the refusal, not refused 13 (Quick Draw is refused 13 while the charge's base cast is live)"
  let #(_, again) =
    support.pressed_in(
      plans: scene.plans,
      state:,
      caster: scene.caster,
      bag_index: 0,
      target: 0,
      at: 4000,
    )
  assert list.take(lines(trace: trace(steps: [#(4000, again)])), 2)
    == ["7fd k1", "816 43398 43398 0 k1"]
    as "the same ability opens a new charge, as a first press does"
  let assert [first_steps, ..] = steps
  assert support.payments(effects: again) != []
    && support.payments(effects: again)
    == support.payments(effects: first_steps.1)
    as "and pays its base cost again, as the first press did"
}

pub fn a_release_that_waits_for_a_cooldown_keeps_the_charge_open_test() -> Nil {
  use <- owned_test.run(20_000)
  let plans = support.plans()
  let #(state, _, _) =
    charged(
      plans:,
      caster: support.caster(),
      bag_index: support.charged_shot,
      target: 0,
      level_at: None,
    )
  let state =
    cooling(
      state:,
      spell: first_stage_of(plans:),
      cooldown_ms: 700,
      from_ms: 1000,
    )
  let #(state, release) =
    press(state:, bag_index: support.charged_shot, at: 1500)
  assert is_held(effects: release)
    as "the stage's own cooldown has 200 ms left, within the 500 ms queue window: the release waits"
  assert dict.size(state.thresholds) == 1
    as "a release that only waits leaves the charge open: no 0x814, no 0x7fe"
  let assert [#(waiting, _)] = support.started_timers(effects: release)
  let #(state, again) = press(state:, bag_index: support.charged_shot, at: 1600)
  assert support.written_ids(effects: again) == [0x07FC]
    && support.refusal_results(effects: again) == [13]
    as "a second release while the first waits is refused 13 and leaves the charge open too"
  assert dict.size(state.thresholds) == 1
  let #(state, fired) = support.fired(state:, timer: waiting, at: 1700)
  assert list.contains(support.written_ids(effects: fired), 0x0814)
    as "the waiting release is cast when its cooldown ends, and the charge closes then"
  assert dict.is_empty(state.thresholds)
}

pub fn a_second_release_the_rule_refuses_while_a_first_release_waits_keeps_the_charge_open_test() -> Nil {
  use <- owned_test.run(20_000)
  let plans = support.plans()
  let #(state, _, steps) =
    charged(
      plans:,
      caster: support.caster(),
      bag_index: support.charged_shot,
      target: 0,
      level_at: None,
    )
  let state =
    cooling(
      state:,
      spell: first_stage_of(plans:),
      cooldown_ms: 700,
      from_ms: 1000,
    )
  let #(state, first) = press(state:, bag_index: support.charged_shot, at: 1500)
  assert is_held(effects: first)
    as "the stage's cooldown ends at 1700, within the 500 ms queue window: the first release waits"
  let assert [#(waiting, _)] = support.started_timers(effects: first)
  let #(state, second) =
    support.pressed_in(
      plans:,
      state:,
      caster: support.dead_caster(),
      bag_index: support.charged_shot,
      target: 0,
      at: 1600,
    )
  assert support.refusal_results(effects: second) == [57]
    as "a second release by a caster who died is refused 57, a refusal other than the 13 of a held release"
  assert support.written_ids(effects: second) == [0x07FC]
    as "the refusal writes no 0x814 and no 0x7fe: the waiting release still holds the charge open"
  assert dict.size(state.thresholds) == 1
  let #(state, fired) = support.fired(state:, timer: waiting, at: 1700)
  assert lines(trace: trace(steps: list.append(steps, [#(1700, fired)])))
    == [
      "7fd k1",
      "816 34718 34718 0 k1",
      "7fd k2",
      "7f4 k2 p0",
      "7fe k2",
      "814 34718 0",
      "7fe k1",
    ]
    as "the waiting release is cast as a release of the open charge, and the charge closes after its stage"
  assert dict.is_empty(state.thresholds)
}

pub fn a_refused_rapid_tap_press_leaves_its_window_to_its_timer_test() -> Nil {
  use <- owned_test.run(20_000)
  let shred = support.ability(base: 23_148)
  let assert [first, ..rest] = shred.stages as "Shred's taps have stages"
  let plans =
    support.plans_with(
      spell: Spell(..shred, stages: [
        Stage(
          ..first,
          spell: Spell(..first.spell, costs: [
            spell_plan.SlotCost(slot: 1, amount: 3, result: 51),
          ]),
        ),
        ..rest
      ]),
    )
  let #(state, opened) =
    support.pressed_in(
      plans:,
      state: cast_state.new(),
      caster: empty_handed(),
      bag_index: support.shred,
      target: 0,
      at: 1000,
    )
  let assert [#(window, 4000), ..] = support.started_timers(effects: opened)
    as "the first tap opens a window of 4000 ms"
  let #(state, tap) =
    support.pressed_in(
      plans:,
      state:,
      caster: empty_handed(),
      bag_index: support.shred,
      target: 0,
      at: 3000,
    )
  assert refusal_line(effects: tap)
    == "7fc " <> int.to_string(first.spell.spell4_id.value) <> " 51"
    as "a tap whose stage the caster cannot pay is refused and writes nothing else: no 0x814"
  assert dict.size(state.thresholds) == 1
    as "only a ChargeRelease release closes its threshold on a refusal: the tap's window stays open"
  let #(state, ended) = support.fired(state:, timer: window, at: 5000)
  assert ended == []
    as "the window ends by its own timer, which writes nothing (opcode.0x816)"
  assert dict.is_empty(state.thresholds)
}
