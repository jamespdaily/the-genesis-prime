//// The activate cast of a creature the player right-clicks, a collectible such as the
//// Seaspine Mollusk: which spell it casts, how far the player may stand from it, and
//// the plans the cast runs from.
////
//// ```
//// Creature2 row ─▶ creature_of ─▶ pick(columns, check) ─▶ Picked(spell) | NoActivateSpell | Unread
//// the spell's Spell4 row and Activate effects ─▶ Planned (built once when the tables load)
//// range_of(creature, planned, caster body, target body) ─▶ Within | TooClose | TooFar | TooHigh
//// ```
////
//// - **The spell** is the first of the creature's four activate columns whose prerequisite
////   is 0 or passes for the player with the creature as the second unit, even when that
////   column's spell is 0; when none passes it is GameFormula 414's dataint0 (8)
////   (`0x14046c580`). Spell 0 is refused with result 100.
//// - **The range** is edge to edge, in three dimensions, with no margin: the distance is
////   that between the two units' places less both hit radii, never below 0
////   (`opcode.0x97.range`, `0x1403b2240`). A spell among the creature's columns is held to
////   the creature's own limits (a max of 0 falls back to the spell's), any other spell to
////   the Spell4 row's (`0x1403ad860`, `0x1403ad8f0`).
//// - **The plans** hold each activate spell's Spell4 row, plan and Activate effects, and
////   the Prerequisite rows the columns name; the Creature2 rows are read from the tables
////   when an activation arrives (the derivation stores none of the 8,463 creatures that
////   have an activate column).
//// - **An item's spell** (ItemSpecial.spell4IdOnActivate) with an Activate effect or a
////   QuestAdvanceObjective effect is planned too, for the cast of an item (`cast.use_item`):
////   its use at a unit counts that unit as an activate cast does when the spell has an Activate
////   effect, and a QuestAdvanceObjective row advances the player's objective
////   (genesis_prime/character/quest/quest_advance). Item spells with neither are not planned.
//// - **The cast group** of a spell cast at a creature is checked as the client does
////   (`passes_cast_group`): a member of the group passes, and so does any creature when the
////   spell has no group and Creature2.flags bit 0 is clear; otherwise only the creature's
////   own activate spell passes, and the rest are refused 89.
//// - The activate cast strikes no unit. An effect the strike would apply that aims at the
////   used unit alone, behind no target apply prerequisite, is left out and named, so the use
////   of the unit stands (`is_only_on_the_used_unit`); a spell with one that reaches the area
////   or the caster too, or holds such a prerequisite, is refused with result 285 and logged
////   once. A Fluff or Scale row on the used unit is listed on it instead
////   (`shows_on_the_used_unit`), a heal, RavelSignal or UnitStateSet row aimed past the
////   caster is dropped, and a DespawnUnit row aimed there is the used unit's removal
////   (`despawn_reading`) or is left out with its reason (`activate_rows_of`). A use that
////   releases the unit (objective `ReleaseUnit`) ends a listed row's node with it, so that
////   row shows for no time.
//// - **Damage that destroys the used unit** is the one damage the cast applies: rows on that
////   unit alone whose shares of its maximum health add up to all of it end it by death
////   (`destroyed_by`, Spell4Effects 104399).
//// - **The target's life** is judged before the range: the spell's target row says a dead
////   creature is refused 106 or a living one 107 (`CheckCastUnitTargetRange`,
////   `0x1403b2240`). A unit hostile to the player or in combat is offered no use at all
////   (`Withheld`, result 100).
//// - **Not modelled** (`planned`): the client's per-unit vertical offset, the creature
////   words 0x6c and 0x148 that make the client pick no spell, the target row's
////   crowd-control and fight-state conditions and the unit word 0xc4 that bit 5 reads.

import genesis_prime/data/gap
import genesis_prime/data/message/crowd_control_state.{type CrowdControlState}
import genesis_prime/data/message/recall_action.{type RecallAction}
import genesis_prime/data/table/bind_point.{type BindPoint}
import genesis_prime/data/table/creature2
import genesis_prime/data/table/game_formula
import genesis_prime/data/table/id.{
  type Spell4EffectsId, BindPointId, GameFormulaId, PrerequisiteId,
  Spell4ConditionsId, Spell4EffectsId, Spell4Id,
}
import genesis_prime/data/table/item2
import genesis_prime/data/table/loader/store as table_store
import genesis_prime/data/table/spell4
import genesis_prime/data/table/spell4_base
import genesis_prime/data/table/spell4_conditions
import genesis_prime/data/table/spell4_effects.{type Spell4Effects}
import genesis_prime/data/table/tradeskill_harvesting_info
import genesis_prime/data/world/spawn_id.{type SpawnId}
import genesis_prime/data/world/start_place.{type Place}
import genesis_prime/shared/combat/damage
import genesis_prime/shared/creature/creature_path
import genesis_prime/shared/item/item_property
import genesis_prime/shared/quest/prerequisite.{type Prerequisite}
import genesis_prime/shared/spell/effect_kind
import genesis_prime/shared/spell/mount_rental
import genesis_prime/shared/spell/rapid_transport
import genesis_prime/shared/spell/recall_spells.{type Recalls}
import genesis_prime/shared/spell/spell_plan.{type Limits, type Spell, Limits}
import gleam/bool
import gleam/dict.{type Dict}
import gleam/float
import gleam/int
import gleam/list
import gleam/option.{type Option, None, Some}
import gleam/result
import gleam/set.{type Set}

/// The GameFormula row whose dataint0 is the spell a creature casts when none of its
/// columns passes (`0x14046c580`).
const default_spell_formula = 414

/// The GameFormula row whose dataint0 is the spell of the bind cast, the one the client's
/// Transmat Terminal click casts (`opcode.0x98`, `spell4.8566`).
const bind_spell_formula = 472

/// The GameFormula row whose dataint0 is the spell of the craft cast, the one the client's
/// Craft button casts (`opcode.0x852`, `0x1405a3ca0`, Spell4 70386).
const craft_spell_formula = 417

/// One of a creature's four activate columns.
pub type Column {
  Column(prerequisite_id: Int, spell4_id: Int)
}

/// What a Creature2 row says of its activate cast.
pub type Creature {
  Creature(
    columns: List(Column),
    /// Creature2.activateSpellCastTime: the cast time of an activate cast of a spell among
    /// the creature's columns when it is not 0; any other spell casts with its own
    /// (`0x1407a1680`, `0x14054e340`; see `cast_time_for`).
    cast_time_ms: Int,
    /// Creature2.activateSpellMinRange and activateSpellMaxRange.
    min_range: Float,
    max_range: Float,
    /// Creature2.flags: bit 0 marks a creature only its own activate spell, or a spell
    /// whose cast group names it, may be cast at (`passes_cast_group`).
    flags: Int,
  )
}

/// The creature's activate columns in order, with its cast time, range and flags.
pub fn creature_of(row row: creature2.Creature2) -> Creature {
  Creature(
    columns: [
      Column(row.prerequisite_id_activate_spell00, row.spell4_id_activate00),
      Column(row.prerequisite_id_activate_spell01, row.spell4_id_activate01),
      Column(row.prerequisite_id_activate_spell02, row.spell4_id_activate02),
      Column(row.prerequisite_id_activate_spell03, row.spell4_id_activate03),
    ],
    cast_time_ms: row.activate_spell_cast_time,
    min_range: row.activate_spell_min_range,
    max_range: row.activate_spell_max_range,
    flags: row.flags,
  )
}

/// The Creature2.activationFlags bit that keeps the client from offering the Spell kind
/// (`0x140479560`).
const no_spell_offer_flag = 0x800

/// The Creature2.uiFlags bit that locks a creature's clicks to the path kinds unless its
/// quest link is open (`0x14046c6a0`).
const path_lock_flag = 0x80

