//// A server stop while a connection waits on the store's worker for the save of a character,
//// on the real tree: the connection keeps waiting for the worker's answer (the stop's budget,
//// `send_deadline_ms` before the kill), so the place the client last sent is in the row once
//// the lock the save waits for is released. Expected values come from these places.
//// - The place the client last sent is the one the end saves: a move (0x0637) is held by the
////   unit, and the row holds it only after a save (`character_support.place_row`).
//// - The first save of a connection is number 1 (`save_sequence`).
//// - The camp is the client's 0xBF answered by 0x92, then 0xC0 (`game_client.camp_and_play`):
////   the connection saves, asks the map to take the player out, and ends.
//// - The turn-in of quest 10520 gives experience 1055, which is level 2 (`XpPerLevel` row 2
////   starts at 655), and marks the quest Completed (state 3), as the rows of
////   `game_connection_quest_turn_in_test` hold.
//// - The periodic save is the save timer's, `place_save.save_period_ms` after the entry.
//// The save is held by a lock on the character table, taken by a connection of a pool of the
//// test's own, so the stop comes exactly while the save waits (`stop_save_support`). The
//// clocks are driven: a deadline of the budget is on the node's clock, which the driven clock
//// leaves alone, and the test settings put it beyond the test (`login_support.settings`);
//// the bound itself is in `game_wire_stop_bound_test`.

import bots/game_client
import character/quest/quest_turn_in_support
import genesis_prime/character/vendor/vendor
import genesis_prime/data/message/quest_turn_in
import genesis_prime/root/server
import genesis_prime/shared/creature/spawn
import genesis_prime/shared/player/place_save
import gleam/dynamic/decode
import gleam/erlang/process
import gleam/list
import pog
import root/ask_support
import shared/creature/spawn_support
import support/character_support
import support/driven_time
import support/game_wire_support
import support/login_support
import support/stop_save_support.{Player}
import support/table_lock_support
import tools/owned_test

/// The row of Dorian Walker (Creature2 74812), the receiver of quest 10520, as the world
/// database holds it for a spawn: his display row 25510 has the hit radius 1.1 the
/// turn-in's reach counts from.
fn dorian_walker_row() -> spawn.Row {
  spawn.Row(
    ..spawn_support.beast_row(number: 74_812),
    creature_id: 74_812,
    display_info_id: 25_510,
    outfit_info_id: 0,
    faction_id: 171,
    base_faction_id: 171,
  )
}

// ---- 8. the end save of a closed connection ----

// Whole server: a server stop while a store worker holds a character's save is a stop flow across the supervisor's exit, the connection's wait, the character and the store; no layer below shows the exit taken while the connection waits
pub fn a_stop_while_the_end_save_waits_saves_the_place_test() -> Nil {
  use <- owned_test.run(60_000)
  let time = driven_time.new()
  let started = login_support.start(time:)
  let player =
    stop_save_support.in_the_world(started:, number: 1, name: "Zed Qu")
    |> stop_save_support.moved(time:)
  let locks = stop_save_support.lock_pool(started)
  let lock = table_lock_support.lock_table(pool: locks, table: "character")
  game_client.close(game: player.game)
  stop_save_support.await_waiting(
    pool: locks,
    statements: 1,
    what: "the end save of the closed connection waits for the character table's lock",
  )
  stop_save_support.stop_then_release(started:, lock:)
  let saved =
    character_support.place_row(pool: locks, character_id: player.character_id)
  assert saved.position == stop_save_support.moved_to
    && saved.rotation == stop_save_support.turned_to
    as "the place the client last sent is saved, though the stop came while the end save waited"
  assert saved.save_sequence == 1
    as "the end save is the connection's first save"
}

// ---- 9. the camp's save ----

