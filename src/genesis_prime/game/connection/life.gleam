//// The player's life on the game connection (genesis_prime/game/connection): a
//// creature's fight on the player, its death, its coming back and the leave
//// for the Holocrypt.
////
//// - **A creature's fight** on the player is a feature of its own
////   (genesis_prime/game/player_life), whose module holds the sequence: the
////   connection tells its map `Ready` at the stay's first 0xF2, numbers each accepted
////   0x637 with its move sequence number (for the connection's life, through a camp),
////   takes `SentByFoe` (a creature's threat, release or strike) and the map's `Gone`
////   of a fighter, streams each move to the creatures that fight the player
////   (`TargetMoved`) and answers a strike (`StrikeAnswered`), each told through the map
////   (`connection_state.tells_the_creature`). A viewer writes
////   a creature's 0x908, 0x90a, 0x89a and 0x638 path, and a player's 0x938 shield,
////   for a unit it shows; its picture keeps a running creature's path.
//// - **Regeneration** is player_life's too: its health and shield timers (ids 8 and
////   9) are the connection's own timers, started and cancelled by the rule's
////   effects, handed back to the rule as `regeneration_due`, and cancelled at the
////   leave of the stay (`effects.world_left`).
//// - **Death and coming back** are player_life's (its module holds the sequence
////   and the failure table): a strike that leaves the player at 0 kills it; the
////   connection writes the death's frames, ends the player's casts
////   (`cast.died`), and while the player is dead decodes and drops each 0x637, its
////   ghost's (`ghost.movement`), as it does after the Holocrypt's join until the
////   stay's first 0xF2 (`readiness.InWorldLoading`), checks its presses as the client checks a dead
////   caster (`caster_of`, `cast.dead_player`) and takes 0x15a from inside
////   0x038C. Wake Here writes the coming back where the body lies. The Holocrypt
////   writes the same, then leaves the map and joins again at the Holocrypt place
////   (`start_place.holocrypt`, else the place the stay entered at) with no store
////   ask; the save timer stops at the leave and starts again with the burst:
////
////   ```
////   0x15a {P, 2, 0} ─▶ the coming back's frames and news; the unit's 0x355 to each viewer
////                    ─▶ map run: Leave(connection)                       (LeavingMap, JoinAt(place, None, None))
////   Left, NotRunning or EndedBeforeAnswer
////                    ─▶ the map's watch dropped; map of place's world: Join(connection, character, place)
////                                                                        (EnteringWorld, FromInWorld)
////   Joined           ─▶ 0xAD, 0x262, .. 0x61, the watch, as a play's burst (the client's 0xAD
////                       removes every unit and loads again, 0x1403b6de0); the stay's movement
////                       is kept, placed there (`movement.placed`)
////   NotJoined        ─▶ 0x0594, character select
////   no answer        ─▶ 0x036A reason 8, as the camp's leave or a play's join
////   ```
////
//// - **The map is told the life** as it is decided (genesis_prime/world_map/map
////   `LifeChanged`), once per change, from the connection's own process, so the map takes
////   it in the order the connection decided it, after the `Join`, `Moved`, `Ready` and
////   `StealthChanged` it sent before:
////
////   ```
////   a strike leaves P at 0 ─▶ player_life `died`: the death's frames, in the client's order
////                              TellMap(False) ─▶ Tell(map, TellLifeChanged(P, False))
////                              EndCasts ─▶ cast.died: 0x7fe, and last StealthChanged(False) when P
////                                          was stealthed ─▶ Tell(map, TellStealthChanged(P, False))
////   0x15a {P, 1, 0} (Wake Here) ─▶ the coming back's frames and news
////                              TellMap(True) ─▶ Tell(map, TellLifeChanged(P, True))
////   0x15a {P, 2, 0} (Holocrypt) ─▶ the coming back's frames and news, GoToHolocrypt: Leave, then
////                              the join with `alive` True; no TellLifeChanged
////   an entry with saved health 0 ─▶ Join(.., alive: False) (`player_life.saved_dead`); no tell
////   ```
////
////   - A death tells once: `died` runs only from Alive, and a strike on a dead player is
////     refused. A Wake Here is refused while alive, so it tells once.
////   - A connection that ends or camps while dead tells nothing: the map's watch or its
////     `Leave` removes the player with its copy, and the next entry's `Join` names its life.
////   - A tell the map takes after the connection's `Leave` is an error line in the map and
////     changes nothing; the connection sends none, and a map that is not running is the
////     tell's dropped send, as for `Moved`.

