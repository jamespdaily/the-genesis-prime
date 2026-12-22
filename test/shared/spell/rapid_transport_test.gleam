//// The rapid transport's decision (`genesis_prime/shared/spell/rapid_transport.decide`): the
//// checks the client makes before it sends the request and the fare it shows, on the client's
//// own rows. Expected values come from these places.
//// - `CanRapidTransport` (`0x1404adfe0`): needs the node's TaxiNode row and its WorldLocation2
////   row; in the world of the node's location a straight-line distance below GameFormula 1323's
////   datafloat0 (200.0) refuses, so a distance of exactly 200.0 is allowed; in another world no
////   distance is read.
//// - `IsRapidTransportNodeOpen` (`0x1404ada70`): the node is of TaxiNode type 0 or 2 and its
////   taxiNodeFactionEnum fits the player (0 all, 1 Exile, 2 Dominion); it is open when `flags`
////   has bit 1, or by level (`IsNodeLevelUnlocked`, `0x1404af6b0`, asked with type 2). The
////   unit's set of unlocked nodes is not read.
//// - The level `IsRapidTransportNodeOpen` passes is the unit's own level at +0x38, which the
////   unit's level override (the mentored level) does not change: the decision reads the
////   player's `true_level`.
//// - The fare (`0x1404af1e0`): the node's contentTier x GameFormula 1310 datafloat0 (40.0) x
////   GameFormula 952 datafloat0 (132.75) as a 32-bit float, plus the straight-line distance in
////   the same world or the tier x GameFormula 1310 datafloat01 (2500.0) in another, truncated.
//// - The rows: TaxiNode 195 (type 2, flags 0, any faction, contentTier 7, autoUnlockLevel 39) at
////   WorldLocation2 27040 (World 1061, zone 1843, position 1650.125, -952.204345703125,
////   3746.7490234375); TaxiNode 8 (type 0, flags 1, contentTier 1) at 17238 (World 625);
////   TaxiNode 5 (type 0, flags 56, Exile, autoUnlockLevel 3) at 4552 (World 51); TaxiNode 6
////   (type 1, flags 57, Exile, autoUnlockLevel 3); TaxiNode 207 (type 2, Exile, autoUnlockLevel
////   3); TaxiNode 138 (type 1) has worldLocation2Id 0, which no row holds.
//// - In combat the press is refused (a marked guess: the client's CanRapidTransport does not
////   read the combat state, the server decides it).

import genesis_prime/data/table/id.{TaxiNodeId}
import genesis_prime/data/table/taxi_node
import genesis_prime/shared/player/taxi_access
import genesis_prime/shared/quest/prerequisite
import genesis_prime/shared/spell/rapid_transport.{
  type Refusal, type Ride, InCombat, NotOpen, TooNear, UnknownNode,
}
import genesis_prime/shared/unit/player_faction.{
  type PlayerFaction, Dominion, Exile,
}
import gleam/result
import support/fixture_tables
import support/place_support
import tools/owned_test

/// The node the fare rows read.
const far_node = 195

/// The world, zone and position of TaxiNode 195's WorldLocation2 27040.
const node_world = 1061

const node_zone = 1843

const node_x = 1650.125

const node_y = -952.204345703125

const node_z = 3746.7490234375

/// A world that holds none of the nodes used here.
const other_world = 3460

fn player(
  level level: Int,
  true_level true_level: Int,
  world_id world_id: Int,
) -> prerequisite.Player {
  prerequisite.Player(
    open_sets: [],
    race_id: 1,
    class_id: 1,
    level:,
    true_level:,
    path: 0,
    gender: 0,
    world_id:,
    zones: [],
    planes: prerequisite.starting_planes,
    zone_flags: [],
  )
}

/// The decision for a rider of the given level at the point of the World.
fn decided(
  node_id node_id: Int,
  world world: Int,
  x x: Float,
  z z: Float,
  faction faction: PlayerFaction,
  level level: Int,
  in_combat in_combat: Bool,
) -> Result(Ride, Refusal) {
  rapid_transport.decide(
    tables: fixture_tables.shared(),
    node_id:,
    place: place_support.at(
      world_id: world,
      world_zone_id: 1,
      x:,
      y: node_y,
      z:,
    ),
    faction:,
    player: player(level:, true_level: level, world_id: world),
    in_combat:,
  )
}

/// The decision for an Exile of level 50 who is not in combat, at the point.
fn from_point(
  node_id node_id: Int,
  world world: Int,
  x x: Float,
  z z: Float,
) -> Result(Ride, Refusal) {
  decided(node_id:, world:, x:, z:, faction: Exile, level: 50, in_combat: False)
}

