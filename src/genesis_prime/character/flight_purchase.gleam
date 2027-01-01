//// The client's flight purchase and shuttle request (0x00FF): the window it comes from and the
//// routes it names are checked as the client builds them, and the fare is the sum of the
//// client's price of each.
////
//// ```
//// window on a taxi, player alive and out of combat ─▶ routes from that taxi's node, as the
////   client builds them ─▶ a path for each route inside a world ─▶ a fare the player holds
////   ─▶ Ride: the fare and the last node's place
//// ```
////
//// - The request names no creature; the client sends it only from the window its click on a
////   flight path creature opened (`0x1404acfa0`, `0x1404ad250`). The creature is checked again
////   at the purchase (`interaction.flight_path_held`), with the reach of 9.0 of the other
////   windows.
//// - The taxi map lets a player in combat choose nothing (`TaxiMap.combat`). The shuttle's
////   prompt has no such check, so refusing a shuttle in combat is the server's choice, and its
////   player sees no text.
//// - The body is a count and then that many TaxiRoute ids in flying order (`opcode.0xff`,
////   `0x140089490`). PurchaseFlightPath sends the routes of a path it found, so it never sends
////   none (`0x1404acfa0`); TakeShuttle sends the one transfer route (`0x1404ad250`).
//// - The client's path search walks routes, source to destination, through nodes that are in its
////   taxi graph, open and of the player's faction, and never visits a node twice
////   (`0x1404ad310`, `0x1404ad660`). A node is in the graph when it has a TaxiNode row and a
////   WorldLocation2 row and is not of type 2 (`0x1404ae270`). The origin must be open or a
////   settler node, and the destination open unless the origin is a settler node (`0x1404acfa0`).
//// - A transfer route is one whose two nodes are in different worlds (`0x1404ae1f0`). The
////   shuttle sends it alone, and only its origin is checked as open (`0x1404ad250`).
//// - The fare of a route is the whole number of `contentTier * datafloat0 * contentTier` of its
////   destination node, `datafloat0` being that of GameFormula 952 (`0x1404ae170`); the
////   TaxiRoute `price` column is not read.
//// - The destination's faction is not checked: the search checks it only on the nodes it passes
////   through (`0x1404ad660`, `0x1404adb70`), and a transfer route's destination is not checked at
////   all, as the shuttle's code checks only the origin (`0x1404ad250`).
//// - A flight over a route with no path (genesis_prime/shared/flight/flight_book) is refused before
////   the fare, the server's own choice, with the client's own text: 0x0106 with code 46, "No Spline
////   for Taxi" (`0x1403cc530`), which leaves the taxi window open (`TaxiMap.generic_error`). A
////   transfer route has no path to look for.

import genesis_prime/character/interaction
import genesis_prime/character/taxi_unlock
import genesis_prime/data/gap
import genesis_prime/data/table/game_formula
import genesis_prime/data/table/id.{GameFormulaId, TaxiRouteId}
import genesis_prime/data/table/loader/formula_requirement
import genesis_prime/data/table/loader/store as table_store
import genesis_prime/data/table/taxi_node.{type TaxiNode}
import genesis_prime/data/table/taxi_route.{type TaxiRoute}
import genesis_prime/data/world/start_place.{type Place}
import genesis_prime/platform/step/step.{type LogLevel, LogInfo, LogWarning}
import genesis_prime/shared/flight/flight_book
import genesis_prime/shared/player/taxi_access
import genesis_prime/shared/unit/interaction_player
import genesis_prime/shared/unit/player_faction.{type PlayerFaction}
import genesis_prime/shared/unit/unit_facts.{type Facts}
import gleam/bool
import gleam/float
import gleam/int
import gleam/list
import gleam/option.{type Option, None, Some}
import gleam/result
import gleam/string

/// The GameFormula row whose `datafloat0` the client multiplies a destination's content tier
/// by, twice, for a fare (`0x1404ae170`).
const fare_formula = 952

/// The GenericError code of a route with no path, "No Spline for Taxi" (`0x1403cc530`).
const no_spline_for_taxi = 46

