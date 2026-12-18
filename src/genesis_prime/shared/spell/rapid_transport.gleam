//// The rapid transport: the request for a ride to a taxi node, the node's checks and the fare.
////
//// - The client's checks (`CanRapidTransport` 0x1404adfe0): the node has a TaxiNode row and a
////   WorldLocation2 row; a player in the node's world and nearer than GameFormula 1323's
////   datafloat0 (200.0 units, in three dimensions) is refused; then the node must be open
////   (`IsRapidTransportNodeOpen` 0x1404ada70, `shared/player/taxi_access`).
//// - The fare (`0x1404af1e0`): the node's content tier times GameFormula 1310's datafloat0 times
////   GameFormula 952's datafloat0, plus the distance in the node's world, or plus the tier times
////   1310's datafloat01 in another world; every step in 32 bits, the whole number cut off.
//// - A guess of this server: a player in combat is refused, as the client's checks do not read
////   the combat state, and the node is open by the player's own level, not the mentored one,
////   the client reading the level of the unit it passes (`0x1404ada70`) without saying which.

import genesis_prime/data/gap
import genesis_prime/data/message/float32
import genesis_prime/data/table/game_formula
import genesis_prime/data/table/id.{GameFormulaId, TaxiNodeId, WorldLocation2Id}
import genesis_prime/data/table/loader/formula_requirement
import genesis_prime/data/table/loader/store as table_store
import genesis_prime/data/table/taxi_node
import genesis_prime/data/table/world_location2
import genesis_prime/data/world/start_place.{type Place}
import genesis_prime/shared/player/taxi_access
import genesis_prime/shared/quest/prerequisite
import genesis_prime/shared/unit/player_faction.{type PlayerFaction}
import gleam/bool
import gleam/float
import gleam/int
import gleam/result

/// The GameFormula row whose dataint0 is the transport spell and whose dataint01 is the token's.
pub const spell_formula = 1307

/// The GameFormula row whose datafloat0 and datafloat01 are the fare's factor in the node's world
/// and the fare's addition in another world (`0x1404af1e0`).
const fare_factor_formula = 1310

/// The GameFormula row whose datafloat0 is the distance below which a player of the node's world
/// is refused (`0x1404adfe0`).
const nearest_formula = 1323

/// The GameFormula row whose datafloat0 is the tier factor shared with the flight fare
/// (`0x1404af1e0`, `0x1404ae170`).
const tier_formula = 952

/// The two spells of a rapid transport, from GameFormula 1307.
pub type Spells {
  Spells(plain: Int, token: Int)
}

/// The ride the server decided for a request: the node, the place it leads to and the fare.
pub type Ride {
  Ride(node_id: Int, place: Place, fare: Int)
}

/// Why the server does not carry a player to the node.
pub type Refusal {
  UnknownNode
  TooNear
  NotOpen
  InCombat
}

/// The transport spells of the tables, or the id of the GameFormula row they lack.
pub fn spells_of(tables tables: table_store.Tables) -> Result(Spells, Int) {
  game_formula.get(tables:, id: GameFormulaId(spell_formula))
  |> result.map(fn(row) { Spells(plain: row.dataint0, token: row.dataint01) })
  |> result.replace_error(spell_formula)
}

/// Whether the spell is one of the two transport spells, whose RapidTransport row the
/// transport cast plays.
pub fn plays(
  tables tables: table_store.Tables,
  spell4_id spell4_id: Int,
) -> Bool {
  spells_of(tables:)
  |> result.map(fn(spells) {
    spell4_id == spells.plain || spell4_id == spells.token
  })
  |> result.unwrap(False)
}

/// What the tables must hold at load for the rapid transport: the GameFormula rows of the spells,
/// the fare and the nearest distance.
pub fn requirements() -> List(table_store.Requirement) {
  [
    formula_requirement.row_present(
      from_table: "the server's rapid transport spells",
      id: spell_formula,
    ),
    formula_requirement.row_present(
      from_table: "the server's rapid transport fare",
      id: fare_factor_formula,
    ),
    formula_requirement.row_present(
      from_table: "the server's rapid transport nearest distance",
      id: nearest_formula,
    ),
    formula_requirement.row_present(
      from_table: "the server's rapid transport fare tier factor",
      id: tier_formula,
    ),
  ]
}

