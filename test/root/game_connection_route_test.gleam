//// What a viewer's connection writes as a creature enters a route and leaves it
//// (`genesis_prime/unit/sight/viewers`, `genesis_prime/unit/sight/frames`). Expected values come from these
//// places.
//// - The Design (section 5): the first frame that replaces a path the viewer holds as a route by one that is not a
////   route carries the reset bit 1, since a kind 5 walks the client's own unit and only a reset clears it
////   (`movement_command.kind_5.timing`); a restart replaces a route by a route with the reset clear; every other
////   creature frame keeps the bit clear (`opcode.0x638`).
//// - A viewer whose picture was built after the creature left its route never held one: its frame has the bit
////   clear.

import genesis_prime/connection/connection as game_connection
import genesis_prime/data/message/relayed_movement
import genesis_prime/data/message/unit_movement.{type UnitMovement}
import genesis_prime/data/world/start_place.{type Place}
import genesis_prime/map/message as map_message
import genesis_prime/platform/socket/exchange.{FromGame} as _
import genesis_prime/platform/socket/frame.{Frame}
import genesis_prime/platform/step/step
import genesis_prime/shared/creature/creature_path
import genesis_prime/shared/unit/unit_news
import genesis_prime/unit/exchange.{FromMap}
import gleam/list
import gleam/option.{None}
import support/game_connection_support
import support/place_support
import support/route_walk_support as route_support
import tools/owned_test

fn at(x x: Float) -> Place {
  place_support.at(world_id: 3460, world_zone_id: 6009, x:, y: 0.0, z: 0.0)
}

/// A connection (the map's clock starts at 600) whose client shows creature 40.
fn with_a_creature() -> game_connection.State {
  let #(state, taken) = game_connection_support.joining()
  let assert map_message.Joined(
    unit: entered,
    loadout:,
    address:,
    incarnation:,
    ..,
  ) = game_connection_support.map_answer(taken)
    as "the map answers the join"
  let #(state, _) =
    game_connection_support.answer(
      state:,
      taken:,
      outcome: step.Answer(
        FromGame(
          FromMap(map_message.Joined(
            unit: entered,
            loadout:,
            address:,
            incarnation:,
            clock_origin_ms: 600,
          )),
        ),
      ),
    )
  let #(state, _) =
    game_connection_support.feed(
      state,
      game_connection_support.creature_of_beast_appears_facing(
        unit_id: 40,
        creature_id: 11_070,
        yaw: 0.7,
      ),
    )
  state
}

/// The frame the creature's news writes, decoded, and the connection after it.
fn heard(
  state state: game_connection.State,
  news news: unit_news.News,
) -> #(game_connection.State, UnitMovement) {
  let #(state, taken) =
    game_connection_support.feed(
      state,
      game_connection_support.news_sent_by_a_peer(unit_id: 40, news:),
    )
  let assert [Frame(message_id: 0x0638, body:)] =
    game_connection_support.heard(taken, game_connection_support.keyed())
    as "the news is one 0x638"
  let assert Ok(movement) = unit_movement.decode(body)
    as "the frame is a 0x638 the client's reader takes"
  #(state, movement)
}

fn walks(movement movement: UnitMovement) -> Bool {
  list.any(movement.commands, fn(command) {
    case command {
      relayed_movement.SplineWalk(..) -> True
      _ -> False
    }
  })
}

fn route(base_ms base_ms: Int, cycles cycles: Int) -> creature_path.Path {
  let book =
    route_support.installed([
      route_support.plain(spawn: 1, mode: 0, speed: 10.0),
    ])
  creature_path.Routed(
    key: route_support.key_of(content: book, spawn: 1),
    home: at(x: 0.0),
    base_ms:,
    cycles:,
  )
}

pub fn route_exit_standing_resets_the_clients_walk_for_an_existing_viewer_test() -> Nil {
  use <- owned_test.run(10_000)
  let state = with_a_creature()
  let #(state, entering) =
    heard(
      state:,
      news: unit_news.CreatureMoved(path: route(base_ms: 0, cycles: 0)),
    )
  assert walks(entering) && entering.reset_movement == 0
    as "the route's own frame walks the unit and resets nothing"
  let #(_, standing) =
    heard(
      state:,
      news: unit_news.CreaturePlaced(place: at(x: 50.0), at_ms: 5000),
    )
  assert standing.reset_movement == 1 && !walks(standing)
    as "the frame that stands a unit that walked a route carries the reset bit"
}

pub fn route_exit_timed_resets_the_clients_walk_for_an_existing_viewer_test() -> Nil {
  use <- owned_test.run(10_000)
  let state = with_a_creature()
  let #(state, _) =
    heard(
      state:,
      news: unit_news.CreatureMoved(path: route(base_ms: 0, cycles: 0)),
    )
  let #(_, flight) =
    heard(
      state:,
      news: unit_news.CreatureMoved(path: creature_path.Timed(
        first: #(1000, at(x: 50.0)),
        rest: [#(1375, at(x: 60.0))],
        turned_to: None,
      )),
    )
  assert flight.reset_movement == 1
    && list.any(flight.commands, fn(command) {
      case command {
        relayed_movement.TimedPath(..) -> True
        _ -> False
      }
    })
    as "a throw's flight (kind 3) carries the reset bit"
}

pub fn a_restart_replaces_a_route_by_a_route_with_the_reset_clear_test() -> Nil {
  use <- owned_test.run(10_000)
  let state = with_a_creature()
  let #(state, _) =
    heard(
      state:,
      news: unit_news.CreatureMoved(path: route(base_ms: 0, cycles: 0)),
    )
  let #(_, restarted) =
    heard(
      state:,
      news: unit_news.CreatureMoved(path: route(base_ms: 0, cycles: 1)),
    )
  assert walks(restarted) && restarted.reset_movement == 0
    as "the unit stays on the route: the same place by construction, so no reset"
}

pub fn a_viewer_that_never_held_a_route_gets_the_reset_clear_test() -> Nil {
  use <- owned_test.run(10_000)
  // A late viewer's picture is built after the creature left its route: it holds a standing creature, so the
  // flight of a later throw, and a later placement, carry no reset bit.
  let state = with_a_creature()
  let #(state, flight) =
    heard(
      state:,
      news: unit_news.CreatureMoved(path: creature_path.Timed(
        first: #(1000, at(x: 50.0)),
        rest: [#(1375, at(x: 60.0))],
        turned_to: None,
      )),
    )
  assert flight.reset_movement == 0 && !walks(flight)
    as "a viewer that held no route keeps the bit clear, and the flight has no kind 5"
  let #(_, placed) =
    heard(
      state:,
      news: unit_news.CreaturePlaced(place: at(x: 60.0), at_ms: 2000),
    )
  assert placed.reset_movement == 0 as "and so does its stop"
}