import genesis_prime/game/cast
import genesis_prime/game/cast/proc as cast_proc
import genesis_prime/game/cast/state as cast_state
import genesis_prime/game/connection/casting as connection_casting
import genesis_prime/game/connection/landing as connection_landing
import genesis_prime/game/connection/life_effect
import genesis_prime/game/connection/resource as connection_resource
import genesis_prime/game/connection/state.{type Session} as connection_state
import genesis_prime/game/connection/unit_host
import genesis_prime/game/connection/world as connection_world
import genesis_prime/game/movement
import genesis_prime/game/player_life
import genesis_prime/game/resurrection
import genesis_prime/game/start_place
import genesis_prime/link/exchange.{type Request, Continue}
import genesis_prime/message/choose_resurrection.{type ChooseResurrection}
import genesis_prime/random
import genesis_prime/shared/hit
import genesis_prime/shared/proc_event
import genesis_prime/shared/rating
import genesis_prime/shared/spell_plan
import genesis_prime/shared/strike_tell
import genesis_prime/step.{
  type ConnectionEffect, type Effect, type Now, type TimerId, LogWarning,
}
import genesis_prime/unit/state as unit_state
import gleam/list
import gleam/option.{None, Some}
import gleam/result

/// A creature's threat, release or strike on the player in the world; a strike
/// that kills carries out the death (`life_carried`). A strike's rolls are drawn from the unit's
/// own stream.
pub fn foe_taken(
  session session: Session,
  now now: Now,
  entered entered: unit_state.State,
  fight fight: strike_tell.Fight,
) -> exchange.Handled(Session) {
  let #(random, life, effects) = case fight {
    strike_tell.Threatened(unit_id:, life: creature_life) -> {
      let #(life, effects) =
        player_life.threatened(
          life: entered.life,
          unit_id:,
          creature_life:,
          gone: entered.gone,
        )
      #(entered.random, life, effects)
    }
    strike_tell.Released(unit_id:) -> {
      let #(life, effects) = player_life.released(life: entered.life, unit_id:)
      #(entered.random, life, effects)
    }
    strike_tell.Attacks(tell:) -> {
      let #(random, entropy) = random.bytes(entered.random, hit.roll_bytes)
      let assert Ok(rolls) = hit.rolls_of(bytes: entropy)
        as "the seed gives 12 bytes for a strike's rolls"
      let tables = session.settings.tables
      let #(life, effects) =
        player_life.struck(
          life: entered.life,
          defence: player_life.defence(
            properties: entered.properties,
            level: unit_state.level_of(entered:),
            formulas: rating.formulas(tables:),
          ),
          strike: tell,
          rolls:,
          place: movement.place(entered.movement),
        )
      #(random, life, effects)
    }
  }
  let session =
    connection_state.with_entered(session:, change: fn(entered) {
      unit_state.State(..entered, life:, random:)
    })
  life_carried(session:, now:, effects:)
}

/// A regeneration timer of the player's life fired (genesis_prime/game/player_life):
/// the tick's news to the player and its viewers, and the next tick's timer. With no
/// player the client holds in the world (a save or a leave is on) it is dropped.
pub fn regeneration_due(
  session session: Session,
  now now: Now,
  timer timer: TimerId,
) -> exchange.Handled(Session) {
  let #(session, effects) =
    unit_host.stepped(session:, now:, leaf: fn(entered, rules) {
      life_effect.life_changed(entered:, rules:, now:, change: fn(entered) {
        player_life.timer_fired(life: entered.life, timer:)
      })
    })
  Continue(session, effects)
}

