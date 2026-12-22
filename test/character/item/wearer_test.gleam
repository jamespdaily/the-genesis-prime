//// The wearer the equip checks read, built from the plain facts it holds
//// (`genesis_prime/character/item/wearer`). Expected values come from these places.
//// - `Prerequisite.prerequisiteTypeId.1`: the unit's level the checks read is the player's, and
////   the connection makes the unit's level the character's (`wearer.gleam`), so the wearer's
////   level and its player's level are one number.
//// - The Class table (fixture rows 2 and 4): `startingItemProficiencies` 66 (0x42) for the
////   Engineer and 260 for the Medic, the masks the reward choices and the equip check read.
//// - The WorldZone table (fixture rows 648, 35, 1411, 1305, 1304): the parents the client's zone
////   check walks (`0x1403c92e0`), the zone first.
//// - `prerequisite.Checker`'s doc: the items the player holds, the ability bag with the Recall
////   item (Spell4Base 7575) and the House item (22919) only for a residence, the tier of each
////   active tradeskill by its experience (TradeskillTier rows 1 and 2 of tradeskill 1 need 0
////   and 270), and a copy of the achievements, whose absence is a different check.

import genesis_prime/character/item/equip_requirement.{type Wearer}
import genesis_prime/character/item/wearer
import genesis_prime/data/table/id.{ClassId, Item2Id, RaceId, Spell4BaseId}
import genesis_prime/data/table/loader/store as table_store
import genesis_prime/platform/store/store
import genesis_prime/shared/spell/ability_book
import gleam/dict
import gleam/list
import gleam/option.{None, Some}
import qcheck
import shared/spell/ability_book_support
import support/fixture_tables
import tools/owned_test

/// The wearer of a Human at a faction, world and zone, holding nothing, with the loadout of
/// its class.
fn wearing(
  tables tables: table_store.Tables,
  faction_id faction_id: Int,
  class_id class_id: Int,
  level level: Int,
  world_id world_id: Int,
  zone zone: Int,
) -> Wearer {
  wearer.of(
    open_sets: [],
    tables:,
    faction_id:,
    level:,
    race_id: RaceId(1),
    class_id: ClassId(class_id),
    path: 3,
    gender: 1,
    world_id:,
    zone:,
    items: [],
    house_item: False,
    tradeskills: [],
    achievements: [],
    loadout: ability_book_support.loadout_of(tables:, class_id:),
    materials: [],
  )
}

/// The wearer of a Dominion Human at world 426, zone 648, holding nothing.
fn exiled(
  tables tables: table_store.Tables,
  class_id class_id: Int,
  level level: Int,
) -> Wearer {
  wearing(tables:, faction_id: 167, class_id:, level:, world_id: 426, zone: 648)
}

pub fn a_wearer_holds_each_fact_it_is_given_test() -> Nil {
  // deadline: 5 s measured
  use <- owned_test.run(60_000)
  let tables = fixture_tables.shared()
  let engineer = exiled(tables:, class_id: 2, level: 7)
  assert engineer.faction_id == 167 as "the faction is the one given"
  assert engineer.level == 7 as "the level is the one given"
  assert engineer.player.level == 7
    as "the player the prerequisites read has the same level"
  assert engineer.player.race_id == 1 as "the race is the one given"
  assert engineer.player.class_id == 2 as "the class is the one given"
  assert engineer.player.path == 3 as "the path is the one given"
  assert engineer.player.gender == 1 as "the gender is the one given"
  assert engineer.player.world_id == 426 as "the world is the one given"
  assert engineer.player.zones == [648, 35]
    as "the zone and its parent, the zone first (WorldZone 648 has parent 35)"
  assert engineer.item_proficiencies == 0x42
    as "the Engineer's Class.startingItemProficiencies is 66"
  assert exiled(tables:, class_id: 4, level: 7).item_proficiencies == 260
    as "the Medic's Class.startingItemProficiencies is 260"
  let upper =
    wearing(
      tables:,
      faction_id: 166,
      class_id: 2,
      level: 1,
      world_id: 870,
      zone: 1411,
    )
  assert upper.player.zones == [1411, 1305, 1304]
    as "a zone with two parents walks to the top (WorldZone 1411, 1305, 1304)"
  assert upper.faction_id == 166 && upper.player.world_id == 870
    as "another faction and world are held as given"
}

pub fn a_wearers_level_and_its_players_level_are_one_number_test() -> Nil {
  // deadline: 5 s measured
  use <- owned_test.run(60_000)
  let tables = fixture_tables.shared()
  qcheck.given(qcheck.bounded_int(from: 1, to: 50), fn(level) {
    let built = exiled(tables:, class_id: 4, level:)
    assert built.level == level && built.player.level == level
      as "the wearer's level and its player's level are the level given"
    let bag =
      ability_book.bag(
        loadout: ability_book_support.loadout_of(tables:, class_id: 4),
        level:,
        house_item: False,
      )
    assert built.checker.book == bag
      as "the checker's ability bag is the class's bag at that same level (the Medic's bag grows with the level: SpellLevel rows at levels 6 and above)"
  })
}

pub fn the_checker_holds_what_the_character_holds_test() -> Nil {
  // deadline: 5 s measured
  use <- owned_test.run(60_000)
  let tables = fixture_tables.shared()
  let engineer = ability_book_support.loadout_of(tables:, class_id: 2)
  let checker = fn(items, house_item, tradeskills, achievements) {
    wearer.checker_of(
      tables:,
      level: 1,
      items:,
      house_item:,
      tradeskills:,
      achievements:,
      loadout: engineer,
      materials: [],
    )
  }
  let held =
    store.HeldItem(
      item_guid: 41,
      item2_id: Item2Id(84_957),
      location: 1,
      bag_index: 3,
      stack_count: 1,
      words: store.ItemWords(
        random_stats: 0,
        charges: 0,
        item_flags: 0,
        expires_at_unix_ms: None,
        refund: None,
      ),
    )
  assert checker([held], False, [], []).items == [held]
    as "the items the character holds are the checker's items"
  assert checker([], False, [], []).items == [] as "none held is none"
  let recall = Spell4BaseId(7575)
  let house = Spell4BaseId(22_919)
  let without = checker([], False, [], []).book
  assert list.contains(without, recall) && !list.contains(without, house)
    as "the bag holds the Recall item and no House item for a character with no residence"
  assert list.contains(checker([], True, [], []).book, house)
    as "the House item is in the bag of a character with a residence"
  assert list.length(without) > 1
    as "the bag holds the class's own abilities as well"
  let trades = [
    store.HeldTradeskill(tradeskill_id: 1, experience: 300, active: True),
    store.HeldTradeskill(tradeskill_id: 2, experience: 900, active: False),
  ]
  assert checker([], False, trades, []).tradeskill_tiers
    == dict.from_list([#(1, 2)])
    as "an active tradeskill holds the tier its experience reaches (300 is past 270), and an inactive one has no entry"
  assert checker([], False, [], []).achievements == Some(dict.new())
    as "a character with no achievement still holds a copy of them, so a condition on one is read"
}
