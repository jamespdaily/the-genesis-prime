//// The player's own absorb pools on the game connection (genesis_prime/connection/connection):
//// what the cast rule's `CasterChangeStarts` of an `Absorb` and its `CasterChangeEnds`
//// ask, carried out on the player's life, which holds the pools
//// (genesis_prime/unit/life/player_life).
////
//// ```
//// the cast rule's CasterChangeStarts(source, Absorb(amount, mask))
////   ─▶ player_life.absorb_started ─▶ 0x938 {P, 22, sum} to the player's client
////                                  ─▶ Absorption news to each viewer
//// the cast rule's CasterChangeEnds(source)
////   ─▶ connection/properties.ended: unit_properties.remove(source), which holds nothing
////      for a pool's source
////   ─▶ player_life.absorb_ended   ─▶ 0x938 {P, 22, sum} and the news, when the sum moved
//// ```
////
//// - **An end is told by source to each owner of a caster change**, the properties and the
////   life, and each ignores a source it holds nothing for. A source is one cast and one
////   Spell4Effects row, so at most one owner holds it, and the cast rule needs no
////   knowledge of which: its death, its node's removal and its timers name sources only.
//// - **The amount is the cast rule's**, worked out at the go from the caster's stats; the
////   life keeps the pool, spends it by the hit rule (genesis_prime/shared/combat/hit) and drops it
////   when it is used up, at its end and at the player's death.
//// - **A pool that moves nothing** (a dead player, an amount of 0, an end for a source not
////   held) writes nothing (genesis_prime/unit/life/player_life).
//// - **A player not held in the world** (a save, a leave) takes no pool: the host runs the
////   rule on the unit it holds (the host's `unit_taken`).

import genesis_prime/platform/step/step.{type Now}
import genesis_prime/shared/unit/unit_properties
import genesis_prime/unit/life/life_effect
import genesis_prime/unit/life/player_life
import genesis_prime/unit/out.{type Out}
import genesis_prime/unit/state as unit_state
import genesis_prime/unit/unit_settings.{type UnitSettings}

/// The player's life takes the pool of the cast effect `source` (genesis_prime/unit/cast/cast
/// `Absorb`): the life is kept and what it decided is written to the player's client and
/// told to its viewers.
pub fn started(
  entered entered: unit_state.State,
  unit_settings unit_settings: UnitSettings,
  now now: Now,
  source source: unit_properties.Source,
  amount amount: Int,
  mask mask: Int,
) -> #(unit_state.State, List(Out)) {
  life_effect.life_changed(entered:, unit_settings:, now:, change: fn(entered) {
    player_life.absorb_started(life: entered.life, source:, amount:, mask:)
  })
}

/// The pool of the cast effect `source` ends (genesis_prime/unit/cast/cast
/// `CasterChangeEnds`): the life drops it when it holds it and tells the new sum. A source
/// the life holds nothing for changes nothing.
pub fn ended(
  entered entered: unit_state.State,
  unit_settings unit_settings: UnitSettings,
  now now: Now,
  source source: unit_properties.Source,
) -> #(unit_state.State, List(Out)) {
  life_effect.life_changed(entered:, unit_settings:, now:, change: fn(entered) {
    player_life.absorb_ended(life: entered.life, source:)
  })
}
