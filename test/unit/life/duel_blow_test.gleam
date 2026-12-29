//// What a blow of the duel opponent does to the struck player's casts, as the unit's rule
//// takes it (`genesis_prime/unit/life/life`). Expected values come from these places.
//// - `Spell4Effects.effectType.83`: a Stealth row whose dataBits02 is 0 ends as its holder
////   takes damage; 0x8f5 shows the player out of stealth.
//// - A duel's opponent is a foe, so its blow ends what a creature's blow ends.

import genesis_prime/data/message/unit_stealth
import genesis_prime/platform/address/map_id.{MapId}
import genesis_prime/platform/address/unit_address
import genesis_prime/shared/combat/hit
import genesis_prime/shared/spell/spell_plan.{BrokenByDamage}
import genesis_prime/unit/cast/state as cast_state
import genesis_prime/unit/exchange
import genesis_prime/unit/input as unit_input
import genesis_prime/unit/life/player_life
import genesis_prime/unit/out
import genesis_prime/unit/state as unit_state
import gleam/list
import gleam/option.{Some}
import root/unit_take_support
import support/spell_tables
import tools/owned_test
import unit/cast/cast_support
import unit/life/player_life_support

/// The duel opponent's unit, and another player's.
const foe = 9

const stranger = 8

pub fn an_opponents_blow_breaks_stealth_test() -> Nil {
  use <- owned_test.run(60_000)
  let plans =
    cast_support.with_spells(plans: spell_tables.fixture_plans(), spells: [
      cast_support.stealthing(spell4_id: 38_784, base: 1, rows: [
        cast_support.stealth_row(id: 83_834, breaks: BrokenByDamage),
      ]),
    ])
  let entered = unit_take_support.entered()
  let #(stealthed, _) =
    cast_support.press_by(
      // The struck unit's own casts: the unit that casts and is struck is one.
      caster: cast_state.Caster(
        ..cast_support.caster(),
        unit_id: entered.unit_id,
      ),
      plans:,
      state: cast_state.new(),
      bag: 8,
      at: 1000,
    )
  assert cast_state.stealthed(cast: stealthed)
  let duelling =
    unit_state.State(
      ..entered,
      cast: stealthed,
      duel_opponent: Some(foe),
      life: player_life.duel_started(life: entered.life).0,
    )
  let struck_by = fn(striker) {
    let tell =
      player_life_support.foe_strike(
        from: unit_address.issue(
          map: MapId(world_id: 3460, instance: 0),
          incarnation: 1,
          number: 3,
          rank: 3,
        ),
        striker:,
        // Above the player's deflect chance, so the blow lands.
        rolls: hit.Rolls(crit: 0.9, deflect: 0.9, glance: 0.9),
        offence: player_life_support.offence_of(
          damage: 10,
          damage_type: 3,
          crit_chance: 0.0,
        ),
        cast_id: 1,
      )
    unit_take_support.take(
      state: duelling,
      input: unit_input.Sent(
        address: duelling.address,
        sent: exchange.SentByPlayer(tell: exchange.FoeStrike(tell:)),
      ),
    )
  }
  let shows = fn(outs) {
    list.any(outs, fn(made) {
      case made {
        out.Write(frame:) -> frame.message_id == unit_stealth.message_id
        _ -> False
      }
    })
  }
  let #(after, outs) = struck_by(foe)
  assert !cast_state.stealthed(cast: after.cast) as "the blow ends the stealth"
  assert shows(outs) as "the player is shown out of stealth"
  let #(kept, outs) = struck_by(stranger)
  assert cast_state.stealthed(cast: kept.cast) && !shows(outs)
    as "a blow of a player who is no opponent does nothing"
}
