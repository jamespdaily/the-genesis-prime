//// What a client is told, and what the store keeps, when the player's unit (its own process)
//// or a process above it ends, on the whole server on a driven clock (rows 3, 5, 8, 10, 11, 12
//// of the failure table of the Design of #1483, part 10, section 6, and T21). Each test starts
//// its own server, plays one character into the world and ends one process.
////
//// - The client: 0x036A with reason 8 is "Lost connection with user server"
////   (`disconnect_reason.LostUserServer`), what the connection tells when its unit is gone.
//// - The design: the host takes the unit's loss as its end, saves the last report it holds and
////   writes nothing after the notice; the map frees a unit's slot when the unit ends.

import ask_support
import cast_support
import character_support
import driven_time
import event_wait
import game_client
import game_wire_support.{TwoEntered}
import genesis_prime/game/connection/state as connection_state
import genesis_prime/game/link as game_link
import genesis_prime/load_wait_lock
import genesis_prime/message/disconnect_reason.{LostUserServer}
import genesis_prime/server
import genesis_prime/unit/registry as unit_registry
import gleam/erlang/process
import gleam/list
import gleam/string
import item_bot
import late_sends_support
import login_support
import mailbox_support
import open_wait
import owned_test
import pog
import spawn_support
import supervisor_children
import unit_failure_support.{type Entered, Entered}
import vendor_support

fn after_a_move(entered entered: Entered) -> Nil {
  game_wire_support.walk_to(game: entered.game, z: 5.0, clock: 1)
  let #(_, _) =
    game_client.read_until_pong(
      game: entered.game,
      have: entered.have,
      number: 1,
    )
  Nil
}

fn camping(entered entered: Entered) -> Nil {
  game_client.send_world(game: entered.game, message_id: 0x00BF, body: <<1>>)
  let #(_, _) =
    game_client.read_message(
      game: entered.game,
      have: entered.have,
      message_id: 0x0092,
    )
  Nil
}

/// Ends the connection of `entered` by ending `ended`, and checks what the client reads and
/// what the store keeps: reason 8 once, the connection closed with nothing after it, and the
/// place saved as it was (the last report the host holds is the entry's).
fn ends_cleanly(entered entered: Entered, why why: String) -> Nil {
  let before = unit_failure_support.saved(entered:)
  let ended = unit_failure_support.ended(game: entered.game, have: <<>>)
  assert ended.reason == LostUserServer
    as { why <> ": the client is told reason 8" }
  assert unit_failure_support.notices_in(frames: ended.frames) == 1
    as { why <> ": the notice is written once" }
  let saved =
    unit_failure_support.saved_after(entered:, before: before.save_sequence)
  assert saved.world_id == before.world_id
    && saved.world_zone_id == before.world_zone_id
    && saved.position == before.position
    as { why <> ": the save holds the place of the last report" }
  login_support.stop(entered.started)
}

pub fn a_unit_killed_at_each_step_of_its_life_ends_the_connection_cleanly_for_each_step_test() -> Nil {
  use <- owned_test.run(120_000)
  // Rows 4 and 5: the unit ends after its burst and before the client does anything, in play
  // after the client moved, and during the camp's countdown.
  let steps = [
    #("after the entry's burst", fn(_) { Nil }),
    #("in play, after a move", after_a_move),
    #("in the camp's countdown", camping),
  ]
  list.each(steps, fn(step) {
    let #(name, act) = step
    let entered = unit_failure_support.entered(time: driven_time.new())
    act(entered)
    unit_failure_support.kill(pid: entered.unit)
    ends_cleanly(entered:, why: "the unit killed " <> name)
  })
}

pub fn a_unit_killed_before_its_left_leaves_the_leave_answered_and_the_camp_finished_test() -> Nil {
  use <- owned_test.run(120_000)
  // Row 8: the host's leave is out and the map holds the `Left` it sends the unit (and, behind
  // it, its answer to the leave); the unit ends before it. The map's answer and the host's
  // watch end both reach the host.
  let gate = late_sends_support.new_gate()
  let arrived = process.new_subject()
  let entered =
    unit_failure_support.entered_on(time: driven_time.new(), maps_reach: fn(_) {
      unit_failure_support.holding_the_left(release: fn() {
        process.send(arrived, Nil)
        late_sends_support.wait_at(gate:)
      })
    })
  late_sends_support.shut(gate:)
  camping(entered:)
  game_client.send_world(game: entered.game, message_id: 0x00C0, body: <<>>)
  open_wait.received(from: arrived, what: "the map to hold the unit's Left")
  unit_failure_support.kill(pid: entered.unit)
  late_sends_support.open(gate:)
  ends_cleanly(entered:, why: "the unit killed before its Left")
}

