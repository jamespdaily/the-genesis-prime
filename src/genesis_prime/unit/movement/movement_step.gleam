//// The player's movement in the unit's rule (genesis_prime/unit/state): 0x637 of the body and of
//// the ghost and the other movement messages taken from inside 0x038C, the tells to the map and
//// to the creatures that fight the player, and the move sent to the players who see it.
////
//// ```
//// movement message, unit state ─ take ─▶ #(state, outs)
////   the map told the player is ready, and the 0x638 of each creature and platform that moves written again (a stay's first 0xF2),
////   the zone the client reported, told to the character (the chat's zone channel follows it)
////   and, after a change, to the map as `Moved` (public events count players by zone),
////   the zone's welcome, the move told to the map, the viewers and the fighters,
////   and the `Moved` event for the character
//// ```
////
//// - **The stay's first 0xF2 writes each moving creature and platform again from where it is now**
////   (`frames.moving_paths_framed`). The entry holds these frames and writes them after the burst, and the client
////   starts a walk when it handles the frame (`movement_command.kind_5.timing`), so it shows the unit behind the
////   server's place for the whole stay; a 0x638 needs no reset to replace a running movement
////   (`opcode.0x638.replaces_running_movement`; read from the client's code, not run live). A later 0xF2, a zone change
////   and a placed unit whose readiness before was ready write none.
//// - **A refused message** (a command the client's own code never sends, or a move
////   speed setting above 2) ends the connection: an `End` out with the refusal's sentence, the
////   last good place saved, nothing written.
//// - **A move that changed the position, and a zone report, can reach a marker** (the client
////   sends nothing for a place), so the unit tells the character `Moved` with the facts it reads
////   after the move (genesis_prime/shared/unit/unit_facts).

import genesis_prime/character/message as character_message
import genesis_prime/data/message/player_movement.{type PlayerMovement}
import genesis_prime/data/message/relayed_movement.{type RelayedMovement}
import genesis_prime/data/table/loader/store as table_store
import genesis_prime/data/world/dungeon
import genesis_prime/data/world/start_place.{type Place}
import genesis_prime/map/message as map_message
import genesis_prime/platform/step/step.{type Now, LogInfo}
import genesis_prime/shared/combat/hit_radius
import genesis_prime/shared/player/zone_welcome
import genesis_prime/shared/server_clock
import genesis_prime/shared/spell/crowd_control
import genesis_prime/shared/spell/ride
import genesis_prime/shared/unit/move_stamp
import genesis_prime/unit/combat_log_options
import genesis_prime/unit/intent/unit as intent_unit
import genesis_prime/unit/life/player_life
import genesis_prime/unit/movement/departures
import genesis_prime/unit/movement/in_world_move
import genesis_prime/unit/movement/movement
import genesis_prime/unit/movement/portal
import genesis_prime/unit/out.{type Out}
import genesis_prime/unit/readiness
import genesis_prime/unit/sight/frames
import genesis_prime/unit/state as unit_state
import genesis_prime/unit/tell as unit_tell
import genesis_prime/unit/unit_settings.{type UnitSettings}
import gleam/bool
import gleam/int
import gleam/list
import gleam/option.{type Option, None, Some}
import gleam/set

/// The zone the client reported, which the character follows (the chat's zone channel).
type ZoneReport {
  ZoneReport(world_zone_id: Int, by: movement.ReportedBy)
}

/// What the unit's movement rule decided for one message: the move speed setting it accepted,
/// the unit it leaves, what it does before the character follows the zone the client reported,
/// that zone, and what it does after.
type Taken {
  Taken(
    chosen: Option(Int),
    state: unit_state.State,
    before: List(Out),
    zone: Option(ZoneReport),
    after: List(Out),
  )
}

/// What the player's movement messages do, taken from inside 0x038C, in the world
/// (genesis_prime/unit/movement/movement): the movement keeps the place or refuses, and a refusal ends
/// the connection. A zone the client reported is told to the character between what the unit does
/// before and after it, with the facts the unit read before the message. The third value is
/// the move speed setting the movement rule accepted from a 0x063B, which the sprint follows.
pub fn take(
  entered entered: unit_state.State,
  unit_settings unit_settings: UnitSettings,
  now now: Now,
  movement movement: intent_unit.Movement,
) -> #(unit_state.State, List(Out), Option(Int)) {
  let taken = decided(entered:, unit_settings:, now:, movement:)
  #(
    taken.state,
    list.flatten([
      taken.before,
      zone_told(entered:, unit_settings:, now:, zone: taken.zone),
      taken.after,
    ]),
    taken.chosen,
  )
}

