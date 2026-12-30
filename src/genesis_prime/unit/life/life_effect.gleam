//// What a player's life decided, as the unit's outs: the messages to the
//// player's own client, the news to the map, the answer told to the creature that
//// struck it and the start of a fighter's stream (genesis_prime/unit/life/player_life).
//// The life's fights and its death are carried out by genesis_prime/unit/life/life,
//// a change of the player's properties by genesis_prime/unit/sight/properties;
//// both turn the life's effects into the unit's outs here.

import genesis_prime/map/message as map_message
import genesis_prime/platform/step/step.{type Now}
import genesis_prime/shared/combat/hit_radius
import genesis_prime/shared/unit/unit_news
import genesis_prime/unit/combat_log_options
import genesis_prime/unit/life/player_life
import genesis_prime/unit/movement/movement
import genesis_prime/unit/movement/movement_step
import genesis_prime/unit/out.{type Out}
import genesis_prime/unit/ride/ride_step
import genesis_prime/unit/sight/frames as connection_frames
import genesis_prime/unit/state as unit_state
import genesis_prime/unit/tell as unit_tell
import genesis_prime/unit/unit_settings.{type UnitSettings}
import gleam/list

/// What player_life decided, as the unit's outs: its own unit's messages to its client, its
/// news to the map, the answer told to the creature, and the start of a fighter's stream at the
/// player's place now. The casts' end and the Holocrypt are `life_carried`'s.
pub fn life_effects(
  entered entered: unit_state.State,
  unit_settings unit_settings: UnitSettings,
  now now: Now,
  effects effects: List(player_life.Effect),
) -> List(Out) {
  list.flat_map(effects, fn(effect) {
    case effect {
      // The client's combat log options can hide the death entry (kind 22) and the line
      // of a state the armor met (kind 1).
      player_life.ToClient(written: player_life.OwnDeathLogged as written) ->
        logged(
          entered:,
          unit_settings:,
          now:,
          kind: combat_log_options.death,
          written:,
        )
      player_life.ToClient(written: player_life.OwnStateBlocked(..) as written) ->
        logged(
          entered:,
          unit_settings:,
          now:,
          kind: combat_log_options.cc_state,
          written:,
        )
      player_life.ToClient(written:) -> [
        out.Write(connection_frames.own_unit_frame(
          entered:,
          tables: unit_settings.tables,
          now:,
          written:,
        )),
      ]
      // The health of a death is the first news that marks the player dead at a viewer
      // (`opcode.0x937`), and the casts, whose end is a ride's, end after it, so the end of
      // the ride is told ahead of it. The two go by different ways, the ride straight to the
      // viewer and the news through the map, so a viewer may still take them the other way
      // round, and ends the same.
      player_life.ToViewers(news: unit_news.Health(dead: True, ..) as news) ->
        list.append(ride_step.tells_the_death_of_a_ride(entered:, now:), [
          unit_tell.broadcast(entered:, news:),
        ])
      player_life.ToViewers(news:) -> [
        unit_tell.broadcast(entered:, news:),
      ]
      player_life.Answer(unit_id:, life:, spell4_id:, answered:) -> [
        unit_tell.creature(
          entered:,
          unit_id:,
          life:,
          payload: map_message.StrikeAnswered(answered:, spell4_id:),
        ),
      ]
      player_life.StreamTo(unit_id:, life:) -> [
        movement_step.tells_a_fighter_the_place(
          entered:,
          fighter: #(unit_id, life),
          place: movement.place(entered.movement),
          seq: entered.move_seq,
          hit_radius: hit_radius.of_playing(
            tables: unit_settings.tables,
            race_id: entered.identity.race_id,
          ),
        ),
      ]
      player_life.StartTimer(timer:, after_ms:) -> [
        out.StartTimer(timer:, after_ms:),
      ]
      player_life.CancelTimer(timer:) -> [out.CancelTimer(timer:)]
      player_life.AnswerFoe(to:, answered:) -> [
        unit_tell.landing(
          entered:,
          to:,
          landing: map_message.FoeAnswer(answered:),
        ),
      ]
      player_life.Yield -> [
        unit_tell.to_the_map(told: map_message.DuelYielded(
          from: entered.address,
        )),
      ]
      player_life.BlowTaken(..)
      | player_life.CombatLeft
      | player_life.EndCasts
      | player_life.GoToHolocrypt
      | player_life.GoOutside
      | player_life.StatesLanded(..)
      | player_life.TellMap(..) -> []
    }
  })
}

/// The unit with its life changed by `change`, which reads the unit as it stands, and what the
/// life decided carried out (`life_effects`).
pub fn life_changed(
  entered entered: unit_state.State,
  unit_settings unit_settings: UnitSettings,
  now now: Now,
  change change: fn(unit_state.State) ->
    #(player_life.Life, List(player_life.Effect)),
) -> #(unit_state.State, List(Out)) {
  let #(life, effects) = change(entered)
  let changed = unit_state.State(..entered, life:)
  #(changed, life_effects(entered:, unit_settings:, now:, effects:))
}

/// A line of the player's combat log about its own unit, unless its options hide `kind`.
fn logged(
  entered entered: unit_state.State,
  unit_settings unit_settings: UnitSettings,
  now now: Now,
  kind kind: Int,
  written written: player_life.Written,
) -> List(Out) {
  combat_log_options.written(
    options: entered.combat_log,
    kind:,
    unit_id: entered.unit_id,
    own_unit_id: entered.unit_id,
    frame: connection_frames.own_unit_frame(
      entered:,
      tables: unit_settings.tables,
      now:,
      written:,
    ),
  )
}
