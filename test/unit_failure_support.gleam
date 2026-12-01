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
import genesis_prime/group_registry
import genesis_prime/map/message as map_message
import genesis_prime/message/disconnect_notice.{DisconnectNotice}
import genesis_prime/message/disconnect_reason
import genesis_prime/server
import genesis_prime/service.{type Reach}
import genesis_prime/unit/registry as unit_registry
import gleam/erlang/process.{type Pid}
import gleam/list
import gleam/otp/system
import gleam/result
import login_support
import mailbox_support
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
    /// The character's row before it played: the place it was saved at and the save's sequence
    /// that a save after the play must exceed.
    before: character_support.PlaceRow,
  )
}

/// A server on the driven clock `time` whose maps' reach is the one `maps_reach` makes from the
/// unit registry (the identity for the server's own), with a character of `level` played into the
/// world and nothing read: the tree, the client's connection and the character.
pub fn playing(
  time time: driven_time.Time,
  level level: Int,
  maps_reach maps_reach: fn(unit_registry.UnitRegistry) ->
    fn(Reach(map_message.Outgoing)) -> Reach(map_message.Outgoing),
) -> #(login_support.Started, game_client.Game, Int, character_support.PlaceRow) {
  let started =
    login_support.start_with(time:, change: fn(settings) {
      server.Settings(
        ..settings,
        world: server.World(
          ..settings.world,
          maps_reach: maps_reach(settings.world.units),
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
  let before =
    character_support.place_row(
      pool: pog.named_connection(started.settings.pool.pool_name),
      character_id: character,
    )
  game_wire_support.send_play(game:, character_id: character)
  #(started, game, character, before)
}

/// `playing` with the entry read: the player is in the world.
pub fn entered_on(
  time time: driven_time.Time,
  maps_reach maps_reach: fn(unit_registry.UnitRegistry) ->
    fn(Reach(map_message.Outgoing)) -> Reach(map_message.Outgoing),
) -> Entered {
  let #(started, game, character, before) =
    playing(time:, level: 9, maps_reach:)
  let #(_entry, have) = game_client.read_entry_kept(game:, have: <<>>)
  Entered(started:, game:, have:, character:, unit: the_unit(started:), before:)
}

/// `entered_on` with the server's own reach.
pub fn entered(time time: driven_time.Time) -> Entered {
  entered_on(time:, maps_reach: fn(_) { fn(reach) { reach } })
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

/// Holds the unit once it has taken what it was sent so far (its own start's input): it takes
/// nothing from its mailbox until `resume`, so what waits there afterwards was sent after.
pub fn suspend(pid pid: Pid) -> Nil {
  let _settled = mailbox_support.settled(pid)
  system.suspend(pid)
}

/// Lets a held unit take its mailbox.
pub fn resume(pid pid: Pid) -> Nil {
  system.resume(pid)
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
/// written. The frames read are given in order.
pub fn ended(game game: game_client.Game, have have: BitArray) -> Ended {
  let #(frames, _) =
    game_client.read_until(game:, have:, found: fn(frames) {
      notices_in(frames:) > 0
    })
  let assert Ok(notice) =
    list.find(frames, fn(frame) { frame.message_id == 0x036A })
    as "the frames hold the notice"
  let assert Ok(DisconnectNotice(reason:)) =
    disconnect_notice.decode(notice.body)
    as "0x036A decodes"
  game_client.nothing_more(game:)
  game_client.await_closed(game:)
  Ended(frames:, reason:)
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

/// Waits until the character's row holds a save made after the play (a sequence above the row's
/// before it) and gives the row.
pub fn saved_after(entered entered: Entered) -> character_support.PlaceRow {
  event_wait.until("the character to be saved after its unit ended", fn() {
    saved(entered:).save_sequence > entered.before.save_sequence
  })
  saved(entered:)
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
        reach.start_unit(outgoing)
        |> result.map(fn(started) {
          after(the_only_member(units:))
          started
        })
      })
    }
  }
}

fn the_only_member(units units: unit_registry.UnitRegistry) -> Pid {
  let assert [unit] = group_registry.all_members(unit_registry.scope(units))
    as "the unit just started is the only one"
  unit
}
