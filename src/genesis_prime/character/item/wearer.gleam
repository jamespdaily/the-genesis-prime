//// The character the equip checks read, built in one place for every caller: the connection's
//// equip and quest turn-in decisions, the quest rules' asker, the session's equip comparison and
//// the bots' prediction of the reward choices. A caller that built its own would decide an equip
//// differently from the others, and the comparison would stop being a check of the connection.
////
//// ```
//// faction, level, race, class, path, gender, world, zone, checker
////   ─▶ the player facts the prerequisites read (prerequisite.player_of)
////   ─▶ the class's item proficiencies ─▶ Wearer
////
//// level, items, house item, tradeskills, achievements, loadout
////   ─▶ the checker: items, ability bag, tradeskill tiers, achievements
//// ```
////
//// The faction and level are the character's own: a player's unit is made with the character's
//// faction as both its current and its base, and the unit's level (stat 10) is the character's.
//// The caller gives plain facts, so a caller with no stored character (a tool, a bot) builds no
//// character row to call it.

import genesis_prime/character/item/equip_requirement.{type Wearer}
import genesis_prime/data/table/id.{type ClassId, type RaceId}
import genesis_prime/data/table/loader/store as table_store
import genesis_prime/platform/store/store
import genesis_prime/shared/item/loadout.{type Loadout}
import genesis_prime/shared/quest/prerequisite

/// The wearer of a character with these facts at a world and zone: its faction and level, the
/// facts the prerequisites read (race and class among them, and the world and the zone with its
/// parents), the class's item proficiencies and the checker the caller holds.
pub fn of(
  tables tables: table_store.Tables,
  faction_id faction_id: Int,
  level level: Int,
  race_id race_id: RaceId,
  class_id class_id: ClassId,
  path path: Int,
  gender gender: Int,
  world_id world_id: Int,
  zone zone: Int,
  checker checker: prerequisite.Checker,
) -> Wearer {
  todo as "the builder is not written yet"
}

/// What a character of this level holds that the checks read: the items it holds, its ability
/// bag at its level (with the House item when it owns a residence), its tradeskill tiers and its
/// achievements, which are always a copy (`Some`), however few it holds.
pub fn checker_of(
  tables tables: table_store.Tables,
  level level: Int,
  items items: List(store.HeldItem),
  house_item house_item: Bool,
  tradeskills tradeskills: List(store.HeldTradeskill),
  achievements achievements: List(store.HeldAchievement),
  loadout loadout: Loadout,
) -> prerequisite.Checker {
  todo as "the checker is not written yet"
}