/// Whether the client can offer a click on the creature by its own activate spell, from its
/// row alone: a column names a spell, activationFlags bit 0x800 is clear, the datacube and
/// the datacube volume are 0 (`0x140479560`, kind Spell 50), and uiFlags bit 0x80 is clear.
/// A creature with that bit is locked to the path kinds and offers no click while its quest
/// link is closed (`0x14046c6a0`, `0x14046c4d0`); the row cannot tell whether a link is open
/// now, so such a creature is taken as offering none. Whether a column's prerequisite passes
/// for a player, and the client words 0x6c and 0x148 that make the pick 0, are not read
/// (`pick`).
pub fn offers_click(row row: creature2.Creature2) -> Bool {
  offers_its_spell(row:) && !path_locked(row)
}

/// Whether the client offers the creature's own activate spell once no path lock holds it: a
/// column names a spell, activationFlags bit 0x800 is clear and the datacube and the datacube
/// volume are 0.
pub fn offers_its_spell(row row: creature2.Creature2) -> Bool {
  list.any(creature_of(row:).columns, fn(column) { column.spell4_id != 0 })
  && int.bitwise_and(row.activation_flags, no_spell_offer_flag) == 0
  && row.datacube_id == 0
  && row.datacube_volume_id == 0
}

/// Whether the creature's clicks are locked to the path kinds unless its quest link is open:
/// uiFlags bit 0x80 (`0x14046c6a0`).
pub fn path_locked(row row: creature2.Creature2) -> Bool {
  int.bitwise_and(row.ui_flags, path_lock_flag) != 0
}

/// Whether the client offers a click on a path-locked creature once a gate of its own opens:
/// an open link lifts the path lock (`Creature2.objective_link`). The gate is its
/// `prerequisiteIdAnimState`, with conditions on achievements and open questions alone, and
/// `questAnimStateId` names no quest, so no quest's state holds it closed.
pub fn offers_click_through_own_gate(
  activations activations: Activations,
  row row: creature2.Creature2,
) -> Bool {
  offers_its_spell(row:)
  && path_locked(row)
  && row.quest_anim_state_id == 0
  && case dict.get(activations.prerequisites, row.prerequisite_id_anim_state) {
    Ok(gate) ->
      prerequisite.reads_achievements_and_questions_alone(prerequisite: gate)
    Error(Nil) -> False
  }
}

/// Which spell a creature casts for a player.
pub type Pick {
  /// The Spell4 id of the spell, never 0.
  Picked(spell4_id: Int)
  /// The creature has no activate spell for the player: result 100.
  NoActivateSpell
  /// A column's prerequisite holds a condition the server does not read, so the
  /// client's pick cannot be told.
  Unread(prerequisite_type: Int)
}

/// What `check` says of a column's prerequisite: a column with none (0) passes.
pub fn column_verdict(
  column column: Column,
  check check: fn(Int) -> prerequisite.Verdict,
) -> prerequisite.Verdict {
  case column.prerequisite_id {
    0 -> prerequisite.Passes
    prerequisite_id -> check(prerequisite_id)
  }
}

/// The spell the creature casts: the first column whose prerequisite is 0 or whose
/// `check` passes, else `default_spell`; spell 0 is no activate spell.
pub fn pick(
  creature creature: Creature,
  default_spell default_spell: Int,
  check check: fn(Int) -> prerequisite.Verdict,
) -> Pick {
  let chosen =
    list.try_fold(creature.columns, default_spell, fn(default, column) {
      case column_verdict(column:, check:) {
        prerequisite.Passes -> Error(Ok(column.spell4_id))
        prerequisite.Fails -> Ok(default)
        prerequisite.NotRead(prerequisite_type:) ->
          Error(Error(prerequisite_type))
      }
    })
  case chosen {
    Ok(spell4_id) | Error(Ok(spell4_id)) ->
      case spell4_id {
        0 -> NoActivateSpell
        _ -> Picked(spell4_id:)
      }
    Error(Error(prerequisite_type)) -> Unread(prerequisite_type:)
  }
}

/// What the client's cast check against a spell's cast group says of a creature target.
pub type CastGroup {
  /// The check passes.
  InCastGroup
  /// The check refuses the cast: result 89 (TargetGroup).
  OutsideCastGroup
  /// The creature's own pick rests on a prerequisite the server does not read, and one
  /// of its columns names the spell, so whether the spell is its activate spell cannot
  /// be told.
  CastGroupUnread(prerequisite_type: Int)
}

/// The client's check of a spell cast at a creature against the spell's cast group
/// (`CheckCastActivateSpell` `0x1403b44b0`, run by `CheckCastUnitTargetRange`
/// `0x1403b2240` before a cast at a unit is sent). A spell with a cast group
/// (`cast_group_id`, Spell4Base.targetGroupIdCastGroup, 0 for none) passes a member
/// (`in_cast_group`), and a spell with none passes a creature whose Creature2.flags
/// has bit 0 clear; both pass whatever the creature's pick is. Any other cast passes
/// only when the spell is the creature's own activate spell, else it is refused 89.
pub fn passes_cast_group(
  spell4_id spell4_id: Int,
  cast_group_id cast_group_id: Int,
  creature creature: Creature,
  picked picked: Pick,
  in_cast_group in_cast_group: fn(Int) -> Bool,
) -> CastGroup {
  let passes_at_once = case cast_group_id {
    0 -> int.bitwise_and(creature.flags, 1) == 0
    group -> in_cast_group(group)
  }
  case passes_at_once, picked {
    True, _ -> InCastGroup
    False, Picked(spell4_id: own) if own == spell4_id -> InCastGroup
    False, Picked(..) | False, NoActivateSpell -> OutsideCastGroup
    False, Unread(prerequisite_type:) ->
      case
        list.any(creature.columns, fn(column) { column.spell4_id == spell4_id })
      {
        True -> CastGroupUnread(prerequisite_type:)
        False -> OutsideCastGroup
      }
  }
}

/// An Activate effect of a spell: its row, the delay the go lists it with and the phases
/// it is listed in (Spell4Effects.phaseFlags: bit n is phase n, every bit for -1).
pub type ActivateEffect {
  ActivateEffect(effect_id: Spell4EffectsId, delay_ms: Int, phase_flags: Int)
}

/// How the unit the player used ends.
pub type UsedUnitEnd {
  /// A DespawnUnit row removes it: it leaves the field with no death.
  Leaves
  /// A damage row takes all of its health: it dies as of a killing blow.
  Dies
}

/// A row of an activate spell that ends the unit the player used: its row, the delay, in
/// milliseconds from the go, after which the unit ends, and how it ends.
pub type UsedUnitDespawn {
  UsedUnitDespawn(effect_id: Spell4EffectsId, delay_ms: Int, end: UsedUnitEnd)
}

/// What the plans hold of an activate spell.
pub type Planned {
  /// The spell's plan, its Activate effects in row order, the rows that end the used unit
  /// (`despawn_reading`, `destroyed_by`), the rows aimed at the target that the activate cast drops
  /// (`Dropped`), its Spell4 limits and its cast group
  /// (Spell4Base.targetGroupIdCastGroup, 0 for none; `passes_cast_group` tests it). A
  /// spell of a method the cast rule does not
  /// build is held too: the press is refused as an ability's is (`cast_press.verdict`).
  Planned(
    spell: Spell,
    effects: List(ActivateEffect),
    despawns: List(UsedUnitDespawn),
    dropped: Dropped,
    limits: Limits,
    cast_group_id: Int,
  )
  /// The Spell4 table has no row for the spell: result 4.
  NoSpell4Row
  /// The spell's tree cannot be planned: the reason in words.
  CannotBePlanned(why: String)
}

