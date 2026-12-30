//// What the client's tables say a spell strikes, for each spell of each class's level-1
//// ability trees and their tiers (`spell_plan.tier_plans`): the area row, the hit shapes of
//// its telegraphs and the damage effects of each phase with who each aims at. Built once when
//// the tables load, beside the ability trees (genesis_prime/shared/spell/spell_plan); the strike rule
//// (genesis_prime/unit/spell/strike) reads it and decides nothing from the tables itself.
////
//// ```
//// plans (genesis_prime/shared/spell/spell_plan) and the item spells that are played
////   (genesis_prime/unit/spell/shortcut_spell) ─▶ every Spell4 of every tree
////   Spell4 ─▶ spell4AoeTargetConstraintsId ─▶ Spell4AoeTargetConstraints (the area row)
////        Spell4Base ─▶ spell4ValidTargetsId ─▶ Spell4ValidTargets
////   Spell4Telegraph rows of the spell ─▶ TelegraphDamage ─▶ the hit shapes
////   Spell4Effects of type Damage ─▶ each effect's formula and who it aims at (targetFlags)
//// all of them, once, when the tables load ─▶ Areas ─▶ of_spell(spell4 id)
//// ```
////
//// - Aim is targetFlags: 1 caster, 2 target, 4 area, 6 both (Spell4Effects.targetFlags).
//// - Who is inside is the hit shapes capped by the area row: never-drawn twins (flag 0x40),
////   else drawn rows less bit 0x20 (TelegraphDamage.telegraphDamageFlags.0x20.rows).
//// - A phase keeps only the effects whose spend tag holds (genesis_prime/shared/spell/spend `applies`).
//// - A heal with no tickTime, delayed or not, is in `PhaseStrike.heals`: aimed at the target,
////   or, in an area that finds the caster's allies (`SpellArea.finds_allies`), at the area. A
////   periodic heal at such an area has the go select the allies it ticks on.
//// - A periodic damage row strikes once per tick (genesis_prime/shared/spell/ticking); one lasting
////   until removed (flags bit 2) ticks until the end of its spell when that is an aura that ends
////   (`schedule_of_damage_row`); any other is left out and `checker` refuses it
////   (`TickingUntilRemoved`).
//// - A Transference row whose aim or formula is not read is left out on its own, so the rest of
////   its spell is planned (`damage_rows_of`).
//// - A periodic Proxy aimed at the area (`Spell4Effects.effectType.26.periodic`, texts 574032
////   and 306769) ticks on the units inside at each tick (`PhaseStrike.ticks_on_area`).
//// - An area row's targetSelection (Spell4AoeTargetConstraints): 1 Closest, 2 Furthest,
////   3 Random (`area.select_ordered`); 4 (lowest absolute health) and 5 (most health missing)
////   order by a unit's health and are built only for an ally-finding area whose phases select
////   by its heals or by a Proxy with no tickTime, else refused (`SelectionNeedsHealth`).
//// - Valid-target bits 8, 32 and 64 are refused (`ValidTargetsNotBuilt`)
////   (Spell4ValidTargets.targetBitmask, `FillSpellAoeConstraints` 0x1405698c0).
//// - One anchor for the spell (`anchor_of`): the caster (`targetTypeFlags` 1), the cast's
////   target (0 or 2, `0x140546e60.placement_branches`) or the held position (8,
////   `0x14053a210.held_position`); rows placed apart are refused (`PlacedApart`). A row on the
////   caster beside one on the cast's target, placed alike, is one centre only when the caster is
////   the cast's primary target (`caster_and_target_started`); started on another unit, it is
////   refused (`PlacedApart`).
//// - The primary target follows from how the spell is started (`spell_plan.Start`).
//// - A creature's go strikes with the hit rows the client is drawing at the go's time
////   (`hit_shapes_by_go`, genesis_prime/shared/spell/telegraph_window).
//// - A player's go strikes with hit rows of its phase (`spell_plan.compares_telegraph_phase`),
////   else every hit row (`SpellArea.inside_by_go`), a server guess (`opcode.0x7f4.phase`).

import genesis_prime/data/gap
import genesis_prime/data/table/id.{
  type Spell4EffectsId, type Spell4Id, Spell4AoeTargetConstraintsId,
  Spell4EffectsId, Spell4Id, TelegraphDamageId,
}
import genesis_prime/data/table/loader/store as table_store
import genesis_prime/data/table/spell4
import genesis_prime/data/table/spell4_aoe_target_constraints
import genesis_prime/data/table/spell4_base
import genesis_prime/data/table/spell4_effects
import genesis_prime/data/table/spell4_telegraph
import genesis_prime/data/table/telegraph_damage
import genesis_prime/shared/combat/area.{
  type Anchor, type Inside, type Placement, type Row, Box, Circle, Cone,
  FixedAtCaster, FixedAtTarget, FollowsCaster, FollowsTarget, Furthest,
  InsideRow, InsideShapes, LowestHealth, MissingMostHealth, Nearest, Placement,
  Random, Rectangle,
}
import genesis_prime/shared/combat/damage.{type Formula}
import genesis_prime/shared/spell/effect_kind
import genesis_prime/shared/spell/lasting
import genesis_prime/shared/spell/spell_effect
import genesis_prime/shared/spell/spell_plan.{type Aim, type Spell, type Start}
import genesis_prime/shared/spell/spend
import genesis_prime/shared/spell/target_mechanic
import genesis_prime/shared/spell/telegraph_entries
import genesis_prime/shared/spell/telegraph_window
import genesis_prime/shared/spell/ticking
import gleam/bool
import gleam/dict.{type Dict}
import gleam/float
import gleam/int
import gleam/list
import gleam/option.{type Option, None, Some}
import gleam/result

/// Whose area a spell's rows are read for: the shapes each can take differ, since a player's
/// abilities (the level-1 trees) hold only the shapes `PlayerReading` builds.
pub type Reading {
  /// A player's ability: the circle, ring, box, cone and rectangle shapes, and a long cone
  /// with no box.
  PlayerReading
  /// A creature's special: also the cross, pie and unhalved-box shapes
  /// (`0x14054d170.shapes_1_3_5_6`).
  CreatureReading
}

/// A damage effect of a spell: its row, damage type and delay, the phases it fires
/// in, who it aims at, the formula its value is worked out by and the tag that
/// chooses it by the points the cast spent (genesis_prime/shared/spell/spend).
pub type DamageEffect {
  DamageEffect(
    effect_id: Spell4EffectsId,
    damage_type: Int,
    delay_ms: Int,
    phase_flags: Int,
    aim: Aim,
    formula: Formula,
    threat_multiplier: Float,
    condition: spell_plan.Condition,
    tag: spend.Tag,
  )
}

/// A periodic damage row (a tickTime): the damage of each tick and when the ticks land.
pub type TickingDamage {
  TickingDamage(damage: DamageEffect, schedule: ticking.Schedule)
}

/// A heal row of a phase that a go tells, instant or with a delay, aimed at the cast's
/// primary target or, in an area that finds the caster's allies, at the area: the row a go
/// tells the player that is its primary target or each ally the area selected, who heals
/// itself by its own rule (genesis_prime/unit/spell/strike `player_answered`), `delay_ms`
/// after it is told. A periodic row is not one.
pub type GoHeal {
  GoHeal(
    effect_id: Spell4EffectsId,
    vital: effect_kind.Vital,
    aim: Aim,
    condition: spell_plan.Condition,
    formula: Formula,
    delay_ms: Int,
  )
}

/// A damage row as the area reads it: one that strikes once at its go, or one that
/// strikes once for each tick.
pub type RowDamage {
  Once(effect: DamageEffect)
  Periodic(effect: TickingDamage)
}

/// What one phase of a spell strikes, for a cast that spent a given number of
/// points (`phase`).
pub type PhaseStrike {
  PhaseStrike(
    /// The damage effects that fire once in the phase and aim at the area or the
    /// cast's target.
    damage: List(DamageEffect),
    /// The periodic damage effects that fire in the phase and aim at the area or the
    /// cast's target: each strikes the units of the go at each of its ticks.
    ticking: List(TickingDamage),
    /// The crowd-control states that fire in the phase, which aim at the area, the
    /// cast's target or both.
    controls: List(spell_plan.CrowdControl),
    /// The target apply prerequisites of the rows of the phase aimed past the caster that
    /// the struck creature checks (`spell_plan.StruckGate`), whatever the row does: the
    /// strike tells each unit a gate's aim names the gate, so a phase with a gated go row
    /// and nothing else still strikes.
    gates: List(spell_plan.StruckGate),
    /// Whether the phase selects units from the area: a damage effect (periodic or
    /// not), a crowd-control state or a property change of struck units aimed at the area, a
    /// Proxy that starts its spell on each struck unit (genesis_prime/shared/spell/spell_plan
    /// `OnEachStruck`), or, in an area that finds the caster's allies, a heal aimed at the area,
    /// told at the go (`heals`) or ticking.
    selects_area: Bool,
    /// Whether a damage effect, a crowd-control state or a property change of struck units
    /// aims at the area, and the area does not find the caster's allies: what strikes the units
    /// it selects, which an area ordered by health cannot serve. A property change of the
    /// allies an area finds is no strike, so it is not counted, and a node row of an area that
    /// finds them is not either.
    strikes_area: Bool,
    /// Whether the phase acts on each unit the area selects though no row names a foe: a Proxy
    /// with no tickTime aimed at the area starts a child on each (`OnEachStruck`, `OnEachAlly`,
    /// `OnEachAllyAndPrimaryTarget`),
    /// or, where the area finds the caster's allies, a property change or a Proc aimed at the
    /// area changes or is held by each ally, or a periodic heal aimed at it ticks on each.
    /// Where the area finds the caster's allies the units are players and each is a hit of the
    /// go that no row need reach.
    acts_on_each_unit: Bool,
    /// The heal rows of the phase that a go tells: those aimed at the cast's primary target,
    /// told to the player that is its primary target, and, in an area that finds the caster's
    /// allies, those aimed at the area, told to each ally the area selected.
    heals: List(GoHeal),
    /// Whether the phase strikes the cast's own target: a damage effect (periodic or
    /// not), a crowd-control state or a property change of struck units aimed at it. A heal
    /// is not counted: a go tells a player its heals through `heals`, and a creature is
    /// not the target of a heal.
    strikes_primary_target: Bool,
    /// Whether the phase arms a periodic Proxy aimed at the area, which finds the units
    /// inside the area at each of its ticks and strikes nobody at the go.
    ticks_on_area: Bool,
    /// Whether the area search leaves the cast's primary target out: the phase holds a
    /// Proxy of a pair that bounces between two spells (`spell_plan.OnEachOtherStruck`),
    /// so the area picks the next foe.
    leaves_out_primary: Bool,
    /// The rows of the phase that give a unit past the caster a node, for a spell in a stack
    /// group: a lasting row or a crowd-control state with a life. A phase with one selects
    /// the units its aim names, whatever else it strikes, so a buff with no blow still
    /// reaches the creature's ledger.
    nodes: List(StackNode),
  )
}

/// A row (a lasting effect, a change of the struck units or a crowd-control state) that gives the units
/// it reaches a node, which a stack group counts: its Spell4Effects id, its aim and the columns
/// that give it a life.
pub type StackNode {
  StackNode(effect_id: Int, aim: Aim, row: lasting.LastingRow)
}

