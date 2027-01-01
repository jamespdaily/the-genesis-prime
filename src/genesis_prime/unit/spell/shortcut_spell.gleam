//// The spells of the cast-a-spell objectives (`QuestObjective.type.11`) and the spells an item
//// casts on its user: the button the client shows for an open objective and the plan the
//// server casts when it is pressed or the item is used.
////
//// ```
//// each type 11 objective's data ─▶ Spell4 row ─▶ Spell4Base ─▶ Spell4TargetMechanics.targetType
////   a Caster kind (0, 2, 6, 7) ─▶ Planned(spell)    the press casts it on the caster
////   any other kind             ─▶ Aimed(spell, ..) the press names a unit, which its cast group,
////                                                 valid targets and conditions judge
////   no Spell4 row              ─▶ NoSpell4Row      the client refuses the press (22)
////   a tree that cannot plan    ─▶ CannotBePlanned
//// ```
////
//// - **The target** of a shortcut cast is the caster for targetType 0, 2, 6 and 7, and the
////   player's target for 1, 3, 5 and 8 (`0x14055bdc0`, fact `opcode.0x9d`).
//// - **A tool's spell**, the spell of a type 5 objective that may ask for a use of a tool (the
////   spells `derivation` is given), is planned with the objectives' spells, so the press of its
////   button is judged as a cast of an objective's spell is; `press_target` says whether its
////   plan takes a unit or is cast on the caster.
//// - **The plans** are built once when the tables load, as `spell_plan.spell_alone` plans a
////   spell that no ability roots.
//// - **An item's spell** (ItemSpecial.spell4IdOnActivate) of a Caster kind is planned with the
////   objectives' spells, and an item's use plays it only when every row of its tree is
////   played (`effect_row_read.first_unplayed`) and its plan holds; else the use is refused,
////   with the reason in `item_refusals`. An item's spell of any other kind stays with the
////   creature's activate cast (genesis_prime/shared/spell/activate). The load builds the areas
////   of the trees of those that are played (`played_item_spells`), after the plans here.
//// - **A gathering tool's spell** is the item spell of an item of a tool-slot type that damages
////   (`Spell4.harvest_tools`). It is aimed at the node the press names (`PlayedAtAUnit`,
////   genesis_prime/unit/cast/tool_press), and its areas are built with the other played ones.
//// - **The pet bar's placed spell**, the spell a command bar slot puts on the ground
////   (`summoned_unit.placed_spells`, Go To Location), is planned with the objectives' spells.
//// - **A recipe item** teaches the TradeskillSchematic2 recipes its own spell's GiveSchematic
////   rows name (`ItemGives.recipes`, `PlayedOnUser.gives`): the press carries them, no go applies them,
////   so the plan leaves the row unread and the refusal leaves it out. Only the item entry has
////   them, so an objective's cast of the same spell, and a GiveSchematic row of a child spell, stay
////   unread with their reason. The recipe's learner is the caster: every item spell here takes the
////   caster (`takes_caster`), and the client has no reader of a GiveSchematic row's targetFlags
////   (the server's guess).
//// - **An unlock item** opens the action sets its own spell's UnlockActionBar rows name
////   (`ItemGives.action_sets`), carried by the press and left out of the refusal
////   as a recipe item's rows are. A set number above 3 opens nothing, and its row stays unread.
////   Its spell is castMethod 9 (Transactional). The client starts an item's cast by
////   `0x140398cc0` and `0x1403988d0`, whose records name no castMethod branch, so the server
////   casts it as a Normal one. Every other castMethod 9 spell stays unbuilt and is refused.
//// - **A mount item** gives the mounts its own spell's UnlockMount rows name
////   (`ItemGives.collected`), when the row has no duration and the server plans the mount's
////   ride (`spell_plan.plans_mount`). Any other such row stays unread, so its item is refused.
//// - **A vanity pet item** gives the pets its UnlockVanityPet rows name in the same list, when
////   the server plans the pet (`spell_plan.plans_pet`).
//// - **A riding licence item** gives the licence its own spell's AddSpell row names, in the
////   same list (`ItemGives.collected`, `spell_plan.licence_speed`); any other AddSpell row
////   stays unread.

