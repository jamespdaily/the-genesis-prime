//// How the heals of a spell's ticking effects are split and described.
////
//// - **A go's heals** (`Spell4Effects.effectType.10` and `.118`): each Heal or HealShields
////   effect of the phase that reaches the caster (genesis_prime/shared/spell/spell_plan `Heal`)
////   whose gate against the caster passes is listed in the caster's target info with a
////   damage description of its amount (type Heal or HealShields, result Hit or, for a critical heal, Critical, the amount as
////   the raw, the scaled raw and the health change, and as the overheal what the amount
////   leaves over the vital's room), which the client shows as a floater and logs itself
////   as a heal with that overheal, and never applies (`spell.heal_result_log`). The amount
////   is worked out at the go from the caster's own shield, health and stats as they stood
////   before the go's own effects (genesis_prime/shared/combat/damage `amount_on_caster`: Energize
////   is 0.3 of the missing shield), and lands at the go plus the row's delay as
////   `CasterChangeStarts` with a `Heal` change carrying the vital, for the connection to
////   raise the player's health or shield by (genesis_prime/unit/life/player_life `healed`): in
////   the go's step, after its 0x7f4, with no delay, else on a timer. A heal gives the
////   caster's node a life of its delay, so the 0x7fe waits for it; when the node's end and
////   a pending heal are due in the same millisecond the end lands the heal first. A node
////   taken off the caster, a persistence that stops holding and the caster's death drop a
////   pending heal with its timer; a later go of the cast heals again and cancels no
////   earlier heal. A periodic heal (a tickTime) heals the caster at each tick, after
////   the tick's 0x7f8 (`ticking_heals`). A periodic heal on another player in the caster's
////   sight ticks on that player: each tick tells its connection the row
////   (genesis_prime/unit/spell/strike `begin_tick`) and writes the 0x7f8 of what the player
////   applied (`cast_tick.tick_outcome`). A heal on a unit other than the caster lands
////   nothing here: another player is healed by the answer to the strike its go or its
////   tick told its connection (genesis_prime/unit/spell/strike `TellPlayerStrike`), and a
////   creature is not healed. When the round holds that player's answer, the go lists each
////   row the answer names on the player with the row's delay and the description of the answer's split (the
////   amount the player applied and what its vitals could not take as the overheal), never
////   arms it, and neither gates nor rolls the rows the strike told again
////   (`genesis_prime/unit/cast/gate` `heal_told`, `heal_answered`); a row the answer does
////   not name, and a heal on a unit that has no answer, lands nothing and a debug line says
////   so. The caster's own heal takes one critical roll and one multi-heal roll at its go
////   (`heal_rolls_needed`), drawn by the connection: it is critical when the roll is below the
////   caster's crit chance, and its amount is made the severity times as much; a multi-heal
////   adds an extra heal, split after the main one from the room it left and shown as the
////   description's hit entry (`hit.heal_rolled`, `opcode.0x7f4.hit_entry`). A heal told to
////   another player is rolled the same way by the caster's connection when it tells the
////   row (genesis_prime/unit/spell/strike `heal_tell`), and the player's answer carries the
////   critical, which `applied` lists as the description's result. A heal that is not rolled
////   is a plain Hit.

import genesis_prime/data/gap
import genesis_prime/data/message/combat_result
import genesis_prime/data/message/damage_type
import genesis_prime/data/message/spell_damage_description.{
  type SpellDamageDescription, SpellDamageDescription,
}
import genesis_prime/data/table/id.{type Spell4EffectsId}
import genesis_prime/platform/step/step.{LogDebug}
import genesis_prime/shared/combat/damage
import genesis_prime/shared/combat/heal_parts
import genesis_prime/shared/combat/hit
import genesis_prime/shared/combat/strike_tell
import genesis_prime/shared/spell/effect_kind
import genesis_prime/shared/spell/spell_area
import genesis_prime/shared/spell/spell_effect
import genesis_prime/shared/spell/spell_plan
import genesis_prime/shared/unit/unit_properties
import genesis_prime/unit/cast/gate as cast_gate
import genesis_prime/unit/cast/state.{
  type Aimed, type Caster, type Effect, type Extra, type Healed, type Product,
  type Reached, type State, type Struck, type TickingOn, CasterChangeStarts,
  CooldownKept, Deflected, Described, Direct, Extra, Heal, Healed, Healing, Hit,
  HitCaster, HitCreature, HitOtherPlayer, HitPlayer, Immune, Log, ModifierStart,
  MultiHeal, Plain, TickingOn,
} as cast_state
import genesis_prime/unit/life/heal_split
import gleam/dict
import gleam/int
import gleam/list
import gleam/option.{type Option, None, Some}
import gleam/result