pub fn a_unit_ended_by_the_map_run_ending_gives_its_last_report_and_the_host_saves_test() -> Nil {
  use <- owned_test.run(120_000)
  // Row 10: the map's run ends; the unit's watch on it ends the unit, which gives its last report
  // in a last message; the host saves with it and tells reason 8.
  let entered = unit_failure_support.entered(time: driven_time.new())
  let settings = entered.started.settings
  let assert [run] =
    supervisor_children.in_start_order(unit_failure_support.named(
      name: settings.world.map_supervisor,
    ))
    as "one run of one map is running"
  unit_failure_support.kill(pid: run)
  ends_cleanly(entered:, why: "the map's run ended")
  assert !process.is_alive(entered.unit) as "the unit ended with its map"
}

pub fn the_host_ending_ends_its_unit_and_frees_the_maps_slot_test() -> Nil {
  use <- owned_test.run(120_000)
  // Row 11: the client of the first player closes; its connection ends, its unit ends with it
  // (the unit's watch on the connection), and the map, which watches the unit, removes the
  // player: the second player is told its unit is gone.
  let TwoEntered(started:, first:, second:, second_have:, ..) =
    game_wire_support.two_players_enter_one_map(time: driven_time.new())
  let units = unit_registry.scope(started.settings.world.units)
  let assert [_, _] = unit_failure_support.members(units:)
    as "two players, two units"
  game_client.close(game: first)
  let #(gone, _) = game_client.next(game: second, have: second_have)
  assert gone.message_id == 0x0355
    as "opcode.0x355: the second player is told the first's unit is gone"
  event_wait.until("the first player's unit to end", fn() {
    list.length(unit_failure_support.members(units:)) == 1
  })
  game_client.close(game: second)
  login_support.stop(started)
}

pub fn a_unit_supervisor_or_maps_or_unit_registry_restart_gives_each_host_reason_8_test() -> Nil {
  use <- owned_test.run(120_000)
  // Row 12: the world subtree restarts after the process that ended (the connections outlive
  // it): the units and the maps end, and the host takes the end of its watch on its unit.
  let rows = [
    #("the unit registry", fn(started: login_support.Started) {
      unit_failure_support.the_unit_registry(started:)
    }),
    #("Maps", fn(started: login_support.Started) {
      unit_failure_support.named(name: started.settings.world.maps)
    }),
    #("the unit supervisor", fn(started: login_support.Started) {
      unit_failure_support.named(name: started.settings.world.unit_supervisor)
    }),
  ]
  list.each(rows, fn(row) {
    let #(name, process_of) = row
    let entered = unit_failure_support.entered(time: driven_time.new())
    unit_failure_support.kill(pid: process_of(entered.started))
    ends_cleanly(entered:, why: name <> " restarted")
  })
}

/// A player whose unit is killed as the map starts it, before the map has answered the join and
/// the host has watched it: what the client was told, the character's row before the play, and
/// the row once the connection saved. The server is stopped.
fn the_unit_dead_at_its_start() -> #(
  unit_failure_support.Ended,
  character_support.PlaceRow,
  character_support.PlaceRow,
) {
  let #(started, game, character) =
    unit_failure_support.playing(
      time: driven_time.new(),
      level: 9,
      dev_commands: False,
      maps_reach: unit_failure_support.starting_the_unit_with(
        after: unit_failure_support.kill_at_once,
      ),
    )
  let early =
    Entered(started:, game:, have: <<>>, character:, unit: process.self())
  let before = unit_failure_support.saved(entered: early)
  let ended = unit_failure_support.ended(game:, have: <<>>)
  let saved =
    unit_failure_support.saved_after(
      entered: early,
      before: before.save_sequence,
    )
  login_support.stop(started)
  #(ended, before, saved)
}