/// The zone the client reported, told to the character as the event it opens, with the facts of
/// the unit `entered` as it was before the message.
fn zone_told(
  entered entered: unit_state.State,
  unit_settings unit_settings: UnitSettings,
  now now: Now,
  zone zone: Option(ZoneReport),
) -> List(Out) {
  case zone {
    None -> []
    Some(ZoneReport(world_zone_id:, by:)) -> [
      out.ToCharacter(
        message: character_message.Event(
          from: entered.address,
          facts: unit_state.event_facts_of(
            entered:,
            tables: unit_settings.tables,
            now:,
          ),
          event: case by {
            movement.ReportedByTerrainReady ->
              character_message.TerrainReady(world_zone_id:)
            movement.ReportedByZoneChanged(..) ->
              character_message.ZoneChanged(world_zone_id:)
          },
        ),
      ),
    ]
  }
}

fn decided(
  entered entered: unit_state.State,
  unit_settings unit_settings: UnitSettings,
  now now: Now,
  movement movement: intent_unit.Movement,
) -> Taken {
  let held_states = unit_state.own_control(entered:).held_states
  let held =
    held_states != []
    && movement.held(
      held: held_states,
      stopped_by: crowd_control.stopping_mask(tables: unit_settings.tables),
    )
  case movement, speaks_of_the_body(entered:), held {
    intent_unit.PlayerMoved(moves:), False, _ ->
      dropped_moving(entered:, moves:, drop: movement.dropped_moved)
    intent_unit.PlayerMoved(moves:), True, True ->
      dropped_moving(entered:, moves:, drop: movement.held_moved)
    intent_unit.PlayerMoved(..), True, False
    | intent_unit.ControlEchoed(..), _, _
    | intent_unit.ZoneChanged(..), _, _
    | intent_unit.SpeedChosen(..), _, _
    | intent_unit.TerrainReady(..), _, _
    | intent_unit.ImpactSeverityReported(..), _, _
    | intent_unit.FellBelowFloor(..), _, _
    -> body_moving(entered:, unit_settings:, now:, movement:)
    intent_unit.WorldEntryOptionsSent(options:), _, _ ->
      options_kept(
        entered:,
        combat_log: combat_log_options.world_entry(
          hides_other_players: options.combat_log_hides_other_players,
          hidden_kinds: options.combat_log_hidden_kinds,
        ),
      )
    intent_unit.CombatLogFlagSent(flag:), _, _ ->
      options_kept(
        entered:,
        combat_log: combat_log_options.flag_chosen(
          options: entered.combat_log,
          word: flag.hides_other_players,
        ),
      )
    intent_unit.CombatLogKindsSent(kinds:), _, _ ->
      options_kept(
        entered:,
        combat_log: combat_log_options.kinds_chosen(
          options: entered.combat_log,
          word: kinds.hidden_kinds,
        ),
      )
  }
}

/// The combat log options the client sent, kept on the unit: they move nothing, and
/// `combat_log_options.shows` reads them where an entry is written.
fn options_kept(
  entered entered: unit_state.State,
  combat_log combat_log: combat_log_options.Options,
) -> Taken {
  Taken(
    chosen: None,
    state: unit_state.State(..entered, combat_log:),
    before: [],
    zone: None,
    after: [],
  )
}

/// Whether what the client says of where it is concerns the player's body where the server
/// keeps it: while the player is dead it speaks of its ghost, and one the server has placed,
/// or that loads after a Holocrypt, may still speak of the old place (`dropped_moving`).
fn speaks_of_the_body(entered entered: unit_state.State) -> Bool {
  case player_life.state(life: entered.life), entered.readiness {
    player_life.Alive, readiness.ClientLoading
    | player_life.Alive, readiness.ClientReady
    -> True
    player_life.Alive, readiness.InWorldLoading
    | player_life.Alive, readiness.Placed(..)
    | player_life.Dead, _
    -> False
  }
}

/// The map is told the kept place in its new zone, as after a move, since a player who stands
/// still sends no 0x637 (`opcode.0x637`). It sends nobody a movement.
fn tells_the_map_the_zone(entered entered: unit_state.State) -> List(Out) {
  use <- bool.guard(when: !speaks_of_the_body(entered:), return: [])
  [
    unit_tell.to_the_map(told: map_message.Moved(
      unit: entered.address,
      place: movement.place(state: entered.movement),
      seq: entered.move_seq,
    )),
  ]
}

