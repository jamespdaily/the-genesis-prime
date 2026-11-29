//// The player's movement on the game connection (genesis_prime/game/connection):
//// 0x637 of the body and of the ghost and the other movement messages taken
//// from inside 0x038C, the tells to the map and to the creatures that fight the
//// player, and the move sent to the players who see it.
////
//// - **A refused message** (a command the client's own code never sends, or a move
////   speed setting above 2) ends the
////   connection: an error line, the last good place saved, nothing written.

import genesis_prime/game/connection/state.{type Session} as connection_state
import genesis_prime/game/in_world_move
import genesis_prime/game/intent/unit as intent_unit
import genesis_prime/game/move_stamp
import genesis_prime/game/movement
import genesis_prime/game/player_life
import genesis_prime/game/start_place.{type Place}
import genesis_prime/game/world_entry
import genesis_prime/game/zone_welcome
import genesis_prime/link/exchange.{type Request, Continue, TellMoved}
import genesis_prime/map/message as map_message
import genesis_prime/message/player_movement.{type PlayerMovement}
import genesis_prime/message/relayed_movement.{type RelayedMovement}
import genesis_prime/shared/hit_radius
import genesis_prime/shared/server_clock
import genesis_prime/step.{
  type ConnectionEffect, type Effect, type Now, LogInfo, OwnEffect,
}
import genesis_prime/unit/out.{type Out}
import genesis_prime/unit/readiness
import genesis_prime/unit/rules.{type UnitRules}
import genesis_prime/unit/state as unit_state
import gleam/int
import gleam/list
import gleam/option.{type Option, None}
import gleam/set

/// What the player's movement messages do, taken from inside 0x038C, in the
/// world (genesis_prime/game/movement): the movement keeps the place or
/// refuses, and a refusal ends the connection.
pub fn movement_message(
  session session: Session,
  now now: Now,
  entered entered: unit_state.State,
  movement movement: intent_unit.Movement,
  followed followed: ZoneFollowed,
) -> exchange.Handled(Session) {
  case movement, player_life.state(life: entered.life), entered.readiness {
    intent_unit.PlayerMoved(moves:), player_life.Dead, _
    | intent_unit.PlayerMoved(moves:),
      player_life.Alive,
      readiness.InWorldLoading
    | intent_unit.PlayerMoved(moves:), player_life.Alive, readiness.Placed(..)
    -> dropped_moving(session:, now:, entered:, moves:)
    intent_unit.PlayerMoved(..), player_life.Alive, readiness.ClientLoading
    | intent_unit.PlayerMoved(..), player_life.Alive, readiness.ClientReady
    | intent_unit.ControlEchoed(..), _, _
    | intent_unit.ZoneChanged(..), _, _
    | intent_unit.WorldEntryOptionsSent(..), _, _
    | intent_unit.SpeedChosen(..), _, _
    | intent_unit.TerrainReady(..), _, _
    | intent_unit.ImpactSeverityReported(..), _, _
    | intent_unit.FellBelowFloor(..), _, _
    -> body_moving(session:, now:, entered:, movement:, followed:)
  }
}

/// What the host does when the client reports its zone: the character takes the unit's report
/// of `world_zone_id` and decides what the zone channel writes and whom it tells. The host
/// above this module supplies it, since the character's host imports the unit's receivers that
/// import this module.
pub type ZoneFollowed =
  fn(Session, Now, unit_state.State, Int, movement.ReportedBy) ->
    #(Session, List(Effect(ConnectionEffect(Request))))

