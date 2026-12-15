//// The spell sweep on a whole server: a level 50 character of a class stands at the marker
//// ring on a server and a driven clock of its own, and the sweep (`bots/spell_sweep`) presses
//// each ability of its bag. A run of the six classes is made once for each faction and kept
//// for the run's other tests.

import bots/game_client
import bots/sitting_bot/ability.{Known}
import bots/spell_sweep
import bots/spell_sweep/expect.{type Expected}
import bots/spell_sweep/gate
import gleam/int
import gleam/list
import gleam/option.{None}
import support/client_tables
import support/database_support
import support/driven_time
import support/game_wire_support
import support/login_support

/// The level the sweep's characters are made at: the bag then holds every ability of the class.
pub const level = 50

/// The faction the gate's run and the baseline are taken at: the ring's creature 73492 is
/// hostile to the Exile (167) only, so the Targeted abilities reach a hostile creature there
/// and the baseline can show a lost effect.
pub const gate_faction = 167

/// What one class's sweep gave.
pub type ClassRun {
  ClassRun(
    class_id: Int,
    faction_id: Int,
    slots: Int,
    expected: List(Expected),
    sweep: spell_sweep.Sweep,
  )
}

/// The abilities of the class at the faction, from the client's raw rows.
pub fn expectations(
  class_id class_id: Int,
  faction_id faction_id: Int,
) -> List(Expected) {
  let tables = client_tables.shared()
  let assert Ok(names) = ability.spell_names_in(tables:)
    as "the client's language file is extracted on this machine"
  let known = Known(tables:, language: names.language)
  let assert Ok(rows) =
    expect.of_choices(
      tables:,
      choices: ability.class_choices(known:, class_id:, faction_id:),
    )
    as "every ability of the class has a tier-1 row and a target mechanic"
  rows
}

/// One class's sweep on a server and a clock of its own.
pub fn run_class(
  class_id class_id: Int,
  faction_id faction_id: Int,
) -> ClassRun {
  let tables = client_tables.shared()
  let time = driven_time.new()
  let started =
    game_wire_support.world_with_the_markers_creatures(tables:, time:)
  let #(game, frames, have, _character) =
    game_wire_support.a_player_of_a_faction_at_the_marker_ring(
      started:,
      class_id:,
      faction_id:,
      sixth: 0,
      level:,
      saved_experience: None,
    )
  let expected = expectations(class_id:, faction_id:)
  let creature = game_wire_support.the_target_at_slot_0(frames:).unit_id
  let swept =
    spell_sweep.sweep(
      seat: spell_sweep.Seat(
        game:,
        entry: frames,
        creature:,
        read: fn(have) { game_wire_support.read_settled(time:, game:, have:) },
        advance: fn(ms) { driven_time.advance(time:, ms:) },
      ),
      have:,
      abilities: expected,
    )
  game_client.close(game:)
  login_support.stop(started)
  ClassRun(
    class_id:,
    faction_id:,
    slots: spell_sweep.bag_slots(entry: frames),
    expected:,
    sweep: swept,
  )
}

/// The six classes' sweeps at the faction, made once for the run.
pub fn run_of(faction_id faction_id: Int) -> List(ClassRun) {
  database_support.once("spell_sweep_run_" <> int.to_string(faction_id), fn() {
    list.map(gate.classes, fn(class_id) { run_class(class_id:, faction_id:) })
  })
}

/// The run as the gate reads it: the classes it seated and a line for each ability.
pub fn gate_run(runs runs: List(ClassRun)) -> gate.Run {
  gate.Run(
    seated: list.map(runs, fn(run) { run.class_id }),
    lines: list.flat_map(runs, fn(run) {
      spell_sweep.lines(rows: run.sweep.rows)
    }),
  )
}