/// A movement message of the player's body, taken by the movement rule.
fn body_moving(
  entered entered: unit_state.State,
  unit_settings unit_settings: UnitSettings,
  now now: Now,
  movement movement: intent_unit.Movement,
) -> Taken {
  case movement.take(state: entered.movement, movement:) {
    Ok(movement.Kept(state:)) ->
      Taken(
        chosen: None,
        state: moving(entered:, now:, state:),
        before: [],
        zone: None,
        after: [],
      )
    Ok(movement.Chosen(state:, setting:)) ->
      Taken(
        chosen: Some(setting),
        state: moving(entered:, now:, state:),
        before: [],
        zone: None,
        after: [],
      )
    Ok(movement.Echoed(state:, echo_value:)) ->
      Taken(
        chosen: None,
        state: moving(
          entered: unit_state.State(
            ..entered,
            readiness: in_world_move.echoed(
              readiness: entered.readiness,
              echo_value:,
            ),
          ),
          now:,
          state:,
        ),
        before: [],
        zone: None,
        after: [],
      )
    Ok(movement.Reported(state:, world_zone_id:, by:)) -> {
      let moved = moving(entered:, now:, state:)
      let #(told_ready, ready) = case
        by,
        readiness.told_ready(readiness: entered.readiness)
      {
        movement.ReportedByTerrainReady, False -> #(
          unit_state.State(
            ..moved,
            readiness: readiness.terrain_loaded(readiness: moved.readiness),
          ),
          [
            unit_tell.to_the_map(told: map_message.Ready(
              unit: entered.address,
              seq: entered.move_seq,
            )),
            ..list.map(
              frames.moving_paths_framed(
                entered: moved,
                now_ms: now.monotonic_ms,
              ),
              out.Write,
            )
          ],
        )
        movement.ReportedByZoneChanged(..), _ -> #(
          moved,
          tells_the_map_the_zone(entered: moved),
        )
        movement.ReportedByTerrainReady, True -> #(moved, [])
      }
      let welcomes = unit_settings.zone_welcomes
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
      Taken(
        chosen: None,
        state: told_ready,
        before: ready,
        zone: Some(ZoneReport(world_zone_id:, by:)),
        after: list.append(list.map(welcome, out.Write), [
          moved_event(entered: told_ready, unit_settings:, now:),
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
      let moved =
        moving(
          entered: unit_state.State(
            ..entered,
            move_seq:,
            unrelayed_logged: list.fold(
              new_kinds,
              entered.unrelayed_logged,
              set.insert,
            ),
          ),
          now:,
          state:,
        )
      let from = movement.place(state: entered.movement)
      let changed = changed_position(from:, to: place)
      // A move that changed the position can walk into or out of a dungeon entrance, and can
      // take the player below a dungeon's fall height.
      let #(moved, left) = case changed {
        True -> {
          let #(moved, walked) =
            portal.walked(
              entered: moved,
              tables: unit_settings.tables,
              from:,
              to: place,
            )
          let #(moved, fallen) =
            fell(entered: moved, tables: unit_settings.tables, to: place)
          #(moved, list.append(walked, fallen))
        }
        False -> #(moved, [])
      }
      Taken(
        chosen: None,
        state: moved,
        before: [],
        zone: None,
        after: list.flatten([
          list.map(new_kinds, fn(kind) {
            out.Log(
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
                  unit_tell.to_the_map(told: map_message.Moved(
                    unit: entered.address,
                    place:,
                    seq: move_seq,
                  )),
                ],
                sends_the_move_to_the_viewers(entered: moved, now:, commands:),
                list.map(player_life.fighters(life: entered.life), fn(fighter) {
                  tells_a_fighter_the_place(
                    entered:,
                    fighter:,
                    place:,
                    seq: move_seq,
                    hit_radius: hit_radius.of_playing(
                      tables: unit_settings.tables,
                      race_id: entered.identity.race_id,
                    ),
                  )
                }),
              ])
          },
          // It can also reach a marker (the client sends nothing for a place), so the
          // objectives are settled against it.
          case changed {
            True ->
              list.append(left, [
                moved_event(entered: moved, unit_settings:, now:),
              ])
            False -> []
          },
        ]),
      )
    }
    Error(refusal) -> refused(entered:, refusal:)
  }
}

/// The departure a move below a dungeon's fall height starts, back to the dungeon's start
/// inside the same copy, unless the player is already leaving: the client keeps reporting
/// the fall until the move takes it.
fn fell(
  entered entered: unit_state.State,
  tables tables: table_store.Tables,
  to to: Place,
) -> #(unit_state.State, List(Out)) {
  case entered.departing, dungeon.fall_landing(tables:, place: to) {
    None, Ok(landing) -> departures.begin(entered:, to: landing)
    None, Error(Nil) | Some(_), _ -> #(entered, [])
  }
}

