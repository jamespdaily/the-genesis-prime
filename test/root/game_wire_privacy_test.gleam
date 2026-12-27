//// Who may enter a home and the random homes on the whole server, over two real sockets and a
//// real database: an owner makes its home private, a second player reads a list without it and
//// is refused a visit by name, the owner makes it public, and the second player finds it listed
//// and visits it by the listed identity. Expected values come from these places.
//// - `opcode.0xc9`, `opcode.0x10e`: the level, and the bits the owner is shown it as.
//// - `opcode.0x52d`, `opcode.0x527`: the ask of the list and the list.
//// - `opcode.0x531`: a visit of a listed home sends the entry's identity.
//// - `HousingLib.HousingResult.visit`: 26 is "residence is private".
//// Every wait is for bytes the server writes, with a deadline a passing test never reaches.

import bots/bot_frames
import bots/game_client.{type Game}
import character/world_entry_support
import genesis_prime/data/message/housing_basics
import genesis_prime/data/message/housing_residences
import genesis_prime/data/message/housing_result
import genesis_prime/data/message/random_home.{type RandomHome}
import genesis_prime/data/message/random_homes
import genesis_prime/data/message/random_homes_request.{RandomHomesRequest}
import genesis_prime/data/message/residence_privacy_level.{
  type ResidencePrivacyLevel, Private, Public,
}
import genesis_prime/data/message/residence_privacy_request.{
  ResidencePrivacyRequest,
}
import genesis_prime/data/message/visit_home_request.{VisitHomeRequest}
import genesis_prime/data/world/start_place
import genesis_prime/platform/socket/frame.{type Frame}
import gleam/list
import pog
import support/character_support
import support/character_tables
import support/driven_time
import support/game_wire_support.{await_settled, send_play}
import support/login_support
import support/visit_support
import tools/owned_test

/// A new player of the server saved on its own plot, holding a residence: the connection, the
/// character and the residence id.
fn on_its_plot(
  started started: login_support.Started,
  pool pool: pog.Connection,
  number number: Int,
  name name: String,
) -> #(Game, Int, Int) {
  let #(game, character) =
    game_wire_support.new_player_at_level(
      started:,
      number:,
      character_name: name,
      class_id: 4,
      level: 14,
    )
  let plot = world_entry_support.skyplot_place()
  character_support.move_to(
    pool:,
    character_id: character,
    world_id: start_place.world_id(plot),
    world_zone_id: start_place.world_zone_id(plot),
    position: game_wire_support.skyplot_entry,
  )
  let residence_id =
    character_support.give_residence(
      pool:,
      character_id: character,
      housing_property_info_id: 35,
    )
  #(game, character, residence_id)
}

fn level_body(level: ResidencePrivacyLevel) -> BitArray {
  let assert Ok(body) =
    residence_privacy_request.encode(ResidencePrivacyRequest(level:))
  body
}

fn bits_in(frames: List(Frame)) -> List(Int) {
  bot_frames.decoded(frames, housing_basics.message_id, housing_basics.decode)
  |> list.map(fn(basics) { basics.privacy })
}

fn lists_in(frames: List(Frame)) -> List(List(RandomHome)) {
  bot_frames.decoded(frames, random_homes.message_id, random_homes.decode)
  |> list.map(fn(sent) { sent.homes })
}

fn results_in(frames: List(Frame)) -> List(#(Int, String)) {
  bot_frames.decoded(frames, housing_result.message_id, housing_result.decode)
  |> list.map(fn(sent) { #(sent.result, sent.name) })
}

fn residences_of(frames: List(Frame)) -> List(Int) {
  bot_frames.decoded(
    frames,
    housing_residences.message_id,
    housing_residences.decode,
  )
  |> list.flat_map(fn(message) { message.residences })
  |> list.map(fn(record) { record.residence_id })
}

// Whole server: a level set on one connection decides another's list and visit, across store and codec, and the listed identity must be one the visit takes
pub fn game_wire_privacy_test() -> Nil {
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
    on_its_plot(started:, pool:, number: 1, name: "Bea Owner")
  let #(visitor, visiting_character, _) =
    on_its_plot(started:, pool:, number: 2, name: "Zed Qu")
  send_play(game: owner, character_id: owner_character)
  let #(_, owner_have) =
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

  game_client.send_world(
    game: owner,
    message_id: residence_privacy_request.message_id,
    body: level_body(Private),
  )
  let #(closed, owner_have) =
    await_settled(
      time:,
      game: owner,
      have: owner_have,
      what: "the owner's new level",
      found: fn(frames) { bits_in(frames) != [] },
    )
  assert bits_in(closed) == [1]

  let assert Ok(ask) = random_homes_request.encode(RandomHomesRequest)
  let ask_list = fn(have) {
    game_client.send_worlds(game: visitor, messages: [
      #(random_homes_request.message_id, ask),
    ])
    await_settled(
      time:,
      game: visitor,
      have:,
      what: "the list of random homes",
      found: fn(frames) { lists_in(frames) != [] },
    )
  }
  let #(listed, have) = ask_list(have)
  assert lists_in(listed) == [[]] as "a private home is not listed"

  let assert Ok(by_name) =
    visit_home_request.encode(visit_support.naming("bea owner"))
  game_client.send_world(
    game: visitor,
    message_id: visit_home_request.message_id,
    body: by_name,
  )
  let #(refused, have) =
    await_settled(
      time:,
      game: visitor,
      have:,
      what: "the refusal",
      found: fn(frames) { results_in(frames) != [] },
    )
  assert results_in(refused) == [#(26, "Bea Owner")]

  game_client.send_world(
    game: owner,
    message_id: residence_privacy_request.message_id,
    body: level_body(Public),
  )
  let #(opened, _) =
    await_settled(
      time:,
      game: owner,
      have: owner_have,
      what: "the owner's home opened",
      found: fn(frames) { bits_in(frames) != [] },
    )
  assert bits_in(opened) == [0]

  let #(listed, have) = ask_list(have)
  let assert [[home]] = lists_in(listed) as "the one open home but the asker's"
  assert #(home.character_id, home.owner_name, home.home_name)
    == #(owner_character, "Bea Owner", "")
  let assert Ok(by_identity) =
    visit_home_request.encode(
      VisitHomeRequest(
        ..visit_support.naming(""),
        character_realm: home.realm_id,
        character_id: home.character_id,
      ),
    )
  game_client.send_world(
    game: visitor,
    message_id: visit_home_request.message_id,
    body: by_identity,
  )
  let #(_, have) =
    await_settled(
      time:,
      game: visitor,
      have:,
      what: "the entry onto the owner's plot",
      found: game_client.entry_ended,
    )
  // The read's timer is due at once.
  driven_time.advance(time:, ms: 1)
  let #(_, _) =
    await_settled(
      time:,
      game: visitor,
      have:,
      what: "the owner's home",
      found: fn(frames) { list.contains(residences_of(frames), owners_home) },
    )
  game_client.close(game: owner)
  game_client.close(game: visitor)
  login_support.stop(started)
}