pub fn rapid_transport_fare_in_same_world_adds_distance_test() -> Nil {
  use <- owned_test.run(10_000)
  // Tier 7: 7 x 40.0 x 132.75 = 37170. The rider stands 1000 units from the node on the
  // x axis: the fare adds the distance.
  let assert Ok(ride) =
    from_point(node_id: far_node, world: node_world, x: 650.125, z: node_z)
    as "a rider 1000 units from an open node is taken"
  assert ride.fare == 38_170 as "37170 plus a distance of 1000"
  assert ride.node_id == far_node as "the ride names the node"
  place_support.assert_place(
    place: ride.place,
    world: node_world,
    zone: node_zone,
    x: node_x,
    y: node_y,
    z: node_z,
    reason: "the ride leads to the node's WorldLocation2 row",
  )
  // The distance is in three dimensions: 300 along x and 400 along z is 500.
  let assert Ok(near) =
    from_point(
      node_id: far_node,
      world: node_world,
      x: node_x -. 300.0,
      z: node_z -. 400.0,
    )
  assert near.fare == 37_670
    as "37170 plus a distance of 500 (a 3-4-5 triangle)"
  // The fare is truncated: 37170 plus 1000.5 is 38170.5.
  let assert Ok(half) =
    from_point(node_id: far_node, world: node_world, x: 649.625, z: node_z)
  assert half.fare == 38_170 as "a fare of 38170.5 is truncated to 38170"
}

pub fn rapid_transport_fare_in_other_world_adds_tier_constant_test() -> Nil {
  use <- owned_test.run(10_000)
  // 37170 plus tier 7 x GameFormula 1310's datafloat01 (2500.0) = 54670, wherever the
  // rider stands.
  let assert Ok(ride) =
    from_point(node_id: far_node, world: other_world, x: 0.0, z: 0.0)
    as "a rider in another world is taken"
  assert ride.fare == 54_670 as "37170 plus 7 x 2500"
  // Another node: tier 1 (TaxiNode 8): 1 x 40.0 x 132.75 = 5310, plus 2500.
  let assert Ok(small) =
    from_point(node_id: 8, world: other_world, x: 0.0, z: 0.0)
  assert small.fare == 7810 as "5310 plus 1 x 2500"
  // The same x and z as the node's, in another world, are no distance: it is not read.
  let assert Ok(same_point) =
    from_point(node_id: far_node, world: other_world, x: node_x, z: node_z)
  assert same_point.fare == 54_670
    as "in another world the point's distance is not read"
}

pub fn rapid_transport_refused_nearer_than_200_units_in_same_world_test() -> Nil {
  use <- owned_test.run(10_000)
  // GameFormula 1323's datafloat0 is 200.0: below it the client refuses; at it, it allows.
  assert from_point(
      node_id: far_node,
      world: node_world,
      x: node_x -. 199.9,
      z: node_z,
    )
    == Error(TooNear)
    as "199.9 units is nearer than 200.0"
  let assert Ok(at_limit) =
    from_point(
      node_id: far_node,
      world: node_world,
      x: node_x -. 200.0,
      z: node_z,
    )
    as "exactly 200.0 units is not below 200.0"
  assert at_limit.fare == 37_370 as "37170 plus a distance of 200"
  let assert Ok(beyond) =
    from_point(
      node_id: far_node,
      world: node_world,
      x: node_x -. 200.1,
      z: node_z,
    )
    as "200.1 units is not below 200.0"
  assert beyond.fare == 37_370 as "37170 plus 200.1, truncated"
  // On the node itself.
  assert from_point(node_id: far_node, world: node_world, x: node_x, z: node_z)
    == Error(TooNear)
    as "standing at the node is nearer than 200.0"
}

pub fn rapid_transport_refused_in_combat_test() -> Nil {
  use <- owned_test.run(10_000)
  // A marked guess: the client's checks do not read the combat state; the server refuses a
  // press made in combat with the same answer as any refused node.
  assert decided(
      node_id: far_node,
      world: other_world,
      x: 0.0,
      z: 0.0,
      faction: Exile,
      level: 50,
      in_combat: True,
    )
    == Error(InCombat)
    as "a player in combat is refused"
  assert result.is_ok(decided(
    node_id: far_node,
    world: other_world,
    x: 0.0,
    z: 0.0,
    faction: Exile,
    level: 50,
    in_combat: False,
  ))
    as "the same player out of combat is taken"
}

