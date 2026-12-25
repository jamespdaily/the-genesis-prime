//// A client that floods the game server after a kill, on the real tree: the connection ends
//// by the rate, and the rows the kill changed (the experience and the quest's progress) are in
//// the store once it has ended, because the end saves them before the process stops.
//// Expected values come from these places.
//// - The kill of the planted Beast (Creature2 73464) gives experience (the 0x01AC of
////   `game_wire_item_test`) and counts the type 2 objective 21286, index 0 of quest 10518
////   (`QuestObjective 21286`, creature 73464, count 1), whose row then holds progress 1 at
////   index 0.
//// - The rate is the game rule's bucket (`client_connection.charge`): a client past it is
////   ended, and the ping (opcode.0x0) is the cheapest frame to send past it.
//// - Both the experience and the quest rows are written by the place save of the end, and
////   by nothing else in this test: the save period is far beyond the driven clock.

import bots/fight_bot
import bots/game_client
import genesis_prime/connection/state as connection_state
import genesis_prime/platform/client_connection
import genesis_prime/platform/socket/frame
import genesis_prime/root/server
import gleam/bit_array
import gleam/dynamic/decode
import gleam/erlang/process
import gleam/int
import gleam/list
import mug
import pog
import root/ask_support
import shared/creature/spawn_support
import support/driven_time
import support/fixture_tables
import support/game_wire_support.{
  beast_place, new_player_at_level, press_until_dead_reading, send_play,
  without_paralytic_surges_recharge,
}
import support/login_support
import tools/owned_test

/// What the rate lets a client send at once, and the pings the client sends beyond it.
const burst = 400

const pings_sent = 600

/// The character's experience (-1 where the row holds none) and the progress of quest 10518
/// (an empty list where the row is not there).
fn rows(
  pool pool: pog.Connection,
  character_id character_id: Int,
) -> #(Int, List(Int)) {
  let assert Ok(returned) =
    pog.query(
      "select coalesce(experience, -1), coalesce((select progress::int[] from character_quest where character_id = $1 and quest_id = 10518), '{}'::int[]) from character where character_id = $1",
    )
    |> pog.parameter(pog.int(character_id))
    |> pog.returning({
      use experience <- decode.field(0, decode.int)
      use progress <- decode.field(1, decode.list(decode.int))
      decode.success(#(experience, progress))
    })
    |> pog.execute(pool)
    as "the rows read"
  let assert [rows] = returned.rows as "the character has one row"
  rows
}

// Whole server: a client that floods after a kill is ended by the game listener's rate and its experience and quest rows are saved before the process stops, across the connection's end and the store
pub fn a_client_that_floods_after_a_kill_leaves_its_experience_and_quest_rows_in_the_store_test() -> Nil {
  use <- owned_test.run(60_000)
  use tables <- fixture_tables.changes(edits: [
    without_paralytic_surges_recharge,
  ])
  let time = driven_time.new()
  let assert Ok(rate) =
    client_connection.bucket(burst:, per_second: 1, longest_wait_ms: 0)
    as "a bucket of 400 at 1 a second with no wait to hold"
  let started =
    login_support.start_with(time:, change: fn(settings) {
      server.Settings(
        ..settings,
        game: server.Served(
          ..settings.game,
          settings: connection_state.Settings(
            ..settings.game.settings,
            tables:,
            rate:,
          ),
        ),
        world: server.World(
          ..settings.world,
          spawns: spawn_support.key_in(
            world_id: 1387,
            spawns: [
              spawn_support.beast_without_deflect_at(
                number: 1,
                place: beast_place(x: 1.5, z: 0.5),
              ),
            ],
            respawn_ms: 1000,
          ),
        ),
      )
    })
  let pool = pog.named_connection(started.settings.pool.pool_name)
  let #(game, character_id) =
    new_player_at_level(
      started:,
      number: 1,
      character_name: "Zed Qu",
      class_id: 4,
      level: 1,
    )
  let assert Ok(_) =
    pog.query(
      "insert into character_quest (character_id, quest_id, state, completed_at, placeholder_objective_id, tracked, done_mask, progress, quest_ms_left, objective_ms_left, kill_mask, used_objective, used_spawn) values ($1, 10518, 1, null, 0, false, 0, '{0,0,0,0,0,0}', 0, '{0,0,0,0,0,0}', '{0,0,0,0,0,0}', '{}', '{}')",
    )
    |> pog.parameter(pog.int(character_id))
    |> pog.execute(pool)
    as "quest 10518 is accepted with no objective done"
  let before = rows(pool:, character_id:)
  send_play(game:, character_id:)
  let #(entry, have) =
    game_client.read_until(game:, have: <<>>, found: fn(frames) {
      game_client.entry_ended(frames)
      && list.length(game_client.creatures_created_in(frames:)) >= 1
    })
  let assert [beast] = game_client.creatures_created_in(frames: entry)
    as "the Beast is in sight"
  let own = game_client.unit_create_player_in(frames: entry)
  let own_place = game_client.placed_at(unit: own)
  game_client.face(
    game:,
    yaw: game_client.yaw_toward(from: #(own_place.0, own_place.2), target: #(
      1.5,
      0.5,
    )),
    clock: 100,
  )
  let #(have, _, fight) =
    press_until_dead_reading(
      time:,
      game:,
      have:,
      bag_index: 2,
      cast_ms: fight_bot.paralytic_surge_cast_ms,
      lingers_ms: fight_bot.paralytic_surge_lingers_ms,
      beast: beast.unit_id,
      cast_id: 1,
    )
  let experienced = fn(frames: List(frame.Frame)) {
    list.any(frames, fn(frame) { frame.message_id == 0x01AC })
  }
  let _have = case experienced(fight) {
    True -> have
    False -> {
      let #(_, have) = game_client.read_until(game:, have:, found: experienced)
      have
    }
  }
  let assert [connection] =
    ask_support.connections_of(started.settings.game.listener)
    as "the game listener holds the one connection"
  let ending = process.monitor(connection)
  // One write, so no ping is sent after the rate has closed the connection.
  let pings =
    int.range(from: 0, to: pings_sent, with: [], run: fn(pings, number) {
      let assert Ok(ping) = frame.encode(0x0000, <<{ number % 20 }:size(8)>>)
        as "a ping frames"
      [ping, ..pings]
    })
  assert mug.send(game.socket, bit_array.concat(pings)) == Ok(Nil)
    as "the flood is sent"
  let _reason =
    ask_support.ended(
      watched: ending,
      what: "the connection to end by the rate after the flood",
    )
  let after = rows(pool:, character_id:)
  assert after.0 > before.0
    as "the experience of the kill is in the row: the rate's end saved it before the process stopped"
  assert after.1 == [1, 0, 0, 0, 0, 0]
    as "quest 10518's objective 0 counted the kill and the row holds it"
  login_support.stop(started)
}