/// The player's 0x15a, taken from inside 0x038C in the world
/// (genesis_prime/game/player_life): the life is kept and its effects carried
/// out (`life_carried`); a refusal is a warning that changes nothing.
pub fn life_message(
  session session: Session,
  now now: Now,
  entered entered: unit_state.State,
  chosen chosen: ChooseResurrection,
) -> exchange.Handled(Session) {
  case
    resurrection.take(life: entered.life, chosen:, unit_id: entered.unit_id)
  {
    Ok(#(life, effects)) ->
      life_carried(
        session: connection_state.with_entered(session:, change: fn(entered) {
          unit_state.State(..entered, life:)
        }),
        now:,
        effects:,
      )
    Error(refusal) ->
      Continue(session, [
        connection_state.log(
          session:,
          level: LogWarning,
          text: resurrection.describe(refusal:),
        ),
      ])
  }
}

/// What player_life decided, carried out in order, then what its death, coming
/// back and combat flag did to the class resource (`resource.life_effects`): the
/// frames and news as `life_effects` makes them, `BlowTaken` as the cast rule's
/// `blow_taken`, `CombatLeft` as its `combat_left` and `EndCasts` as its `died`, whose
/// 0x7fe and the procs' casts go out in their place in the order, and `GoToHolocrypt` as the leave of the map
/// that the Holocrypt's join follows (`leaving_for_the_holocrypt`), which comes
/// last.
fn life_carried(
  session session: Session,
  now now: Now,
  effects effects: List(player_life.Effect),
) -> exchange.Handled(Session) {
  let #(session, written, to_the_holocrypt) = carried(session:, now:, effects:)
  case to_the_holocrypt, connection_state.entered_of(session.status) {
    True, Some(entered) ->
      leaving_for_the_holocrypt(session:, now:, entered:, before: written)
    True, None | False, _ -> Continue(session, written)
  }
}

/// What player_life decided, carried out in order, with what it did to the class resource
/// after it, as `life_carried` carries it, but for the Holocrypt: whether the effects asked
/// to go there is the last of the three results. The map's `Gone` of a fighter carries the
/// life's effects this way too, so the combat it ends reaches the cast rule
/// (`CombatLeft`), as the last release by a creature's own tell does.
pub fn carried(
  session session: Session,
  now now: Now,
  effects effects: List(player_life.Effect),
) -> #(Session, List(Effect(ConnectionEffect(Request))), Bool) {
  let #(session, written, to_the_holocrypt) =
    list.fold(effects, #(session, [], False), fn(so_far, effect) {
      let #(session, written, to_the_holocrypt) = so_far
      case connection_state.entered_of(session.status) {
        None -> so_far
        Some(entered) ->
          case effect {
            player_life.EndCasts -> {
              let #(session, more) =
                cast_carried(
                  session:,
                  now:,
                  taken: cast.died(
                    cast: entered.cast,
                    caster: connection_casting.caster_of(
                      tables: session.settings.tables,
                      entered:,
                    ),
                    now:,
                  ),
                )
              let #(session, held) = held_changes_ended(session:, now:)
              #(session, list.flatten([written, more, held]), to_the_holocrypt)
            }
            player_life.CombatLeft -> {
              let #(session, more) =
                cast_carried(
                  session:,
                  now:,
                  taken: cast.combat_left(
                    cast: entered.cast,
                    caster: connection_casting.caster_of(
                      tables: session.settings.tables,
                      entered:,
                    ),
                    now:,
                  ),
                )
              #(session, list.append(written, more), to_the_holocrypt)
            }
            player_life.BlowTaken(striker:, took:) -> {
              let #(session, more) =
                blow_carried(session:, now:, entered:, striker:, took:)
              #(session, list.append(written, more), to_the_holocrypt)
            }
            player_life.GoToHolocrypt -> #(session, written, True)
            player_life.TellMap(alive:) -> #(
              session,
              list.append(written, [
                connection_state.tells_the_map(
                  entered:,
                  request: exchange.TellLifeChanged(
                    unit: entered.address,
                    alive:,
                  ),
                ),
              ]),
              to_the_holocrypt,
            )
            player_life.ToClient(..)
            | player_life.ToViewers(..)
            | player_life.Answer(..)
            | player_life.StreamTo(..)
            | player_life.StartTimer(..)
            | player_life.CancelTimer(..) -> #(
              session,
              list.append(
                written,
                unit_host.written(
                  session:,
                  now:,
                  unit: entered,
                  outs: life_effect.life_effects(
                    entered:,
                    rules: unit_host.rules(session:),
                    now:,
                    effects: [effect],
                  ),
                ).1,
              ),
              to_the_holocrypt,
            )
          }
      }
    })
  let #(session, resource_written) =
    unit_host.stepped(session:, now:, leaf: fn(entered, _) {
      connection_resource.life_effects(entered:, effects:)
    })
  let #(session, fired) =
    unit_host.stepped(session:, now:, leaf: fn(entered, rules) {
      connection_casting.raised(entered:, rules:, now:)
    })
  #(session, list.flatten([written, resource_written, fired]), to_the_holocrypt)
}

/// The changes other players' casts hold on the player, ended at its death
/// (genesis_prime/game/connection/landing `ended_at_death`).
fn held_changes_ended(
  session session: Session,
  now now: Now,
) -> #(Session, List(Effect(ConnectionEffect(Request)))) {
  unit_host.stepped(session:, now:, leaf: fn(entered, rules) {
    connection_landing.ended_at_death(entered:, rules:, now:)
  })
}

