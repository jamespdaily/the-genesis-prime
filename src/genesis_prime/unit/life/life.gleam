//// The player's life on the game connection (genesis_prime/connection/connection): a
//// creature's fight on the player, its death, its coming back and the leave
//// for the Holocrypt or out of a dungeon.
////
//// - **A creature's fight** on the player is a feature of its own
////   (genesis_prime/unit/life/player_life), whose module holds the sequence: the
////   connection tells its map `Ready` at the stay's first 0xF2, numbers each accepted
////   0x637 with its move sequence number (for the connection's life, through a camp),
////   takes `SentByFoe` (a creature's threat, release or strike) and the map's `Gone`
////   of a fighter, streams each move to the creatures that fight the player
////   (`TargetMoved`) and answers a strike (`StrikeAnswered`), each told through the map
////   (`unit/tell.creature`). A viewer writes
////   a creature's 0x908, 0x90a, 0x89a and 0x638 path, and a player's 0x938 shield,
////   for a unit it shows; its picture keeps a running creature's path.
//// - **Regeneration** is player_life's too: its health and shield timers (ids 8 and
////   9) are the connection's own timers, started and cancelled by the rule's
////   effects, handed back to the rule as `regeneration_due`, and cancelled at the
////   leave of the stay (`effects.world_left`).
//// - **A creature's states on the player** are player_control's: a strike's states land with
////   `StatesLanded` before the answer lists them, `Unlisted` and the state's timer
////   (`control_due`) end one with a 0x880, a death drops them with no 0x880 and the leave of
////   the stay cancels their timers.
//// - **Death and coming back** are player_life's (its module holds the sequence
////   and the failure table): a strike that leaves the player at 0 kills it; the
////   connection writes the death's frames, ends the player's casts
////   (`cast.died`), and while the player is dead decodes and drops each 0x637, its
////   ghost's (`ghost.movement`), as it does after the Holocrypt's join until the
////   stay's first 0xF2 (`readiness.InWorldLoading`), checks its presses as the client checks a dead
////   caster (`caster_of`, `cast.dead_player`) and takes 0x15a from inside
////   0x038C. Wake Here writes the coming back where the body lies. The Holocrypt
////   writes the same, then leaves the map and joins again at the Holocrypt place
////   (`start_place.holocrypt`, else the place the stay entered at; on a plot the
////   plot's arrival place) with no store
////   ask; the save timer stops at the leave and starts again with the burst. Exit
////   Instance does the same to the dungeon's return place, in another world:
////
////   ```
////   0x15a {P, 2 or 32, 0} ─▶ the coming back's frames and news; the unit's 0x355 to each viewer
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
//// - **The map is told the life** as it is decided (genesis_prime/map/map
////   `LifeChanged`), once per change, from the connection's own process, so the map takes
////   it in the order the connection decided it, after the `Join`, `Moved`, `Ready` and
////   `StealthChanged` it sent before:
////
////   ```
////   a strike leaves P at 0 ─▶ player_life `died`: the death's frames, in the client's order
////                              TellMap(False) ─▶ Tell(map, LifeChanged(P, False))
////                              EndCasts ─▶ cast.died: 0x7fe, and last StealthChanged(False) when P
////                                          was stealthed ─▶ Tell(map, StealthChanged(P, False))
////   0x15a {P, 1, 0} (Wake Here) ─▶ the coming back's frames and news
////                              TellMap(True) ─▶ Tell(map, LifeChanged(P, True))
////   0x15a {P, 2, 0} (Holocrypt) ─▶ the coming back's frames and news, GoToHolocrypt: Leave, then
////                              the join with `alive` True; no LifeChanged
////                              in a built dungeon, to its start
////   0x15a {P, 32, 0} (Exit Instance) ─▶ as the Holocrypt, GoOutside: the join is at the
////                              dungeon's return place
////   an entry with saved health 0 ─▶ Join(.., alive: False) (`entry_health.saved_dead`); no tell
////   ```
////
////   - A death tells once: `died` runs only from Alive, and a strike on a dead player is
////     refused. A Wake Here is refused while alive, so it tells once.
////   - A connection that ends or camps while dead tells nothing: the map's watch or its
////     `Leave` removes the player with its copy, and the next entry's `Join` names its life.
////   - A tell the map takes after the connection's `Leave` is an error line in the map and
////     changes nothing; the connection sends none, and a map that is not running is the
////     tell's dropped send, as for `Moved`.

