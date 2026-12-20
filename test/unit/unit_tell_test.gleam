//// The unit's converter of a `Tell` effect's request to what its map takes
//// (`genesis_prime/unit/tell` `told_to_the_map`): each of the unit's tells to the map becomes
//// the map's tell of the same name, field for field, and no other request becomes one.
//// Layer: the pure converter, no process.

import genesis_prime/map/message as map_message
import genesis_prime/platform/address/generation
import genesis_prime/platform/socket/exchange as connection_exchange
import genesis_prime/shared/combat/player_change
import genesis_prime/shared/unit/unit_news
import genesis_prime/unit/exchange
import genesis_prime/unit/tell as unit_tell
import gleam/list
import gleam/set
import map/map_support
import support/map_player_support
import support/place_support
import tools/owned_test

pub fn the_units_converter_builds_tell_for_each_player_tell_test() -> Nil {
  use <- owned_test.run(5000)
  let unit = map_support.address_for(incarnation: 1, number: 1, rank: 7)
  let other = map_support.address_for(incarnation: 1, number: 2, rank: 8)
  let place = place_support.live_character_place()
  let news =
    unit_news.PeerNews(unit_id: 4, news: unit_news.Stealth(stealthed: True))
  let said = map_player_support.said_by(connection: 7, text: "hello")
  let landing =
    map_message.CastWent(change: player_change.PlayerCastWent(
      from: unit,
      cast_id: 5,
    ))
  let payload = map_message.ControlsEnd(cast_id: 9)
  let rows = [
    #(
      "Moved",
      exchange.TellMoved(unit:, place:, seq: 3),
      map_message.Moved(unit:, place:, seq: 3),
    ),
    #(
      "Ready",
      exchange.TellReady(unit:, seq: 3),
      map_message.Ready(unit:, seq: 3),
    ),
    #(
      "StealthChanged",
      exchange.TellStealthChanged(unit:, stealthed: True),
      map_message.StealthChanged(unit:, stealthed: True),
    ),
    #(
      "LifeChanged",
      exchange.TellLifeChanged(unit:, alive: False),
      map_message.LifeChanged(unit:, alive: False),
    ),
    #(
      "VisibilityChanged",
      exchange.TellVisibilityChanged(unit:, hidden: set.new()),
      map_message.VisibilityChanged(unit:, hidden: set.new()),
    ),
    #(
      "Released",
      exchange.TellReleased(unit_id: 6),
      map_message.Released(unit_id: 6),
    ),
    #(
      "ClaimChair",
      exchange.TellClaimChair(unit:, chair_unit_id: 11),
      map_message.ClaimChair(unit:, chair_unit_id: 11),
    ),
    #(
      "ReleaseChair",
      exchange.TellReleaseChair(unit:, chair_unit_id: 11),
      map_message.ReleaseChair(unit:, chair_unit_id: 11),
    ),
    #(
      "TellCreature",
      exchange.TellCreature(from: unit, unit_id: 12, life: 2, payload:),
      map_message.TellCreature(from: unit, unit_id: 12, life: 2, payload:),
    ),
    #(
      "PlayerBroadcast",
      exchange.TellBroadcast(unit:, news:),
      map_message.PlayerBroadcast(from: unit, news:),
    ),
    #(
      "PlayerSnapshot",
      exchange.TellSnapshot(
        unit:,
        viewer: other,
        generation: generation.first(),
        burst: [news],
      ),
      map_message.PlayerSnapshot(
        by: unit,
        viewer: other,
        generation: generation.first(),
        burst: [news],
      ),
    ),
    #(
      "TellLanding",
      exchange.TellLanding(unit:, to: other, landing:),
      map_message.TellLanding(from: unit, to: other, landing:),
    ),
    #("Say", exchange.TellSay(unit:, said:), map_message.Say(from: unit, said:)),
  ]
  list.each(rows, fn(row) {
    assert unit_tell.told_to_the_map(request: connection_exchange.AskGame(row.1))
      == Ok(row.2)
      as {
        row.0
        <> ": the converter builds the map's tell of the same name, field for field"
      }
  })
}
