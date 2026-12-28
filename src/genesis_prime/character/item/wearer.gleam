//// The character the equip checks read, built in one place for every caller: the connection's
//// equip and quest turn-in decisions, the quest rules' asker, the session's equip comparison and
//// the bots' prediction of the reward choices. A caller that built its own would decide an equip
//// differently from the others, and the comparison would stop being a check of the connection.
////
//// ```
//// faction, level, race, class, path, gender, world, zone
////   ─▶ the player facts the prerequisites read (prerequisite.player_of)
////   ─▶ the class's item proficiencies
////
//// level, items, house item, tradeskills, achievements, loadout
////   ─▶ the checker: items, ability bag, tradeskill tiers, achievements
////      (`with_unlocks`, `with_entitlements`: what only the connection holds)
////
//// both ─▶ Wearer
//// ```
////
//// The faction and level are the character's own: a player's unit is made with the character's
//// faction as both its current and its base, and the unit's level (stat 10) is the character's.
//// The caller gives plain facts, so a caller with no stored character (a tool, a bot) builds no
//// character row to call it.

import genesis_prime/character/character_state
import genesis_prime/character/item/equip_requirement.{type Wearer, Wearer}
import genesis_prime/character/tradeskill/tradeskill_book
import genesis_prime/data/table/id.{type ClassId, type RaceId}
import genesis_prime/data/table/loader/store as table_store
import genesis_prime/platform/store/store
import genesis_prime/shared/item/loadout.{type Loadout}
import genesis_prime/shared/player/achievement_book
import genesis_prime/shared/quest/prerequisite
import genesis_prime/shared/spell/ability_book
import gleam/dict.{type Dict}
import gleam/option.{None, Some}
import gleam/set.{type Set}

/// `wearer` with the account's count of each entitlement, which type 273 reads. Only the
/// character's process holds them.
pub fn with_entitlements(
  wearer wearer: Wearer,
  counts counts: Dict(Int, Int),
) -> Wearer {
  Wearer(
    ..wearer,
    checker: prerequisite.Checker(..wearer.checker, entitlements: Some(counts)),
  )
}

/// `wearer` with the account's unlocked dye entries, which type 245 reads, and looks, which type
/// 275 reads.
pub fn with_unlocks(
  wearer wearer: Wearer,
  generic_unlocks generic_unlocks: Set(Int),
  looks looks: Set(Int),
) -> Wearer {
  Wearer(
    ..wearer,
    checker: prerequisite.Checker(
      ..wearer.checker,
      generic_unlocks: Some(generic_unlocks),
      looks: Some(looks),
    ),
  )
}

/// `wearer` with the spells the character collected (mounts, vanity pets, riding licences) in its
/// ability book, which type 214 reads.
pub fn with_collected(
  wearer wearer: Wearer,
  collected collected: List(ability_book.Collected),
) -> Wearer {
  let book = ability_book.with_collected(book: wearer.checker.book, collected:)
  Wearer(..wearer, checker: prerequisite.Checker(..wearer.checker, book:))
}

/// The wearer of a character with these facts at a world and zone: its faction and level, the
/// facts the prerequisites read (race and class among them, and the world and the zone with its
/// parents), the class's item proficiencies and the checker of what it holds (`checker_of`),
/// built at the same level.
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
  items items: List(store.HeldItem),
  materials materials: List(store.HeldMaterial),
  tradeskills tradeskills: List(store.HeldTradeskill),
  achievements achievements: List(store.HeldAchievement),
  loadout loadout: Loadout,
  open_sets open_sets: List(Int),
) -> Wearer {
  Wearer(
    faction_id:,
    level:,
    player: prerequisite.player_of(
      tables:,
      race_id:,
      class_id:,
      path:,
      gender:,
      world_id:,
      zone:,
      level:,
      true_level: level,
      open_sets:,
    ),
    item_proficiencies: character_state.item_proficiencies(tables:, class_id:),
    checker: checker_of(
      tables:,
      level:,
      items:,
      materials:,
      tradeskills:,
      achievements:,
      loadout:,
    ),
  )
}

/// What a character of this level holds that the checks read: the items it holds, its ability
/// bag at its level (with the House item when it owns a residence), its tradeskill tiers and its
/// achievements, which are always a copy (`Some`), however few it holds.
pub fn checker_of(
  tables tables: table_store.Tables,
  level level: Int,
  items items: List(store.HeldItem),
  materials materials: List(store.HeldMaterial),
  tradeskills tradeskills: List(store.HeldTradeskill),
  achievements achievements: List(store.HeldAchievement),
  loadout loadout: Loadout,
) -> prerequisite.Checker {
  prerequisite.Checker(
    items:,
    materials:,
    book: ability_book.bag(loadout:, level:),
    world_difficulty: prerequisite.world_difficulty,
    // Nothing this checker answers for asks for a duel. Quests, paths and achievements read it
    // too (`character_step.asker_from`). Of the client's tables with a prerequisite column,
    // Prerequisite, Proxy, SummonMount and the Spell4 ones aside, only Creature2 42282 and
    // 42359 name a Prerequisite row with a type 204 condition (16610, for an animation).
    in_duel: False,
    healthy_gaming_state: prerequisite.healthy_gaming_state,
    tradeskill_tiers: tradeskill_book.tiers(book: tradeskills, tables:),
    bar: None,
    achievements: Some(achievement_book.view(tables:, held: achievements)),
    generic_unlocks: None,
    looks: None,
    amps: None,
    entitlements: None,
  )
}