import genesis_prime/data/kind/objective_kind
import genesis_prime/data/table/id.{
  Item2TypeId, ItemSpecialId, Spell4ConditionsId, Spell4Id,
  TradeskillSchematic2Id,
}
import genesis_prime/data/table/item2
import genesis_prime/data/table/item2_type
import genesis_prime/data/table/item_special
import genesis_prime/data/table/loader/store as table_store
import genesis_prime/data/table/quest_objective
import genesis_prime/data/table/spell4
import genesis_prime/data/table/spell4_base
import genesis_prime/data/table/spell4_conditions
import genesis_prime/data/table/spell4_effects
import genesis_prime/data/table/spell4_target_mechanics
import genesis_prime/data/table/tradeskill_schematic2
import genesis_prime/platform/store/item_gives.{type ItemGives, ItemGives}
import genesis_prime/shared/item/item_property
import genesis_prime/shared/spell/effect_kind
import genesis_prime/shared/spell/spell_plan.{type Spell}
import genesis_prime/shared/spell/target_mechanic
import genesis_prime/unit/spell/effect_row_read
import genesis_prime/unit/summon/summoned_unit
import gleam/bool
import gleam/dict.{type Dict}
import gleam/int
import gleam/list
import gleam/option.{None, Some}
import gleam/order
import gleam/result
import gleam/set

/// What the plans hold of an objective's spell.
pub type Planned {
  /// A spell aimed at the caster, with its plan.
  Planned(spell: Spell)
  /// A spell that takes a unit the press names, with its plan and what the client tests
  /// of the unit before it sends the press.
  Aimed(spell: Spell, aim: Aim)
  /// The Spell4 table has no row for the spell: the client refuses its press (22).
  NoSpell4Row
  /// The spell's tree cannot be planned: the reason in words.
  CannotBePlanned(why: String)
}

/// The plans of the spells the cast-a-spell objectives name and the Caster-kind spells items
/// cast, by Spell4 id.
pub type Shortcuts {
  Shortcuts(
    spells: Dict(Int, Planned),
    /// For a Caster-kind spell an item casts, the reason an item's use of it is refused, in
    /// words: its plan cannot be built, or the first row of its tree no item's cast plays.
    /// A spell with no entry is played, or not an item's to play.
    item_refusals: Dict(Int, String),
    /// For an item's spell, what the item's use gives, by the rows of its own, in orderIndex
    /// order: the recipes its type 38 rows name, the action sets its UnlockActionBar rows name
    /// and the spells the player keeps that its UnlockMount, UnlockVanityPet and AddSpell rows
    /// name. Built
    /// from the items' spells alone, so an objective's cast of the same spell gives nothing.
    giving: Dict(Int, ItemGives),
    /// The gathering tools' spells.
    gathering: set.Set(Int),
  )
}

/// What an item's use of its spell comes to.
pub type ItemSpell {
  /// The spell is cast on the user and every row of it is played; `gives` is what its use
  /// gives beside that.
  PlayedOnUser(spell: Spell, gives: ItemGives)
  /// The spell is cast on the user and the server does not play it: the reason in words.
  NotBuilt(why: String)
  /// The spell is a gathering tool's: it is cast at the unit the press names.
  PlayedAtAUnit(spell: Spell)
  /// The spell is cast at a unit or a place: the creature's activate cast has it.
  OnAUnit
}

const shortcuts_key: table_store.DerivedKey(Shortcuts) =
  table_store.DerivedKey("Shortcuts")