// Whole server: a server stop while a store worker holds a character's save is a stop flow across the supervisor's exit, the connection's wait, the character and the store; no layer below shows the exit taken while the connection waits
pub fn a_stop_while_a_camp_save_waits_saves_the_place_and_ends_cleanly_test() -> Nil {
  use <- owned_test.run(60_000)
  let time = driven_time.new()
  let started = login_support.start(time:)
  let player =
    stop_save_support.in_the_world(started:, number: 1, name: "Zed Qu")
    |> stop_save_support.moved(time:)
  let assert [connection] =
    ask_support.connections_of(started.settings.game.listener)
    as "the game listener holds the one connection"
  game_client.send_world(game: player.game, message_id: 0x00BF, body: <<1>>)
  let #(_camping, _have) =
    game_client.read_message(
      game: player.game,
      have: player.have,
      message_id: 0x0092,
    )
  let locks = stop_save_support.lock_pool(started)
  let lock = table_lock_support.lock_table(pool: locks, table: "character")
  game_client.send_world(game: player.game, message_id: 0x00C0, body: <<>>)
  stop_save_support.await_waiting(
    pool: locks,
    statements: 1,
    what: "the camp's save waits for the character table's lock",
  )
  let ending = process.monitor(connection)
  stop_save_support.stop_then_release(started:, lock:)
  let reason =
    ask_support.ended(watched: ending, what: "the camped connection to end")
  assert reason != process.Killed
    as "the connection ends by itself once the camp's save is answered, before the supervisor's kill"
  let saved =
    character_support.place_row(pool: locks, character_id: player.character_id)
  assert saved.position == stop_save_support.moved_to
    && saved.rotation == stop_save_support.turned_to
    as "the place the client last sent is saved by the camp, though the stop came while its save waited"
  assert saved.save_sequence == 1 as "the camp's save is the connection's first"
}

// ---- 11. a turn-in's write ----

/// The Achieved row of quest 10520 (state 2, its five objectives done), as the log saves one.
fn the_quest_is_achieved(
  pool pool: pog.Connection,
  character_id character_id: Int,
) -> Nil {
  let assert Ok(_) =
    pog.query(
      "insert into character_quest (character_id, quest_id, state, completed_at, placeholder_objective_id, tracked, done_mask, progress, quest_ms_left, objective_ms_left, kill_mask, used_objective, used_spawn) values ($1, 10520, 2, null, 0, false, 31, '{1,1,1,1,1}', 0, '{0,0,0,0,0}', '{0,0,0,0,0,0}', '{}', '{}')",
    )
    |> pog.parameter(pog.int(character_id))
    |> pog.execute(pool)
    as "the quest row is inserted"
  Nil
}

/// What the character's rows hold of the turn-in: the quest's state (3 Completed), the
/// experience (-1 where the row holds none yet, as a new character's does) and the level.
fn turn_in_rows(
  pool pool: pog.Connection,
  character_id character_id: Int,
) -> #(Int, Int, Int) {
  let assert Ok(returned) =
    pog.query(
      "select (select state::int from character_quest where character_id = $1 and quest_id = 10520), coalesce(experience, -1), level from character where character_id = $1",
    )
    |> pog.parameter(pog.int(character_id))
    |> pog.returning({
      use state <- decode.field(0, decode.int)
      use experience <- decode.field(1, decode.int)
      use level <- decode.field(2, decode.int)
      decode.success(#(state, experience, level))
    })
    |> pog.execute(pool)
    as "the rows read"
  let assert [rows] = returned.rows as "the character has one row"
  rows
}

