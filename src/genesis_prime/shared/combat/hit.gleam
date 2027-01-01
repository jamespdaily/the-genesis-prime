//// What a strike does to a unit's health and shield: the one rule of a hit. It
//// runs in the process that owns the struck unit (a creature's,
//// genesis_prime/unit/creature/creature_life, or a player's connection,
//// genesis_prime/unit/life/player_life), on the striker's offence and the rolls of the
//// striker or, for a creature's strike, of the struck player, so the health, the
//// shield, the overkill and the killed bit stay exact when two strikes cross.
////
//// ```
//// caster (genesis_prime/unit/spell/strike)                  struck unit's owner
////   blows from the effects' formulas (genesis_prime/shared/combat/damage)
////   crit and strikethrough (genesis_prime/shared/combat/rating)
////   rolls from the connection's seed ───────────────▶ apply(target vitals, absorbs, offence, defence, rolls)
////                                                      deflect roll < deflect chance - strikethrough ─▶ Deflected
////                                                      each blow: ByTarget ─▶ finish with the vitals as the fold holds them
////                                                                 crit roll < crit chance - crit deflect ─▶ x severity
////                                                                 glance roll < glance chance ─▶ less the glance amount
////                                                                 x (1 - mitigation of its damage type)
////                                                                 x damage taken multiplier + damage taken offset, never below 0
////                                                                 the absorbs whose mask holds its type take from it, oldest first
////                                                                 the shield takes up to its share of the rest, limited by the rest and by what it holds
////                                                      health' = max(the least health, health - damage); killed at 0
////                                                                 multi roll < multi chance, and health' above the least health ─▶
////                                                                 an extra hit of the base damage x multi size, taken the same way
////                                                                 (no critical, no glance) from what the hit left
//// ```
////
//// - **A blow that waits for its target** is one whose formula names a target kind
////   (genesis_prime/shared/combat/damage `Partial`). The sequence of one such blow, for a go or a
////   tick:
////
////   ```
////   go ─▶ damage.partial(formula, caster's stats and vitals at the go)
////         (a creature caster: damage.creature_partial(formula, creature, scaling, multiplier))
////      ─▶ Tell(Blow(damage: ByTarget(partial))) to the struck unit's owner
////      ─▶ the owner's apply, on the target's vitals now
////      ─▶ damage.finish(partial, the vitals as the fold holds them when this blow lands)
////      ─▶ rounded half away from zero, then crit, glance, mitigation as for a Worked blow
////   ```
////
////   A blow worked out at the caster (`Worked`) never reads the target's vitals. A later
////   blow of one strike reads the health and shield an earlier blow left (a guess: the
////   client holds no server-side order of blows).
//// - **The order** is deflect, base damage, crit, glance, mitigation (the step's
////   design, 274 section 4: the client has each percentage, not their combination, so
////   the order and what each multiplies are the server's choice).
//// - **A deflect** lands when the deflect roll is below the target's deflect chance
////   less the attacker's strikethrough, never below 0 (`0x140463340`, `0x140462ef0`):
////   the whole strike is missed, and the client shows it from a 0x7fb, not a
////   description (`opcode.0x7fb`).
//// - **A critical hit** lands when the crit roll is below the caster's crit chance
////   less the target's critical deflect, never below 0 (`0x140463700`,
////   `0x140463ac0`), at the caster's crit severity (`0x140463e80`, 1.5 for a Novice);
////   a landed blow is a Hit (result 2) or a Critical (result 1)
////   (`GameLib.CodeEnumCombatResult`).
//// - **A glance** lands when the glance roll is below the target's glance chance
////   (`0x140461a30`) and takes the target's glance amount off the damage
////   (`0x1404615f0`); the amount taken is the description's glance value.
//// - **Mitigation** takes the target's percentage for the blow's damage type off the
////   damage after the crit and the glance: the physical percentage is from the target's
////   Armor and ResistPhysical (`0x140464240`, `0x14064d9b0`), the tech and magic ones are
////   by the same formula from their twin properties, which the client's bodies were not
////   read for (the Virtual Battle Beast has none of the three,
////   `Creature2.73464.mitigation`). That it multiplies the damage is the server's
////   choice (`Creature2.73464.mitigation`). The damage absorbed is the amount taken, and the
////   absorbs' part is added to it.
//// - **Damage taken** changes a blow of damage type 1 to 3 after mitigation and before
////   the absorbs: times the target's DamageTakenMultiplier of the type (159 + type - 1)
////   plus its DamageTakenOffset (150 + type - 1), never below 0; any other type is
////   untouched. The order and the floor are the server's choice. What the mitigation
////   and the damage taken together took off the blow is the description's absorbed
////   part, never below 0 (a multiplier above 1 adds to the health damage and
////   absorbs nothing).
//// - **The absorbs** (genesis_prime/unit/life/player_life keeps them in start order) take a
////   blow's damage after mitigation and before the shield: each pool whose damage-type
////   mask holds the blow's type (type t is held when bit 2^(t-1) of the mask is set,
////   `Spell4Effects.effectType.29`), oldest first, gives up to what it has left. The part
////   the pools took is added to the description's absorbed field, which holds the
////   mitigated part too; the shield's share and the health's are of what is left. A pool
////   used up is dropped from the outcome's list, and a deflected strike leaves every pool
////   as it was. A creature holds none, so its hits are as before. The order, and the
////   absorbed field holding both parts, are the server's choice
////   (`Spell4Effects.effectType.29`).
//// - **The shield** takes up to the target's ShieldMitigationMax of each blow after
////   mitigation and the absorbs (property 175, 0.625 for a Novice,
////   `player.level1_gear_properties`), limited by what it holds, and the description's
////   shield absorbed is the amount it took; the rest is the health's. Its share is
////   rounded half away from zero, a
////   server choice as every step's rounding is. A creature has no shield (0), so its
////   hits are as before. The order is the server's choice (274 section 3).
//// - **The damage** of a blow is a whole number, rounded half away from zero (the
////   server's choice: the client rounds only the stat part, `0x140566d40`), and each
////   step rounds again.
//// - **Health** stays in [0, max]; the killed bit is set exactly when the blow takes
////   it to 0; the overkill is the damage beyond the health before the blow.
//// - **A multi-hit** lands when the multi roll is below the caster's multi-hit chance
////   (`0x140460670`): each blow gets an extra hit of its damage before critical and
////   glance times the multi-hit size (`0x140460a30`), with no second look at a target's
////   vitals. The extra hit is mitigated, changed by the damage taken (a flat offset applies
////   to it whole), soaked and shielded as a hit is, after the blow's own hit; it is never
////   critical and never glances, and one that rounds to 0 is none. A target the blow left
////   at the least health takes none. The client rolls nothing, so what the size
////   multiplies, the order and these limits are the server's choice.
//// - **The extra hit is told** as one entry of the description's `hits` (kind 2, a hit;
////   `opcode.0x7f4.hit_entry`), from which the client makes its own number and log line.
////   The description's other fields are the blow's own hit alone, and its one killed bit
////   is set when either kills (`multi_hit.main_fields`). A reader of what the health took
////   adds both (`health_damage_with_overkill`, `damages`).
//// - **One roll of each kind for each strike.** A strike with several blows rolls once,
////   so a deflect misses all, a critical hit multiplies all, a glance reduces all and a
////   multi-hit adds an extra hit to each.

