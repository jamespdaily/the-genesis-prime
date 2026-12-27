//// An owner closes its home around a visitor on the whole server, over two real sockets and a
//// real database: the owner's connection saves the level and tells the visitor's, which reads
//// the home again and goes to its own plot. Expected values come from these places.
//// - `opcode.0xc9`: 0x00C9 carries the level an owner sets, and names no residence.
//// - `opcode.0x536`, `HousingLib.HousingResult.visit`: 26 is "Visit Failed: <name> residence
////   is private.", with the owner's name.
//// - `opcode.0x4df`: the residence record names whose home the client is shown.
//// Every wait is for bytes the server writes, with a deadline a passing test never reaches.

import bots/bot_frames
import bots/game_client
import character/world_entry_support
import genesis_prime/data/message/housing_result
import genesis_prime/data/message/residence_privacy_level
import genesis_prime/data/message/residence_privacy_request.{
  ResidencePrivacyRequest,
}
import genesis_prime/data/message/visit_home_request
import gleam/list
import pog
import support/character_tables
import support/driven_time
import support/game_wire_support.{await_settled, send_play}
import support/login_support
import support/visit_support
import tools/owned_test

// Whole server: two clients, their maps and the store; the owner's save, the tell between the two connections, the visitor's read and its map change home
pub fn a_visitor_of_a_home_its_owner_closes_is_sent_home_test() -> Nil {
  use <- owned_test.run(60_000)
  let time = driven_time.new()
  let started =
    game_wire_support.world_on(
      folder: "test/fixture/world_data_home",
      tables: character_tables.shared(),
      time:,
      tutorial: False,
    )
  let pool = pog.named_connection(started.settings.pool.pool_name)
  let #(owner, owner_character, owners_home) =
    game_wire_support.on_its_plot(started:, pool:, number: 1, name: "Bea Owner")
  let #(visitor, visiting_character, own_home) =
    game_wire_support.on_its_plot(started:, pool:, number: 2, name: "Zed Qu")
  send_play(game: owner, character_id: owner_character)
  let #(_, _) =
    await_settled(
      time:,
      game: owner,
      have: <<>>,
      what: "the owner's entry",
      found: game_client.entry_ended,
    )
  send_play(game: visitor, character_id: visiting_character)
  let #(_, have) =
    await_settled(
      time:,
      game: visitor,
      have: <<>>,
      what: "the visitor's entry",
      found: game_client.entry_ended,
    )
  let assert Ok(visit) =
    visit_home_request.encode(visit_support.naming("Bea Owner"))
  game_client.send_world(
    game: visitor,
    message_id: visit_home_request.message_id,
    body: visit,
  )
  let #(_, have) =
    await_settled(
      time:,
      game: visitor,
      have:,
      what: "the entry onto the owner's plot",
      found: game_client.entry_ended,
    )
  // The arrival read's timer is due at once.
  driven_time.advance(time:, ms: 1)
  let #(_, have) =
    await_settled(
      time:,
      game: visitor,
      have:,
      what: "the owner's home",
      found: fn(frames) {
        list.contains(game_wire_support.residences_of(frames:), owners_home)
      },
    )

  let assert Ok(closed) =
    residence_privacy_request.encode(ResidencePrivacyRequest(
      level: residence_privacy_level.Private,
    ))
  game_client.send_world(
    game: owner,
    message_id: residence_privacy_request.message_id,
    body: closed,
  )
  let #(_, _) =
    await_settled(
      time:,
      game: owner,
      have: <<>>,
      what: "the owner's home shown as closed",
      found: fn(frames) { world_entry_support.privacy_bits_of(frames:) != [] },
    )
  // The delay that gathers an owner's changes.
  driven_time.advance(time:, ms: 500)
  let #(back, _) =
    await_settled(
      time:,
      game: visitor,
      have:,
      what: "the visitor on its own plot",
      found: fn(frames) {
        list.contains(game_wire_support.residences_of(frames:), own_home)
      },
    )
  assert list.map(
      bot_frames.decoded(back, housing_result.message_id, housing_result.decode),
      fn(result) { #(result.result, result.name) },
    )
    == [#(26, "Bea Owner")]
  game_client.close(game: owner)
  game_client.close(game: visitor)
  login_support.stop(started)
}