import genesis_prime/character/message as character_message
import genesis_prime/data/message/choose_resurrection.{type ChooseResurrection}
import genesis_prime/data/table/id.{Faction2Id}
import genesis_prime/data/world/dungeon
import genesis_prime/data/world/start_place
import genesis_prime/map/message as map_message
import genesis_prime/platform/random
import genesis_prime/platform/step/step.{
  type Now, type TimerId, LogError, LogWarning,
}
import genesis_prime/shared/combat/hit
import genesis_prime/shared/combat/proc_event
import genesis_prime/shared/combat/rating
import genesis_prime/shared/combat/strike_tell
import genesis_prime/shared/spell/spell_plan
import genesis_prime/unit/cast/cast
import genesis_prime/unit/cast/frame as cast_frame
import genesis_prime/unit/cast/proc as cast_proc
import genesis_prime/unit/cast/state as cast_state
import genesis_prime/unit/life/landing as connection_landing
import genesis_prime/unit/life/life_effect
import genesis_prime/unit/life/player_control
import genesis_prime/unit/life/player_life
import genesis_prime/unit/life/resource as connection_resource
import genesis_prime/unit/life/resurrection
import genesis_prime/unit/movement/movement
import genesis_prime/unit/out.{type Out}
import genesis_prime/unit/sight/held_target
import genesis_prime/unit/spell/casting as connection_casting
import genesis_prime/unit/spell/sprint_step
import genesis_prime/unit/state as unit_state
import genesis_prime/unit/tell as unit_tell
import genesis_prime/unit/unit_settings.{type UnitSettings}
import gleam/int
import gleam/list
import gleam/option.{type Option, None, Some}
import gleam/result

/// A creature's threat, release, strike or `Unlisted` on the player in the world; a strike
/// that kills carries out the death (`life_carried`). A strike's rolls are drawn from the unit's
/// own stream. `Unlisted` ends the states of those instance ids and touches no life; its key
/// names the round for the creature's own bookkeeping and is not used here.
pub fn foe_taken(
  entered entered: unit_state.State,
  unit_settings unit_settings: UnitSettings,
  now now: Now,
  fight fight: strike_tell.Fight,
) -> #(unit_state.State, List(Out)) {
  case fight {
    strike_tell.Unlisted(key: _, instance_ids:) ->
      control_carried(
        entered:,
        now:,
        taken: player_control.unlisted(state: entered.controls, instance_ids:),
      )
    strike_tell.Threatened(unit_id:, life: creature_life) ->
      life_taken(
        entered:,
        unit_settings:,
        now:,
        taken: player_life.threatened(
          life: entered.life,
          unit_id:,
          creature_life:,
          gone: entered.gone,
        ),
      )
    strike_tell.Released(unit_id:) ->
      life_taken(
        entered:,
        unit_settings:,
        now:,
        taken: player_life.released(life: entered.life, unit_id:),
      )
    strike_tell.Attacks(tell:) -> struck(entered:, unit_settings:, now:, tell:)
  }
}

/// The unit with the life its rule made of it, and what the rule decided carried out
/// (`life_carried`).
pub fn life_taken(
  entered entered: unit_state.State,
  unit_settings unit_settings: UnitSettings,
  now now: Now,
  taken taken: #(player_life.Life, List(player_life.Effect)),
) -> #(unit_state.State, List(Out)) {
  let #(life, effects) = taken
  life_carried(
    entered: unit_state.State(..entered, life:),
    unit_settings:,
    now:,
    effects:,
  )
}

/// The duel opponent's blows on the player (`genesis_prime/unit/spell/strike`), as the
/// player's life takes them. Blows of any other player are refused and answered so: the
/// unit holds the duel it was told, apart from the map that relayed them.
pub fn foe_struck(
  entered entered: unit_state.State,
  unit_settings unit_settings: UnitSettings,
  now now: Now,
  tell tell: strike_tell.Tell,
) -> #(unit_state.State, List(Out)) {
  case tell.striker, strike_tell.player_sender(tell:) {
    strike_tell.PlayerStriker(unit_id:, ..), Ok(from) ->
      case entered.duel_opponent == Some(unit_id) {
        True -> struck(entered:, unit_settings:, now:, tell:)
        False ->
          life_carried(entered:, unit_settings:, now:, effects: [
            player_life.AnswerFoe(
              to: from,
              answered: strike_tell.Answered(
                key: tell.key,
                outcome: strike_tell.Refused(why: strike_tell.NotDueling),
              ),
            ),
          ])
      }
    strike_tell.PlayerStriker(..), Error(Nil)
    | strike_tell.CreatureStriker(..), _
    -> panic as "a duel's strike is a player's, told from its unit's address"
  }
}

