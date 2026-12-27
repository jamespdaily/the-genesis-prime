//// A map change on the whole server with a client message in it: a dead player's Holocrypt over
//// real sockets and a real database. Expected values come from these places.
//// - `opcode.0x15a`: the client's choice of the Holocrypt, choice 2.
//// - `opcode.0x1ad`: the client's vacuum of its loot, which the unit forwards to the character.
//// - `opcode.0xad`: the map change is the client's world change.
//// - `opcode.0x597` and `opcode.0x599`: a lookup of a character and its answer.
//// The order is made, not waited for: the map is suspended while the connection asks it to take
//// the player out, so the client's message is in the connection's mailbox before the unit, which
//// the map tells, can end.

import bots/game_client
import genesis_prime/data/message/character_info_request
import genesis_prime/data/message/enter_world
import genesis_prime/map/registry as world_map_registry
import genesis_prime/platform/address/map_id.{MapId}
import gleam/dynamic/decode
import gleam/erlang/atom
import gleam/string
import pog
import root/ask_support
import support/character_info_support as info_support
import support/driven_time
import support/event_wait
import support/game_wire_support.{read_settled, send_play}
import support/login_support
import support/mailbox_support
import tools/open_wait
import tools/owned_test

// Whole server: the message is lost only with the real mailboxes of the connection, the unit and the map
pub fn a_client_message_during_a_map_change_does_not_stop_the_next_test() -> Nil {
  use <- owned_test.run(60_000)
  let time = driven_time.new()
  let #(started, _, _) = game_wire_support.start(time:)
  let #(game, character) =
    game_wire_support.new_player(started:, number: 2, character_name: "Zed Qu")
  let pool = pog.named_connection(started.settings.pool.pool_name)
  // Saved dead, so the entry is a dead player's with no fight.
  let assert Ok(pog.Returned(rows: [world_id], ..)) =
    pog.query(
      "update character set health = 0 where character_id = $1 returning world_id",
    )
    |> pog.parameter(pog.int(character))
    |> pog.returning(decode.at([0], decode.int))
    |> pog.execute(pool)
    as "the character is saved dead"
  send_play(game:, character_id: character)
  let #(entry, have) =
    game_client.read_until(game:, have: <<>>, found: game_client.entry_ended)
  let #(_, have) = read_settled(time:, game:, have:)
  let unit_id = game_client.unit_create_player_in(frames: entry).unit_id
  let assert Ok(map) =
    open_wait.named("Maps to answer the find", fn() {
      world_map_registry.find_or_start(
        started.settings.world.maps,
        MapId(world_id:, instance: 0),
        deadline_ms: ask_support.deadline_far_beyond_the_tests_deadline(),
      )
    })
    as "the player's map runs"
  let assert [connection] =
    ask_support.connections_of(started.settings.game.listener)
    as "the game listener holds the one connection"

  assert ask_support.suspend_process(map.pid)
  game_client.choose_resurrection(game:, unit_id:, choice: 2)
  event_wait.until("the connection asks the map to take the player out", fn() {
    string.contains(mailbox_support.waiting(map.pid), "{leave,")
  })
  game_client.loot_vacuum(game:)
  event_wait.until("the client's message waits for the connection", fn() {
    mailbox_support.tagged(connection, atom.create("tcp")) == 1
  })
  assert ask_support.resume_process(map.pid)

  let #(_, have) =
    game_client.read_until(game:, have:, found: fn(frames) {
      game_wire_support.of_id(frames, enter_world.message_id) != []
    })
  game_client.send_world(
    game:,
    message_id: character_info_request.message_id,
    body: info_support.body_of(request: info_support.request(
      kind: 1,
      realm: started.settings.game.settings().realm_id,
      character_id: character,
    )),
  )
  // A connection that waits on the lost message answers nothing more, and the test waits here
  // until its deadline.
  let #(answered, _) =
    game_client.read_until(game:, have:, found: fn(frames) {
      info_support.answers_in(frames:) != []
    })
  let assert [_] = info_support.answers_in(frames: answered)
    as "the client's next message is answered, once"
  game_client.close(game:)
  login_support.stop(started)
}
