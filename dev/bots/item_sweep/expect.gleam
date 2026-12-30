//// What each item the client gives a spell must do when it is used, read from the client's raw
//// rows: the item's spell, whom the spell is cast at, and the checks the client makes before it
//// sends a use. The server's use rule (`item_use.check`) is never read, so a rule that disagrees
//// with the client's tables shows as a difference.
////
//// ```
//// Item2.itemSpecialId00 ─▶ ItemSpecial.spell4IdOnActivate ─▶ Spell4 ─▶ Spell4TargetMechanics
////   no Spell4 row: the client finds no spell, so it sends no use (UseItem 0x1403998e0)
//// ```
////
//// The order of the client's checks, UseItem `0x1403998e0`: Item2.prerequisiteId (17), then
//// `CheckItemSpellCast` `0x14056a070`: the level (26, inside `CheckCastCaster` `0x1403afb10`),
//// then the spell's caster and target prerequisites (151, 281),
//// then `StartItemUseCast` `0x140398cc0`: the charges (25) and the quest (28).

import bots/spell_sweep/expect as spell_expect
import genesis_prime/data/message/cast_result
import genesis_prime/data/table/id.{
  ItemSpecialId, PrerequisiteId, Spell4BaseId, Spell4Id,
}
import genesis_prime/data/table/item2
import genesis_prime/data/table/item_special
import genesis_prime/data/table/loader/store as table_store
import genesis_prime/data/table/prerequisite
import genesis_prime/data/table/spell4
import genesis_prime/data/table/spell4_effects
import genesis_prime/shared/quest/prerequisite as game_prerequisite
import genesis_prime/shared/spell/mount_rental
import genesis_prime/shared/spell/target_mechanic.{type Kind}
import gleam/bool
import gleam/dict
import gleam/int
import gleam/list
import gleam/option.{type Option}
import gleam/result
import gleam/set

/// One item the client gives a spell, as its rows give it.
pub type Expected {
  Expected(
    item2_id: Int,
    /// ItemSpecial.spell4IdOnActivate of Item2.itemSpecialId00.
    spell4_id: Int,
    /// Whether the Spell4 table has the spell's row. The client sends no use of an item whose
    /// spell has none: UseItem finds no spell and falls to its other uses or to result 23.
    spell_row: Bool,
    /// Whom the spell's Spell4TargetMechanics row says it is cast at; `Unread(-1)` for a spell
    /// with no row to read.
    kind: Kind,
    /// Item2.prerequisiteId: a condition UseItem tests first (0 for none). For the licence of a
    /// rented mount, the condition of its ItemSpecial row, which the server tests there.
    prerequisite_id: Int,
    /// Item2.quest2IdActivationRequired: the quest the bot must hold (0 for none).
    quest_id: Int,
    /// Item2.questObjectiveActivationRequired: -1 for the quest as a whole.
    quest_objective: Int,
    /// Item2.maxCharges, 0 for a row that holds none or less.
    max_charges: Int,
    /// Item2.requiredLevel.
    required_level: Int,
    /// Spell4.prerequisiteIdCasterCast (0 for none; 0 when the spell has no row).
    caster_prerequisite_id: Int,
    /// Whether the caster prerequisite asks only that the caster is out of combat, which the
    /// bot is, so the client passes it for the bot (`out_of_combat_only`).
    caster_prerequisite_met: Bool,
    /// Spell4.prerequisiteIdTargetCast (0 for none; 0 when the spell has no row).
    target_prerequisite_id: Int,
    /// Spell4.targetMaxRange in yards (0.0 when the spell has no row).
    target_max_range: Float,
    /// Spell4Base.targetGroupIdCastGroup: the group a creature must be in for the spell to be
    /// cast at it (0 for none, and for a spell with no row).
    cast_group_id: Int,
    /// The effectType of each of the spell's Spell4Effects rows, in the order of the rows' ids.
    effect_types: List(Int),
    /// When the spell holds a Proxy effect (26) and every Proxy row sits behind an apply
    /// prerequisite (Spell4Effects.prerequisiteIdCasterApply or prerequisiteIdTargetApply): the
    /// PrerequisiteType of each condition of those prerequisites; `None` for a spell with no Proxy
    /// row or a Proxy row with no apply prerequisite.
    proxy_gate_types: Option(List(Int)),
    /// Whether the spell costs a resource or asks the caster for one (`spell_expect.resource_gated`).
    resource_gated: Bool,
    /// How long the item's use holds the player: the spell's castTime and channelMaxTime and the
    /// longest of its own cooldown, its global cooldown and its cooldown groups (0 when the
    /// spell has no row).
    recovery_ms: Int,
  )
}