/// A creature's strike as the player's life takes it (genesis_prime/unit/life/player_life),
/// carried out in order. The strike's states are taken by `proposed` before the life
/// answers, land with `StatesLanded` (see `carried`) and are listed in the answer only while
/// the player is alive after the blows with no Interrupt Armor to keep them off.
fn struck(
  entered entered: unit_state.State,
  unit_settings unit_settings: UnitSettings,
  now now: Now,
  tell tell: strike_tell.Tell,
) -> #(unit_state.State, List(Out)) {
  let #(random, entropy) = random.bytes(entered.random, hit.roll_bytes)
  let assert Ok(rolls) = hit.rolls_of(bytes: entropy)
    as "the seed gives 12 bytes for a strike's rolls"
  let #(life, effects) =
    player_life.struck(
      life: entered.life,
      defence: player_life.defence(
        properties: entered.properties,
        level: unit_state.level_of(entered:),
        formulas: rating.formulas(tables: unit_settings.tables),
      ),
      strike: tell,
      states: player_control.proposed(
        told: tell.controls,
        properties: entered.properties,
        level: unit_state.level_of(entered:),
        now_ms: now.monotonic_ms,
      ),
      rolls:,
      place: movement.place(entered.movement),
    )
  life_carried(
    entered: unit_state.State(..entered, life:, random:),
    unit_settings:,
    now:,
    effects:,
  )
}

/// A regeneration timer of the player's life fired (genesis_prime/unit/life/player_life):
/// the tick's news to the player and its viewers, and the next tick's timer.
pub fn regeneration_due(
  entered entered: unit_state.State,
  unit_settings unit_settings: UnitSettings,
  now now: Now,
  timer timer: TimerId,
) -> #(unit_state.State, List(Out)) {
  life_effect.life_changed(entered:, unit_settings:, now:, change: fn(entered) {
    player_life.timer_fired(life: entered.life, timer:)
  })
}

/// The player's 0x15a, taken from inside 0x038C in the world
/// (genesis_prime/unit/life/player_life): the life is kept and its effects carried
/// out (`life_carried`); a refusal is a warning that changes nothing.
pub fn life_message(
  entered entered: unit_state.State,
  unit_settings unit_settings: UnitSettings,
  now now: Now,
  chosen chosen: ChooseResurrection,
) -> #(unit_state.State, List(Out)) {
  let offered =
    resurrection.offered(
      tables: unit_settings.tables,
      body: movement.place(entered.movement),
    )
  case
    resurrection.take(
      life: entered.life,
      chosen:,
      unit_id: entered.unit_id,
      offered:,
    )
  {
    Ok(#(life, effects)) ->
      life_carried(
        entered: unit_state.State(..entered, life:),
        unit_settings:,
        now:,
        effects:,
      )
    Error(refusal) -> #(entered, [
      out.Log(level: LogWarning, text: resurrection.describe(refusal:)),
    ])
  }
}

/// The player is moved out of the dungeon copy it stands in: a dead one comes back and goes as
/// Exit Instance takes it, a living one goes with the health it has.
pub fn moved_out(
  entered entered: unit_state.State,
  unit_settings unit_settings: UnitSettings,
  now now: Now,
) -> #(unit_state.State, List(Out)) {
  case player_life.state(life: entered.life) {
    player_life.Dead -> {
      let #(life, effects) = resurrection.exit_instance(life: entered.life)
      life_carried(
        entered: unit_state.State(..entered, life:),
        unit_settings:,
        now:,
        effects:,
      )
    }
    player_life.Alive ->
      leaving_for(
        entered:,
        unit_settings:,
        destination: OutsideTheDungeon,
        health: Some(player_life.saved_health(life: entered.life)),
        before: [],
      )
  }
}