pub fn a_unit_that_dies_in_the_entry_window_gives_the_entry_report_equal_to_the_final_one_test() -> Nil {
  use <- owned_test.run(120_000)
  // Row 3 (D11): the unit ends after it starts and before the host has watched it, so no last
  // message is sent and the host's loss of the unit saves the report the entry made. It is equal
  // to the final report of a unit that was begun and whose map then ended, since nothing
  // happened between.
  let #(ended, before, entry_report) = the_unit_dead_at_its_start()
  assert ended.reason == LostUserServer as "the client is told reason 8"
  // The same entry, begun, and its map ended.
  let entered = unit_failure_support.entered(time: driven_time.new())
  let settings = entered.started.settings
  let assert [run] =
    supervisor_children.in_start_order(unit_failure_support.named(
      name: settings.world.map_supervisor,
    ))
    as "one run of one map is running"
  unit_failure_support.kill(pid: run)
  let _ = unit_failure_support.ended(game: entered.game, have: <<>>)
  let final_report =
    unit_failure_support.saved_after(entered:, before: before.save_sequence)
  assert entry_report.world_id == final_report.world_id
    && entry_report.world_zone_id == final_report.world_zone_id
    && entry_report.position == final_report.position
    && entry_report.rotation == final_report.rotation
    && entry_report.health == final_report.health
    as "the entry report equals the final one"
  login_support.stop(entered.started)
}

pub fn a_character_frame_before_the_first_entered_is_written_after_it_in_a_whole_server_entry_test() -> Nil {
  use <- owned_test.run(120_000)
  // T21: the unit is held until the host has told it to begin, so the character's frames of the
  // entry (the zone channel's 0x1DA and 0x1BC) are ready before the unit's `Entered`. The client
  // reads the order a unit that was quick gives: the burst, then the zone channel.
  let #(started, game, _) =
    unit_failure_support.playing(
      time: driven_time.new(),
      level: 1,
      dev_commands: False,
      maps_reach: unit_failure_support.starting_the_unit_with(
        after: unit_failure_support.suspend,
      ),
    )
  let unit = unit_failure_support.the_unit(started:)
  event_wait.until("the host's Begin to wait in the held unit's mailbox", fn() {
    mailbox_support.queued(unit) > 0
  })
  unit_failure_support.resume(pid: unit)
  let #(burst, _) = game_client.read_entry_kept(game:, have: <<>>)
  assert cast_support.ids(frames: burst) == game_client.world_entry_ids
    as "the unit's burst, then the character's 0x1DA and 0x1BC, as when the unit is quick"
  game_client.close(game:)
  login_support.stop(started)
}

pub fn a_unit_that_ends_before_the_hosts_watch_opens_ends_the_connection_with_the_entry_report_test() -> Nil {
  use <- owned_test.run(120_000)
  // The unit has ended when the host takes the map's answer: the host's watch on it finds no
  // process and is taken as ended before anything in its mailbox (`step/watch`), and the unit,
  // which had not begun, sent no last message. The connection ends with reason 8, written once,
  // after saving the report the entry made.
  let #(ended, before, saved) = the_unit_dead_at_its_start()
  assert ended.reason == LostUserServer
    && unit_failure_support.notices_in(frames: ended.frames) == 1
    as "the client is told reason 8 once"
  assert saved.position == before.position && saved.world_id == before.world_id
    as "the place saved is the entry's"
}

pub fn a_sessions_restart_leaves_the_units_timers_running_and_holds_a_departure_test() -> Nil {
  use <- owned_test.run(120_000)
  // Row 13 (R11): Sessions restarts while the player is in the world. The host pauses its
  // character and claims the account again; the unit, a process of its own that watches only its
  // map and the host, goes on with its timers and is not ended. The unit's departure that the
  // paused character bounces and the unit sends again until the resume is
  // `unit_process_test`'s departure row; here the connection, which asks again as it did,
  // answers the client's next ping after the claim, with the same unit.
  let time = driven_time.new()
  let entered = unit_failure_support.entered(time:)
  let Entered(started:, game:, have:, unit:, ..) = entered
  let sessions = unit_failure_support.named(name: started.settings.sessions)
  unit_failure_support.kill(pid: sessions)
  // The host takes the end of its watch on Sessions as its own input, so its claim timer is
  // started when it has taken it; the clock moves on only then.
  let assert [connection] =
    ask_support.connections_of(started.settings.game.listener)
    as "one connection is open"
  event_wait.until("the host to start its claim timer", fn() {
    list.contains(
      driven_time.pending_of(time:, owner: connection),
      game_link.claim_timer,
    )
  })
  // A claim that finds the restarted Sessions not yet running starts its timer again, so the clock
  // moves through ten waits.
  driven_time.advance(time:, ms: 10 * game_link.claim_wait_ms)
  game_client.send_ping(game:, number: 1)
  let #(frames, _) = game_client.read_until_pong(game:, have:, number: 1)
  assert unit_failure_support.notices_in(frames:) == 0
    as "the client is told nothing of the restart"
  assert process.is_alive(unit)
    && unit_failure_support.the_unit(started:) == unit
    as "the unit is the same process and runs on"
  game_client.close(game:)
  login_support.stop(started)
}