/// A request the client would not send, or one the player cannot pay for.
pub type Refusal {
  /// The player is dead.
  PlayerDead
  /// The player is in a fight.
  InCombat
  /// The player holds no window the request could come from, or its creature fails the check.
  TaxiLost(lost: interaction.FlightPathLost)
  /// The first route does not start at the node of the window's creature.
  OtherTaxi(route_id: Int, taxi_node_id: Int)
  /// The route, one inside a world, has no path to fly.
  NoPath(route_id: Int)
  /// The node the last route ends at has no place to arrive at.
  NodeWithoutPlace(node_id: Int)
  /// The request names no route.
  NoRoutes
  /// TaxiRoute holds no row of the id.
  UnknownRoute(route_id: Int)
  /// An end of the route is not in the client's taxi graph.
  NodeOutOfGraph(route_id: Int, refusal: taxi_unlock.Refusal)
  /// The route `second` does not start where the route `first` ends.
  ChainBreak(first: Int, second: Int)
  /// The routes visit the node twice.
  NodeRepeated(node_id: Int, route_ids: List(Int))
  /// The route crosses worlds, and is sent with others.
  TransferInChain(route_id: Int)
  /// The node is not open to the player.
  NodeClosed(node_id: Int)
  /// The node is of the other faction.
  NodeOfOtherFaction(node_id: Int)
  /// The player holds fewer credits than the fare.
  CannotPay(fare: Int, credits: Int)
}

/// A request the client builds, with the fare of its routes, the unit of the window it came
/// from and the place of the node its last route ends at.
pub type Ride {
  Ride(route_ids: List(Int), fare: Int, unit_id: Int, place: Place)
}

/// An end of a route: the node's row and the world of its place.
type Stop {
  Stop(node: TaxiNode, world: Int)
}

/// A route of the request, with both of its ends.
type Leg {
  Leg(route: TaxiRoute, from: Stop, to: Stop)
}

/// What the tables must hold at load for the fare: GameFormula row 952.
pub fn requirements() -> List(table_store.Requirement) {
  [
    formula_requirement.row_present(
      from_table: "the server's flight fare",
      id: fare_formula,
    ),
  ]
}

/// What the flight purchase leaves undone, for the coverage measure.
pub fn gaps() -> List(gap.Entry) {
  list.map(
    [
      "the ride of a flight inside a world: the player arrives at once, with no taxi made and no route flown",
      "the creature of a shuttle: none is placed in the world, so a shuttle is reached only with a summoned one",
      "a place in the Skyplot for a player with no home who takes route 52, whose first node no creature holds",
      "the client's block of the taxi map in a tutorial zone: the server does not check the zone",
      "that a chain of routes is the cheapest the client's search finds: a chain the client would accept is charged at its own sum",
      "a fare paid just before a crash of the server: it is lost, and nobody is moved",
      "whether a settlement must be built before a flight from a settler node: the node is taken like any other",
    ],
    fn(missing) { gap.Entry(area: "Flight purchase", missing:) },
  )
}

/// The ride of the routes for the player who holds `window`, as its unit's `facts` and `player`
/// show it, and who holds these nodes and these credits, or why the client would not send the
/// request or the player cannot pay.
pub fn decide(
  tables tables: table_store.Tables,
  route_ids route_ids: List(Int),
  window window: Option(interaction.OpenWindow),
  player player: interaction_player.Player,
  facts facts: Facts,
  held held: List(Int),
  credits credits: Int,
  book book: flight_book.FlightBook,
) -> Result(Ride, Refusal) {
  use <- bool.guard(when: facts.life.dead, return: Error(PlayerDead))
  use <- bool.guard(when: facts.life.in_combat, return: Error(InCombat))
  use #(unit_id, taxi_node_id) <- result.try(
    interaction.flight_path_held(window:, player:, facts:, tables:)
    |> result.map_error(TaxiLost),
  )
  case route_ids {
    [] -> Error(NoRoutes)
    [first_id, ..later_ids] -> {
      use first <- result.try(leg_of(tables:, route_id: first_id))
      use later <- result.try(
        list.try_map(later_ids, fn(route_id) { leg_of(tables:, route_id:) }),
      )
      let legs = [first, ..later]
      use <- bool.guard(
        when: first.from.node.id != taxi_node_id,
        return: Error(OtherTaxi(route_id: first_id, taxi_node_id:)),
      )
      use _ <- result.try(shaped(first:, legs:))
      let interaction_player.Player(faction:, level:, ..) = player
      use _ <- result.try(allowed(first:, legs:, faction:, level:, held:))
      use _ <- result.try(flown(legs:, book:))
      let destination = list.fold(later, first, fn(_, leg) { leg }).to.node
      use place <- result.try(
        start_place.place_of_row(
          tables:,
          location_id: destination.world_location2_id,
        )
        |> result.replace_error(NodeWithoutPlace(node_id: destination.id)),
      )
      let fare = fare_of(tables:, legs:)
      case credits < fare {
        True -> Error(CannotPay(fare:, credits:))
        False -> Ok(Ride(route_ids:, fare:, unit_id:, place:))
      }
    }
  }
}