/// What player_life decided, carried out in order, then what its death, coming
/// back and combat flag did to the class resource (`resource.life_effects`): the
/// frames and news as `life_effects` makes them, `BlowTaken` as the cast rule's
/// `blow_taken`, `CombatLeft` as its `combat_left` and `EndCasts` as its `died`, whose
/// 0x7fe and the procs' casts go out in their place in the order, and `GoToHolocrypt` or
/// `GoOutside` as the leave of the map that the join at the destination follows
/// (`leaving_for`), which comes last.
fn life_carried(
  entered entered: unit_state.State,
  unit_settings unit_settings: UnitSettings,
  now now: Now,
  effects effects: List(player_life.Effect),
) -> #(unit_state.State, List(Out)) {
  let #(entered, written, destination) =
    carried(entered:, unit_settings:, now:, effects:)
  case destination {
    Some(destination) ->
      leaving_for(
        entered:,
        unit_settings:,
        destination:,
        health: None,
        before: written,
      )
    None -> #(entered, written)
  }
}

/// Where a dead player's choice asks its character to move it.
pub type Destination {
  /// The Holocrypt of the world the player is in.
  HolocryptPlace
  /// The return place of the dungeon the player is in.
  OutsideTheDungeon
}

/// What player_life decided, carried out in order, with what it did to the class resource
/// after it, as `life_carried` carries it, but for the move: where the effects asked
/// to go, if anywhere, is the last of the three results. The map's `Gone` of a fighter carries the
/// life's effects this way too, so the combat it ends reaches the cast rule
/// (`CombatLeft`), as the last release by a creature's own tell does.
pub fn carried(
  entered entered: unit_state.State,
  unit_settings unit_settings: UnitSettings,
  now now: Now,
  effects effects: List(player_life.Effect),
) -> #(unit_state.State, List(Out), Option(Destination)) {
  let #(entered, written, destination) =
    list.fold(effects, #(entered, [], None), fn(so_far, effect) {
      let #(entered, written, destination) = so_far
      case effect {
        player_life.EndCasts -> {
          let #(entered, more) =
            connection_casting.cast_carried(
              entered:,
              unit_settings:,
              now:,
              taken: cast.died(
                cast: entered.cast,
                caster: connection_casting.caster_of(
                  tables: unit_settings.tables,
                  entered:,
                ),
                now:,
              ),
            )
          let #(entered, held) =
            connection_landing.ended_at_death(entered:, unit_settings:, now:)
          let #(entered, dropped) =
            control_carried(
              entered:,
              now:,
              taken: player_control.died(state: entered.controls),
            )
          #(entered, list.flatten([written, more, held, dropped]), destination)
        }
        player_life.CombatLeft -> {
          let #(entered, more) =
            connection_casting.cast_carried(
              entered:,
              unit_settings:,
              now:,
              taken: cast.combat_left(
                cast: entered.cast,
                caster: connection_casting.caster_of(
                  tables: unit_settings.tables,
                  entered:,
                ),
                now:,
              ),
            )
          #(entered, list.append(written, more), destination)
        }
        player_life.BlowTaken(striker:, took:) -> {
          let #(entered, more) =
            blow_carried(entered:, unit_settings:, now:, striker:, took:)
          #(entered, list.append(written, more), destination)
        }
        player_life.StatesLanded(cast_id:, states:) -> {
          let #(entered, more) =
            control_carried(
              entered:,
              now:,
              taken: player_control.hold(
                state: entered.controls,
                cast_id:,
                landed: states,
              ),
            )
          #(entered, list.append(written, more), destination)
        }
        player_life.GoToHolocrypt -> #(entered, written, Some(HolocryptPlace))
        player_life.GoOutside -> #(entered, written, Some(OutsideTheDungeon))
        player_life.TellMap(alive:) -> #(
          entered,
          list.flatten([
            written,
            [
              unit_tell.to_the_map(told: map_message.LifeChanged(
                unit: entered.address,
                alive:,
              )),
            ],
            died_told(entered:, unit_settings:, now:, alive:),
          ]),
          destination,
        )
        player_life.ToClient(..)
        | player_life.ToViewers(..)
        | player_life.Answer(..)
        | player_life.StreamTo(..)
        | player_life.AnswerFoe(..)
        | player_life.Yield
        | player_life.StartTimer(..)
        | player_life.CancelTimer(..) -> #(
          entered,
          list.append(
            written,
            life_effect.life_effects(entered:, unit_settings:, now:, effects: [
              effect,
            ]),
          ),
          destination,
        )
      }
    })
  let #(entered, resource_written) =
    connection_resource.life_effects(entered:, effects:)
  let #(entered, sprint_written) =
    sprint_step.life_followed(entered:, unit_settings:, now:, effects:)
  let entered =
    unit_state.State(
      ..entered,
      held_target: held_target.life_followed(
        held: entered.held_target,
        events: player_life.life_events(effects:),
      ),
    )
  let #(entered, fired) =
    connection_casting.raised(entered:, unit_settings:, now:)
  #(
    entered,
    list.flatten([written, resource_written, sprint_written, fired]),
    destination,
  )
}