// Whole server: a server stop while a store worker holds a character's save is a stop flow across the supervisor's exit, the connection's wait, the character and the store; no layer below shows the exit taken while the connection waits
pub fn a_stop_while_a_turn_in_waits_keeps_the_turn_in_test() -> Nil {
  use <- owned_test.run(60_000)
  // Dorian Walker stands 1.0 from the edge of where the player enters, and the player steps
  // two units, so he stays within the reach of a turn-in; the player is an Exile (faction 167), to whom his faction 171 is friendly.
  let time = driven_time.new()
  let dorian =
    game_wire_support.beside_the_player(
      row: dorian_walker_row(),
      vendors: vendor.none(),
      edge_gap: 1.0,
      ahead: False,
    )
  let started =
    login_support.start_with(time:, change: fn(settings) {
      server.Settings(
        ..settings,
        world: server.World(
          ..settings.world,
          spawns: spawn_support.key_in(
            world_id: 1387,
            spawns: [dorian],
            respawn_ms: 1000,
          ),
        ),
      )
    })
  let locks = stop_save_support.lock_pool(started)
  let #(game, character_id) =
    game_wire_support.new_player_at_level(
      started:,
      number: 1,
      character_name: "Zed Qu",
      class_id: 4,
      level: 1,
    )
  let assert Ok(_) =
    pog.query("update character set faction_id = 167 where character_id = $1")
    |> pog.parameter(pog.int(character_id))
    |> pog.execute(locks)
    as "the character is of the faction Dorian Walker is friendly to"
  the_quest_is_achieved(pool: locks, character_id:)
  game_wire_support.send_play(game:, character_id:)
  let #(_entry, have) =
    game_client.read_until(game:, have: <<>>, found: fn(frames) {
      game_client.entry_ended(frames)
      && list.any(game_client.creatures_created_in(frames:), fn(unit) {
        unit.creature_id == 74_812
      })
    })
  let player =
    stop_save_support.stepped(Player(game:, character_id:, have:), time:)
  let lock = table_lock_support.lock_table(pool: locks, table: "character")
  game_client.send_world(
    game:,
    message_id: quest_turn_in.message_id,
    body: quest_turn_in_support.body(scene: quest_turn_in_support.scene(
      quest_id: 10_520,
    )),
  )
  stop_save_support.await_waiting(
    pool: locks,
    statements: 1,
    what: "the turn-in's write waits for the character table's lock",
  )
  stop_save_support.stop_then_release(started:, lock:)
  assert turn_in_rows(pool: locks, character_id: player.character_id)
    == #(3, 1055, 2)
    as "the quest is Completed and its experience is paid, in the one write the stop did not cut"
  let saved =
    character_support.place_row(pool: locks, character_id: player.character_id)
  assert saved.position == stop_save_support.stepped_to
    as "the stop's own end save follows the turn-in, so the place the client last sent is saved"
}

// ---- 12. the periodic save ----

// Whole server: a server stop while a store worker holds a character's save is a stop flow across the supervisor's exit, the connection's wait, the character and the store; no layer below shows the exit taken while the connection waits
/// The periodic save is waited for by the same wait as the other saves (`asking.wait`), shown
/// by the tests above; this test holds what is particular to its kind, and it passes before the
/// wait outlasts the exit too: an exit that ended the wait leaves the periodic save to
/// `WaitsForTheStop` (`character_rule.ended_without_a_save`), and the stop's own end save, asked
/// after it, writes the place the client last sent, so the row holds that place either way.
/// It stays listed because that outcome is what the stop owes
/// this kind of save, and a connection that kept the periodic save's wait but dropped the end
/// save, or never ended, fails it.
pub fn a_stop_while_a_periodic_save_waits_saves_the_place_test() -> Nil {
  use <- owned_test.run(60_000)
  let time = driven_time.new()
  let started = login_support.start(time:)
  let player =
    stop_save_support.in_the_world(started:, number: 1, name: "Zed Qu")
    |> stop_save_support.moved(time:)
  let locks = stop_save_support.lock_pool(started)
  let lock = table_lock_support.lock_table(pool: locks, table: "character")
  // The clock's barrier waits for the connection to take a system message, which it takes only
  // after the save's answer, so the advance runs in a process of its own and the test goes on
  // once the save waits for the lock.
  let _advancing =
    process.spawn(fn() {
      driven_time.advance(time:, ms: place_save.save_period_ms)
    })
  stop_save_support.await_waiting(
    pool: locks,
    statements: 1,
    what: "the periodic save waits for the character table's lock",
  )
  stop_save_support.stop_then_release(started:, lock:)
  let saved =
    character_support.place_row(pool: locks, character_id: player.character_id)
  assert saved.position == stop_save_support.moved_to
    && saved.rotation == stop_save_support.turned_to
    as "the place the client last sent is saved, though the stop came while the periodic save waited"
}
