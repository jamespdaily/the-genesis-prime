//// The pay back of a drain attack: what a Transference row's blow gives its caster
//// (`Spell4Effects.effectType.5`). The caster works it out from the strike's answer: a share
//// of what the blow dealt, given as an ordinary heal of the caster, and the 0x247 of type 15
//// that shows the blow and the heal (`opcode.0x247.transference`), since the 0x7f4 tells no
//// damage for the row. A blow's extra hit (`genesis_prime/shared/combat/hit` `damages`) is
//// paid and shown as a blow of its own. Both come at once, or after the row's delay by the
//// server's timer.
////
//// The client states none of these, so each is a guess: absorbed damage and overkill never
//// count, the share is rounded down, the heal takes no critical roll, a heal entry is listed
//// only for a vital that rose, a dead caster is not healed, and a blow with an extra hit gives
//// two heals, so the events of a heal (`genesis_prime/unit/cast/proc`) come twice.

import genesis_prime/data/message/spell_damage_description.{
  type SpellDamageDescription,
}
import genesis_prime/data/message/transference_heal.{
  type TransferenceHeal, TransferenceHeal,
}
import genesis_prime/data/table/id.{type Spell4Id, Spell4EffectsId}
import genesis_prime/shared/combat/heal_parts
import genesis_prime/shared/combat/hit
import genesis_prime/shared/combat/proc_event
import genesis_prime/shared/spell/effect_kind
import genesis_prime/shared/spell/spell_plan.{type Counted, type Drain}
import genesis_prime/shared/unit/unit_news
import genesis_prime/shared/unit/unit_properties
import genesis_prime/unit/cast/frame as cast_frame
import genesis_prime/unit/cast/heal as cast_heal
import genesis_prime/unit/cast/state.{
  type Caster, type Dealt, type Effect, type State, type Struck, Broadcast,
  CasterChangeStarts, Dealt, Deflected, Hit, HitPlayer, Immune,
} as cast_state
import gleam/bool
import gleam/float
import gleam/int
import gleam/list
import gleam/option.{None}
import gleam/pair

/// The blows of Transference rows among those the struck units took.
pub fn dealt_in(
  drains drains: List(Drain),
  struck struck: List(Struck),
) -> List(Dealt) {
  use <- bool.guard(when: list.is_empty(drains), return: [])
  list.flat_map(struck, fn(one) {
    case one {
      // No drain takes from the duel opponent.
      Hit(unit: HitPlayer, ..) -> []
      Hit(unit_id:, descriptions:, ..) ->
        list.flat_map(descriptions, fn(description) {
          case
            spell_plan.drain_for(
              drains:,
              effect_id: Spell4EffectsId(description.spell4_effects_id),
            )
          {
            Ok(drain) ->
              list.map(hit.damages(description.damage), fn(damage) {
                Dealt(unit_id:, delay_ms: description.delay_ms, damage:, drain:)
              })
            Error(Nil) -> []
          }
        })
      Immune(..) | Deflected(..) -> []
    }
  })
}

/// The damage of the blow that counts as dealt.
fn counted(
  counts counts: Counted,
  damage damage: SpellDamageDescription,
) -> Int {
  let health = cast_frame.health_dealt(damage:)
  case counts {
    spell_plan.HealthPart -> health
    spell_plan.ShieldPart -> damage.shield_absorbed
    spell_plan.BothParts -> health + damage.shield_absorbed
  }
}

/// What the row pays back of the blow.
pub fn share(drain drain: Drain, damage damage: SpellDamageDescription) -> Int {
  float.truncate(
    int.to_float(counted(counts: drain.counts, damage:)) *. drain.share,
  )
}

/// The log entry and the heal of each blow, at once and in turn: each heal is measured
/// against the room the ones before it leave.
pub fn paid(
  dealt dealt: List(Dealt),
  caster caster: Caster,
  cast_id cast_id: Int,
  spell4_id spell4_id: Spell4Id,
) -> List(Effect) {
  list.map_fold(dealt, caster, fn(caster, one) {
    paid_one(one:, caster:, cast_id:, spell4_id:)
  })
  |> pair.second
  |> list.flatten
}

/// The caster as the heal of the blow leaves it, and what the blow writes and starts.
fn paid_one(
  one one: Dealt,
  caster caster: Caster,
  cast_id cast_id: Int,
  spell4_id spell4_id: Spell4Id,
) -> #(Caster, List(Effect)) {
  let amount = share(drain: one.drain, damage: one.damage)
  let #(healed, heals, changes) = case amount > 0 && !caster.dead {
    False -> #(caster, [], [])
    True -> {
      let vital = one.drain.restores
      let split = cast_heal.split_of(vital:, amount:, caster:)
      #(
        cast_heal.raised_by(caster:, split:),
        entries(unit_id: caster.unit_id, vital:, split:),
        [
          CasterChangeStarts(
            source: unit_properties.Source(
              cast_id:,
              effect_id: one.drain.effect_id,
            ),
            change: cast_state.Heal(
              vital:,
              amount:,
              critical: False,
              multi: None,
            ),
          ),
        ],
      )
    }
  }
  let log =
    cast_frame.transference_log(
      caster_unit_id: caster.unit_id,
      unit_id: one.unit_id,
      spell4_id:,
      damage: one.damage,
      heals:,
    )
  #(healed, [
    cast_frame.transference_logged(log:),
    Broadcast(news: unit_news.DrainLogged(log:)),
    ..changes
  ])
}

/// The heal entries of a split: one for each vital it raises. A health heal the caster's
/// HealToShieldConversion shares with the shield lists both.
fn entries(
  unit_id unit_id: Int,
  vital vital: effect_kind.Vital,
  split split: heal_parts.Split,
) -> List(TransferenceHeal) {
  let entry = fn(raised, vital_type, heal_amount, overheal) {
    case raised > 0 {
      True -> [
        TransferenceHeal(
          unit_healed: unit_id,
          heal_amount:,
          vital_type:,
          overheal:,
          absorption: 0,
        ),
      ]
      False -> []
    }
  }
  case vital {
    effect_kind.Shield ->
      entry(split.shield, cast_state.shield_vital, split.amount, split.overheal)
    effect_kind.Health ->
      list.append(
        entry(
          split.health,
          cast_state.health_vital,
          split.amount - split.shield,
          split.overheal,
        ),
        entry(split.shield, cast_state.shield_vital, split.shield, 0),
      )
  }
}

/// The blows of a go: those with no delay paid now, the others held by a timer of each
/// delay, which names the cast's `spell` and whether it was `fired`, the cast being able to
/// end before the timer does.
pub fn landing(
  cast cast: State,
  dealt dealt: List(Dealt),
  caster caster: Caster,
  cast_id cast_id: Int,
  spell spell: proc_event.EventSpell,
  fired fired: Bool,
) -> #(State, List(Effect)) {
  let #(now, later) = list.partition(dealt, fn(one) { one.delay_ms <= 0 })
  let at_once = paid(dealt: now, caster:, cast_id:, spell4_id: spell.spell4_id)
  list.map(later, fn(one) { one.delay_ms })
  |> list.unique
  |> list.sort(int.compare)
  |> list.fold(#(cast, at_once), fn(so_far, delay_ms) {
    let #(cast, effects) = so_far
    let due =
      cast_state.DrainDue(
        cast_id:,
        spell:,
        dealt: list.filter(later, fn(one) { one.delay_ms == delay_ms }),
        fired:,
      )
    let #(cast, _, started) = cast_state.armed(cast:, due:, after_ms: delay_ms)
    #(cast, list.append(effects, [started]))
  })
}