/// The activate spells' plans and the Prerequisite rows of the columns and of the items,
/// as the load built them. A link column's prerequisite whose row the table lacks is not
/// held (47 creatures name 33 such ids): the client fails a prerequisite it cannot find
/// (`Prerequisite.flags`), so the link is closed (`objective_link.of`).
pub type Activations {
  Activations(
    /// Each Prerequisite a creature's activate column, a creature's link or an item names,
    /// by id.
    prerequisites: Dict(Int, Prerequisite),
    /// Each spell an activate column names, and the default spell, by Spell4 id.
    spells: Dict(Int, Planned),
    /// GameFormula 414's dataint0.
    default_spell: Int,
    /// GameFormula 472's dataint0: the Spell4 of the bind cast (`opcode.0x98`), planned
    /// among `spells`.
    bind_spell: Int,
    /// GameFormula 417's dataint0: the Spell4 of the craft cast (`opcode.0x852`), planned among
    /// `spells`.
    craft_spell: Int,
    /// The BindPoint row each Creature2 with a bindPointId names, by Creature2 id: a creature
    /// with none, or whose id has no BindPoint row, is no bind creature, since the client offers
    /// it no bind (`interaction.kind_4.offer`).
    bind_points: Dict(Int, BindPoint),
    /// The Spell4 of each Stuck window recall button (GameFormula 971, 972 and 994's
    /// dataint0) and of the Recall Ability item (GameFormula 777's), planned among `spells`
    /// (`recall_spells`).
    recalls: Recalls,
    /// The Spell4 of the rapid transport (GameFormula 1307's dataint0) and of its token's
    /// (dataint01), planned among `spells` (`rapid_transport`).
    transport: rapid_transport.Spells,
  )
}

const activations_key: table_store.DerivedKey(Activations) =
  table_store.DerivedKey("Activations")

/// The activations as a value the tables' load builds once, under the tables' key
/// (genesis_prime/data/table/loader/store `derived`), after the ability trees: a missing
/// GameFormula or Prerequisite row, or a cycle in the Prerequisite rows, fails the load.
pub fn derivation() -> table_store.Derivation {
  table_store.derivation(key: activations_key, build: fn(tables) {
    build(tables:)
    |> result.map_error(fn(error) {
      case error {
        NoDefaultSpellFormula ->
          "the table GameFormula has no row "
          <> int.to_string(default_spell_formula)
        NoBindSpellFormula ->
          "the table GameFormula has no row "
          <> int.to_string(bind_spell_formula)
        NoCraftSpellFormula ->
          "the table GameFormula has no row "
          <> int.to_string(craft_spell_formula)
        NoRecallFormula(formula:) | NoTransportFormula(formula:) ->
          "the table GameFormula has no row " <> int.to_string(formula)
        PrerequisiteNotLoaded(error:) -> spell_plan.describe(error:)
        LinkOrItemPrerequisiteNotLoaded(error:) ->
          prerequisite.describe_load_error(error:)
      }
    })
  })
}

/// Why the activations cannot be built from the tables.
type BuildError {
  NoDefaultSpellFormula
  NoBindSpellFormula
  NoCraftSpellFormula
  NoRecallFormula(formula: Int)
  NoTransportFormula(formula: Int)
  PrerequisiteNotLoaded(error: spell_plan.PlanError)
  LinkOrItemPrerequisiteNotLoaded(error: prerequisite.LoadError)
}

/// The Spell4 id of the recall cast for a Stuck window button's action (`opcode.0x831`): the
/// dataint0 of GameFormula 971, 972 or 994 for the bind, house and death recalls, or none for
/// an action the client never sends.
pub fn recall_spell(
  activations activations: Activations,
  action action: RecallAction,
) -> Result(Int, Nil) {
  recall_spells.of_action(recalls: activations.recalls, action:)
}

/// The plan of the Recall Ability item's spell, which a press of the item's bag slot casts
/// (`recall_spells.item_formula`), or `Error(Nil)` for one the plans do not hold.
pub fn recall_item_spell(
  activations activations: Activations,
) -> Result(Spell, Nil) {
  plan_of_spell(activations:, spell4_id: activations.recalls.item)
}

/// The plan of the House item's spell, which a press of the item's bag slot casts
/// (`recall_spells.house_item_formula`), or `Error(Nil)` for one the plans do not hold.
pub fn house_item_spell(
  activations activations: Activations,
) -> Result(Spell, Nil) {
  plan_of_spell(activations:, spell4_id: activations.recalls.house_item)
}

/// The plan of the Escape item's spell, which a press of the item's bag slot casts
/// (`recall_spells.escape_item_formula`), or `Error(Nil)` for one the plans do not hold.
pub fn escape_item_spell(
  activations activations: Activations,
) -> Result(Spell, Nil) {
  plan_of_spell(activations:, spell4_id: activations.recalls.escape_item)
}

/// The plan of a spell the activations hold, or `Error(Nil)` for one they do not.
fn plan_of_spell(
  activations activations: Activations,
  spell4_id spell4_id: Int,
) -> Result(Spell, Nil) {
  case planned_of(activations:, spell4_id:) {
    Ok(Planned(spell:, ..)) -> Ok(spell)
    _ -> Error(Nil)
  }
}

/// The activations the tables' load built.
pub fn activations(tables tables: table_store.Tables) -> Activations {
  table_store.derived(tables:, key: activations_key)
}

