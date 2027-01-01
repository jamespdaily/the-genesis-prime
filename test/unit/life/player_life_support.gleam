//// What the tests of a player's life (`genesis_prime/unit/life/player_life`) share: the numbers
//// the player regenerates by, the Beast that strikes it, the place it stands and a strike
//// on it.

import genesis_prime/data/table/id.{ClassId}
import genesis_prime/data/world/start_place.{type Place}
import genesis_prime/platform/address/map_id.{MapId}
import genesis_prime/platform/address/unit_address
import genesis_prime/platform/step/step.{TimerId}
import genesis_prime/shared/combat/hit.{
  type Defence, type Offence, Rolls, Worked,
}
import genesis_prime/shared/combat/rating
import genesis_prime/shared/combat/shield
import genesis_prime/shared/combat/strike_tell
import genesis_prime/shared/item/loadout
import genesis_prime/unit/life/player_life.{
  type Effect, type Life, CancelTimer, Regeneration, StartTimer, ToClient,
  ToViewers,
}
import genesis_prime/unit/life/resurrection
import gleam/list
import gleam/option.{None, Some}
import shared/creature/spawn_support
import support/character_tables
import support/properties_support
import support/strike_record_support

/// The shield's regeneration timer: the connection's free id 9.
pub const shield_timer = TimerId(9)

/// The rule's numbers as the tests plant them: a fortieth of the maximum each 500 ms, a
/// multiplier of 1.0, a shield regenerating 0.25 of its maximum each 500 ms after 2500 ms.
pub const regeneration =
  Regeneration(
    health_fraction: 0.025,
    health_multiplier: 1.0,
    health_tick_ms: 500,
    shield: Some(
      shield.Regeneration(percent: 0.25, reboot_ms: 2500, tick_ms: 500),
    ),
  )

/// Rolls the defence of `defence` never reads: its properties list the gear alone, so its
/// deflect, crit deflect and glance are 0, and the Beast's offence has no crit chance.
pub const rolls = Rolls(..strike_record_support.rolls, deflect: 0.0, glance: 0.0)

/// The player's unit in these rules: the unit the Beast's strikes name.
pub const own_unit = 20

/// The Beast that strikes: unit 7, life 3.
pub fn beast() -> step.Address {
  step.Creature(
    map: MapId(world_id: 3460, instance: 0),
    incarnation: 1,
    unit_id: 7,
    life: 3,
  )
}

/// Where the player stands.
pub fn place() -> Place {
  let assert Ok(place) =
    start_place.place(
      world_id: 3460,
      world_zone_id: 5967,
      x: 0.0,
      y: 0.0,
      z: 0.0,
      facing: start_place.unturned,
    )
    as "world 3460 is a world"
  place
}

/// The Beast's strike of cast `cast_id` with this offence on the player's `life`, on
/// `rolls`.
pub fn struck(
  life life: Life,
  defence defence: Defence,
  offence offence: Offence,
  cast_id cast_id: Int,
) -> #(Life, List(Effect)) {
  struck_with(life:, defence:, offence:, states: [], cast_id:)
}

/// The Beast's strike of cast `cast_id` on the player's `life` that carries these `states`
/// as the player's rule proposed them (genesis_prime/unit/life/player_control `proposed`)
/// and strikes with `offence`.
pub fn struck_carrying(
  life life: Life,
  offence offence: Offence,
  states states: List(strike_tell.ControlLanded),
  cast_id cast_id: Int,
) -> #(Life, List(Effect)) {
  struck_with(life:, defence: defence(), offence:, states:, cast_id:)
}

/// `struck_carrying` against a `defence` of the caller's.
pub fn struck_with(
  life life: Life,
  defence defence: Defence,
  offence offence: Offence,
  states states: List(strike_tell.ControlLanded),
  cast_id cast_id: Int,
) -> #(Life, List(Effect)) {
  player_life.struck(
    life:,
    defence:,
    strike: strike_tell.Strike(
      key: strike_tell.Key(
        cast_id:,
        occasion: strike_tell.AtGo(phase: 0),
        unit_id: own_unit,
      ),
      from: beast(),
      striker: spawn_support.beast_striker(),
      offence:,
      controls: [],
      gates: [],
      stack: None,
    ),
    states:,
    rolls:,
    place: place(),
  )
}

/// A strike with no blow: it carries states alone.
pub fn without_blows() -> Offence {
  hit.Offence(..strike_record_support.offence, crit_severity: 1.0)
}

/// A level 1 Dominion Warrior's defence, from the client's novice set.
pub fn defence() -> hit.Defence {
  let tables = character_tables.shared()
  let assert Ok(loadout) =
    loadout.of(tables:, class_id: ClassId(1), faction_id: 166)
    as "a Warrior has a Dominion Novice set"
  player_life.defence(
    properties: properties_support.wearing(loadout:),
    level: 1,
    formulas: rating.formulas(tables:),
  )
}

/// The effects that start or cancel a timer, in order.
pub fn timers(effects: List(Effect)) -> List(Effect) {
  list.filter(effects, fn(effect) {
    case effect {
      StartTimer(..) | CancelTimer(..) -> True
      ToClient(..)
      | ToViewers(..)
      | player_life.Answer(..)
      | player_life.StreamTo(..)
      | player_life.StatesLanded(..)
      | player_life.BlowTaken(..)
      | player_life.CombatLeft
      | player_life.EndCasts
      | player_life.GoToHolocrypt
      | player_life.GoOutside
      | player_life.TellMap(..)
      | player_life.AnswerFoe(..)
      | player_life.Yield -> False
    }
  })
}

/// A strike of one blow of `damage` of the damage type `damage_type`, with the
/// crit chance `crit_chance`.
pub fn offence_of(
  damage damage: Int,
  damage_type damage_type: Int,
  crit_chance crit_chance: Float,
) -> Offence {
  hit.Offence(
    ..strike_record_support.offence,
    blows: [
      hit.Blow(
        spell4_effects_id: 62_159,
        damage_type:,
        damage: Worked(damage),
        delay_ms: 0,
        threat_multiplier: 1.0,
      ),
    ],
    crit_chance:,
  )
}

/// A player at full health.
pub fn alive() -> Life {
  player_life.new(health: 736, shield: 0, regeneration:)
}

/// A player who entered the world dead.
pub fn dead() -> Life {
  let #(life, _) =
    player_life.entering(
      saved: Some(0),
      max_health: 736,
      shield: 0,
      regeneration:,
      place: place(),
    )
  assert player_life.state(life:) == player_life.Dead
  life
}

/// The choices a dead player in an open world is offered: Wake Here and the Holocrypt.
pub const open_world = [resurrection.WakeHere, resurrection.Holocrypt]

/// The strike of the player `striker`, told from its unit's address `from`, with its own
/// rolls.
pub fn foe_strike(
  from from: unit_address.UnitAddress,
  striker striker: Int,
  rolls rolls: hit.Rolls,
  offence offence: hit.Offence,
  cast_id cast_id: Int,
) -> strike_tell.Tell {
  strike_tell.Strike(
    key: strike_tell.Key(
      cast_id:,
      occasion: strike_tell.AtGo(phase: 0),
      unit_id: own_unit,
    ),
    from: step.Unit(from),
    striker: strike_tell.PlayerStriker(
      unit_id: striker,
      group_id: 0,
      place: place(),
      seq: 1,
      hit_radius: 0.5,
      dead: False,
      rolls:,
    ),
    offence:,
    controls: [],
    gates: [],
    stack: None,
  )
}