/// The periodic damage rows of the go on each creature the round hit or found immune,
/// in the life it struck (`Hit.ticking`, `Immune.ticking`); a deflected unit takes none,
/// and a player's attacks and a heal told to another player carry none.
pub fn ticking_struck(struck struck: List(Struck)) -> List(TickingOn) {
  list.flat_map(struck, fn(one) {
    case one {
      Hit(unit_id:, unit: HitCreature(life:), ticking:, ..)
      | Immune(unit_id:, unit: HitCreature(life:), ticking:, ..) ->
        list.map(ticking, fn(row: spell_area.TickingDamage) {
          TickingOn(
            unit_id:,
            life:,
            effect_id: row.damage.effect_id,
            schedule: row.schedule,
            kind: cast_state.damage_tick(blow: row.damage),
          )
        })
      Hit(unit: HitPlayer, ..)
      | Immune(unit: HitPlayer, ..)
      | Hit(unit: HitOtherPlayer(..), ..)
      | Immune(unit: HitOtherPlayer(..), ..)
      | Hit(unit: HitCaster(..), ..)
      | Immune(unit: HitCaster(..), ..)
      | Deflected(..) -> []
    }
  })
}

/// The periodic heal rows among the effects a go reached, each ticking on the unit it
/// reaches when that unit is the caster or another player in the caster's sight, whose
/// connection applies the tick (genesis_prime/unit/spell/strike `begin_tick`); a row that reaches
/// any other unit is left with the debug line of `healed_on`.
pub fn ticking_heals(
  reached reached: List(Reached),
  caster caster: Caster,
  passed_in passed_in: Option(Float),
) -> List(TickingOn) {
  list.filter_map(reached, fn(entry) {
    case entry.effect.kind, ticks_on(caster:, unit_id: entry.unit_id) {
      spell_plan.HealEffect(heal: spell_plan.TickingHeal(
        effect_id:,
        vital:,
        formula:,
        schedule:,
        ..,
      )),
        True
      ->
        Ok(TickingOn(
          unit_id: entry.unit_id,
          life: 0,
          effect_id:,
          schedule:,
          kind: cast_state.heal_tick(vital:, formula:, passed_in:),
        ))
      _, _ -> Error(Nil)
    }
  })
}

/// Whether a periodic heal reaching the unit ticks on it: the caster, or another player in
/// the caster's sight.
fn ticks_on(caster caster: Caster, unit_id unit_id: Int) -> Bool {
  unit_id == caster.unit_id || dict.has_key(caster.players_in_sight, unit_id)
}

