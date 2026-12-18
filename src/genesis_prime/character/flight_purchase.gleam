//// The client's flight purchase and shuttle request (0x00FF): the routes it names are checked as
//// the client builds them, and the fare is the sum of the client's price of each.
////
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

import genesis_prime/character/taxi_unlock
import genesis_prime/data/gap
import genesis_prime/data/table/game_formula
import genesis_prime/data/table/id.{GameFormulaId, TaxiRouteId}
import genesis_prime/data/table/loader/formula_requirement
import genesis_prime/data/table/loader/store as table_store
import genesis_prime/data/table/taxi_node.{type TaxiNode}
import genesis_prime/data/table/taxi_route.{type TaxiRoute}
import genesis_prime/shared/player/taxi_access
import genesis_prime/shared/unit/player_faction.{type PlayerFaction}
import gleam/float
import gleam/int
import gleam/list
import gleam/result
import gleam/string

/// The GameFormula row whose `datafloat0` the client multiplies a destination's content tier
/// by, twice, for a fare (`0x1404ae170`).
const fare_formula = 952

/// What an accepted request leaves undone, as the log and the coverage measure state it.
pub const ride_gap =
  "the ride of an accepted flight or shuttle request: the fare is charged and the player is not carried to the destination"

/// A request the client would not send, or one the player cannot pay for.
pub type Refusal {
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

/// A request the client builds, with the fare of its routes.
pub type Ride {
  Ride(route_ids: List(Int), fare: Int)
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
  [
    gap.Entry(area: "Flight purchase", missing: ride_gap),
    gap.Entry(
      area: "Flight purchase",
      missing: "that the player stands at a flight path creature: the client sends no creature with the request, so the server does not check the player's place",
    ),
    gap.Entry(
      area: "Flight purchase",
      missing: "that a chain of routes is the cheapest the client's search finds: a chain the client would accept is charged at its own sum",
    ),
  ]
}

/// The ride of the routes for a player of this faction and level who holds these nodes and
/// these credits, or why the client would not send the request or the player cannot pay.
pub fn decide(
  tables tables: table_store.Tables,
  route_ids route_ids: List(Int),
  faction faction: PlayerFaction,
  level level: Int,
  held held: List(Int),
  credits credits: Int,
) -> Result(Ride, Refusal) {
  case route_ids {
    [] -> Error(NoRoutes)
    [first_id, ..later_ids] -> {
      use first <- result.try(leg_of(tables:, route_id: first_id))
      use later <- result.try(
        list.try_map(later_ids, fn(route_id) { leg_of(tables:, route_id:) }),
      )
      let legs = [first, ..later]
      use _ <- result.try(shaped(first:, legs:))
      use _ <- result.try(allowed(first:, legs:, faction:, level:, held:))
      let fare = fare_of(tables:, legs:)
      case credits < fare {
        True -> Error(CannotPay(fare:, credits:))
        False -> Ok(Ride(route_ids:, fare:))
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

/// The refusal in one line for the log.
pub fn describe(refusal refusal: Refusal) -> String {
  case refusal {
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