/// The route and both of its ends, as the client's taxi graph holds them.
fn leg_of(
  tables tables: table_store.Tables,
  route_id route_id: Int,
) -> Result(Leg, Refusal) {
  use route <- result.try(
    taxi_route.get(tables:, id: TaxiRouteId(route_id))
    |> result.replace_error(UnknownRoute(route_id:)),
  )
  use from <- result.try(stop_of(
    tables:,
    route_id:,
    node_id: route.taxi_node_id_source,
  ))
  use to <- result.try(stop_of(
    tables:,
    route_id:,
    node_id: route.taxi_node_id_destination,
  ))
  Ok(Leg(route:, from:, to:))
}

fn stop_of(
  tables tables: table_store.Tables,
  route_id route_id: Int,
  node_id node_id: Int,
) -> Result(Stop, Refusal) {
  taxi_unlock.graph_node(tables:, node_id:)
  |> result.map(fn(found) { Stop(node: found.0, world: found.1) })
  |> result.map_error(NodeOutOfGraph(route_id:, refusal: _))
}

/// Whether the route crosses worlds (`0x1404ae1f0`).
fn is_transfer(leg leg: Leg) -> Bool {
  leg.from.world != leg.to.world
}

/// Whether the legs are what the client sends: one transfer route alone, or routes each starting
/// where the one before ends and visiting no node twice.
fn shaped(first first: Leg, legs legs: List(Leg)) -> Result(Nil, Refusal) {
  case legs {
    [_] -> Ok(Nil)
    _ ->
      case list.find(legs, is_transfer) {
        Ok(leg) -> Error(TransferInChain(route_id: leg.route.id))
        Error(Nil) -> {
          use _ <- result.try(
            list.window_by_2(legs)
            |> list.try_each(fn(pair) {
              case pair.0.to.node.id == pair.1.from.node.id {
                True -> Ok(Nil)
                False ->
                  Error(ChainBreak(
                    first: pair.0.route.id,
                    second: pair.1.route.id,
                  ))
              }
            }),
          )
          visited_once(first:, legs:)
        }
      }
  }
}

/// Whether no node is the end of two routes, or the origin and an end.
fn visited_once(
  first first: Leg,
  legs legs: List(Leg),
) -> Result(Nil, Refusal) {
  let nodes = [first.from.node.id, ..list.map(legs, fn(leg) { leg.to.node.id })]
  case repeated(nodes:, seen: []) {
    Ok(node_id) ->
      Error(NodeRepeated(
        node_id:,
        route_ids: list.map(legs, fn(leg) { leg.route.id }),
      ))
    Error(Nil) -> Ok(Nil)
  }
}

fn repeated(nodes nodes: List(Int), seen seen: List(Int)) -> Result(Int, Nil) {
  case nodes {
    [] -> Error(Nil)
    [node, ..rest] ->
      case list.contains(seen, node) {
        True -> Ok(node)
        False -> repeated(nodes: rest, seen: [node, ..seen])
      }
  }
}

