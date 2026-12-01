//// What the whole-server tests of a unit's failures (`game_wire_unit_failure_test`) share: a
//// server on the driven clock with one player in the world, its unit found as a process, the
//// ends a test gives the unit or the processes above it, and the readers of what the client is
//// told. A helper only one test file uses sits in that file.

import character_support
import driven_time
import event_wait
import game_client
import game_wire_support
import genesis_prime/connection/frame.{type Frame}
import genesis_prime/game/connection/state as connection_state
import genesis_prime/game_settings
import genesis_prime/group_registry
import genesis_prime/map/message as map_message
import genesis_prime/message/disconnect_notice.{DisconnectNotice}
import genesis_prime/message/disconnect_reason
import genesis_prime/server
import genesis_prime/service.{type Reach}
import genesis_prime/step
import genesis_prime/unit/registry as unit_registry
import gleam/erlang/process.{type Pid}
import gleam/list
import gleam/otp/system
import login_support
import pog

/// A server with one player in the world: the tree, the client's connection and the bytes it has
/// read beyond the entry, the player's character and its unit's process.
pub type Entered {
  Entered(
    started: login_support.Started,
    game: game_client.Game,
    have: BitArray,
    character: Int,
    unit: Pid,
  )
}

/// A server on the driven clock `time` whose maps' reach is the one `maps_reach` makes from the
/// unit registry (the identity for the server's own) and whose development chat commands are on
/// when `dev_commands` is, with a character of `level` played into the world and nothing read:
/// the tree, the client's connection and the character.
pub fn playing(
  time time: driven_time.Time,
  level level: Int,
  dev_commands dev_commands: Bool,
  maps_reach maps_reach: fn(unit_registry.UnitRegistry) ->
    fn(Reach(map_message.Outgoing)) -> Reach(map_message.Outgoing),
) -> #(login_support.Started, game_client.Game, Int) {
  let started =
    login_support.start_with(time:, change: fn(settings) {
      server.Settings(
        ..settings,
        world: server.World(
          ..settings.world,
          maps_reach: maps_reach(settings.world.units),
        ),
        game: server.Served(
          ..settings.game,
          settings: connection_state.Settings(
            ..settings.game.settings,
            game: game_settings.GameSettings(
              ..settings.game.settings.game,
              dev_commands:,
            ),
          ),
        ),
      )
    })
  let #(game, character) =
    game_wire_support.new_player_at_level(
      started:,
      number: 1,
      character_name: "Zed Qu",
      class_id: 4,
      level:,
    )
  game_wire_support.send_play(game:, character_id: character)
  #(started, game, character)
}

/// `playing` with the entry read: the player is in the world.
pub fn entered_on(
  time time: driven_time.Time,
  maps_reach maps_reach: fn(unit_registry.UnitRegistry) ->
    fn(Reach(map_message.Outgoing)) -> Reach(map_message.Outgoing),
) -> Entered {
  let #(started, game, character) =
    playing(time:, level: 9, dev_commands: False, maps_reach:)
  let #(_entry, have) = game_client.read_entry_kept(game:, have: <<>>)
  Entered(started:, game:, have:, character:, unit: the_unit(started:))
}

/// `entered_on` with the server's own reach.
pub fn entered(time time: driven_time.Time) -> Entered {
  entered_on(time:, maps_reach: fn(_) { fn(reach) { reach } })
}

/// A player in the world of a server whose development chat commands are on, with the server's
/// own reach.
pub fn entered_with_dev_commands(time time: driven_time.Time) -> Entered {
  let #(started, game, character) =
    playing(time:, level: 9, dev_commands: True, maps_reach: fn(_) {
      fn(reach) { reach }
    })
  let #(_entry, have) = game_client.read_entry_kept(game:, have: <<>>)
  Entered(started:, game:, have:, character:, unit: the_unit(started:))
}

/// Every unit of the server: the members of the unit registry.
pub fn members(units units: group_registry.Scope(a)) -> List(Pid) {
  group_registry.all_members(units)
}

/// The only unit of the server, once it is running.
pub fn the_unit(started started: login_support.Started) -> Pid {
  let units = unit_registry.scope(started.settings.world.units)
  event_wait.until("the player's unit to run", fn() {
    list.length(members(units:)) == 1
  })
  let assert [unit] = members(units:)
    as "the server holds the one player's unit"
  unit
}

/// Kills the unit that has just started, at once.
pub fn kill_at_once(pid pid: Pid) -> Nil {
  process.kill(pid)
}