/// The character is told the unit died when the life change is a death, so it can end what only a
/// living player holds (the seat).
fn died_told(
  entered entered: unit_state.State,
  unit_settings unit_settings: UnitSettings,
  now now: Now,
  alive alive: Bool,
) -> List(Out) {
  case alive {
    True -> []
    False -> [
      out.ToCharacter(message: character_message.Event(
        from: entered.address,
        facts: unit_state.event_facts_of(
          entered:,
          tables: unit_settings.tables,
          now:,
        ),
        event: character_message.Died,
      )),
    ]
  }
}

/// A blow of a creature on the player, as the cast rule's `blow_taken` carries it: the
/// creature's unit and attack spell with what the blow did (`player_life.Took`). The spell's
/// groups and school come from the tables; a spell they cannot be read for is logged and its
/// procs skipped, while the blow still breaks stealth as it lowers something. A blow of a player
/// is not one the proc kinds of blows taken read, and tells the cast nothing. After the player's
/// own procs the blow's events go to the casters that hold a Proc row on the player
/// (`landing.events_told`).
fn blow_carried(
  entered entered: unit_state.State,
  unit_settings unit_settings: UnitSettings,
  now now: Now,
  striker striker: strike_tell.Striker,
  took took: player_life.Took,
) -> #(unit_state.State, List(Out)) {
  case striker {
    // The duel opponent's blow raises no events for the struck player's procs.
    strike_tell.PlayerStriker(..) ->
      blow_without_procs(
        entered:,
        unit_settings:,
        now:,
        caster: connection_casting.caster_of(
          tables: unit_settings.tables,
          entered:,
        ),
        took:,
      )
    strike_tell.CreatureStriker(unit_id:, spell4_id:) -> {
      let caster =
        connection_casting.caster_of(tables: unit_settings.tables, entered:)
      case
        spell_plan.facts_of_spell4(tables: unit_settings.tables, spell4_id:)
      {
        Ok(facts) -> {
          let spell = cast_proc.event_spell_of_facts(spell4_id:, facts:)
          let blow = blow_of(striker: unit_id, spell:, took:)
          let #(after, own) =
            connection_casting.cast_carried(
              entered:,
              unit_settings:,
              now:,
              taken: cast.blow_taken(cast: entered.cast, caster:, now:, blow:),
            )
          #(
            after,
            list.append(
              own,
              connection_landing.events_told(
                entered:,
                events: cast_proc.blow_events(blow:),
              ),
            ),
          )
        }
        Error(error) ->
          blow_without_facts(
            entered:,
            unit_settings:,
            now:,
            caster:,
            took:,
            error:,
          )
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

/// A blow that raises no events for the struck player's procs: one that lowered something
/// still breaks stealth.
fn blow_without_procs(
  entered entered: unit_state.State,
  unit_settings unit_settings: UnitSettings,
  now now: Now,
  caster caster: cast_state.Caster,
  took took: player_life.Took,
) -> #(unit_state.State, List(Out)) {
  connection_casting.cast_carried(
    entered:,
    unit_settings:,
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
}

/// A blow whose spell the tables cannot give the groups and school of: its procs are
/// skipped and logged, and a blow that lowered something still breaks stealth.
fn blow_without_facts(
  entered entered: unit_state.State,
  unit_settings unit_settings: UnitSettings,
  now now: Now,
  caster caster: cast_state.Caster,
  took took: player_life.Took,
  error error: spell_plan.PlanError,
) -> #(unit_state.State, List(Out)) {
  let #(entered, more) =
    blow_without_procs(entered:, unit_settings:, now:, caster:, took:)
  #(entered, [
    out.Log(
      level: LogWarning,
      text: "procs of a blow taken skipped: " <> spell_plan.describe(error:),
    ),
    ..more
  ])
}