/// What the rapid transport leaves undone, for the coverage measure.
pub fn gaps() -> List(gap.Entry) {
  [
    gap.Entry(
      area: "Rapid transport",
      missing: "that the player is outside the tutorial zones: the server does not check the zone before it allows the transport",
    ),
    gap.Entry(
      area: "Rapid transport",
      missing: "that the one-hour wait between transports follows the player across an arrival or a login: the server keeps it only while the player stays in the world",
    ),
    gap.Entry(
      area: "Rapid transport",
      missing: "that a transport the player cannot pay at its last go leaves the one-hour wait unstarted: the server starts the wait at the go, before the credits are checked, and keeps it",
    ),
    gap.Entry(
      area: "Rapid transport",
      missing: "the transport spell that costs a service token instead of credits: the server refuses it as unbuilt",
    ),
  ]
}

/// The ride to the node for a player at the place, or why the client would not allow it.
pub fn decide(
  tables tables: table_store.Tables,
  node_id node_id: Int,
  place place: Place,
  faction faction: PlayerFaction,
  player player: prerequisite.Player,
  in_combat in_combat: Bool,
) -> Result(Ride, Refusal) {
  use node <- result.try(
    taxi_node.get(tables:, id: TaxiNodeId(node_id))
    |> result.replace_error(UnknownNode),
  )
  use location <- result.try(
    world_location2.get(tables:, id: WorldLocation2Id(node.world_location2_id))
    |> result.replace_error(UnknownNode),
  )
  use destination <- result.try(
    start_place.of_row(row: location) |> result.replace_error(UnknownNode),
  )
  use <- bool.guard(when: in_combat, return: Error(InCombat))
  let in_world = start_place.world_id(place) == location.world_id
  let distance = distance_between(place, destination)
  use <- bool.guard(
    when: in_world
      && distance <. formula(tables:, id: nearest_formula).datafloat0,
    return: Error(TooNear),
  )
  use <- bool.guard(
    when: !taxi_access.transport_open(node:, faction:, level: player.true_level),
    return: Error(NotOpen),
  )
  Ok(Ride(
    node_id:,
    place: destination,
    fare: fare(tables:, tier: node.content_tier, in_world:, distance:),
  ))
}

/// The distance between two places in three dimensions, in 32 bits as the client computes it:
/// the squares of the differences of x and y added, then the square of the difference of z.
fn distance_between(from from: Place, to to: Place) -> Float {
  let difference = fn(left, right) {
    float32.difference(
      left: float32.rounded(value: left),
      right: float32.rounded(value: right),
    )
  }
  let dx = difference(start_place.x(from), start_place.x(to))
  let dy = difference(start_place.y(from), start_place.y(to))
  let dz = difference(start_place.z(from), start_place.z(to))
  let squares =
    float32.sum(
      left: float32.sum(
        left: float32.product(left: dx, right: dx),
        right: float32.product(left: dy, right: dy),
      ),
      right: float32.product(left: dz, right: dz),
    )
  // A sum of squares is never negative, so the root has no error case.
  float32.rounded(value: result.unwrap(float.square_root(squares), 0.0))
}

/// The fare in credits (`0x1404af1e0`): the tier times 1310's datafloat0 times 952's datafloat0,
/// plus the distance in the node's world or the tier times 1310's datafloat01 in another, cut to a
/// whole number.
fn fare(
  tables tables: table_store.Tables,
  tier tier: Int,
  in_world in_world: Bool,
  distance distance: Float,
) -> Int {
  let tier = float32.rounded(value: int.to_float(tier))
  let factor = formula(tables:, id: fare_factor_formula)
  let base =
    float32.product(
      left: float32.product(left: tier, right: factor.datafloat0),
      right: formula(tables:, id: tier_formula).datafloat0,
    )
  let addition = case in_world {
    True -> distance
    False -> float32.product(left: tier, right: factor.datafloat01)
  }
  float.truncate(float32.sum(left: addition, right: base))
}

/// The GameFormula row, which the table load checks for.
fn formula(
  tables tables: table_store.Tables,
  id id: Int,
) -> game_formula.GameFormula {
  case game_formula.get(tables:, id: GameFormulaId(id)) {
    Ok(row) -> row
    Error(Nil) ->
      panic as "the table load checks the rows of the rapid transport"
  }
}
