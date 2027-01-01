//// A unit's properties: each UnitProperty2 id's base and value, and the property
//// modifiers of spells that change the value for their time. The connection keeps one
//// `Properties` for its player (genesis_prime/unit/state `State`), applies and
//// removes a modifier of the player's own spell when the cast rule says so
//// (genesis_prime/unit/cast/cast `CasterChangeStarts`, `CasterChangeEnds`), tells the player's
//// client and its viewers the entries that changed (0x93a), and hands each rule the
//// value it reads. A creature's process keeps one for its unit from its bases
//// (`of_creature`), and applies and removes a modifier of a player's spell on it
//// (genesis_prime/unit/creature/creature `ModifierStarts`, `ModifierEnds`). The module is
//// pure.
////
//// ```
//// cast rule                connection                         clients
////  go + delay
////    CasterChangeStarts ─────▶ apply(source, modifier) ─────────▶ 0x93a to the player,
////                            changed entries                   PropertiesChanged to viewers
////                            a maximum or a regeneration ───▶ player_life takes the new numbers
////  go + delay + duration, a node taken off, the caster dies
////    CasterChangeEnds ───────▶ remove(source) ──────────────────▶ 0x93a, PropertiesChanged
////
//// strike, damage, defence, regeneration ◀── value(property)
//// ```
////
//// - **The client works out no property.** It stores the base and the value of each
////   property that 0x262 or 0x93a last sent, so the server works out every value and
////   sends the result (`UnitProperty2.client_value`, `opcode.0x93a`).
//// - **The base** is the property's word in the player's 0x262 and, for a property the
////   0x262 does not list, the property's UnitProperty2 defaultValue, which is what the
////   client starts every property of a player at (`opcode.0x262`,
////   `SetUnitPropertiesFromCreate` 0x1404584b0).
//// - **One modifier** changes a value x to x * multiplier + flat, plus perLevel * the
////   player's level when perLevel is set (`Spell4Effects.effectType.11.change`).
//// - **Several modifiers on one property** apply to the base in the order they
////   started, each to the result of the one before. This is the server's choice: the
////   client has no value for it, and the mode of a row (dataBits01) does not change the
////   formula. A retail 0x93a recording of Swiftness 10663 with Sprint 1921 on
////   MoveSpeedMultiplier would settle it (`Spell4Effects.effectType.11.change`).
//// - **A conversion adds a share of one property to another.** A UnitPropertyConversion
////   row makes property `to` gain `share` times the value of property `from`
////   (`Spell4Effects.effectType.145`). The client works out no property, so the server
////   works out the amount. This is the server's choice: values are worked out
////   from the bases in two passes after any start or end, first each change in the order
////   it started, then each conversion in the order it started, each adding its share of the
////   source's value as the values stand at that point, so a conversion sees a change that
////   started after it and a pair of conversions runs once each with no loop. A chain does
////   not settle: a conversion into another conversion's source that started later is not
////   seen by the earlier one (row 228153, 34 into 47, started after row 229304, 47 into 60,
////   leaves 60 as 47 stood before it; no level-1 tree holds 228153's spell 87367). Whether
////   the source is the property's base or its value, when the share is recomputed and how
////   the rows' orderIndex orders conversions are not read; a retail 0x93a of an Engineer's
////   property 60 with Critical Severity gear would settle them.
//// - **A change reports the property's base and value** as the 0x93a carries them, for
////   the properties whose value changed, in property order, so a modifier that leaves the
////   value as it was reports nothing.
//// - **A change of the worn items or of the level sets bases** (`rebased`): the gear's
////   Base Health, ratings, armor and shield properties (genesis_prime/shared/item/gear `bases`)
////   replace the held bases as 32-bit floats, a live modifier is applied to them again,
////   and the entries whose base or value moved are reported as a modifier's are.
//// - **A modifier is read by a rule only for the properties the rules name.** The
////   constants below name them; a modifier on any other property is held and sent, and
////   no rule reads it (for example FallingDamageMultiplier, 134: falling damage is not
////   handled). A creature's chase speed reads MoveSpeedMultiplier, 100, and a player's
////   movement does not: the client moves the player at it and the server checks no speed.
//// - **Stacking is the per-source rule only.** `Spell4StackGroup.server_rule` has more
////   rules than one slot for each source: type 0 is one slot for each unit shared by
////   casters, type 1 one for each caster, and a stronger one keeps the slot by priority.
////   Only the per-source rule is built, so two casters' modifiers both count. Properties
////   133, 138 and 139 are held and sent, and no rule reads them.
//// - **An Interrupt Armor row is a modifier of property 44** (InterruptArmor_Threshold),
////   x * 1.0 + its points, built by `interrupt_armor_modifier`: the client clamps the armor
////   to this property, whose default for a player is 0.0, so the armor shows only while the
////   property is raised, and the player's armor follows it
////   (`Spell4Effects.effectType.52`, `opcode.0x938.interrupt_armor`). A maximum a
////   row sets to -1 (infinite, Unstoppable Force) stays -1 under a later grant of points
////   (Barrier), so a grant never takes the immunity away: a guess (`changed_value`).
////
//// What happens at each failure point:
////
//// | Step | Killed there | Twice at once | Late |
//// |---|---|---|---|
//// | A modifier starts | the connection restarts from storage with the table's bases and no modifier, and the client is created again | the same source applied twice is held once | n/a |
//// | A modifier ends | as above | the same source removed twice changes nothing the second time | removing a source that is not held changes nothing |
//// | The caster dies | each modifier of its casts is removed by the cast rule's `CasterChangeEnds`, each reported | | |
//// | The caster leaves | the connection's `unit/state.State` goes with its properties; the next entry starts from the bases | | |

