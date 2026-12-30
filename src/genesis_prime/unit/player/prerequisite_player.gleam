//// The player a prerequisite check reads, from what the connection keeps of the
//// entered character. Each part comes from here.
//// - The character's own row: its race, class, path and gender, and the World
////   it entered (`Prerequisite.prerequisiteTypeId.2`, `.3`, `.52`, `.10`, `.109`).
//// - What the character holds (`checker_of`): its items, its ability bag and the world
////   difficulty, which types 13, 14, 246, 214 and 143 read.
//// - The level is the one the client's formulas read, which `GetUnitFormulaLevel`
////   (0x1403b5030) takes from the unit's stat 11 when that is not 0, else from
////   its stat 10; a unit created with neither is level 1 (0x1404543c1).
//// - The zones are the one the movement last reported and each parent above it
////   in the WorldZone table, which is the walk the client's zone check makes
////   (0x1403c92e0, `Prerequisite.prerequisiteTypeId.26`). A zone with no row has
////   no parent to walk to, so it is the one zone the player is in.

import genesis_prime/data/table/loader/store as table_store
import genesis_prime/data/world/start_place
import genesis_prime/shared/quest/prerequisite.{type Player}
import genesis_prime/shared/spell/ability_book
import genesis_prime/shared/unit/unit_fields
import genesis_prime/unit/movement/movement
import genesis_prime/unit/state as unit_state
import gleam/option.{None, Some}

/// The player the entered character is.
pub fn of(
  tables tables: table_store.Tables,
  entered entered: unit_state.State,
) -> Player {
  prerequisite.player_of(
    tables:,
    race_id: entered.identity.race_id,
    class_id: entered.identity.class_id,
    path: entered.copies.path,
    gender: entered.identity.gender,
    world_id: entered.map.world_id,
    zone: start_place.world_zone_id(movement.place(state: entered.movement)),
    level: formula_level(entered:),
    true_level: unit_state.level_of(entered:),
    open_sets: entered.copies.bars.open_sets,
  )
}

/// What the entered character holds of its own: the items it holds, the abilities of its
/// bag with its mounts (all the ability book of the client's type 214 holds: the alternates
/// the loadout lists after the bag are not in it) and the world difficulty the server tells
/// it. The achievement entries are the unit's copy of the character's.
pub fn checker_of(entered entered: unit_state.State) -> prerequisite.Checker {
  prerequisite.Checker(
    items: entered.copies.items,
    materials: [],
    book: ability_book.bag(
      loadout: entered.loadout,
      level: unit_state.level_of(entered:),
    )
      |> ability_book.with_collected(collected: entered.copies.collected),
    world_difficulty: prerequisite.world_difficulty,
    in_duel: option.is_some(entered.duel_opponent),
    healthy_gaming_state: prerequisite.healthy_gaming_state,
    tradeskill_tiers: entered.copies.tradeskill_tiers,
    bar: Some(entered.copies.bars.bar),
    achievements: Some(entered.copies.achievements),
    generic_unlocks: Some(entered.copies.generic_unlocks),
    looks: Some(entered.copies.looks),
    amps: Some(entered.copies.bars.held_amps),
    entitlements: None,
  )
}

/// The level the client's formulas read for the unit.
fn formula_level(entered entered: unit_state.State) -> Int {
  case
    unit_fields.stat(
      tail: entered.unit.tail,
      stat_id: unit_fields.level_override_stat,
    )
  {
    Ok(level) if level != 0 -> level
    Ok(_) | Error(Nil) -> unit_state.level_of(entered:)
  }
}