/// A spell's area: its row, the hit shapes of its telegraphs and the effects its
/// phases strike with, which `phase` chooses from by the points a cast spent.
pub type SpellArea {
  SpellArea(
    spell4_id: Spell4Id,
    /// The area row, `None` for a spell with no `Spell4AoeTargetConstraints` row and for a row
    /// ordered by health that no go of the spell selects units from.
    row: Option(Row),
    /// How a unit counts as inside the area at each go, in go order (`inside`): the hit
    /// rows placed on the caster that the go's phase names, from the never-drawn twins, else
    /// the drawn rows without bit 0x20 (all of them when each has it). `Some(InsideRow)` at
    /// every go for a spell with no hit row, and `None` at a go of a spell with hit rows that
    /// none names, which strikes nobody from the area.
    inside_by_go: List(Option(Inside)),
    /// Where the hit is centred, one for the spell, from its hit rows (`anchor_of`):
    /// `FollowsTarget` for a spell with none, which strikes around its primary target.
    anchor: Anchor,
    /// Every damage effect of the spell that strikes once, each with its tag.
    damage: List(DamageEffect),
    /// Every periodic damage effect of the spell, each with its schedule; a row that
    /// lasts until removed and whose spell is no aura that ends (`TickingUntilRemoved`) is
    /// not among them.
    ticking: List(TickingDamage),
    /// The spell as the plan holds it, whose Proxies aimed at each struck unit
    /// make a phase select the area.
    spell: Spell,
    /// Whether the area finds the caster's allies rather than foes
    /// (`spell_plan.spell_finds_allies`).
    finds_allies: Bool,
    /// The TargetGroup the area keeps its units in: the spell's Spell4Base
    /// `targetGroupIdAoeGroup` when it is not 0. The client copies the column into the area
    /// record (`0x1405698c0`) and shows it to its scripts as `idTarget` (`0x1405ecf20`); no
    /// client code that applies it to the units found was read, so keeping only the group's
    /// units is the column's name read at its word: a guess. The Return of False Retreat
    /// (Spell4 39252) names TargetGroup 4324, which holds only Creature2 35444, the marker
    /// that 39246's SummonPet makes; a player's area does not look among summons, so that area
    /// finds nobody. A creature's spell (`area_of_spell`) does not read the column.
    aoe_group: Option(Int),
  )
}

/// Why the areas cannot be built from the tables. Every error but `TickingUntilRemoved`
/// fails the area load, save those a Transference row is left out for (`damage_rows_of`);
/// a periodic row that lasts until removed is left out of its spell's area, and `checker`
/// refuses the spell.
pub type AreaError {
  /// A table row the tree names is missing: the table, and the id.
  NoRow(table: String, id: Int)
  /// A spell strikes an area in one of its phases but names no area row.
  NoAreaRow(spell4_id: Int)
  /// An area row selects in no order the client names (`targetSelection` 0, None, or above 5).
  SelectionNotBuilt(spell4_id: Int, target_selection: Int)
  /// An area row selects units by a unit's health (`targetSelection` 4, LowestAbsoluteHealth,
  /// or 5, MissingMostHealth) in a case the server does not build: a creature's row, and a
  /// player's row whose phase selects units from the area other than by a heal or a
  /// Proxy with no tickTime that reaches the caster's allies (`SpellArea.finds_allies`).
  SelectionNeedsHealth(spell4_id: Int, target_selection: Int)
  /// A spell's valid targets hold a bit of the area record the strike does not read: the area
  /// may strike the dead (8), picks a creature cluster only (32) or units in combat only (64).
  ValidTargetsNotBuilt(spell4_id: Int, target_bitmask: Int)
  /// A hit row is placed on what the reading does not build: for a player's ability anything
  /// but the caster, the cast's target and the position the cast holds (`targetTypeFlags` other
  /// than 0, 1, 2 and 8); for a creature's special the ground (bit 8) or two units at once (3, 9).
  TelegraphNotOnCaster(
    spell4_id: Int,
    telegraph_id: Int,
    target_type_flags: Int,
  )
  /// A creature special's hit row is placed on each unit the strike finds (`targetTypeFlags`
  /// bit 4): the client makes a circle for each unit of the go's list, which the cast cannot
  /// know when it starts.
  TelegraphOnStruckUnits(
    spell4_id: Int,
    telegraph_id: Int,
    target_type_flags: Int,
  )
  /// A pressed spell's hit row is placed on the cast's target (`targetTypeFlags` 0 or 2) but
  /// the spell's target mechanic is not one that names the caster (`kind` is `Targeted`,
  /// `Ground` or `Unread`): the area build does not know whom the press names, so where the hit
  /// is centred is not settled.
  TargetingNotBuilt(spell4_id: Int, kind: target_mechanic.Kind)
  /// A hit row placed on the cast's target is not centred on the unit the strike centres on:
  /// the spell is started on a unit that is not its caster (`start`), the strike knows that
  /// unit's place and no facing, and the row's shape is turned or moved by the unit's facing.
  HitRowOffTheStrikeCentre(spell4_id: Int, start: Start)
  /// A hit row's shape is not one the rule builds.
  ShapeNotBuilt(spell4_id: Int, telegraph_id: Int, shape: Int)
  /// A creature special's rows are placed apart, so no one centre is where the picture is:
  /// one on the caster and another on the target, one drawn where the cast started (flag
  /// 0x4000 or 0x1000) and another following its unit, or a hit twin (flag 0x40) placed
  /// otherwise than the drawn row. `telegraph_id` is the first hit row and `other_telegraph_id`
  /// the first row placed otherwise.
  PlacedApart(spell4_id: Int, telegraph_id: Int, other_telegraph_id: Int)
  /// A drawn hit row is timed from a phase's go instead of the cast's start (flag 0x2000), a
  /// window the creature reading does not build.
  TelegraphTimedFromAGo(spell4_id: Int, telegraph_id: Int)
  /// A damage effect is aimed by a flag value not read.
  AimNotRead(spell4_id: Int, effect_id: Int, target_flags: Int)
  /// A damage effect's formula reads a parameter a player's value does not.
  FormulaNotRead(spell4_id: Int, effect_id: Int, parameter_kind: Int)
  /// A periodic damage effect lasts until removed (flags bit 2) in a spell that is no aura
  /// that ends, so no schedule ends it: the load leaves the row out, `checker` refuses its spell and the coverage measure
  /// counts it as not read.
  TickingUntilRemoved(spell4_id: Int, effect_id: Int)
  /// A periodic damage effect lives shorter than one tick (genesis_prime/shared/spell/ticking
  /// `NoTick`).
  TickingNoTick(spell4_id: Int, effect_id: Int, tick_ms: Int, duration_ms: Int)
  /// A damage effect's multiplier, the column named (`dataBits00`, a Transference row's
  /// `dataBits02`), read as 32 bits, is an infinity or a number that is not one.
  MultiplierNotFinite(spell4_id: Int, effect_id: Int, column: String, bits: Int)
  /// A damage effect is behind an apply prerequisite the strike cannot check for the units
  /// it reaches (`spell_plan.row_condition_of`).
  ApplyGateNotRead(error: spell_plan.PlanError)
}

/// A sentence that says why the areas cannot be built, naming the table, the
/// spell and the row, for the message a failed area load stops the server with.
pub fn describe(error error: AreaError) -> String {
  case error {
    NoRow(table:, id:) ->
      "the table "
      <> table
      <> " has no row "
      <> int.to_string(id)
      <> ", which a spell's area names"
    NoAreaRow(spell4_id:) ->
      "the Spell4 row "
      <> int.to_string(spell4_id)
      <> " strikes an area in one of its phases and has no Spell4AoeTargetConstraints row"
    SelectionNotBuilt(spell4_id:, target_selection:) ->
      "the Spell4 row "
      <> int.to_string(spell4_id)
      <> " has an area row that selects in order "
      <> int.to_string(target_selection)
      <> ", which is no order the client names (0, None, is not one; 1 to 5 are)"
    SelectionNeedsHealth(spell4_id:, target_selection:) ->
      "the Spell4 row "
      <> int.to_string(spell4_id)
      <> " has an area row that selects in order "
      <> int.to_string(target_selection)
      <> ", by a unit's health, which the server builds only for the allies a heal of a friendly area reaches"
    ValidTargetsNotBuilt(spell4_id:, target_bitmask:) ->
      "the Spell4 row "
      <> int.to_string(spell4_id)
      <> " has valid targets of bitmask "
      <> int.to_string(target_bitmask)
      <> ", which holds a bit of 8 (the dead), 32 (a creature cluster only) or 64 (units in combat only) that the strike does not read"
    TelegraphNotOnCaster(spell4_id:, telegraph_id:, target_type_flags:) ->
      "the Spell4 row "
      <> int.to_string(spell4_id)
      <> " has a hit telegraph "
      <> int.to_string(telegraph_id)
      <> " placed by flags "
      <> int.to_string(target_type_flags)
      <> ", and only the caster (1), the cast's target (0 and 2) and the cast's start position (8) are built for a player, the caster and the cast's target (0 to 2) for a creature"
    TargetingNotBuilt(spell4_id:, kind:) ->
      "the Spell4 row "
      <> int.to_string(spell4_id)
      <> " has a hit telegraph placed on the cast's target and is cast at "
      <> case kind {
        target_mechanic.Caster -> "the caster"
        target_mechanic.Targeted -> "a unit the cast names"
        target_mechanic.Ground -> "a place on the ground"
        target_mechanic.Unread(target_type:) ->
          "a target of kind " <> int.to_string(target_type)
      }
      <> ", and the area build does not know whom the press names"
    HitRowOffTheStrikeCentre(spell4_id:, start:) ->
      "the Spell4 row "
      <> int.to_string(spell4_id)
      <> " has a hit telegraph placed on the cast's target and is started "
      <> case start {
        spell_plan.Pressed -> "by a press"
        spell_plan.Proxied(target: spell_plan.OnCaster) -> "on the caster"
        spell_plan.Proxied(target: spell_plan.OnPrimaryTarget) ->
          "on the player the press named"
        spell_plan.Proxied(target: spell_plan.OnEachStruck) ->
          "on each struck unit"
        spell_plan.Proxied(target: spell_plan.OnEachOtherStruck) ->
          "on each struck unit but the primary target"
        spell_plan.Proxied(target: spell_plan.OnEachAlly) ->
          "on each ally the area selects"
        spell_plan.Proxied(target: spell_plan.OnEachAllyAndPrimaryTarget) ->
          "on each ally the area selects and the primary target"
        spell_plan.FromProc(aim: spell_plan.AtHolder) ->
          "by a proc aimed at its holder"
        spell_plan.FromProc(aim: spell_plan.AtOtherUnit) ->
          "by a proc aimed at another unit"
      }
      <> ", on a unit whose facing the strike does not know, and the row's shape is not round at that unit's place"
    TelegraphOnStruckUnits(spell4_id:, telegraph_id:, target_type_flags:) ->
      "the Spell4 row "
      <> int.to_string(spell4_id)
      <> " has a hit telegraph "
      <> int.to_string(telegraph_id)
      <> " placed by flags "
      <> int.to_string(target_type_flags)
      <> ", on each unit the strike finds, which the cast cannot know when it starts"
    ShapeNotBuilt(spell4_id:, telegraph_id:, shape:) ->
      "the Spell4 row "
      <> int.to_string(spell4_id)
      <> " has a hit telegraph "
      <> int.to_string(telegraph_id)
      <> " of shape "
      <> int.to_string(shape)
      <> ", which is not built"
    PlacedApart(spell4_id:, telegraph_id:, other_telegraph_id:) ->
      "the Spell4 row "
      <> int.to_string(spell4_id)
      <> " has a telegraph "
      <> int.to_string(telegraph_id)
      <> " and another, "
      <> int.to_string(other_telegraph_id)
      <> ", placed on another unit or drawn another way (at the cast's start, or following its unit), which no one centre serves"
    TelegraphTimedFromAGo(spell4_id:, telegraph_id:) ->
      "the Spell4 row "
      <> int.to_string(spell4_id)
      <> " has a hit telegraph "
      <> int.to_string(telegraph_id)
      <> " timed from a go (flag 0x2000), a window the load does not read"
    AimNotRead(spell4_id:, effect_id:, target_flags:) ->
      "the Spell4 row "
      <> int.to_string(spell4_id)
      <> " has a damage effect "
      <> int.to_string(effect_id)
      <> " aimed by flags "
      <> int.to_string(target_flags)
      <> ", "
      <> spell_plan.aim_values_read_text(target_flags:)
    FormulaNotRead(spell4_id:, effect_id:, parameter_kind:) ->
      "the Spell4 row "
      <> int.to_string(spell4_id)
      <> " has a damage effect "
      <> int.to_string(effect_id)
      <> " whose formula reads parameter type "
      <> int.to_string(parameter_kind)
      <> ", which a player's value does not"
    TickingUntilRemoved(spell4_id:, effect_id:) ->
      "the Spell4 row "
      <> int.to_string(spell4_id)
      <> " has a periodic damage effect "
      <> int.to_string(effect_id)
      <> " that lasts until removed, which is not read"
    TickingNoTick(spell4_id:, effect_id:, tick_ms:, duration_ms:) ->
      "the Spell4 row "
      <> int.to_string(spell4_id)
      <> " has a periodic damage effect "
      <> int.to_string(effect_id)
      <> " with a tickTime of "
      <> int.to_string(tick_ms)
      <> " and a durationTime of "
      <> int.to_string(duration_ms)
      <> ", shorter than one tick"
    ApplyGateNotRead(error:) -> spell_plan.describe(error:)
    MultiplierNotFinite(spell4_id:, effect_id:, column:, bits:) ->
      "the Spell4 row "
      <> int.to_string(spell4_id)
      <> " has a damage effect "
      <> int.to_string(effect_id)
      <> " whose multiplier, "
      <> column
      <> " "
      <> int.to_string(bits)
      <> ", is not a finite 32-bit float"
  }
}

