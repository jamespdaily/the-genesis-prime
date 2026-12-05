//// The cast rule's bind cast (`genesis_prime/unit/cast/cast.bind`): the player's right-click of a
//// Transmat Terminal, the client's 0x98, on the client's own rows, on a clock the test drives.
//// Expected values come from these places.
//// - `opcode.0x98`: the client sends the cast's id and the terminal's unit (the same two words
////   as 0x97) after its own checks and waits for no reply; the server's start of the cast
////   (0x7FD) opens the client's Yes/No window (`opcode.0x97.csi`).
//// - `interaction.kind_4.offer` (`0x14045b830`): the click is offered for a creature whose
////   bindPointId is not 0 and whose BindPoint row passes the player's faction: enum 0 passes
////   both, 1 only Exile (Faction2 167), 2 only Dominion (166). The faction the client reads
////   is the player's current one, which is a guess the fact record names.
//// - Spell4 8566, the bind spell (GameFormula 472's dataint0): Spell4Base 7573, castMethod 5
////   and ClientSideInteraction 175, castTime 0, targetMaxRange 10.0. The client's answer to
////   the window is the 0x805 with the Spell4Base id plus 1, 7574 (`opcode.0x805.fields`).
//// - `cast.csi_server_flow`, `csi.after_result`, `opcode.0x7fe.csi`: the client never ends the
////   cast; the server's go and finish, or 0x7f9 146 and the finish, end it. A yes (result 1)
////   is the go; a no (0) or a cancel before the start (2) fails the cast with 146.
//// - `opcode.0x97.range` (`0x1403b2240`): the gap between the units' edges, in three
////   dimensions, is held to the spell's limits when the spell is not one of the creature's own
////   activate columns.
//// - The Creature2 rows (all in the fixture): 10483 (bind point 6, enum 1: Exile), 10817
////   (bind point 8, enum 2: Dominion), 26294 (bind point 32, enum 0: both) and the Seaspine
////   Mollusk 26462 (bind point 0).
//// A press the client would not have sent (a unit with no bind point, another player, an unseen
//// unit, the wrong faction) is refused with the result its activate cast gives
//// (`activation_pressed`), since the client's own checks stop it before 0x98.

import genesis_prime/data/message/cast_bind_point.{CastBindPoint}
import genesis_prime/data/message/cast_result
import genesis_prime/data/message/interaction_result.{type InteractionResult}
import genesis_prime/data/message/spell_failed
import genesis_prime/platform/step/step.{LogWarning}
import genesis_prime/shared/quest/prerequisite
import genesis_prime/shared/spell/activate
import genesis_prime/unit/cast/cast
import genesis_prime/unit/cast/state.{type Effect, type State} as cast_state
import gleam/list
import gleam/string
import support/fixture_tables
import tools/owned_test
import unit/cast/cast_support as support

/// Creature2 10483, the Exile terminal, bind point 6 (enum 1).
const exile_terminal = 10_483

/// Creature2 10817, the Dominion terminal, bind point 8 (enum 2).
const dominion_terminal = 10_817

/// Creature2 26294, the terminal for both factions, bind point 32 (enum 0).
const shared_terminal = 26_294

/// The Seaspine Mollusk, Creature2 26462: its bindPointId is 0.
const the_mollusk = 26_462

const its_unit = 5000

const clients_cast_id = 9

/// Spell4Base 7573 plus 1, the word the client's 0x805 carries for the bind spell.
const the_binds_word = 7574

// Hit radii of exactly representable size: the player's and the terminal's.
const caster_radius = 0.5

const object_radius = 0.25

/// An Exile player at a place of exactly representable numbers.
fn exile() -> cast_state.Caster {
  support.standing_at(caster: support.caster(), x: 4096.0, y: 0.0, z: 512.0)
}

/// A Dominion player at the same place.
fn dominion() -> cast_state.Caster {
  cast_state.Caster(
    ..exile(),
    factions: prerequisite.Factions(current: 166, base: 166),
  )
}

/// A creature of the client's rows `east` units east of the player, alive, out of combat.
fn standing_east(
  creature_id creature_id: Int,
  east east: Float,
) -> activate.Target {
  support.usable_at(creature_id:, x: 4096.0 +. east, radius: object_radius)
}