import genesis_prime/data/gap
import genesis_prime/data/message/combat_result.{Critical, Hit}
import genesis_prime/data/message/damage_type
import genesis_prime/data/message/spell_damage_description.{
  type SpellDamageDescription, SpellDamageDescription,
}
import genesis_prime/data/message/spell_hit_entry.{
  type SpellHitEntry, SpellHitEntry,
}
import genesis_prime/platform/random
import genesis_prime/shared/combat/damage
import genesis_prime/shared/combat/heal_parts
import genesis_prime/shared/combat/rating.{type Formulas}
import genesis_prime/shared/unit/unit_properties
import gleam/float
import gleam/int
import gleam/list
import gleam/option.{type Option, None, Some}

/// One damage effect as the caster worked it out: the Spell4Effects row, the
/// damage type, the damage before any critical hit, the effect's delay (the client
/// applies the description after it), and the effect's `threatMultiplier`, which the
/// struck creature's threat reads.
pub type Blow {
  Blow(
    spell4_effects_id: Int,
    damage_type: Int,
    damage: Amount,
    delay_ms: Int,
    threat_multiplier: Float,
  )
}

/// A blow's damage before any critical hit: a whole number the caster worked out
/// (`Worked`), or a formula whose target kinds the struck unit's owner finishes with
/// its vitals when the blow lands (`ByTarget`, genesis_prime/shared/combat/damage `Partial`).
pub type Amount {
  Worked(Int)
  ByTarget(damage.Partial)
}

