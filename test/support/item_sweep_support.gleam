//// The item sweep on a whole server: a level 50 character stands at the marker ring on a server
//// whose development chat commands are on and a driven clock of its own, and the sweep
//// (`bots/item_sweep`) grants itself each item the client gives a spell, uses it and deletes what
//// is left. The run is made once and kept for the run's other tests.

import bots/game_client
import bots/item_sweep
import bots/item_sweep/expect.{type Expected}
import bots/item_sweep/gate
import bots/spell_sweep
import genesis_prime/connection/state as connection_state
import genesis_prime/platform/game_settings.{GameSettings}
import genesis_prime/root/server
import gleam/list
import gleam/option.{None}
import support/client_tables
import support/content_support
import support/database_support
import support/driven_time
import support/game_wire_support
import support/login_support

/// The level the sweep's character is made at: no item of the client's tables asks for more.
pub const level = 50

/// The class of the character: the Warrior, as the spell sweep's gate seats first.
pub const class_id = 1

/// The faction the run and the baseline are taken at: the ring's creature 73492 is hostile to
/// the Exile (167) only, so the Targeted spells reach a hostile creature there, as the spell
/// sweep's gate has them.
pub const faction_id = 167

/// What the run gave and how long it took on the real clock, in milliseconds: the run is made
/// once for the process, so the time is the one of the run and not of the call that asked for it.
pub type Run {
  Run(expected: List(Expected), sweep: item_sweep.Sweep, took_ms: Int)
}

/// A server on the client's tables and the planted world data, whose game connections accept
/// the development chat commands.
fn world(time time: driven_time.Time) -> login_support.Started {
  game_wire_support.start_with_world_data_on(
    folder: content_support.fixture_folder,
    time:,
    adjusted: fn(settings) {
      let held = settings.game.settings()
      let made =
        connection_state.Settings(
          ..held,
          tables: client_tables.shared(),
          game: GameSettings(..held.game, dev_commands: True),
        )
      server.Settings(
        ..settings,
        game: server.Served(..settings.game, settings: fn() { made }),
      )
    },
  )
}

/// The sweep of the items given on a server and a clock of its own.
pub fn run_of_items(items items: List(Expected)) -> Run {
  let #(swept, took_ms) = spell_sweep.timed(fn() { swept_items(items:) })
  Run(expected: items, sweep: swept, took_ms:)
}

fn swept_items(items items: List(Expected)) -> item_sweep.Sweep {
  let time = driven_time.new()
  let started = world(time:)
  let #(game, frames, have, _character) =
    game_wire_support.a_player_of_a_faction_at_the_marker_ring(
      started:,
      class_id:,
      faction_id:,
      sixth: 0,
      level:,
      saved_experience: None,
    )
  let creature = game_wire_support.the_target_at_slot_0(frames:).unit_id
  let own_unit = game_client.unit_create_player_in(frames:).unit_id
  let swept =
    item_sweep.sweep(
      seat: item_sweep.Seat(
        game:,
        own_unit:,
        creature:,
        read: fn(have) { game_wire_support.read_settled(time:, game:, have:) },
        advance: fn(ms) { driven_time.advance(time:, ms:) },
      ),
      have:,
      items:,
    )
  game_client.close(game:)
  login_support.stop(started)
  swept
}

/// The sweep of every item the client gives a spell, made once for the run.
pub fn run_of_all() -> Run {
  database_support.once("item_sweep_run", fn() {
    run_of_items(items: expect.of_tables(tables: client_tables.shared()))
  })
}

/// The run as the gate reads it: seated, and a line for each item.
pub fn gate_run(run run: Run) -> gate.Run {
  gate.Run(seated: True, lines: item_sweep.lines(rows: run.sweep.rows))
}

/// The items of the ids, from the client's rows.
pub fn items_of(ids ids: List(Int)) -> List(Expected) {
  expect.of_tables(tables: client_tables.shared())
  |> list.filter(fn(row) { list.contains(ids, row.item2_id) })
}