/// The unit's tell to the character that the player's position, zone or terrain changed, with
/// the facts the unit reads now.
fn moved_event(
  entered entered: unit_state.State,
  unit_settings unit_settings: UnitSettings,
  now now: Now,
) -> Out {
  out.ToCharacter(character_message.Event(
    from: entered.address,
    facts: unit_state.event_facts_of(
      entered:,
      tables: unit_settings.tables,
      now:,
    ),
    event: character_message.Moved,
  ))
}

/// A message the movement rule refuses: the unit as it was, and the end of the connection.
fn refused(
  entered entered: unit_state.State,
  refusal refusal: movement.Refusal,
) -> Taken {
  Taken(
    chosen: None,
    state: entered,
    before: [out.End(text: movement.describe(refusal), notice: None)],
    zone: None,
    after: [],
  )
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
/// the client's controlled unit, before the client has taken the server's move of
/// its player (`readiness.Placed`) it comes from the old place, and while the player holds
/// a state that stops movement (`movement.held`) its client moves nothing, so a move that
/// still arrives was sent before the state took hold (guess: it is dropped as a ghost's
/// is, not refused with the connection ended; the client's own movement check is
/// `0x14045e630`). `drop` checks it as the body's and drops it
/// (`movement.dropped_moved`, or `movement.held_moved` for a held player, which keeps the
/// state flags), so the body's place, the map, the viewers and the fighters are told
/// nothing and the move sequence number does not grow. A command its code never sends ends
/// the connection.
fn dropped_moving(
  entered entered: unit_state.State,
  moves moves: PlayerMovement,
  drop drop: fn(movement.State, PlayerMovement) ->
    Result(movement.State, movement.Refusal),
) -> Taken {
  case drop(entered.movement, moves) {
    Ok(state) ->
      Taken(
        chosen: None,
        state: unit_state.State(..entered, movement: state),
        before: [],
        zone: None,
        after: [],
      )
    Error(refusal) -> refused(entered:, refusal:)
  }
}

/// The unit with the player's movement replaced, after the creatures that face the player
/// have taken the yaw they show at the place it leaves (`unit_state.with_facers_resolved`).
fn moving(
  entered entered: unit_state.State,
  now now: Now,
  state state: movement.State,
) -> unit_state.State {
  unit_state.State(
    ..unit_state.with_facers_resolved(
      entered:,
      unit_id: entered.unit_id,
      now_ms: now.monotonic_ms,
    ),
    movement: state,
  )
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
) -> Out {
  unit_tell.creature(
    entered:,
    unit_id: fighter.0,
    life: fighter.1,
    payload: map_message.TargetMoved(place:, seq:, hit_radius:),
  )
}

/// The move sent to each connection that sees the player, as chunks of at most 31
/// relayed commands each, in order, each stamped with the generation the player's copy of its
/// viewers holds for that viewer and sent to that viewer's unit and with the map's clock at the
/// time of the input (`map.server_time`, from the origin `Joined` carried): a send
/// through the registry that the shell makes with no answer. None when no player
/// sees this one. Each says the ride the player is on and the place it stands at now
/// (genesis_prime/shared/unit/move_stamp).
pub fn sends_the_move_to_the_viewers(
  entered entered: unit_state.State,
  now now: Now,
  commands commands: List(RelayedMovement),
) -> List(Out) {
  sends_the_move_of_a_ride(
    entered:,
    now:,
    commands:,
    ride: ride.riding(state: entered.cast.ride),
  )
}

/// The ride as the viewers of the player are told it: the mount takes the player's level and
/// faction.
pub fn ridden(
  entered entered: unit_state.State,
  ride ride: ride.Ride,
) -> ride.Ridden {
  ride.Ridden(
    ride:,
    level: unit_state.level_of(entered:),
    faction_id: entered.unit.tail.faction_id,
  )
}

/// The same with the ride `ride`, which a start and an end of a ride name: the player's cast
/// state holds the new ride while an old one's end is carried out. This is the only place a
/// move is told to a player.
pub fn sends_the_move_of_a_ride(
  entered entered: unit_state.State,
  now now: Now,
  commands commands: List(RelayedMovement),
  ride ride: Option(ride.Ride),
) -> List(Out) {
  let server_time_ms =
    server_clock.server_time(
      origin_ms: entered.clock_origin_ms,
      monotonic_ms: now.monotonic_ms,
    )
  let told = option.map(ride, ridden(entered:, ride: _))
  let place = movement.place(state: entered.movement)
  list.flat_map(unit_state.sorted_viewers(entered:), fn(viewer) {
    list.map(
      move_stamp.moves(
        unit_id: entered.unit_id,
        generation: { viewer.1 }.generation,
        server_time_ms:,
        commands:,
        ride: told,
        place:,
      ),
      fn(move) { out.TellMove(to: viewer.0, move:) },
    )
  })
}