/// What the caster brings to a strike: its blows, its critical hit chance and
/// severity, its strikethrough and its multi-hit chance and size (the share of a blow's
/// damage an extra hit has), as fractions (1.5 is a half again).
pub type Offence {
  Offence(
    blows: List(Blow),
    crit_chance: Float,
    crit_severity: Float,
    strikethrough: Float,
    multi_chance: Float,
    multi_size: Float,
  )
}

/// What the target brings, as fractions: its chances to deflect, to deflect a
/// critical hit and to glance, the share a glance takes off, its mitigation of
/// each damage type, and what its damage taken of each damage type becomes.
pub type Defence {
  Defence(
    deflect_chance: Float,
    crit_deflect_chance: Float,
    glance_chance: Float,
    glance_amount: Float,
    physical_mitigation: Float,
    tech_mitigation: Float,
    magic_mitigation: Float,
    /// The most of each blow the shield takes, as a fraction (ShieldMitigationMax,
    /// property 175): 0 for a unit with no shield. A spell can raise it past 1, which is the
    /// whole blow.
    shield_mitigation_max: Float,
    /// Physical damage taken: DamageTakenMultiplier_Physical (159) and
    /// DamageTakenOffset_Physical (150).
    physical_taken: DamageTaken,
    /// Tech damage taken: DamageTakenMultiplier_Tech (160) and DamageTakenOffset_Tech
    /// (151).
    tech_taken: DamageTaken,
    /// Magic damage taken: DamageTakenMultiplier_Magic (161) and
    /// DamageTakenOffset_Magic (152).
    magic_taken: DamageTaken,
  )
}

/// What a blow's damage after mitigation becomes for one damage type: times
/// `multiplier`, plus `offset`.
pub type DamageTaken {
  DamageTaken(multiplier: Float, offset: Float)
}

/// Damage taken as it is dealt: a multiplier of 1 and an offset of 0.
pub const as_dealt = DamageTaken(multiplier: 1.0, offset: 0.0)

/// A defence that stops nothing: every chance and mitigation 0, and no shield.
pub const unprotected =
  Defence(
    deflect_chance: 0.0,
    crit_deflect_chance: 0.0,
    glance_chance: 0.0,
    glance_amount: 0.0,
    physical_mitigation: 0.0,
    tech_mitigation: 0.0,
    magic_mitigation: 0.0,
    shield_mitigation_max: 0.0,
    physical_taken: as_dealt,
    tech_taken: as_dealt,
    magic_taken: as_dealt,
  )

/// The caster's rolls for a strike, each in [0, 1) as drawn from the caster's seed so a
/// recording replays them: the critical hit roll, the deflect roll, the glance roll and
/// the multi-hit roll. A `multi` of 1.0, which is below no chance, is a strike that drew
/// none.
pub type Rolls {
  Rolls(crit: Float, deflect: Float, glance: Float, multi: Float)
}

/// An absorb pool on the struck unit (`Spell4Effects.effectType.29`): the cast effect that
/// gave it, what is left of it, the damage types it takes as a mask (bit 1 Physical, 2 Tech,
/// 4 Magic) and the amount it began with. A unit's pools are kept in start order, which is the
/// order they soak in.
pub type Absorb {
  Absorb(source: unit_properties.Source, left: Int, mask: Int, began_with: Int)
}