/// A movement message of the player's body, taken by the movement rule.
fn body_moving(
  session session: Session,
  now now: Now,
  entered entered: unit_state.State,
  movement movement: intent_unit.Movement,
  followed followed: ZoneFollowed,
) -> exchange.Handled(Session) {
  case movement.take(state: entered.movement, movement:) {
    Ok(movement.Kept(state:)) ->
      Continue(moving(session:, now:, entered:, state:), [])
    Ok(movement.Echoed(state:, echo_value:)) ->
      Continue(
        moving(
          session:,
          now:,
          entered: unit_state.State(
            ..entered,
            readiness: in_world_move.echoed(
              readiness: entered.readiness,
              echo_value:,
            ),
          ),
          state:,
        ),
        [],
      )
    Ok(movement.Reported(state:, world_zone_id:, by:)) -> {
      let session = moving(session:, now:, entered:, state:)
      let #(session, ready) = case
        by,
        readiness.told_ready(readiness: entered.readiness)
      {
        movement.ReportedByTerrainReady, False ->
          tells_the_map_ready(session:, entered:)
        movement.ReportedByTerrainReady, True
        | movement.ReportedByZoneChanged(..), _
        -> #(session, [])
      }
      let #(session, written) =
        followed(session, now, entered, world_zone_id, by)
      let welcomes = session.settings.zone_welcomes
      let welcome = case by {
        movement.ReportedByTerrainReady ->
          zone_welcome.on_terrain_loaded(welcomes:, world_zone_id:)
        movement.ReportedByZoneChanged(old_world_zone_id:) ->
          zone_welcome.on_zone_changed(
            welcomes:,
            old_world_zone_id:,
            new_world_zone_id: world_zone_id,
          )
      }
      let session = connection_state.moved(session:, now:)
      Continue(
        session,
        list.flatten([
          ready,
          written,
          list.map(welcome, fn(inner) {
            connection_state.to_client(session:, inner:)
          }),
        ]),
      )
    }
    Ok(movement.Relayed(state:, place:, commands:, unrelayed:)) -> {
      let new_kinds =
        list.filter(unrelayed, fn(kind) {
          !set.contains(entered.unrelayed_logged, kind)
        })
      let move_seq = case commands {
        [] -> entered.move_seq
        [_, ..] -> entered.move_seq + 1
      }
      let session =
        moving(
          session:,
          now:,
          entered: unit_state.State(
            ..entered,
            move_seq:,
            unrelayed_logged: list.fold(
              new_kinds,
              entered.unrelayed_logged,
              set.insert,
            ),
          ),
          state:,
        )
      // A move that changed the position can reach a marker (the client sends nothing
      // for a place), so the objectives are settled against it.
      let session = case
        changed_position(
          from: movement.place(state: entered.movement),
          to: place,
        )
      {
        True -> connection_state.moved(session:, now:)
        False -> session
      }
      Continue(
        session,
        list.flatten([
          list.map(new_kinds, fn(kind) {
            connection_state.log(
              session:,
              level: LogInfo,
              text: "kind "
                <> int.to_string(kind)
                <> " of 0x0637 is not relayed to the players who see this one",
            )
          }),
          case commands {
            [] -> []
            [_, ..] ->
              list.flatten([
                [
                  // The player's unit, the place the movement now keeps and the
                  // move's sequence number, for the map to decide who sees whom and
                  // whose ring the player stands in.
                  connection_state.tells_the_map(
                    entered:,
                    request: TellMoved(
                      unit: entered.address,
                      place:,
                      seq: move_seq,
                    ),
                  ),
                ],
                sends_the_move_to_the_viewers(entered:, now:, commands:),
                list.map(player_life.fighters(life: entered.life), fn(fighter) {
                  tells_a_fighter_the_place(
                    entered:,
                    fighter:,
                    place:,
                    seq: move_seq,
                    hit_radius: hit_radius.of_playing(
                      tables: session.settings.tables,
                      race_id: entered.identity.race_id,
                    ),
                  )
                }),
              ])
          },
        ]),
      )
    }
    Error(refusal) ->
      connection_state.end_for(session:, now:, text: movement.describe(refusal))
  }
}

/// Whether the two places differ in the world or the position; the way the player
/// faces does not count.
fn changed_position(from from: Place, to to: Place) -> Bool {
  start_place.world_id(from) != start_place.world_id(to)
  || start_place.x(from) != start_place.x(to)
  || start_place.y(from) != start_place.y(to)
  || start_place.z(from) != start_place.z(to)
}

/// A 0x637 that is not the body's to take: while the player is dead it moves its ghost,
/// the client's controlled unit, and before the client has taken the server's move of
/// its player (`readiness.Placed`) it comes from the old place. It is checked as the
/// body's and dropped (`movement.dropped_moved`), so the body's place,
/// the map, the viewers and the fighters are told nothing and the move sequence number
/// does not grow. A command its code never sends ends the connection.
fn dropped_moving(
  session session: Session,
  now now: Now,
  entered entered: unit_state.State,
  moves moves: PlayerMovement,
) -> exchange.Handled(Session) {
  case movement.dropped_moved(state: entered.movement, moves:) {
    Ok(Nil) -> Continue(session, [])
    Error(refusal) ->
      connection_state.end_for(session:, now:, text: movement.describe(refusal))
  }
}