/// What a heal row reaching `unit_id` comes to: for a heal applied at once (a periodic
/// one ticks, `ticking_heals`) on the caster, the `Healing` with the amount the caster's own
/// vitals and stats give: the caster as it stood before the go's own effects, the rule of
/// every gate of the go (`cast_tick.subject_of`), and the overheal the vital's room leaves;
/// for a heal on a player that answered it, the `Described` heal of the answer's split.
/// A row's units are those its aim names (`cast_gate.units_aimed_at`) and only the caster
/// is healed here: a heal aimed at another player the round holds the answer of is
/// `Described` by the split of the answer's heal of the row, and one aimed at any other
/// unit (a creature, a player with no answer or whose answer does not name the row) is left
/// `Plain`, with a debug line naming its row, since another player is healed by its answer
/// to the strike its go told it and a creature is not healed. The plan refuses a heal that
/// names the primary target in a child started on each struck unit
/// (`spell_plan.not_on_a_struck_unit`).
pub fn healed_on(
  row row: spell_plan.Heal,
  unit_id unit_id: Int,
  caster caster: Caster,
  passed_in passed_in: Option(Float),
  struck struck: List(Struck),
  heal_roll heal_roll: hit.HealDraw,
) -> #(Product, List(Effect)) {
  case row, unit_id == caster.unit_id {
    spell_plan.Heal(effect_id:, vital:, formula:, delay_ms:, ..), True -> {
      let rolled =
        hit.heal_rolled(
          draw: heal_roll,
          critical: caster.critical,
          multi: caster.multi_hit,
          amount: damage.amount_on_caster(
            formula:,
            caster: on_caster_of(caster:, passed_in:),
          ),
        )
      let split = split_of(vital:, amount: rolled.amount, caster:)
      #(
        Healing(healed: Healed(
          effect_id:,
          vital:,
          delay_ms:,
          amount: rolled.amount,
          split:,
          critical: rolled.critical,
          extra: extra_of(vital:, amount: rolled.extra, caster:, after: split),
        )),
        [],
      )
    }
    spell_plan.TickingHeal(..), True -> #(Plain, [])
    spell_plan.Heal(effect_id:, delay_ms:, ..), False ->
      case answered(struck:, unit_id:, effect_id:) {
        Ok(landed) -> #(
          Described(healed: Healed(..applied(landed:), delay_ms:)),
          [],
        )
        Error(Nil) -> #(Plain, [not_landed_log(effect_id:, unit_id:)])
      }
    spell_plan.TickingHeal(effect_id:, ..), False ->
      case ticks_on(caster:, unit_id:) {
        True -> #(Plain, [])
        False -> #(Plain, [not_landed_log(effect_id:, unit_id:)])
      }
  }
}

/// The heal a player applied, as its answer's split gives it: the amount it took and the
/// overheal its vitals had no room for.
pub fn applied(landed landed: strike_tell.HealLanded) -> Healed {
  Healed(
    effect_id: landed.effect_id,
    vital: landed.vital,
    delay_ms: 0,
    amount: landed.split.amount,
    split: landed.split,
    critical: landed.critical,
    extra: option.map(landed.extra, fn(split) {
      Extra(amount: split.amount, split:)
    }),
  )
}

/// The extra heal of a multi-heal of the caster: the formula's `amount` of it, split by
/// `split_of` from the room the main heal's split `after` left. None without one, or for one
/// the caster's heal multipliers leave at 0 (`heal_parts.extra`).
pub fn extra_of(
  vital vital: effect_kind.Vital,
  amount amount: Option(Int),
  caster caster: Caster,
  after after: heal_parts.Split,
) -> Option(Extra) {
  use amount <- option.then(amount)
  use split <- option.map(
    heal_parts.extra(split: split_of(
      vital:,
      amount:,
      caster: raised_by(caster:, split: after),
    )),
  )
  Extra(amount:, split:)
}

/// What the player `unit_id` answered for the heal row `effect_id`, when the round holds
/// its answer and the answer lists the row.
fn answered(
  struck struck: List(Struck),
  unit_id unit_id: Int,
  effect_id effect_id: Spell4EffectsId,
) -> Result(strike_tell.HealLanded, Nil) {
  use heals <- result.try(cast_gate.player_answer(struck:, unit_id:))
  list.find(heals, fn(landed) { landed.effect_id == effect_id })
}

/// The debug line of a heal row that lands nothing on a unit other than the caster.
fn not_landed_log(
  effect_id effect_id: Spell4EffectsId,
  unit_id unit_id: Int,
) -> Effect {
  Log(
    level: LogDebug,
    text: "the Heal or HealShields effect "
      <> int.to_string(effect_id.value)
      <> " is aimed at the unit "
      <> int.to_string(unit_id)
      <> ", not the caster, so it lands nothing here: another player is healed only by its answer to the heal strike",
  )
}