/// A blow of a creature on the player, as the cast rule's `blow_taken` carries it: the
/// creature's unit and attack spell with what the blow did (`player_life.Took`). The spell's
/// groups and school come from the tables; a spell they cannot be read for is logged and its
/// procs skipped, while the blow still breaks stealth as it lowers something. A blow of a player
/// is not one the proc kinds of blows taken read, and tells the cast nothing. After the player's
/// own procs the blow's events go to the casters that hold a Proc row on the player
/// (`landing.events_told`).
fn blow_carried(
  session session: Session,
  now now: Now,
  entered entered: unit_state.State,
  striker striker: strike_tell.Striker,
  took took: player_life.Took,
) -> #(Session, List(Effect(ConnectionEffect(Request)))) {
  case striker {
    strike_tell.PlayerStriker(..) -> #(session, [])
    strike_tell.CreatureStriker(unit_id:, spell4_id:) -> {
      let caster =
        connection_casting.caster_of(tables: session.settings.tables, entered:)
      case
        spell_plan.facts_of_spell4(tables: session.settings.tables, spell4_id:)
      {
        Ok(facts) -> {
          let spell = cast_proc.event_spell_of_facts(spell4_id:, facts:)
          let blow = blow_of(striker: unit_id, spell:, took:)
          let #(session, own) =
            cast_carried(
              session:,
              now:,
              taken: cast.blow_taken(cast: entered.cast, caster:, now:, blow:),
            )
          #(
            session,
            list.append(
              own,
              unit_host.written(
                session:,
                now:,
                unit: entered,
                outs: connection_landing.events_told(
                  entered:,
                  events: cast_proc.blow_events(blow:),
                ),
              ).1,
            ),
          )
        }
        Error(error) ->
          blow_without_facts(session:, now:, entered:, caster:, took:, error:)
      }
    }
  }
}

/// A creature's blow as the cast rule is told it.
fn blow_of(
  striker striker: Int,
  spell spell: proc_event.EventSpell,
  took took: player_life.Took,
) -> cast_proc.BlowTaken {
  case took {
    player_life.Deflected -> cast_proc.BlowDeflected(striker:, spell:)
    player_life.Landed(lowered:, critical:, shield_depleted:) ->
      cast_proc.BlowLanded(
        striker:,
        spell:,
        lowered:,
        critical:,
        shield_depleted:,
      )
  }
}

/// A blow whose spell the tables cannot give the groups and school of: its procs are
/// skipped and logged, and a blow that lowered something still breaks stealth.
fn blow_without_facts(
  session session: Session,
  now now: Now,
  entered entered: unit_state.State,
  caster caster: cast_state.Caster,
  took took: player_life.Took,
  error error: spell_plan.PlanError,
) -> #(Session, List(Effect(ConnectionEffect(Request)))) {
  let #(session, more) =
    cast_carried(
      session:,
      now:,
      taken: cast.blow_taken_without_spell(
        cast: entered.cast,
        caster:,
        now:,
        lowered: case took {
          player_life.Landed(lowered:, ..) -> lowered
          player_life.Deflected -> False
        },
      ),
    )
  #(session, [
    connection_state.log(
      session:,
      level: LogWarning,
      text: "procs of a blow taken skipped: " <> spell_plan.describe(error:),
    ),
    ..more
  ])
}

/// A step of the cast rule that the player's life asked for: the rule's new state kept
/// in the session, and its effects carried out.
fn cast_carried(
  session session: Session,
  now now: Now,
  taken taken: #(cast_state.State, List(cast_state.Effect)),
) -> #(Session, List(Effect(ConnectionEffect(Request)))) {
  let #(updated, effects) = taken
  unit_host.stepped(session:, now:, leaf: fn(entered, rules) {
    connection_casting.cast_effects(
      entered: connection_casting.with_cast(entered:, cast: updated),
      rules:,
      now:,
      effects:,
    )
  })
}

/// The Holocrypt's first step: the place is the start of the player's race and
/// faction in its world (`start_place.holocrypt`), or, when its world holds none,
/// the place the player entered this stay at (the server's choice,
/// `death.server_choices`); after the effects `before`, the player's unit is
/// removed from its viewers, its chat groups, casts and strikes left, its save
/// timer cancelled and its map asked to take it out, as the camp's leave does with
/// no save, with the Holocrypt's join to follow in place of character select
/// (`LeavingMap` with `JoinAt`). The place is saved by the next stay's timer.
fn leaving_for_the_holocrypt(
  session session: Session,
  now now: Now,
  entered entered: unit_state.State,
  before before: List(Effect(ConnectionEffect(Request))),
) -> exchange.Handled(Session) {
  let place =
    start_place.holocrypt(
      tables: session.settings.tables,
      faction_id: entered.identity.faction_id,
      race_id: entered.identity.race_id,
      world_id: start_place.world_id(movement.place(entered.movement)),
    )
    |> result.unwrap(entered.entered_at)
  connection_world.leaving_to(
    session:,
    now:,
    entered:,
    place:,
    health: None,
    told: None,
    before:,
  )
}
