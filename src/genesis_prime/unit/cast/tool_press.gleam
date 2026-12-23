//// A gathering tool's use at the unit it names, as the client judges it before it sends the
//// press (`0x14039d8c0`, `0x140466b90`).
////
//// ```
//// use of the tool ─▶ not from the tool slot          ─▶ logged, not answered
////                 ─▶ the spell's targeting of the unit ─▶ its refusal
////                 ─▶ a node the player may not gather  ─▶ 181
////                 ─▶ the node's life and range         ─▶ their refusal
////                 ─▶ else the unit's subject, which the spell's TargetCast reads
//// ```

import genesis_prime/data/message/cast_result
import genesis_prime/data/message/crowd_control_state
import genesis_prime/data/message/item_place.{type ItemPlace, ItemPlace}
import genesis_prime/data/table/creature2
import genesis_prime/data/table/id.{Creature2Id}
import genesis_prime/data/table/loader/store as table_store
import genesis_prime/shared/creature/creature_unit_type
import genesis_prime/shared/creature/harvest_node
import genesis_prime/shared/quest/prerequisite
import genesis_prime/shared/spell/activate
import genesis_prime/shared/spell/spell_plan.{type Spell}
import genesis_prime/unit/cast/press as cast_press
import genesis_prime/unit/cast/state.{
  type Caster, type State, OnCaster, OnNamedCreature, OnPlayer,
}
import genesis_prime/unit/cast/tick as cast_tick
import gleam/bool
import gleam/dict
import gleam/list
import gleam/option.{type Option, None, Some}
import gleam/result

/// The client uses the tool equipped in slot 6 and no other (`0x14039d8c0`).
const tool_slot = ItemPlace(location: 0, bag_index: 6)

/// Why the use starts no cast.
pub type Refused {
  /// The item used is not the one in the tool slot, which the client never sends.
  NotInToolSlot
  /// The client's own refusal of the press.
  Answered(result: cast_result.CastResult)
}

/// Whether the unit `unit_id` of a creature is a harvest node the caster may not gather: its
/// tradeskill is not one the caster holds, or the node's prerequisite does not hold. The
/// client refuses every cast of the player's at such a node (`0x140466b90`).
pub fn barred_of(
  tables tables: table_store.Tables,
  activations activations: activate.Activations,
  cast cast: State,
  caster caster: Caster,
) -> fn(Int, creature2.Creature2, Int) -> Bool {
  fn(unit_id, row: creature2.Creature2, checklist_index) {
    case creature_unit_type.of_creation_type(row.creation_type_enum) {
      creature_unit_type.Harvest ->
        harvest_node.of_creature(tables:, creature: row)
        |> result.map(fn(node) {
          !dict.has_key(
            caster.checker.tradeskill_tiers,
            node.tier.trade_skill_id,
          )
          || node.prerequisite_id != 0
          && activate.checker(
            activations:,
            subject: cast_press.subject_for_use(
              cast:,
              caster:,
              unit_id:,
              checklist_index:,
            ),
          )(node.prerequisite_id)
          != prerequisite.Passes
        })
        // A creature that makes no served node bars nothing.
        |> result.unwrap(False)
      creature_unit_type.NonPlayer | creature_unit_type.Turret -> False
    }
  }
}

/// What the spell's target conditions read of the unit, when the use passes the checks of
/// its target.
pub fn judged(
  cast cast: State,
  caster caster: Caster,
  spell spell: Spell,
  place place: ItemPlace,
  unit_id unit_id: Int,
  target target: activate.Target,
  tables tables: table_store.Tables,
) -> Result(prerequisite.Subject, Refused) {
  use <- bool.guard(when: place != tool_slot, return: Error(NotInToolSlot))
  case
    cast_press.at_a_unit(
      spell:,
      named: unit_id,
      caster_unit_id: caster.unit_id,
      target_of: fn(_) { target },
    ),
    target
  {
    Error(refused), _ -> Error(Answered(result: refused.result))
    Ok(OnNamedCreature(seen:, ..)),
      activate.Usable(creature_id:, in_combat:, ..)
    ->
      case
        case seen.barred {
          True -> Some(cast_result.TradeskillTier)
          False -> cast_press.creature_refusal(spell:, caster:, seen:)
        }
      {
        Some(result) -> Error(Answered(result:))
        None ->
          Ok(
            prerequisite.Subject(
              ..cast_tick.target_subject_of(
                cast:,
                caster:,
                unit_id:,
                creature_id:,
                in_combat:,
                dead: !seen.alive,
                cc_states: list.map(seen.held, crowd_control_state.to_value),
                place: seen.body.place,
              ),
              factions: row_factions(tables:, creature_id:),
            ),
          )
      }
    // A tool's spell takes a creature: the caster and another player fail its
    // TargetCast, which names the node's faction.
    Ok(OnCaster), _ | Ok(OnPlayer(..)), _ | Ok(OnNamedCreature(..)), _ ->
      Error(Answered(result: cast_result.PrereqTargetCast))
  }
}

/// The factions of the named creature, which a tool spell's TargetCast reads to admit its
/// tradeskill's nodes (a TargetGroup by faction). Current and base are both its
/// Creature2.factionId: each of the 3,166 node spawns the server starts from the world database
/// (41 creatures) has that faction, and `creature_faction` chooses another for none of them.
/// A unit that stands with a different faction one day is still judged by its row's.
fn row_factions(
  tables tables: table_store.Tables,
  creature_id creature_id: Int,
) -> Option(prerequisite.Factions) {
  creature2.get(tables:, id: Creature2Id(creature_id))
  |> result.map(fn(row) {
    prerequisite.Factions(current: row.faction_id, base: row.faction_id)
  })
  |> option.from_result
}
