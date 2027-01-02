//// Prerequisite rows for tests that check a prerequisite
//// (`genesis_prime/shared/quest/prerequisite`), built as the client's table holds them.

import genesis_prime/character/quest/quest_log.{type QuestLog}
import genesis_prime/data/message/achievement_entry.{AchievementEntry}
import genesis_prime/data/message/public_event_objective_status.{
  type PublicEventObjectiveStatus,
}
import genesis_prime/data/table/creature2
import genesis_prime/data/table/dye_color_ramp
import genesis_prime/data/table/id.{
  type PrerequisiteId, type Spell4BaseId, Creature2Id, EldanAugmentationId,
  Item2Id, PrerequisiteId, PublicEventId, PublicEventObjectiveId, Spell4BaseId,
  Spell4Id,
}
import genesis_prime/data/table/loader/store as table_store
import genesis_prime/data/table/positional_requirement
import genesis_prime/data/table/prerequisite as prerequisite_table
import genesis_prime/data/table/target_group
import genesis_prime/data/table/tradeskill_tier
import genesis_prime/data/table/world_location2
import genesis_prime/platform/store/store.{type HeldItem, HeldItem}
import genesis_prime/shared/combat/area.{type Pose, Point, Pose}
import genesis_prime/shared/public_event/goals
import genesis_prime/shared/public_event/news.{
  type News, type ObjectiveNews, Joined, ObjectiveNews, Snapshot,
}
import genesis_prime/shared/quest/prerequisite.{
  type Checker, type CreatureFacts, type FirstUnit, type Player,
  type Prerequisite, type Subject, Checker, CreatureFacts, Factions, Player,
  Subject, Vital,
}
import genesis_prime/shared/quest/quest_row.{type Quest, type QuestRowError}
import genesis_prime/shared/quest/quest_view.{type QuestView}
import genesis_prime/shared/quest/visibility
import genesis_prime/shared/spell/lasting
import gleam/dict
import gleam/int
import gleam/list
import gleam/option.{type Option, None, Some}
import gleam/result
import gleam/set
import support/character_tables
import support/fixture_tables
import support/item_builder
import support/quest_support