/// One landed blow as the go's target info carries it: the effect's row and
/// delay, and the damage description the client makes the number, the hit
/// reaction and the combat log line from.
pub type Description {
  Description(
    spell4_effects_id: Int,
    delay_ms: Int,
    damage: SpellDamageDescription,
  )
}

/// What a strike did to a unit with `health`, `shield` and `absorbs` before it.
pub type Outcome {
  /// The blows landed: a description for each, the health and the shield after
  /// them, the absorbs left (a pool used up is dropped) and whether a blow took the
  /// health to 0.
  Landed(
    descriptions: List(Description),
    health: Int,
    shield: Int,
    absorbs: List(Absorb),
    killed: Bool,
  )
  /// The target deflected the whole strike.
  Deflected
}

/// A unit's defence from its properties, one rule for a creature and a player: `value` reads
/// the unit's number for a UnitProperty2 id. A player's ratings (33, 43, 58, 61) are item
/// properties (flag 4, valuePerPoint 10) its worn items give, so it reads them as a creature
/// does; the resists (26 to 28) are no item property and stay at their default for it. Each
/// chance is a rating formula's result from the base and rating at the level (`0x140463340`
/// deflect, `0x140463ac0` critical deflect, `0x140461a30` glance chance, `0x1404615f0` glance
/// amount); a mitigation is GameFormula 1234 from Armor plus the resist of its type and the two
/// offsets (`0x140464240`); the damage taken of a type is its multiplier and offset
/// (`UnitProperty2.damage_heal_multipliers`). `shield_mitigation_max` (175) is 0 for a creature.
pub fn defence_of(
  formulas formulas: Formulas,
  level level: Int,
  value value: fn(Int) -> Float,
  shield_mitigation_max shield_mitigation_max: Float,
) -> Defence {
  let mitigation = fn(offset_of_type, resist) {
    rating.mitigation_fraction(
      formulas:,
      level:,
      // 103 DamageMitigationPctOffset, and the offset of the type (144 to 146).
      base: value(103) +. value(offset_of_type),
      // Armor plus the resist of the type (26 to 28).
      rating: value(unit_properties.armor.value) +. value(resist),
    )
  }
  let taken = fn(type_index) {
    DamageTaken(
      multiplier: value(
        unit_properties.damage_taken_multiplier_physical.value + type_index,
      ),
      offset: value(
        unit_properties.damage_taken_offset_physical.value + type_index,
      ),
    )
  }
  Defence(
    // 101 BaseAvoidChance and 33 Rating_AvoidIncrease.
    deflect_chance: rating.to_fraction(
      formula: formulas.deflect_chance,
      level:,
      base: value(101),
      rating: value(33),
    ),
    // 105 BaseAvoidCritChance and 43 Rating_CritChanceDecrease.
    crit_deflect_chance: rating.to_fraction(
      formula: formulas.crit_deflect,
      level:,
      base: value(105),
      rating: value(43),
    ),
    // 164 BaseGlanceChance and 58 RatingGlanceChance.
    glance_chance: rating.to_fraction(
      formula: formulas.glance_chance,
      level:,
      base: value(164),
      rating: value(58),
    ),
    // 195 BaseGlanceAmount and 61 RatingGlanceAmount.
    glance_amount: rating.to_fraction(
      formula: formulas.glance_amount,
      level:,
      base: value(195),
      rating: value(61),
    ),
    physical_mitigation: mitigation(144, 26),
    tech_mitigation: mitigation(145, 27),
    magic_mitigation: mitigation(146, 28),
    shield_mitigation_max:,
    physical_taken: taken(0),
    tech_taken: taken(1),
    magic_taken: taken(2),
  )
}

/// The bytes of the critical hit, deflect and glance rolls of one strike: 4 for each.
/// The multi-hit roll's word is drawn apart, after every other roll of a seed.
pub const roll_bytes = 12