/// The 0x7EA's vendor of the starting zone, Supplier Ingavak (Creature2 28739), and the stimpack
/// he sells (Item2 14838), as `game_wire_item_test` buys them.
const ingavak_creature = 28_739

/// The Exile faction (167), to whom Ingavak's faction 171 is friendly (Faction2Relationship 771).
const exile_faction = 167

pub fn a_unit_timer_is_taken_while_the_character_asks_the_store_test() -> Nil {
  use <- owned_test.run(120_000)
  use tables <- game_wire_support.on_rows_without_paralytic_surges_recharge()
  // T6, first half: the character's buy is asked of the store, which is held on the character's
  // row, so the connection takes no input. The unit, its own process, takes its regeneration tick
  // meanwhile (the player is below its health, alive and out of combat) and its frame is in the
  // connection's mailbox before the answer: the client's frames wait there as `connection/shell`
  // holds mail during an ask, and are written when the buy is answered.
  let time = driven_time.new()
  let vendors =
    vendor_support.stocking_items(
      creature_ids: [ingavak_creature],
      items: vendor_support.ingavaks_items,
    )
  let started =
    login_support.start_with(time:, change: fn(settings) {
      server.Settings(
        ..settings,
        game: server.Served(
          ..settings.game,
          settings: connection_state.Settings(
            ..settings.game.settings,
            tables:,
            vendors:,
          ),
        ),
        world: server.World(
          ..settings.world,
          spawns: spawn_support.key_in(
            world_id: 1387,
            spawns: [
              game_wire_support.supplier_ingavak(vendors:, ahead: False),
            ],
            respawn_ms: 1000,
          ),
        ),
      )
    })
  let pool = pog.named_connection(started.settings.pool.pool_name)
  let #(game, character) =
    game_wire_support.new_player_at_level(
      started:,
      number: 1,
      character_name: "Zed Qu",
      class_id: 4,
      level: 1,
    )
  let assert Ok(_) =
    pog.query(
      "update character set faction_id = $2, health = 10 where character_id = $1",
    )
    |> pog.parameter(pog.int(character))
    |> pog.parameter(pog.int(exile_faction))
    |> pog.execute(pool)
    as "the character is of the faction Ingavak is friendly to, hurt"
  let assert Ok(_) =
    pog.query(
      "insert into character_currency (character_id, currency_type_id, amount) values ($1, 1, 1000)",
    )
    |> pog.parameter(pog.int(character))
    |> pog.execute(pool)
    as "the character holds credits"
  game_wire_support.send_play(game:, character_id: character)
  let #(entry, have) =
    game_client.read_until(game:, have: <<>>, found: fn(frames) {
      list.any(frames, fn(frame) { frame.message_id == 0x01BC })
      && list.length(game_client.creatures_created_in(frames:)) >= 1
    })
  let assert Ok(vendor) =
    list.find(game_client.creatures_created_in(frames: entry), fn(unit) {
      unit.creature_id == ingavak_creature
    })
    as "Supplier Ingavak is in sight"
  let #(window, have) =
    item_bot.open_vendor(game:, have:, unit_id: vendor.unit_id)
  let assert [row, ..] = window.items as "the window shows what he sells"
  let assert [connection] =
    ask_support.connections_of(started.settings.game.listener)
    as "one connection is open"
  // The hold and the count of waiting statements run on a pool of the test's own, so the
  // server's pool keeps its connections for the buy.
  let assert Ok(holders) =
    pog.start(
      pog.Config(
        ..started.settings.pool,
        pool_name: process.new_name("holders"),
        pool_size: 2,
      ),
    )
    as "a pool of its own started"
  process.unlink(holders.pid)
  let holder = holders.data
  let release = load_wait_lock.hold(pool: holder, character_ids: [character])
  item_bot.send_buy(game:, unique_id: row.unique_id, quantity: 1)
  event_wait.until("the buy's statement to wait for the row lock", fn() {
    load_wait_lock.waiting(pool: holder) >= 1
  })
  driven_time.advance_while_one_participant_waits(
    time:,
    held: connection,
    ms: 10_000,
  )
  assert string.contains(mailbox_support.waiting(connection), "wrote")
    as "the unit took its regeneration tick while the store was held and its frame waits in the connection's mailbox"
  release()
  let #(answered, _) =
    game_client.read_until(game:, have:, found: fn(frames) {
      list.any(frames, fn(frame) { frame.message_id == 0x0919 })
    })
  assert item_bot.answer_in(frames: answered).refused == []
    as "the buy is answered once the store is released"
  game_client.close(game:)
  login_support.stop(started)
}