/// The shortcuts as a value the tables' load builds once, under the tables' key
/// (genesis_prime/data/table/loader/store `derived`), after the ability trees. `tool_spells`
/// gives the spells of the type 5 objectives that may be tools, which the quest rules know and
/// this module does not.
pub fn derivation(
  tool_spells tool_spells: fn(table_store.Tables) -> List(Int),
) -> table_store.Derivation {
  table_store.derivation(key: shortcuts_key, build: fn(tables) {
    Ok(build(tables:, tool_spells:))
  })
}

/// The shortcuts the tables' load built.
pub fn shortcuts(tables tables: table_store.Tables) -> Shortcuts {
  table_store.derived(tables:, key: shortcuts_key)
}

/// The plan of a spell an objective names, or none when no objective names it.
pub fn planned_of(
  shortcuts shortcuts: Shortcuts,
  spell4_id spell4_id: Int,
) -> Result(Planned, Nil) {
  dict.get(shortcuts.spells, spell4_id)
}

/// What an item's use of the spell comes to: refused when `item_refusals` holds a reason,
/// else played when the spell is planned for its user, else the creature's activate cast's.
pub fn item_spell_of(
  shortcuts shortcuts: Shortcuts,
  spell4_id spell4_id: Int,
) -> ItemSpell {
  case
    item_refusal_of(shortcuts:, spell4_id:),
    planned_of(shortcuts:, spell4_id:)
  {
    Ok(why), _ -> NotBuilt(why:)
    Error(Nil), Ok(Planned(spell:)) -> {
      let gives =
        dict.get(shortcuts.giving, spell4_id)
        |> result.unwrap(item_gives.nothing)
      PlayedOnUser(spell: cast_as(spell:, open_sets: gives.action_sets), gives:)
    }
    Error(Nil), Ok(Aimed(spell:, ..)) ->
      case set.contains(shortcuts.gathering, spell4_id) {
        True -> PlayedAtAUnit(spell:)
        False -> OnAUnit
      }
    Error(Nil), Ok(NoSpell4Row)
    | Error(Nil), Ok(CannotBePlanned(..))
    | Error(Nil), Error(Nil)
    -> OnAUnit
  }
}

/// The method an item's use casts its spell by: an unlock spell's Transactional is cast as
/// Normal (see the header); every other spell as planned.
fn cast_as(spell spell: Spell, open_sets open_sets: List(Int)) -> Spell {
  case spell.method == spell_plan.Transactional && !list.is_empty(open_sets) {
    True -> spell_plan.Spell(..spell, method: spell_plan.Normal)
    False -> spell
  }
}

/// The plans of the item spells an item's use plays (`PlayedOnUser` and `PlayedAtAUnit`),
/// whose trees the areas are built for (genesis_prime/shared/spell/spell_area `derivation`).
pub fn played_item_spells(tables tables: table_store.Tables) -> List(Spell) {
  let shortcuts = shortcuts(tables:)
  item_property.spells_on_activate(tables:)
  |> list.filter_map(fn(spell4_id) {
    case item_spell_of(shortcuts:, spell4_id:) {
      PlayedOnUser(spell:, ..) | PlayedAtAUnit(spell:) -> Ok(spell)
      NotBuilt(..) | OnAUnit -> Error(Nil)
    }
  })
}

/// The reason an item's use of a Caster-kind spell is refused, or none when the spell is
/// played or is not an item's to play.
pub fn item_refusal_of(
  shortcuts shortcuts: Shortcuts,
  spell4_id spell4_id: Int,
) -> Result(String, Nil) {
  dict.get(shortcuts.item_refusals, spell4_id)
}

/// Whom a press of a planned spell is cast at.
pub type PressTarget {
  /// The press names a unit.
  TakesAUnit
  /// The spell is cast on the caster and its press names no unit.
  OnTheCaster
}

/// Why the shortcut plan holds no press of a spell.
pub type NotPlanned {
  /// The Spell4 table has no row for the spell.
  HasNoSpell4Row
  /// The spell's tree cannot be planned: the reason in words.
  PlanNotBuilt(why: String)
  /// The plan holds nothing for the spell.
  HoldsNoPlan
}