/// What a heal of the formula's `amount` comes to for the caster's `vital`: the amount
/// after its heal multipliers, what the shield and the health each take and the overheal
/// the vitals' room leaves, by the very function the life raises the vital by
/// (genesis_prime/unit/life/player_life `healed`), so the 0x7f4 tells what the health does,
/// which the client's heal log reads as nHealAmount and nOverheal
/// (`spell.heal_result_log`). The room is that of `caster`'s vitals. A go's heal rows give the
/// vitals before the go, so two of one go, or a heal that lands after a delay, each measure it
/// from there and not from what the other rows or the time in between changed; a drain gives
/// the vitals as the drains paid before it leave them (`drain.paid`).
pub fn split_of(
  vital vital: effect_kind.Vital,
  amount amount: Int,
  caster caster: Caster,
) -> heal_parts.Split {
  heal_split.split(
    vital:,
    amount:,
    scaling: caster.heal_scaling,
    health_room: caster.vitals.max_health - caster.vitals.health,
    shield_room: caster.vitals.max_shield - caster.vitals.shield,
  )
}

/// The caster with its vitals raised by the split.
pub fn raised_by(
  caster caster: Caster,
  split split: heal_parts.Split,
) -> Caster {
  cast_state.Caster(
    ..caster,
    vitals: damage.Vitals(
      ..caster.vitals,
      health: caster.vitals.health + split.health,
      shield: caster.vitals.shield + split.shield,
    ),
  )
}

/// What a formula reads of the caster when it is also the target of its effect: the stats
/// and the vitals it had before the go's own effects (`cast_tick.subject_of`). The
/// passed-in value is the cast's own when it has one (an item's), else the caster's at its
/// level.
pub fn on_caster_of(
  caster caster: Caster,
  passed_in passed_in: Option(Float),
) -> damage.OnCaster {
  damage.on_caster_with(stats: caster.stats, vitals: caster.vitals, passed_in:)
}

/// The damage description of a heal: the split's amount as the raw, the scaled raw and the
/// health change, the part the vitals had no room for as the overkill, a Hit (a Critical for
/// a critical heal) of damage type Heal
/// (4) or HealShields (5), nothing absorbed or killed, and the extra heal of a multi-heal as
/// its one hit entry (`hit.heal_entry`, `Spell4Effects.effectType.10`, `.118`, `GameLib.CodeEnumDamageType`,
/// `GameLib.CodeEnumCombatResult`). The client builds the heal's combat log line from the
/// health change and the overkill (`spell.heal_result_log`); the raw values are the
/// server's choice.
pub fn heal_description(healed healed: Healed) -> SpellDamageDescription {
  SpellDamageDescription(
    raw_damage: healed.split.amount,
    scaled_raw_damage: healed.split.amount,
    absorbed: 0,
    shield_absorbed: 0,
    health_damage_with_overkill: healed.split.amount,
    overkill: healed.split.overheal,
    glance: 0,
    killed: 0,
    combat_result: case healed.critical {
      True -> combat_result.Critical
      False -> combat_result.Hit
    },
    damage_type: case healed.vital {
      effect_kind.Health -> damage_type.Heal
      effect_kind.Shield -> damage_type.HealShields
    },
    hits: case healed.extra {
      Some(extra) -> [hit.heal_entry(split: extra.split)]
      None -> []
    },
  )
}