/// The rolls the seed's 12 bytes make: three fractions of 4 bytes each, so each
/// roll is a multiple of 2^-32 below 1, and no multi-hit. `Error(Nil)` for any other
/// length.
pub fn rolls_of(bytes bytes: BitArray) -> Result(Rolls, Nil) {
  case bytes {
    <<crit:size(32), deflect:size(32), glance:size(32)>> ->
      Ok(Rolls(
        crit: random.fraction(crit),
        deflect: random.fraction(deflect),
        glance: random.fraction(glance),
        multi: 1.0,
      ))
    _ -> Error(Nil)
  }
}

/// The draws of one heal, each a fraction in [0, 1) from the caster's seed: its critical roll
/// and its multi-heal roll, none for one that was not drawn.
pub type HealDraw {
  HealDraw(critical: Option(Float), multi: Option(Float))
}

/// A heal that drew nothing: plain, and no multi-heal.
pub const no_heal_draw = HealDraw(critical: None, multi: None)

/// A heal after its rolls: whether it is critical, its amount, and the amount of the extra
/// heal of a multi-heal, none without one.
pub type HealRoll {
  HealRoll(critical: Bool, amount: Int, extra: Option(Int))
}

/// The seed bytes of the draws of `count` heals: a 4-byte word for each critical roll, then
/// one for each multi-heal roll.
pub fn heal_draw_bytes(count count: Int) -> Int {
  count * 2 * random.word_bytes
}

/// The draws the words of a seed of `heal_draw_bytes` make, one for each heal in order: the
/// first half are the critical rolls, the second the multi-heal rolls.
pub fn heal_draws_of(bytes bytes: BitArray) -> List(HealDraw) {
  let words = random.words(bytes:)
  let #(criticals, multis) = list.split(words, list.length(words) / 2)
  use critical, multi <- list.map2(criticals, multis)
  HealDraw(
    critical: Some(random.fraction(critical)),
    multi: Some(random.fraction(multi)),
  )
}

/// A heal of `amount` after its rolls. It is critical when `draw.critical` is below the
/// healer's `critical.chance`, its amount then `amount` x `critical.severity` rounded (half
/// away from zero), taken before the heal multipliers and the split of the vitals. The chance
/// is the healer's own, with no critical deflect taken off (text 449462 is the deflect's; the
/// heal has no struck unit whose deflect applies, a server's choice). The chance is the
/// client's critical chance (text 449461, GameFormula 1231, UnitProperty2 102 and 34) and the
/// severity its critical severity (text 449466, GameFormula 1232, UnitProperty2 127 and 47),
/// both from `rating.critical_of`; that a heal rolls them is the server's choice (the client's
/// heal path is not traced: RaiseDamageOrHealingDone 0x140429630 reads a critical result, not
/// its roll). It is a multi-heal when `draw.multi` is below the healer's `multi.chance`
/// (`0x140460670`): the extra heal is `amount` x `multi.size` (`0x140460a30`) rounded, of the
/// amount before the critical and never critical itself (a server's choice, as a
/// multi-hit's), and one that rounds to 0 is none. A heal that drew nothing is plain.
pub fn heal_rolled(
  draw draw: HealDraw,
  critical critical: rating.Critical,
  multi multi: rating.MultiHit,
  amount amount: Int,
) -> HealRoll {
  let extra = case draw.multi {
    Some(roll) if roll <. multi.chance ->
      case float.round(int.to_float(amount) *. multi.size) {
        extra if extra > 0 -> Some(extra)
        _ -> None
      }
    _ -> None
  }
  case draw.critical {
    Some(roll) if roll <. critical.chance ->
      HealRoll(
        critical: True,
        amount: float.round(int.to_float(amount) *. critical.severity),
        extra:,
      )
    _ -> HealRoll(critical: False, amount:, extra:)
  }
}

