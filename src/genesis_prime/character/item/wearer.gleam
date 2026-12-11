//// The character the equip checks read, built in one place for every caller: the connection's
//// equip and quest turn-in decisions, the quest rules' asker, and the session's equip
//// comparison. A caller that built its own would decide an equip differently from the others, and
//// the comparison would stop being a check of the connection.
////
//// ```
//// loaded character, items, house item, tradeskills, achievements, loadout, tables, place
////   ─▶ the player facts the prerequisites read (prerequisite.player_of)
////   ─▶ the checker: items, ability bag, tradeskill tiers, achievements
////   ─▶ the class's item proficiencies ─▶ Wearer
//// ```
////
//// The faction and level are the character's own: a player's unit is made with the character's
//// faction as both its current and its base, and the unit's level (stat 10) is the character's.

import genesis_prime/character/character_state
import genesis_prime/character/item/equip_requirement.{type Wearer, Wearer}
import genesis_prime/character/tradeskill/tradeskill_book
import genesis_prime/data/table/loader/store as table_store
import genesis_prime/data/world/start_place
import genesis_prime/platform/store/store
import genesis_prime/shared/item/loadout.{type Loadout}
import genesis_prime/shared/player/achievement_book
import genesis_prime/shared/quest/prerequisite
import genesis_prime/shared/spell/ability_book
import gleam/option.{Some}

/// The wearer of the loaded character at `place`: its faction and level, the facts the
/// prerequisites read (race and class among them, and the world and zone of the place), the
/// items it holds, its ability bag at its level (with the House item when it owns a residence),
/// its tradeskill tiers and achievements, and the class's item proficiencies.
pub fn of(
  loaded loaded: store.Character,
  items items: List(store.HeldItem),
  house_item house_item: Bool,
  tradeskills tradeskills: List(store.HeldTradeskill),
  achievements achievements: List(store.HeldAchievement),
  loadout loadout: Loadout,
  tables tables: table_store.Tables,
  place place: start_place.Place,
) -> Wearer {
  Wearer(
    faction_id: loaded.faction_id,
    level: loaded.level,
    player: prerequisite.player_of(
      tables:,
      race_id: loaded.race_id,
      class_id: loaded.class_id,
      path: loaded.path,
      gender: loaded.gender,
      world_id: start_place.world_id(place),
      zone: start_place.world_zone_id(place),
      level: loaded.level,
    ),
    item_proficiencies: character_state.item_proficiencies(
      tables:,
      class_id: loaded.class_id,
    ),
    checker: prerequisite.Checker(
      items:,
      book: ability_book.bag(loadout:, level: loaded.level, house_item:),
      world_difficulty: prerequisite.world_difficulty,
      in_duel: prerequisite.in_duel,
      healthy_gaming_state: prerequisite.healthy_gaming_state,
      tradeskill_tiers: tradeskill_book.tiers(book: tradeskills, tables:),
      achievements: Some(achievement_book.view(tables:, held: achievements)),
    ),
  )
}