fn sees_only(target target: activate.Target) -> fn(Int) -> activate.Target {
  fn(unit_id) {
    case unit_id == its_unit {
      True -> target
      False -> activate.Unseen
    }
  }
}

/// The client's 0x98 for the unit, taken by the rule (or refused as a connection's end).
fn pressed(
  state state: State,
  caster caster: cast_state.Caster,
  client_cast_id client_cast_id: Int,
  unit_id unit_id: Int,
  target target: activate.Target,
  at ms: Int,
) -> Result(#(State, List(Effect)), cast_state.Refusal) {
  pressed_on(
    activations: activate.activations(tables: fixture_tables.shared()),
    state:,
    caster:,
    client_cast_id:,
    unit_id:,
    target:,
    at: ms,
  )
}

/// The same press on the plans of these activations.
fn pressed_on(
  activations activations: activate.Activations,
  state state: State,
  caster caster: cast_state.Caster,
  client_cast_id client_cast_id: Int,
  unit_id unit_id: Int,
  target target: activate.Target,
  at ms: Int,
) -> Result(#(State, List(Effect)), cast_state.Refusal) {
  cast.bind(
    cast: state,
    press: CastBindPoint(client_cast_id:, target_unit_id: unit_id),
    caster:,
    activations:,
    target_of: sees_only(target:),
    caster_radius:,
    now: support.at(ms:),
  )
}

/// A 0x98 that the rule must answer, not end the connection for.
fn pressed_ok(
  state state: State,
  caster caster: cast_state.Caster,
  client_cast_id client_cast_id: Int,
  target target: activate.Target,
  at ms: Int,
) -> #(State, List(Effect)) {
  let assert Ok(taken) =
    pressed(
      state:,
      caster:,
      client_cast_id:,
      unit_id: its_unit,
      target:,
      at: ms,
    )
    as "a 0x98 that fits the message is answered"
  taken
}

/// The bind points the effects raise, in order.
fn bound(effects effects: List(Effect)) -> List(Int) {
  list.filter_map(effects, fn(effect) {
    case effect {
      cast_state.Bound(bind_point_id:) -> Ok(bind_point_id)
      _ -> Error(Nil)
    }
  })
}

/// The client's 0x805 for the cast at the time, taken by the rule.
fn answered(
  state state: State,
  cast_id cast_id: Int,
  result result: InteractionResult,
  at ms: Int,
) -> #(State, List(Effect)) {
  let assert Ok(taken) =
    support.interaction_answered(
      state:,
      cast_id:,
      result:,
      word: the_binds_word,
      caster: exile(),
      at: ms,
    )
    as "an answer that names a waiting interaction and its spell is taken"
  taken
}

/// The one result a refused press is written, with nothing else done: no timer, no tell, no
/// bind, and the state as it was.
fn assert_refused_with(
  step step: #(State, List(Effect)),
  before before: State,
  result result: cast_result.CastResult,
) -> Nil {
  let #(after, effects) = step
  assert support.refusal_results(effects:) == [cast_result.to_value(result)]
    as "the press is written the one 0x7fc with the result"
  assert list.length(support.writes(effects:)) == 1
    && support.started_timers(effects:) == []
    && support.tells(effects:) == []
    && bound(effects:) == []
    as "a refused press writes the one 0x7fc, starts nothing and binds nothing"
  assert after == before as "a refused press leaves the cast state as it was"
}