/// The next heal draw of a list, and those left: no draw when the list is empty. The go and
/// the tick of the caster's own heals take their draws this way
/// (`cast_heal.heal_rolls_needed`).
pub fn heal_roll_taken(
  rolls rolls: List(HealDraw),
) -> #(HealDraw, List(HealDraw)) {
  case rolls {
    [draw, ..rest] -> #(draw, rest)
    [] -> #(no_heal_draw, [])
  }
}

/// The hit rule: what `offence` does to a unit with `target` vitals, `absorbs` and
/// `defence`, on `rolls`. A health of 0 is a dead unit, which no strike reaches
/// (genesis_prime/unit/creature/creature_life and genesis_prime/unit/life/player_life refuse
/// it first). A unit that holds no pool passes `[]`. No blow leaves the target less than
/// `least_health`: 0 for a strike that may kill, 1 for a duel opponent's (the duel ends
/// there, and no one dies of it). A blow stopped there is told as the whole blow, with no
/// killed bit and no overkill.
pub fn apply(
  target target: damage.Vitals,
  absorbs absorbs: List(Absorb),
  offence offence: Offence,
  defence defence: Defence,
  rolls rolls: Rolls,
  least_health least_health: Int,
) -> Outcome {
  let deflect_chance =
    float.max(0.0, defence.deflect_chance -. offence.strikethrough)
  case rolls.deflect <. deflect_chance {
    True -> Deflected
    False -> {
      let crit_chance =
        float.max(0.0, offence.crit_chance -. defence.crit_deflect_chance)
      let critical = rolls.crit <. crit_chance
      let glancing = rolls.glance <. defence.glance_chance
      let #(descriptions, left, shield_left, absorbs_left, killed) =
        list.fold(
          offence.blows,
          #([], target.health, target.shield, absorbs, False),
          fn(so_far, blow) {
            let #(done, left, shield_left, absorbs_left, killed) = so_far
            let base_damage = case blow.damage {
              Worked(whole) -> whole
              ByTarget(partial) ->
                float.round(damage.finish(
                  partial:,
                  target: damage.Vitals(
                    ..target,
                    health: left,
                    shield: shield_left,
                  ),
                ))
            }
            let raw = case critical {
              True ->
                float.round(int.to_float(base_damage) *. offence.crit_severity)
              False -> base_damage
            }
            let glanced = case glancing {
              True -> float.round(int.to_float(raw) *. defence.glance_amount)
              False -> 0
            }
            let main =
              land(
                raw:,
                glanced:,
                blow:,
                defence:,
                health: left,
                shield: shield_left,
                absorbs: absorbs_left,
                least_health:,
              )
            let extra_raw = case
              rolls.multi <. offence.multi_chance
              && main.health > int.min(least_health, left)
            {
              True ->
                float.round(int.to_float(base_damage) *. offence.multi_size)
              False -> 0
            }
            let extra = case extra_raw > 0 {
              True ->
                Some(land(
                  raw: extra_raw,
                  glanced: 0,
                  blow:,
                  defence:,
                  health: main.health,
                  shield: main.shield,
                  absorbs: main.absorbs,
                  least_health:,
                ))
              False -> None
            }
            let after = option.unwrap(extra, main)
            let kills = main.kills || after.kills
            let description =
              Description(
                spell4_effects_id: blow.spell4_effects_id,
                delay_ms: blow.delay_ms,
                damage: described(blow:, main:, extra:, kills:, critical:),
              )
            #(
              [description, ..done],
              after.health,
              after.shield,
              after.absorbs,
              killed || kills,
            )
          },
        )
      Landed(
        descriptions: list.reverse(descriptions),
        health: left,
        shield: shield_left,
        absorbs: absorbs_left,
        killed:,
      )
    }
  }
}