/// Item2.flags 0x4000: the client builds the item from the proxy item and not from its own
/// row, and the proxy has no spell (`0x1404445d0`, GameFormula 1214).
const proxy_flag = 0x4000

/// The effectType of a Proxy effect: it gives a buff the use's answer does not show.
pub const proxy_effect = 26

/// The result of the quest check of a player who holds none of the quest: the client's
/// ItemQuestRequirementsNotMet (`0x140398cc0`). A held quest in another state gives 29.
const quest_not_met = 28

/// The kind of a spell that has no Spell4 row, so no target mechanic to read.
pub const no_spell_kind = target_mechanic.Unread(target_type: -1)

/// Every Item2 row that is not a proxy and whose ItemSpecial names a spell to cast when the item
/// is activated, in the order of the Item2 table, each from its raw rows.
pub fn of_tables(tables tables: table_store.Tables) -> List(Expected) {
  let given =
    list.filter_map(item2.all(tables), fn(row) {
      use <- bool.guard(
        when: int.bitwise_and(row.flags, proxy_flag) != 0,
        return: Error(Nil),
      )
      use special <- result.try(
        item_special.get(tables:, id: ItemSpecialId(row.item_special_id00))
        |> result.replace_error(Nil),
      )
      case special.spell4_id_on_activate {
        0 -> Error(Nil)
        spell4_id -> Ok(#(condition_named(row:, special:), spell4_id))
      }
    })
  let effects =
    spell_expect.effect_types_of(
      tables:,
      spells: list.filter_map(given, fn(item) {
        spell4.get(tables:, id: Spell4Id(item.1))
        |> result.map(fn(spell) { #(spell.id, spell) })
      })
        |> dict.from_list,
    )
  let gates = proxy_gate_types_of(tables:, spell_ids: dict.keys(effects))
  list.map(given, fn(item) {
    expected_of(tables:, row: item.0, spell4_id: item.1, effects:, gates:)
  })
}

/// The item's row with the condition of its ItemSpecial row as its own when that is the mount
/// licences' (`mount_rental.no_licence_runs`), the one such condition the server tests at a use.
fn condition_named(
  row row: item2.Item2,
  special special: item_special.ItemSpecial,
) -> item2.Item2 {
  case special.prerequisite_id_generic00 == mount_rental.no_licence_runs {
    True ->
      item2.Item2(..row, prerequisite_id: special.prerequisite_id_generic00)
    False -> row
  }
}

/// For each spell id named, the PrerequisiteType of each condition behind its Proxy rows' apply
/// prerequisites, for a spell whose every Proxy row has one (the spells without such rows are
/// not in the result).
fn proxy_gate_types_of(
  tables tables: table_store.Tables,
  spell_ids spell_ids: List(Int),
) -> dict.Dict(Int, List(Int)) {
  let wanted = set.from_list(spell_ids)
  let proxies =
    list.filter(spell4_effects.all(tables), fn(effect) {
      effect.effect_type == proxy_effect
      && set.contains(wanted, effect.spell_id)
    })
  list.group(proxies, fn(effect) { effect.spell_id })
  |> dict.to_list
  |> list.filter_map(fn(spell) {
    let gates =
      list.map(spell.1, fn(effect) {
        list.filter(
          [
            effect.prerequisite_id_caster_apply,
            effect.prerequisite_id_target_apply,
          ],
          fn(id) { id != 0 },
        )
      })
    case list.any(gates, list.is_empty) {
      True -> Error(Nil)
      False ->
        Ok(#(
          spell.0,
          list.flat_map(list.flatten(gates), fn(id) {
            case prerequisite.get(tables:, id: PrerequisiteId(id)) {
              Ok(row) -> game_prerequisite.condition_types(row:)
              Error(Nil) -> []
            }
          }),
        ))
    }
  })
  |> dict.from_list
}

fn expected_of(
  tables tables: table_store.Tables,
  row row: item2.Item2,
  spell4_id spell4_id: Int,
  effects effects: dict.Dict(Int, List(Int)),
  gates gates: dict.Dict(Int, List(Int)),
) -> Expected {
  let spell = spell4.get(tables:, id: Spell4Id(spell4_id))
  let #(kind, cast_group_id) = case spell {
    Error(Nil) -> #(no_spell_kind, 0)
    Ok(found) ->
      case
        target_mechanic.rows_of_base(
          tables:,
          base_id: Spell4BaseId(found.spell4_base_id_base_spell),
        )
      {
        Ok(#(base, mechanics)) -> #(
          target_mechanic.of_row(mechanics),
          base.target_group_id_cast_group,
        )
        Error(target_mechanic.NoBaseRow(..))
        | Error(target_mechanic.NoTargetMechanicsRow(..)) -> #(no_spell_kind, 0)
      }
  }
  Expected(
    item2_id: row.id,
    spell4_id:,
    spell_row: result.is_ok(spell),
    kind:,
    prerequisite_id: row.prerequisite_id,
    quest_id: row.quest2_id_activation_required,
    quest_objective: row.quest_objective_activation_required,
    max_charges: int.max(0, row.max_charges),
    required_level: row.required_level,
    caster_prerequisite_id: case spell {
      Ok(found) -> found.prerequisite_id_caster_cast
      Error(Nil) -> 0
    },
    caster_prerequisite_met: case spell {
      Ok(found) ->
        out_of_combat_only(tables:, id: found.prerequisite_id_caster_cast)
      Error(Nil) -> False
    },
    target_prerequisite_id: case spell {
      Ok(found) -> found.prerequisite_id_target_cast
      Error(Nil) -> 0
    },
    target_max_range: case spell {
      Ok(found) -> found.target_max_range
      Error(Nil) -> 0.0
    },
    cast_group_id:,
    effect_types: dict.get(effects, spell4_id) |> result.unwrap([]),
    proxy_gate_types: option.from_result(dict.get(gates, spell4_id)),
    resource_gated: case spell {
      Ok(found) -> spell_expect.resource_gated(row: found)
      Error(Nil) -> False
    },
    recovery_ms: case spell {
      Ok(found) ->
        found.cast_time
        + found.channel_max_time
        + list.fold(
          [
            found.spell_cool_down,
            spell_expect.global_time_of(tables:, row: found, kinds: [0, 1]),
            ..spell_expect.group_times_of(tables:, row: found)
          ],
          0,
          int.max,
        )
      Error(Nil) -> 0
    },
  )
}

/// PrerequisiteType 28, whose comparison 2 passes when the first unit is not in combat
/// (`Prerequisite.prerequisiteTypeId.28`, `0x1404a3045`).
const in_combat_type = 28

const not_in_combat = 2

/// Whether the Prerequisite row keeps one condition and it is "not in combat": the one prerequisite
/// kind whose answer the sweep knows, since the bot stands out of combat when it uses an item. A
/// row of any other kind, or with a second condition, stays a refusal the rows allow: the bot's
/// state is not evaluated.
fn out_of_combat_only(tables tables: table_store.Tables, id id: Int) -> Bool {
  case prerequisite.get(tables:, id: PrerequisiteId(id)) {
    Ok(row) ->
      case game_prerequisite.kept_conditions(row:) {
        [#(type_id, comparison, _object_id, _value)] ->
          type_id == in_combat_type && comparison == not_in_combat
        _ -> False
      }
    Error(Nil) -> False
  }
}

/// Whether the client sends a use of the item at all: it does when the item's spell has a
/// row. For an item whose spell has none, UseItem's `FindSpell` finds nothing, the 0x943 block
/// is skipped, and the use falls to the item's quest, housing decor or generic unlock, else
/// result 23 (`0x1403998e0`): the bot sends nothing.
pub fn casts(row row: Expected) -> Bool {
  row.spell_row
}

/// The results the client's checks give a bot of this level that holds no quest and an item
/// with all its charges, in the client's order, and no other. An item that none of its rows
/// can refuse has none: its use is a cast. The server's own refusals that no client row names
/// (285 for a spell it does not build) are not here: a line that has one is the server's own
/// answer.
pub fn refusals(row row: Expected, level level: Int) -> List(Int) {
  list.flatten([
    case row.prerequisite_id != 0 {
      True -> [cast_result.to_value(cast_result.SpellPreRequisites)]
      False -> []
    },
    // The level is refused in CheckCastCaster, before the spell's prerequisites (`0x1403afb10`).
    case level < row.required_level {
      True -> [cast_result.to_value(cast_result.ItemTooHighLevel)]
      False -> []
    },
    case row.caster_prerequisite_id != 0 && !row.caster_prerequisite_met {
      True -> [cast_result.to_value(cast_result.PrereqCasterCast)]
      False -> []
    },
    case row.target_prerequisite_id != 0 {
      True -> [cast_result.to_value(cast_result.PrereqTargetCast)]
      False -> []
    },
    // The bot is given the item with its charges, so 25 is not a result of this use.
    case row.quest_id != 0 {
      True -> [quest_not_met]
      False -> []
    },
  ])
}