import genesis_prime/data/gap
import genesis_prime/data/message/float32
import genesis_prime/data/message/unit_property.{type UnitProperty, UnitProperty}
import genesis_prime/data/table/id.{
  type Spell4EffectsId, type UnitProperty2Id, UnitProperty2Id,
}
import genesis_prime/data/table/loader/store as table_store
import genesis_prime/data/table/unit_property2
import gleam/bool
import gleam/dict.{type Dict}
import gleam/int
import gleam/list
import gleam/option.{Some}
import gleam/result

/// The client's property slots: ids 0 to 196. Its 0x93a handler fails an entry of id 197
/// (0xc5) or more and drops the rest of the frame (`opcode.0x93a`, 0x140466a90).
pub const client_property_slots = 197

/// Strength (0): the attribute a formula's parameter type 1 reads (`0x140566d40`).
pub const strength = UnitProperty2Id(0)

/// Dexterity (1): the attribute a formula's parameter type 2 reads (`0x140566d40`).
pub const dexterity = UnitProperty2Id(1)

/// Technology (2): the attribute a formula's parameter type 3 reads (`0x140566d40`).
pub const technology = UnitProperty2Id(2)

/// Magic (3): the attribute a formula's parameter type 4 reads (`0x140566d40`).
pub const magic = UnitProperty2Id(3)

/// Wisdom (4): the attribute a formula's parameter type 5 reads (`0x140566d40`).
pub const wisdom = UnitProperty2Id(4)

/// BaseFocusPool (5): the maximum Focus `Unit:GetMaxFocus` reads (`0x14064a810`).
pub const focus_pool = UnitProperty2Id(5)

/// RatingFocusRecovery (6): the rating that raises the in-combat Focus recovery
/// (`FUN_1404602f0`).
pub const focus_recovery_rating = UnitProperty2Id(6)

/// BaseHealth (7): the maximum health `Unit:GetMaxHealth` reads
/// (`Unit.GetMaxHealth`).
pub const base_health = UnitProperty2Id(7)