/// What the pools take of one blow of `damage` after mitigation, and the pools left: each
/// pool whose mask holds the blow's `damage_type` (the message's DamageType value),
/// oldest first, gives up to what it has left until the damage is taken, and a pool used
/// up is dropped (`Spell4Effects.effectType.29`). A pool whose mask does not hold the
/// type is untouched, and a blow of 0 takes nothing. No pool soaks nothing.
fn soak(
  absorbs absorbs: List(Absorb),
  damage_type damage_type: Int,
  damage damage: Int,
) -> #(Int, List(Absorb)) {
  let #(to_take, kept) =
    list.fold(absorbs, #(int.max(0, damage), []), fn(so_far, absorb) {
      let #(to_take, kept) = so_far
      case to_take > 0 && holds(absorb:, damage_type:) {
        False -> #(to_take, [absorb, ..kept])
        True -> {
          let taken = int.min(absorb.left, to_take)
          let left = absorb.left - taken
          case left > 0 {
            True -> #(to_take - taken, [Absorb(..absorb, left:), ..kept])
            False -> #(to_take - taken, kept)
          }
        }
      }
    })
  #(int.max(0, damage) - to_take, list.reverse(kept))
}

/// Whether the pool takes blows of `damage_type`: bit 2^(t-1) of its mask is set for the
/// type t (`Spell4Effects.effectType.29`).
fn holds(absorb absorb: Absorb, damage_type damage_type: Int) -> Bool {
  let bit = case damage_type.from_value(damage_type) {
    damage_type.Physical -> 1
    damage_type.Tech -> 2
    damage_type.Magic -> 4
    damage_type.Heal
    | damage_type.HealShields
    | damage_type.Fall
    | damage_type.Suffocate
    | damage_type.Other(..) -> 0
  }
  int.bitwise_and(absorb.mask, bit) != 0
}

/// A blow's `amount` after mitigation, as the target's damage taken of its damage
/// type makes it.
fn taken_by(
  defence defence: Defence,
  blow blow: Blow,
  amount amount: Int,
) -> Int {
  let taken = case damage_type.from_value(blow.damage_type) {
    damage_type.Physical -> defence.physical_taken
    damage_type.Tech -> defence.tech_taken
    damage_type.Magic -> defence.magic_taken
    damage_type.Heal
    | damage_type.HealShields
    | damage_type.Fall
    | damage_type.Suffocate
    | damage_type.Other(..) -> as_dealt
  }
  int.max(
    0,
    float.round(int.to_float(amount) *. taken.multiplier +. taken.offset),
  )
}

fn mitigation_of(defence defence: Defence, blow blow: Blow) -> Float {
  case damage_type.from_value(blow.damage_type) {
    damage_type.Physical -> defence.physical_mitigation
    damage_type.Tech -> defence.tech_mitigation
    damage_type.Magic -> defence.magic_mitigation
    damage_type.Heal
    | damage_type.HealShields
    | damage_type.Fall
    | damage_type.Suffocate
    | damage_type.Other(..) -> 0.0
  }
}

/// One hit as it landed: what of it was raw, glanced off, mitigated and soaked
/// (`absorbed`), shielded and taken of the health, the part of that beyond the health, and
/// the health, shield and pools it left.
type Landing {
  Landing(
    raw: Int,
    glanced: Int,
    absorbed: Int,
    shielded: Int,
    to_health: Int,
    overkill: Int,
    health: Int,
    shield: Int,
    absorbs: List(Absorb),
    kills: Bool,
  )
}

/// Lands a hit of `raw` damage of the blow, `glanced` of which a glance took off, on a unit with
/// `health`, `shield` and `absorbs`: mitigation, damage taken, the pools, the shield and
/// the health in turn.
fn land(
  raw raw: Int,
  glanced glanced: Int,
  blow blow: Blow,
  defence defence: Defence,
  health health: Int,
  shield shield: Int,
  absorbs absorbs: List(Absorb),
  least_health least_health: Int,
) -> Landing {
  let after_glance = raw - glanced
  let mitigated_to =
    float.round(
      int.to_float(after_glance) *. { 1.0 -. mitigation_of(defence:, blow:) },
    )
  let damage = taken_by(defence:, blow:, amount: mitigated_to)
  let #(soaked, absorbs) =
    soak(absorbs:, damage_type: blow.damage_type, damage:)
  let rest = damage - soaked
  let shielded =
    float.round(int.to_float(rest) *. defence.shield_mitigation_max)
    |> int.min(rest)
    |> int.min(shield)
  let to_health = rest - shielded
  let floor = int.min(least_health, health)
  let after = int.max(floor, health - to_health)
  let overkill = case floor {
    0 -> int.max(0, to_health - health)
    _ -> 0
  }
  Landing(
    raw:,
    glanced:,
    absorbed: int.max(0, after_glance - damage) + soaked,
    shielded:,
    to_health:,
    overkill:,
    health: after,
    shield: shield - shielded,
    absorbs:,
    kills: health > 0 && after == 0,
  )
}