/// A Prerequisite row with these conditions, as (type, comparison, objectId,
/// value), and these flags.
pub fn row(
  id id: Int,
  flags flags: Int,
  conditions conditions: List(#(Int, Int, Int, Int)),
) -> prerequisite_table.Prerequisite {
  let at = fn(index) {
    case list.drop(conditions, index) {
      [condition, ..] -> condition
      [] -> #(0, 0, 0, 0)
    }
  }
  let #(type0, comparison0, object0, value0) = at(0)
  let #(type1, comparison1, object1, value1) = at(1)
  let #(type2, comparison2, object2, value2) = at(2)
  prerequisite_table.Prerequisite(
    id:,
    flags:,
    prerequisite_type_id0: type0,
    prerequisite_type_id1: type1,
    prerequisite_type_id2: type2,
    prerequisite_comparison_id0: comparison0,
    prerequisite_comparison_id1: comparison1,
    prerequisite_comparison_id2: comparison2,
    object_id0: object0,
    object_id1: object1,
    object_id2: object2,
    value0:,
    value1:,
    value2:,
    localized_text_id_failure: 0,
  )
}

/// Whether the Prerequisite row `row_id` of the tables holds a condition of the type, itself or
/// in a row it nests (`Prerequisite.prerequisiteTypeId.11`); a row met twice on one path is
/// not followed again, and a row the tables lack holds nothing.
pub fn reaches(
  tables tables: table_store.Tables,
  type_id type_id: Int,
  row_id row_id: Int,
) -> Bool {
  reaches_below(tables:, type_id:, row_id:, seen: [])
}

fn reaches_below(
  tables tables: table_store.Tables,
  type_id type_id: Int,
  row_id row_id: Int,
  seen seen: List(Int),
) -> Bool {
  case
    list.contains(seen, row_id),
    prerequisite_table.get(tables:, id: PrerequisiteId(row_id))
  {
    True, _ | _, Error(Nil) -> False
    False, Ok(row) ->
      list.any(prerequisite.kept_conditions(row:), fn(condition) {
        condition.0 == type_id
        || {
          condition.0 == prerequisite.nested_type
          && reaches_below(tables:, type_id:, row_id: condition.2, seen: [
            row_id,
            ..seen
          ])
        }
      })
  }
}

/// A condition type the server does not read: the lowest of 1 to 300 that
/// `prerequisite.is_read` refuses.
pub fn unread_type() -> Int {
  let lowest =
    int.range(from: 300, to: 0, with: 0, run: fn(lowest, type_id) {
      case prerequisite.is_read(type_id:) {
        True -> lowest
        False -> type_id
      }
    })
  assert lowest > 0 as "some condition type below 301 is not read"
  lowest
}

/// The prerequisite of a row with one condition, as (type, comparison, objectId,
/// value), under AND.
pub fn single(
  id id: Int,
  condition condition: #(Int, Int, Int, Int),
) -> Prerequisite {
  loaded(id:, rows: [row(id:, flags: 0, conditions: [condition])])
}

/// The PositionalRequirement rows of a planted table that holds none.
pub fn no_arcs() -> fn(Int) ->
  Result(positional_requirement.PositionalRequirement, Nil) {
  fn(_) { Error(Nil) }
}

/// The prerequisite with this id as `load` makes it from rows held in memory: the
/// planted table is these rows, and it holds no PositionalRequirement row.
pub fn load_from(
  id id: Int,
  rows rows: List(prerequisite_table.Prerequisite),
) -> Result(Prerequisite, prerequisite.LoadError) {
  load_with_arcs(id:, rows:, arcs: [])
}

/// The TradeskillTier lookup of a planted table that holds no row: every tier id is
/// unknown to the client.
pub fn no_tiers() -> fn(Int) -> Result(tradeskill_tier.TradeskillTier, Nil) {
  fn(_) { Error(Nil) }
}

/// The Quest2 lookup of a planted table that holds no quest: every quest is unknown to
/// the client.
pub fn no_quests() -> fn(Int) -> Result(Quest, QuestRowError) {
  fn(_) { Error(quest_row.NoQuestRow) }
}

/// A TradeskillTier row: its id, the tradeskill it names and the tier it stands for, as
/// the client's table holds them (`table_rows -- TradeskillTier 1`: tradeSkillId 1, tier 1).
pub fn tier_row(
  id id: Int,
  tradeskill tradeskill: Int,
  tier tier: Int,
) -> tradeskill_tier.TradeskillTier {
  tradeskill_tier.TradeskillTier(
    id:,
    trade_skill_id: tradeskill,
    tier:,
    required_xp: 0,
    learn_xp: 0,
    craft_xp: 0,
    first_craft_xp: 0,
    quest_xp: 0,
    fail_xp: 0,
    item_level_min: 0,
    max_additives: 0,
    relearn_cost: 0,
    achievement_category_id: 0,
  )
}

/// The TradeskillTier rows of a planted table that `load_from` and its kin read, as the
/// client's table holds them (`table_rows -- TradeskillTier 1 2 3 9`): row 1 is tradeskill
/// 1 at tier 1, rows 2 and 3 the same tradeskill at tiers 2 and 3, row 9 tradeskill 12 at
/// tier 1.
pub fn planted_tiers() -> List(tradeskill_tier.TradeskillTier) {
  [
    tier_row(id: 1, tradeskill: 1, tier: 1),
    tier_row(id: 2, tradeskill: 1, tier: 2),
    tier_row(id: 3, tradeskill: 1, tier: 3),
    tier_row(id: 9, tradeskill: 12, tier: 1),
  ]
}

/// The same, whose type 108 conditions find their PositionalRequirement rows among
/// `arcs`, as the client's table holds them (`table_rows -- PositionalRequirement 53`).
pub fn load_with_arcs(
  id id: Int,
  rows rows: List(prerequisite_table.Prerequisite),
  arcs arcs: List(positional_requirement.PositionalRequirement),
) -> Result(Prerequisite, prerequisite.LoadError) {
  load_with(id:, rows:, arcs:, quests: no_quests())
}

/// The same, whose quest conditions find their quests through `quests`.
pub fn load_with(
  id id: Int,
  rows rows: List(prerequisite_table.Prerequisite),
  arcs arcs: List(positional_requirement.PositionalRequirement),
  quests quests: fn(Int) -> Result(Quest, QuestRowError),
) -> Result(Prerequisite, prerequisite.LoadError) {
  load_all(
    id:,
    rows:,
    arcs:,
    quests:,
    tiers: planted_tiers(),
    groups: [],
    locations: [],
  )
}

/// The same, whose type 19 conditions find their TradeskillTier rows among `tiers`.
pub fn load_with_tiers(
  id id: Int,
  rows rows: List(prerequisite_table.Prerequisite),
  tiers tiers: List(tradeskill_tier.TradeskillTier),
) -> Result(Prerequisite, prerequisite.LoadError) {
  load_all(
    id:,
    rows:,
    arcs: [],
    quests: no_quests(),
    tiers:,
    groups: [],
    locations: [],
  )
}

/// The same, whose type 44 conditions find their TargetGroup rows among `groups`.
pub fn load_with_groups(
  id id: Int,
  rows rows: List(prerequisite_table.Prerequisite),
  groups groups: List(target_group.TargetGroup),
) -> Result(Prerequisite, prerequisite.LoadError) {
  load_all(
    id:,
    rows:,
    arcs: [],
    quests: no_quests(),
    tiers: planted_tiers(),
    groups:,
    locations: [],
  )
}

/// A TargetGroup row: its id, its type and its data words (the rest are 0), as the
/// client's table holds them.
pub fn group_row(
  id id: Int,
  type_ type_: Int,
  words words: List(Int),
) -> target_group.TargetGroup {
  let at = fn(index) {
    case list.drop(words, index) {
      [word, ..] -> word
      [] -> 0
    }
  }
  target_group.TargetGroup(
    id:,
    localized_text_id_display_string: 0,
    type_:,
    data0: at(0),
    data1: at(1),
    data2: at(2),
    data3: at(3),
    data4: at(4),
    data5: at(5),
    data6: at(6),
  )
}

/// The TargetGroup lookup of a planted table that holds no row: every group id is
/// unknown to the client.
pub fn no_groups() -> fn(Int) -> Result(target_group.TargetGroup, Nil) {
  fn(_) { Error(Nil) }
}

/// The WorldLocation2 lookup of a planted table that holds no row: every location id is
/// unknown to the client.
pub fn no_locations() -> fn(Int) -> Result(world_location2.WorldLocation2, Nil) {
  fn(_) { Error(Nil) }
}

/// A WorldLocation2 row: its id, world, radius and position (x, height, z), as the client's
/// table holds them; the vertical distance, facing and zone are not read by a type 16 check.
pub fn location_row(
  id id: Int,
  world world: Int,
  radius radius: Float,
  at at: #(Float, Float, Float),
) -> world_location2.WorldLocation2 {
  world_location2.WorldLocation2(
    id:,
    radius:,
    max_vertical_distance: 0.0,
    position0: at.0,
    position1: at.1,
    position2: at.2,
    facing0: 0.0,
    facing1: 0.0,
    facing2: 0.0,
    facing3: 0.0,
    world_id: world,
    world_zone_id: 0,
    phases: 0,
  )
}

/// The same, whose type 16 conditions find their WorldLocation2 rows among `locations`.
pub fn load_with_locations(
  id id: Int,
  rows rows: List(prerequisite_table.Prerequisite),
  locations locations: List(world_location2.WorldLocation2),
) -> Result(Prerequisite, prerequisite.LoadError) {
  load_all(
    id:,
    rows:,
    arcs: [],
    quests: no_quests(),
    tiers: planted_tiers(),
    groups: [],
    locations:,
  )
}

/// Lookups of a planted table that holds nothing: a test names the one it plants with
/// `Lookups(..no_lookups(), rows: ...)`.
pub fn no_lookups() -> prerequisite.Lookups {
  prerequisite.Lookups(
    rows: fn(_) { Error(Nil) },
    arcs: no_arcs(),
    quests: no_quests(),
    tiers: no_tiers(),
    groups: no_groups(),
    locations: no_locations(),
    ramps: fn(_) { Error(Nil) },
    dye_entries: fn(_) { Error(Nil) },
  )
}

fn load_all(
  id id: Int,
  rows rows: List(prerequisite_table.Prerequisite),
  arcs arcs: List(positional_requirement.PositionalRequirement),
  quests quests: fn(Int) -> Result(Quest, QuestRowError),
  tiers tiers: List(tradeskill_tier.TradeskillTier),
  groups groups: List(target_group.TargetGroup),
  locations locations: List(world_location2.WorldLocation2),
) -> Result(Prerequisite, prerequisite.LoadError) {
  prerequisite.load(
    id: PrerequisiteId(id),
    lookups: prerequisite.Lookups(
      rows: fn(wanted) { list.find(rows, fn(row) { row.id == wanted.value }) },
      arcs: fn(wanted) { list.find(arcs, fn(arc) { arc.id == wanted }) },
      quests:,
      tiers: fn(wanted) { list.find(tiers, fn(tier) { tier.id == wanted }) },
      groups: fn(wanted) { list.find(groups, fn(group) { group.id == wanted }) },
      locations: fn(wanted) {
        list.find(locations, fn(location) { location.id == wanted })
      },
      ramps: fn(_) { Error(Nil) },
      dye_entries: fn(_) { Error(Nil) },
    ),
  )
}

/// A DyeColorRamp row: its id and its prerequisiteId, the rest 0 (the rule reads only these two
/// columns, `0x1403c16e0`).
pub fn ramp_row(
  id id: Int,
  prerequisite_id prerequisite_id: Int,
) -> dye_color_ramp.DyeColorRamp {
  dye_color_ramp.DyeColorRamp(
    id:,
    flags: 0,
    localized_text_id_name: 0,
    ramp_index: 0,
    cost_multiplier: 0.0,
    component_map_enum: 0,
    prerequisite_id:,
  )
}

/// Five DyeColorRamp rows of the client's table (`DyeColorRamp.txt`: ramps 2, 357 and 362 name
/// no prerequisite; 355 names Prerequisite 39265 and 371 names 39251).
pub fn planted_ramps() -> List(dye_color_ramp.DyeColorRamp) {
  [
    ramp_row(id: 2, prerequisite_id: 0),
    ramp_row(id: 357, prerequisite_id: 0),
    ramp_row(id: 362, prerequisite_id: 0),
    ramp_row(id: 355, prerequisite_id: 39_265),
    ramp_row(id: 371, prerequisite_id: 39_251),
  ]
}

/// The GenericUnlockEntry ids of type 1 for those ramps, as (ramp id, entry id): the entry whose
/// unlockObject is the ramp (`GenericUnlockEntry.txt`: entry 101 unlocks ramp 2, 63 ramp 357,
/// 24 ramp 362, 98 ramp 355 and 84 ramp 371).
pub fn planted_dye_entries() -> List(#(Int, Int)) {
  [#(2, 101), #(357, 63), #(362, 24), #(355, 98), #(371, 84)]
}

/// The prerequisite with this id as `load` makes it from rows held in memory, whose type 245
/// conditions find these DyeColorRamp rows and these entries (ramp id, entry id).
pub fn load_with_dyes(
  id id: Int,
  rows rows: List(prerequisite_table.Prerequisite),
  ramps ramps: List(dye_color_ramp.DyeColorRamp),
  entries entries: List(#(Int, Int)),
) -> Result(Prerequisite, prerequisite.LoadError) {
  prerequisite.load(
    id: PrerequisiteId(id),
    lookups: prerequisite.Lookups(
      ..no_lookups(),
      rows: fn(wanted: PrerequisiteId) {
        list.find(rows, fn(row) { row.id == wanted.value })
      },
      ramps: fn(wanted) { list.find(ramps, fn(ramp) { ramp.id == wanted }) },
      dye_entries: fn(wanted) {
        list.find(entries, fn(entry) { entry.0 == wanted })
        |> result.map(fn(entry) { entry.1 })
      },
    ),
  )
}

/// A prerequisite of one condition, as (type, comparison, objectId, value), on the planted ramps,
/// entries and ramp prerequisites.
pub fn dye_single(condition condition: #(Int, Int, Int, Int)) -> Prerequisite {
  let assert Ok(loaded) =
    load_with_dyes(
      id: 1,
      rows: [
        row(id: 1, flags: 0, conditions: [condition]),
        ..planted_ramp_prerequisites()
      ],
      ramps: planted_ramps(),
      entries: planted_dye_entries(),
    )
    as "the planted dye rows load"
  loaded
}

/// The subject whose checker holds exactly these GenericUnlockEntry ids, and the items the
/// subject's checker held before, if it had one.
pub fn unlocking(
  subject subject: Subject,
  entries entries: List(Int),
) -> Subject {
  Subject(
    ..subject,
    checker: option.Some(
      Checker(
        ..option.unwrap(subject.checker, empty_checker()),
        generic_unlocks: option.Some(set.from_list(entries)),
      ),
    ),
  )
}

/// The planted rows of the two prerequisites the ramps 355 and 371 name: one type 270
/// condition of comparison 4 each, with the values the client's rows hold (`table_rows --
/// Prerequisite 39265 39251`: 210000 and 18000).
pub fn planted_ramp_prerequisites() -> List(prerequisite_table.Prerequisite) {
  [
    row(id: 39_265, flags: 0, conditions: [#(270, 4, 0, 210_000)]),
    row(id: 39_251, flags: 0, conditions: [#(270, 4, 0, 18_000)]),
  ]
}

/// The same, which must load.
pub fn loaded(
  id id: Int,
  rows rows: List(prerequisite_table.Prerequisite),
) -> Prerequisite {
  loaded_with_arcs(id:, rows:, arcs: [])
}

/// The same with the arcs, which must load.
pub fn loaded_with_arcs(
  id id: Int,
  rows rows: List(prerequisite_table.Prerequisite),
  arcs arcs: List(positional_requirement.PositionalRequirement),
) -> Prerequisite {
  let assert Ok(loaded) = load_with_arcs(id:, rows:, arcs:)
    as "the rows held in memory load: every id they name has a row"
  loaded
}

/// The Prerequisite row of this id from these tables, loaded as the plan loads it, with
/// every row it nests.
pub fn from_tables(
  tables tables: table_store.Tables,
  row row: Int,
) -> Result(Prerequisite, prerequisite.LoadError) {
  prerequisite.load(
    id: PrerequisiteId(row),
    lookups: prerequisite.lookups_of(tables:),
  )
}

/// The client's Prerequisite row of this id from the committed rows, loaded as the plan
/// loads it, with every row it nests.
pub fn fixture_row(row row: Int) -> Prerequisite {
  let assert Ok(loaded) = from_tables(tables: fixture_tables.shared(), row:)
    as "the committed rows hold the prerequisite and what it reads"
  loaded
}

/// The prerequisite of a row that holds no nested row and no type 108 condition.
pub fn prerequisite_of(
  row row: prerequisite_table.Prerequisite,
) -> Prerequisite {
  loaded(id: row.id, rows: [row])
}

/// The prerequisite of a row whose type 108 conditions find their PositionalRequirement
/// rows among `arcs`.
pub fn prerequisite_of_arcs(
  row row: prerequisite_table.Prerequisite,
  arcs arcs: List(positional_requirement.PositionalRequirement),
) -> Prerequisite {
  loaded_with_arcs(id: row.id, rows: [row], arcs:)
}

/// A PositionalRequirement row: its id, angleCenter, angleRange and flags.
pub fn arc_row(
  id id: Int,
  center center: Int,
  range range: Int,
  flags flags: Int,
) -> positional_requirement.PositionalRequirement {
  positional_requirement.PositionalRequirement(
    id:,
    angle_center: center,
    angle_range: range,
    flags:,
  )
}

/// Row 53 of the client's PositionalRequirement table: the 140 degrees behind the first
/// unit (`table_rows -- PositionalRequirement 53`: angleCenter 180, angleRange 140,
/// flags 0).
pub fn behind_arc() -> positional_requirement.PositionalRequirement {
  arc_row(id: 53, center: 180, range: 140, flags: 0)
}

/// A subject holding these nodes (spell, caster, stack count), whose second unit is
/// `second_unit`, out of combat, with no vital, difficulty, stealth or roll.
pub fn holding(
  held held: List(#(Int, Int, Int)),
  second_unit second_unit: Option(Int),
) -> Subject {
  Subject(
    under: list.map(held, fn(node) {
      lasting.Held(
        spell4_id: Spell4Id(node.0),
        caster: node.1,
        count: node.2,
        groups: [],
      )
    }),
    second_unit:,
    in_combat: False,
    vitals: dict.new(),
    rolls: [],
    difficulty: None,
    stealthed: None,
    dead: None,
    cc_states: None,
    state_flags: None,
    effects_held: None,
    resource_slots: None,
    positions: prerequisite.NotPlaced,
    factions: None,
    player: None,
    quests: None,
    creature_index: None,
    height: None,
    seen: prerequisite.WholeUnit,
    checker: None,
    first_unit: prerequisite.TheChecker,
    goals: goals.none(),
    open_interactions: None,
    surroundings: None,
  )
}

/// The subject with the checker's own game object these hold: the Item2 ids held
/// at a location, as (item2 id, location), the Spell4Base ids of the ability book
/// and the world difficulty.
pub fn checked_by(
  subject subject: Subject,
  items items: List(#(Int, Int)),
  book book: List(Int),
  world_difficulty world_difficulty: Int,
) -> Subject {
  Subject(
    ..subject,
    checker: option.Some(checker(items:, book:, world_difficulty:)),
  )
}

/// The twelve slots of a bar (or more), slot 0 first, for these Spell4Base ids: 0 is an empty slot.
pub fn bar_slots(ids ids: List(Int)) -> List(Option(Spell4BaseId)) {
  list.map(ids, fn(id) {
    case id {
      0 -> None
      id -> option.Some(Spell4BaseId(id))
    }
  })
}

/// The subject whose checker holds only this bar: the Spell4Base ids of its slots, slot 0 first, 0
/// for an empty slot.
pub fn barred(subject subject: Subject, bar bar: List(Int)) -> Subject {
  barred_by_slots(subject:, slots: bar_slots(ids: bar))
}

/// The subject whose checker holds only this bar, as the copy of the active set gives it.
pub fn barred_by_slots(
  subject subject: Subject,
  slots slots: List(Option(Spell4BaseId)),
) -> Subject {
  Subject(
    ..subject,
    checker: option.Some(Checker(..empty_checker(), bar: option.Some(slots))),
  )
}

/// The subject whose checker holds only these AMPs (EldanAugmentation ids) in the active set.
pub fn amped(subject subject: Subject, amps amps: List(Int)) -> Subject {
  Subject(
    ..subject,
    checker: option.Some(
      Checker(
        ..empty_checker(),
        amps: option.Some(list.map(amps, EldanAugmentationId)),
      ),
    ),
  )
}

/// The same subject with this first unit.
pub fn of_unit(subject subject: Subject, unit unit: FirstUnit) -> Subject {
  Subject(..subject, first_unit: unit)
}

/// A checker holding these items (Item2 id, location), this ability book and this
/// world difficulty.
pub fn checker(
  items items: List(#(Int, Int)),
  book book: List(Int),
  world_difficulty world_difficulty: Int,
) -> Checker {
  Checker(
    items: list.index_map(items, fn(item, index) { held(item:, index:) }),
    book: list.map(book, Spell4BaseId),
    world_difficulty:,
    in_duel: False,
    healthy_gaming_state: 0,
    tradeskill_tiers: dict.new(),
    bar: None,
    achievements: None,
    generic_unlocks: None,
    looks: None,
    amps: None,
    entitlements: None,
    materials: [],
  )
}

/// The same subject, whose checker holds these entitlement counts, as (Entitlement id, count),
/// and nothing else.
pub fn entitled(
  subject subject: Subject,
  counts counts: List(#(Int, Int)),
) -> Subject {
  Subject(
    ..subject,
    checker: option.Some(
      Checker(
        ..checker(items: [], book: [], world_difficulty: 0),
        entitlements: option.Some(dict.from_list(counts)),
      ),
    ),
  )
}

/// The same subject, whose checker holds these tiers, as (tradeskill id, tier), and nothing
/// else.
pub fn taught(
  subject subject: Subject,
  tiers tiers: List(#(Int, Int)),
) -> Subject {
  Subject(..subject, checker: option.Some(taught_checker(tiers:)))
}

/// A checker that holds nothing but these tiers, as (tradeskill id, tier).
pub fn taught_checker(tiers tiers: List(#(Int, Int))) -> Checker {
  Checker(..empty_checker(), tradeskill_tiers: dict.from_list(tiers))
}

/// A checker that holds nothing but these achievement entries, as (Achievement id, word a,
/// word b, completion FILETIME): what the server sent in 0x00AE and nothing else.
pub fn achievement_checker(
  entries entries: List(#(Int, Int, Int, Int)),
) -> Checker {
  Checker(
    ..empty_checker(),
    achievements: option.Some(
      dict.from_list(
        list.map(entries, fn(entry) {
          #(
            entry.0,
            AchievementEntry(
              achievement_id: entry.0,
              word_a: entry.1,
              word_b: entry.2,
              completed_filetime: entry.3,
            ),
          )
        }),
      ),
    ),
  )
}

/// The same subject, whose checker holds these achievement entries and nothing else.
pub fn with_achievements(
  subject subject: Subject,
  entries entries: List(#(Int, Int, Int, Int)),
) -> Subject {
  Subject(..subject, checker: option.Some(achievement_checker(entries:)))
}

fn held(item item: #(Int, Int), index index: Int) -> HeldItem {
  HeldItem(
    ..item_builder.held_item(),
    item_guid: index + 1,
    item2_id: Item2Id(item.0),
    location: item.1,
    bag_index: index,
    stack_count: 1,
  )
}

/// A checker that holds nothing, on world difficulty 0.
pub fn empty_checker() -> Checker {
  checker(items: [], book: [], world_difficulty: 0)
}

/// The subject of a unit the caster struck, known by its place alone, which the
/// caster's casts do not hold anything on.
pub fn struck(
  first first: option.Option(Pose),
  second second: Pose,
  player player: Player,
  quests quests: QuestView,
) -> Subject {
  prerequisite.of_struck(
    first:,
    second:,
    player:,
    quests:,
    unit: prerequisite.UnknownUnit,
    caster_unit: 1,
    under: [],
    checker: empty_checker(),
    goals: goals.none(),
  )
}

/// The row checked against the subject.
pub fn check(
  row row: prerequisite_table.Prerequisite,
  subject subject: Subject,
) -> prerequisite.Verdict {
  prerequisite.check(prerequisite: loaded(id: row.id, rows: [row]), subject:)
}

/// What the prerequisite with one condition, id 1, gives for the subject.
pub fn verdict(
  condition condition: #(Int, Int, Int, Int),
  subject subject: Subject,
) -> prerequisite.Verdict {
  prerequisite.check(prerequisite: single(id: 1, condition:), subject:)
}

/// A subject that is the default player at this level (the formula level, override folded in)
/// and this true level.
pub fn player_at(level level: Int, true_level true_level: Int) -> Subject {
  of_player(player: Player(..player(), level:, true_level:))
}

/// A subject that is this player, the first unit being the checker.
pub fn of_player(player player: Player) -> Subject {
  Subject(..holding(held: [], second_unit: None), player: option.Some(player))
}

/// The verdicts of comparisons 1 to 6 of this type on this object and value.
pub fn comparisons(
  type_id type_id: Int,
  object_id object_id: Int,
  value value: Int,
  subject subject: Subject,
) -> List(prerequisite.Verdict) {
  list.map([1, 2, 3, 4, 5, 6], fn(code) {
    verdict(condition: #(type_id, code, object_id, value), subject:)
  })
}

/// A player of race 3, class 5, level 20, path 1 (Settler), gender 1, in World
/// 870 and in zone 1411 under 1305 under 1304.
pub fn player() -> Player {
  Player(
    open_sets: [],
    race_id: 3,
    class_id: 5,
    level: 20,
    true_level: 20,
    path: 1,
    gender: 1,
    world_id: 870,
    zones: [1411, 1305, 1304],
    planes: prerequisite.starting_planes,
    zone_flags: [],
  )
}

/// A creature of level 9 and class 23, with factions 1441 and 1500, out of combat, with 40
/// of 52 health, 2 of 3 Interrupt Armor, no shield maximum, difficulty 6 and the Creature2 row
/// 73464, struck by the unit 1.
pub fn creature_facts() -> CreatureFacts {
  CreatureFacts(
    player: Player(
      open_sets: [],
      race_id: 0,
      class_id: 23,
      level: 9,
      true_level: 9,
      path: 0,
      gender: 0,
      world_id: 3460,
      zones: [],
      planes: prerequisite.starting_planes,
      zone_flags: [],
    ),
    factions: Factions(current: 1441, base: 1500),
    in_combat: False,
    health: Vital(current: 40.0, maximum: 52.0),
    shield: Vital(current: 0.0, maximum: 0.0),
    armor: Vital(current: 2.0, maximum: 3.0),
    difficulty: 6,
    creature_id: 73_464,
    under: [],
    caster_unit: 1,
    creature: pose(x: 0.0, z: 0.0, yaw: 0.0),
    caster: None,
    dead: False,
    cc_states: [],
  )
}

/// A standing place: the point (`x`, `z`) facing `yaw`.
pub fn pose(x x: Float, z z: Float, yaw yaw: Float) -> Pose {
  Pose(at: Point(x:, z:), yaw:)
}

/// Every condition type from 1 to 300 that `prerequisite.is_read` refuses, lowest first.
pub fn unread_types() -> List(Int) {
  int.range(from: 300, to: 0, with: [], run: fn(unread, type_id) {
    case prerequisite.is_read(type_id:) {
      True -> unread
      False -> [type_id, ..unread]
    }
  })
}

/// A row with a condition of a type the server does not read.
pub fn unread_row() -> Prerequisite {
  single(id: 41_834, condition: #(unread_type(), 1, 10_518, 1))
}

/// The verdict each comparison gives for a condition whose subject is `satisfied` (a set
/// state, a held effect): 1 passes a satisfied one, 2 an unsatisfied one, and every other
/// comparison fails.
pub fn verdicts_by_comparison(
  satisfied satisfied: Bool,
) -> List(#(Int, prerequisite.Verdict)) {
  [
    #(0, prerequisite.Fails),
    #(1, case satisfied {
      True -> prerequisite.Passes
      False -> prerequisite.Fails
    }),
    #(2, case satisfied {
      True -> prerequisite.Fails
      False -> prerequisite.Passes
    }),
    #(3, prerequisite.Fails),
    #(4, prerequisite.Fails),
    #(5, prerequisite.Fails),
    #(6, prerequisite.Fails),
    #(7, prerequisite.Fails),
  ]
}

/// The subject of a press on this Creature2 row, alive, out of combat and holding no
/// effect, at the caster's own place, whose checker holds this book.
pub fn pressed_creature(
  creature_id creature_id: Int,
  book book: List(Int),
) -> Subject {
  let origin = pose(x: 0.0, z: 0.0, yaw: 0.0)
  prerequisite.of_target(
    under: [],
    caster_unit: 7,
    in_combat: False,
    target: origin,
    caster: origin,
    quests: quest_support.view_of(rows: []),
    creature_id:,
    factions: prerequisite.Factions(current: 0, base: 0),
    dead: False,
    cc_states: [],
    health: None,
    checker: checker(items: [], book:, world_difficulty: 0),
    goals: goals.none(),
  )
}

/// A subject of each builder the rule has, by name: a caster, a pressed creature, a
/// struck unit, a wearer and a creature's attack.
pub fn every_builder() -> List(#(String, Subject)) {
  let origin = pose(x: 0.0, z: 0.0, yaw: 0.0)
  [
    #(
      "a caster",
      holding(held: [], second_unit: option.None)
        |> checked_by(items: [], book: [], world_difficulty: 0),
    ),
    #("a pressed creature", pressed_creature(creature_id: 15_727, book: [])),
    #(
      "a struck unit",
      struck(
        first: option.Some(origin),
        second: origin,
        player: player(),
        quests: quest_support.view_of(rows: []),
      ),
    ),
    #(
      "a wearer",
      prerequisite.of_wearer(
        factions: prerequisite.Factions(current: 0, base: 0),
        player: player(),
        checker: empty_checker(),
      ),
    ),
    #("a creature's attack", prerequisite.of_difficulty(difficulty: 1)),
    #(
      "a unit the check cannot name",
      of_unit(
        subject: holding(held: [], second_unit: option.None),
        unit: prerequisite.UnknownUnit,
      ),
    ),
  ]
}

/// Every subject the rule can be asked about: each builder's, and one that holds no unit and
/// no checker.
pub fn every_subject() -> List(#(String, Subject)) {
  [
    #(
      "a subject with no unit and no checker",
      holding(held: [], second_unit: option.None),
    ),
    ..every_builder()
  ]
}

/// Asserts the verdict of a one-condition prerequisite on every subject of `every_subject`;
/// `why` ends the failure message.
pub fn check_each_subject(
  condition condition: #(Int, Int, Int, Int),
  expected expected: prerequisite.Verdict,
  why why: String,
) -> Nil {
  list.each(every_subject(), fn(builder) {
    let #(name, subject) = builder
    assert verdict(condition:, subject:) == expected
      as {
        "type "
        <> int.to_string(condition.0)
        <> " on "
        <> name
        <> ", comparison "
        <> int.to_string(condition.1)
        <> ", objectId "
        <> int.to_string(condition.2)
        <> ", value "
        <> int.to_string(condition.3)
        <> ": "
        <> why
      }
  })
}

/// The Prerequisite row of the client's tables, which must load.
pub fn gate_of(tables tables: table_store.Tables, id id: Int) -> Prerequisite {
  let assert Ok(gate) = from_tables(tables:, row: id)
    as "the client's Prerequisite row loads"
  gate
}

/// A subject that holds no effect and is checked by a player holding nothing.
pub fn empty_handed_caster() -> Subject {
  holding(held: [], second_unit: option.None)
  |> checked_by(items: [], book: [], world_difficulty: 0)
}

/// The PublicEvent of Infestation, whose goals the tests of types 118 and 119 read.
pub const infestation = 95

/// The goal `id` as the map tells it, with its status and its count word.
pub fn goal(
  id id: Int,
  status status: PublicEventObjectiveStatus,
  count count: Int,
) -> ObjectiveNews {
  ObjectiveNews(
    id: PublicEventObjectiveId(id),
    status:,
    count:,
    needed: 1,
    counted: count,
    dynamic_required: 0,
    elapsed_ms: 0,
    place: option.None,
  )
}

/// The news that the player takes part in the event, with these goals.
pub fn joined(
  event_id event_id: Int,
  objectives objectives: List(ObjectiveNews),
) -> News {
  Joined(
    Snapshot(
      event_id: PublicEventId(event_id),
      team_id: 1,
      elapsed_ms: 0,
      objectives:,
      places: [],
    ),
  )
}

/// The goals held after the join of the event: a join names its event, so no goal's row is
/// looked up.
pub fn goals_held(
  event_id event_id: Int,
  objectives objectives: List(ObjectiveNews),
) -> goals.Goals {
  goals.told(
    goals: goals.none(),
    news: joined(event_id:, objectives:),
    event_of: fn(_) { Error(Nil) },
  )
}

/// The subject of a player told it takes part in Infestation with these goals.
pub fn told_of(
  subject subject: Subject,
  objectives objectives: List(ObjectiveNews),
) -> Subject {
  Subject(..subject, goals: goals_held(event_id: infestation, objectives:))
}

/// The ids of the prerequisites that fail for the subject in a check with no unit in it.
pub fn failing(
  prerequisites: List(Prerequisite),
  subject: prerequisite.Subject,
) -> set.Set(PrerequisiteId) {
  visibility.hidden(list.map(prerequisites, visibility.of_no_unit), subject)
  |> set.map(fn(key) { key.prerequisite_id })
}

/// Whether the player who holds this log is shown the fixture's creature, by its visibility
/// prerequisite alone.
pub fn creature_shown(creature_id creature_id: Int, log log: QuestLog) -> Bool {
  let tables = character_tables.shared()
  let assert Ok(creature) = creature2.get(tables, Creature2Id(creature_id))
    as "the fixture holds the creature"
  let assert Ok(gate) =
    prerequisite.load(
      id: PrerequisiteId(creature.prerequisite_id_visibility),
      lookups: prerequisite.lookups_of(tables:),
    )
    as "the fixture holds the visibility prerequisite"
  let subject =
    prerequisite.Subject(
      ..holding(held: [], second_unit: None),
      quests: Some(quest_log.view(log:)),
    )
  failing([gate], subject) == set.new()
}

/// A prerequisite as the client's rows give it, with the quests and the rows it
/// reads.
pub fn from_client(number number: Int) -> Prerequisite {
  let tables = character_tables.shared()
  let assert Ok(loaded) =
    prerequisite.load(
      id: PrerequisiteId(number),
      lookups: prerequisite.lookups_of(tables:),
    )
    as "the client's rows hold the prerequisite and what it reads"
  loaded
}