/// HealthRegenMultiplier (8): what a player's health regeneration is multiplied by.
pub const health_regen_multiplier = UnitProperty2Id(8)

/// MountSpeedMultiplier (191): what the rider's ride speed is multiplied by
/// (`UnitProperty2.191`), which a mount's sprint and a riding licence raise.
pub const mount_speed_multiplier = UnitProperty2Id(191)

/// Rating_MultiHitChance (29): the rating the multi-hit chance formula takes
/// (`0x140460670`).
pub const multi_hit_chance_rating = UnitProperty2Id(29)

/// Rating_AvoidReduce (32): the rating the strikethrough formula takes, worn gear's sum
/// (`0x140462ef0`).
pub const strikethrough_rating = UnitProperty2Id(32)

/// Rating_CritChanceIncrease (34): the rating the critical hit chance formula takes, worn
/// gear's sum (`0x140463700`).
pub const crit_chance_rating = UnitProperty2Id(34)

/// AssaultRating (35): the rating the damage formulas read.
pub const assault_rating = UnitProperty2Id(35)

/// SupportRating (36): the rating the damage formulas read.
pub const support_rating = UnitProperty2Id(36)

/// ResourceMax_0 (9): the maximum of the sprint energy, resource slot 0 (stat 2)
/// (`UnitProperty2.ResourceMax_0`). The client's default is 0. 145 rows of Spell4Effects
/// change it (`spell.property9_16.rows`), so the meter follows it.
pub const sprint_maximum = UnitProperty2Id(9)

/// ResourceRegenMultiplier_0 (16): what the sprint energy's refill is multiplied by
/// (`UnitProperty2.ResourceRegenMultiplier_0`). The client's default is 0; Spell4 1316's
/// effect 1923 sets it to x0. 125 rows of Spell4Effects change it
/// (`spell.property9_16.rows`), so the meter follows it.
pub const sprint_refill_multiplier = UnitProperty2Id(16)

/// ResourceMax_7 (38): the maximum of the dash energy, resource slot 7 (stat 9)
/// (`UnitProperty2.ResourceMax_7.dash`).
pub const dash_maximum = UnitProperty2Id(38)

/// ResourceRegenMultiplier_7 (39): what the dash energy's refill is multiplied by
/// (`UnitProperty2.ResourceMax_7.dash`).
pub const dash_refill_multiplier = UnitProperty2Id(39)

/// Stamina (40): the attribute a formula's parameter type 11 reads (`0x140566d40`).
pub const stamina = UnitProperty2Id(40)

/// ShieldCapacityMax (41): the most shield a unit holds.
pub const shield_capacity_max = UnitProperty2Id(41)

/// Armor (42): the rating the defence formulas read.
pub const armor = UnitProperty2Id(42)

/// InterruptArmor_Threshold (44): the most Interrupt Armor a unit holds, which the client
/// clamps stat 21 to (`opcode.0x938.interrupt_armor`).
pub const interrupt_armor_threshold = UnitProperty2Id(44)

/// RatingCritSeverityIncrease (47): the rating the critical hit severity formula takes,
/// worn gear's sum (`0x140463e80`).
pub const crit_severity_rating = UnitProperty2Id(47)

/// MoveSpeedMultiplier (100): what a creature's chase speed is multiplied by.
pub const move_speed_multiplier = UnitProperty2Id(100)

/// BaseCritChance (102): the base the critical hit chance formula takes.
pub const base_crit_chance = UnitProperty2Id(102)

/// BaseAvoidReduceChance (104): the base the strikethrough formula takes.
pub const base_avoid_reduce_chance = UnitProperty2Id(104)

/// CriticalHitSeverityMultiplier (127): the base the critical hit severity formula
/// takes.
pub const critical_hit_severity_multiplier = UnitProperty2Id(127)

/// DamageDealtMultiplierSpell (140): the first of the three damage-dealt multipliers, one
/// for each damage type 1 to 3 (140 + damage type, `0x140565600`); a creature's blow
/// is multiplied by the one of its type.
pub const damage_dealt_multiplier_spell = UnitProperty2Id(140)