/// Whether the player may take the legs: the origin is open, or a settler node for a flight; each
/// node after it is open, the last of a flight from a settler node and the end of a transfer
/// route excepted; each node the path passes through, every end but the last, fits the player's
/// faction (`0x1404ad660`).
fn allowed(
  first first: Leg,
  legs legs: List(Leg),
  faction faction: PlayerFaction,
  level level: Int,
  held held: List(Int),
) -> Result(Nil, Refusal) {
  let transfer = is_transfer(first)
  let origin = first.from.node
  let open = fn(node) { taxi_unlock.is_open(node:, level:, held:) }
  let origin_fits = case transfer {
    True -> open(origin)
    False -> open(origin) || taxi_unlock.is_settler(node: origin)
  }
  case origin_fits {
    False -> Error(NodeClosed(node_id: origin.id))
    True -> {
      let ends = list.map(legs, fn(leg) { leg.to.node })
      let last_index = list.length(ends) - 1
      let last_open_unchecked = transfer || taxi_unlock.is_settler(node: origin)
      list.index_map(ends, fn(node, index) { #(node, index == last_index) })
      |> list.try_each(fn(end) {
        let #(node, is_last) = end
        case is_last || taxi_access.faction_fits(node:, faction:) {
          False -> Error(NodeOfOtherFaction(node_id: node.id))
          True ->
            case is_last && last_open_unchecked || open(node) {
              True -> Ok(Nil)
              False -> Error(NodeClosed(node_id: node.id))
            }
        }
      })
    }
  }
}

/// Whether each route inside a world has a path.
fn flown(
  legs legs: List(Leg),
  book book: flight_book.FlightBook,
) -> Result(Nil, Refusal) {
  list.try_each(legs, fn(leg) {
    case
      is_transfer(leg)
      || result.is_ok(flight_book.path(book:, route_id: leg.route.id))
    {
      True -> Ok(Nil)
      False -> Error(NoPath(route_id: leg.route.id))
    }
  })
}

/// The GenericError code the client is told a refusal with, or none for a refusal that tells it
/// nothing.
pub fn error_code(refusal refusal: Refusal) -> Option(Int) {
  case refusal {
    NoPath(..) -> Some(no_spline_for_taxi)
    _ -> None
  }
}

/// The sum of the client's price of each route (`0x1404ae170`): the whole number of the
/// destination's content tier times the formula's factor times the tier.
fn fare_of(tables tables: table_store.Tables, legs legs: List(Leg)) -> Int {
  let row = case game_formula.get(tables:, id: GameFormulaId(fare_formula)) {
    Ok(row) -> row
    Error(Nil) -> panic as "the table load checks the row of the fare formula"
  }
  list.fold(legs, 0, fn(total, leg) {
    let tier = int.to_float(leg.to.node.content_tier)
    total + float.truncate(tier *. row.datafloat0 *. tier)
  })
}

/// The level a refusal is logged at: a warning for a request the client would not send, and
/// information for one it sends: over a route with no path, from a player who cannot pay or, from
/// the shuttle's prompt, who fights.
pub fn log_level(refusal refusal: Refusal) -> LogLevel {
  case refusal {
    InCombat | CannotPay(..) | NoPath(..) -> LogInfo
    PlayerDead
    | TaxiLost(..)
    | OtherTaxi(..)
    | NodeWithoutPlace(..)
    | NoRoutes
    | UnknownRoute(..)
    | NodeOutOfGraph(..)
    | ChainBreak(..)
    | NodeRepeated(..)
    | TransferInChain(..)
    | NodeClosed(..)
    | NodeOfOtherFaction(..) -> LogWarning
  }
}

/// The refusal in one line for the log.
pub fn describe(refusal refusal: Refusal) -> String {
  case refusal {
    PlayerDead -> "the flight purchase is of a player who is dead"
    InCombat -> "the flight purchase is of a player who is in combat"
    TaxiLost(lost:) ->
      "the flight purchase was refused: "
      <> interaction.flight_path_lost_text(lost)
    OtherTaxi(route_id:, taxi_node_id:) ->
      "route "
      <> int.to_string(route_id)
      <> " does not start at node "
      <> int.to_string(taxi_node_id)
      <> ", the node of the flight path creature"
    NoPath(route_id:) ->
      "route " <> int.to_string(route_id) <> " has no path to fly"
    NodeWithoutPlace(node_id:) ->
      "node " <> int.to_string(node_id) <> " has no place to arrive at"
    NoRoutes ->
      "the flight purchase names no route, which the client never sends"
    UnknownRoute(route_id:) ->
      "the flight purchase names route "
      <> int.to_string(route_id)
      <> ", which TaxiRoute does not hold"
    NodeOutOfGraph(route_id:, refusal:) ->
      "route "
      <> int.to_string(route_id)
      <> " has an end the client's taxi graph leaves out: "
      <> graph_reason(refusal:)
    ChainBreak(first:, second:) ->
      "route "
      <> int.to_string(second)
      <> " does not start where route "
      <> int.to_string(first)
      <> " ends"
    NodeRepeated(node_id:, route_ids:) ->
      "the routes "
      <> string.join(list.map(route_ids, int.to_string), ", ")
      <> " visit node "
      <> int.to_string(node_id)
      <> " twice, which the client's path search never does"
    TransferInChain(route_id:) ->
      "route "
      <> int.to_string(route_id)
      <> " crosses worlds, and the client sends such a route alone"
    NodeClosed(node_id:) ->
      "node " <> int.to_string(node_id) <> " is not open to the player"
    NodeOfOtherFaction(node_id:) ->
      "node "
      <> int.to_string(node_id)
      <> " is of the other faction than the player's"
    CannotPay(fare:, credits:) ->
      "the fare of "
      <> int.to_string(fare)
      <> " credits is more than the "
      <> int.to_string(credits)
      <> " credits the player holds"
  }
}

/// Why the client's taxi graph leaves a node out, in a few words.
fn graph_reason(refusal refusal: taxi_unlock.Refusal) -> String {
  case refusal {
    taxi_unlock.NotAFlightPath -> "the route names no node"
    taxi_unlock.NoNodeRow(node_id:) ->
      "node " <> int.to_string(node_id) <> " has no TaxiNode row"
    taxi_unlock.NoNodeLocation(node_id:) ->
      "node " <> int.to_string(node_id) <> " has no WorldLocation2 row"
    taxi_unlock.NodeOutOfGraph(node_id:) ->
      "node " <> int.to_string(node_id) <> " is of type 2"
    taxi_unlock.NodeOfOtherFaction(node_id:, ..) ->
      "node " <> int.to_string(node_id) <> " is of the other faction"
  }
}