/// The reason a spell has no planned press, in words.
pub fn not_planned_in_words(not_planned not_planned: NotPlanned) -> String {
  case not_planned {
    HasNoSpell4Row -> "it has no Spell4 row"
    PlanNotBuilt(why:) -> "its plan is not built: " <> why
    HoldsNoPlan -> "the shortcut plan holds no plan for it"
  }
}

/// Whom a press of the planned spell is cast at, or why there is no planned press.
pub fn press_target(
  shortcuts shortcuts: Shortcuts,
  spell4_id spell4_id: Int,
) -> Result(PressTarget, NotPlanned) {
  case planned_of(shortcuts:, spell4_id:) {
    Ok(Aimed(..)) -> Ok(TakesAUnit)
    Ok(Planned(..)) -> Ok(OnTheCaster)
    Ok(NoSpell4Row) -> Error(HasNoSpell4Row)
    Ok(CannotBePlanned(why:)) -> Error(PlanNotBuilt(why:))
    Error(Nil) -> Error(HoldsNoPlan)
  }
}

fn build(
  tables tables: table_store.Tables,
  tool_spells tool_spells: fn(table_store.Tables) -> List(Int),
) -> Shortcuts {
  let sources = spell_plan.sources_of(tables:)
  let objective_ids =
    quest_objective.all(tables)
    |> list.filter_map(fn(row) {
      case objective_kind.cast_spell(objective_kind.of_row(row)) {
        Ok(spell4_id) if spell4_id.value != 0 -> Ok(spell4_id.value)
        Ok(_) | Error(Nil) -> Error(Nil)
      }
    })
  let item_ids = item_spells_on_the_user(tables:)
  let gathering_ids = gathering_tool_spells(tables:, sources:)
  let spells =
    list.flatten([
      objective_ids,
      tool_spells(tables),
      item_ids,
      gathering_ids,
      summoned_unit.placed_spells(tables:),
    ])
    |> list.unique
    |> list.map(fn(spell4_id) {
      #(spell4_id, planned(tables:, sources:, spell4_id:))
    })
    |> dict.from_list
  let place_of =
    effect_row_read.places(tables:, effects: spell4_effects.all(tables))
  let recipe_rows =
    own_rows(sources:, item_ids:, keep: teaches_a_recipe(tables, _))
  let set_rows = own_rows(sources:, item_ids:, keep: opens_a_set)
  let collected_rows =
    own_rows(sources:, item_ids:, keep: gives_a_spell_to_keep(tables, _))
  Shortcuts(
    spells:,
    item_refusals: list.filter_map(item_ids, fn(spell4_id) {
      case dict.get(spells, spell4_id) {
        Ok(planned) ->
          item_refusal(
            tables:,
            sources:,
            place_of:,
            planned:,
            pressed: pressed_rows(
              [recipe_rows, set_rows, collected_rows],
              spell4_id:,
            ),
          )
          |> result.map(fn(why) { #(spell4_id, why) })
        Error(Nil) -> Error(Nil)
      }
    })
      |> dict.from_list,
    giving: list.map(item_ids, fn(spell4_id) {
      let gives =
        ItemGives(
          ..item_gives.nothing,
          recipes: named_by(recipe_rows, spell4_id:),
          action_sets: named_by(set_rows, spell4_id:),
          collected: named_by(collected_rows, spell4_id:),
          collected_for: collected_for(collected_rows, spell4_id:),
        )
      #(spell4_id, gives)
    })
      |> dict.from_list,
    gathering: set.from_list(gathering_ids),
  )
}

/// For each item spell, the rows of its own that `keep` holds for, in orderIndex order, then
/// row id: the rows its press carries out. A row of a child spell is not the item's own.
fn own_rows(
  sources sources: spell_plan.Sources,
  item_ids item_ids: List(Int),
  keep keep: fn(spell4_effects.Spell4Effects) -> Bool,
) -> Dict(Int, List(spell4_effects.Spell4Effects)) {
  list.map(item_ids, fn(spell4_id) {
    let rows =
      spell_plan.effects_of(sources:, spell4_id:)
      |> list.filter(keep)
      |> list.sort(fn(first, second) {
        int.compare(first.order_index, second.order_index)
        |> order.break_tie(int.compare(first.id, second.id))
      })
    #(spell4_id, rows)
  })
  |> dict.from_list
}

/// Whether the row teaches a recipe: a GiveSchematic row whose schematic has a
/// TradeskillSchematic2 row. A schematic with no row is left out: the client ignores its
/// message, so the row stays one no rule plays.
fn teaches_a_recipe(
  tables: table_store.Tables,
  row: spell4_effects.Spell4Effects,
) -> Bool {
  effect_kind.kind_of(effect_type: row.effect_type) == effect_kind.GiveSchematic
  && result.is_ok(tradeskill_schematic2.get(
    tables:,
    id: TradeskillSchematic2Id(row.data_bits00),
  ))
}

/// Whether the row opens an action set: an UnlockActionBar row naming one of the four.
fn opens_a_set(row: spell4_effects.Spell4Effects) -> Bool {
  effect_kind.kind_of(effect_type: row.effect_type)
  == effect_kind.UnlockActionBar
  && effect_kind.names_action_set(data_bits00: row.data_bits00)
}

/// Whether the row gives a spell the player keeps: a mount or a vanity pet the player keeps,
/// whose ride or pet the server plans, or a riding licence.
fn gives_a_spell_to_keep(
  tables: table_store.Tables,
  row: spell4_effects.Spell4Effects,
) -> Bool {
  let kind = effect_kind.kind_of(effect_type: row.effect_type)
  use <- bool.lazy_guard(when: kind == effect_kind.AddSpell, return: fn() {
    result.is_ok(spell_plan.licence_speed(tables:, spell4_id: row.data_bits00))
  })
  effect_kind.keeps_collected(
    effect_type: row.effect_type,
    duration_time: row.duration_time,
  )
  && spell_plan.plans_collected(
    tables:,
    effect_type: row.effect_type,
    spell4_id: row.data_bits00,
  )
}

/// What the rows of the item spell `spell4_id` name in dataBits00.
fn named_by(
  rows: Dict(Int, List(spell4_effects.Spell4Effects)),
  spell4_id spell4_id: Int,
) -> List(Int) {
  dict.get(rows, spell4_id)
  |> result.unwrap([])
  |> list.map(fn(row) { row.data_bits00 })
}

/// How long what the press adds to the collection is held: the durationTime of an UnlockMount
/// row that rents its mount (`Spell4Effects.effectType.125`), else for good.
fn collected_for(
  rows: Dict(Int, List(spell4_effects.Spell4Effects)),
  spell4_id spell4_id: Int,
) -> item_gives.CollectedFor {
  dict.get(rows, spell4_id)
  |> result.unwrap([])
  |> list.find(fn(row) {
    effect_kind.kind_of(effect_type: row.effect_type) == effect_kind.UnlockMount
    && row.duration_time > 0
  })
  |> result.map(fn(row) { item_gives.ForMs(row.duration_time) })
  |> result.unwrap(item_gives.ForGood)
}

/// The ids of the rows the press of the item spell `spell4_id` carries out, which its
/// refusal leaves out.
fn pressed_rows(
  kinds: List(Dict(Int, List(spell4_effects.Spell4Effects))),
  spell4_id spell4_id: Int,
) -> set.Set(Int) {
  list.flat_map(kinds, fn(rows) {
    dict.get(rows, spell4_id) |> result.unwrap([])
  })
  |> list.map(fn(row) { row.id })
  |> set.from_list
}

/// The Spell4 ids items cast (ItemSpecial.spell4IdOnActivate) whose Spell4, Spell4Base and
/// Spell4TargetMechanics rows are in the tables and are of a Caster kind.
fn item_spells_on_the_user(tables tables: table_store.Tables) -> List(Int) {
  item_property.spells_on_activate(tables:)
  |> list.filter(fn(spell4_id) {
    case spell4.get(tables:, id: Spell4Id(spell4_id)) {
      Error(Nil) -> False
      Ok(row) ->
        case mechanics_of(tables:, row:) {
          Error(..) -> False
          Ok(#(_, mechanics)) ->
            target_mechanic.takes_caster(target_mechanic.of_row(mechanics))
        }
    }
  })
}

/// The spells of the gathering tools: ItemSpecial.spell4IdOnActivate of each item whose type
/// is worn in the tool slot, where an effect row of the spell damages.
fn gathering_tool_spells(
  tables tables: table_store.Tables,
  sources sources: spell_plan.Sources,
) -> List(Int) {
  item2.all(tables)
  |> list.filter_map(fn(item) {
    use kind <- result.try(item2_type.get(
      tables:,
      id: Item2TypeId(item.item2_type_id),
    ))
    use <- bool.guard(
      when: kind.item_slot_id != tool_item_slot,
      return: Error(Nil),
    )
    use special <- result.map(item_special.get(
      tables:,
      id: ItemSpecialId(item.item_special_id00),
    ))
    special.spell4_id_on_activate
  })
  |> list.unique
  |> list.filter(fn(spell4_id) {
    spell_plan.effects_of(sources:, spell4_id:)
    |> list.any(fn(row) {
      effect_kind.kind_of(effect_type: row.effect_type) == effect_kind.Damage
    })
  })
}

/// ItemSlot 7, WeaponTool (`0x14039d8c0`).
const tool_item_slot = 7

/// Why an item's use of a planned Caster-kind spell is refused, or `Error(Nil)` when it
/// plays every row.
fn item_refusal(
  tables tables: table_store.Tables,
  sources sources: spell_plan.Sources,
  place_of place_of: fn(Int) -> spell_plan.RowPlace,
  planned planned: Planned,
  pressed pressed: set.Set(Int),
) -> Result(String, Nil) {
  case planned {
    CannotBePlanned(why:) -> Ok("cannot be planned: " <> why)
    Planned(spell:) ->
      case
        effect_row_read.first_unplayed_leaving_out(
          tables:,
          sources:,
          place_of:,
          spell:,
          pressed:,
        )
      {
        Some(why) -> Ok("holds a row the server does not play: " <> why)
        None -> Error(Nil)
      }
    Aimed(..) | NoSpell4Row -> Error(Nil)
  }
}

fn planned(
  tables tables: table_store.Tables,
  sources sources: spell_plan.Sources,
  spell4_id spell4_id: Int,
) -> Planned {
  case spell4.get(tables:, id: Spell4Id(spell4_id)) {
    Error(Nil) -> NoSpell4Row
    Ok(row) ->
      case aim_of(tables:, row:) {
        Error(error) -> CannotBePlanned(why: describe(error:))
        Ok(aim) ->
          case
            spell_plan.spell_alone(tables:, sources:, spell4_id:, chain: [])
          {
            Error(error) -> CannotBePlanned(why: spell_plan.describe(error:))
            Ok(spell) ->
              case target_mechanic.takes_caster(aim.targeting.kind) {
                True -> Planned(spell:)
                False -> Aimed(spell:, aim:)
              }
          }
      }
  }
}

/// What a spell's rows say of whom it is cast at.
pub type Aim {
  Aim(
    /// The spell's target mechanic kind, mechanics flags (bit 1 lets the caster be its
    /// own target) and valid-targets bitmask (bit 0 refuses a player); an aimed spell's
    /// kind is not `Caster`.
    targeting: target_mechanic.Targeting,
    /// Spell4Base.targetGroupIdCastGroup, 0 for none.
    cast_group_id: Int,
    /// What the target's Spell4Conditions row says of its combat.
    target_combat: spell_plan.TargetCombat,
    /// The Spell4 row's range limits.
    limits: spell_plan.Limits,
  )
}

/// What keeps an aim from being read.
type AimError {
  NoBaseRow
  NoTargetMechanicsRow
  NoValidTargetsRow
  NoTargetConditionsRow
  /// The target's condition row asks for a target in combat.
  AsksForTargetInCombat
}

fn describe(error error: AimError) -> String {
  case error {
    NoBaseRow -> "its Spell4Base row is not in the tables"
    NoTargetMechanicsRow -> "its Spell4TargetMechanics row is not in the tables"
    NoValidTargetsRow -> "its Spell4ValidTargets row is not in the tables"
    NoTargetConditionsRow ->
      "its target Spell4Conditions row is not in the tables"
    AsksForTargetInCombat ->
      "its target Spell4Conditions row asks for a target in combat, which the server does not judge"
  }
}

/// The Spell4Base and Spell4TargetMechanics rows of a spell, or the one the tables lack.
fn mechanics_of(
  tables tables: table_store.Tables,
  row row: spell4.Spell4,
) -> Result(
  #(spell4_base.Spell4Base, spell4_target_mechanics.Spell4TargetMechanics),
  AimError,
) {
  target_mechanic.rows_of_base(
    tables:,
    base_id: spell4.spell4_base_id_base_spell(row),
  )
  |> result.map_error(fn(missing) {
    case missing {
      target_mechanic.NoBaseRow(..) -> NoBaseRow
      target_mechanic.NoTargetMechanicsRow(..) -> NoTargetMechanicsRow
    }
  })
}

/// The targetType of the spell's Spell4TargetMechanics row, or `Error(Nil)` when its
/// Spell4Base or Spell4TargetMechanics row is not in the tables. It is the number, not the
/// decoded kind, because its caller tells an item on item (6) from the other Caster kinds.
pub fn target_type_of(
  tables tables: table_store.Tables,
  row row: spell4.Spell4,
) -> Result(Int, Nil) {
  mechanics_of(tables:, row:)
  |> result.map(fn(rows) { { rows.1 }.target_type })
  |> result.replace_error(Nil)
}

/// The spell's aim from its Spell4Base, Spell4TargetMechanics, Spell4ValidTargets and
/// target Spell4Conditions rows, or what keeps one from being read.
fn aim_of(
  tables tables: table_store.Tables,
  row row: spell4.Spell4,
) -> Result(Aim, AimError) {
  use #(base, mechanics) <- result.try(mechanics_of(tables:, row:))
  use targeting <- result.try(
    target_mechanic.targeting_of_rows(tables:, base:, mechanics:)
    |> result.replace_error(NoValidTargetsRow),
  )
  use target_combat <- result.map(case row.spell4_conditions_id_target {
    0 -> Ok(spell_plan.CombatAllowed)
    conditions_id ->
      spell4_conditions.get(tables:, id: Spell4ConditionsId(conditions_id))
      |> result.replace_error(NoTargetConditionsRow)
      |> result.try(fn(conditions) { combat_of(conditions:) })
  })
  Aim(
    targeting:,
    cast_group_id: base.target_group_id_cast_group,
    target_combat:,
    limits: spell_plan.limits_of(row:),
  )
}

/// Bit 1 of a target condition row's mask (value 2) tests the target's combat
/// (`spell_plan.target_mask_read`). With the value's bit clear the target must be out of
/// combat (108). A row that asks for the target in combat is not read.
fn combat_of(
  conditions conditions: spell4_conditions.Spell4Conditions,
) -> Result(spell_plan.TargetCombat, AimError) {
  case
    spell_plan.target_combat_of(
      mask: conditions.condition_mask,
      value: conditions.condition_value,
    )
  {
    spell_plan.MustBeInCombat -> Error(AsksForTargetInCombat)
    spell_plan.CombatAllowed -> Ok(spell_plan.CombatAllowed)
    spell_plan.OutOfCombatOnly -> Ok(spell_plan.OutOfCombatOnly)
  }
}