/// DamageTakenOffsetPhysical (150): the first of the three damage-taken offsets, one for
/// each damage type 1 to 3 (150 + damage type - 1), added to the blow after the
/// multiplier (`UnitProperty2.damage_heal_multipliers`).
pub const damage_taken_offset_physical = UnitProperty2Id(150)

/// DamageTakenMultiplierPhysical (159): the first of the three damage-taken multipliers,
/// one for each damage type 1 to 3 (159 + damage type - 1), which a blow is multiplied by
/// after armor (`UnitProperty2.damage_heal_multipliers`).
pub const damage_taken_multiplier_physical = UnitProperty2Id(159)

/// HealingMultiplierOutgoing (162): what a healer's heal is multiplied by.
pub const healing_multiplier_outgoing = UnitProperty2Id(162)

/// HealingMultiplierIncoming (163): what the healed unit's heal is multiplied by.
pub const healing_multiplier_incoming = UnitProperty2Id(163)

/// HealToShieldConversion (111): the share of a health heal that goes to the unit's shield
/// instead, 0 by default.
pub const heal_to_shield_conversion = UnitProperty2Id(111)

/// BaseMultiHitAmount (112): the base the multi-hit size formula takes (`0x140460a30`).
pub const base_multi_hit_amount = UnitProperty2Id(112)

/// BaseMultiHitChance (154): the base the multi-hit chance formula takes
/// (`0x140460670`).
pub const base_multi_hit_chance = UnitProperty2Id(154)

/// ShieldMitigationMax (175): the most of a blow the shield takes.
pub const shield_mitigation_max = UnitProperty2Id(175)

/// RatingIntensity (56): the rating the Focus cost's intensity fraction reads
/// (`FUN_140462af0`).
pub const intensity_rating = UnitProperty2Id(56)

/// Rating_MultiHitAmount (60): the rating the multi-hit size formula takes
/// (`0x140460a30`).
pub const multi_hit_amount_rating = UnitProperty2Id(60)

/// BaseFocusRecoveryInCombat (107): the share of the Focus pool recovered a second in
/// combat, the base the recovery rating adds to (`FUN_1404602f0`).
pub const focus_recovery_in_combat = UnitProperty2Id(107)

/// BaseFocusRecoveryOutofCombat (108): the share of the Focus pool recovered a second
/// out of combat (`GetFocusRegenNonCombat` `0x14064ac80`).
pub const focus_recovery_out_of_combat = UnitProperty2Id(108)

/// FocusCostModifier (135): what a Focus cost is multiplied by (`FUN_140462a90`).
pub const focus_cost_modifier = UnitProperty2Id(135)

/// BaseIntensity (158): the base the Focus cost's intensity fraction adds to
/// (`FUN_140462af0`).
pub const intensity_base = UnitProperty2Id(158)

/// ShieldRegenPct (176): the share of its capacity the shield regenerates a tick.
pub const shield_regen_percent = UnitProperty2Id(176)

/// ShieldTickTime (177): the milliseconds between the shield's regeneration ticks.
pub const shield_tick_time = UnitProperty2Id(177)

/// ShieldRebootTime (178): the milliseconds a broken shield takes to come back.
pub const shield_reboot_time = UnitProperty2Id(178)

/// A change a spell's row makes to the player's properties for its time.
pub type Modifier {
  /// One UnitPropertyModifier row's change to one property: x becomes x * multiplier +
  /// flat + per_level * level (`Spell4Effects.effectType.11.change`: dataBits00 the
  /// property, dataBits02 the multiplier, dataBits03 the flat amount, dataBits04 the
  /// amount for each level of the unit). `mode` is the row's dataBits01, 1 to 4, named by
  /// its number because the client does not settle its meaning and the server's order of
  /// application ignores it.
  Change(
    property: UnitProperty2Id,
    mode: Int,
    multiplier: Float,
    flat: Float,
    per_level: Float,
  )
  /// One UnitPropertyConversion row (`Spell4Effects.effectType.145`): property `to`
  /// gains `share` times the value of property `from` (dataBits01, dataBits02 and
  /// dataBits00). The server works the amount out after every change of the properties,
  /// as the module's doc says.
  Conversion(from: UnitProperty2Id, to: UnitProperty2Id, share: Float)
}