/// Every spell of every ability tree the plans hold, by Spell4 id, as the load keeps them: the
/// level-1 abilities' and the later abilities' trees, the mounts', the equip spells', each tier's of
/// those (`spell_plan.tier_plans`), and the trees of the item spells the derivation is given.
pub type Areas =
  Dict(Int, SpellArea)

const areas_key: table_store.DerivedKey(Areas) =
  table_store.DerivedKey("SpellAreas")

/// The areas as a value the tables' load builds once, under the tables' key
/// (genesis_prime/data/table/loader/store `derived`), after the ability trees and whatever
/// `item_spells` reads: a missing row or an area the rule does not build fails the load, and
/// a periodic damage row is left out of its spell's area. `item_spells` gives the plans of
/// the item spells that are played (genesis_prime/unit/spell/shortcut_spell), which this
/// module does not know.
pub fn derivation(
  item_spells item_spells: fn(table_store.Tables) -> List(Spell),
) -> table_store.Derivation {
  table_store.derivation(key: areas_key, build: fn(tables) {
    build_with(tables:, spells: item_spells(tables))
    |> result.map_error(fn(error) { describe(error:) })
  })
}

/// Builds the area of every spell of the ability trees from the loaded tables, or why one
/// cannot be built: what the load builds less the item spells, and the function a test of a
/// refused row runs on planted tables. The ability trees, their tiers and the AMP spells
/// must already be derived (genesis_prime/shared/spell/spell_plan `plans`, `tier_plans` and
/// `amp_plans`).
pub fn build(tables tables: table_store.Tables) -> Result(Areas, AreaError) {
  build_with(tables:, spells: [])
}

/// `build` with the trees of `spells` too.
fn build_with(
  tables tables: table_store.Tables,
  spells spells: List(Spell),
) -> Result(Areas, AreaError) {
  let started =
    list.append(
      list.flatten([
        dict.values(spell_plan.pressable_plans(tables:)),
        dict.values(spell_plan.standing_plans(tables:)),
        spells,
      ])
        |> list.flat_map(spells_of_tree),
      list.append(
        // A tier's alternate is planned inside the tier, not among the plans of its own.
        dict.values(spell_plan.tier_plans(tables:))
          |> list.flat_map(spell_plan.tree_started_with_alternate),
        dict.values(spell_plan.amp_plans(tables:))
          |> list.flat_map(spells_of_tree),
      ),
    )
  let effects = spell_plan.effects_by_spell(tables:)
  let links = telegraph_links_by_spell(tables:)
  list.try_fold(started, dict.new(), fn(areas, started) {
    let #(spell, start) = started
    let id = spell.spell4_id.value
    use area <- result.try(case dict.get(areas, id) {
      Ok(area) -> Ok(area)
      Error(Nil) -> area_of(tables:, effects:, links:, spell:)
    })
    use Nil <- result.map(start_checked(tables:, links:, area:, start:))
    dict.insert(areas, id, area)
  })
}

/// What a later ability's spells must pass to be planned (genesis_prime/shared/spell/spell_plan
/// `Checker`): the area of each is built as `build` builds it and no damage row lasts until
/// removed, and an error of what the rule does not build leaves the ability out of the
/// plans, so no ability holds a spell the load of the areas would refuse.
pub fn checker(tables tables: table_store.Tables) -> spell_plan.Checker {
  let effects = spell_plan.effects_by_spell(tables:)
  let links = telegraph_links_by_spell(tables:)
  fn(spell: Spell, start: Start) {
    let id = spell.spell4_id.value
    area_of(tables:, effects:, links:, spell:)
    |> result.try(fn(area) {
      start_checked(tables:, links:, area:, start:) |> result.replace(area)
    })
    |> result.try(fn(_) {
      case until_removed_damage_row_of(tables:, effects:, id:) {
        Some(error) -> Error(error)
        None -> Ok(Nil)
      }
    })
    |> result.map_error(plan_error_of(error: _, spell4_id: id))
  }
}

/// An area error as the plan's: the one inside an apply gate as itself, a missing row or a
/// number that is no number as a fault of the data, and the rest, a spell that selects units
/// with no area row included (Stagger's tier 9 is one), as what the area rule does not build.
fn plan_error_of(
  error error: AreaError,
  spell4_id spell4_id: Int,
) -> spell_plan.PlanError {
  case error {
    ApplyGateNotRead(error: inner) -> inner
    NoRow(..) | MultiplierNotFinite(..) ->
      spell_plan.AreaDataFault(spell4_id:, reason: describe(error:))
    NoAreaRow(..)
    | SelectionNotBuilt(..)
    | SelectionNeedsHealth(..)
    | ValidTargetsNotBuilt(..)
    | TelegraphNotOnCaster(..)
    | TargetingNotBuilt(..)
    | HitRowOffTheStrikeCentre(..)
    | TelegraphOnStruckUnits(..)
    | ShapeNotBuilt(..)
    | PlacedApart(..)
    | TelegraphTimedFromAGo(..)
    | AimNotRead(..)
    | FormulaNotRead(..)
    | TickingUntilRemoved(..)
    | TickingNoTick(..) ->
      spell_plan.AreaNotBuilt(spell4_id:, reason: describe(error:))
  }
}

/// The spell, the stage spells a RapidTap or ChargeRelease ability casts and every
/// spell the Proxies of any of them start, below them, each with how it is started. A Proxy
/// behind a prerequisite may start its child, so the child is read: one behind a target
/// prerequisite starts it on a unit that passes (genesis_prime/shared/spell/spell_plan
/// `GatedOnCasterAndTarget`).
fn spells_of_tree(spell: Spell) -> List(#(Spell, Start)) {
  spell_plan.tree_started(spell:, started: fn(_) { True })
}