/// The kind of a hit entry the client shows as a hit (`opcode.0x7f4.hit_entry`).
const hit_entry_kind = 2

fn described(
  blow blow: Blow,
  main main: Landing,
  extra extra: Option(Landing),
  kills kills: Bool,
  critical critical: Bool,
) -> SpellDamageDescription {
  SpellDamageDescription(
    raw_damage: main.raw,
    scaled_raw_damage: main.raw,
    absorbed: main.absorbed,
    shield_absorbed: main.shielded,
    health_damage_with_overkill: main.to_health,
    overkill: main.overkill,
    glance: main.glanced,
    killed: case kills {
      True -> 1
      False -> 0
    },
    combat_result: case critical {
      True -> Critical
      False -> Hit
    },
    damage_type: damage_type.from_value(blow.damage_type),
    hits: case extra {
      Some(extra) -> [entry_of(extra)]
      None -> []
    },
  )
}

/// The hit entry of a multi-heal's extra heal, from which the client makes its own number
/// and log line: the split's amount and overheal (`opcode.0x7f4.hit_entry`).
pub fn heal_entry(split split: heal_parts.Split) -> SpellHitEntry {
  SpellHitEntry(
    raw_damage: split.amount,
    amount: split.amount,
    overheal: split.overheal,
    absorption: 0,
    shield: 0,
    glance: 0,
    overkill: 0,
    kind: hit_entry_kind,
  )
}

fn entry_of(extra: Landing) -> SpellHitEntry {
  SpellHitEntry(
    raw_damage: extra.raw,
    amount: extra.to_health - extra.overkill,
    overheal: 0,
    absorption: extra.absorbed,
    shield: extra.shielded,
    glance: extra.glanced,
    overkill: extra.overkill,
    kind: hit_entry_kind,
  )
}

/// Each hit of a description as a damage of its own, the blow's own hit first: a hit
/// entry's amount is the health's without its overkill, and the entry has the blow's
/// damage type.
pub fn damages(
  damage damage: SpellDamageDescription,
) -> List(SpellDamageDescription) {
  [
    SpellDamageDescription(..damage, hits: []),
    ..list.map(damage.hits, fn(entry) {
      SpellDamageDescription(
        raw_damage: entry.raw_damage,
        scaled_raw_damage: entry.raw_damage,
        absorbed: entry.absorption,
        shield_absorbed: entry.shield,
        health_damage_with_overkill: entry.amount + entry.overkill,
        overkill: entry.overkill,
        glance: entry.glance,
        killed: 0,
        combat_result: Hit,
        damage_type: damage.damage_type,
        hits: [],
      )
    })
  ]
}

/// The health damage, overkill included, of every hit of a description.
pub fn health_damage_with_overkill(
  damage damage: SpellDamageDescription,
) -> Int {
  list.fold(damage.hits, damage.health_damage_with_overkill, fn(sum, entry) {
    sum + entry.amount + entry.overkill
  })
}

/// Whether the client is told this description as a critical hit.
pub fn is_critical(description description: Description) -> Bool {
  description.damage.combat_result == Critical
}

/// What a blow's mitigation does not do that the client's does.
pub fn gaps() -> List(gap.Entry) {
  [
    gap.Entry(
      area: "Damage mitigation",
      missing: "the tech and magic mitigation percentages: the server takes them by the physical formula from their twin properties, which the client's code was not read for",
    ),
  ]
}