/// Holds the unit: it takes nothing from its mailbox until `resume`.
pub fn suspend(pid pid: Pid) -> Nil {
  system.suspend(pid)
}

/// Lets a held unit take its mailbox.
pub fn resume(pid pid: Pid) -> Nil {
  system.resume(pid)
}

/// The unit registry's own process.
pub fn the_unit_registry(started started: login_support.Started) -> Pid {
  let assert Ok(pid) =
    group_registry.process(unit_registry.scope(started.settings.world.units))
    as "the unit registry is running"
  pid
}

/// A process of the world's subtree by its name.
pub fn named(name name: process.Name(message)) -> Pid {
  let assert Ok(pid) = process.named(name) as "the process is registered"
  pid
}

/// Kills `pid` and waits until it has ended.
pub fn kill(pid pid: Pid) -> Nil {
  let gone = process.monitor(pid)
  process.kill(pid)
  event_wait.until("the killed process to end", fn() { !process.is_alive(pid) })
  process.demonitor_process(gone)
}

/// What the client of an ended connection read: every frame up to and including its 0x036A, and
/// the reason it names. The connection then closes, with nothing more written.
pub type Ended {
  Ended(frames: List(Frame), reason: disconnect_reason.DisconnectReason)
}

/// Reads until the server's 0x036A, then waits for the connection to close with nothing more
/// written. The frames before it are given in order.
pub fn ended(game game: game_client.Game, have have: BitArray) -> Ended {
  let #(frames, notice) = until_the_notice(game:, have:, read: [])
  let assert Ok(DisconnectNotice(reason:)) =
    disconnect_notice.decode(notice.body)
    as "0x036A decodes"
  game_client.nothing_more(game:)
  game_client.await_closed(game:)
  Ended(frames: list.reverse([notice, ..frames]), reason:)
}

fn until_the_notice(
  game game: game_client.Game,
  have have: BitArray,
  read read: List(Frame),
) -> #(List(Frame), Frame) {
  let #(next, have) = game_client.next(game:, have:)
  case next.message_id {
    0x036A -> #(read, next)
    _ -> until_the_notice(game:, have:, read: [next, ..read])
  }
}

/// The number of 0x036A among `frames`.
pub fn notices_in(frames frames: List(Frame)) -> Int {
  list.count(frames, fn(frame) { frame.message_id == 0x036A })
}

/// The row the character was saved in.
pub fn saved(entered entered: Entered) -> character_support.PlaceRow {
  character_support.place_row(
    pool: pog.named_connection(entered.started.settings.pool.pool_name),
    character_id: entered.character,
  )
}

/// Waits until the character's row holds a save the unit's end made (a sequence above `before`)
/// and gives the row.
pub fn saved_after(
  entered entered: Entered,
  before before: Int,
) -> character_support.PlaceRow {
  event_wait.until("the character to be saved after its unit ended", fn() {
    saved(entered:).save_sequence > before
  })
  saved(entered:)
}

/// The reach of the maps that holds each `Left` the map sends a unit until `release` returns, in
/// the map's own process (the leave's answer follows it), and carries it out then.
pub fn holding_the_left(
  release release: fn() -> Nil,
) -> fn(Reach(map_message.Outgoing)) -> Reach(map_message.Outgoing) {
  fn(reach: Reach(map_message.Outgoing)) {
    service.Reach(..reach, send: fn(to, outgoing) {
      case to, outgoing {
        step.Unit(..), map_message.Left -> {
          release()
          reach.send(to, outgoing)
        }
        _, _ -> reach.send(to, outgoing)
      }
    })
  }
}

/// The maps' reach whose start of a unit runs `after` on the unit's process once it is running,
/// before the map answers the join and the host has watched it.
pub fn starting_the_unit_with(
  after after: fn(Pid) -> Nil,
) -> fn(unit_registry.UnitRegistry) ->
  fn(Reach(map_message.Outgoing)) -> Reach(map_message.Outgoing) {
  fn(units) {
    fn(reach: Reach(map_message.Outgoing)) {
      service.Reach(..reach, start_unit: fn(outgoing) {
        let started = reach.start_unit(outgoing)
        case started {
          Ok(Nil) -> {
            let assert [unit] =
              group_registry.all_members(unit_registry.scope(units))
              as "the unit just started is the only one"
            after(unit)
          }
          Error(_) -> Nil
        }
        started
      })
    }
  }
}