/// The change a type 52 Interrupt Armor row of `points` makes to the maximum, property 44:
/// x * 1.0 + points, a type 11 row's formula, which a plan and a player's armor share. It
/// has no row's mode (0), which the order of application ignores.
pub fn interrupt_armor_modifier(points points: Int) -> Modifier {
  Change(
    property: interrupt_armor_threshold,
    mode: 0,
    multiplier: 1.0,
    flat: int.to_float(points),
    per_level: 0.0,
  )
}

/// What a modifier on the player belongs to: the cast that put it there and the
/// Spell4Effects row, so the cast's end, a removal of the cast and the modifier's own
/// end each take off exactly the modifier they started. A later go of the same cast
/// arms the same source again and holds it once.
pub type Source {
  Source(cast_id: Int, effect_id: Spell4EffectsId)
}

/// A property whose base or value changed, as a 0x93a entry carries it.
pub type Changed {
  Changed(property: UnitProperty2Id, base: Float, value: Float)
}

/// A unit's properties: the base and the value of every UnitProperty2 id and the
/// modifiers that are live, in the order they started.
pub opaque type Properties {
  Properties(
    base: Dict(Int, Float),
    value: Dict(Int, Float),
    live: List(Live),
    level: Int,
  )
}

/// A modifier that is live on the player, with what it belongs to.
type Live {
  Live(source: Source, modifier: Modifier)
}

/// Why the defaults cannot be built from the tables.
type DefaultsError {
  /// A UnitProperty2 row a rule of the server reads is missing: its id.
  NoRow(id: Int)
}

/// The properties the server's rules read, each with a UnitProperty2 row the tables
/// must hold.
const named = [
  focus_pool,
  focus_recovery_rating,
  intensity_rating,
  focus_recovery_in_combat,
  focus_recovery_out_of_combat,
  focus_cost_modifier,
  intensity_base,
  base_health,
  health_regen_multiplier,
  mount_speed_multiplier,
  multi_hit_chance_rating,
  strikethrough_rating,
  crit_chance_rating,
  assault_rating,
  support_rating,
  sprint_maximum,
  sprint_refill_multiplier,
  dash_maximum,
  dash_refill_multiplier,
  shield_capacity_max,
  armor,
  interrupt_armor_threshold,
  crit_severity_rating,
  multi_hit_amount_rating,
  move_speed_multiplier,
  base_crit_chance,
  base_avoid_reduce_chance,
  critical_hit_severity_multiplier,
  damage_dealt_multiplier_spell,
  damage_taken_offset_physical,
  damage_taken_multiplier_physical,
  healing_multiplier_outgoing,
  healing_multiplier_incoming,
  heal_to_shield_conversion,
  base_multi_hit_amount,
  base_multi_hit_chance,
  shield_mitigation_max,
  shield_regen_percent,
  shield_tick_time,
  shield_reboot_time,
]