/// The first hit row on the caster and the first on the cast's target of a player's spell
/// that has both, `None` for any other.
fn caster_and_target_rows(
  tables tables: table_store.Tables,
  links links: Dict(Int, List(spell4_telegraph.Spell4Telegraph)),
  id id: Int,
) -> Option(#(Int, Int)) {
  let rows = hit_rows_of(tables:, links:, id:)
  let on = fn(wanted) {
    list.find(rows, fn(row) {
      role_of(target_type_flags: row.target_type_flags, reading: PlayerReading)
      == Ok(wanted)
    })
  }
  case on(OnTheCaster), on(OnTheTarget) {
    Ok(on_caster), Ok(on_target) -> Some(#(on_caster.id, on_target.id))
    _, _ -> None
  }
}

/// Whether a spell whose hit rows are on both the caster and the cast's target is started
/// with the caster as its primary target, where the two are one place: a press of a spell that
/// is cast at the caster (`target_mechanic.takes_caster`), a Proxy on the caster, or a proc
/// aimed at its holder. Started on another unit, the rows are placed apart and no one centre
/// serves them (`PlacedApart`); a press of a spell that can name another unit is not settled
/// (`TargetingNotBuilt`). A spell with rows on one of them only is not read here.
fn caster_and_target_started(
  tables tables: table_store.Tables,
  links links: Dict(Int, List(spell4_telegraph.Spell4Telegraph)),
  area area: SpellArea,
  start start: Start,
) -> Result(Nil, AreaError) {
  case caster_and_target_rows(tables:, links:, id: area.spell4_id.value) {
    None -> Ok(Nil)
    Some(#(on_caster, on_target)) ->
      case start {
        spell_plan.Pressed -> press_at_the_caster(area:)
        spell_plan.Proxied(target: spell_plan.OnCaster)
        | spell_plan.FromProc(aim: spell_plan.AtHolder) -> Ok(Nil)
        spell_plan.Proxied(..) | spell_plan.FromProc(..) ->
          Error(PlacedApart(
            spell4_id: area.spell4_id.value,
            telegraph_id: on_caster,
            other_telegraph_id: on_target,
          ))
      }
  }
}

/// Whether a spell with an area row, started as `start`, strikes where its hit is drawn
/// (`start_placed`) and, pressed, is cast at what its hit row is placed on (`targeting_given`).
fn start_checked(
  tables tables: table_store.Tables,
  links links: Dict(Int, List(spell4_telegraph.Spell4Telegraph)),
  area area: SpellArea,
  start start: Start,
) -> Result(Nil, AreaError) {
  use Nil <- result.try(caster_and_target_started(
    tables:,
    links:,
    area:,
    start:,
  ))
  case area.row {
    None -> Ok(Nil)
    Some(row) ->
      case
        start_placed(
          anchor: area.anchor,
          start:,
          shapes: shapes_of_any_go(area:),
          selected_by_row: case
            list.any(area.inside_by_go, fn(inside) { inside == Some(InsideRow) })
          {
            True -> Some(row)
            False -> None
          },
        )
      {
        False ->
          Error(HitRowOffTheStrikeCentre(
            spell4_id: area.spell4_id.value,
            start:,
          ))
        True -> targeting_given(area:, start:)
      }
  }
}

/// Whether the strike centres a spell started as `start` where its hit rows are drawn. A
/// press and a Proxy on the caster have the caster as their primary target, so every anchor is
/// the caster's place, and so does a proc aimed at its holder (`cast` `proc_started` casts it at
/// the holder). A Proxy aimed at the primary target is read as on the caster, whichever
/// player a bag press named, which holds only because the one child of such a Proxy that has
/// a hit row draws a circle with no offset (Spell4 54912), which the reading below builds
/// too. A spell started on a struck unit, on an ally or by a proc aimed at another unit has
/// another unit as its primary target, whose place the strike knows and whose yaw it does not
/// (`shown.strike_centre_of`: yaw 0.0): a row on the caster is centred on the caster, and a row
/// on the target only when every hit shape reads no facing (`area.reads_no_facing`: a circle
/// or a full ring, with no offset), and, for a go that draws no hit shape and so selects by the
/// area row alone (`selected_by_row`), only when the row is all round (`area.is_all_round`),
/// since a narrower row reads the facing. Any other shape of a row on the target is turned or
/// moved by the unit's facing on the client (`0x14054b1b0.follows_caster`).
pub fn start_placed(
  anchor anchor: Anchor,
  start start: Start,
  shapes shapes: List(Placement),
  selected_by_row selected_by_row: Option(area.Row),
) -> Bool {
  case start {
    spell_plan.Pressed
    | spell_plan.Proxied(target: spell_plan.OnCaster)
    | spell_plan.Proxied(target: spell_plan.OnPrimaryTarget)
    | spell_plan.FromProc(aim: spell_plan.AtHolder) -> True
    spell_plan.Proxied(target: spell_plan.OnEachStruck)
    | spell_plan.Proxied(target: spell_plan.OnEachOtherStruck)
    | spell_plan.Proxied(target: spell_plan.OnEachAlly)
    | spell_plan.Proxied(target: spell_plan.OnEachAllyAndPrimaryTarget)
    | spell_plan.FromProc(aim: spell_plan.AtOtherUnit) ->
      case anchor {
        FollowsCaster | FixedAtCaster -> True
        FollowsTarget | FixedAtTarget ->
          list.all(shapes, area.reads_no_facing)
          && case selected_by_row {
            Some(row) -> area.is_all_round(degrees: row.degrees)
            None -> True
          }
      }
  }
}

/// The refusal of a pressed spell whose hit row is placed on the cast's target but whose target
/// mechanic is not cast at the caster. The area build does not know whom a press names: a
/// press at a player or a creature names that unit as the primary target and a press on the
/// ground or at the caster names the caster (`cast` `press_of`), so a hit row placed on the
/// target of a Targeted spell is not settled; every such spell is refused. A spell with no hit
/// row and every other start are built.
fn targeting_given(
  area area: SpellArea,
  start start: Start,
) -> Result(Nil, AreaError) {
  case start, placed_on_the_target(area:) {
    spell_plan.Pressed, True -> press_at_the_caster(area:)
    spell_plan.Pressed, False
    | spell_plan.Proxied(..), _
    | spell_plan.FromProc(..), _
    -> Ok(Nil)
  }
}

/// Whether a press of the spell names the caster: only a spell cast at the caster does.
fn press_at_the_caster(area area: SpellArea) -> Result(Nil, AreaError) {
  let kind = area.spell.targeting.kind
  case target_mechanic.takes_caster(kind) {
    True -> Ok(Nil)
    False -> Error(TargetingNotBuilt(spell4_id: area.spell4_id.value, kind:))
  }
}

/// Whether the spell has a hit row and it is placed on the cast's target: a spell with no hit
/// row has no shapes and is centred on its primary target only by default.
fn placed_on_the_target(area area: SpellArea) -> Bool {
  case shapes_of_any_go(area:), area.anchor {
    [], _ -> False
    [_, ..], FollowsTarget | [_, ..], FixedAtTarget -> True
    [_, ..], FollowsCaster | [_, ..], FixedAtCaster -> False
  }
}

/// The hit shapes the spell holds at any of its gos, each go's in order: where the spell is
/// centred and started is one choice for all its gos, so it is checked against every shape.
fn shapes_of_any_go(area area: SpellArea) -> List(Placement) {
  list.flat_map(area.inside_by_go, fn(inside) {
    case inside {
      Some(InsideShapes(placements:)) -> placements
      Some(InsideRow) | None -> []
    }
  })
}

/// `telegraph_links_by_spell` for a reader of one spell, which keeps that spell's rows
/// rather than group every spell's.
fn telegraph_links_of(
  tables tables: table_store.Tables,
  spell4_id spell4_id: Int,
) -> Dict(Int, List(spell4_telegraph.Spell4Telegraph)) {
  let rows =
    list.filter(spell4_telegraph.all(tables), fn(link) {
      link.spell4_id == spell4_id
    })
  dict.from_list([#(spell4_id, rows)])
}

/// The Spell4Telegraph rows of each spell, in table order, grouped once.
pub fn telegraph_links_by_spell(
  tables tables: table_store.Tables,
) -> Dict(Int, List(spell4_telegraph.Spell4Telegraph)) {
  list.reverse(spell4_telegraph.all(tables))
  |> list.fold(dict.new(), fn(links, link) {
    dict.upsert(links, link.spell4_id, fn(found) {
      [link, ..option.unwrap(found, [])]
    })
  })
}

fn area_of(
  tables tables: table_store.Tables,
  effects effects: Dict(Int, List(spell4_effects.Spell4Effects)),
  links links: Dict(Int, List(spell4_telegraph.Spell4Telegraph)),
  spell spell: Spell,
) -> Result(SpellArea, AreaError) {
  let id = spell.spell4_id.value
  use row <- result.try(
    spell4.get(tables:, id: spell.spell4_id)
    |> result.replace_error(NoRow(table: "Spell4", id:)),
  )
  use base <- result.try(
    spell4_base.get(tables:, id: spell.spell4_base_id)
    |> result.replace_error(NoRow(
      table: "Spell4Base",
      id: spell.spell4_base_id.value,
    )),
  )
  use read <- result.try(area_row_of(tables:, id:, row:))
  use Nil <- result.try(case read {
    Some(..) -> valid_targets_checked(id:, targeting: spell.targeting)
    None -> Ok(Nil)
  })
  let area_row = case read {
    Some(Ordered(row:)) -> Some(row)
    _ -> None
  }
  use placed <- result.try(placed_rows(
    id:,
    rows: hit_rows_of(tables:, links:, id:),
    reading: PlayerReading,
  ))
  let phased = spell_plan.compares_telegraph_phase(row:, base:)
  let inside_by_go =
    spell_plan.go_numbers(go_count: phase_count_of(spell:))
    |> list.map(fn(go) {
      shapes_at_go(placed:, go:, phased:, drawn: fn(_) { True })
    })
  use anchor <- result.try(anchor_of(
    tables:,
    links:,
    id:,
    reading: PlayerReading,
  ))
  use #(damage, ticking) <- result.try(damage_effects_of(tables:, effects:, id:))
  let area =
    SpellArea(
      spell4_id: spell.spell4_id,
      row: area_row,
      inside_by_go:,
      anchor:,
      damage:,
      ticking:,
      spell:,
      finds_allies: spell_plan.spell_finds_allies(
        tables:,
        row:,
        effects: result.unwrap(dict.get(effects, id), []),
      ),
      aoe_group: case spell4_base.target_group_id_aoe_group(base).value {
        0 -> None
        group -> Some(group)
      },
    )
  // A phase that selects units at some n, every effect chosen being the widest, or ticks on
  // the units of the area, must have an area row, and one that selects units in an order the
  // server builds. An order by health is built only for a friendly area whose phases select
  // units by nothing but its heals and the Proxies that start a child on each ally.
  let selects = phases_select(area:)
  case read, selects {
    None, True -> Error(NoAreaRow(spell4_id: id))
    Some(ByHealth(row:, target_selection:)), True ->
      case phases_select_beyond_allies(area:) {
        True -> Error(SelectionNeedsHealth(spell4_id: id, target_selection:))
        False -> Ok(SpellArea(..area, row: Some(row)))
      }
    None, False | Some(Ordered(..)), _ | Some(ByHealth(..)), False -> Ok(area)
  }
}

/// Whether some phase of the area selects units from it or ticks on the units it holds.
fn phases_select(area area: SpellArea) -> Bool {
  any_phase(area:, holds: fn(chosen) {
    chosen.selects_area || chosen.ticks_on_area
  })
}

/// Whether some phase selects units from the area by anything the caster's picture cannot
/// order by health: a row that strikes the area, a periodic Proxy that ticks on the
/// units in it, or, where the area finds no allies, a Proxy that starts a child on each unit.
/// A heal aimed at the area, and a Proxy that starts a child on each ally, select the allies
/// the picture holds a health for.
fn phases_select_beyond_allies(area area: SpellArea) -> Bool {
  any_phase(area:, holds: fn(chosen) {
    chosen.strikes_area
    || chosen.ticks_on_area
    || chosen.acts_on_each_unit
    && !area.finds_allies
  })
}

/// Whether some go of the area's spell has a phase for which `holds` is true.
fn any_phase(
  area area: SpellArea,
  holds holds: fn(PhaseStrike) -> Bool,
) -> Bool {
  spell_plan.go_numbers(go_count: phase_count_of(spell: area.spell))
  |> list.any(fn(phase) { holds(phase_of(spell: area, phase:, spent: None)) })
}

/// Valid-target bits the area record holds and the strike does not read: the area may strike
/// the dead, picks a creature cluster only, or strikes units in combat only
/// (`FillSpellAoeConstraints` 0x1405698c0, record words 6 to 8).
const unbuilt_valid_target_bits = [
  target_mechanic.valid_may_be_dead,
  target_mechanic.valid_creature_cluster,
  target_mechanic.valid_in_combat_only,
]

/// Whether the valid-target bits hold any of `bits`.
fn holds_any(valid_targets valid_targets: Int, bits bits: List(Int)) -> Bool {
  list.any(bits, fn(bit) { spell_effect.has_flag(flags: valid_targets, bit:) })
}

/// A spell with an area row whose base names valid targets is built when the mask holds none
/// of bits 8, 32 and 64. Bits 1, 2, 4, 16 and 256 act where a press is checked
/// (`press_target`) or on which units an area can select (`strikes_creatures`). Bit 128 is
/// copied to the area record's word 9 and read by no client code (0x1405ecf20 names words 6
/// to 8 only); the server reads it as clear, a guess. A spell with no area selects nobody,
/// so its valid targets are not read.
fn valid_targets_checked(
  id id: Int,
  targeting targeting: target_mechanic.Targeting,
) -> Result(Nil, AreaError) {
  let bitmask = targeting.valid_targets
  case holds_any(valid_targets: bitmask, bits: unbuilt_valid_target_bits) {
    False -> Ok(Nil)
    True -> Error(ValidTargetsNotBuilt(spell4_id: id, target_bitmask: bitmask))
  }
}

/// Whether an area whose spell has these valid targets can select another player: not when
/// the mask refuses a player target (bit 1: the client answers 102, `0x1403b2240`). A mask
/// that takes only the caster's group (bit 16) selects the players who share it
/// (`player_state.allows_group`).
pub fn finds_players(valid_targets valid_targets: Int) -> Bool {
  !spell_effect.has_flag(
    flags: valid_targets,
    bit: target_mechanic.valid_refuses_player,
  )
}

/// Whether an area whose spell has these valid targets can select a creature: not when the
/// mask names only players (bit 4) or only the caster's party members (bit 16), since the
/// server stands no creature as either.
pub fn strikes_creatures(valid_targets valid_targets: Int) -> Bool {
  !holds_any(valid_targets:, bits: [
    target_mechanic.valid_players_only,
    target_mechanic.valid_same_group_only,
  ])
}

/// What an area row's `targetSelection` reads as.
type OrderRead {
  /// An order `area.select_ordered` takes of every area: Closest, Furthest or Random.
  Ordered(row: Row)
  /// LowestHealth (4) or MissingMostHealth (5), which `area.select_ordered` takes only of the
  /// allies a friendly area finds, the units that hold a health: the row and its selection
  /// number.
  ByHealth(row: Row, target_selection: Int)
}

/// The spell's area row as its order reads: `None` for a spell with no area row, or the refusal
/// of an order the client does not name.
fn area_row_of(
  tables tables: table_store.Tables,
  id id: Int,
  row row: spell4.Spell4,
) -> Result(Option(OrderRead), AreaError) {
  case row.spell4_aoe_target_constraints_id {
    0 -> Ok(None)
    constraints_id -> {
      use constraints <- result.try(
        spell4_aoe_target_constraints.get(
          tables:,
          id: Spell4AoeTargetConstraintsId(constraints_id),
        )
        |> result.replace_error(NoRow(
          table: "Spell4AoeTargetConstraints",
          id: constraints_id,
        )),
      )
      use area_row <- result.map(
        spell_plan.constraint_row_of(constraints:)
        |> result.replace_error(SelectionNotBuilt(
          spell4_id: id,
          target_selection: constraints.target_selection,
        )),
      )
      Some(case area_row.order {
        Nearest | Furthest | Random -> Ordered(row: area_row)
        LowestHealth | MissingMostHealth ->
          ByHealth(
            row: area_row,
            target_selection: constraints.target_selection,
          )
      })
    }
  }
}

/// The telegraph rows of the spell that say who is hit: the never-drawn twins (flag
/// 0x40), or the rows drawn when it has none, less the drawn rows with bit 0x20, which
/// are pictures of another spell's hit shape (a spell's own copy of its child's beam),
/// unless every drawn row has it: then they are all kept
/// (`TelegraphDamage.telegraphDamageFlags.0x20.rows`). The phases a row fires in are
/// not read here: `SpellArea.inside_by_go` and `hit_shapes_by_go` choose them go by go. A
/// Spell4Telegraph row whose TelegraphDamage row the table lacks gives no shape, as the
/// client leaves it out of its
/// spell's telegraphs (`Spell4Telegraph.telegraphDamageId.no_row`). The shapes of the
/// spell `id` that its Spell4Telegraph rows in `links` choose, or the refusal of one; a row
/// of a shape that is two boxes gives two.
pub fn hit_shapes_of(
  tables tables: table_store.Tables,
  links links: Dict(Int, List(spell4_telegraph.Spell4Telegraph)),
  id id: Int,
  reading reading: Reading,
) -> Result(List(Placement), AreaError) {
  placed_rows(id:, rows: hit_rows_of(tables:, links:, id:), reading:)
  |> result.map(list.flat_map(_, fn(found) { found.1 }))
}

/// Each of the spell `id`'s hit rows with the placements the reading builds from it, or the
/// refusal of the first row it does not build.
fn placed_rows(
  id id: Int,
  rows rows: List(telegraph_damage.TelegraphDamage),
  reading reading: Reading,
) -> Result(
  List(#(telegraph_damage.TelegraphDamage, List(Placement))),
  AreaError,
) {
  list.try_map(rows, fn(row) {
    use placements <- result.map(placements_of(id:, row:, reading:))
    #(row, placements)
  })
}

/// The TelegraphDamage rows the spell `id`'s Spell4Telegraph rows name, in the table's order;
/// a link to a row the table lacks gives none.
fn linked_rows_of(
  tables tables: table_store.Tables,
  links links: Dict(Int, List(spell4_telegraph.Spell4Telegraph)),
  id id: Int,
) -> List(telegraph_damage.TelegraphDamage) {
  dict.get(links, id)
  |> result.unwrap([])
  |> list.filter_map(fn(link) {
    telegraph_damage.get(
      tables:,
      id: TelegraphDamageId(link.telegraph_damage_id),
    )
  })
}

/// The TelegraphDamage rows of the spell `id` that say who is hit, as `hit_shapes_of`
/// chooses them.
pub fn hit_rows_of(
  tables tables: table_store.Tables,
  links links: Dict(Int, List(spell4_telegraph.Spell4Telegraph)),
  id id: Int,
) -> List(telegraph_damage.TelegraphDamage) {
  hit_rows_among(rows: linked_rows_of(tables:, links:, id:))
}

/// Whether the row is a never-drawn twin (flag 0x40) that says who is hit in place of a
/// drawn row.
pub fn is_twin(row row: telegraph_damage.TelegraphDamage) -> Bool {
  spell_effect.has_flag(flags: row.telegraph_damage_flags, bit: 0x40)
}

/// The rows among a spell's linked rows that say who is hit: its twins, else its drawn rows
/// (`telegraph_entries.drawn_rows`) less those with bit 0x20 unless all have it.
fn hit_rows_among(
  rows rows: List(telegraph_damage.TelegraphDamage),
) -> List(telegraph_damage.TelegraphDamage) {
  case list.filter(rows, is_twin) {
    [] -> {
      let drawn = telegraph_entries.drawn_rows(rows:)
      case
        list.filter(drawn, fn(row) {
          !spell_effect.has_flag(flags: row.telegraph_damage_flags, bit: 0x20)
        })
      {
        [] -> drawn
        own -> own
      }
    }
    twins -> twins
  }
}

/// What a row the reading builds is placed on: the caster, the cast's target or, for a
/// player, the position and facing the cast holds from its start.
type Role {
  OnTheCaster
  OnTheTarget
  OnTheStart
}

/// What a row is placed on, or `Error(Nil)` for flags the reading builds no anchor for: the
/// caster for 1, the cast's target for 0 and 2, and the position the cast holds for 8 (a
/// player's only) (`0x140546e60.placement_branches`: the client-placed target is the cast's
/// unit when the flags are 0 or have bit 2).
fn role_of(
  target_type_flags target_type_flags: Int,
  reading reading: Reading,
) -> Result(Role, Nil) {
  case reading, target_type_flags {
    PlayerReading, 1 | CreatureReading, 1 -> Ok(OnTheCaster)
    PlayerReading, 8 -> Ok(OnTheStart)
    PlayerReading, 0
    | PlayerReading, 2
    | CreatureReading, 0
    | CreatureReading, 2
    -> Ok(OnTheTarget)
    PlayerReading, _ | CreatureReading, _ -> Error(Nil)
  }
}

/// What a hit row is placed on, or the refusal of a row the reading does not build: for a
/// creature a row on each struck unit (bit 4) is refused by name, since the cast cannot know
/// them when it starts, and the ground (bit 8) or two units at once (3, 9) as not on the
/// caster; for a player anything but the caster, the cast's target and the position the cast
/// holds (`0x140546e60.placement_branches`).
fn placed_on_a_unit_built(
  id id: Int,
  row row: telegraph_damage.TelegraphDamage,
  reading reading: Reading,
) -> Result(Role, AreaError) {
  let flags = row.target_type_flags
  case role_of(target_type_flags: flags, reading:) {
    Ok(role) -> Ok(role)
    Error(Nil) ->
      case reading, spell_effect.has_flag(flags:, bit: 4) {
        CreatureReading, True ->
          Error(TelegraphOnStruckUnits(
            spell4_id: id,
            telegraph_id: row.id,
            target_type_flags: flags,
          ))
        CreatureReading, False | PlayerReading, _ ->
          Error(TelegraphNotOnCaster(
            spell4_id: id,
            telegraph_id: row.id,
            target_type_flags: flags,
          ))
      }
  }
}

/// The anchor one row gives: its unit, and fixed where the 0x7ff puts it (flag 0x4000 or
/// 0x1000) or following the unit each frame (`0x14054b1b0.fixed_placement`,
/// `0x14054b1b0.follows_caster`); a row at the position the cast holds is fixed whatever its
/// placing flags (`0x14053a210.held_position`).
fn anchor_of_row(
  row row: telegraph_damage.TelegraphDamage,
  role role: Role,
) -> Anchor {
  case role, telegraph_entries.placing_of(flags: row.telegraph_damage_flags) {
    OnTheStart, _ -> FixedAtCaster
    OnTheCaster, telegraph_entries.OnTheUnit -> FollowsCaster
    OnTheCaster, telegraph_entries.AtInitialPosition
    | OnTheCaster, telegraph_entries.AtTelegraphPosition
    -> FixedAtCaster
    OnTheTarget, telegraph_entries.OnTheUnit -> FollowsTarget
    OnTheTarget, telegraph_entries.AtInitialPosition
    | OnTheTarget, telegraph_entries.AtTelegraphPosition
    -> FixedAtTarget
  }
}

/// The anchor a row gives, or the refusal of a row on units the reading does not build
/// (`placed_on_a_unit_built`).
fn anchored(
  id id: Int,
  row row: telegraph_damage.TelegraphDamage,
  reading reading: Reading,
) -> Result(Anchor, AreaError) {
  use role <- result.map(placed_on_a_unit_built(id:, row:, reading:))
  anchor_of_row(row:, role:)
}

/// Where the hit rows of the spell `id` are drawn, so where its hit is centred: the anchor its
/// rows give (`anchor_of_row`), for a spell with none `FollowsCaster` for a creature's and
/// `FollowsTarget` for a player's (the primary target, as a spell with no hit row strikes
/// around it). When the hit rows give different anchors, no one centre is where the picture is:
/// `PlacedApart` names the first hit row and the first row that differs from it. A creature's
/// hit twin (flag 0x40, never drawn) must also give the anchor of the rows the client draws
/// (`telegraph_entries.drawn_rows`), and a drawn row beside a twin is refused like a hit row
/// when it is on units the reading does not build; a player's drawn rows are not compared with
/// its hit rows (`gaps`).
fn anchor_of(
  tables tables: table_store.Tables,
  links links: Dict(Int, List(spell4_telegraph.Spell4Telegraph)),
  id id: Int,
  reading reading: Reading,
) -> Result(Anchor, AreaError) {
  let linked = linked_rows_of(tables:, links:, id:)
  let hit_rows = hit_rows_among(rows: linked)
  case hit_rows {
    [] ->
      Ok(case reading {
        PlayerReading -> FollowsTarget
        CreatureReading -> FollowsCaster
      })
    [first, ..] -> {
      use anchor <- result.try(anchored(id:, row: first, reading:))
      let drawn = case reading, list.any(hit_rows, is_twin) {
        CreatureReading, True -> telegraph_entries.drawn_rows(rows: linked)
        CreatureReading, False | PlayerReading, _ -> []
      }
      use others <- result.try(
        list.try_map(list.append(hit_rows, drawn), fn(row) {
          use found <- result.map(anchored(id:, row:, reading:))
          #(row, found)
        }),
      )
      case
        list.find(others, fn(other) {
          !same_centre(
            reading:,
            first:,
            anchor:,
            other: other.0,
            found: other.1,
          )
        })
      {
        Ok(#(other, _)) ->
          Error(PlacedApart(
            spell4_id: id,
            telegraph_id: first.id,
            other_telegraph_id: other.id,
          ))
        Error(Nil) -> Ok(anchor)
      }
    }
  }
}

/// Whether a row's anchor centres the hit where the spell's anchor does. A player's row on the
/// caster and one on the cast's target that are placed alike centre alike, since
/// `caster_and_target_started` demands the caster as the cast's primary target. That the other
/// bits of `telegraphDamageFlags` change no centre is a guess, so only two rows of equal flags
/// share a centre; rows with other flags are given none.
fn same_centre(
  reading reading: Reading,
  first first: telegraph_damage.TelegraphDamage,
  anchor anchor: Anchor,
  other other: telegraph_damage.TelegraphDamage,
  found found: Anchor,
) -> Bool {
  anchor == found
  || {
    reading == PlayerReading
    && first.telegraph_damage_flags == other.telegraph_damage_flags
    && on_the_caster_and_the_target(first:, other:)
  }
}

/// Whether one of two player hit rows is on the caster and the other on the cast's target.
fn on_the_caster_and_the_target(
  first first: telegraph_damage.TelegraphDamage,
  other other: telegraph_damage.TelegraphDamage,
) -> Bool {
  let role = fn(row: telegraph_damage.TelegraphDamage) {
    role_of(target_type_flags: row.target_type_flags, reading: PlayerReading)
  }
  case role(first), role(other) {
    Ok(OnTheCaster), Ok(OnTheTarget) | Ok(OnTheTarget), Ok(OnTheCaster) -> True
    _, _ -> False
  }
}

/// The placements of a hit row: its shape from the client's drawing (`0x14054d170`, case
/// by case), each on the row's offset and turn. A player's reading builds the circle (0), ring
/// (1), box (2), cone (4), rectangle (7) and a long cone (8) with no box; a creature's also the
/// cross (3, two boxes), the pie (5) and the unhalved box (6). A shape 8 with a box is refused
/// for both: its box's geometry is not read.
fn placements_of(
  id id: Int,
  row row: telegraph_damage.TelegraphDamage,
  reading reading: Reading,
) -> Result(List(Placement), AreaError) {
  use _role <- result.try(placed_on_a_unit_built(id:, row:, reading:))
  let not_built =
    Error(ShapeNotBuilt(
      spell4_id: id,
      telegraph_id: row.id,
      shape: row.damage_shape_enum,
    ))
  let placed = fn(shape, turn_degrees) {
    Placement(
      shape:,
      ahead: row.z_position_offset,
      aside: row.x_position_offset,
      turn_degrees:,
    )
  }
  let turn = row.rotation_degrees
  let cone = fn(degrees) {
    Cone(inner: row.param00, outer: row.param01, degrees:)
  }
  case row.damage_shape_enum, reading {
    0, PlayerReading | 0, CreatureReading ->
      Ok([placed(Circle(radius: row.param00), turn)])
    1, PlayerReading | 1, CreatureReading -> Ok([placed(cone(360.0), turn)])
    2, PlayerReading | 2, CreatureReading ->
      Ok([placed(Box(width: row.param00, length: row.param02), turn)])
    4, PlayerReading | 4, CreatureReading ->
      Ok([placed(cone(row.param02), turn)])
    7, PlayerReading | 7, CreatureReading ->
      Ok([placed(Rectangle(width: row.param00, length: row.param02), turn)])
    8, PlayerReading | 8, CreatureReading ->
      case row.param03 == 0.0 && row.param05 == 0.0 {
        True -> Ok([placed(cone(row.param02), turn)])
        False -> not_built
      }
    3, CreatureReading ->
      Ok([
        placed(Box(width: row.param00, length: row.param02), turn),
        placed(Box(width: row.param02, length: row.param00), turn),
      ])
    5, CreatureReading ->
      Ok([
        placed(
          cone(float.clamp(360.0 -. row.param02, min: 0.0, max: 360.0)),
          turn +. 180.0,
        ),
      ])
    6, CreatureReading ->
      Ok([
        placed(Box(width: 2.0 *. row.param00, length: 2.0 *. row.param02), turn),
      ])
    _, PlayerReading | _, CreatureReading -> not_built
  }
}

/// The damage rows of the spell, effect type 8 and the Transference rows (5) whose blows
/// pay the caster back, each read by `damage_row_of`. A Transference row whose aim or formula
/// is not read is not among them: the spell keeps its other rows.
fn damage_rows_of(
  tables tables: table_store.Tables,
  effects effects: Dict(Int, List(spell4_effects.Spell4Effects)),
  id id: Int,
) -> List(Result(RowDamage, AreaError)) {
  dict.get(effects, id)
  |> result.unwrap([])
  |> list.filter_map(fn(effect) {
    let kind = effect_kind.kind_of(effect.effect_type)
    use <- bool.guard(
      when: kind != effect_kind.Damage && kind != effect_kind.Transference,
      return: Error(Nil),
    )
    let drain = kind == effect_kind.Transference
    case damage_row_of(tables:, spell4_id: id, effect:) {
      Error(AimNotRead(..)) | Error(FormulaNotRead(..)) if drain -> Error(Nil)
      read -> Ok(read)
    }
  })
}

/// The first damage row of the spell that lasts until removed (`TickingUntilRemoved`), which
/// the area load leaves out and `checker` refuses.
fn until_removed_damage_row_of(
  tables tables: table_store.Tables,
  effects effects: Dict(Int, List(spell4_effects.Spell4Effects)),
  id id: Int,
) -> Option(AreaError) {
  damage_rows_of(tables:, effects:, id:)
  |> list.find_map(fn(row) {
    case row {
      Error(TickingUntilRemoved(..) as error) -> Ok(error)
      Ok(_) | Error(_) -> Error(Nil)
    }
  })
  |> option.from_result
}

/// The damage effects of the spell (`damage_rows_of`), each with the unit it aims at and
/// its formula: those that strike once, and the periodic ones with their schedules. A
/// periodic row that lasts until removed in a spell that is no aura that ends
/// (`TickingUntilRemoved`) is left out and the load goes on; any other refusal fails it.
fn damage_effects_of(
  tables tables: table_store.Tables,
  effects effects: Dict(Int, List(spell4_effects.Spell4Effects)),
  id id: Int,
) -> Result(#(List(DamageEffect), List(TickingDamage)), AreaError) {
  damage_rows_of(tables:, effects:, id:)
  |> list.try_map(fn(row) {
    case row {
      Ok(row) -> Ok(Some(row))
      Error(TickingUntilRemoved(..)) -> Ok(None)
      Error(error) -> Error(error)
    }
  })
  |> result.map(fn(rows) {
    let rows = option.values(rows)
    #(
      list.filter_map(rows, fn(row) {
        case row {
          Once(effect:) -> Ok(effect)
          Periodic(..) -> Error(Nil)
        }
      }),
      list.filter_map(rows, fn(row) {
        case row {
          Periodic(effect:) -> Ok(effect)
          Once(..) -> Error(Nil)
        }
      }),
    )
  })
}

/// The schedule of a damage row whose tickTime is `tick_ms`. A row that lasts until removed
/// (flags bit 2) has none of its own (`ticking.schedule_of`), but one in a spell that is an
/// aura with an end (`spell_plan.spell_ends_as_aura`: castMethod 10 and a spellDuration above
/// 0) ticks until the aura ends, as an open periodic Proxy does (`ticking.open_schedule_of`):
/// the client times that aura from the cast's start (`0x1407180c0`), and the cast cuts the
/// open schedule at the node's end. A spell that never runs out or has no duration keeps
/// `TickingUntilRemoved`.
fn schedule_of_damage_row(
  tables tables: table_store.Tables,
  spell4_id spell4_id: Int,
  effect effect: spell4_effects.Spell4Effects,
  tick_ms tick_ms: Int,
) -> Result(ticking.Schedule, AreaError) {
  let row = spell_plan.lasting_row_of(effect:)
  let no_tick = fn(error) {
    case error {
      ticking.NoTick(tick_ms:, duration_ms:) ->
        TickingNoTick(spell4_id:, effect_id: effect.id, tick_ms:, duration_ms:)
      ticking.UntilRemoved ->
        TickingUntilRemoved(spell4_id:, effect_id: effect.id)
    }
  }
  case ticking.schedule_of(row:, tick_ms:) {
    Error(ticking.UntilRemoved) ->
      case ends_as_aura(tables:, spell4_id:) {
        True ->
          ticking.open_schedule_of(row:, tick_ms:) |> result.map_error(no_tick)
        False -> Error(TickingUntilRemoved(spell4_id:, effect_id: effect.id))
      }
    schedule -> result.map_error(schedule, no_tick)
  }
}

/// Whether the spell's Spell4 row is an aura the client ends (`spell_plan.spell_ends_as_aura`);
/// a spell with no row is none.
fn ends_as_aura(
  tables tables: table_store.Tables,
  spell4_id spell4_id: Int,
) -> Bool {
  case spell4.get(tables:, id: Spell4Id(spell4_id)) {
    Ok(row) -> spell_plan.spell_ends_as_aura(tables:, row:)
    Error(Nil) -> False
  }
}

/// One damage row (effect type 8) or Transference row (5) of the spell `spell4_id` as a damage
/// effect, or the error that refuses it: its multiplier, dataBits00 or a Transference row's
/// dataBits02, must be a finite 32-bit float, its targetFlags one the
/// rule aims by (1 to 7), its formula must read only the parameter types a player's
/// value reads (genesis_prime/shared/combat/damage `unread`). A row with a tickTime is periodic,
/// with the schedule of its ticks (`schedule_of_damage_row`), read before
/// its apply gates so that an until-removed row is left out whatever its gates are. Every
/// refusal but `TickingUntilRemoved` fails the area load, and `TickingUntilRemoved`
/// leaves the row out, as does an aim or formula refusal of a Transference row
/// (`damage_rows_of`). The area load and the coverage measure both read a row through it.
pub fn damage_row_of(
  tables tables: table_store.Tables,
  spell4_id spell4_id: Int,
  effect effect: spell4_effects.Spell4Effects,
) -> Result(RowDamage, AreaError) {
  let #(formula, column, bits) = case
    effect_kind.kind_of(effect.effect_type) == effect_kind.Transference
  {
    True -> #(
      damage.transference_formula_of(effect:),
      "dataBits02",
      effect.data_bits02,
    )
    False -> #(damage.formula_of(effect:), "dataBits00", effect.data_bits00)
  }
  use formula <- result.try(result.replace_error(
    formula,
    MultiplierNotFinite(spell4_id:, effect_id: effect.id, column:, bits:),
  ))
  use aim <- result.try(
    spell_plan.aim_of(target_flags: effect.target_flags)
    |> result.replace_error(AimNotRead(
      spell4_id:,
      effect_id: effect.id,
      target_flags: effect.target_flags,
    )),
  )
  use Nil <- result.try(case damage.unread(formula:) {
    Some(damage.Unread(parameter_kind:)) ->
      Error(FormulaNotRead(spell4_id:, effect_id: effect.id, parameter_kind:))
    None -> Ok(Nil)
  })
  use schedule <- result.try(case effect.tick_time {
    0 -> Ok(None)
    tick_ms ->
      schedule_of_damage_row(tables:, spell4_id:, effect:, tick_ms:)
      |> result.map(Some)
  })
  use condition <- result.map(
    spell_plan.row_condition_of(tables:, effect:, aim:)
    |> result.map_error(ApplyGateNotRead),
  )
  let damage =
    DamageEffect(
      effect_id: Spell4EffectsId(effect.id),
      damage_type: effect.damage_type,
      delay_ms: effect.delay_time,
      phase_flags: effect.phase_flags,
      aim:,
      formula:,
      threat_multiplier: effect.threat_multiplier,
      condition:,
      tag: spell_plan.tag_of(effect:),
    )
  case schedule {
    None -> Once(effect: damage)
    Some(schedule) -> Periodic(effect: TickingDamage(damage:, schedule:))
  }
}

/// The rows of the spell's phase that give a unit past the caster a node, whatever the
/// spell's stack group: a lasting row, a change of the struck units or a crowd-control state
/// with a life, aimed past the caster. `controls` are the phase's crowd-control rows
/// (`spell_plan.controls_in_phase`), which the caller has read already.
pub fn stack_nodes(
  spell spell: SpellArea,
  phase phase: Int,
  spent spent: Option(Int),
  controls controls: List(spell_plan.CrowdControl),
) -> List(StackNode) {
  list.flatten([
    list.filter_map(
      spell_plan.in_phase(
        spell: spell.spell,
        phase:,
        spent:,
        as_kind: spell_plan.as_lasting,
      ),
      fn(row) {
        case
          lasting.has_life(row: row.row)
          && spell_plan.reaches_past_caster(aim: row.aim)
        {
          True ->
            Ok(StackNode(
              effect_id: row.effect_id.value,
              aim: row.aim,
              row: row.row,
            ))
          False -> Error(Nil)
        }
      },
    ),
    list.filter_map(
      spell_plan.in_phase(
        spell: spell.spell,
        phase:,
        spent:,
        as_kind: spell_plan.as_modifier,
      ),
      fn(modifier) {
        // Only a change of the units the strike hit (`StruckChange`) names creatures; an
        // absorb, a look or a change of the caster's own properties is read by the cast.
        case modifier.change {
          spell_plan.StruckChange(aim:, ..) ->
            case
              lasting.has_life(row: modifier.row)
              && spell_plan.reaches_past_caster(aim:)
            {
              True ->
                Ok(StackNode(
                  effect_id: modifier.effect_id.value,
                  aim:,
                  row: modifier.row,
                ))
              False -> Error(Nil)
            }
          spell_plan.PropertyChange(..)
          | spell_plan.LookChange(..)
          | spell_plan.AbsorbChange(..) -> Error(Nil)
        }
      },
    ),
    list.filter_map(controls, fn(control) {
      let row =
        lasting.LastingRow(
          delay_ms: control.row.delay_ms,
          lasts: control.row.lasts,
        )
      case lasting.has_life(row:) {
        True ->
          Ok(StackNode(
            effect_id: control.effect_id.value,
            aim: control.aim,
            row:,
          ))
        False -> Error(Nil)
      }
    }),
  ])
}

/// What the spell's phase strikes with the effects a cast that spent `spent` points
/// chooses (genesis_prime/shared/spell/spend `applies`); the flags are worked out from the
/// effects, crowd-control states, property changes, throws, despawns and unit states of
/// struck units and Proxies that are left.
fn phase_of(
  spell spell: SpellArea,
  phase phase: Int,
  spent spent: Option(Int),
) -> PhaseStrike {
  let fires = fn(effect: DamageEffect) {
    spell_effect.names_phase(phase_flags: effect.phase_flags, phase:)
    && spend.applies(tag: effect.tag, spent:)
  }
  let firing = list.filter(spell.damage, fires)
  let ticking_firing = list.filter(spell.ticking, fn(row) { fires(row.damage) })
  let controls =
    spell_plan.controls_in_phase(spell: spell.spell, phase:, spent:)
  let changes =
    list.append(
      list.filter_map(
        spell_plan.in_phase(
          spell: spell.spell,
          phase:,
          spent:,
          as_kind: spell_plan.as_modifier,
        ),
        fn(modifier) {
          case modifier.change {
            spell_plan.StruckChange(aim:, ..) -> Ok(aim)
            spell_plan.PropertyChange(..)
            | spell_plan.LookChange(..)
            | spell_plan.AbsorbChange(..) -> Error(Nil)
          }
        },
      ),
      // A Proc the area's allies hold changes each ally the area selects as a property change
      // aimed at the area does.
      list.filter_map(
        spell_plan.in_phase(
          spell: spell.spell,
          phase:,
          spent:,
          as_kind: spell_plan.as_proc,
        ),
        fn(proc) {
          case proc.holder {
            spell_plan.HeldByAreaAllies -> Ok(spell_plan.AimsAtArea)
            spell_plan.HeldByCaster | spell_plan.HeldByPrimaryTarget ->
              Error(Nil)
          }
        },
      ),
    )
  let throws =
    list.map(
      spell_plan.in_phase(
        spell: spell.spell,
        phase:,
        spent:,
        as_kind: spell_plan.as_struck_move,
      ),
      fn(move) { move.aim },
    )
  let despawns =
    list.map(
      spell_plan.in_phase(
        spell: spell.spell,
        phase:,
        spent:,
        as_kind: spell_plan.as_despawn,
      ),
      fn(despawn) { despawn.aim },
    )
  let unit_states =
    list.map(
      spell_plan.in_phase(
        spell: spell.spell,
        phase:,
        spent:,
        as_kind: spell_plan.as_unit_state,
      ),
      fn(unit_state) { unit_state.aim },
    )
  let gates =
    spell_plan.struck_gates_in_phase(spell: spell.spell, phase:, spent:)
  let proxies =
    spell_plan.in_phase(
      spell: spell.spell,
      phase:,
      spent:,
      as_kind: spell_plan.as_aimed_proxy,
    )
  // A cast of a spell in no stack group is never counted by a creature, so its rows are no
  // stack node (`stack_nodes` finds none of them in the client's tables).
  let nodes = case spell.spell.stack.group_id {
    0 -> []
    _ -> stack_nodes(spell:, phase:, spent:, controls:)
  }
  let strikes_without_changes_or_nodes = fn(reaches: fn(Aim) -> Bool) {
    list.any(firing, fn(effect) { reaches(effect.aim) })
    || list.any(gates, fn(gate) { reaches(gate.aim) })
    || list.any(throws, reaches)
    || list.any(despawns, reaches)
    || list.any(unit_states, reaches)
    || list.any(ticking_firing, fn(row) { reaches(row.damage.aim) })
    || list.any(controls, fn(control) { reaches(control.aim) })
  }
  let strikes = fn(reaches: fn(Aim) -> Bool) {
    strikes_without_changes_or_nodes(reaches)
    || list.any(nodes, fn(node) { reaches(node.aim) })
    || list.any(changes, reaches)
  }
  // A field that never runs out acts on each ally also where its rows only keep a state or
  // hold a Proc, which no other go of an ally area does yet.
  let changes_allies =
    spell.finds_allies
    && {
      list.any(changes, fn(aim) { spell_plan.reaches_area(aim:) })
      || spell_plan.is_field(spell: spell.spell)
      && option.is_none(spell.spell.aura_ms)
    }
  let phase_heals =
    spell_plan.in_phase(
      spell: spell.spell,
      phase:,
      spent:,
      as_kind: spell_plan.as_heal,
    )
  // A periodic heal is not told at the go, but the go selects the allies it ticks on.
  let ticks_allies =
    spell.finds_allies
    && list.any(phase_heals, fn(heal) {
      case heal {
        spell_plan.TickingHeal(aim:, ..) -> spell_plan.reaches_area(aim:)
        spell_plan.Heal(..) -> False
      }
    })
  let heals =
    list.filter_map(phase_heals, fn(heal) {
      case heal, spell_plan.telling_of(heal:) {
        spell_plan.Heal(
          effect_id:,
          vital:,
          aim:,
          condition:,
          formula:,
          delay_ms:,
          ..,
        ),
          spell_plan.ToldAtGo
        ->
          // A row that aims at the area alone is told to the allies the area finds, so only
          // an area that finds them has it.
          case spell_plan.reaches_primary_target(aim:) || spell.finds_allies {
            True ->
              Ok(GoHeal(
                effect_id:,
                vital:,
                aim:,
                condition:,
                formula:,
                delay_ms:,
              ))
            False -> Error(Nil)
          }
        _, _ -> Error(Nil)
      }
    })
  let starts_children =
    list.any(proxies, fn(proxy) {
      proxy.period == None && starts_on_each_unit(proxy:)
    })
  PhaseStrike(
    heals:,
    damage: list.filter(firing, fn(effect) {
      spell_plan.reaches_past_caster(aim: effect.aim)
    }),
    ticking: list.filter(ticking_firing, fn(row) {
      spell_plan.reaches_past_caster(aim: row.damage.aim)
    }),
    controls:,
    gates:,
    selects_area: strikes(fn(aim) { spell_plan.reaches_area(aim:) })
      || starts_children
      || ticks_allies
      || {
      spell.finds_allies
      && list.any(heals, fn(heal) { spell_plan.reaches_area(aim: heal.aim) })
    },
    strikes_area: strikes_without_changes_or_nodes(fn(aim) {
      spell_plan.reaches_area(aim:)
    })
      || {
      !spell.finds_allies
      && {
        list.any(changes, fn(aim) { spell_plan.reaches_area(aim:) })
        || list.any(nodes, fn(node) { spell_plan.reaches_area(aim: node.aim) })
      }
    },
    acts_on_each_unit: starts_children || changes_allies || ticks_allies,
    strikes_primary_target: strikes(fn(aim) {
      spell_plan.reaches_primary_target(aim:)
    }),
    ticks_on_area: list.any(proxies, fn(proxy) {
      starts_on_each_unit(proxy:) && option.is_some(proxy.period)
    }),
    leaves_out_primary: list.any(proxies, fn(proxy) {
      proxy.target == spell_plan.OnEachOtherStruck
    }),
    nodes:,
  )
}

/// Whether a Proxy starts its child on the units of the area, each struck unit or each ally.
fn starts_on_each_unit(proxy proxy: spell_plan.ProxyOf(child)) -> Bool {
  case proxy.target {
    spell_plan.OnEachStruck
    | spell_plan.OnEachOtherStruck
    | spell_plan.OnEachAlly
    | spell_plan.OnEachAllyAndPrimaryTarget -> True
    spell_plan.OnCaster | spell_plan.OnPrimaryTarget -> False
  }
}

/// Whether the row strikes a unit but its caster. A row aimed at its caster alone loads
/// and strikes nobody, because a damage row never strikes its own caster, so the
/// coverage measure does not count it as handled.
pub fn strikes_past_caster(row row: RowDamage) -> Bool {
  case row {
    Once(effect:) -> spell_plan.reaches_past_caster(aim: effect.aim)
    Periodic(effect:) -> spell_plan.reaches_past_caster(aim: effect.damage.aim)
  }
}

/// The areas the tables' load built.
pub fn areas(tables tables: table_store.Tables) -> Areas {
  table_store.derived(tables:, key: areas_key)
}

/// The area of the spell, or `Error(Nil)` for a spell of no level-1 ability's
/// tree.
pub fn of_spell(
  areas areas: Areas,
  spell4_id spell4_id: Spell4Id,
) -> Result(SpellArea, Nil) {
  dict.get(areas, spell4_id.value)
}

/// Whether the area counts its caster among the allies it finds: an area that finds players
/// among the caster's allies, of a spell whose target mechanic counts the caster
/// (`target_mechanic.counts_caster`). The caster then takes one of the area row's places.
pub fn counts_caster(area area: SpellArea) -> Bool {
  area.finds_allies
  && finds_players(valid_targets: area.spell.targeting.valid_targets)
  && target_mechanic.counts_caster(flags: area.spell.targeting.mechanics_flags)
}

/// How a unit counts as inside the spell's area at go `phase`: the hit shapes of the rows
/// that go names when the spell has any, capped by the area row's range, else the area row's
/// range and arc. `None` when the spell has hit rows and none names the go, or has no such
/// go: the go strikes nobody from the area.
pub fn inside(spell spell: SpellArea, phase phase: Int) -> Option(Inside) {
  use <- bool.guard(when: phase < 0, return: None)
  case list.drop(spell.inside_by_go, phase) {
    [inside, ..] -> inside
    [] -> None
  }
}

fn inside_of(shapes shapes: List(Placement)) -> Inside {
  case shapes {
    [] -> InsideRow
    shapes -> InsideShapes(placements: shapes)
  }
}

/// What a creature's spell strikes: the area row, how a unit counts as inside it (the same
/// pair a player's cast selects by, `inside`) and the anchor its hit is centred by.
pub type CreatureArea {
  CreatureArea(row: Row, inside: Inside, anchor: Anchor)
}

/// The area of a spell read from its own rows, for a spell no player's ability tree
/// holds, such as a creature's charge. `None` for a spell with no
/// `Spell4AoeTargetConstraints` row. A row the tables lack, a shape the rule does not
/// build, or hit rows placed apart, is the refusal.
pub fn area_of_spell(
  tables tables: table_store.Tables,
  spell4_id spell4_id: Spell4Id,
) -> Result(Option(CreatureArea), AreaError) {
  let id = spell4_id.value
  use row <- result.try(
    spell4.get(tables:, id: spell4_id)
    |> result.replace_error(NoRow(table: "Spell4", id:)),
  )
  use read <- result.try(area_row_of(tables:, id:, row:))
  case read {
    None -> Ok(None)
    Some(ByHealth(target_selection:, ..)) ->
      Error(SelectionNeedsHealth(spell4_id: id, target_selection:))
    Some(Ordered(row: area_row)) -> {
      let links = telegraph_links_of(tables:, spell4_id: id)
      use shapes <- result.try(hit_shapes_of(
        tables:,
        links:,
        id:,
        reading: CreatureReading,
      ))
      use anchor <- result.map(anchor_of(
        tables:,
        links:,
        id:,
        reading: CreatureReading,
      ))
      Some(CreatureArea(row: area_row, inside: inside_of(shapes:), anchor:))
    }
  }
}

/// How a creature's cast of the spell counts a unit as inside its area at each go, in go order,
/// for a cast whose gos fall `go_times_ms` after its start. A go strikes with the hit rows
/// (`hit_shapes_of`) that the client is drawing at the go's time (genesis_prime/shared/spell/telegraph_window)
/// and, for a cast whose phase the client compares with a row's (`spell_plan.compares_telegraph_phase`),
/// whose phaseFlags name the go (bit n is go n): the shapes of those rows, or `None` when the
/// spell has hit rows and the go has none, so it strikes nobody. A hit twin (flag 0x40) is
/// never drawn, so it is chosen by its phase alone; a drawn hit row of such a cast that names
/// no go any twin names strikes at its own, a guess: Spell4 51563's one twin, a circle, names
/// its first go, and its drawn rings the five after it. Such a row timed from a go
/// (flag 0x2000) is left out and refuses nothing. A spell with no hit row is read by its area
/// row at every go (`InsideRow`). A drawn hit row timed from a go (flag 0x2000) is refused, as
/// is a row the creature reading does not build.
pub fn hit_shapes_by_go(
  tables tables: table_store.Tables,
  spell4_id spell4_id: Spell4Id,
  go_times_ms go_times_ms: List(Int),
) -> Result(List(Option(Inside)), AreaError) {
  let id = spell4_id.value
  use row <- result.try(
    spell4.get(tables:, id: spell4_id)
    |> result.replace_error(NoRow(table: "Spell4", id:)),
  )
  use base <- result.try(
    spell4_base.get(tables:, id: spell4.spell4_base_id_base_spell(row))
    |> result.replace_error(NoRow(
      table: "Spell4Base",
      id: row.spell4_base_id_base_spell,
    )),
  )
  let phased = spell_plan.compares_telegraph_phase(row:, base:)
  let links = telegraph_links_of(tables:, spell4_id: id)
  let hit_rows = hit_rows_of(tables:, links:, id:)
  // A twin takes the place of the drawn rows at its own gos. A drawn hit row of a phased cast
  // that names none of them is not twinned, and strikes at its own.
  let untwinned = case phased && list.any(hit_rows, is_twin) {
    True -> {
      let twinned =
        list.index_map(go_times_ms, fn(_, go) { go })
        |> list.filter(fn(go) {
          list.any(hit_rows, fn(row) {
            spell_effect.names_phase(phase_flags: row.phase_flags, phase: go)
          })
        })
      linked_rows_of(tables:, links:, id:)
      |> list.filter(fn(row) { !is_twin(row:) })
      |> hit_rows_among
      |> list.filter(fn(row) {
        !telegraph_window.timed_from_a_go(row:)
        && !list.any(twinned, fn(go) {
          spell_effect.names_phase(phase_flags: row.phase_flags, phase: go)
        })
      })
    }
    False -> []
  }
  let struck_by = list.append(hit_rows, untwinned)
  use Nil <- result.try(
    list.try_each(struck_by, fn(row) {
      case !is_twin(row:) && telegraph_window.timed_from_a_go(row:) {
        True ->
          Error(TelegraphTimedFromAGo(spell4_id: id, telegraph_id: row.id))
        False -> Ok(Nil)
      }
    }),
  )
  use placed <- result.map(placed_rows(
    id:,
    rows: struck_by,
    reading: CreatureReading,
  ))
  list.index_map(go_times_ms, fn(_, go) {
    shapes_at_go(placed:, go:, phased:, drawn: fn(row) {
      is_twin(row:) || telegraph_window.drawn_at(row:, go_times_ms:, go:)
    })
  })
}

/// How a unit counts as inside at go `go` of a cast with the hit rows `placed` (each with its
/// placements): `InsideRow` when the spell has no hit row, `None` when it has some and none
/// is kept. A row is kept when `drawn` holds for it and, when the client compares the cast's
/// phase with a row's (`phased`), when its phaseFlags name the go.
fn shapes_at_go(
  placed placed: List(#(telegraph_damage.TelegraphDamage, List(Placement))),
  go go: Int,
  phased phased: Bool,
  drawn drawn: fn(telegraph_damage.TelegraphDamage) -> Bool,
) -> Option(Inside) {
  use <- bool.guard(when: placed == [], return: Some(InsideRow))
  let struck =
    list.filter(placed, fn(found) {
      let #(row, _) = found
      {
        !phased
        || spell_effect.names_phase(phase_flags: row.phase_flags, phase: go)
      }
      && drawn(row)
    })
  case struck {
    [] -> None
    [_, ..] ->
      Some(inside_of(shapes: list.flat_map(struck, fn(found) { found.1 })))
  }
}

/// How many gos the spell has (`spell_plan.go_count`): a pulse of a channel and a
/// phase of a Multiphase spell are each a go. The count is at least 1: a spell held
/// until its release has no go of its own, and its phase 0 is one no go asks for.
pub fn phase_count(spell spell: SpellArea) -> Int {
  phase_count_of(spell: spell.spell)
}

/// `phase_count` of a spell no `SpellArea` holds yet.
fn phase_count_of(spell spell: Spell) -> Int {
  int.max(1, spell_plan.go_count(spell:))
}

/// What the spell's go of `phase` strikes when the cast spent `spent` points above
/// the base cost, or `Error(Nil)` for a phase the spell has none of: only the damage
/// effects and Proxies whose tag holds for n are kept, and the area flags follow from
/// them. A cast with no n keeps every effect.
pub fn phase(
  spell spell: SpellArea,
  phase phase: Int,
  spent spent: Option(Int),
) -> Result(PhaseStrike, Nil) {
  use <- bool.guard(
    when: phase < 0 || phase >= phase_count(spell:),
    return: Error(Nil),
  )
  Ok(phase_of(spell:, phase:, spent:))
}

/// What the area rule leaves undone.
pub fn gaps() -> List(gap.Entry) {
  [
    gap.Entry(
      area: "Spell telegraphs",
      missing: "a player's ability whose drawn row is placed by the server (flag 0x1000 or 0x4000) is sent no initial or telegraph position in its 0x7ff and 0x7fd, so the client draws none of that row; only a creature's special is sent them",
    ),
    gap.Entry(
      area: "Proc spells with a hit row on the target",
      missing: "a hit row on the target of a spell a proc casts at another unit (ProcAim AtOtherUnit) is built only as a circle or a full ring with no offset, since the strike does not know that unit's yaw, and the load does not tell whether the event has another unit, which the spell is then cast at the holder for; a spell aimed at its holder is built as a press's is",
    ),
    gap.Entry(
      area: "Periodic area Proxies",
      missing: "a Proxy with a tickTime aimed at the area casts the Spell4 it names (in dataBits00, or dataBits01 when that is 0) on the units inside the area at each tick, as the texts say (\"foes inside the field every Ns\", 574032 and 306769): the units are found over the connection's picture by the spell's area row and hit shapes, around the pose the cast started at (or the pose the primary target stood in at the go, for an area fixed at its target), and the order a Random row takes at a tick is seeded by the cast and the tick, a guess since the client names the order and ranks nothing; a Proxy that names a beneficial spell (Spell4TargetMechanics flags bit 0) is refused with its ability until the allies in the area can be found (Field Probes 41398); the Snare of Restrictor's field is shown to each creature found and slows none, since no rule reads a state's slow",
    ),
    gap.Entry(
      area: "Creature target and ground rows",
      missing: "a creature's hit row placed on the ground (targetTypeFlags bit 8, 34 listed spells with it alone) or on each unit the strike finds (bit 4, 3 listed spells) is refused, as is one placed on two units at once (flags 3 and 9); a player's ability whose hit row is placed on each struck unit (bit 4) or on two units at once is refused, and so is one whose row is placed on the target of a spell that is started on another unit with a shape that reads the unit's facing (the strike knows a unit's place, not its yaw) or that is pressed while its target mechanic names a target or a spot (the press reads neither)",
    ),
    gap.Entry(
      area: "Player hit rows by anchor",
      missing: "a player's drawn row placed otherwise than its hit rows is not compared with them, so the picture and the hit disagree when the caster has moved between the start and the go (three planned abilities)",
    ),
    gap.Entry(
      area: "Player hit rows by go",
      missing: "a player's cast strikes at a go with the hit rows its phase names for a cast whose phase the client compares (a Multiphase cast, or a channel whose spellChannelFlags has bit 1), and with every hit row for any other cast; the row's time window is not read (a creature's cast reads both), and a go whose phase no hit row names strikes nobody from the area, a guess the client's code does not settle: it compares a row's phase with a go only to launch client missiles, the window would strike nobody at the later gos of a spell that is not phased, such as Discharge 58832 at its second and third pulse, and the two rules strike the same units for every planned phased spell",
    ),
    gap.Entry(
      area: "Player held position",
      missing: "the yaw of a player's row placed at the position the cast holds is the caster's facing yaw, where the client copies its own unit word, which the server does not hold (a guess); a flag-8 row of a child cast on each struck unit is centred on the caster's place when the child starts, where retail may centre it on the struck unit (a guess, one planned ability); a row fixed at the target (flag 0x1000 or 0x4000, targetTypeFlags 0 or 2) of a child cast on a struck unit is centred on where the picture shows that unit at the go, where the client puts it at the entry the 0x7ff carries (a guess)",
    ),
    gap.Entry(
      area: "Damage rows that last until removed",
      missing: "a damage row that lasts until removed (flags bit 2) ticks until its spell's end only when the spell is an aura that ends (castMethod 10 and a spellDuration above 0); every other spell with one is refused when its plan is built and stays unplanned: 0 spells of castMethod 10 with a spellDuration of 0, 147 spells of castMethod 10 with a spellDuration below 0 (it never runs out), and 158 spells of another castMethod (the client reads spellDuration for castMethod 10 only); no spell of a player's ability tree is held back by one",
    ),
    gap.Entry(
      area: "Creature hit rows by go",
      missing: "a creature's cast strikes with the hit rows the client draws at the go, and for a cast whose phase the client compares (a Multiphase cast, or a channel whose spellChannelFlags has bit 1) that its phase names: a row still counts as drawn at a go equal to its end, and a hit twin (flag 0x40, never drawn) is struck by its phase alone (at every go for a cast whose phase the client does not compare; a drawn hit row of a phased cast that names no go of a twin strikes beside it, unless it is timed from a go), all guesses the client's code does not settle; a hit row behind a caster prerequisite (prerequisiteIdCaster, which the client draws only while the caster passes it) is read as drawn whatever the caster, no row of the retail-listed specials has one; a drawn hit row timed from a go (flag 0x2000) is refused",
    ),
    gap.Entry(
      area: "Player area orders",
      missing: "an area ordered by lowest health (Spell4AoeTargetConstraints targetSelection 4, Voidspring's row 653: the 10 allies holding the least health, the amount held and not the amount missing, as the text of Spell4 27181 reads \"lowest absolute health\", a guess, the client naming order 4 and ordering nothing; the texts of three order 4 areas read \"most injured allies\" (317805 and 468923, Voidspring; 681699, item 74102), as order 5 texts do (245146 and 315701), which points to the amount missing, so if the guess is wrong an unhurt ally with a small health pool is taken before a badly hurt one with a large pool, which matters most for the 2 targets of row 604) or by missing health (targetSelection 5) is built only for a friendly area (`SpellArea.finds_allies`) whose phases select units by its heals or by a Proxy with no tickTime that starts a child on each ally (Sentinel 54395, Mending Banner 33345, Mental Boon 33257 and Astral Infusion 35870; Warden 33392 and Barrier 78081 start a child whose hit row, a circle, is on the ally); Mental Boon says \"hurt allies\" (text 245408) and the order keeps an ally at full health a candidate after every hurt one, so a cast with fewer hurt allies than its count starts a child on unhurt ones too, a guess; Mending Banner's area counts its caster by flag 0x20 where its text says \"most injured ally\" (246918), so its one place goes to the caster when the caster is the most hurt, as Jim decided on 2026-12-26; the missing health is the maximum less the health as the caster's client was told of each ally, an amount and not a fraction, with ties to the nearer unit then the lower unit id and an ally at full health a candidate after every hurt one, all guesses, the client naming order 5 and ordering nothing; an area that finds the caster's allies (a heal aimed at it) selects the other players of the caster's group or of a Friendly faction the caster has in sight, and the caster too as a candidate when the spell's area counts it by flag 0x20 of its target mechanics (`target_mechanic.counts_caster`, a guess; Triage, \"yourself or an ally\", text 195454; at distance 0 with no shape test when the area is centred on the caster, and from where it stands, by the area's own shape, when the area is centred on an ally a child cast was started on; the client names no order, so the caster's rank among units missing as much health, and first when every unit is at full health, is a guess), and a row that also names the caster reaches it once; Furthest measures from the area's centre, Random orders by a mix of the cast id and the unit id (and, at a tick of a periodic Proxy, of the tick) and every go of a cast ranks alike, all guesses, the client naming the orders and ordering nothing",
    ),
    gap.Entry(
      area: "Player area around another player",
      missing: "a cast whose primary target is another player centres its area on the ground point of that player's place with yaw 0.0, a guess: the stored place carries the viewer's own facing and no message tells the player's, so a shape that reads a facing, or an area row under 360 degrees where no hit shape is drawn, is not built for a child cast on an ally (`start_placed`); only a child a Proxy starts on an ally (Warden's 36660 and Barrier's 41369) or a rune or rune set proc starts on another unit (82433, 87592, 87595), each of whose area rows is 360 degrees, has an area of its own centred on a player; no beneficial spell that names its target and is pressed selects units from its area, and a hostile one is taken at the duel opponent and at a flagged player of the other faction, so an area it centres on its target is centred on that player, on the same guess, and strikes no player but the duel opponent (no such spell was searched for)",
    ),
    gap.Entry(
      area: "Player area valid targets",
      missing: "a row aimed at the cast's primary target strikes that unit whatever bits 4 (only players) and 16 (only the caster's party) of the spell's valid targets say, where the area's own selection honours them (the primary target joins the selected units after the area's, `strike.select`)",
    ),
    gap.Entry(
      area: "Spell valid targets",
      missing: "a spell with an area row whose valid targets (Spell4ValidTargets targetBitmask) hold bit 8 (strike the dead), 32 (a creature cluster only) or 64 (units in combat only) is refused with its ability, since a strike picks the alive and the server holds no creature cluster; bit 128, which the client copies and no code reads, is read as clear, a guess; an area whose valid targets hold bit 4 (players only) or 16 (party members only) selects no creature, since the units a strike chooses from are creatures, so in a spell that finds no allies a row aimed at that area alone lands on nobody; bit 256 (not a pet) excludes no unit, since the server stands no unit as a pet",
    ),
    gap.Entry(
      area: "Player area target group",
      missing: "a player's area keeps only the units in the TargetGroup its Spell4Base names in targetGroupIdAoeGroup (1730 of the 45046 Spell4Base rows name one, 24 spells with a built area do: the Return of False Retreat 39252 and its tiers 60288 to 60293, 60295 and 60296, all of Spell4Base 23592 and TargetGroup 4324, and 15 item spells that are played, 1325, 1765, 5677, 8143, 8144, 22090 to 22092, 26863, 30518, 31983, 31986, 82378, 83903 and the rune set aura 82696, whose groups name a creature, the Engineer's bots, UnitRace 306 or factions 166, 167 and 391); the client copies the column and shows it to its scripts as idTarget and no code that applies it to the units found was read, so keeping only the group's units is a guess; the server holds a player, the caster included, in no group, so a faction group keeps no player: the crafted area heals 31983 and 31986 (TargetGroup 1116) would heal no one, and no Item2 row carries their ItemSpecial rows 4741 and 4742; the rune set aura 82696, of set spell 82688, finds allies, who are players, and keeps the Engineer's bots, TargetGroup 8414, so its area finds nobody and its damage rows reach no unit; TargetGroup 4324 holds only Creature2 35444, the marker that 39246's SummonPet row 85571 makes, and a player's area does not look among summons, so the Return's area finds nobody and starts Proxy row 85598's child on nobody; a creature's spell (`area_of_spell`) does not read the column",
    ),
    gap.Entry(
      area: "Creature area orders and shapes",
      missing: "a creature's area that selects by a unit's health (Spell4AoeTargetConstraints targetSelection 4 and 5, 2 listed creature spells) is refused, since a creature's sight of a fighter holds no health; a hit row of shape 8 with a box (param03 or param05 above 0) is refused for a creature and a player, its box not read; Random's order is a guess, the client naming it and ordering nothing",
    ),
  ]
}