/// The session with the player's movement replaced, after the creatures that face the player
/// have taken the yaw they show at the place it leaves (`world_entry.with_creatures_resolved`).
fn moving(
  session session: Session,
  now now: Now,
  entered entered: unit_state.State,
  state state: movement.State,
) -> Session {
  connection_state.with_entered(session:, change: fn(_) {
    unit_state.State(
      ..world_entry.with_creatures_resolved(entered:, now_ms: now.monotonic_ms),
      movement: state,
    )
  })
}

/// The tell to a creature that holds the player on its threat list of the place the
/// player stands at, the move's sequence number and the hit radius of the player's race,
/// through the player's map.
pub fn tells_a_fighter_the_place(
  entered entered: unit_state.State,
  fighter fighter: #(Int, Int),
  place place: Place,
  seq seq: Int,
  hit_radius hit_radius: Float,
) -> Effect(ConnectionEffect(Request)) {
  connection_state.tells_the_creature(
    entered:,
    unit_id: fighter.0,
    life: fighter.1,
    payload: map_message.TargetMoved(place:, seq:, hit_radius:),
  )
}

/// The stay's first 0xF2: the player is ready, and its map is told `Ready`, so a
/// creature may fight it from now on.
fn tells_the_map_ready(
  session session: Session,
  entered entered: unit_state.State,
) -> #(Session, List(Effect(ConnectionEffect(Request)))) {
  #(
    connection_state.with_entered(session:, change: fn(entered) {
      unit_state.State(
        ..entered,
        readiness: readiness.terrain_loaded(readiness: entered.readiness),
      )
    }),
    [
      connection_state.tells_the_map(
        entered:,
        request: exchange.TellReady(
          unit: entered.address,
          seq: entered.move_seq,
        ),
      ),
    ],
  )
}

/// The move sent to each connection that sees the player, as chunks of at most 31
/// relayed commands each, in order, each stamped with the generation the
/// player's copy of its viewers holds for that viewer and sent to that viewer's unit and with the map's clock at the
/// time of the input (`map.server_time`, from the origin `Joined` carried): a send
/// through the registry that the shell makes with no answer. None when no player
/// sees this one. This is the only place a move is told to a player
/// (genesis_prime/game/move_stamp).
pub fn sends_the_move_to_the_viewers(
  entered entered: unit_state.State,
  now now: Now,
  commands commands: List(RelayedMovement),
) -> List(Effect(ConnectionEffect(Request))) {
  let server_time_ms =
    server_clock.server_time(
      origin_ms: entered.clock_origin_ms,
      monotonic_ms: now.monotonic_ms,
    )
  list.flat_map(connection_state.sorted_viewers(entered:), fn(viewer) {
    list.map(
      move_stamp.moves(
        unit_id: entered.unit_id,
        generation: { viewer.1 }.generation,
        server_time_ms:,
        commands:,
      ),
      fn(move) {
        OwnEffect(step.Tell(
          to: step.Unit(viewer.0),
          request: exchange.TellMove(move:),
        ))
      },
    )
  })
}

/// The zone the client reported, which the character follows (the chat's zone channel).
pub type ZoneReport {
  ZoneReport(world_zone_id: Int, by: movement.ReportedBy)
}

/// What the unit's movement rule decided for one message: the unit it leaves, what it does before
/// the character follows the zone the client reported, that zone, and what it does after.
pub type Taken {
  Taken(
    state: unit_state.State,
    before: List(Out),
    zone: Option(ZoneReport),
    after: List(Out),
  )
}

/// The movement message `movement` as the unit takes it, from its state alone.
pub fn take(
  entered entered: unit_state.State,
  rules _rules: UnitRules,
  now _now: Now,
  movement _movement: intent_unit.Movement,
) -> Taken {
  Taken(state: entered, before: [], zone: None, after: [])
}