const defaults_key: table_store.DerivedKey(List(#(UnitProperty2Id, Float))) =
  table_store.DerivedKey("UnitPropertyDefaults")

/// The defaults as a value the tables' load builds once, under the tables' key
/// (genesis_prime/data/table/loader/store `derived`). A UnitProperty2 row a rule reads that
/// the table lacks fails the load.
pub fn derivation() -> table_store.Derivation {
  table_store.derivation(key: defaults_key, build: fn(tables) {
    build(tables:) |> result.map_error(fn(error) { describe(error:) })
  })
}

/// Every UnitProperty2 row's defaultValue, the base of a property no 0x262 lists, or
/// the first row a rule reads that the table lacks; the derivation's body.
fn build(
  tables tables: table_store.Tables,
) -> Result(List(#(UnitProperty2Id, Float)), DefaultsError) {
  let defaults =
    list.map(unit_property2.all(tables), fn(row) {
      #(unit_property2.id(row), row.default_value)
    })
  case
    list.find(named, fn(property) {
      list.key_find(defaults, property) == Error(Nil)
    })
  {
    Ok(missing) -> Error(NoRow(id: missing.value))
    Error(Nil) -> Ok(defaults)
  }
}

/// A sentence that says why the defaults cannot be built, for the message the server
/// stops with.
fn describe(error error: DefaultsError) -> String {
  let NoRow(id:) = error
  "the table UnitProperty2 has no row "
  <> int.to_string(id)
  <> ", which the player's rules read"
}

/// The defaults the tables' load built.
pub fn defaults(
  tables tables: table_store.Tables,
) -> List(#(UnitProperty2Id, Float)) {
  table_store.derived(tables:, key: defaults_key)
}

/// The properties of a player entering the world at `level`: each of `defaults` as
/// base and value, then the base and value `listed` carries for the ids the player's
/// 0x262 lists, no modifier live. The server's own 0x262 lists finite floats.
pub fn new(
  defaults defaults: List(#(UnitProperty2Id, Float)),
  listed listed: List(UnitProperty),
  level level: Int,
) -> Properties {
  let initial =
    list.map(defaults, fn(entry) { #({ entry.0 }.value, entry.1) })
    |> dict.from_list
  let #(base, value) =
    list.fold(listed, #(initial, initial), fn(so_far, entry) {
      #(
        dict.insert(so_far.0, entry.property_id, float_of(bits: entry.base)),
        dict.insert(so_far.1, entry.property_id, float_of(bits: entry.value)),
      )
    })
  Properties(base:, value:, live: [], level:)
}

/// The same properties for a player who now stands at `level`: the level a modifier
/// that starts from now on weighs its per-level amount by (a modifier already live keeps
/// the value it was worked out with).
pub fn at_level(
  properties properties: Properties,
  level level: Int,
) -> Properties {
  Properties(..properties, level:)
}

/// The level the properties weigh a per-level amount by: the player's level.
pub fn level(properties properties: Properties) -> Int {
  properties.level
}

/// The properties of a creature at `level`: each of `bases` as base and value, every
/// UnitProperty2 row's number for the creature (genesis_prime/shared/creature/spawn), no
/// modifier live.
pub fn of_creature(
  bases bases: List(#(UnitProperty2Id, Float)),
  level level: Int,
) -> Properties {
  new(defaults: bases, listed: [], level:)
}

fn float_of(bits bits: Int) -> Float {
  let assert Ok(float) = float32.bits(number: bits) |> result.try(float32.value)
    as "the server's own 0x262 lists finite 32-bit floats"
  float
}

/// The base of a property: the number the 0x262 or the table gave it, which no modifier
/// changes. A property that neither names is a crash: every id a rule or a plan names
/// has a UnitProperty2 row.
pub fn base(
  properties properties: Properties,
  property property: UnitProperty2Id,
) -> Float {
  let assert Ok(base) = dict.get(properties.base, property.value)
    as "every property a rule or a plan names has a UnitProperty2 row"
  base
}

/// The value of a property: its base with every live modifier on it applied in start
/// order, which the rules read and the client holds.
pub fn value(
  properties properties: Properties,
  property property: UnitProperty2Id,
) -> Float {
  let assert Ok(value) = dict.get(properties.value, property.value)
    as "every property a rule or a plan names has a UnitProperty2 row"
  value
}

/// The properties with `modifier` live from `source`, and the entries whose value
/// changed (none for a modifier that changes nothing). A source already live changes
/// nothing: a later go of a cast that arms the effect again does not stack it.
pub fn apply(
  properties properties: Properties,
  source source: Source,
  modifier modifier: Modifier,
) -> #(Properties, List(Changed)) {
  use <- bool.guard(
    when: list.any(properties.live, fn(live) { live.source == source }),
    return: #(properties, []),
  )
  recomputed(
    properties:,
    live: list.append(properties.live, [Live(source:, modifier:)]),
    rebased: dict.new(),
  )
}

/// The properties with the modifier of `source` taken off, and the entries whose value
/// changed; a source that is not live changes nothing. The modifiers after it in start
/// order stay applied to the base.
pub fn remove(
  properties properties: Properties,
  source source: Source,
) -> #(Properties, List(Changed)) {
  case list.find(properties.live, fn(live) { live.source == source }) {
    Error(Nil) -> #(properties, [])
    Ok(_) ->
      recomputed(
        properties:,
        live: list.filter(properties.live, fn(live) { live.source != source }),
        rebased: dict.new(),
      )
  }
}

/// The properties with each base in `bases` set, the live modifiers applied to it again,
/// and the entries whose base or value changed, in property order: the gear's change
/// after a worn item moves or the level rises. A base that is already as given reports
/// nothing. Each base is taken as the 32-bit float the player's 0x262 lists, the
/// number the properties held already are, so a base that only has more digits than
/// 32 bits hold is not a change.
pub fn rebased(
  properties properties: Properties,
  bases bases: List(#(UnitProperty2Id, Float)),
) -> #(Properties, List(Changed)) {
  recomputed(
    properties:,
    live: properties.live,
    rebased: list.map(bases, fn(entry) {
      #({ entry.0 }.value, float_of(bits: float32.to_bits(entry.1)))
    })
      |> dict.from_list,
  )
}

/// The property a modifier changes: the one a Change is on and the one a Conversion
/// adds to.
pub fn changed_property(modifier modifier: Modifier) -> UnitProperty2Id {
  case modifier {
    Change(property:, ..) -> property
    Conversion(to:, ..) -> to
  }
}

/// The value of `property` after one Change on `from`: x * multiplier + amount. An infinite
/// Interrupt Armor maximum (below 0) keeps its value unless the multiplier is 0, which sets
/// the maximum anew. That it does is a guess, listed in `gaps`.
fn changed_value(
  property property: UnitProperty2Id,
  from x: Float,
  multiplier multiplier: Float,
  amount amount: Float,
) -> Float {
  case property == interrupt_armor_threshold && x <. 0.0 && multiplier != 0.0 {
    True -> x
    False -> x *. multiplier +. amount
  }
}

/// The properties with `live` as the modifiers held and every value worked out again
/// from the bases in two passes, with the entries whose value changed, in property
/// order: first each Change in start order, then each Conversion in start order,
/// which adds its share of the source's value as the values stand at that point. Only
/// the properties a modifier held before or holds now, and those of `rebased`, which
/// are the bases set in place of the held ones, are worked out; any other keeps its
/// value. A property of `rebased` whose base moved is reported though its value did not.
fn recomputed(
  properties properties: Properties,
  live live: List(Live),
  rebased rebased: Dict(Int, Float),
) -> #(Properties, List(Changed)) {
  let touched =
    list.append(properties.live, live)
    |> list.map(fn(held) { changed_property(modifier: held.modifier).value })
    |> list.append(dict.keys(rebased))
    |> list.unique
    |> list.sort(int.compare)
  let base_of = fn(id) {
    case dict.get(rebased, id) {
      Ok(set) -> set
      Error(Nil) -> base(properties:, property: UnitProperty2Id(id))
    }
  }
  let level = int.to_float(properties.level)
  let changed =
    list.map(touched, fn(id) {
      let property = UnitProperty2Id(id)
      let after =
        list.fold(live, base_of(id), fn(x, held) {
          case held.modifier {
            Change(property: on, multiplier:, flat:, per_level:, ..)
              if on == property
            ->
              changed_value(
                property:,
                from: x,
                multiplier:,
                amount: flat +. per_level *. level,
              )
            Change(..) | Conversion(..) -> x
          }
        })
      #(id, after)
    })
    |> dict.from_list
  let converted =
    list.fold(live, changed, fn(values, held) {
      case held.modifier {
        Conversion(from:, to:, share:) -> {
          let source =
            dict.get(values, from.value)
            |> result.lazy_unwrap(fn() { value(properties:, property: from) })
          dict.upsert(values, to.value, fn(so_far) {
            let assert Some(target) = so_far
              as "a conversion's target is among the properties worked out"
            target +. share *. source
          })
        }
        Change(..) -> values
      }
    })
  let reported =
    list.filter_map(touched, fn(id) {
      let property = UnitProperty2Id(id)
      let assert Ok(after) = dict.get(converted, id)
        as "every touched property was worked out"
      case
        after == value(properties:, property:)
        && base_of(id) == base(properties:, property:)
      {
        True -> Error(Nil)
        False -> Ok(Changed(property:, base: base_of(id), value: after))
      }
    })
  #(
    Properties(
      ..properties,
      base: dict.merge(properties.base, rebased),
      value: dict.merge(properties.value, converted),
      live:,
    ),
    reported,
  )
}

/// The 0x93a entries for the changed properties, base and value as the client holds
/// them (32-bit floats), in the order given.
pub fn entries(changed changed: List(Changed)) -> List(UnitProperty) {
  list.map(changed, fn(entry) {
    UnitProperty(
      property_id: { entry.property }.value,
      base: float32.to_bits(entry.base),
      value: float32.to_bits(entry.value),
    )
  })
}

/// The properties a player's 0x262 lists, with the current base and value of each
/// property a live modifier changes put in place of the listed one (added when the
/// 0x262 does not list it), in id order: the 0x262 a viewer that arrives while a
/// modifier lasts is created with (`UnitProperty2.client_value`).
pub fn overlay(
  listed listed: List(UnitProperty),
  properties properties: Properties,
) -> List(UnitProperty) {
  let held =
    list.map(properties.live, fn(live) {
      changed_property(modifier: live.modifier)
    })
    |> list.unique
  let current =
    entries(
      changed: list.map(held, fn(property) {
        Changed(
          property:,
          base: base(properties:, property:),
          value: value(properties:, property:),
        )
      }),
    )
  list.append(
    list.filter(listed, fn(entry) {
      !list.contains(held, UnitProperty2Id(entry.property_id))
    }),
    current,
  )
  |> list.sort(fn(first, second) {
    int.compare(first.property_id, second.property_id)
  })
}

/// The CreatureLevel row that properties 100 and above read, one for every level
/// (`CreatureLevel.101`).
pub const high_property_creature_level = 101

/// What a property modifier or conversion does not do that the client's rows ask for.
pub fn gaps() -> List(gap.Entry) {
  [
    gap.Entry(
      area: "Property modifiers",
      missing: "the stacking of modifiers across casters: Spell4StackGroup has a slot for each unit shared by casters and one for each caster, and the server builds only the rule of one slot for each source, so two casters' modifiers on one property both count",
    ),
    gap.Entry(
      area: "Property modifiers",
      missing: "a conversion into the source of a conversion that started earlier: the earlier one does not see the change, so a chain of conversions does not settle",
    ),
    gap.Entry(
      area: "Property modifiers",
      missing: "whether a conversion's source is the property's base or its value, when its share is worked out again and how the rows' orderIndex orders conversions, none of which the client's code shows",
    ),
    gap.Entry(
      area: "Property modifiers",
      missing: "question: whether an Interrupt Armor maximum of -1 (infinite) stays infinite when a later modifier adds points; the server keeps it infinite, which no client rule or retail record settles",
    ),
  ]
}