pub fn a_bind_of_a_unit_that_is_no_bind_creature_is_refused_test() -> Nil {
  use <- owned_test.run(10_000)
  let before = cast_state.new()
  let refused = fn(target) {
    pressed_ok(
      state: before,
      caster: exile(),
      client_cast_id: clients_cast_id,
      target:,
      at: 1000,
    )
  }
  assert_refused_with(
    step: refused(activate.Unseen),
    before:,
    result: cast_result.CasterMustHaveTarget,
  )
  assert_refused_with(
    step: refused(activate.AnotherPlayer),
    before:,
    result: cast_result.NoTarget,
  )
  // The mollusk is a unit the player sees and may click, but its bindPointId is 0, so the
  // client offers it no bind and never sends 0x98 for it.
  let #(_, effects) as step = refused(standing_east(the_mollusk, east: 1.0))
  assert_refused_with(step:, before:, result: cast_result.TargetIsNotUseable)
  let assert [#(level, text)] = support.logs(effects:)
    as "the refusal of a client that would not have sent the press is logged once"
  assert level == LogWarning
    as "it is a warning: the client's own check would have stopped it"
  assert text != "" as "and the line says why"
}

pub fn a_bind_out_of_range_is_refused_test() -> Nil {
  use <- owned_test.run(10_000)
  let before = cast_state.new()
  // Spell4 8566's targetMaxRange is 10.0, and the gap is measured between the edges: the
  // player's radius 0.5 and the terminal's 0.25 are taken off the distance.
  let too_far =
    pressed_ok(
      state: before,
      caster: exile(),
      client_cast_id: clients_cast_id,
      target: standing_east(exile_terminal, east: 11.0),
      at: 1000,
    )
  assert_refused_with(
    step: too_far,
    before:,
    result: cast_result.TargetRangeMax,
  )
  let #(_, effects) =
    pressed_ok(
      state: before,
      caster: exile(),
      client_cast_id: clients_cast_id,
      target: standing_east(exile_terminal, east: 10.75),
      at: 1000,
    )
  assert support.ids(frames: support.writes(effects:)) == [0x07FD]
    as "10.75 apart is a gap of exactly 10.0 after the radii: the cast starts and waits for the answer"
  assert support.started_timers(effects:) == []
    as "Spell4 8566's castTime is 0: no go timer waits on the window"
  assert bound(effects:) == []
    as "the press binds nothing: only the yes answer does"
}

pub fn a_bind_of_the_wrong_faction_is_refused_test() -> Nil {
  use <- owned_test.run(10_000)
  let before = cast_state.new()
  let press = fn(caster, creature_id) {
    pressed_ok(
      state: before,
      caster:,
      client_cast_id: clients_cast_id,
      target: standing_east(creature_id, east: 1.0),
      at: 1000,
    )
  }
  // Bind point 6 is enum 1, Exile only: a Dominion player is refused, and nothing is saved.
  let #(_, effects) as refused = press(dominion(), exile_terminal)
  assert_refused_with(
    step: refused,
    before:,
    result: cast_result.TargetIsNotUseable,
  )
  assert list.map(support.logs(effects:), fn(line) { line.0 }) == [LogWarning]
    as "the press the client would not have sent is logged once"
  // Bind point 8 is enum 2, Dominion only: an Exile player is refused too.
  assert_refused_with(
    step: press(exile(), dominion_terminal),
    before:,
    result: cast_result.TargetIsNotUseable,
  )
  // Each faction's own terminal, and the one for both, start the cast.
  let starts = fn(caster, creature_id) {
    let #(_, effects) = press(caster, creature_id)
    support.ids(frames: support.writes(effects:))
  }
  assert starts(exile(), exile_terminal) == [0x07FD]
    as "an Exile player at an enum 1 terminal"
  assert starts(dominion(), dominion_terminal) == [0x07FD]
    as "a Dominion player at an enum 2 terminal"
  assert starts(exile(), shared_terminal) == [0x07FD]
    as "an Exile player at an enum 0 terminal"
  assert starts(dominion(), shared_terminal) == [0x07FD]
    as "a Dominion player at an enum 0 terminal"
}

pub fn a_bind_cast_with_a_stale_or_zero_cast_id_is_refused_test() -> Nil {
  use <- owned_test.run(10_000)
  let target = standing_east(exile_terminal, east: 1.0)
  // The client's id of a cast is its counter's next value, which is never 0 (`0x140c1e71c`):
  // a 0x98 with 0 is bytes the client's own code never makes, so the connection ends.
  assert pressed(
      state: cast_state.new(),
      caster: exile(),
      client_cast_id: 0,
      unit_id: its_unit,
      target:,
      at: 1000,
    )
    == Error(cast_state.NoClientCastId)
    as "a cast id of 0 is refused as no client cast id"
  // The first press of id 9 starts the cast; the state has now taken the id.
  let #(live, started) =
    pressed_ok(
      state: cast_state.new(),
      caster: exile(),
      client_cast_id: clients_cast_id,
      target:,
      at: 1000,
    )
  assert support.ids(frames: support.writes(effects: started)) == [0x07FD]
    as "the first press of 9 starts the cast"
  let dropped = fn(state, client_cast_id) {
    let #(after, effects) =
      pressed_ok(state:, caster: exile(), client_cast_id:, target:, at: 2000)
    assert after == state
      as "an id not above the highest taken changes nothing in the state"
    assert support.writes(effects:) == []
      && support.started_timers(effects:) == []
      && support.tells(effects:) == []
      && bound(effects:) == []
      as "and writes, starts and binds nothing"
    let assert [#(level, _)] = support.logs(effects:)
      as "it is dropped with one log line"
    assert level == LogWarning as "which is a warning"
  }
  dropped(live, clients_cast_id)
  dropped(live, clients_cast_id - 1)
  // The cast goes on and ends; the ids taken stay taken, and an id above them is a new cast.
  let #(finished, _) =
    answered(
      state: live,
      cast_id: support.pressed_id(effects: started),
      result: interaction_result.Succeeded,
      at: 3000,
    )
  dropped(finished, clients_cast_id)
  let #(_, next) =
    pressed_ok(
      state: finished,
      caster: exile(),
      client_cast_id: clients_cast_id + 1,
      target:,
      at: 4000,
    )
  assert support.ids(frames: support.writes(effects: next)) == [0x07FD]
    as "an id above the highest taken starts a new cast"
}

pub fn the_yes_answer_binds_and_a_refusal_does_not_test() -> Nil {
  use <- owned_test.run(10_000)
  let press = fn(creature_id) {
    pressed_ok(
      state: cast_state.new(),
      caster: exile(),
      client_cast_id: clients_cast_id,
      target: standing_east(creature_id, east: 1.0),
      at: 1000,
    )
  }
  let #(live, started) = press(exile_terminal)
  let id = support.pressed_id(effects: started)
  assert bound(effects: started) == []
    as "opcode.0x805: the press is not the yes, so it binds nothing"
  // The 0x805 of result 3, the window's start, changes nothing.
  let #(_, opened) =
    answered(
      state: live,
      cast_id: id,
      result: interaction_result.Started,
      at: 1100,
    )
  assert bound(effects: opened) == [] && support.writes(effects: opened) == []
    as "a started answer binds nothing and writes nothing"
  // The yes: the go, the finish and the bind point of the terminal's own row.
  let #(_, yes) =
    answered(
      state: live,
      cast_id: id,
      result: interaction_result.Succeeded,
      at: 1200,
    )
  assert bound(effects: yes) == [6]
    as "Creature2 10483 names bind point 6: the yes binds it, once"
  assert support.ids(frames: support.writes(effects: yes)) == [0x07F4, 0x07FE]
    as "opcode.0x7fe.csi: the go, then the finish"
  assert list.map(support.activations(effects: yes), fn(activation) {
      #(activation.0, activation.1)
    })
    == [#(its_unit, exile_terminal)]
    as "Spell4 8566's Activate effect (Spell4Effects 48901) raises Activated for the terminal, as any activate cast's go does"
  // The terminal for both factions binds its own point.
  let #(live_shared, started_shared) = press(shared_terminal)
  let #(_, yes_shared) =
    answered(
      state: live_shared,
      cast_id: support.pressed_id(effects: started_shared),
      result: interaction_result.Succeeded,
      at: 1200,
    )
  assert bound(effects: yes_shared) == [32]
    as "Creature2 26294 names bind point 32"
  // A no, and a cancel before the start, bind nothing and fail the cast with 146.
  let refused = fn(result) {
    let #(_, effects) = answered(state: live, cast_id: id, result:, at: 1200)
    assert bound(effects:) == [] as "a refused answer binds nothing"
    assert support.ids(frames: support.writes(effects:)) == [0x07F9, 0x07FE]
      as "opcode.0x7fe.csi: the cast fails with 0x7f9 and its finish, and no go"
    let assert [failed_frame, _] = support.writes(effects:)
    let assert Ok(failed) = spell_failed.decode(failed_frame.body)
    assert failed.cast_id == id && cast_result.to_value(failed.result) == 146
      as "Spell.CodeEnumCastResult.146: ClientSideInteractionFail"
    assert support.activations(effects:) == []
      as "a failed window activates nothing"
  }
  refused(interaction_result.Failed)
  refused(interaction_result.CancelledBeforeStart)
  // The window lasts 60000 ms on the client (ClientSideInteraction 175) and the client
  // ends it itself with a cancel; the server keeps no timer, and a cancel binds nothing.
  assert support.started_timers(effects: started) == []
    as "the server starts no timer of its own for the window"
  let assert Ok(#(_, cancelled)) =
    support.cancelled(
      state: live,
      cast_id: id,
      reason: cast_result.SpellCancelled,
      bit: 1,
      at: 61_000,
    )
    as "a cancel of the waiting cast is taken a minute later"
  assert bound(effects: cancelled) == []
    && support.ids(frames: support.writes(effects: cancelled)) == [0x07FE]
    as "a cancel after the window's 60000 ms ends the cast with its finish and binds nothing"
}

/// Spell4 8566's second row, Spell4Effects 22123, is left out by its id (`spell4.8566`), and
/// the cast says so in a log line, once for the spell.
pub fn the_bind_cast_logs_its_left_out_row_once_test() -> Nil {
  use <- owned_test.run(10_000)
  let target = standing_east(exile_terminal, east: 1.0)
  let #(live, started) =
    pressed_ok(
      state: cast_state.new(),
      caster: exile(),
      client_cast_id: clients_cast_id,
      target:,
      at: 1000,
    )
  let assert [#(level, text)] = support.logs(effects: started)
    as "the start of the bind cast logs the row it leaves out, in one line"
  assert level == LogWarning as "which is a warning"
  assert string.contains(text, "22123") && string.contains(text, "8566")
    as "the line names Spell4Effects 22123 and Spell4 8566"
  // The cast ends and a second press of the spell logs nothing more.
  let #(finished, _) =
    answered(
      state: live,
      cast_id: support.pressed_id(effects: started),
      result: interaction_result.Succeeded,
      at: 3000,
    )
  let #(_, again) =
    pressed_ok(
      state: finished,
      caster: exile(),
      client_cast_id: clients_cast_id + 1,
      target:,
      at: 4000,
    )
  assert support.ids(frames: support.writes(effects: again)) == [0x07FD]
    as "the second press starts a cast"
  assert support.logs(effects: again) == []
    as "the row is logged once for the spell"
}

/// A second caster row of Spell4 8566 (a copy of Spell4Effects 22123 under another id) is
/// not cleared with the listed one: the yes applies it, as any cast's go applies its rows.
pub fn another_caster_row_of_the_bind_spell_is_applied_at_the_yes_test() -> Nil {
  use <- owned_test.run(10_000)
  use tables <- fixture_tables.added(
    table: "Spell4Effects",
    copy_of: 22_123,
    id: 9_990_001,
    with: [],
  )
  let target = standing_east(exile_terminal, east: 1.0)
  let assert Ok(#(live, started)) =
    pressed_on(
      activations: activate.activations(tables:),
      state: cast_state.new(),
      caster: exile(),
      client_cast_id: clients_cast_id,
      unit_id: its_unit,
      target:,
      at: 1000,
    )
    as "a 0x98 that fits the message is answered"
  let id = support.pressed_id(effects: started)
  let #(_, yes) =
    answered(
      state: live,
      cast_id: id,
      result: interaction_result.Succeeded,
      at: 1200,
    )
  assert list.map(support.property_starts(effects: yes), fn(start) { start.0 })
    == [support.source_of(cast_id: id, effect_id: 9_990_001)]
    as "the added row starts its property modifier at the go, and the listed row 22123 starts none"
  assert bound(effects: yes) == [6]
    as "the yes still binds the terminal's point"
}