pub fn rapid_transport_uses_real_level_not_mentored_level_test() -> Nil {
  use <- owned_test.run(10_000)
  let decided_for = fn(player) {
    rapid_transport.decide(
      tables: fixture_tables.shared(),
      node_id: far_node,
      place: place_support.at(
        world_id: other_world,
        world_zone_id: 1,
        x: 0.0,
        y: 0.0,
        z: 0.0,
      ),
      faction: Exile,
      player:,
      in_combat: False,
    )
  }
  // TaxiNode 195 opens at level 39. A player of level 39 mentored down to 10 is taken: the
  // client passes the unit's own level, not the override.
  assert result.is_ok(
    decided_for(player(level: 10, true_level: 39, world_id: other_world)),
  )
    as "a level-39 player mentored to 10 opens the node by level"
  // The reverse: an override above the node's level does not open it for a player whose own
  // level is below.
  assert decided_for(player(level: 50, true_level: 38, world_id: other_world))
    == Error(NotOpen)
    as "an override of 50 over an own level of 38 does not open the node"
}

pub fn rapid_transport_node_open_by_client_rule_ignores_held_set_test() -> Nil {
  use <- owned_test.run(10_000)
  // The decision takes no set of unlocked nodes: a node the player holds is not open by that,
  // and a node the player does not hold is open by the client's own rule alone.
  let from = fn(node_id, faction, level) {
    decided(
      node_id:,
      world: other_world,
      x: 0.0,
      z: 0.0,
      faction:,
      level:,
      in_combat: False,
    )
  }
  // Flags bit 1 (TaxiNode 8, type 0, no unlock level, any faction): open to every player.
  assert result.is_ok(from(8, Exile, 1))
    as "a type 0 node with flags bit 1 is open"
  assert result.is_ok(from(8, Dominion, 1))
    as "and to a Dominion player, its faction value being 0"
  // Level (TaxiNode 5, type 0, flags 56, Exile, autoUnlockLevel 3).
  assert result.is_ok(from(5, Exile, 3)) as "a node is open at its unlock level"
  assert from(5, Exile, 2) == Error(NotOpen)
    as "and not below it, its flags having no bit 1"
  // Faction.
  assert from(5, Dominion, 50) == Error(NotOpen)
    as "an Exile node is not open to a Dominion player of any level"
  // Type: TaxiNode 6 is type 1, taxi only, with flags bit 1 and a level the player has.
  assert from(6, Exile, 50) == Error(NotOpen)
    as "a type 1 node is no rapid transport node, its flags bit 1 or not"
  // Type 2 by level (TaxiNode 195, autoUnlockLevel 39, any faction).
  assert result.is_ok(from(far_node, Dominion, 39))
    as "a type 2 node is open by level"
  assert from(far_node, Dominion, 38) == Error(NotOpen) as "and not below it"
  // A node the tables do not hold.
  assert from(99_999, Exile, 50) == Error(UnknownNode)
    as "a node without a TaxiNode row is unknown"
  assert from(138, Exile, 50) == Error(UnknownNode)
    as "a node without a WorldLocation2 row is unknown"
}

pub fn level_unlocked_serves_taxi_and_transport_test() -> Nil {
  use <- owned_test.run(10_000)
  // `IsNodeLevelUnlocked` (`0x1404af6b0`): autoUnlockLevel not 0, the node's type 0 or the
  // type asked, and the level at least autoUnlockLevel. The taxi checks ask with type 1 and
  // the rapid transport checks with type 2.
  let unlocked = fn(id, level, for_type) {
    let assert Ok(node) =
      taxi_node.get(tables: fixture_tables.shared(), id: TaxiNodeId(id))
      as "the fixture holds the node"
    taxi_access.level_unlocked(node:, level:, for_type:)
  }
  // TaxiNode 5: type 0, autoUnlockLevel 3: open for both askers.
  assert unlocked(5, 3, 1) && unlocked(5, 3, 2)
    as "a type 0 node opens for taxis and for transports at its level"
  assert !unlocked(5, 2, 1) && !unlocked(5, 2, 2) as "and for neither below it"
  // TaxiNode 6: type 1, autoUnlockLevel 3: taxis only.
  assert unlocked(6, 3, 1) as "a type 1 node opens for taxis"
  assert !unlocked(6, 50, 2) as "and never for transports"
  // TaxiNode 207: type 2, autoUnlockLevel 3: transports only.
  assert unlocked(207, 3, 2) as "a type 2 node opens for transports"
  assert !unlocked(207, 50, 1) as "and never for taxis"
  // TaxiNode 8: autoUnlockLevel 0 opens by no level.
  assert !unlocked(8, 50, 1) && !unlocked(8, 50, 2)
    as "a node with no unlock level opens by no level"
}
