//// The unit's one way to tell its map and the converter of a `Tell` effect's request to what the
//// map takes (`genesis_prime/unit/tell` `to_the_map`, `told_to_the_map`): whatever the map's tell
//// is, the unit's `TellMap` out holds it whole and the converter gives it back unchanged, and
//// no other request becomes a tell of the map.
//// Layer: the pure converter, no process.

import genesis_prime/map/message as map_message
import genesis_prime/platform/account_session
import genesis_prime/platform/address/map_id.{MapId}
import genesis_prime/platform/socket/exchange.{AskGame, AskSessions} as _
import genesis_prime/platform/step/step.{ConnectionId}
import genesis_prime/platform/store/store
import genesis_prime/shared/chat/chat_tell
import genesis_prime/unit/exchange
import genesis_prime/unit/out
import genesis_prime/unit/tell as unit_tell
import gleam/list
import gleam/option.{None}
import gleam/set
import map/map_support
import support/map_player_support
import support/place_support
import tools/owned_test

pub fn the_unit_tells_each_map_tell_as_one_out_the_converter_gives_back_test() -> Nil {
  use <- owned_test.run(5000)
  let unit = map_support.address_for(incarnation: 1, number: 1, rank: 7)
  let tells = [
    map_message.Moved(
      unit:,
      place: place_support.live_character_place(),
      seq: 3,
    ),
    map_message.VisibilityChanged(unit:, hidden: set.new()),
    map_message.FromCharacter(map_message.Released(unit_id: 6)),
    map_message.FromCharacter(map_message.Say(
      from: unit,
      said: map_player_support.said_by(connection: 7, text: "hello"),
    )),
  ]
  list.each(tells, fn(told) {
    let assert out.TellMap(request:) = unit_tell.to_the_map(told:)
      as "a tell of the map is the unit's TellMap out"
    assert request == AskGame(exchange.TellMap(told:))
      as "the out holds the one wrapper"
    assert unit_tell.told_to_the_map(request:) == Ok(told)
      as "the converter gives the tell back unchanged"
  })
}

pub fn no_request_that_is_not_a_map_tell_becomes_one_test() -> Nil {
  use <- owned_test.run(5000)
  let unit = map_support.address_for(incarnation: 1, number: 1, rank: 7)
  let map = MapId(world_id: 3460, instance: 0)
  let others = [
    #(
      "an ask of the map",
      AskGame(exchange.AskMap(map:, message: map_message.Leave(unit:))),
    ),
    #(
      "an ask of a map's run",
      AskGame(exchange.AskMapRun(
        map:,
        incarnation: 1,
        message: map_message.Leave(unit:),
      )),
    ),
    #(
      "an ask of the registry",
      AskGame(exchange.AskPresence(folded_name: "a", read_as: None)),
    ),
    #(
      "a chat tell",
      AskGame(exchange.TellChat(tell: chat_tell.NotHeard(whisper: 1))),
    ),
    #(
      "an ask of Sessions",
      AskSessions(message: account_session.Claim(
        account: store.AccountId(1),
        connection: ConnectionId(1),
      )),
    ),
  ]
  list.each(others, fn(other) {
    assert unit_tell.told_to_the_map(request: other.1) == Error(Nil)
      as { other.0 <> " is no tell of the map" }
  })
}