/// How many heals of the go of `phase` of the live cast `cast_id` may draw their rolls: one for
/// each heal row of the phase, an upper bound as `cast_gate.rolls_needed` is. One roll for
/// each heal row, not one for the whole cast, is the server's guess: no client code is
/// traced for it. A multi-heal roll goes with each (`hit.heal_draws_of`).
///
/// A shield heal on the caster rolls a critical like any other heal row, while a shield heal
/// told to another player takes no critical roll: the two differ as a marked guess, since no client
/// code is traced for either and only bezgelor's shield heal (no critical) is a lead.
pub fn heal_rolls_needed(
  cast cast: State,
  cast_id cast_id: Int,
  phase phase: Int,
) -> Int {
  case dict.get(cast.casts, cast_id) {
    Error(Nil) -> 0
    Ok(live) ->
      spell_effect.in_phase(
        effects: live.spell.effects,
        phase:,
        spent: live.spent,
      )
      |> list.count(fn(planned) {
        case spell_plan.as_heal(kind: planned.kind) {
          Ok(spell_plan.Heal(..)) -> True
          Ok(spell_plan.TickingHeal(..)) | Error(Nil) -> False
        }
      })
  }
}

/// The heals a go applies: a heal with no delay lands in this step, after the go's
/// 0x7f4, and any other on a timer of its delay (the client adds the delay before it
/// applies a result, `0x1405d77a0`). Each go's heal is its own, so a later go of the cast
/// heals again and no earlier heal is cancelled; a pending heal is dropped with the node
/// of the cast on the caster (`cast_proc.effects_ended`), and lands when the node ends by time
/// (`cast_tick.heals_landed_at_node_end`).
pub fn heals_armed(
  cast cast: State,
  cast_id cast_id: Int,
  aimed aimed: Aimed,
) -> #(State, List(Effect)) {
  list.fold(aimed.reached, #(cast, []), fn(so_far, entry) {
    let #(cast, effects) = so_far
    case entry.product {
      Healing(healed:) -> {
        let #(cast, armed) = heal_armed(cast:, cast_id:, healed:)
        #(cast, list.append(effects, armed))
      }
      // A heal that lands nothing (a periodic one ticks; another unit's is not built),
      // another player's heal, which that player applied itself, and any effect that is no
      // heal.
      Plain | Described(..) | CooldownKept(..) -> so_far
    }
  })
}

/// One heal applied by a go: in this step with no delay, else on a timer of its delay.
fn heal_armed(
  cast cast: State,
  cast_id cast_id: Int,
  healed healed: Healed,
) -> #(State, List(Effect)) {
  let source = unit_properties.Source(cast_id:, effect_id: healed.effect_id)
  let change =
    Heal(
      vital: healed.vital,
      amount: healed.amount,
      critical: healed.critical,
      multi: option.map(healed.extra, fn(extra) {
        MultiHeal(amount: extra.amount, application: Direct)
      }),
    )
  case healed.delay_ms > 0 {
    True -> {
      let #(cast, _, start) =
        cast_state.armed(
          cast:,
          due: ModifierStart(source:, change:),
          after_ms: healed.delay_ms,
        )
      #(cast, [start])
    }
    False -> #(cast, [CasterChangeStarts(source:, change:)])
  }
}

/// What a heal does not reach.
pub fn gaps() -> List(gap.Entry) {
  [
    gap.Entry(
      area: "Casting",
      missing: "A heal of an activate cast takes no critical or multi-heal roll, so it is a plain, single heal, and a heal told to another player raises none of the heal procs (the landing and receiving of a heal or a critical heal) for the healer or the healed, since those procs read only the heals the caster's own change starts. A heal told to another player rolls its critical on the caster's connection at the caster's chance, a shield heal excepted (it takes no critical roll, as bezgelor's shield heal has none), and the severity scales its amount before the healed player's multipliers: a guess, since the client's heal path is not traced. The caster's own shield heal does roll a critical, so a shield heal differs between the caster and another player: a guess for each.",
    ),
    gap.Entry(
      area: "Casting",
      missing: "A heal aimed at a creature lands nothing, with a debug line, because the server heals the caster by its own rule and another player only by its answer to the strike its go or its tick told. A heal with a delay on another player is split when it is told and raises the vital after the delay, a guess. A periodic heal on another player in the caster's sight ticks on it; one on a player not in sight lands nothing. A row aimed at the caster and at another player keeps its caster gate at the go, so the player's heal, which it applied, is listed only while that gate passes.",
    ),
  ]
}