/// Builds the activations from the loaded tables, or why they cannot be built: the
/// derivation's body.
fn build(tables tables: table_store.Tables) -> Result(Activations, BuildError) {
  use default_spell <- result.try(
    game_formula.get(tables:, id: GameFormulaId(default_spell_formula))
    |> result.map(fn(row) { row.dataint0 })
    |> result.replace_error(NoDefaultSpellFormula),
  )
  use bind_spell <- result.try(
    game_formula.get(tables:, id: GameFormulaId(bind_spell_formula))
    |> result.map(fn(row) { row.dataint0 })
    |> result.replace_error(NoBindSpellFormula),
  )
  use craft_spell <- result.try(
    game_formula.get(tables:, id: GameFormulaId(craft_spell_formula))
    |> result.map(fn(row) { row.dataint0 })
    |> result.replace_error(NoCraftSpellFormula),
  )
  use recalls <- result.try(
    recall_spells.recalls_of(tables:)
    |> result.map_error(fn(formula) { NoRecallFormula(formula:) }),
  )
  use transport <- result.try(
    rapid_transport.spells_of(tables:)
    |> result.map_error(fn(formula) { NoTransportFormula(formula:) }),
  )
  let columns =
    creature2.all(tables)
    |> list.flat_map(fn(row) { creature_of(row:).columns })
  let prerequisite_ids =
    list.map(columns, fn(column) { column.prerequisite_id })
    |> list.filter(fn(prerequisite_id) { prerequisite_id != 0 })
    |> list.unique
  let lookups = prerequisite.lookups_of(tables:)
  use prerequisites <- result.try(
    list.try_map(prerequisite_ids, fn(prerequisite_id) {
      spell_plan.column_of(id: prerequisite_id, lookups:)
      |> result.map(fn(loaded) { #(prerequisite_id, loaded) })
    })
    |> result.map_error(PrerequisiteNotLoaded),
  )
  use anim_prerequisites <- result.try(
    list.try_fold(
      list.flatten([
        anim_prerequisite_ids(tables:),
        item_prerequisite_ids(tables:),
        harvest_prerequisite_ids(tables:),
      ])
        |> list.unique,
      [],
      fn(loaded, prerequisite_id) {
        case prerequisite.load(id: PrerequisiteId(prerequisite_id), lookups:) {
          Ok(held) -> Ok([#(prerequisite_id, held), ..loaded])
          // The client fails a prerequisite it has no row for (`Prerequisite.flags`), so
          // such a link is closed; the tables name rows they lack (see `Activations`).
          Error(prerequisite.NoPrerequisiteRow(..)) -> Ok(loaded)
          Error(error) -> Error(LinkOrItemPrerequisiteNotLoaded(error:))
        }
      },
    ),
  )
  let sources = spell_plan.sources_of(tables:)
  let spell_ids = set.to_list(activated_spell_ids(tables:, sources:))
  let of_a_use = spells_a_use_casts(tables:)
  Ok(Activations(
    prerequisites: list.filter_map(prerequisites, fn(entry) {
      option.to_result(entry.1, Nil)
      |> result.map(fn(loaded) { #(entry.0, loaded) })
    })
      |> list.append(anim_prerequisites)
      |> dict.from_list,
    spells: list.map(spell_ids, fn(spell4_id) {
      #(
        spell4_id,
        planned(
          tables:,
          sources:,
          spell4_id:,
          item_only: !set.contains(of_a_use, spell4_id),
        ),
      )
    })
      |> dict.from_list,
    default_spell:,
    bind_spell:,
    craft_spell:,
    bind_points: bind_points_of(tables:),
    recalls:,
    transport:,
  ))
}

/// The BindPoint row each Creature2 with a bindPointId names, by Creature2 id; a creature whose
/// id has no row is left out.
fn bind_points_of(tables tables: table_store.Tables) -> Dict(Int, BindPoint) {
  list.filter_map(creature2.all(tables), fn(row) {
    bind_point.get(tables:, id: BindPointId(row.bind_point_id))
    |> result.map(fn(point) { #(row.id, point) })
  })
  |> dict.from_list
}

/// The spells an activate cast can name: the spells a creature's use casts
/// (`spells_a_use_casts`) and the spells an item casts when used that hold an Activate or a
/// QuestAdvanceObjective row (`item_spell_ids`). These are the spells `planned_rows` reads
/// and whose despawn rows past the caster the activate cast reads (`despawn_reading`).
pub fn activated_spell_ids(
  tables tables: table_store.Tables,
  sources sources: spell_plan.Sources,
) -> Set(Int) {
  set.union(
    spells_a_use_casts(tables:),
    set.from_list(item_spell_ids(tables:, sources:)),
  )
}

/// The spells the use of a creature casts: the default spell, the bind spell and the craft
/// spell (when the tables hold their GameFormula rows), the two rapid transport spells
/// (`rapid_transport`), the recall spells (`recall_spells.spell_ids`) and the spells in a
/// creature's activate columns. A creature's use is a use whatever its spell holds, which an
/// item's cast is only when the spell holds an Activate row (`planned_rows`).
fn spells_a_use_casts(tables tables: table_store.Tables) -> Set(Int) {
  let default_spell =
    game_formula.get(tables:, id: GameFormulaId(default_spell_formula))
    |> result.map(fn(row) { row.dataint0 })
    |> result.unwrap(0)
  let bind_spell =
    game_formula.get(tables:, id: GameFormulaId(bind_spell_formula))
    |> result.map(fn(row) { row.dataint0 })
    |> result.unwrap(0)
  let craft_spell =
    game_formula.get(tables:, id: GameFormulaId(craft_spell_formula))
    |> result.map(fn(row) { row.dataint0 })
    |> result.unwrap(0)
  let transport =
    rapid_transport.spells_of(tables:)
    |> result.map(fn(spells) { [spells.plain, spells.token] })
    |> result.unwrap([])
  [
    default_spell,
    bind_spell,
    craft_spell,
    ..list.flatten([
      transport,
      recall_spells.spell_ids(tables:),
      list.flat_map(creature2.all(tables), fn(row) {
        list.map(creature_of(row:).columns, fn(column) { column.spell4_id })
      }),
    ])
  ]
  |> list.filter(fn(spell4_id) { spell4_id != 0 })
  |> set.from_list
}

/// The spells an item casts when used (ItemSpecial.spell4IdOnActivate) that have an
/// Activate or a QuestAdvanceObjective effect: an item's use counts an objective through the
/// first and a cast advances one through the second, and the other item spells are the cast
/// rule's to refuse as unbuilt.
fn item_spell_ids(
  tables tables: table_store.Tables,
  sources sources: spell_plan.Sources,
) -> List(Int) {
  item_property.spells_on_activate(tables:)
  |> list.filter(fn(spell4_id) {
    list.any(spell_plan.effects_of(sources:, spell4_id:), fn(effect) {
      let kind = effect_kind.kind_of(effect_type: effect.effect_type)
      kind == effect_kind.Activate || kind == effect_kind.QuestAdvance
    })
  })
}

/// The ids of the Prerequisite rows the creatures' link columns name
/// (`Creature2.prerequisiteIdAnimState`).
fn anim_prerequisite_ids(tables tables: table_store.Tables) -> List(Int) {
  creature2.all(tables)
  |> list.map(fn(row) { row.prerequisite_id_anim_state })
  |> list.filter(fn(prerequisite_id) { prerequisite_id != 0 })
  |> list.unique
}

/// The prerequisites a gatherer must meet, one for each kind of harvest node that names one.
fn harvest_prerequisite_ids(tables tables: table_store.Tables) -> List(Int) {
  tradeskill_harvesting_info.all(tables)
  |> list.map(fn(row) { row.prerequisite_id })
  |> list.filter(fn(prerequisite_id) { prerequisite_id != 0 })
}

/// The ids of the Prerequisite rows the items name (`Item2.prerequisiteId`), which UseItem
/// evaluates before it starts the item's cast (`0x1403998e0`), and the one the server evaluates
/// for the licence of a rented mount (`mount_rental.no_licence_runs`).
fn item_prerequisite_ids(tables tables: table_store.Tables) -> List(Int) {
  item2.all(tables)
  |> list.map(fn(row) { row.prerequisite_id })
  |> list.prepend(mount_rental.no_licence_runs)
  |> list.filter(fn(prerequisite_id) { prerequisite_id != 0 })
  |> list.unique
}

fn planned(
  tables tables: table_store.Tables,
  sources sources: spell_plan.Sources,
  spell4_id spell4_id: Int,
  item_only item_only: Bool,
) -> Planned {
  case spell4.get(tables:, id: Spell4Id(spell4_id)) {
    Error(Nil) -> NoSpell4Row
    Ok(row) ->
      case spell_plan.spell_alone(tables:, sources:, spell4_id:, chain: []) {
        Error(error) -> CannotBePlanned(why: spell_plan.describe(error:))
        Ok(spell) ->
          case
            unread_target_bits(
              tables:,
              conditions_id: row.spell4_conditions_id_target,
            )
          {
            Some(#(mask, unread)) ->
              CannotBePlanned(
                why: "the spell "
                <> int.to_string(spell4_id)
                <> " tests the bits "
                <> int.to_string(unread)
                <> " of its target conditions row "
                <> int.to_string(row.spell4_conditions_id_target)
                <> " (mask "
                <> int.to_string(mask)
                <> "), which the activate cast does not read",
              )
            None ->
              planned_rows(
                tables:,
                spell:,
                sources:,
                spell4_id:,
                row:,
                item_only:,
              )
          }
      }
  }
}

/// What the activate cast does not check of a target, strike or pick.
pub fn gaps() -> List(gap.Entry) {
  [
    "An activate cast does not test the target's crowd-control state, fight state or creature word 0x1e4 against the Spell4Conditions mask of its spell, and passes bit 5 of the mask without testing it, because the meaning of the unit word 0xc4 that bit reads is not decoded.",
    "An activate cast strikes no unit: of the effects the strike would apply to the target or an area it puts only a Fluff or Scale row aimed at the primary target, behind no target apply prerequisite, on the unit it uses. It leaves out, with one log line for the spell, every other such row aimed at the used unit alone behind no target apply prerequisite (a Proxy, ForcedMove, CrowdControlState, SpellForceRemove or property row, or a Damage row that does not destroy the unit), so the unit is used and that effect does not happen; a spell with such a row that also reaches the area or the caster, or holds a target apply prerequisite, is refused, except the kinds the entries on dropped, despawn and quest-advance effects name. A left-out Proxy row is judged by its own aim, so what its spell does to the area or the caster is lost with it: the explosion of the spells 33213, 34728 and 35706, and the teleport of 71989, whose panel (Creature2 62252) counts a use and moves nobody.",
    "An activate cast reads damage on the used unit alone, behind no apply prerequisite, with no tick, whose shares of the target's maximum health add up to all of it, as the death of that creature after the row's delay counted from the go. It pays as any kill does (experience, money, listed loot, guild influence and challenge counts) every player whose press went off before the death, and no record shows that. It applies no mitigation or deflection, and neither a guard nor a state that blocks hostile effects stops the death: a guess. The explosion on screen is not proven, since no row of the spell shows one: the client plays the model's death animation, if it has one. A use that releases the creature at the go (creatures 24444 and 55048) takes it off the field before its death. An item's cast of a spell with an Activate row does the same to the creature it names, and one with none leaves the death out with a log line. It destroys no static object.",
    "A use of a quest object that counts for the player's objective releases the object at the go, so the Fluff or Scale row its spell puts on it shows for no time: spell 31873 on creature 26259 of quest 5891 has a Fluff row of 5,000 ms, and its 0x7f4, 0x7fe and 0x355 go out together.",
    "The node an activate cast puts on the unit it uses carries no life of the creature, so the creature is not told of it: a player who comes into sight of the unit while the caster is out of that player's sight is not shown its Fluff or Scale row (spell 56996 puts one of 300,000 ms on creature 37515), and a stack group that holds one set for all casters counts only the presser's own casts there.",
    "An activate cast drops a Heal, RavelSignal or UnitStateSet effect aimed at the target or an area, the last two with one log line for the spell, so a spell with such an effect stays usable without it.",
    "An activate cast reads a DespawnUnit row aimed past the caster with no dataBits and no apply prerequisite as the removal of the unit the player used, after the row's delay counted from the go, a guess since no reader of the client settles it; the unit returns at its creature kind's respawn time, also a guess. It leaves out a row with a dataBits00 or dataBits01 or an apply prerequisite, and a row of a spell only an item casts that holds no Activate row, since an item's cast of it is no use of a creature, with one log line for the spell; it reads no row of a spell whose plan is refused; and it removes no static object, because the map holds no pending state for an object that returns.",
    "An activate cast of a QuestAdvanceObjective effect aimed at the primary target alone advances nothing, because the unit the cast names is not the caster.",
    "The client's per-unit vertical offset of an activate cast is not modelled.",
    "The creature words 0x6c and 0x148, which make the client pick no spell for a creature, are not read.",
  ]
  |> list.map(fn(missing) { gap.Entry(area: "Casting", missing:) })
}

/// The mask of a Spell4Conditions row of a target and its bits that the activate cast
/// does not read (`spell_plan.target_mask_read`), when it has any.
///
/// The client also tests the unit's crowd-control state, its fight state and the
/// creature word 0x1e4 against such a row, and the meaning of the unit word 0xc4 that
/// bit 5 tests is not decoded, so bit 5 passes; no activate spell of the tables
/// tests a bit outside the ones read, so the spell that does is not planned.
fn unread_target_bits(
  tables tables: table_store.Tables,
  conditions_id conditions_id: Int,
) -> Option(#(Int, Int)) {
  case conditions_id {
    0 -> None
    id ->
      case spell4_conditions.get(tables:, id: Spell4ConditionsId(id)) {
        Error(Nil) -> None
        Ok(row) ->
          case
            int.bitwise_and(
              row.condition_mask,
              int.bitwise_not(spell_plan.target_mask_read),
            )
          {
            0 -> None
            unread -> Some(#(row.condition_mask, unread))
          }
      }
  }
}

fn planned_rows(
  tables tables: table_store.Tables,
  spell spell: Spell,
  sources sources: spell_plan.Sources,
  spell4_id spell4_id: Int,
  row row: spell4.Spell4,
  item_only item_only: Bool,
) -> Planned {
  case activate_rows_of(sources:, spell4_id:) {
    Error(AimedAtTarget(effect_id:)) ->
      CannotBePlanned(
        why: "the effect "
        <> int.to_string(effect_id)
        <> " of the spell "
        <> int.to_string(spell4_id)
        <> " aims at the target or an area, and the activate cast strikes no one",
      )
    Ok(ActivateRows(effects:, despawns:, destroying:, dropped:)) -> {
      // A spell only an item casts is no use of a creature without an Activate row
      // (`cast.makes_a_use`), so the cast tells no end of the unit it names.
      let #(despawns, dropped) = case item_only && effects == [] {
        True -> #([], without_a_use(dropped:, despawns:))
        False -> #(despawns, dropped)
      }
      Planned(
        spell: spell_plan.Spell(
          ..spell,
          effects: list.filter(spell.effects, fn(effect) {
            !list.contains(destroying, effect.effect_id)
            && !list.any(dropped.left_out, fn(row) {
              row.effect_id == effect.effect_id
            })
          }),
        ),
        effects:,
        despawns:,
        dropped:,
        limits: spell_plan.limits_of(row:),
        cast_group_id: case
          spell4_base.get(tables:, id: spell4.spell4_base_id_base_spell(row))
        {
          Ok(base) -> base.target_group_id_cast_group
          Error(Nil) -> 0
        },
      )
    }
  }
}

/// What an item's cast that is no use of a creature drops of the rows that end the unit it
/// names: its removals among the DespawnUnit rows, its death among the rows left out.
fn without_a_use(
  dropped dropped: Dropped,
  despawns despawns: List(UsedUnitDespawn),
) -> Dropped {
  let #(removals, deaths) =
    list.partition(despawns, fn(read) { read.end == Leaves })
  let not_ended = fn(reads: List(UsedUnitDespawn), ended: String) {
    list.map(reads, fn(read) {
      LeftOut(
        effect_id: read.effect_id,
        why: "an item's cast of a spell with no Activate row is no use of a creature, so the unit it names is not "
          <> ended,
      )
    })
  }
  Dropped(
    ..dropped,
    despawns: list.append(dropped.despawns, not_ended(removals, "removed")),
    left_out: list.append(dropped.left_out, not_ended(deaths, "destroyed")),
  )
}

/// An effect of an activate spell that the strike would apply and that the cast may not
/// leave out: it reaches an area or the caster too, or holds a target apply prerequisite.
type AimedAtTarget {
  AimedAtTarget(effect_id: Int)
}

/// What an activate spell's rows leave for the activate cast.
type ActivateRows {
  ActivateRows(
    effects: List(ActivateEffect),
    despawns: List(UsedUnitDespawn),
    /// The damage rows that destroy the used unit, which the go does not apply as a
    /// strike's damage.
    destroying: List(Spell4EffectsId),
    dropped: Dropped,
  )
}

/// The rows of an activate spell that the activate cast drops, aimed at the target or an
/// area, in row order: RavelSignal rows, which start a script the server does not have,
/// DespawnUnit rows, which remove a creature the activate cast has no strike to name, and
/// UnitStateSet rows, which hold a state on a creature the same way (`activate_rows_of`);
/// and the rows left out: those named by their ids, whatever they aim at (`left_out_rows`),
/// then those on the used unit that the cast cannot apply (`unapplied_row`).
pub type Dropped {
  Dropped(
    signals: List(Spell4EffectsId),
    despawns: List(LeftOut),
    unit_states: List(Spell4EffectsId),
    left_out: List(LeftOut),
  )
}

/// A row of an activate spell that the activate cast leaves out, with the reason in plain
/// words.
pub type LeftOut {
  LeftOut(effect_id: Spell4EffectsId, why: String)
}

/// The rows the activate cast leaves out by their ids: a spell's plan holds none of them in
/// its effects, so no go applies them, and the cast and the coverage run name each.
/// Spell4Effects 22123 is the bind spell's second row (Spell4 8566, `spell4.8566`): a
/// UnitPropertyModifier of the caster that lasts 2600 ms, of which no reader of the client
/// settles what its dataBits01 2 and its zero value do, so a stop of the caster for 2600 ms,
/// which the property's name suggests, is a guess the cast does not act on.
pub const left_out_rows: List(LeftOut) = [
  LeftOut(
    effect_id: Spell4EffectsId(22_123),
    why: "a UnitPropertyModifier of the caster for 2600 ms whose dataBits01 2 and zero value no reader of the client settles, so the cast does not guess a stop of the caster from the property's name",
  ),
]

/// The reason the activate cast leaves the row out, when it is one of `left_out_rows`.
fn left_out_of(effect_id effect_id: Int) -> Result(LeftOut, Nil) {
  list.find(left_out_rows, fn(row) { row.effect_id.value == effect_id })
}

/// Whether a row's effect reaches a unit past the caster: its aim names the primary target or
/// the area, or its flags are one no aim reads (which a row of a kind the plan reads then
/// refuses itself).
fn reaches_past_caster(effect effect: Spell4Effects) -> Bool {
  case spell_plan.aim_of(target_flags: effect.target_flags) {
    Ok(aim) -> spell_plan.reaches_past_caster(aim:)
    Error(Nil) -> True
  }
}

/// The Activate rows of the spell and the rows it drops, or the first effect that reaches an
/// area, or the used unit behind a target apply prerequisite, and that the strike would apply.
///
/// The activate cast carries out the caster's effects, the Activate rows, the looks it
/// puts on the used unit (`shows_on_the_used_unit`) and the damage that destroys that unit
/// (`destroyed_by`), and strikes no unit, so it cannot apply any other effect past the caster
/// (`lost_by_the_cast`). An effect is one the strike
/// applies when `effect_kind.is_row_read` holds for its type and aim: the strike starts a
/// Proxy's spell at each struck unit, for one. A row of a type no rule reads is dropped by
/// every cast. Such a row on the used unit alone is left out with its reason, a choice of
/// this server: the client counts the use of the unit for the player's objective whatever
/// the row would do to it, so refusing the spell would make the object unusable. Any other
/// such row refuses the spell, since it would lose an effect on units the player sees struck.
///
/// A row is judged by its own aim, not by what a Proxy's spell does. A left-out Proxy on
/// the used unit can start a spell whose rows reach the area or the caster, and they are
/// lost with it: the explosion that 33213, 34728 and 35706 start (through 33240, 34729 and
/// 35705, Damage, ForcedMove and control rows of targetFlags 4), and the teleport of 71989
/// (its Proxy 184889 starts Spell4 71988), whose panel, Creature2 62252, then counts a use
/// and moves nobody.
///
/// A QuestAdvanceObjective row aimed at the target does not refuse the spell either: the
/// plan keeps it, and the go applies it by `spell_plan.lands_on_the_caster`
/// (genesis_prime/unit/cast/cast `quest_advances_armed`), so a row aimed at the primary target alone,
/// which is the unit the activate cast names and not the caster, advances nothing (a guess:
/// `Spell4Effects.targetFlags` has no reader). Such a spell (40061, rows 88719 and 88720)
/// activates as before.
///
/// A Heal row aimed at the target or an area does not refuse the spell either, and the
/// activate cast drops it: the server restores only the caster's own vitals, so a heal
/// aimed at a creature lands nothing in any cast (`cast_heal.healed_on`), and the activate
/// cast strikes no one. Six activate spells of the tables hold one (Spell4 34519, 39299,
/// 39536, 54204, 66484 and 66599); refusing them would make a creature's use, which a
/// quest objective counts, unreachable.
///
/// A RavelSignal row aimed at the target does not refuse the spell, and the activate cast
/// drops it: the row starts a script on the server (`Spell4Effects.effectType.81`), and
/// the server has no script to start;
/// the client holds no script for it, so what it shows is not lost. The tutorial mine's
/// activate spell 85452 holds two such rows. They are returned, and the cast logs them
/// once when it drops them (`cast.activation_started`).
///
/// A UnitStateSet row aimed at the target or an area is dropped the same way, since the
/// activate cast strikes no creature to hold the state: no client row of the type sits in an
/// activated spell, so no activation of the client's data is affected.
///
/// A DespawnUnit row aimed at the target or an area does not refuse the spell: the activate
/// cast strikes no unit, so the row removes the unit the player used (`despawn_reading`), and
/// a row that cannot be read that way is left out and logged once per spell when the cast
/// starts (`cast.activation_started`). Refusing the spell would make a quest object that
/// activates unusable.
fn activate_rows_of(
  sources sources: spell_plan.Sources,
  spell4_id spell4_id: Int,
) -> Result(ActivateRows, AimedAtTarget) {
  let #(left_out, rows) =
    spell_plan.effects_of(sources:, spell4_id:)
    |> list.partition(fn(effect) {
      result.is_ok(left_out_of(effect_id: effect.id))
    })
  let #(activates, others) =
    list.partition(rows, fn(effect) {
      effect_kind.kind_of(effect_type: effect.effect_type)
      == effect_kind.Activate
    })
  let #(signals, others) =
    list.partition(others, fn(effect) {
      reaches_past_caster(effect:)
      && effect_kind.kind_of(effect_type: effect.effect_type)
      == effect_kind.RavelSignal
    })
  let #(despawns, others) = list.partition(others, despawns_past_caster)
  let #(unit_states, others) = list.partition(others, drops_unit_state)
  let #(read_despawns, despawns_left_out) =
    list.map(despawns, fn(effect) { despawn_reading(effect:) })
    |> result.partition
  let #(death, destroying) = destroyed_by(effects: others)
  let others =
    list.filter(others, fn(effect) {
      !list.contains(destroying, Spell4EffectsId(effect.id))
    })
  let #(unapplied, refusing) =
    list.filter(others, fn(effect) { lost_by_the_cast(effect:) })
    |> list.partition(fn(effect) { is_only_on_the_used_unit(effect:) })
  case refusing {
    [effect, ..] -> Error(AimedAtTarget(effect_id: effect.id))
    [] ->
      Ok(ActivateRows(
        effects: list.map(activates, fn(effect) {
          ActivateEffect(
            effect_id: Spell4EffectsId(effect.id),
            delay_ms: effect.delay_time,
            phase_flags: effect.phase_flags,
          )
        }),
        despawns: list.append(read_despawns, option.values([death])),
        destroying:,
        dropped: Dropped(
          signals: list.map(signals, fn(effect) { Spell4EffectsId(effect.id) }),
          despawns: despawns_left_out,
          unit_states: list.map(unit_states, fn(effect) {
            Spell4EffectsId(effect.id)
          }),
          left_out: list.append(
            list.filter_map(left_out, fn(effect) {
              left_out_of(effect_id: effect.id)
            }),
            list.map(unapplied, fn(effect) { unapplied_row(effect:) }),
          ),
        ),
      ))
  }
}

/// Whether the row holds an effect on a unit past the caster that the strike would apply
/// and the activate cast, striking no one, does not: not a heal or a quest advance, which
/// land nothing from this cast, and not a look the go puts on the used unit.
fn lost_by_the_cast(effect effect: Spell4Effects) -> Bool {
  reaches_past_caster(effect:)
  && !is_heal(effect_type: effect.effect_type)
  && !is_quest_advance(effect_type: effect.effect_type)
  && !shows_on_the_used_unit(effect:)
  && effect_kind.is_row_read(
    effect_type: effect.effect_type,
    target_flags: effect.target_flags,
  )
}

/// Whether the row aims at the used unit alone and behind no target apply prerequisite. The
/// cast leaves such a row out and the use of the unit stands; one that also reaches the area
/// or the caster, or that the client applies only to some targets, refuses the spell.
fn is_only_on_the_used_unit(effect effect: Spell4Effects) -> Bool {
  spell_plan.aim_of(target_flags: effect.target_flags)
  == Ok(spell_plan.AimsAtPrimaryTarget)
  && effect.prerequisite_id_target_apply == 0
}

/// A row on the used unit as the cast leaves it out, with its reason.
fn unapplied_row(effect effect: Spell4Effects) -> LeftOut {
  LeftOut(
    effect_id: Spell4EffectsId(effect.id),
    why: "the row "
      <> int.to_string(effect.id)
      <> " (effectType "
      <> int.to_string(effect.effect_type)
      <> ") aims at the used unit, which the activate cast does not strike, so it is not applied"
      <> case
      effect_kind.kind_of(effect_type: effect.effect_type) == effect_kind.Proxy
    {
      True ->
        ", nor is anything the spell it starts does, to the area or the caster either"
      False -> ""
    },
  )
}

/// The death of the used unit that these rows make, and the rows that make it: the damage
/// rows that take a share of its maximum health (`share_taken`), when their shares add up to
/// all of it. The unit dies by the row whose share completes it, in the order of their delays.
fn destroyed_by(
  effects effects: List(Spell4Effects),
) -> #(Option(UsedUnitDespawn), List(Spell4EffectsId)) {
  let shares =
    list.sort(effects, fn(a, b) { int.compare(a.delay_time, b.delay_time) })
    |> list.filter_map(fn(effect) {
      share_taken(effect:)
      |> result.map(fn(share) { #(effect, share) })
    })
  let completed =
    list.try_fold(shares, 0.0, fn(taken, one) {
      let taken = taken +. one.1
      case taken >=. 1.0 {
        True -> Error(one.0)
        False -> Ok(taken)
      }
    })
  case completed {
    Ok(_) -> #(None, [])
    Error(last) -> #(
      Some(UsedUnitDespawn(
        effect_id: Spell4EffectsId(last.id),
        delay_ms: last.delay_time,
        end: Dies,
      )),
      list.map(shares, fn(one) { Spell4EffectsId(one.0.id) }),
    )
  }
}

/// The share of its target's maximum health a damage row takes from the used unit: the row's
/// multiplier times each parameter that names that health (`damage.formula_of`). A flat base
/// only adds to it. An error for a row with no such share, or one that is not damage on the
/// used unit alone, behind no apply prerequisite, at once. Mitigation and deflection are not
/// applied.
fn share_taken(effect effect: Spell4Effects) -> Result(Float, Nil) {
  let damages_it_once =
    effect_kind.kind_of(effect_type: effect.effect_type) == effect_kind.Damage
    && is_only_on_the_used_unit(effect:)
    && effect.prerequisite_id_caster_apply == 0
    && effect.tick_time == 0
  use <- bool.guard(when: !damages_it_once, return: Error(Nil))
  use formula <- result.try(damage.formula_of(effect:))
  let share =
    list.filter(formula.parameters, fn(parameter) {
      damage.parameter_kind(parameter.kind)
      == damage.Vital(unit: damage.TheTarget, vital: damage.MaximumHealth)
    })
    |> list.fold(0.0, fn(sum, parameter) {
      sum +. parameter.value *. formula.multiplier
    })
  case share >. 0.0 {
    True -> Ok(share)
    False -> Error(Nil)
  }
}

/// Whether the row is a look the go puts on the unit the player used: a Fluff
/// (`Spell4Effects.effectType.17`) or Scale (`Spell4Effects.effectType.18`) row aimed at
/// the primary target, with or without the caster, behind no target apply prerequisite.
/// The plan keeps it, and the go lists it on that unit and gives the unit its node as for
/// any primary target (genesis_prime/unit/cast/cast `aimed_at`). A row behind a target
/// apply prerequisite cannot be judged for a unit the cast does not strike.
fn shows_on_the_used_unit(effect effect: Spell4Effects) -> Bool {
  let kind = effect_kind.kind_of(effect_type: effect.effect_type)
  let looks = kind == effect_kind.Fluff || kind == effect_kind.Scale
  let on_the_used_unit = case
    spell_plan.aim_of(target_flags: effect.target_flags)
  {
    Ok(aim) ->
      spell_plan.reaches_primary_target(aim:) && !spell_plan.reaches_area(aim:)
    Error(Nil) -> False
  }
  looks && on_the_used_unit && effect.prerequisite_id_target_apply == 0
}

/// A DespawnUnit row (`Spell4Effects.effectType.97`) of an activate spell as the removal of the
/// unit the player used, or the row left out with its reason.
///
/// A row that reaches a unit past the caster with no dataBits and no apply prerequisite is
/// read: the used unit leaves `delayTime` milliseconds after the go (Spell4 49908, the spell of
/// Creature2 45535, holds such a row with a delay of 900). The delay is counted from the go, a
/// guess, since the client has no reader of the type and learns a removal only from the
/// server's message. A row with a dataBits00 or dataBits01 is left out by its column, since no
/// code of the client reads either; a row with an apply prerequisite is left out, since the
/// activate cast checks none for the unit it names. A row aimed at the caster alone is left out
/// too: it removes the caster's own unit, which the caster's own cast decides.
pub fn despawn_reading(
  effect effect: Spell4Effects,
) -> Result(UsedUnitDespawn, LeftOut) {
  let effect_id = Spell4EffectsId(effect.id)
  case reaches_past_caster(effect:) {
    False ->
      Error(LeftOut(
        effect_id:,
        why: "the row is aimed at the caster alone, and the caster's own despawn is not the used unit's removal",
      ))
    True ->
      case effect.data_bits00, effect.data_bits01 {
        0, 0 ->
          case
            effect.prerequisite_id_caster_apply,
            effect.prerequisite_id_target_apply
          {
            0, 0 ->
              Ok(UsedUnitDespawn(
                effect_id:,
                delay_ms: effect.delay_time,
                end: Leaves,
              ))
            _, _ ->
              Error(LeftOut(
                effect_id:,
                why: "the row holds an apply prerequisite, which the activate cast does not check for the unit it names",
              ))
          }
        0, bits ->
          Error(LeftOut(
            effect_id:,
            why: "dataBits01 "
              <> int.to_string(bits)
              <> ", which no code of the client reads",
          ))
        bits, _ ->
          Error(LeftOut(
            effect_id:,
            why: "dataBits00 "
              <> int.to_string(bits)
              <> ", which no code of the client reads",
          ))
      }
  }
}

/// Whether this effect is a DespawnUnit row that reaches a unit past the caster, which the
/// activate cast reads (`despawn_reading`) in whatever spell a creature's activate column names.
pub fn despawns_past_caster(effect effect: Spell4Effects) -> Bool {
  effect_kind.kind_of(effect_type: effect.effect_type) == effect_kind.Despawn
  && reaches_past_caster(effect:)
}

/// Whether the activate cast reads this DespawnUnit row as the removal of the used unit: the
/// plan of its spell holds the row among its removals. A row of a spell the plan refuses, a row
/// `despawn_reading` leaves out and a row of a spell only an item casts with no Activate row
/// (`planned_rows`) are not read, since no cast of them tells a removal.
pub fn reads_despawn(
  activations activations: Activations,
  effect effect: Spell4Effects,
) -> Bool {
  case planned_of(activations:, spell4_id: effect.spell_id) {
    Ok(Planned(despawns:, ..)) ->
      list.any(despawns, fn(read) { read.effect_id.value == effect.id })
    Ok(NoSpell4Row) | Ok(CannotBePlanned(..)) | Error(Nil) -> False
  }
}

/// Whether the activate cast drops this effect of its spell: a UnitStateSet row that reaches a
/// unit past the caster. The activate cast strikes no creature, so there is none to hold the
/// state.
fn drops_unit_state(effect effect: Spell4Effects) -> Bool {
  effect_kind.kind_of(effect_type: effect.effect_type) == effect_kind.UnitState
  && reaches_past_caster(effect:)
}

/// Whether the effect type is a QuestAdvanceObjective: its row advances the caster's own
/// objective, so a row aimed past the caster stays in the plan and the go does not apply it
/// (`drops_quest_advance`).
fn is_quest_advance(effect_type effect_type: Int) -> Bool {
  effect_kind.kind_of(effect_type:) == effect_kind.QuestAdvance
}

/// Whether the activate cast advances nothing for this effect: a QuestAdvanceObjective row
/// that does not land on the caster when the primary target is the unit it activates
/// (`spell_plan.lands_on_the_caster`, the rule the cast's go applies), which is a row aimed
/// at the primary target alone.
pub fn drops_quest_advance(effect effect: Spell4Effects) -> Bool {
  is_quest_advance(effect_type: effect.effect_type)
  && !spell_plan.lands_on_the_caster(
    aim: spell_plan.own_row_aim_of(target_flags: effect.target_flags),
    primary_target_is_caster: False,
  )
}

/// Whether the effect type is a heal of health or of shield.
fn is_heal(effect_type effect_type: Int) -> Bool {
  let kind = effect_kind.kind_of(effect_type:)
  kind == effect_kind.Heal(vital: effect_kind.Health)
  || kind == effect_kind.Heal(vital: effect_kind.Shield)
}

/// The prerequisite check of the pick for one subject: a column's prerequisite, by id,
/// with the player as the first unit and the creature as the second. One the plans do
/// not hold is not read (type 0), which no column of the tables names, since the load
/// holds each column's prerequisite.
pub fn checker(
  activations activations: Activations,
  subject subject: prerequisite.Subject,
) -> fn(Int) -> prerequisite.Verdict {
  fn(prerequisite_id) {
    case dict.get(activations.prerequisites, prerequisite_id) {
      Ok(held) -> prerequisite.check(prerequisite: held, subject:)
      Error(Nil) -> prerequisite.NotRead(prerequisite_type: 0)
    }
  }
}

/// What the unit a right-click names is, as the player's connection knows it.
pub type Target {
  /// The unit is not in the player's picture.
  Unseen
  /// Another player's unit.
  AnotherPlayer
  /// A creature or static object the player can see: the id of its Creature2 row, its spawn, what
  /// the row says of its activate cast, the checklist index its 0x262 carried (the bit a
  /// type 94 condition of its activate pick reads), whether the player's quest log opens
  /// the creature's link to an objective, where it stands now (a creature that walks a
  /// path stands where its path puts it at the press), whether it lives, and why the
  /// client offers no use of it, if it does not.
  Usable(
    creature_id: Int,
    /// The spawn the unit stands at, which a use of it is remembered by
    /// (genesis_prime/character/quest/quest_log `used`).
    spawn_id: SpawnId,
    /// The Faction2 id the unit's 0x262 gave it, which a faction condition of a cast's
    /// TargetCast reads.
    faction_id: Int,
    creature: Creature,
    checklist_index: Int,
    link: Link,
    body: Body,
    alive: Bool,
    /// Whether the creature is in combat, which a cast's target conditions may test (bit 1
    /// of the target row's mask).
    in_combat: Bool,
    /// The crowd-control states the creature holds as the player's client was told, which
    /// the cast's target conditions refuse (Spell4CCConditions `ccStateMask`).
    held: List(CrowdControlState),
    /// The unit states the creature holds as the player's picture shows them, by number
    /// (genesis_prime/shared/spell/unit_state), which a hostile or beneficial press is refused for.
    unit_states: List(Int),
    withheld: Option(Withheld),
    /// Whether the creature is a harvest node the player may not gather, which refuses every
    /// cast of the player's at it (`0x140466b90`).
    barred: Bool,
  )
}

/// Why the client offers a unit no use of it (`PickInteractionKind`, `0x14047a060`): the
/// press is refused with result 100.
pub type Withheld {
  /// The unit is hostile to the player: the client skips the interaction kinds of a use.
  HostileToPlayer
  /// The unit is in combat: the client gives it no click at all.
  InCombat
}

/// Whether the player's quest log opens a creature's link to an objective, which the
/// client's offer of the creature's activation waits for (`0x14046c4d0`).
pub type Link {
  /// The creature has no quest animation column and no animation prerequisite: nothing
  /// holds its activation back.
  NoLink
  /// The creature's link is open: the client offers its activation.
  OpenLink
  /// The creature's link is closed: the client offers it nothing at all, and the server
  /// takes no activation of it.
  ClosedLink
  /// The creature's animation prerequisite has a condition of this PrerequisiteType that
  /// the server does not read, so the client's offer cannot be told: the server takes no
  /// activation of it.
  UnreadLink(prerequisite_type: Int)
}

/// The range of the client's use of a unit whose creature has no activate spell (0xb3):
/// the interaction entry of kind 39 holds range 0.0, which ClickInteraction replaces by
/// 5.0 (`0x14039d2c0`, `0x140c48c48`), tested edge to edge in three dimensions with no
/// height limit (`0x1403ebe80`).
pub const use_limits = Limits(min: 0.0, max: 5.0, vertical: -1.0)

/// Up to `max` between the bodies' edges, with no minimum and no height limit: the reach of
/// a clicked dungeon entrance's open dialog (genesis_prime/data/world/dungeon) and of a
/// portal's press (genesis_prime/shared/player/zone_exit).
pub fn reach_limits(max max: Float) -> Limits {
  Limits(min: 0.0, max:, vertical: -1.0)
}

/// A unit's body for the range test: where it stands (y is up) and its hit radius.
pub type Body {
  Body(place: Place, radius: Float)
}

/// How far the caster stands from the target.
pub type Range {
  Within
  /// Result 104.
  TooClose
  /// Result 105.
  TooFar
  /// Result 183.
  TooHigh
}

/// Whether `spell4_id` is one of the creature's four activate columns.
fn among_columns(
  creature creature: Creature,
  spell4_id spell4_id: Int,
) -> Bool {
  list.any(creature.columns, fn(column) { column.spell4_id == spell4_id })
}

/// The creature's own cast time for an activate cast of `spell4_id`: its
/// `activateSpellCastTime` for a spell among its columns, 0 (the spell's own castTime)
/// for any other, such as the default spell (`0x1407a1680`, `0x14054e340`).
pub fn cast_time_for(
  creature creature: Creature,
  spell4_id spell4_id: Int,
) -> Int {
  use <- bool.guard(when: !among_columns(creature:, spell4_id:), return: 0)
  creature.cast_time_ms
}

/// The limits the cast of `spell4_id` at the creature is held to: the creature's own for
/// a spell among its columns, the spell's for any other (`0x1403ad860`, `0x1403ad8f0`).
pub fn limits_for(
  creature creature: Creature,
  spell4_id spell4_id: Int,
  spell spell: Limits,
) -> Limits {
  use <- bool.guard(when: !among_columns(creature:, spell4_id:), return: spell)
  Limits(
    min: creature.min_range,
    max: case creature.max_range == 0.0 {
      True -> spell.max
      False -> creature.max_range
    },
    vertical: spell.vertical,
  )
}

/// The distance between two bodies: that between their places less both radii, never
/// below 0 (`0x1403b2240`).
fn gap(from from: Body, to to: Body) -> Float {
  float.max(
    creature_path.distance(from: from.place, to: to.place)
      -. from.radius
      -. to.radius,
    0.0,
  )
}

/// Whether the caster stands where `limits` allow its activate cast at the target, as
/// the client tests it before it sends the cast (`0x1403b2240`): the minimum, then the
/// maximum, then the height.
pub fn range_of(
  limits limits: Limits,
  caster caster: Body,
  target target: Body,
) -> Range {
  let gap = gap(from: caster, to: target)
  let height =
    float.absolute_value(
      start_place.y(target.place) -. start_place.y(caster.place),
    )
    -. caster.radius
    -. target.radius
  case
    gap <. limits.min,
    gap >. limits.max,
    limits.vertical >. -1.0 && height >. limits.vertical
  {
    True, _, _ -> TooClose
    False, True, _ -> TooFar
    False, False, True -> TooHigh
    False, False, False -> Within
  }
}

/// The plan of the spell, or `Error(Nil)` for one the plans do not hold.
pub fn planned_of(
  activations activations: Activations,
  spell4_id spell4_id: Int,
) -> Result(Planned, Nil) {
  dict.get(activations.spells, spell4_id)
}