/// The first step of a move a dead player chose. The Holocrypt's place is the dungeon's
/// start in a built dungeon (a marked guess), else the start of the player's race and
/// faction in its world (`start_place.holocrypt`), or, when its world holds none, the
/// place the player entered this stay at (the server's choice, `death.server_choices`).
/// On a plot it is the plot's arrival place, a marked guess: the stay may have begun inside
/// a house that has been replaced since.
/// The place outside is the built dungeon's return place. After the outs `before`, the
/// unit asks the character to move there (`MapChange`), which leaves the unit's viewers,
/// chat groups, casts and strikes and asks the map to take the player out, with the join
/// to follow in place of character select. The place is saved by the next stay's timer.
fn leaving_for(
  entered entered: unit_state.State,
  unit_settings unit_settings: UnitSettings,
  destination destination: Destination,
  health health: Option(Int),
  before before: List(Out),
) -> #(unit_state.State, List(Out)) {
  let world_id = start_place.world_id(movement.place(entered.movement))
  let built = dungeon.by_world(tables: unit_settings.tables, world_id:)
  let place = case destination {
    HolocryptPlace if world_id == start_place.skyplot_world ->
      Ok(unit_settings.plot_arrival)
    HolocryptPlace ->
      built
      |> result.try(dungeon.start(tables: unit_settings.tables, dungeon: _))
      |> result.lazy_or(fn() {
        start_place.holocrypt(
          tables: unit_settings.tables,
          faction_id: entered.identity.faction_id,
          race_id: entered.identity.race_id,
          world_id:,
        )
      })
      |> result.unwrap(entered.entered_at)
      |> Ok
    OutsideTheDungeon ->
      result.try(built, dungeon.return_place(
        tables: unit_settings.tables,
        dungeon: _,
        faction: Faction2Id(entered.identity.faction_id),
        kept: entered.return_place,
      ))
  }
  let moved = case place {
    Ok(place) ->
      out.ToCharacter(message: character_message.MapChange(
        from: entered.address,
        move: character_message.Move(
          place:,
          health:,
          told: None,
          kind: character_message.Ordered,
        ),
      ))
    // Not reached by a 0x15a: Exit Instance is offered only in a built dungeon, whose
    // return row the load requires.
    Error(Nil) ->
      out.Log(
        level: LogError,
        text: "World "
          <> int.to_string(world_id)
          <> " has no return place: the player is not moved",
      )
  }
  #(entered, list.append(before, [moved]))
}

/// A state's timer fired: the state a creature's strike holds on the player ends, with its
/// 0x880 and its viewers' news (genesis_prime/unit/life/player_control `fired`). A timer whose
/// state is gone does nothing.
pub fn control_due(
  entered entered: unit_state.State,
  now now: Now,
  timer timer: TimerId,
) -> #(unit_state.State, List(Out)) {
  control_carried(
    entered:,
    now:,
    taken: player_control.fired(state: entered.controls, timer:),
  )
}

/// What the states' rule decided, carried out in order: the player's own client's 0x87f and
/// 0x880, the news to its viewers and the states' timers, each started for the time left to
/// its control's end at `now`.
fn control_carried(
  entered entered: unit_state.State,
  now now: Now,
  taken taken: #(player_control.State, List(player_control.Effect)),
) -> #(unit_state.State, List(Out)) {
  let #(controls, effects) = taken
  #(
    unit_state.State(..entered, controls:),
    list.map(effects, fn(effect) {
      case effect {
        player_control.OwnHeld(state:, instance_id:) ->
          out.Write(cast_frame.control_applied_frame(
            unit_id: entered.unit_id,
            state:,
            instance_id:,
          ))
        player_control.OwnEnded(state:, cast_id:, instance_id:) ->
          out.Write(cast_frame.control_ended_frame(
            unit_id: entered.unit_id,
            state:,
            cast_id:,
            instance_id:,
          ))
        player_control.ToViewers(news:) -> unit_tell.broadcast(entered:, news:)
        player_control.StartTimer(timer:, ends_at_ms:) ->
          out.StartTimer(
            timer:,
            after_ms: int.max(0, ends_at_ms - now.monotonic_ms),
          )
        player_control.CancelTimer(timer:) -> out.CancelTimer(timer:)
      }
    }),
  )
}
