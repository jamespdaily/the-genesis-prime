//// A Prerequisite row as the client reads it, and its check against a unit: the
//// gate of an effect or of a Proxy (genesis_prime/shared/spell/spell_plan `Gain`,
//// `Condition`). The rule is pure: the cast rule supplies the subject, the connection the rolls.
////
//// ```
//// Prerequisite row ─▶ load: conditions to the first type 0, nested rows in place; a cycle fails
//// a Subject: casts, vitals, units, quest log ─▶ check ─▶ Passes | Fails | NotRead(type)
//// ```
////
//// - Conditions are kept up to the first type 0 (`0x1404a5190`, `Prerequisite.flags`).
//// - The row passes when all kept conditions pass, or any with flags bit 0 (`0x1404a1ca0`).
//// - Comparisons 1 to 6: equal, not equal, greater, at least, less, at most (`0x1404a2090`).
//// - Types 15 and 50: under a cast of the Spell4 (`Prerequisite.prerequisiteTypeId.15`, `.50`).
//// - Types 59 and 60: the Spell4's stack count (`Prerequisite.prerequisiteTypeId.59`, `.60`).
//// - Types 28 and 116: in combat, stealthed (`Prerequisite.prerequisiteTypeId.28`, `.116`).
//// - Type 11: the nested Prerequisite evaluated whole (`Prerequisite.prerequisiteTypeId.11`).
//// - Type 64: the unit's resource slot as a float (`Prerequisite.prerequisiteTypeId.64`).
//// - Type 129: under a cast of the spell group (`Prerequisite.prerequisiteTypeId.129`).
//// - Type 130: a cast by the second unit of the group (`Prerequisite.prerequisiteTypeId.130`).
//// - Type 37: a roll from 1 to 100 against the value (`Prerequisite.prerequisiteTypeId.37`).
//// - Types 40, 71, 73: vital percent or current (`Prerequisite.prerequisiteTypeId.71`).
//// - Types 4 and 250: current and base faction (`Prerequisite.prerequisiteTypeId.4`, `.250`).
//// - Type 10: gender, type 109: World (`Prerequisite.prerequisiteTypeId.10`, `.109`).
//// - Types 1, 2, 3 and 52: level, race, class and path (`Prerequisite.prerequisiteTypeId.1`).
//// - Type 26: the player is in the zone or one above it (`Prerequisite.prerequisiteTypeId.26`).
//// - Type 31: whether a unit of the Creature2 stands within the value of the player, by the
////   units the player is shown, corpses too (`Prerequisite.prerequisiteTypeId.31`, `0x14049ed50`).
////   Only a player's press holds them (`with_surroundings`).
//// - Types 38 and 39: who the first unit is (`Prerequisite.prerequisiteTypeId.38`, `.39`).
//// - Type 44: the first unit is in the TargetGroup the value names, by its Creature2 id and
////   current faction (`Prerequisite.prerequisiteTypeId.44`, `0x14049ee40`, `0x1403b4a20`).
//// - Types 243 and 47 never pass (`Prerequisite.prerequisiteTypeId.243`, `.47`, `0x140001ba0`).
//// - Type 214: the ability book holds the Spell4Base (`Prerequisite.prerequisiteTypeId.214`).
//// - Type 221: the player's active action set holds the Spell4Base in slots 0 to 11
////   (`Prerequisite.prerequisiteTypeId.221`).
//// - Types 13, 14 and 246: the checker holds the Item2 (`Prerequisite.prerequisiteTypeId.13`).
//// - Type 143: the checker's world difficulty (`Prerequisite.prerequisiteTypeId.143`).
//// - Types 118 and 119: the status of a public event objective the player is told of, and
////   whether it counts the creature's checklist bit (`Prerequisite.prerequisiteTypeId.118`,
////   `.119`). Visibility reads the status and not the bit.
//// - Type 117: a public event being active, never (`Prerequisite.prerequisiteTypeId.117`).
//// - Type 123: how many of a public event objective are counted, always 0
////   (`Prerequisite.prerequisiteTypeId.123`).
//// - Types 125, 69 and 74: a challenge flag, always clear (`Prerequisite.prerequisiteTypeId.125`).
//// - Type 83: riding a vehicle; the server seats no unit (`Prerequisite.prerequisiteTypeId.83`).
//// - Type 288: in the owned-title set, which the checker is given empty (`Prerequisite.prerequisiteTypeId.288`).
//// - Type 231: in the list of unlocked AMPs, which the server sends empty (`Prerequisite.prerequisiteTypeId.231`).
//// - Type 94: the checklist objective counts the creature (`Prerequisite.prerequisiteTypeId.94`).
//// - Type 108: the second unit stands in the arc (`Prerequisite.prerequisiteTypeId.108`).
//// - Type 179: the unit's difficulty against the objectId (`0x14049eeb0`).
//// - Type 170: the client's active interaction (`Prerequisite.prerequisiteTypeId.170`), which only a
////   press of a unit holds (`with_open_interactions`).
//// - Type 6: the quest's state (`Prerequisite.prerequisiteTypeId.6`, `quest_view.state`).
//// - Type 19: the tier the checker holds in a tradeskill (`Prerequisite.prerequisiteTypeId.19`, `0x14049f0f0`).
//// - Quest objectives: done, open, progress (`Prerequisite.prerequisiteTypeId.68`, `.43`, `.22`).
//// - A type with no case fails (`0x1404a2100`); unread types or missing state are `NotRead`.
//// - The first unit is the subject, the second the caster (`of_struck`, `of_creature`).

import genesis_prime/data/gap
import genesis_prime/data/kind/target_group_kind
import genesis_prime/data/message/achievement_entry.{type AchievementEntry}
import genesis_prime/data/message/float32
import genesis_prime/data/message/public_event_objective_status
import genesis_prime/data/table/dye_color_ramp
import genesis_prime/data/table/generic_unlock_entry
import genesis_prime/data/table/id.{
  type ClassId, type EldanAugmentationId, type PrerequisiteId, type RaceId,
  type Spell4BaseId, type Spell4Id, Creature2Id, EldanAugmentationId, Faction2Id,
  PrerequisiteId, Spell4BaseId, Spell4Id, UnitRaceId, WorldZoneId,
}
import genesis_prime/data/table/loader/store as table_store
import genesis_prime/data/table/positional_requirement
import genesis_prime/data/table/prerequisite as prerequisite_table
import genesis_prime/data/table/target_group as target_group_table
import genesis_prime/data/table/tradeskill_tier
import genesis_prime/data/table/world_location2.{type WorldLocation2}
import genesis_prime/data/table/world_zone
import genesis_prime/data/world/start_place.{type Place}
import genesis_prime/data/world/target_group
import genesis_prime/platform/random
import genesis_prime/platform/store/store.{type HeldItem, type HeldMaterial}
import genesis_prime/shared/column_reading.{type ColumnVerdict}
import genesis_prime/shared/combat/area.{type Pose}
import genesis_prime/shared/player/account_entitlement
import genesis_prime/shared/player/top_zone
import genesis_prime/shared/public_event/goals
import genesis_prime/shared/quest/quest_row.{type Quest, type QuestRowError}
import genesis_prime/shared/quest/quest_view.{type QuestView}
import genesis_prime/shared/spell/lasting
import gleam/bool
import gleam/dict.{type Dict}
import gleam/float
import gleam/int
import gleam/list
import gleam/option.{type Option, None, Some}
import gleam/order
import gleam/result
import gleam/set.{type Set}
import gleam/string
import gleam_community/maths

/// A Prerequisite row as the client keeps it: its id, whether any condition is
/// enough (flags bit 0), and its conditions up to the first of type 0.
pub opaque type Prerequisite {
  Prerequisite(id: PrerequisiteId, any: Bool, conditions: List(Condition))
}

/// How a condition compares a measured number with its value
/// (`0x1404a2090`).
pub type Relation {
  Equal
  NotEqual
  Greater
  AtLeast
  Less
  AtMost
  /// Any other code, which never passes.
  NeverRelation(code: Int)
}

/// The relation a comparison code names (`0x1404a2090`): 1 to 6.
pub fn relation_of(code code: Int) -> Relation {
  case code {
    1 -> Equal
    2 -> NotEqual
    3 -> Greater
    4 -> AtLeast
    5 -> Less
    6 -> AtMost
    other -> NeverRelation(code: other)
  }
}

/// Whether `measured` stands in `relation` to `value`, both read as unsigned
/// 32-bit numbers (`0x1404a2090`).
pub fn compare(
  relation relation: Relation,
  measured measured: Int,
  value value: Int,
) -> Bool {
  holds(relation:, ordering: int.compare(unsigned(measured), unsigned(value)))
}

/// Whether a measured number that orders as `ordering` against the value stands in
/// `relation` to it.
fn holds(relation relation: Relation, ordering ordering: order.Order) -> Bool {
  case relation, ordering {
    Equal, order.Eq -> True
    NotEqual, order.Lt | NotEqual, order.Gt -> True
    Greater, order.Gt -> True
    AtLeast, order.Gt | AtLeast, order.Eq -> True
    Less, order.Lt -> True
    AtMost, order.Lt | AtMost, order.Eq -> True
    Equal, _
    | NotEqual, _
    | Greater, _
    | AtLeast, _
    | Less, _
    | AtMost, _
    | NeverRelation(..), _
    -> False
  }
}

fn unsigned(number: Int) -> Int {
  int.bitwise_and(number, 0xFFFFFFFF)
}

/// The same 32 bits read as a signed number.
fn signed(number: Int) -> Int {
  case unsigned(number) {
    bits if bits >= 0x80000000 -> bits - 0x100000000
    bits -> bits
  }
}

/// One condition as the client's check reads it, decoded once from its
/// PrerequisiteType, comparison, objectId and value.
type Condition {
  /// Type 15: whether a live cast of the Spell4 has the unit as a target
  /// (`Prerequisite.prerequisiteTypeId.15`).
  TargetOfLiveCast(comparison: Comparison, spell4_id: Spell4Id)
  /// Type 50: whether a cast of the Spell4 by the check's second unit holds a node on
  /// the unit (`Prerequisite.prerequisiteTypeId.50`).
  UnderCastBy(comparison: Comparison, spell4_id: Spell4Id)
  /// Type 59: the stack count of the Spell4 on the unit against the value
  /// (`Prerequisite.prerequisiteTypeId.59`).
  StackCount(relation: Relation, spell4_id: Spell4Id, value: Int)
  /// Type 60: the stack count of the Spell4 on the unit, over the casts of the check's
  /// second unit alone, against the value (`Prerequisite.prerequisiteTypeId.60`).
  StackCountByCaster(relation: Relation, spell4_id: Spell4Id, value: Int)
  /// Type 28: whether the unit is in combat
  /// (`Prerequisite.prerequisiteTypeId.28`).
  InCombat(comparison: Comparison)
  /// Type 37: a roll from 1 to 100 against the value
  /// (`Prerequisite.prerequisiteTypeId.37`).
  Roll(relation: Relation, value: Int)
  /// Types 71 and 40, `prerequisite_type` being which: the vital's percentage of its maximum
  /// against the value (`Prerequisite.prerequisiteTypeId.71`). Type 40 is that reading of the
  /// Health vital, which the unit's two health slots give
  /// (`Prerequisite.prerequisiteTypeId.40`, `0x1404a4d90`).
  VitalPercent(
    prerequisite_type: Int,
    relation: Relation,
    vital: Int,
    value: Int,
  )
  /// Type 73: the vital's current value, cut to a whole number, against the
  /// value (`Prerequisite.prerequisiteTypeId.73`).
  VitalCurrent(relation: Relation, vital: Int, value: Int)
  /// Type 11: the Prerequisite `id` evaluated whole with the same units; `row` is
  /// none when the table holds no such row, which fails
  /// (`Prerequisite.prerequisiteTypeId.11`, `0x1404a1ca0`).
  Nested(comparison: Comparison, id: Int, row: Option(Prerequisite))
  /// Type 64: the resource slot of the unit against the value, as floats
  /// (`Prerequisite.prerequisiteTypeId.64`).
  ResourceSlot(relation: Relation, slot: Int, value: Int)
  /// Type 129: whether the unit is under a cast whose spell is in the spell group
  /// (`Prerequisite.prerequisiteTypeId.129`).
  UnderGroup(comparison: Comparison, group: Int)
  /// Type 116: whether the unit is stealthed
  /// (`Prerequisite.prerequisiteTypeId.116`).
  Stealthed(comparison: Comparison)
  /// Type 179: the unit's difficulty against the objectId
  /// (`Prerequisite.prerequisiteTypeId.179`, `0x14049eeb0`).
  Difficulty(relation: Relation, object_id: Int)
  /// Type 4: whether the unit's current faction equals the value
  /// (`Prerequisite.prerequisiteTypeId.4`, `0x14049c620`).
  CurrentFaction(comparison: Comparison, value: Int)
  /// Type 250: whether the unit's base faction equals the value
  /// (`Prerequisite.prerequisiteTypeId.250`, `0x14049c6a0`).
  BaseFaction(comparison: Comparison, value: Int)
  /// Type 1: the first unit's level for formulas against the value
  /// (`Prerequisite.prerequisiteTypeId.1`, `0x1403b5030`).
  UnitLevel(relation: Relation, value: Int)
  /// Type 177: the first unit's level without the override, against the value
  /// (`Prerequisite.prerequisiteTypeId.177`, `0x1404a2100` case 0xb1, which
  /// reads word 0x38 and never tests word 0x3c as type 1 does).
  TrueLevel(relation: Relation, value: Int)
  /// Type 12: whether the first unit is dead, against the value
  /// (`Prerequisite.prerequisiteTypeId.12`, `0x1404a2100` case 12, `0x14049c800`): the
  /// flag is 1 for a dead unit and 0 for a living one, comparison 1 passes when it equals
  /// the value, 2 when it differs, and any other fails; the objectId is not read.
  DeathState(comparison: Comparison, value: Int)
  /// Type 56: whether entry `value` of the first unit's 28-entry crowd-control table is set
  /// (`Prerequisite.prerequisiteTypeId.56`, `0x1404a2100` case 56): an entry is the count of
  /// effects that hold the state (`0x14045d440.count`), set while it is above 0, and a value
  /// of 28 or more counts as not set. Comparison 1 passes when it is set, 2 when it is not,
  /// and any other fails; the objectId is not read.
  CcStateSet(comparison: Comparison, value: Int)
  /// Type 77: whether any entry of the first unit's crowd-control table is set
  /// (`Prerequisite.prerequisiteTypeId.77`, `0x1404a2100` case 77): comparison 1 passes when
  /// one is, 2 when none is, and any other fails; the objectId and the value are not read.
  AnyCcState(comparison: Comparison)
  /// Type 86: whether bit 0x40 of the first unit's movement state flags word is set
  /// (`Prerequisite.prerequisiteTypeId.86`, `0x1404a2100` case 86: the word at +0x1070): the
  /// unit's jump flag. Comparison 1 passes when it is set, 2 when it is clear, and any other
  /// fails; the objectId and the value are not read.
  JumpFlag(comparison: Comparison)
  /// Type 87: whether bit 0x2 of the same word is set (`Prerequisite.prerequisiteTypeId.87`,
  /// `0x1404a2100` case 87): the unit's moving flag. Compared and read as type 86 is.
  MovingFlag(comparison: Comparison)
  /// Type 102: whether the first unit holds the effect with Spell4Effects id `effect_id`
  /// (`Prerequisite.prerequisiteTypeId.102`, `0x1404a2100` case 102, `0x1404a4fe0`): the
  /// objectId is matched against the id of each effect in the unit's list, comparison 1
  /// passes when one matches, 2 when none does, and any other fails; the value is not read.
  EffectHeld(comparison: Comparison, effect_id: Int)
  /// Type 2: whether the player's race equals the value
  /// (`Prerequisite.prerequisiteTypeId.2`, `0x14049c4e0`).
  PlayerRace(comparison: Comparison, value: Int)
  /// Type 3: whether the first unit's class equals the value
  /// (`Prerequisite.prerequisiteTypeId.3`, `0x14049c560`).
  UnitClass(comparison: Comparison, value: Int)
  /// Type 26: whether the player is in the WorldZone the value names or under it
  /// (`Prerequisite.prerequisiteTypeId.26`, `0x1403c92e0`).
  InZone(comparison: Comparison, value: Int)
  /// Type 39: whether the first unit is a player
  /// (`Prerequisite.prerequisiteTypeId.39`).
  IsPlayer(comparison: Comparison)
  /// Type 52: whether the player's path equals the value
  /// (`Prerequisite.prerequisiteTypeId.52`, `0x14049fd50`).
  PlayerPath(comparison: Comparison, value: Int)
  /// Type 10: whether the player's gender equals the value
  /// (`Prerequisite.prerequisiteTypeId.10`, `0x14049c5e0`).
  Gender(comparison: Comparison, value: Int)
  /// Type 109: whether the player's world is the World the objectId names
  /// (`Prerequisite.prerequisiteTypeId.109`, `0x14049e780`).
  InWorld(comparison: Comparison, world_id: Int)
  /// Type 6: the state of the quest against the value
  /// (`Prerequisite.prerequisiteTypeId.6`, `0x14049f690`). `quest` is none for a quest
  /// with no Quest2 row, which the client reads as state 0, and for a condition
  /// decoded without a table (`is_read`).
  QuestState(comparison: Comparison, value: Int, quest: Option(Quest))
  /// Type 68: whether the quest's objective `index` is done
  /// (`Prerequisite.prerequisiteTypeId.68`).
  ObjectiveDone(comparison: Comparison, index: Int, quest: Option(Quest))
  /// Type 43: whether the quest's objective `index` is open
  /// (`Prerequisite.prerequisiteTypeId.43`).
  ObjectiveOpen(comparison: Comparison, index: Int, quest: Option(Quest))
  /// Type 94: whether the check's creature is counted by the quest's checklist objective
  /// `index` (`Prerequisite.prerequisiteTypeId.94`).
  TargetCounted(comparison: Comparison, index: Int, quest: Option(Quest))
  /// Types 22, 23, 33, 34, 35 and 36: the progress of the quest's objective `index`
  /// (0 to 5) against the value (`Prerequisite.prerequisiteTypeId.22`).
  ObjectiveProgress(
    prerequisite_type: Int,
    relation: Relation,
    index: Int,
    value: Int,
    quest: Option(Quest),
  )
  /// What the server holds nothing of, so that comparison 1 fails, 2 passes and any other fails,
  /// for every objectId. Types 125, 69 and 74: a flag of the player's challenge record (in
  /// cooldown, active, unlocked: a guess for 74); the server holds no challenge record
  /// (`Prerequisite.prerequisiteTypeId.125`, `.69`, `.74`). Type 190: a pet flair the account
  /// unlocked; the server stores none (`Prerequisite.prerequisiteTypeId.190`). Type 83: riding the
  /// vehicle of the objectId (any for 0) in the seat of the value (any for -1); the server
  /// seats no unit, so every unit is on foot (`Prerequisite.prerequisiteTypeId.83`, a fairly
  /// sure reading: the two unit words it tests, 0xc0 and 0xc8, are not named).
  NeverHeld(comparison: Comparison)
  /// Type 295: the first unit's presence. With a first unit, comparison 2 passes and any other
  /// fails; the value and the objectId are not read (`Prerequisite.prerequisiteTypeId.295`,
  /// `0x1404a2100` case 295). It is the client's own rule and not the challenge record's: a
  /// subject with no first unit would fail it.
  FirstUnitPresent(comparison: Comparison)
  /// Type 288: whether the client's own set of owned titles holds a title
  /// (`Prerequisite.prerequisiteTypeId.288`, `0x1404a1830`). The checker is given an empty
  /// set, whatever titles the character holds.
  TitleOwned(comparison: Comparison)
  /// Type 231: whether the client's list of unlocked AMPs holds the AMP whose EldanAugmentation
  /// id is the objectId (`Prerequisite.prerequisiteTypeId.231`, `0x14049d7b0`). Comparison 1
  /// passes when it is in the list and 2 when it is not; any other fails, and a first unit that
  /// is not the player fails. The value is not read. The server grants no AMP and sends an
  /// empty list, so the list is empty. Whether a subclass overrides slot 0x1a0 of the
  /// prerequisite class is not read.
  AmpUnlocked(comparison: Comparison)
  /// Type 243: never met (`Prerequisite.prerequisiteTypeId.243`, `0x140001ba0`).
  NeverMet
  /// Types 47, 27, 30, 76, 142, 167, 193 and 203: never met by a cast, an effect or a gossip entry, as
  /// type 243, but the visibility check does not decide it (`Prerequisite.prerequisiteTypeId.47`).
  /// The evaluator `0x1404a2100` calls the empty stub slot `0x140001ba0` for 27, 30, 76, 142, 167,
  /// 193 and 203, which returns false whatever the ids hold (`.27`, `.30`, `.76`, `.142`, `.167`,
  /// `.193`, `.203`).
  ServerGated(prerequisite_type: Int)
  /// Type 38: the first unit's Creature2 id against the value
  /// (`Prerequisite.prerequisiteTypeId.38`, `0x14049ecc0`).
  IsCreature(comparison: Comparison, value: Int)
  /// Type 44: whether the first unit is in the TargetGroup the value names, as the tree
  /// `load` read once (`Prerequisite.prerequisiteTypeId.44`, `0x14049ee40`, `0x1403b4a20`). The
  /// objectId is not read, and a value of 0 is `NeverMet`.
  InTargetGroup(comparison: Comparison, tree: target_group.Tree)
  /// Type 214: whether the checker's ability book holds the Spell4Base
  /// (`Prerequisite.prerequisiteTypeId.214`, `0x14049d680`).
  SpellKnown(comparison: Comparison, spell4_base_id: Int)
  /// Type 221: whether the twelve slots of the player's active action set hold the
  /// Spell4Base (`Prerequisite.prerequisiteTypeId.221`, `0x1404a2100` case 0xdd). The
  /// class attacks' Proxy rows are gated by it.
  BarHolds(comparison: Comparison, spell4_base_id: Int)
  /// Type 227: whether the AMP of the EldanAugmentation row is in the active action set's AMP
  /// list (`Prerequisite.prerequisiteTypeId.227`, `0x1404a2100` case 0xe3). The first unit must
  /// be the player; the value is not read. A class ability's SpellLevel row is gated by it.
  AmpHeld(comparison: Comparison, eldan_augmentation_id: EldanAugmentationId)
  /// Type 273: the player's count of the Entitlement the objectId names against the value, by
  /// the six comparisons (`Prerequisite.prerequisiteTypeId.273`, `0x1404a1670`,
  /// `0x1404a2090`). The count is the checker's; a unit that is not the player fails, and a
  /// check with no copy of the counts does not read it.
  EntitlementCount(relation: Relation, entitlement_id: Int, value: Int)
  /// Type 239: whether the player's action set the value names is open
  /// (`Prerequisite.prerequisiteTypeId.239`, `0x14049ca10`). The objectId is not read, and a
  /// value of 4 or more names no set, so it counts as not open. Comparison 1 passes when the
  /// set is open, 2 when it is not, any other fails; a unit that is not the player fails.
  ActionSetOpen(comparison: Comparison, action_set: Int)
  /// Types 13, 14 and 246: whether the checker holds the Item2 in the inventory locations
  /// of the mask, bit n for the client's location n (`Prerequisite.prerequisiteTypeId.13`,
  /// `.14`, `.246`, `0x1403ac590`, `0x1403faa60`). The store saves items only in
  /// locations 0, 1, 2 and 10, so the other bits read as holding nothing; the supply satchel
  /// the client also reads for bits 1 and 2 is not read here.
  ItemHeld(
    prerequisite_type: Int,
    comparison: Comparison,
    item2_id: Int,
    locations: Int,
  )
  /// Type 143: the checker's world difficulty against the value
  /// (`Prerequisite.prerequisiteTypeId.143`, `0x14049ef70`).
  WorldDifficulty(comparison: Comparison, value: Int)
  /// Type 290: the world prime level the client was told against the value, by the six
  /// comparisons (`Prerequisite.prerequisiteTypeId.290`, `0x14049efa0`, `0x1404a2090`). The
  /// server tells every player the level `world_prime_level`.
  WorldPrimeLevel(relation: Relation, value: Int)
  /// Type 204: whether the client's own player is in a duel in progress
  /// (`Prerequisite.prerequisiteTypeId.204`, `0x14049db50`). No other unit is.
  InDuel(comparison: Comparison)
  /// Type 269: the Healthy Gaming state the client holds against the objectId, for a
  /// player character or a ghost (`Prerequisite.prerequisiteTypeId.269`, `0x14049cb30`).
  HealthyGamingState(relation: Relation, object_id: Int)
  /// Type 118: the status of a public event objective against the value
  /// (`Prerequisite.prerequisiteTypeId.118`, `0x1404a0590`), read from the goals the subject
  /// is told of.
  ObjectiveStatus(comparison: Comparison, objective: Int, value: Int)
  /// Type 119: whether the public event objective counts the bit of the check's creature
  /// (`Prerequisite.prerequisiteTypeId.119`, `0x1404a0650`); the value is not read, and
  /// visibility does not decide it.
  ObjectiveBit(comparison: Comparison, objective: Int)
  /// Type 123: how many of the public event objective are counted, against the value, by the
  /// six comparisons (`Prerequisite.prerequisiteTypeId.123`, `0x1404a09d0`, `0x1404a2090`).
  /// The checks do not read the map's public events, so every objective counts 0.
  ObjectiveCount(relation: Relation, objective: Int, value: Int)
  /// Type 117: whether the public event in the objectId is active
  /// (`Prerequisite.prerequisiteTypeId.117`, `0x1404a0540`). The checks do not read the
  /// map's public events, so none is active; the objectId and the value are not read.
  PublicEventActive(comparison: Comparison)
  /// Type 232: whether the planes the player is in share a bit with the value, which is the
  /// mask (`Prerequisite.prerequisiteTypeId.232`, `0x14049e610`). The objectId is not read and
  /// any first unit counts. Comparison 1 passes when a bit is shared, 2 when none is, any other
  /// fails.
  PlaneShared(comparison: Comparison, value: Int)
  /// Type 194 or 195, which the client decides alike: whether a mount may be called where the
  /// player stands (`Prerequisite.prerequisiteTypeId.194`, `.195`, `0x14049ced0`). The objectId
  /// and the value are not read. `prerequisite_type` names which of the two it is, for the
  /// answer `NotRead` gives when the unit is not known.
  MountAllowedHere(comparison: Comparison, prerequisite_type: Int)
  /// Type 130: whether the first unit carries a cast by the second unit whose spell is
  /// in the spell group (`Prerequisite.prerequisiteTypeId.130`, `0x140469a70`).
  CarriesCasterGroup(comparison: Comparison, group: Int)
  /// Type 31: whether the checking player holds a unit of the Creature2 row within `within`
  /// of itself (`Prerequisite.prerequisiteTypeId.31`, `0x14049ed50`): the distance in x, y
  /// and z with no hit radius, equal counting as within. Comparison 1 passes when one is
  /// held, 2 when none is, any other fails. The second unit is not used.
  CreatureNearby(comparison: Comparison, creature_id: Int, within: Int)
  /// Type 108: whether the second unit stands in the arc around the first unit's
  /// facing, `None` for the objectId 0 that names no arc
  /// (`Prerequisite.prerequisiteTypeId.108`, `0x14049d940`).
  InArc(comparison: Comparison, arc: Option(Arc))
  /// Type 19: the tier the checker holds in the tradeskill of a TradeskillTier row against
  /// that row's tier (`Prerequisite.prerequisiteTypeId.19`, `0x14049f0f0`); `row` is none for
  /// the objectId 0 that names no row, which the client reads as false.
  HeldTradeskillTier(relation: Relation, row: Option(TierRow))
  /// Type 245: whether the account has unlocked the dye of a DyeColorRamp row
  /// (`Prerequisite.prerequisiteTypeId.245`, `0x1404a1790`, `0x1403c16e0`). `entry` is the
  /// GenericUnlockEntry id of type 1 whose unlockObject is the ramp. `ramp_prerequisite` is the
  /// row the ramp names in `prerequisiteId`, which a held dye must also pass; none for a ramp that
  /// names none. The comparison 1 passes when the dye is held, 2 when it is not, any other
  /// fails; the value is not read.
  DyeUnlocked(
    comparison: Comparison,
    entry: Int,
    ramp_prerequisite: Option(Prerequisite),
  )
  /// Type 275: whether the account has unlocked the look of an Item2 row (`0x1404a17e0`,
  /// `Prerequisite.prerequisiteTypeId.275.account_items`). The comparison 1 passes when the look
  /// is unlocked, 2 when it is not, any other fails; the value is not read.
  LookUnlocked(comparison: Comparison, item2_id: Int)
  /// Type 16: the straight distance from the first unit's position (x, height, z) to the point of a
  /// WorldLocation2 row, in the world the checker is in, against the value as a signed 32-bit
  /// number made a float (`Prerequisite.prerequisiteTypeId.16`, `0x14049e490`); the row's radius
  /// and the second unit are not read. `location` is none for an objectId with no row, which the
  /// client reads as false.
  WorldDistance(
    relation: Relation,
    location: Option(WorldLocation2),
    value: Int,
  )
  /// Type 7: whether the client's own entry of the Achievement is complete, 1 or 0, against
  /// the value (`Prerequisite.prerequisiteTypeId.7`, `0x14049f770`, case 7 of `0x1404a2100`).
  /// An entry is complete when its 64-bit completion time is not 0.
  AchievementCompleted(comparison: Comparison, achievement_id: Int, value: Int)
  /// Type 170: the client's active interaction is the ClientSideInteraction `interaction_id`,
  /// or any interaction when it is 0 (`0x14049c880`).
  InteractionActive(comparison: Comparison, interaction_id: Int)
  /// Type 201: whether bit `bit` of the client's own entry of the Achievement is set, the bit
  /// 0 to 31 in its first word and 32 to 63 in its second
  /// (`Prerequisite.prerequisiteTypeId.201`, `0x14049f810`, `0x140642a00`).
  AchievementBitSet(comparison: Comparison, achievement_id: Int, bit: Int)
  /// A type the client's check has no case for (`0x1404a2100`): it fails.
  NoCase
  /// A type the client decides and the server does not read.
  Unread(prerequisite_type: Int)
}

/// A TradeskillTier row, decoded once: the tradeskill (`tradeSkillId`) and its tier
/// (`tier`) a type 19 condition compares the checker's tier against.
type TierRow {
  TierRow(tradeskill_id: Int, tier: Int)
}

/// A PositionalRequirement row, decoded once: the arc's centre and range in degrees and
/// whether it turns with the check's second unit (flags bit 0).
type Arc {
  Arc(center: Int, range: Int, turns_with_second: Bool)
}

/// A comparison of a condition that asks whether something holds: 1 passes when it
/// does, 2 when it does not, any other fails (`0x1404a4ec0`,
/// `Prerequisite.prerequisiteTypeId.28`).
pub type Comparison {
  Found
  NotFound
  OtherComparison(comparison: Int)
}

fn comparison_of(code: Int) -> Comparison {
  case code {
    1 -> Found
    2 -> NotFound
    other -> OtherComparison(comparison: other)
  }
}

/// What a check of a prerequisite gives.
pub type Verdict {
  Passes
  Fails
  /// A condition of this PrerequisiteType decides the row, and the server does not
  /// read that type, or the vital it names: the client would decide it, the server
  /// cannot.
  NotRead(prerequisite_type: Int)
}

/// A vital of the subject: its current value and its maximum.
pub type Vital {
  Vital(current: Float, maximum: Float)
}

/// A unit's two factions, Faction2 ids, as the faction message 0x262 sets them: its
/// current faction (the first faction field) and its base faction (the second). A unit
/// with no faction has 0 (`Prerequisite.prerequisiteTypeId.4`, `.250`).
pub type Factions {
  Factions(current: Int, base: Int)
}

/// What the client's player record holds that the conditions on the player read:
/// the character's race, class, path and gender, its level, the World it is in and
/// the zones it stands in.
pub type Player {
  Player(
    /// The Race id.
    race_id: Int,
    /// The Class id.
    class_id: Int,
    /// The level the client's formulas read: the level override when it is not 0,
    /// else the level.
    level: Int,
    /// The level the unit holds without the override, the one type 177 reads
    /// (`Prerequisite.prerequisiteTypeId.177`, `0x1404a2100` case 0xb1).
    true_level: Int,
    /// The path (0 Soldier, 1 Settler, 2 Scientist, 3 Explorer).
    path: Int,
    /// The gender (0 male, 1 female).
    gender: Int,
    /// The World id the player is in.
    world_id: Int,
    /// The WorldZone ids the player is in: its current zone first, then each
    /// parent zone above it.
    zones: List(Int),
    /// The plane mask: the bits of the planes the player is in, which a type 232
    /// condition tests against its own mask.
    planes: Int,
    /// The `flags` of each WorldZone row in `zones`, in the same order; a zone with
    /// no row holds 0.
    zone_flags: List(Int),
    /// The action sets the player has open, which a type 239 condition reads.
    open_sets: List(Int),
  )
}

/// The player a character is at a place and level: its own row's race, class, path
/// and gender, the World and zone it stands in, and the zone's parents above it in
/// the WorldZone table, which is the walk the client's zone check makes
/// (0x1403c92e0, `Prerequisite.prerequisiteTypeId.26`). A zone with no row has no
/// parent to walk to, so it is the one zone the player is in.
pub fn player_of(
  tables tables: table_store.Tables,
  race_id race_id: RaceId,
  class_id class_id: ClassId,
  path path: Int,
  gender gender: Int,
  world_id world_id: Int,
  zone zone: Int,
  level level: Int,
  true_level true_level: Int,
  open_sets open_sets: List(Int),
) -> Player {
  let zones = top_zone.chain_or_zone(tables:, world_zone_id: zone)
  Player(
    race_id: race_id.value,
    class_id: class_id.value,
    level:,
    true_level:,
    path:,
    gender:,
    world_id:,
    zones:,
    planes: starting_planes,
    zone_flags: list.map(zones, fn(id) {
      // A zone with no row holds no flags: a guess, the client's reading of such a zone is
      // not read.
      case world_zone.get(tables:, id: WorldZoneId(id)) {
        Ok(row) -> row.flags
        Error(Nil) -> 0
      }
    }),
    open_sets:,
  )
}

/// The planes a player holds: plane 1 only. A guess from Spell4Effects 208264 (spell 79237,
/// effect type 133, dataBits00 1 and dataBits01 1), the one ChangePlane effect that sets plane 1
/// (14 others set plane 4 and 1 sets plane 5); the client's own start mask is not read, and the
/// server sends no plane message (0x172).
pub const starting_planes = 1

/// The WorldZone flag that forbids a mount where a player stands, in the zone or any zone above
/// it (`WorldZone.flags`, `Prerequisite.prerequisiteTypeId.194`, `0x14049ced0`).
const no_mount_zone_flag = 0x10

/// The world difficulty the server tells every player (0xF1) and a type 143 condition reads: 0,
/// Normal. The server holds one world difficulty for all.
pub const world_difficulty = 0

/// The world prime level the server tells every player (0xF1) and a type 290 condition reads: 0.
/// The server holds no prime levels.
pub const world_prime_level = 0

/// The Healthy Gaming state the client holds (type 269): 0 until a 0x04DA arrives. The
/// server sends none, so the state is 0.
pub const healthy_gaming_state = 0

/// The tier a check holds in each tradeskill (type 19) for a player with no tradeskill book:
/// none, so every tradeskill measures 0.
pub fn no_tradeskill_tiers() -> Dict(Int, Int) {
  dict.new()
}

/// What the player whose client runs the check holds of its own, apart from the check's
/// units: its items as the store saved them, its ability book (the abilities in bar
/// order, then its innate), the world difficulty the client was told, whether it holds a
/// duel, its Healthy Gaming state, the tier it holds in each tradeskill and the achievement
/// entries the server sent it.
pub type Checker {
  Checker(
    items: List(HeldItem),
    /// The counts the supply satchel holds, by material id.
    materials: List(HeldMaterial),
    book: List(Spell4BaseId),
    world_difficulty: Int,
    in_duel: Bool,
    healthy_gaming_state: Int,
    /// The tier the player holds in each tradeskill, by the tradeskill's id
    /// (`TradeskillTier.tradeSkillId`); a tradeskill with no entry measures 0
    /// (`0x14049f0f0`).
    tradeskill_tiers: Dict(Int, Int),
    /// The abilities in the twelve slots of the player's active action set, slot 0 first, an
    /// empty slot `None`: what type 221 reads (`0x1404a2100` case 0xdd). `None` is a check with no copy
    /// of the bar, whose conditions of type 221 are not read.
    bar: Option(List(Option(Spell4BaseId))),
    /// The achievement entries the client holds, by Achievement id: what the server sent in
    /// 0x00AE and 0x00AF and nothing else (`achievement_book.view`). `None` is a check with no
    /// copy of them, whose conditions on an achievement are not read.
    achievements: Option(Dict(Int, AchievementEntry)),
    /// The GenericUnlockEntry ids the account holds: what type 245 reads (`0x1404a1790`). `None`
    /// is a check with no copy of them, whose conditions of type 245 are not read.
    generic_unlocks: Option(Set(Int)),
    /// The Item2 ids of the looks the account has unlocked: what type 275 reads
    /// (`Prerequisite.prerequisiteTypeId.275.account_items`). `None` is a check with no copy of
    /// them, whose conditions of type 275 are not read.
    looks: Option(Set(Int)),
    /// The EldanAugmentation ids of the active action set's AMPs: what type 227 reads
    /// (`Prerequisite.prerequisiteTypeId.227`). `None` is a check with no copy of them, whose
    /// conditions of type 227 are not read.
    amps: Option(List(EldanAugmentationId)),
    /// The account's count of each Entitlement id, given plus stored: what type 273 reads
    /// (`Prerequisite.prerequisiteTypeId.273`). `None` is a check with no copy of them, whose
    /// conditions of type 273 are not read.
    entitlements: Option(Dict(Int, Int)),
  )
}

/// The Vital id of Health (Vital.tbl id 1), the vital type 40 reads from a subject's `vitals`
/// (`Prerequisite.prerequisiteTypeId.71`, `0x1404a4d90`).
pub const health_vital = 1

/// What the check's first unit is, for the types that read its identity.
pub type FirstUnit {
  /// The player whose client runs the check.
  TheChecker
  /// Another player.
  OtherPlayer
  /// A creature of this Creature2 row.
  NonPlayer(creature2_id: Int)
  /// A unit the check cannot name: types 38 and 214 are `NotRead`.
  UnknownUnit
}

/// What a check may read about its subject, the check's first unit.
pub type Subject {
  Subject(
    /// What the casts of the subject's first unit hold on it: the nodes of live and
    /// lingering casts, and a live cast whose primary target it is with count 0
    /// (genesis_prime/shared/spell/lasting `Held`).
    under: List(lasting.Held),
    /// The check's second unit: the unit id of the caster for the caster-side checks
    /// of this module (`Spell4Effects.prerequisiteIdTargetApply`); none when the check
    /// has no second unit.
    second_unit: Option(Int),
    /// Whether the subject is in combat.
    in_combat: Bool,
    /// The vitals the server holds for the subject, by Vital id; a vital left out
    /// is not held.
    vitals: Dict(Int, Vital),
    /// The subject's difficulty, which only a creature's side holds: `None` for a
    /// player, so type 179 is not read for it (`0x14049eeb0`).
    difficulty: Option(Int),
    /// Whether the subject is stealthed, which only a player's cast rule holds: `None`
    /// for a creature's side, so type 116 is not read for it
    /// (genesis_prime/unit/cast/state `stealthed`).
    stealthed: Option(Bool),
    /// Whether the subject is dead, the flag type 12 reads (`Prerequisite.prerequisiteTypeId.12`,
    /// `0x14049c800`): held by the caster, a creature and a player struck in sight; `None` for a
    /// subject that holds no death state, so type 12 is not read for it.
    dead: Option(Bool),
    /// The crowd-control state numbers (`Unit.CodeEnumCCState`, 0 to 27) the subject holds, which
    /// types 56 and 77 read from the unit's 28-entry table (`0x14045d440.count`): `None` for a
    /// subject that holds no table, so they are not read for it. A state is in the list while
    /// any hold of it lasts.
    cc_states: Option(List(Int)),
    /// The word of movement state flags the check's first unit holds (the word at +0x1070 that
    /// types 86 and 87 read; `unit.state_flags`): `None` for a unit whose word the server
    /// does not hold, so they are not read for it.
    state_flags: Option(Int),
    /// The Spell4Effects ids of the effects the subject holds in its effect list, which type 102
    /// reads (`0x1404a4fe0`): `None` for a subject that holds no list, so it is not read for it.
    effects_held: Option(List(Int)),
    /// The caster's resource slots by slot number, which only a player's cast rule
    /// holds: `None` for a creature's side, so type 64 is not read for it. A slot
    /// the class does not hold is left out and reads 0.0.
    resource_slots: Option(Dict(Int, Float)),
    /// The rolls for the type 37 conditions of the check, one for each, in the
    /// order the conditions are tested (`rolls_needed`).
    rolls: List(Int),
    /// Where the check's two units stand, for type 108.
    positions: Positions,
    /// The subject's factions: `None` where the side that makes the subject holds none,
    /// so types 4 and 250, and a type 44 TargetGroup by faction, are not read for it
    /// (`Prerequisite.prerequisiteTypeId.4`, `.250`). A creature a player's press named
    /// holds its own (`of_target`).
    factions: Option(Factions),
    /// The player the check runs for, which only a player's side holds: `None` for
    /// a creature's side, so the types on the player (1, 2, 3, 10, 26, 39, 52 and
    /// 109) are not read for it. The player is the check's first unit.
    player: Option(Player),
    /// The quest log of the player whose client runs the check, which only a player's
    /// cast rule holds: `None` for a creature's side, so types 6, 68, 43 and 22 to 36
    /// are not read for it (`Prerequisite.prerequisiteTypeId.6`, `.68`, `.43`, `.22`).
    quests: Option(QuestView),
    /// The checklist index of the check's creature (`0x262`), which only a struck unit
    /// holds: `None` when the check has no creature, as type 94 reads it
    /// (`Prerequisite.prerequisiteTypeId.94`).
    creature_index: Option(Int),
    /// The height of the check's first unit, the y the player sent in its last move, which only a
    /// player's own cast rule holds: `None` for every other first unit, so type 16 is not read for
    /// it. The client's own height (`0x11e4`) is also clamped into the world's box and carries a
    /// pivot tilt on a slope; this value has neither.
    height: Option(Float),
    /// What the check knows of the subject.
    seen: Seen,
    /// What the checking player holds of its own: `None` when the check runs before
    /// the player's items and abilities are known, so types 13, 14, 246, 143 and 214 are
    /// not read.
    checker: Option(Checker),
    /// Who the check's first unit is, for types 38 and 214.
    first_unit: FirstUnit,
    /// The goals of the public events the checking player is told of, which types 118 and 119
    /// read: none for a check of the character or of a creature's own gate.
    goals: goals.Goals,
    /// The ClientSideInteraction ids of the casts of the checking player that wait for the
    /// client's answer, which type 170 reads (`0x14049c880`): `None` for every check but a
    /// press of a unit, so type 170 is not read for it.
    open_interactions: Option(List(Int)),
    /// Where the checking player stands and the units its client holds, which type 31 reads
    /// (`0x14049ed50`): `None` for a check with no picture of them, whose conditions of
    /// type 31 are not read.
    surroundings: Option(Surroundings),
  )
}

/// Where the checking player stands and the units its client holds: every unit the server has
/// sent this player and not removed, corpses too (`game.unit_list`).
pub type Surroundings {
  Surroundings(
    player: Place,
    /// The places of the held units made from this Creature2 row.
    held: fn(Int) -> List(Place),
  )
}

/// The subject with the checking player's place and the units its client holds.
pub fn with_surroundings(
  subject subject: Subject,
  surroundings surroundings: Surroundings,
) -> Subject {
  Subject(..subject, surroundings: Some(surroundings))
}

/// The subject with the interactions the player's casts hold open, which type 170 reads.
pub fn with_open_interactions(
  subject subject: Subject,
  open_interactions open_interactions: List(Int),
) -> Subject {
  Subject(..subject, open_interactions: Some(open_interactions))
}

/// The subject of a player in the caster's sight with the health and the maximum health the
/// caster's picture holds of it, which type 40 reads.
pub fn with_health(subject subject: Subject, health health: Vital) -> Subject {
  Subject(
    ..subject,
    vitals: dict.insert(subject.vitals, health_vital, health),
    seen: PlaceAndHealth,
  )
}

/// The subject with the death state of a unit the caster holds a picture of: a struck
/// player's or creature's alive flag (`LuaUnitIsDead` `0x1406535f0` reads the same word for
/// any unit). Type 12 is decided for any subject that holds the flag, whatever it `seen`.
pub fn with_death(subject subject: Subject, dead dead: Bool) -> Subject {
  Subject(..subject, dead: Some(dead))
}

/// The subject with the crowd-control states a unit the caster holds a picture of holds, which
/// types 56 and 77 read (`0x14045d440.count`).
pub fn with_cc_states(
  subject subject: Subject,
  cc_states cc_states: List(Int),
) -> Subject {
  Subject(..subject, cc_states: Some(cc_states))
}

/// The subject with the movement state flags word of its first unit, which types 86 and 87
/// read (`unit.state_flags`).
pub fn with_state_flags(
  subject subject: Subject,
  state_flags state_flags: Int,
) -> Subject {
  Subject(..subject, state_flags: Some(state_flags))
}

/// The subject with a creature in the check, whose checklist index (the one its 0x262
/// carried) type 94 reads.
pub fn counting(
  subject subject: Subject,
  checklist_index index: Int,
) -> Subject {
  Subject(..subject, creature_index: Some(index))
}

/// Where the check's units stand, for type 108.
pub type Positions {
  /// Each unit's ground point and yaw.
  Placed(first: Pose, second: Pose)
  /// The check has no second unit.
  NoSecondUnit
  /// A unit's place is not held.
  NotPlaced
}

/// What a check knows of its subject.
pub type Seen {
  /// Every field of the subject holds.
  WholeUnit
  /// Only the place of the subject holds.
  PlaceOnly
  /// The place of the subject and its health, which a player's copy in the caster's picture
  /// holds: type 40 is decided, and every other condition that reads the unit's own state,
  /// the death state apart (`dead`, set on its own), is not read, as for `PlaceOnly`.
  PlaceAndHealth
  /// No unit: the world difficulty is decided, a nested row by its own conditions, and every
  /// other condition is not read.
  WorldAlone
  /// Only that the quest `quest_id` is achieved: a condition of that quest's state (type 6) is
  /// decided, a nested row by its own conditions, and every other condition is not read, one
  /// of another quest included.
  AchievedQuestAlone(quest_id: Int)
}

/// The subject of a unit the caster struck, for a target-side check (a Proxy's target apply
/// prerequisite): the struck unit first with the pose its place and facing give in the
/// caster's picture, `None` when the picture no longer shows it, and the caster second;
/// the quest log and the player's facts are the caster's, whose client runs the check.
/// The connection holds none of a creature's casts, combat state or vitals, so the subject
/// holds none of them either: a condition that reads what else it holds is `NotRead`
/// (`PlaceOnly`), where an empty `under` would read as "under no cast" and pass a
/// condition that asks for the absence of one. The exception is type 130, which reads
/// the second unit's casts alone, as type 50 does: `under` holds the caster's casts on the struck unit and
/// the caster is the second unit. `unit` is who the struck unit is, and `checker` and `goals` are
/// what the caster holds of its own. The client never judges an effect's target condition, so
/// reading the caster's goals there is this server's choice.
pub fn of_struck(
  first first: Option(Pose),
  second second: Pose,
  player player: Player,
  quests quests: QuestView,
  unit unit: FirstUnit,
  caster_unit caster_unit: Int,
  under under: List(lasting.Held),
  checker checker: Checker,
  goals goals: goals.Goals,
) -> Subject {
  Subject(
    under:,
    second_unit: Some(caster_unit),
    in_combat: False,
    vitals: dict.new(),
    difficulty: None,
    stealthed: None,
    dead: None,
    cc_states: None,
    state_flags: None,
    effects_held: None,
    resource_slots: None,
    rolls: [],
    positions: case first {
      Some(first) -> Placed(first:, second:)
      None -> NotPlaced
    },
    factions: None,
    player: Some(player),
    quests: Some(quests),
    creature_index: None,
    height: None,
    seen: PlaceOnly,
    checker: Some(checker),
    first_unit: unit,
    goals:,
    open_interactions: None,
    surroundings: None,
  )
}

/// The subject of a creature a player's press named as the target of its spell, for the
/// spell's TargetCast: the creature first, with what the player's own casts hold on it
/// (`under`), whether the caster's picture shows it in combat, and the pose its place and
/// facing give, and the caster second, with its quest log. The dead flag, the factions and
/// the health of the creature (`dead`, `factions` and `health`) are the caster's picture's. A
/// creature whose maximum health no news told has no `health`, and the connection holds no
/// other vital of it, so a condition that reads one of those is `NotRead`.
/// Another player's casts on the creature are not in `under`. `creature_id` is the Creature2
/// row of the pressed creature, which type 38 reads, and `checker` and `goals` are what the caster
/// holds of its own: the client asks its one event manager, whatever unit is checked (`0x1404a0590`).
pub fn of_target(
  under under: List(lasting.Held),
  caster_unit caster_unit: Int,
  in_combat in_combat: Bool,
  target target: Pose,
  caster caster: Pose,
  quests quests: QuestView,
  creature_id creature_id: Int,
  factions factions: Factions,
  dead dead: Bool,
  cc_states cc_states: List(Int),
  health health: Option(Vital),
  checker checker: Checker,
  goals goals: goals.Goals,
) -> Subject {
  Subject(
    under:,
    second_unit: Some(caster_unit),
    in_combat:,
    vitals: case health {
      Some(held) -> dict.from_list([#(health_vital, held)])
      None -> dict.new()
    },
    difficulty: None,
    stealthed: None,
    dead: Some(dead),
    cc_states: Some(cc_states),
    state_flags: Some(0),
    effects_held: None,
    resource_slots: None,
    rolls: [],
    positions: Placed(first: target, second: caster),
    factions: Some(factions),
    player: None,
    quests: Some(quests),
    creature_index: None,
    height: None,
    seen: WholeUnit,
    checker: Some(checker),
    first_unit: NonPlayer(creature2_id: creature_id),
    goals:,
    open_interactions: None,
    surroundings: None,
  )
}

/// What a creature holds of its own and of the strike it checks a gate of (genesis_prime/shared/combat/strike_tell
/// `Gate`), for the subject `of_creature` makes.
pub type CreatureFacts {
  CreatureFacts(
    /// The creature as the client's player record reads it for types 1, 3 and 39: its level,
    /// and class 23, the class a creature has there.
    player: Player,
    /// Its two factions.
    factions: Factions,
    /// Whether it fights.
    in_combat: Bool,
    /// Its health, Vital 1: its health and its maximum health (property 7).
    health: Vital,
    /// Its shield, Vital 3: its current shield (stat 20) and its maximum shield, property 41
    /// cut to a whole number.
    shield: Vital,
    /// Its Interrupt Armor, Vital 20: the current armor and its maximum (property 44, -1.0 for
    /// infinite armor, `Vital.20.unit`).
    armor: Vital,
    /// Its Creature2Difficulty, type 179.
    difficulty: Int,
    /// Its Creature2 row, type 38.
    creature_id: Int,
    /// What the casts of every caster hold on it: the entries of its ledger of casts
    /// (`stack_ledger.held`).
    under: List(lasting.Held),
    /// The strike's caster, the check's second unit.
    caster_unit: Int,
    /// The creature's pose and the caster's, for type 108; the caster's is `None` when it
    /// is not held.
    creature: Pose,
    caster: Option(Pose),
    /// Whether it is dead: word 0x250 is set when a creature is created with no health
    /// (`InitUnitFromCreate` `0x140457bc5`, stored at `0x140457bce`) and by `SetUnitDead`
    /// (`0x14045ec90`).
    dead: Bool,
    /// The crowd-control state numbers it holds, for types 56 and 77.
    cc_states: List(Int),
  )
}

/// The class a creature's unit holds: the value every unit starts with, which no message
/// sets for a creature and no Class row has as its id, so a type 3 condition on a creature
/// fails with comparison 1 and passes with comparison 2
/// (`Prerequisite.prerequisiteTypeId.3.creature`).
pub const creature_class_id = 23

/// The breath maximum of every unit, GameFormula 55's dataint0 (`UnitBreathMax`): a creature's
/// 0x262 sends no stat 19, so its breath, Vital 2, starts at it
/// (`opcode.0x262.absent_stats`).
const breath_maximum = 100.0

/// The jump flag, bit 0x40 of the unit's state flags word, which type 86 reads
/// (`0x1404a2100` case 86).
const jump_flag_bit = 0x40

/// The moving flag, bit 0x2 of the same word, which type 87 reads (`0x1404a2100` case 87).
const moving_flag_bit = 0x2

/// The entries of a unit's crowd-control table (`Unit.CodeEnumCCState` has 28 values); a value
/// of this or more reads as an entry that is not set (`0x1404a2100` case 56).
const crowd_control_state_count = 28

/// The subject of a creature that checks a gate of a strike it was told: the creature first,
/// with `facts`, and the caster second. The creature's vitals are its health (1) and Interrupt
/// Armor (20) from `facts`, a shield (3) of 0 and a breath (2) at the breath maximum, which
/// are the values its unit holds when its 0x262 sends no stat 20 or 19
/// (`opcode.0x262.absent_stats`). The caster's own facts are not in it: a gate that reads
/// them is not a creature gate and stays on the caster's side
/// (genesis_prime/shared/spell/spell_plan `struck_gates_in_phase`).
pub fn of_creature(facts facts: CreatureFacts) -> Subject {
  Subject(
    under: facts.under,
    second_unit: Some(facts.caster_unit),
    in_combat: facts.in_combat,
    vitals: dict.from_list([
      #(1, facts.health),
      #(2, Vital(current: breath_maximum, maximum: breath_maximum)),
      #(3, facts.shield),
      #(15, Vital(current: 0.0, maximum: 0.0)),
      #(20, facts.armor),
    ]),
    difficulty: Some(compared_difficulty(difficulty: facts.difficulty)),
    stealthed: None,
    dead: Some(facts.dead),
    cc_states: Some(facts.cc_states),
    state_flags: Some(0),
    effects_held: None,
    resource_slots: None,
    rolls: [],
    positions: case facts.caster {
      Some(caster) -> Placed(first: facts.creature, second: caster)
      None -> NotPlaced
    },
    factions: Some(facts.factions),
    player: Some(facts.player),
    quests: None,
    creature_index: None,
    height: None,
    seen: WholeUnit,
    checker: None,
    first_unit: NonPlayer(creature2_id: facts.creature_id),
    goals: goals.none(),
    open_interactions: None,
    surroundings: None,
  )
}

/// A subject that holds nothing: under no cast, out of combat, with no vital, no roll, no
/// position, no player, no faction, no quest log and no creature. A condition that reads any
/// of those is `NotRead`, except type 94 (target counted), which with no creature is decided
/// as the client decides it (`0x14049f5b0`): comparison 2 passes and any other fails. One
/// that reads the subject's casts (type 15) is decided as for a unit under no cast.
pub fn bare_subject() -> Subject {
  Subject(
    under: [],
    second_unit: None,
    in_combat: False,
    vitals: dict.new(),
    difficulty: None,
    stealthed: None,
    dead: None,
    cc_states: None,
    state_flags: None,
    effects_held: None,
    resource_slots: None,
    rolls: [],
    positions: NotPlaced,
    factions: None,
    player: None,
    quests: None,
    creature_index: None,
    height: None,
    seen: WholeUnit,
    checker: None,
    first_unit: UnknownUnit,
    goals: goals.none(),
    open_interactions: None,
    surroundings: None,
  )
}

/// A subject of which only this is known: the quest is achieved (`AchievedQuestAlone`), as
/// for the player who hands it in.
pub fn of_achieved_quest(quest_id quest_id: Int) -> Subject {
  Subject(..bare_subject(), seen: AchievedQuestAlone(quest_id:))
}

/// What a type 6 condition asks of this quest's state; `Error(Nil)` for any other
/// condition.
fn state_asked(
  condition condition: Condition,
  quest_id quest_id: Int,
) -> Result(#(Comparison, Int), Nil) {
  case condition {
    QuestState(comparison:, value:, quest: Some(quest))
      if quest.id == quest_id
    -> Ok(#(comparison, value))
    _ -> Error(Nil)
  }
}

/// The difficulty the client compares for a creature of Creature2Difficulty id
/// `difficulty`: 25 for 0, which no row has (`0x14045ba40`). Row lookups take the id as
/// it is.
pub fn compared_difficulty(difficulty difficulty: Int) -> Int {
  case difficulty {
    0 -> no_difficulty_compares_as
    id -> id
  }
}

const no_difficulty_compares_as = 25

/// A subject that holds only this difficulty: under no cast, out of combat, with
/// no vital and no roll. A creature's side checks the prerequisites of its
/// attack's effects against it (genesis_prime/shared/creature/creature_attack).
pub fn of_difficulty(difficulty difficulty: Int) -> Subject {
  Subject(..bare_subject(), difficulty: Some(compared_difficulty(difficulty:)))
}

/// A subject that holds only the world difficulty the server tells (`WorldAlone`): the gate of
/// a creature spell's row passes or fails at the load when the world decides it, whoever is
/// struck, and is `NotRead` when another condition does
/// (genesis_prime/shared/creature/creature_attack).
pub fn of_world() -> Subject {
  Subject(
    ..bare_subject(),
    seen: WorldAlone,
    checker: Some(Checker(
      items: [],
      materials: [],
      book: [],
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
    )),
  )
}

/// A player struck by a creature, for a gate its own movement decides (`asks_movement_alone`):
/// the word of state flags its client last sent and the world difficulty, and nothing else.
pub fn of_movement(state_flags state_flags: Int) -> Subject {
  Subject(
    ..of_world(),
    seen: PlaceOnly,
    state_flags: Some(state_flags),
    first_unit: TheChecker,
  )
}

/// A subject that is a player about to wear an item: its factions and the player's
/// facts, under no cast, out of combat, with no vital and no roll. The equip
/// check's prerequisites (genesis_prime/character/item/equip_requirement) are checked
/// against it. `checker` is what the wearer holds of its own.
pub fn of_wearer(
  factions factions: Factions,
  player player: Player,
  checker checker: Checker,
) -> Subject {
  Subject(
    under: [],
    second_unit: None,
    in_combat: False,
    vitals: dict.new(),
    difficulty: None,
    stealthed: None,
    dead: None,
    cc_states: None,
    state_flags: None,
    effects_held: None,
    resource_slots: None,
    rolls: [],
    positions: NotPlaced,
    factions: Some(factions),
    player: Some(player),
    quests: None,
    creature_index: None,
    height: None,
    seen: WholeUnit,
    checker: Some(checker),
    first_unit: TheChecker,
    goals: goals.none(),
    open_interactions: None,
    surroundings: None,
  )
}

/// The types from 1 to 295 that have no case in the client's condition check
/// (`0x1404a2100`).
const types_without_a_case = [
  17, 21, 32, 45, 57, 58, 72, 75, 132, 144, 156, 157, 158, 161, 165, 181, 202,
  247, 249, 257, 258, 274, 282, 284,
]

/// The highest type the client's condition check has a case for (`0x1404a2100`).
const highest_type = 295

/// How many slots a bar holds: the client's list of ids is exactly this long (`0x1407580e0`),
/// and its check of type 221 scans slots 0 to 11 of it (`0x1404a2100` case 0xdd).
pub const slots_in_a_bar = 12

/// Whether a Spell4Base is in one of the slots of the bar, the scan the client's check of type
/// 221 makes (`0x1404a2100` case 0xdd): the cast's choice of a class attack's branch
/// (`unit/cast/press`) reads the bar by it too.
pub fn bar_holds(
  bar bar: List(Option(Spell4BaseId)),
  base base: Spell4BaseId,
) -> Bool {
  list.contains(list.take(bar, slots_in_a_bar), Some(base))
}

/// Whether the client's condition check has no case for a number (`0x1404a2100`): the types it
/// skips, and every number below 1 or above the highest.
fn has_no_case(type_id type_id: Int) -> Bool {
  type_id < 1
  || type_id > highest_type
  || list.contains(types_without_a_case, type_id)
}

/// Why a prerequisite does not load.
pub type LoadError {
  /// The row the load started from is not in the table.
  NoPrerequisiteRow(id: PrerequisiteId)
  /// A row nests itself through the rows on the way, the ids in order with the
  /// repeated one last.
  PrerequisiteCycle(path: List(PrerequisiteId))
  /// A type 108 condition names a PositionalRequirement row the table lacks. The client
  /// reads an objectId with no row as no arc; no row of the game names one, so the load
  /// refuses it.
  NoPositionalRequirementRow(id: Int)
  /// A quest a condition names has an objective slot whose QuestObjective row the table
  /// lacks. No slot of the game's quests does, so the load refuses it.
  NoQuestObjectiveRow(objective_id: Int)
  /// A type 19 condition names a TradeskillTier row the table lacks. The client reads an
  /// objectId with no row as false (`0x14049f0f0`); no row of the game names one but 0, so
  /// the load refuses it.
  NoTradeskillTierRow(id: Int)
  /// A type 245 condition names a DyeColorRamp row the table lacks. The client reads a ramp with
  /// no row as not held (`0x1403c16e0`); no row of the game names one, so the load refuses it.
  NoDyeColorRampRow(id: Int)
  /// A type 245 condition names a ramp that no GenericUnlockEntry of type 1 unlocks. The client
  /// reads a ramp with no unlock record as not held (`0x1403c16e0`); every ramp the game's rows
  /// name has one, so the load refuses it.
  NoDyeUnlockEntry(ramp_id: Int)
}

/// A sentence that says which row the load could not read, for the log.
pub fn describe_load_error(error error: LoadError) -> String {
  case error {
    NoPrerequisiteRow(id:) ->
      "the table Prerequisite has no row " <> int.to_string(id.value)
    PrerequisiteCycle(path:) ->
      "Prerequisite rows nest each other: "
      <> string.join(
        list.map(path, fn(id) { int.to_string(id.value) }),
        with: " > ",
      )
    NoPositionalRequirementRow(id:) ->
      "the table PositionalRequirement has no row " <> int.to_string(id)
    NoQuestObjectiveRow(objective_id:) ->
      "the table QuestObjective has no row " <> int.to_string(objective_id)
    NoTradeskillTierRow(id:) ->
      "the table TradeskillTier has no row " <> int.to_string(id)
    NoDyeColorRampRow(id:) ->
      "the table DyeColorRamp has no row " <> int.to_string(id)
    NoDyeUnlockEntry(ramp_id:) ->
      "the table GenericUnlockEntry has no entry of type 1 for the DyeColorRamp "
      <> int.to_string(ramp_id)
  }
}

/// The Prerequisite rows of the loaded tables by id, for `load`.
pub fn table_rows(
  tables tables: table_store.Tables,
) -> fn(PrerequisiteId) -> Result(prerequisite_table.Prerequisite, Nil) {
  fn(id) { prerequisite_table.get(tables:, id:) |> result.replace_error(Nil) }
}

/// The PositionalRequirement rows of the loaded tables by id, for `load`.
fn table_arcs(
  tables tables: table_store.Tables,
) -> fn(Int) -> Result(positional_requirement.PositionalRequirement, Nil) {
  fn(arc_id) {
    positional_requirement.get(tables:, id: id.PositionalRequirementId(arc_id))
  }
}

/// The quests of the loaded tables by Quest2 id, for `load`.
pub fn table_quests(
  tables tables: table_store.Tables,
) -> fn(Int) -> Result(Quest, QuestRowError) {
  fn(quest_id) { quest_row.quest_of(tables:, id: quest_id) }
}

/// The TradeskillTier rows of the loaded tables by id, for `load`.
fn table_tiers(
  tables tables: table_store.Tables,
) -> fn(Int) -> Result(tradeskill_tier.TradeskillTier, Nil) {
  fn(tier_id) { tradeskill_tier.get(tables:, id: id.TradeskillTierId(tier_id)) }
}

/// The DyeColorRamp rows of the loaded tables by id, for `load`.
fn table_ramps(
  tables tables: table_store.Tables,
) -> fn(Int) -> Result(dye_color_ramp.DyeColorRamp, Nil) {
  fn(ramp_id) { dye_color_ramp.get(tables:, id: id.DyeColorRampId(ramp_id)) }
}

/// The id of the GenericUnlockEntry of type 1 whose unlockObject is the DyeColorRamp id, from the
/// loaded tables, for `load`.
fn table_dye_entries(
  tables tables: table_store.Tables,
) -> fn(Int) -> Result(Int, Nil) {
  fn(ramp_id) {
    generic_unlock_entry.all(tables)
    |> list.find(fn(entry) {
      unlock_kind_of(type_enum: entry.generic_unlock_type_enum) == DyeUnlock
      && entry.unlock_object == ramp_id
    })
    |> result.map(fn(entry) { entry.id })
  }
}

/// What a GenericUnlockEntry unlocks: a dye when its type is 1 (`0x1403c16e0` asks for the unlock
/// record of type 1).
type UnlockKind {
  DyeUnlock
  OtherUnlock
}

fn unlock_kind_of(type_enum type_enum: Int) -> UnlockKind {
  case type_enum {
    1 -> DyeUnlock
    _ -> OtherUnlock
  }
}

/// The WorldLocation2 rows of the loaded tables by id, for `load`.
fn table_locations(
  tables tables: table_store.Tables,
) -> fn(Int) -> Result(WorldLocation2, Nil) {
  fn(location_id) {
    world_location2.get(tables:, id: id.WorldLocation2Id(location_id))
  }
}

/// The tables `load` reads, as lookups by id: the Prerequisite rows a condition nests, the
/// PositionalRequirement row of a type 108 condition, the quest of a quest condition, the
/// TradeskillTier row of a type 19 condition, the TargetGroup row of a type 44 condition and
/// the WorldLocation2 row of a type 16 condition, and the DyeColorRamp row and the unlock entry
/// of a type 245 condition.
pub type Lookups {
  Lookups(
    rows: fn(PrerequisiteId) -> Result(prerequisite_table.Prerequisite, Nil),
    arcs: fn(Int) -> Result(positional_requirement.PositionalRequirement, Nil),
    quests: fn(Int) -> Result(Quest, QuestRowError),
    tiers: fn(Int) -> Result(tradeskill_tier.TradeskillTier, Nil),
    groups: fn(Int) -> Result(target_group_table.TargetGroup, Nil),
    locations: fn(Int) -> Result(WorldLocation2, Nil),
    ramps: fn(Int) -> Result(dye_color_ramp.DyeColorRamp, Nil),
    dye_entries: fn(Int) -> Result(Int, Nil),
  )
}

/// The lookups over the loaded tables.
pub fn lookups_of(tables tables: table_store.Tables) -> Lookups {
  Lookups(
    rows: table_rows(tables:),
    arcs: table_arcs(tables:),
    quests: table_quests(tables:),
    tiers: table_tiers(tables:),
    groups: target_group.rows_of(tables:),
    locations: table_locations(tables:),
    ramps: table_ramps(tables:),
    dye_entries: table_dye_entries(tables:),
  )
}

/// The prerequisite with this id as the client keeps it (`0x1404a5190`), from the
/// tables `lookups` read, each nested row loaded in place, each type 108 condition holding
/// the arc of its PositionalRequirement row, each quest condition its quest, each type 19
/// condition its TradeskillTier row and each type 44 condition the tree of its TargetGroup.
pub fn load(
  id id: PrerequisiteId,
  lookups lookups: Lookups,
) -> Result(Prerequisite, LoadError) {
  use row <- result.try(
    lookups.rows(id) |> result.replace_error(NoPrerequisiteRow(id:)),
  )
  loaded(row:, lookups:, above: [id])
}

/// The PrerequisiteType of a nested prerequisite (`Prerequisite.prerequisiteTypeId.11`),
/// whose row `load` follows.
pub const nested_type = 11

/// The row as a prerequisite; `above` holds the ids of the rows it is nested in,
/// nearest first.
fn loaded(
  row row: prerequisite_table.Prerequisite,
  lookups lookups: Lookups,
  above above: List(PrerequisiteId),
) -> Result(Prerequisite, LoadError) {
  use conditions <- result.map(
    list.try_map(kept_conditions(row:), fn(condition) {
      use <- bool.lazy_guard(when: condition.0 == nested_type, return: fn() {
        nested_loaded(
          comparison: comparison_of(condition.1),
          id: PrerequisiteId(condition.2),
          lookups:,
          above:,
        )
      })
      condition_read(
        type_id: condition.0,
        comparison: condition.1,
        object_id: condition.2,
        value: condition.3,
        lookups:,
        above:,
      )
    }),
  )
  Prerequisite(id: PrerequisiteId(row.id), any: is_any(row:), conditions:)
}

/// A type 11 condition with the row it names loaded, none when the table has none; a
/// row already on the way is a cycle.
fn nested_loaded(
  comparison comparison: Comparison,
  id id: PrerequisiteId,
  lookups lookups: Lookups,
  above above: List(PrerequisiteId),
) -> Result(Condition, LoadError) {
  use <- bool.guard(
    when: list.contains(above, id),
    return: Error(PrerequisiteCycle(path: list.reverse([id, ..above]))),
  )
  case lookups.rows(id) {
    Error(Nil) -> Ok(Nested(comparison:, id: id.value, row: None))
    Ok(row) ->
      loaded(row:, lookups:, above: [id, ..above])
      |> result.map(fn(nested) {
        Nested(comparison:, id: id.value, row: Some(nested))
      })
  }
}

/// The gate on using the dye of a DyeColorRamp row: a prerequisite of the one condition "the
/// dye is unlocked" (type 245 with comparison 1), loaded as a row of type 245 is.
pub fn dye_gate(
  ramp_id ramp_id: Int,
  lookups lookups: Lookups,
) -> Result(Prerequisite, LoadError) {
  use condition <- result.map(
    dye_loaded(comparison: Found, ramp_id:, lookups:, above: []),
  )
  Prerequisite(id: PrerequisiteId(0), any: False, conditions: [condition])
}

/// A type 245 condition: the DyeColorRamp row of the objectId, the entry of type 1 that unlocks
/// it, and the prerequisite the ramp names loaded in place (a ramp that names 0 names none; a
/// named row already on the way is a cycle, and one the table lacks refuses the load).
fn dye_loaded(
  comparison comparison: Comparison,
  ramp_id ramp_id: Int,
  lookups lookups: Lookups,
  above above: List(PrerequisiteId),
) -> Result(Condition, LoadError) {
  use ramp <- result.try(
    lookups.ramps(ramp_id)
    |> result.replace_error(NoDyeColorRampRow(id: ramp_id)),
  )
  use entry <- result.try(
    lookups.dye_entries(ramp_id)
    |> result.replace_error(NoDyeUnlockEntry(ramp_id:)),
  )
  use ramp_prerequisite <- result.map(case ramp.prerequisite_id {
    0 -> Ok(None)
    named -> {
      let named = PrerequisiteId(named)
      use <- bool.guard(
        when: list.contains(above, named),
        return: Error(PrerequisiteCycle(path: list.reverse([named, ..above]))),
      )
      use row <- result.try(
        lookups.rows(named)
        |> result.replace_error(NoPrerequisiteRow(id: named)),
      )
      loaded(row:, lookups:, above: [named, ..above]) |> result.map(Some)
    }
  })
  DyeUnlocked(comparison:, entry:, ramp_prerequisite:)
}

/// The PrerequisiteTypes of the conditions the client keeps from the row, in
/// order: those before the first of type 0 (`0x1404a5190`).
pub fn condition_types(row row: prerequisite_table.Prerequisite) -> List(Int) {
  list.map(kept_conditions(row:), fn(condition) { condition.0 })
}

/// Whether any one kept condition is enough for the row to pass (`Prerequisite.flags`
/// bit 0), rather than all of them (`0x1404a1ca0`).
pub fn is_any(row row: prerequisite_table.Prerequisite) -> Bool {
  row.flags % 2 != 0
}

/// The Spell4 ids of the live casts the row's kept conditions read (`live_cast_of`), whatever
/// the comparison.
pub fn live_cast_spells(
  row row: prerequisite_table.Prerequisite,
) -> List(Spell4Id) {
  list.filter_map(kept_conditions(row:), fn(condition) {
    live_cast_of(condition:) |> result.map(fn(cast) { cast.1 })
  })
}

/// The Spell4Effects ids of the row's type 102 conditions, whether the unit holds an effect:
/// each condition's objectId.
pub fn held_effect_ids(row row: prerequisite_table.Prerequisite) -> List(Int) {
  list.filter_map(kept_conditions(row:), fn(condition) {
    let #(type_id, _, object_id, _) = condition
    case type_id == 102 {
      True -> Ok(object_id)
      False -> Error(Nil)
    }
  })
}

/// The Item2 ids whose looks must not be unlocked for the row to pass: the objectId of each type
/// 275 condition with the comparison 2, and none for a row that one condition is enough for.
pub fn looks_refused(row row: prerequisite_table.Prerequisite) -> List(Int) {
  use <- bool.guard(when: is_any(row:), return: [])
  list.filter_map(kept_conditions(row:), fn(condition) {
    let #(type_id, comparison, object_id, _) = condition
    case type_id == 275 && comparison_of(comparison) == NotFound {
      True -> Ok(object_id)
      False -> Error(Nil)
    }
  })
}

/// The comparison and the Spell4 of a condition that reads a live cast: type 15, whether a live
/// cast of the Spell4 has the unit as a target, and type 50, whether a cast of it by the check's
/// second unit holds a node on the unit (`Prerequisite.prerequisiteTypeId.15` and `.50`). The
/// condition is one of `kept_conditions`: (type, comparison, objectId, value). Any other type
/// gives `Error(Nil)`.
pub fn live_cast_of(
  condition condition: #(Int, Int, Int, Int),
) -> Result(#(Comparison, Spell4Id), Nil) {
  let #(type_id, comparison, object_id, value) = condition
  case condition_of(type_id:, comparison:, object_id:, value:) {
    TargetOfLiveCast(comparison:, spell4_id:)
    | UnderCastBy(comparison:, spell4_id:) -> Ok(#(comparison, spell4_id))
    StackCount(..)
    | StackCountByCaster(..)
    | InCombat(..)
    | Roll(..)
    | VitalPercent(..)
    | VitalCurrent(..)
    | Nested(..)
    | ResourceSlot(..)
    | UnderGroup(..)
    | Stealthed(..)
    | Difficulty(..)
    | CurrentFaction(..)
    | BaseFaction(..)
    | UnitLevel(..)
    | TrueLevel(..)
    | DeathState(..)
    | CcStateSet(..)
    | AnyCcState(..)
    | JumpFlag(..)
    | MovingFlag(..)
    | EffectHeld(..)
    | PlayerRace(..)
    | UnitClass(..)
    | InZone(..)
    | IsPlayer(..)
    | PlayerPath(..)
    | Gender(..)
    | InWorld(..)
    | QuestState(..)
    | ObjectiveDone(..)
    | ObjectiveOpen(..)
    | TargetCounted(..)
    | ObjectiveProgress(..)
    | NeverHeld(..)
    | FirstUnitPresent(..)
    | TitleOwned(..)
    | AmpUnlocked(..)
    | NeverMet
    | ServerGated(..)
    | IsCreature(..)
    | InTargetGroup(..)
    | SpellKnown(..)
    | BarHolds(..)
    | AmpHeld(..)
    | EntitlementCount(..)
    | ActionSetOpen(..)
    | ItemHeld(..)
    | WorldDifficulty(..)
    | WorldPrimeLevel(..)
    | InDuel(..)
    | HealthyGamingState(..)
    | ObjectiveStatus(..)
    | ObjectiveBit(..)
    | ObjectiveCount(..)
    | PublicEventActive(..)
    | PlaneShared(..)
    | MountAllowedHere(..)
    | CarriesCasterGroup(..)
    | CreatureNearby(..)
    | InArc(..)
    | WorldDistance(..)
    | HeldTradeskillTier(..)
    | DyeUnlocked(..)
    | LookUnlocked(..)
    | InteractionActive(..)
    | AchievementCompleted(..)
    | AchievementBitSet(..)
    | Unread(..)
    | NoCase -> Error(Nil)
  }
}

/// The AMP a row gates on, when its one kept condition is type 227 with comparison 1: the row is
/// met exactly while the player holds the AMP (`Prerequisite.prerequisiteTypeId.227`). A row
/// with another condition, or more than one, names no such AMP.
pub fn gating_amp(
  row row: prerequisite_table.Prerequisite,
) -> Option(EldanAugmentationId) {
  case kept_conditions(row:) {
    [#(227, 1, object_id, _)] -> Some(EldanAugmentationId(object_id))
    _ -> None
  }
}

/// The conditions the client keeps, each as (type, comparison, objectId, value).
pub fn kept_conditions(
  row row: prerequisite_table.Prerequisite,
) -> List(#(Int, Int, Int, Int)) {
  [
    #(
      row.prerequisite_type_id0,
      row.prerequisite_comparison_id0,
      row.object_id0,
      row.value0,
    ),
    #(
      row.prerequisite_type_id1,
      row.prerequisite_comparison_id1,
      row.object_id1,
      row.value1,
    ),
    #(
      row.prerequisite_type_id2,
      row.prerequisite_comparison_id2,
      row.object_id2,
      row.value2,
    ),
  ]
  |> list.take_while(fn(condition) { condition.0 != 0 })
}

/// A condition decoded: type 108 reads its arc through `lookups.arcs`, the quest types read
/// their quest through `lookups.quests`, type 19 reads its tier through `lookups.tiers`, every
/// other type is `condition_of`.
fn condition_read(
  type_id type_id: Int,
  comparison comparison: Int,
  object_id object_id: Int,
  value value: Int,
  lookups lookups: Lookups,
  above above: List(PrerequisiteId),
) -> Result(Condition, LoadError) {
  case type_id {
    245 ->
      dye_loaded(
        comparison: comparison_of(comparison),
        ramp_id: object_id,
        lookups:,
        above:,
      )
    108 ->
      arc_of(object_id:, arcs: lookups.arcs)
      |> result.map(fn(arc) {
        InArc(comparison: comparison_of(comparison), arc:)
      })
    19 ->
      named_row(
        object_id:,
        rows: lookups.tiers,
        decoded: fn(row) {
          TierRow(tradeskill_id: row.trade_skill_id, tier: row.tier)
        },
        missing: NoTradeskillTierRow,
      )
      |> result.map(fn(row) {
        HeldTradeskillTier(relation: relation_of(code: comparison), row:)
      })
    44 ->
      Ok(target_group_condition(comparison:, value:, groups: lookups.groups))
    16 ->
      Ok(WorldDistance(
        relation: relation_of(code: comparison),
        location: option.from_result(lookups.locations(object_id)),
        value:,
      ))
    6 | 68 | 43 | 94 | 22 | 23 | 33 | 34 | 35 | 36 ->
      quest_named(object_id:, quests: lookups.quests)
      |> result.map(fn(quest) {
        quest_condition(type_id:, comparison:, value:, quest:)
      })
    _ -> Ok(condition_of(type_id:, comparison:, object_id:, value:))
  }
}

/// A type 44 condition: the tree of the TargetGroup the value names. The client fails a value
/// of 0 whatever the comparison and the unit (`0x14049ee40`), so it is `NeverMet`. A tree that
/// tests a value of the unit the server does not hold for a gate's unit (`value_not_held`)
/// stays `Unread(44)` with the type, so no gate decides on a guess.
fn target_group_condition(
  comparison comparison: Int,
  value value: Int,
  groups groups: fn(Int) -> Result(target_group_table.TargetGroup, Nil),
) -> Condition {
  use <- bool.guard(when: value == 0, return: NeverMet)
  let tree = target_group.load(group: value, rows: groups)
  case list.any(target_group.kinds_read(tree:), value_not_held) {
    True -> Unread(prerequisite_type: 44)
    False -> InTargetGroup(comparison: comparison_of(comparison), tree:)
  }
}

/// Whether a TargetGroup kind tests a value of the unit the server does not hold for the unit
/// a gate is tested on: a creature set, a UnitRace, a race or a class. The Creature2 id and the
/// faction are the two it holds (the faction only for a unit whose subject carries `factions`).
fn value_not_held(kind: target_group_kind.Kind) -> Bool {
  case kind {
    target_group_kind.BySet
    | target_group_kind.ByUnitRace
    | target_group_kind.NotUnitRace
    | target_group_kind.ByRace
    | target_group_kind.NotRace
    | target_group_kind.ByClass
    | target_group_kind.NotClass -> True
    target_group_kind.ByCreature
    | target_group_kind.NotCreature
    | target_group_kind.ByFaction
    | target_group_kind.NotFaction
    | target_group_kind.AllOf
    | target_group_kind.AnyOf
    | target_group_kind.Unread(_) -> False
  }
}

/// Whether a TargetGroup kind tests the unit's current faction: types 3 and 4.
fn reads_faction(kind: target_group_kind.Kind) -> Bool {
  kind == target_group_kind.ByFaction || kind == target_group_kind.NotFaction
}

/// The quest a condition's objectId names: none when the table has no Quest2 row for
/// it, which the client reads as an unknown quest (`0x1405a8a40`).
fn quest_named(
  object_id object_id: Int,
  quests quests: fn(Int) -> Result(Quest, QuestRowError),
) -> Result(Option(Quest), LoadError) {
  case quests(object_id) {
    Ok(quest) -> Ok(Some(quest))
    Error(quest_row.NoQuestRow) -> Ok(None)
    Error(quest_row.NoObjectiveRow(objective_id:)) ->
      Error(NoQuestObjectiveRow(objective_id:))
  }
}

/// A quest condition (types 6, 68, 43, 94, 22, 23, 33, 34, 35 and 36) of this quest.
fn quest_condition(
  type_id type_id: Int,
  comparison comparison: Int,
  value value: Int,
  quest quest: Option(Quest),
) -> Condition {
  case type_id {
    6 -> QuestState(comparison: comparison_of(comparison), value:, quest:)
    68 ->
      ObjectiveDone(
        comparison: comparison_of(comparison),
        index: unsigned(value),
        quest:,
      )
    43 ->
      ObjectiveOpen(
        comparison: comparison_of(comparison),
        index: unsigned(value),
        quest:,
      )
    94 ->
      TargetCounted(
        comparison: comparison_of(comparison),
        index: unsigned(value),
        quest:,
      )
    _ ->
      ObjectiveProgress(
        prerequisite_type: type_id,
        relation: relation_of(code: comparison),
        index: progress_index(type_id:),
        value:,
        quest:,
      )
  }
}

/// The objective that type 22, 23, 33, 34, 35 or 36 reads (the client's cases 0x16,
/// 0x17 and 0x21 to 0x24 of `0x1404a2100` pass the index 0 to 5 to `0x14049f4d0`).
fn progress_index(type_id type_id: Int) -> Int {
  case type_id {
    22 -> 0
    23 -> 1
    33 -> 2
    34 -> 3
    35 -> 4
    _ -> 5
  }
}

/// The row a condition's objectId names, decoded: none for 0, which the client reads as no row
/// (`0x14049d96b`, `0x14049f0f0`), else the table's row, or `missing` of the id when the table
/// has none.
fn named_row(
  object_id object_id: Int,
  rows rows: fn(Int) -> Result(row, Nil),
  decoded decoded: fn(row) -> decoded,
  missing missing: fn(Int) -> LoadError,
) -> Result(Option(decoded), LoadError) {
  case object_id {
    0 -> Ok(None)
    row_id ->
      case rows(row_id) {
        Ok(row) -> Ok(Some(decoded(row)))
        Error(Nil) -> Error(missing(row_id))
      }
  }
}

/// The arc a type 108 condition's objectId names: none for 0, which the client reads as no
/// arc (`0x14049d96b`), else the row's.
fn arc_of(
  object_id object_id: Int,
  arcs arcs: fn(Int) ->
    Result(positional_requirement.PositionalRequirement, Nil),
) -> Result(Option(Arc), LoadError) {
  named_row(
    object_id:,
    rows: arcs,
    decoded: fn(row) {
      Arc(
        center: row.angle_center,
        range: row.angle_range,
        turns_with_second: int.bitwise_and(row.flags, 1) == 1,
      )
    },
    missing: NoPositionalRequirementRow,
  )
}

/// The one decode of a condition's type: every type the server reads has its own
/// variant, every other is `Unread` or has no case. The coverage measure counts a
/// type as handled when this does not give `Unread` for it (`is_read`).
fn condition_of(
  type_id type_id: Int,
  comparison comparison: Int,
  object_id object_id: Int,
  value value: Int,
) -> Condition {
  case type_id {
    15 ->
      TargetOfLiveCast(
        comparison: comparison_of(comparison),
        spell4_id: Spell4Id(value),
      )
    28 -> InCombat(comparison: comparison_of(comparison))
    50 ->
      UnderCastBy(
        comparison: comparison_of(comparison),
        spell4_id: Spell4Id(value),
      )
    59 ->
      StackCount(
        relation: relation_of(code: comparison),
        spell4_id: Spell4Id(object_id),
        value:,
      )
    60 ->
      StackCountByCaster(
        relation: relation_of(code: comparison),
        spell4_id: Spell4Id(object_id),
        value:,
      )
    37 -> Roll(relation: relation_of(code: comparison), value:)
    40 ->
      VitalPercent(
        prerequisite_type: type_id,
        relation: relation_of(code: comparison),
        vital: health_vital,
        value:,
      )
    71 ->
      VitalPercent(
        prerequisite_type: type_id,
        relation: relation_of(code: comparison),
        vital: object_id,
        value:,
      )
    73 ->
      VitalCurrent(
        relation: relation_of(code: comparison),
        vital: object_id,
        value:,
      )
    11 ->
      Nested(comparison: comparison_of(comparison), id: object_id, row: None)
    64 ->
      ResourceSlot(
        relation: relation_of(code: comparison),
        slot: signed(object_id),
        value:,
      )
    129 -> UnderGroup(comparison: comparison_of(comparison), group: object_id)
    116 -> Stealthed(comparison: comparison_of(comparison))
    179 -> Difficulty(relation: relation_of(code: comparison), object_id:)
    4 -> CurrentFaction(comparison: comparison_of(comparison), value:)
    250 -> BaseFaction(comparison: comparison_of(comparison), value:)
    1 -> UnitLevel(relation: relation_of(code: comparison), value:)
    177 -> TrueLevel(relation: relation_of(code: comparison), value:)
    12 -> DeathState(comparison: comparison_of(comparison), value:)
    56 -> CcStateSet(comparison: comparison_of(comparison), value:)
    77 -> AnyCcState(comparison: comparison_of(comparison))
    86 -> JumpFlag(comparison: comparison_of(comparison))
    87 -> MovingFlag(comparison: comparison_of(comparison))
    102 ->
      EffectHeld(comparison: comparison_of(comparison), effect_id: object_id)
    2 -> PlayerRace(comparison: comparison_of(comparison), value:)
    3 -> UnitClass(comparison: comparison_of(comparison), value:)
    26 -> InZone(comparison: comparison_of(comparison), value:)
    39 -> IsPlayer(comparison: comparison_of(comparison))
    52 -> PlayerPath(comparison: comparison_of(comparison), value:)
    10 -> Gender(comparison: comparison_of(comparison), value:)
    109 -> InWorld(comparison: comparison_of(comparison), world_id: object_id)
    83 | 125 | 69 | 74 | 190 -> NeverHeld(comparison: comparison_of(comparison))
    275 ->
      LookUnlocked(comparison: comparison_of(comparison), item2_id: object_id)
    295 -> FirstUnitPresent(comparison: comparison_of(comparison))
    288 -> TitleOwned(comparison: comparison_of(comparison))
    231 -> AmpUnlocked(comparison: comparison_of(comparison))
    273 ->
      EntitlementCount(
        relation: relation_of(code: comparison),
        entitlement_id: object_id,
        value:,
      )
    243 -> NeverMet
    47 | 27 | 30 | 76 | 142 | 167 | 193 | 203 ->
      ServerGated(prerequisite_type: type_id)
    38 -> IsCreature(comparison: comparison_of(comparison), value:)
    214 ->
      SpellKnown(
        comparison: comparison_of(comparison),
        spell4_base_id: object_id,
      )
    221 ->
      BarHolds(comparison: comparison_of(comparison), spell4_base_id: object_id)
    227 ->
      AmpHeld(
        comparison: comparison_of(comparison),
        eldan_augmentation_id: EldanAugmentationId(object_id),
      )
    13 -> item_held(type_id:, comparison:, value:, locations: 0x1)
    14 -> item_held(type_id:, comparison:, value:, locations: 0x303)
    246 -> item_held(type_id:, comparison:, value:, locations: 0x707)
    143 -> WorldDifficulty(comparison: comparison_of(comparison), value:)
    290 -> WorldPrimeLevel(relation: relation_of(code: comparison), value:)
    204 -> InDuel(comparison: comparison_of(comparison))
    7 ->
      AchievementCompleted(
        comparison: comparison_of(comparison),
        achievement_id: object_id,
        value:,
      )
    201 ->
      AchievementBitSet(
        comparison: comparison_of(comparison),
        achievement_id: object_id,
        bit: value,
      )
    170 ->
      InteractionActive(
        comparison: comparison_of(comparison),
        interaction_id: value,
      )
    269 ->
      HealthyGamingState(relation: relation_of(code: comparison), object_id:)
    117 -> PublicEventActive(comparison: comparison_of(comparison))
    123 ->
      ObjectiveCount(
        relation: relation_of(code: comparison),
        objective: object_id,
        value:,
      )
    31 ->
      CreatureNearby(
        comparison: comparison_of(comparison),
        creature_id: object_id,
        within: unsigned(value),
      )
    232 -> PlaneShared(comparison: comparison_of(comparison), value:)
    239 ->
      ActionSetOpen(comparison: comparison_of(comparison), action_set: value)
    194 | 195 ->
      MountAllowedHere(
        comparison: comparison_of(comparison),
        prerequisite_type: type_id,
      )
    118 ->
      ObjectiveStatus(
        comparison: comparison_of(comparison),
        objective: object_id,
        value:,
      )
    119 ->
      ObjectiveBit(comparison: comparison_of(comparison), objective: object_id)
    130 ->
      CarriesCasterGroup(
        comparison: comparison_of(comparison),
        group: object_id,
      )
    6 | 68 | 43 | 94 | 22 | 23 | 33 | 34 | 35 | 36 ->
      quest_condition(type_id:, comparison:, value:, quest: None)
    _ ->
      case has_no_case(type_id:) {
        True -> NoCase
        False -> Unread(prerequisite_type: type_id)
      }
  }
}

/// A condition on an item held in the inventory locations of a mask: the value is the
/// Item2 id (`0x1403ac590`).
fn item_held(
  type_id type_id: Int,
  comparison comparison: Int,
  value value: Int,
  locations locations: Int,
) -> Condition {
  ItemHeld(
    prerequisite_type: type_id,
    comparison: comparison_of(comparison),
    item2_id: value,
    locations:,
  )
}

/// Whether the server decides a condition of this PrerequisiteType: the types it
/// reads and the types the client's check has no case for, which fail
/// (`0x1404a2100`). The coverage measure's "handled".
pub fn is_read(type_id type_id: Int) -> Bool {
  use <- bool.guard(when: list.contains(row_named_types, type_id), return: True)
  case condition_of(type_id:, comparison: 0, object_id: 0, value: 0) {
    Unread(..) -> False
    TargetOfLiveCast(..)
    | UnderCastBy(..)
    | StackCount(..)
    | StackCountByCaster(..)
    | InCombat(..)
    | Roll(..)
    | VitalPercent(..)
    | VitalCurrent(..)
    | Nested(..)
    | ResourceSlot(..)
    | UnderGroup(..)
    | Stealthed(..)
    | Difficulty(..)
    | CurrentFaction(..)
    | BaseFaction(..)
    | UnitLevel(..)
    | TrueLevel(..)
    | DeathState(..)
    | CcStateSet(..)
    | AnyCcState(..)
    | JumpFlag(..)
    | MovingFlag(..)
    | EffectHeld(..)
    | PlayerRace(..)
    | UnitClass(..)
    | InZone(..)
    | IsPlayer(..)
    | PlayerPath(..)
    | Gender(..)
    | InWorld(..)
    | QuestState(..)
    | ObjectiveDone(..)
    | ObjectiveOpen(..)
    | TargetCounted(..)
    | ObjectiveProgress(..)
    | NeverHeld(..)
    | FirstUnitPresent(..)
    | TitleOwned(..)
    | AmpUnlocked(..)
    | NeverMet
    | ServerGated(..)
    | IsCreature(..)
    | InTargetGroup(..)
    | SpellKnown(..)
    | BarHolds(..)
    | AmpHeld(..)
    | EntitlementCount(..)
    | ActionSetOpen(..)
    | ItemHeld(..)
    | WorldDifficulty(..)
    | WorldPrimeLevel(..)
    | InDuel(..)
    | HealthyGamingState(..)
    | ObjectiveStatus(..)
    | ObjectiveBit(..)
    | ObjectiveCount(..)
    | PublicEventActive(..)
    | PlaneShared(..)
    | MountAllowedHere(..)
    | CarriesCasterGroup(..)
    | CreatureNearby(..)
    | InArc(..)
    | WorldDistance(..)
    | HeldTradeskillTier(..)
    | DyeUnlocked(..)
    | LookUnlocked(..)
    | InteractionActive(..)
    | AchievementCompleted(..)
    | AchievementBitSet(..)
    | NoCase -> True
  }
}

/// The types whose decode needs a row of a table they name, so `condition_of` alone gives
/// them no variant and `condition_read` decodes them: 108 (its PositionalRequirement row),
/// 19 (its TradeskillTier row), 44 (its TargetGroup row), 16 (its WorldLocation2 row) and 245
/// (its DyeColorRamp row and the unlock entry of the ramp).
pub const row_named_types = [108, 19, 44, 16, 245]

/// The casts that bound this prerequisite: each spell it passes only while the caster
/// holds fewer than a number of casts of (type 60, Less), with the number. None when any
/// one of several conditions passes it, so no one of them bounds it.
pub fn casts_held_below(
  prerequisite prerequisite: Prerequisite,
) -> List(#(Spell4Id, Int)) {
  case prerequisite.any, prerequisite.conditions {
    True, [_, _, ..] -> []
    _, conditions ->
      list.filter_map(conditions, fn(condition) {
        case condition {
          StackCountByCaster(relation: Less, spell4_id:, value:) ->
            Ok(#(spell4_id, value))
          _ -> Error(Nil)
        }
      })
  }
}

/// Whether the prerequisite refuses a unit that is already under the Spell4: all its
/// conditions must hold, and one is that no cast of the spell is on the unit (a type 15 or 50,
/// not).
pub fn refuses_under(
  prerequisite prerequisite: Prerequisite,
  spell4_id spell4_id: Spell4Id,
) -> Bool {
  case prerequisite.any, prerequisite.conditions {
    True, [_, _, ..] -> False
    _, conditions ->
      list.contains(conditions, TargetOfLiveCast(NotFound, spell4_id))
      || list.contains(conditions, UnderCastBy(NotFound, spell4_id))
  }
}

/// The prerequisite's Prerequisite id.
pub fn id(prerequisite prerequisite: Prerequisite) -> PrerequisiteId {
  prerequisite.id
}

/// The percent of its health a unit may have at most for the prerequisite to pass, when all
/// its conditions must hold and one bounds the health from above (a type 40, or a type 71 of
/// Health): none for any other.
pub fn health_at_most(prerequisite prerequisite: Prerequisite) -> Option(Int) {
  case prerequisite {
    Prerequisite(any: True, ..) -> None
    Prerequisite(any: False, conditions:, ..) ->
      list.filter_map(conditions, health_bound)
      |> list.reduce(int.min)
      |> option.from_result
  }
}

/// The greatest percent of its health the condition lets a unit hold, for a condition that
/// bounds the health from above.
fn health_bound(condition condition: Condition) -> Result(Int, Nil) {
  case condition {
    VitalPercent(relation:, vital:, value:, ..) if vital == health_vital ->
      upper_bound(relation:, value:)
    _ -> Error(Nil)
  }
}

/// The greatest whole number that stands in the relation to the value, for the two relations
/// that bound from above.
fn upper_bound(
  relation relation: Relation,
  value value: Int,
) -> Result(Int, Nil) {
  case relation {
    AtMost -> Ok(value)
    Less -> Ok(value - 1)
    Equal | NotEqual | Greater | AtLeast | NeverRelation(..) -> Error(Nil)
  }
}

/// How many rolls a check of the prerequisite takes: one for each type 37
/// condition kept, in the rows it nests too.
pub fn rolls_needed(prerequisite prerequisite: Prerequisite) -> Int {
  list.map(prerequisite.conditions, fn(condition) {
    case condition {
      Roll(..) -> 1
      Nested(row: Some(nested), ..) -> rolls_needed(prerequisite: nested)
      DyeUnlocked(ramp_prerequisite: Some(ramp), ..) ->
        rolls_needed(prerequisite: ramp)
      Nested(row: None, ..)
      | TargetOfLiveCast(..)
      | UnderCastBy(..)
      | StackCount(..)
      | StackCountByCaster(..)
      | InCombat(..)
      | VitalPercent(..)
      | VitalCurrent(..)
      | ResourceSlot(..)
      | UnderGroup(..)
      | Stealthed(..)
      | Difficulty(..)
      | CurrentFaction(..)
      | BaseFaction(..)
      | UnitLevel(..)
      | TrueLevel(..)
      | DeathState(..)
      | CcStateSet(..)
      | AnyCcState(..)
      | JumpFlag(..)
      | MovingFlag(..)
      | EffectHeld(..)
      | PlayerRace(..)
      | UnitClass(..)
      | InZone(..)
      | IsPlayer(..)
      | PlayerPath(..)
      | Gender(..)
      | InWorld(..)
      | QuestState(..)
      | ObjectiveDone(..)
      | ObjectiveOpen(..)
      | TargetCounted(..)
      | ObjectiveProgress(..)
      | NeverHeld(..)
      | FirstUnitPresent(..)
      | TitleOwned(..)
      | AmpUnlocked(..)
      | NeverMet
      | ServerGated(..)
      | IsCreature(..)
      | InTargetGroup(..)
      | SpellKnown(..)
      | BarHolds(..)
      | AmpHeld(..)
      | EntitlementCount(..)
      | ActionSetOpen(..)
      | ItemHeld(..)
      | WorldDifficulty(..)
      | WorldPrimeLevel(..)
      | InDuel(..)
      | HealthyGamingState(..)
      | ObjectiveStatus(..)
      | ObjectiveBit(..)
      | ObjectiveCount(..)
      | PublicEventActive(..)
      | PlaneShared(..)
      | MountAllowedHere(..)
      | CarriesCasterGroup(..)
      | CreatureNearby(..)
      | InArc(..)
      | WorldDistance(..)
      | HeldTradeskillTier(..)
      | DyeUnlocked(ramp_prerequisite: None, ..)
      | LookUnlocked(..)
      | InteractionActive(..)
      | AchievementCompleted(..)
      | AchievementBitSet(..)
      | NoCase
      | Unread(..) -> 0
    }
  })
  |> int.sum
}

/// Whether the row's conditions are all of an achievement the player has completed or of a
/// question open before it, and there is one: nothing of a quest opens or closes such a gate.
pub fn reads_achievements_and_questions_alone(
  prerequisite prerequisite: Prerequisite,
) -> Bool {
  prerequisite.conditions != []
  && list.all(prerequisite.conditions, fn(condition) {
    result.is_ok(of_an_achievement(condition:))
    || result.is_ok(of_a_question(condition:))
  })
}

fn of_an_achievement(condition condition: Condition) -> Result(Int, Nil) {
  case condition {
    AchievementCompleted(achievement_id:, ..) -> Ok(achievement_id)
    _ -> Error(Nil)
  }
}

fn of_a_question(condition condition: Condition) -> Result(Int, Nil) {
  case condition {
    InteractionActive(interaction_id:, ..) -> Ok(interaction_id)
    _ -> Error(Nil)
  }
}

/// The objectives the prerequisite names as open, as (Quest2 id, objective index): its
/// type 43 conditions of comparison 1, and those of the rows its type 11 conditions of
/// comparison 1 nest (`Prerequisite.prerequisiteTypeId.43`, `.11`). A quest the tables
/// hold no row for names none.
pub fn objective_links(
  prerequisite prerequisite: Prerequisite,
) -> List(#(Int, Int)) {
  list.flat_map(prerequisite.conditions, fn(condition) {
    case condition {
      ObjectiveOpen(comparison: Found, index:, quest: Some(quest)) -> [
        #(quest.id, index),
      ]
      Nested(comparison: Found, row: Some(nested), ..) ->
        objective_links(prerequisite: nested)
      Nested(..)
      | ObjectiveOpen(..)
      | TargetOfLiveCast(..)
      | UnderCastBy(..)
      | StackCount(..)
      | StackCountByCaster(..)
      | InCombat(..)
      | Roll(..)
      | VitalPercent(..)
      | VitalCurrent(..)
      | ResourceSlot(..)
      | UnderGroup(..)
      | Stealthed(..)
      | Difficulty(..)
      | CurrentFaction(..)
      | BaseFaction(..)
      | UnitLevel(..)
      | TrueLevel(..)
      | DeathState(..)
      | CcStateSet(..)
      | AnyCcState(..)
      | JumpFlag(..)
      | MovingFlag(..)
      | EffectHeld(..)
      | PlayerRace(..)
      | UnitClass(..)
      | InZone(..)
      | IsPlayer(..)
      | PlayerPath(..)
      | Gender(..)
      | InWorld(..)
      | QuestState(..)
      | ObjectiveDone(..)
      | TargetCounted(..)
      | ObjectiveProgress(..)
      | NeverMet
      | ServerGated(..)
      | IsCreature(..)
      | InTargetGroup(..)
      | SpellKnown(..)
      | BarHolds(..)
      | AmpHeld(..)
      | EntitlementCount(..)
      | ActionSetOpen(..)
      | ItemHeld(..)
      | WorldDifficulty(..)
      | WorldPrimeLevel(..)
      | InDuel(..)
      | HealthyGamingState(..)
      | ObjectiveStatus(..)
      | ObjectiveBit(..)
      | ObjectiveCount(..)
      | PublicEventActive(..)
      | PlaneShared(..)
      | MountAllowedHere(..)
      | CarriesCasterGroup(..)
      | CreatureNearby(..)
      | InArc(..)
      | WorldDistance(..)
      | HeldTradeskillTier(..)
      | DyeUnlocked(..)
      | LookUnlocked(..)
      | InteractionActive(..)
      | AchievementCompleted(..)
      | AchievementBitSet(..)
      | NeverHeld(..)
      | FirstUnitPresent(..)
      | TitleOwned(..)
      | AmpUnlocked(..)
      | NoCase
      | Unread(..) -> []
    }
  })
}

/// The PrerequisiteTypes, in the prerequisite and the rows it nests, that a press cannot
/// check a gate of a Proxy with, each once: a type a check on the unit side cannot decide
/// (`unit_unread_types`), type 37, which draws a roll, and types 50, 108 and 130, which read the
/// second unit, which the client sets to the target of the unit that presses
/// (`ResolveProxyByCasterApply` `0x1403d3520`) while the subject here holds the caster.
pub fn press_unread_types(
  prerequisite prerequisite: Prerequisite,
) -> List(Int) {
  list.flat_map(prerequisite.conditions, fn(condition) {
    case condition {
      Nested(row: Some(nested), ..) -> press_unread_types(prerequisite: nested)
      Unread(prerequisite_type:) -> [prerequisite_type]
      AchievementCompleted(..) -> [7]
      InteractionActive(..) -> [170]
      AchievementBitSet(..) -> [201]
      EntitlementCount(..) -> [273]
      Roll(..) -> [37]
      UnderCastBy(..) -> [50]
      StackCountByCaster(..) -> [60]
      InArc(..) -> [108]
      CarriesCasterGroup(..) -> [130]
      CreatureNearby(..) -> [31]
      DyeUnlocked(ramp_prerequisite: Some(ramp), ..) ->
        press_unread_types(prerequisite: ramp)
      Nested(row: None, ..)
      | TargetOfLiveCast(..)
      | StackCount(..)
      | InCombat(..)
      | VitalPercent(..)
      | VitalCurrent(..)
      | ResourceSlot(..)
      | UnderGroup(..)
      | Stealthed(..)
      | Difficulty(..)
      | CurrentFaction(..)
      | BaseFaction(..)
      | UnitLevel(..)
      | TrueLevel(..)
      | DeathState(..)
      | CcStateSet(..)
      | AnyCcState(..)
      | JumpFlag(..)
      | MovingFlag(..)
      | EffectHeld(..)
      | PlayerRace(..)
      | UnitClass(..)
      | InZone(..)
      | IsPlayer(..)
      | PlayerPath(..)
      | Gender(..)
      | InWorld(..)
      | QuestState(..)
      | ObjectiveDone(..)
      | ObjectiveOpen(..)
      | TargetCounted(..)
      | ObjectiveProgress(..)
      | NeverHeld(..)
      | FirstUnitPresent(..)
      | TitleOwned(..)
      | AmpUnlocked(..)
      | NeverMet
      | ServerGated(..)
      | IsCreature(..)
      | InTargetGroup(..)
      | SpellKnown(..)
      | BarHolds(..)
      | AmpHeld(..)
      | ActionSetOpen(..)
      | ItemHeld(..)
      | WorldDifficulty(..)
      | WorldPrimeLevel(..)
      | InDuel(..)
      | HealthyGamingState(..)
      | ObjectiveStatus(..)
      | ObjectiveBit(..)
      | ObjectiveCount(..)
      | PublicEventActive(..)
      | PlaneShared(..)
      | MountAllowedHere(..)
      | HeldTradeskillTier(..)
      | DyeUnlocked(ramp_prerequisite: None, ..)
      | LookUnlocked(..)
      | WorldDistance(..)
      | NoCase -> []
    }
  })
  |> list.unique
}

/// The PrerequisiteTypes, in the prerequisite and the rows it nests, that a unit the
/// caster struck cannot be checked against, each once: 15, 59 and 129, which read every
/// caster's casts on the unit, and 102, which reads the effects listed on it, so only the
/// unit's owner can hold them. A creature the strike names holds the casts of 15, 59 and 129 in
/// its ledger and checks a gate of them with its own state (`checked_by_creature`); the caster
/// reads none of them of a unit it struck. Every other type is one of the creature's own facts
/// (`of_creature`) or the caster's, and is read.
pub fn struck_unread_types(
  prerequisite prerequisite: Prerequisite,
) -> List(Int) {
  list.filter(unread_on_a_struck_unit(prerequisite:), list.contains(
    casts_held_types,
    _,
  ))
}

/// The PrerequisiteTypes that read the casts held on a unit: 15, 59 and 129 read every
/// caster's, 102 the effects listed on it.
pub const casts_held_types = [15, 59, 102, 129]

/// The PrerequisiteTypes of the conditions the client decides and a check of the character
/// does not, in the prerequisite and the rows it nests, each once: those the server does not
/// decode, type 170, which only a press of a unit reads, and type 31, which only a player's
/// press reads, as it reads the units the player is shown.
pub fn unread_types(prerequisite prerequisite: Prerequisite) -> List(Int) {
  unread_by(prerequisite:, on_the_character: True, reading_height: True)
}

/// The PrerequisiteTypes a check on the unit side cannot decide, each once: those of
/// `unread_types`, the achievement types 7 and 201 and the entitlement type 273. The spell plan
/// treats a gate on the unit side that names one as one the server has not decoded. A check the
/// unit makes reads 7 and 201 from its copy of the entries (`prerequisite_player.checker_of`)
/// and holds no account counts for 273.
pub fn unit_unread_types(prerequisite prerequisite: Prerequisite) -> List(Int) {
  unread_by(prerequisite:, on_the_character: False, reading_height: True)
}

/// The PrerequisiteTypes a target apply gate holds that the cast rule cannot decide, each once:
/// those of `unit_unread_types` and type 16, whose height only a player's own cast rule holds and
/// which the client tests in no target apply column (`Prerequisite.prerequisiteTypeId.16.subject`).
pub fn target_unread_types(
  prerequisite prerequisite: Prerequisite,
) -> List(Int) {
  unread_by(prerequisite:, on_the_character: False, reading_height: False)
}

fn unread_by(
  prerequisite prerequisite: Prerequisite,
  on_the_character on_the_character: Bool,
  reading_height reading_height: Bool,
) -> List(Int) {
  list.flat_map(prerequisite.conditions, fn(condition) {
    case condition {
      Unread(prerequisite_type:) -> [prerequisite_type]
      Nested(row: Some(nested), ..) ->
        unread_by(prerequisite: nested, on_the_character:, reading_height:)
      InteractionActive(..) -> [170]
      CreatureNearby(..) -> [31]
      AchievementCompleted(..) if !on_the_character -> [7]
      AchievementBitSet(..) if !on_the_character -> [201]
      EntitlementCount(..) if !on_the_character -> [273]
      WorldDistance(..) if !reading_height -> [16]
      DyeUnlocked(ramp_prerequisite: Some(ramp), ..) ->
        unread_by(prerequisite: ramp, on_the_character:, reading_height:)
      Nested(row: None, ..)
      | TargetOfLiveCast(..)
      | UnderCastBy(..)
      | StackCount(..)
      | StackCountByCaster(..)
      | InCombat(..)
      | Roll(..)
      | VitalPercent(..)
      | VitalCurrent(..)
      | ResourceSlot(..)
      | UnderGroup(..)
      | Stealthed(..)
      | Difficulty(..)
      | CurrentFaction(..)
      | BaseFaction(..)
      | UnitLevel(..)
      | TrueLevel(..)
      | DeathState(..)
      | CcStateSet(..)
      | AnyCcState(..)
      | JumpFlag(..)
      | MovingFlag(..)
      | EffectHeld(..)
      | PlayerRace(..)
      | UnitClass(..)
      | InZone(..)
      | IsPlayer(..)
      | PlayerPath(..)
      | Gender(..)
      | InWorld(..)
      | QuestState(..)
      | ObjectiveDone(..)
      | ObjectiveOpen(..)
      | TargetCounted(..)
      | ObjectiveProgress(..)
      | NeverMet
      | ServerGated(..)
      | IsCreature(..)
      | InTargetGroup(..)
      | SpellKnown(..)
      | BarHolds(..)
      | AmpHeld(..)
      | EntitlementCount(..)
      | ActionSetOpen(..)
      | ItemHeld(..)
      | WorldDifficulty(..)
      | WorldPrimeLevel(..)
      | InDuel(..)
      | HealthyGamingState(..)
      | ObjectiveStatus(..)
      | ObjectiveBit(..)
      | ObjectiveCount(..)
      | PublicEventActive(..)
      | PlaneShared(..)
      | MountAllowedHere(..)
      | CarriesCasterGroup(..)
      | InArc(..)
      | WorldDistance(..)
      | HeldTradeskillTier(..)
      | DyeUnlocked(ramp_prerequisite: None, ..)
      | LookUnlocked(..)
      | AchievementCompleted(..)
      | AchievementBitSet(..)
      | NeverHeld(..)
      | FirstUnitPresent(..)
      | TitleOwned(..)
      | AmpUnlocked(..)
      | NoCase -> []
    }
  })
  |> list.unique
}

/// The record of the column the PrerequisiteType of a gate sits in: the fact a number no record
/// explains names, and the start of the key of each type's own record.
pub const column_fact = "Prerequisite.prerequisiteTypeId"

/// What the plan makes of one PrerequisiteType a gate holds (`column_reading`): `Reads` for a
/// type the server decodes and for one whose record is sure (the client's check is read in full,
/// so nothing is open); `Open` with the question of the type's record for any other type the
/// fact file records, the marker being a phrase of that record's gap; `Unexplained` for a number
/// the client's check has no case for, and for any other no record explains.
pub fn prerequisite_type_reading(
  prerequisite_type prerequisite_type: Int,
) -> ColumnVerdict {
  use <- bool.guard(
    when: has_no_case(type_id: prerequisite_type),
    return: column_reading.Unexplained,
  )
  use <- bool.guard(
    when: is_read(type_id: prerequisite_type),
    return: column_reading.Reads,
  )
  let open = fn(marker: String) {
    column_reading.Open(column_reading.Question(
      fact: column_fact <> "." <> int.to_string(prerequisite_type),
      marker:,
    ))
  }
  case prerequisite_type {
    // The records graded sure: the client's check is read in full and holds nothing open. The
    // server's `condition_of` does not decode these types, so `is_read` is False for them and
    // the coverage measure counts them as not read; the record settles the value, the code does not.
    61 | 67 | 103 | 217 | 289 | 293 -> column_reading.Reads
    5 ->
      open(
        "Whether the player's current faction object can differ from the base one",
      )
    20 ->
      open("Which server message sets the group object and its member count")
    24 -> open("What the bit set holds")
    63 -> open("Which unit a VisualEffect's prerequisite is checked against")
    80 -> open("That slot 0x40 returns the current health in each unit class")
    95 ->
      open(
        "How the squared distance is truncated to the unsigned 32-bit number compared",
      )
    106 ->
      open(
        "What the table at game word 0x6c50 holds and what the second unit's word 0x1a0 is",
      )
    107 -> open("The path mission's counted mask")
    113 -> open("What the map at word 0x38 of the object at the global holds")
    128 -> open("Which faction the unit's word 0x118 object names")
    149 -> open("What the check returns for a missing unit")
    155 -> open("slot 0xd0's meaning is not read")
    188 -> open("What the global list and the permission word hold")
    191 -> open("Whether the unit's word 0x1600 holds the id FindCast finds")
    196 -> open("Whether a player's unit holds word 0xd0 as a creature's does")
    197 -> open("the scene state")
    198 -> open("the scene state")
    215 ->
      open(
        "That slots 0x70 and 0x78 return the shield and its largest value in each unit class",
      )
    216 -> open("That slot 0x70 returns the shield in each unit class")
    235 -> open("which message stores 0x6de4 alone")
    237 -> open("the level term of 0x1403cdbf0's total is not read")
    268 -> open("What the setting is and what sets it")
    270 -> open("The message that sets the loyalty value")
    _ -> column_reading.Unexplained
  }
}

/// The PrerequisiteTypes, in the prerequisite and the rows it nests, that the caster's own
/// check cannot read of a unit it struck, each once: the types its subject, known by its
/// place alone (`of_struck`), gives `NotRead`, and the factions and difficulty it holds none
/// of. A row whose gate the creature does not check (`checked_by_creature`) and that reads one
/// of them cannot be applied, since the caster is the only one left to check it.
pub fn unread_on_a_struck_unit(
  prerequisite prerequisite: Prerequisite,
) -> List(Int) {
  list.flat_map(prerequisite.conditions, fn(condition) {
    case reading_of(condition:) {
      OwnState(prerequisite_type:) | CastsHeld(prerequisite_type:) -> [
        prerequisite_type,
      ]
      NestedRow(row:) -> unread_on_a_struck_unit(prerequisite: row)
      UnitDeath
      | UnitHeldState
      | MovementFlags
      | WhoItIs
      | World
      | CheckedCreature(..)
      | ReadElsewhere -> []
    }
  })
  |> list.unique
}

/// The PrerequisiteTypes, in the prerequisite and the rows it nests, that the caster's own
/// check cannot read of a player in its sight it heals, each once: those of
/// `unread_on_a_struck_unit` but the health percentage (type 40), which the caster's picture
/// of the player holds (`of_struck`, `with_health`).
pub fn unread_on_a_player(
  prerequisite prerequisite: Prerequisite,
) -> List(Int) {
  list.filter(unread_on_a_struck_unit(prerequisite:), fn(prerequisite_type) {
    prerequisite_type != 40
  })
}

/// What a condition reads of the unit a gate is tested on: the state the unit holds itself,
/// the casts held on it, who it is, a row it nests, or something else.
type Reading {
  /// The unit's level (1 and 177), class (3), factions (4 and 250), fight state (28), health
  /// percentage (40), target group over a faction (44), vitals (71 and 73) or difficulty (179).
  OwnState(prerequisite_type: Int)
  /// Whether the unit is dead (12): the caster's picture of a player or a creature holds the
  /// flag, and a creature holds its own.
  UnitDeath
  /// The crowd-control states the unit holds (types 56 and 77): a creature holds them for
  /// itself, and the caster's picture of a player holds them.
  UnitHeldState
  /// The unit's movement state flags (types 86 and 87), which a creature and a player each hold
  /// for themselves.
  MovementFlags
  /// The casts held on the unit (15, 59 and 129) and the effects listed on it (102).
  CastsHeld(prerequisite_type: Int)
  /// Whether the unit is a player (39) or which Creature2 row it is (38): known from its place
  /// alone, and held by a creature.
  WhoItIs
  /// A row the condition nests.
  NestedRow(row: Prerequisite)
  /// The difficulty of the world (143), which no unit holds.
  World
  /// Whether the quest's checklist objective `index` counts the creature of the check (94):
  /// its place on the list, which its 0x262 carried.
  CheckedCreature(index: Int, quest: Option(Quest))
  /// A roll, the second unit's casts, the player's own facts, or a condition the server
  /// does not read: nothing the unit holds.
  ReadElsewhere
}

fn reading_of(condition condition: Condition) -> Reading {
  case condition {
    Nested(row: Some(nested), ..) -> NestedRow(row: nested)
    TargetCounted(index:, quest:, ..) -> CheckedCreature(index:, quest:)
    Difficulty(..) -> OwnState(prerequisite_type: 179)
    CurrentFaction(..) -> OwnState(prerequisite_type: 4)
    BaseFaction(..) -> OwnState(prerequisite_type: 250)
    InCombat(..) -> OwnState(prerequisite_type: 28)
    VitalPercent(prerequisite_type:, ..) -> OwnState(prerequisite_type:)
    VitalCurrent(..) -> OwnState(prerequisite_type: 73)
    UnitLevel(..) -> OwnState(prerequisite_type: 1)
    TrueLevel(..) -> OwnState(prerequisite_type: 177)
    DeathState(..) -> UnitDeath
    CcStateSet(..) | AnyCcState(..) -> UnitHeldState
    JumpFlag(..) | MovingFlag(..) -> MovementFlags
    UnitClass(..) -> OwnState(prerequisite_type: 3)
    TargetOfLiveCast(..) -> CastsHeld(prerequisite_type: 15)
    StackCount(..) -> CastsHeld(prerequisite_type: 59)
    UnderGroup(..) -> CastsHeld(prerequisite_type: 129)
    EffectHeld(..) -> CastsHeld(prerequisite_type: 102)
    IsCreature(..) | IsPlayer(..) -> WhoItIs
    WorldDifficulty(..) -> World
    InTargetGroup(tree:, ..) ->
      case list.any(target_group.kinds_read(tree:), reads_faction) {
        True -> OwnState(prerequisite_type: 44)
        False -> WhoItIs
      }
    Nested(row: None, ..)
    | UnderCastBy(..)
    | StackCountByCaster(..)
    | Roll(..)
    | ResourceSlot(..)
    | Stealthed(..)
    | PlayerRace(..)
    | InZone(..)
    | PlayerPath(..)
    | Gender(..)
    | InWorld(..)
    | QuestState(..)
    | ObjectiveDone(..)
    | ObjectiveOpen(..)
    | ObjectiveProgress(..)
    | NeverMet
    | ServerGated(..)
    | SpellKnown(..)
    | BarHolds(..)
    | AmpHeld(..)
    | EntitlementCount(..)
    | ActionSetOpen(..)
    | ItemHeld(..)
    | WorldPrimeLevel(..)
    | InDuel(..)
    | HealthyGamingState(..)
    | ObjectiveStatus(..)
    | ObjectiveBit(..)
    | ObjectiveCount(..)
    | PublicEventActive(..)
    | PlaneShared(..)
    | MountAllowedHere(..)
    | CarriesCasterGroup(..)
    | CreatureNearby(..)
    | InArc(..)
    | WorldDistance(..)
    | HeldTradeskillTier(..)
    | DyeUnlocked(..)
    | LookUnlocked(..)
    | InteractionActive(..)
    | AchievementCompleted(..)
    | AchievementBitSet(..)
    | NeverHeld(..)
    | FirstUnitPresent(..)
    | TitleOwned(..)
    | AmpUnlocked(..)
    | NoCase
    | Unread(..) -> ReadElsewhere
  }
}

/// Whether the creature a gate is tested on can check all of it from what it holds itself:
/// every condition, and every condition of a row it nests, reads only that state, the casts its
/// ledger holds (15, 59 and 129, `stack_ledger.held`) or who the creature is (38 and 39), and at
/// least one reads the state; a gate of who the unit is alone stays with the caster, which knows
/// that from its place. A condition that reads the effects listed on the unit (102), draws a
/// roll (37) or reads anything else is left to the caster's check, and with it the whole gate.
pub fn checked_by_creature(prerequisite prerequisite: Prerequisite) -> Bool {
  let readings =
    list.map(prerequisite.conditions, fn(condition) { reading_of(condition:) })
  list.all(readings, held_by_the_unit)
  && list.any(readings, fn(reading) { reading != WhoItIs })
}

/// Whether the prerequisite asks for the movement state flags of the unit it is tested on (types
/// 86 and 87) and for nothing else but the difficulty of the world, in its own conditions and in
/// those of the rows it nests: a gate the unit's own movement decides.
pub fn asks_movement_alone(prerequisite prerequisite: Prerequisite) -> Bool {
  let readings = readings_through(prerequisite:)
  list.contains(readings, MovementFlags)
  && list.all(readings, fn(reading) {
    reading == MovementFlags || reading == World
  })
}

/// Whether a condition of the prerequisite, or of a row it nests, reads the creature of the
/// check (type 94), so that two units behind it can get different answers.
pub fn reads_creature(prerequisite prerequisite: Prerequisite) -> Bool {
  list.any(readings_through(prerequisite:), fn(reading) {
    case reading {
      CheckedCreature(..) -> True
      NestedRow(..)
      | OwnState(..)
      | UnitDeath
      | UnitHeldState
      | MovementFlags
      | CastsHeld(..)
      | WhoItIs
      | World
      | ReadElsewhere -> False
    }
  })
}

/// The checklist indexes at which some type 94 condition of the prerequisite, or of a row
/// it nests, finds the creature of the check counted in the subject's quest log, a bit for
/// each. At any other index each such condition answers as at every other such index.
pub fn counted_places(
  prerequisite prerequisite: Prerequisite,
  subject subject: Subject,
) -> Int {
  case subject.quests {
    None -> 0
    Some(view) ->
      readings_through(prerequisite:)
      |> list.filter_map(fn(reading) {
        case reading {
          CheckedCreature(index:, quest: Some(quest)) ->
            Ok(quest_view.marks(view:, quest:, index:))
          _ -> Error(Nil)
        }
      })
      |> list.fold(0, int.bitwise_or)
  }
}

/// What each condition reads, those of the rows it nests in place of the row.
fn readings_through(prerequisite prerequisite: Prerequisite) -> List(Reading) {
  list.flat_map(prerequisite.conditions, fn(condition) {
    case reading_of(condition:) {
      NestedRow(row:) -> readings_through(prerequisite: row)
      OwnState(..) as reading
      | UnitDeath as reading
      | UnitHeldState as reading
      | MovementFlags as reading
      | CastsHeld(..) as reading
      | WhoItIs as reading
      | World as reading
      | CheckedCreature(..) as reading
      | ReadElsewhere as reading -> [reading]
    }
  })
}

fn held_by_the_unit(reading reading: Reading) -> Bool {
  case reading {
    OwnState(..) | UnitDeath | UnitHeldState | MovementFlags | WhoItIs -> True
    NestedRow(row:) -> checked_by_creature(prerequisite: row)
    CastsHeld(prerequisite_type:) ->
      list.contains(ledger_types, prerequisite_type)
    World | CheckedCreature(..) | ReadElsewhere -> False
  }
}

/// The types of the casts held on a unit that a creature answers from its ledger: the effects
/// listed on it (102) are not in the ledger.
const ledger_types = [15, 59, 129]

/// The bytes of one roll: 4, a draw r of a multiple of 2^-32 in [0, 1).
pub const roll_bytes = 4

/// The rolls from 1 to 100 that the bytes make, one for each 4 bytes: 1 +
/// floor(100 r) for the draw r the 4 bytes make as a 32-bit number over 2^32
/// (`Prerequisite.prerequisiteTypeId.37`). Bytes left over after the last whole
/// roll are dropped.
pub fn rolls_of(bytes bytes: BitArray) -> List(Int) {
  list.map(random.words(bytes:), fn(word) { 1 + word * 100 / 4_294_967_296 })
}

/// The prerequisite checked against its subject (`0x1404a1ca0`).
pub fn check(
  prerequisite prerequisite: Prerequisite,
  subject subject: Subject,
) -> Verdict {
  let #(verdict, _) =
    evaluated(prerequisite:, subject:, rolls: subject.rolls, purpose: Gating)
  verdict
}

/// Whether the subject passes the prerequisite with this id: a row the tables do not hold, one
/// that does not load and a condition the server does not read are not met.
pub fn is_met(
  tables tables: table_store.Tables,
  id id: PrerequisiteId,
  subject subject: Subject,
) -> Bool {
  load(id:, lookups: lookups_of(tables:))
  |> result.map(fn(prerequisite) { check(prerequisite:, subject:) == Passes })
  |> result.unwrap(or: False)
}

/// The prerequisite checked for what a unit's visibility prerequisite decides: as `check`,
/// except that types 47, 27, 30, 76, 142, 167, 193 and 203, which fail every cast, effect and gossip
/// entry, are `NotRead`, so a creature behind one stays shown.
pub fn check_for_visibility(
  prerequisite prerequisite: Prerequisite,
  subject subject: Subject,
) -> Verdict {
  let #(verdict, _) =
    evaluated(prerequisite:, subject:, rolls: subject.rolls, purpose: Showing)
  verdict
}

/// What a check decides.
type Purpose {
  /// Whether a cast, an effect or a gossip entry goes ahead.
  Gating
  /// Whether a unit is shown.
  Showing
}

/// The prerequisite's verdict and the rolls left after the conditions took theirs, in
/// order.
fn evaluated(
  prerequisite prerequisite: Prerequisite,
  subject subject: Subject,
  rolls rolls: List(Int),
  purpose purpose: Purpose,
) -> #(Verdict, List(Int)) {
  let #(left, verdicts) =
    list.map_fold(prerequisite.conditions, rolls, fn(rolls, condition) {
      condition_check(condition:, subject:, rolls:, purpose:)
    })
  let #(decides, otherwise) = case prerequisite.any {
    True -> #(Passes, Fails)
    False -> #(Fails, Passes)
  }
  #(
    case list.contains(verdicts, decides) {
      True -> decides
      False ->
        case list.find(verdicts, fn(verdict) { verdict != otherwise }) {
          Ok(not_read) -> not_read
          Error(Nil) -> otherwise
        }
    },
    left,
  )
}

/// A type 6 condition's verdict on a quest's state.
fn state_verdict(
  comparison comparison: Comparison,
  value value: Int,
  state state: Int,
) -> Verdict {
  // The client counts the states 4 to 7 as 0 (Unknown).
  let counted = case state > 3 {
    True -> 0
    False -> state
  }
  case comparison {
    Found -> verdict_of(counted == unsigned(value))
    NotFound -> verdict_of(counted != unsigned(value))
    OtherComparison(..) -> Fails
  }
}

/// One condition's verdict, and the rolls left after it. A subject known by its place alone
/// gives `NotRead` for a condition that reads what else the unit holds, and takes no roll.
fn condition_check(
  condition condition: Condition,
  subject subject: Subject,
  rolls rolls: List(Int),
  purpose purpose: Purpose,
) -> #(List(Int), Verdict) {
  case subject.seen, reads_held_state(condition:) {
    PlaceOnly, Some(prerequisite_type) -> #(rolls, NotRead(prerequisite_type:))
    PlaceAndHealth, Some(40) ->
      condition_decided(condition:, subject:, rolls:, purpose:)
    PlaceAndHealth, Some(prerequisite_type) -> #(
      rolls,
      NotRead(prerequisite_type:),
    )
    WorldAlone, _ ->
      case reading_of(condition:) {
        World | NestedRow(..) ->
          condition_decided(condition:, subject:, rolls:, purpose:)
        OwnState(prerequisite_type:) | CastsHeld(prerequisite_type:) -> #(
          rolls,
          NotRead(prerequisite_type:),
        )
        // These readings hold no type, and the one caller reads none.
        UnitDeath
        | UnitHeldState
        | MovementFlags
        | WhoItIs
        | CheckedCreature(..)
        | ReadElsewhere -> #(rolls, NotRead(prerequisite_type: 0))
      }
    AchievedQuestAlone(quest_id:), _ ->
      case state_asked(condition:, quest_id:), reading_of(condition:) {
        Ok(#(comparison, value)), _ -> #(
          rolls,
          state_verdict(comparison:, value:, state: quest_view.achieved_state),
        )
        Error(Nil), NestedRow(..) ->
          condition_decided(condition:, subject:, rolls:, purpose:)
        Error(Nil), OwnState(..)
        | Error(Nil), UnitDeath
        | Error(Nil), UnitHeldState
        | Error(Nil), MovementFlags
        | Error(Nil), WhoItIs
        | Error(Nil), CastsHeld(..)
        | Error(Nil), World
        | Error(Nil), CheckedCreature(..)
        | Error(Nil), ReadElsewhere
        -> #(rolls, NotRead(prerequisite_type: 0))
      }
    PlaceOnly, None | PlaceAndHealth, None | WholeUnit, _ ->
      condition_decided(condition:, subject:, rolls:, purpose:)
  }
}

/// The type of a condition that reads the casts, combat state or vitals of its unit,
/// which a subject known by its place alone does not hold. A type 50 condition reads the
/// casts of the second unit alone (`is_under_cast_by`), and a type 60 condition counts the
/// stacks of the second unit's casts alone (`stack_count`); the subject holds both as a
/// type 130 condition's do, so both are decided. A roll is no state of the unit
/// (`Prerequisite.prerequisiteTypeId.37`: the units are not read), so a type 37 condition
/// is given its roll for any subject. A nested row decides by
/// its own conditions, and a resource slot, a stealth and a difficulty that the subject
/// holds none of are not read by their own check.
fn reads_held_state(condition condition: Condition) -> Option(Int) {
  case condition {
    TargetOfLiveCast(..) -> Some(15)
    StackCount(..) -> Some(59)
    InCombat(..) -> Some(28)
    VitalPercent(prerequisite_type:, ..) -> Some(prerequisite_type)
    VitalCurrent(..) -> Some(73)
    UnderGroup(..) -> Some(129)
    UnitLevel(..) -> Some(1)
    TrueLevel(..) -> Some(177)
    UnitClass(..) -> Some(3)
    DeathState(..)
    | CcStateSet(..)
    | AnyCcState(..)
    | JumpFlag(..)
    | MovingFlag(..)
    | EffectHeld(..)
    | Nested(..)
    | UnderCastBy(..)
    | StackCountByCaster(..)
    | Roll(..)
    | IsPlayer(..)
    | ResourceSlot(..)
    | Stealthed(..)
    | Difficulty(..)
    | CurrentFaction(..)
    | BaseFaction(..)
    | PlayerRace(..)
    | InZone(..)
    | PlayerPath(..)
    | Gender(..)
    | InWorld(..)
    | QuestState(..)
    | ObjectiveDone(..)
    | ObjectiveOpen(..)
    | TargetCounted(..)
    | ObjectiveProgress(..)
    | NeverHeld(..)
    | FirstUnitPresent(..)
    | TitleOwned(..)
    | AmpUnlocked(..)
    | NeverMet
    | ServerGated(..)
    | IsCreature(..)
    | InTargetGroup(..)
    | SpellKnown(..)
    | BarHolds(..)
    | AmpHeld(..)
    | EntitlementCount(..)
    | ActionSetOpen(..)
    | ItemHeld(..)
    | WorldDifficulty(..)
    | WorldPrimeLevel(..)
    | InDuel(..)
    | HealthyGamingState(..)
    | ObjectiveStatus(..)
    | ObjectiveBit(..)
    | ObjectiveCount(..)
    | PublicEventActive(..)
    | PlaneShared(..)
    | MountAllowedHere(..)
    | CarriesCasterGroup(..)
    | CreatureNearby(..)
    | InArc(..)
    | WorldDistance(..)
    | HeldTradeskillTier(..)
    | DyeUnlocked(..)
    | LookUnlocked(..)
    | InteractionActive(..)
    | AchievementCompleted(..)
    | AchievementBitSet(..)
    | NoCase
    | Unread(..) -> None
  }
}

/// Whether the account holds the dye's unlock entry, and, when it does, whether the prerequisite
/// its ramp names passes for the checker's own player (`0x1403c16e0`); a checker with no copy of
/// the entries leaves the dye not read.
fn dye_held(
  entry entry: Int,
  ramp_prerequisite ramp_prerequisite: Option(Prerequisite),
  subject subject: Subject,
  rolls rolls: List(Int),
  purpose purpose: Purpose,
) -> #(List(Int), Verdict) {
  case subject.checker {
    Some(Checker(generic_unlocks: Some(entries), ..)) ->
      case set.contains(entries, entry), ramp_prerequisite {
        False, _ -> #(rolls, Fails)
        True, None -> #(rolls, Passes)
        True, Some(ramp) -> {
          let own = Subject(..subject, first_unit: TheChecker)
          let #(verdict, rolls) =
            evaluated(prerequisite: ramp, subject: own, rolls:, purpose:)
          #(rolls, verdict)
        }
      }
    None | Some(Checker(generic_unlocks: None, ..)) -> #(
      rolls,
      NotRead(prerequisite_type: 245),
    )
  }
}

fn condition_decided(
  condition condition: Condition,
  subject subject: Subject,
  rolls rolls: List(Int),
  purpose purpose: Purpose,
) -> #(List(Int), Verdict) {
  case condition {
    TargetOfLiveCast(comparison:, spell4_id:) -> #(rolls, case comparison {
      Found -> verdict_of(is_under(subject:, spell4_id:))
      NotFound -> verdict_of(!is_under(subject:, spell4_id:))
      OtherComparison(..) -> Fails
    })
    UnderCastBy(comparison:, spell4_id:) -> #(rolls, case comparison {
      Found -> verdict_of(is_under_cast_by(subject:, spell4_id:))
      NotFound -> verdict_of(!is_under_cast_by(subject:, spell4_id:))
      OtherComparison(..) -> Fails
    })
    StackCount(relation:, spell4_id:, value:) -> #(
      rolls,
      verdict_of(compare(
        relation:,
        measured: stack_count(subject:, spell4_id:, caster: None),
        value:,
      )),
    )
    StackCountByCaster(relation:, spell4_id:, value:) -> #(
      rolls,
      case subject.second_unit, relation {
        None, NotEqual -> Passes
        None, _ -> Fails
        Some(second_unit), _ ->
          verdict_of(compare(
            relation:,
            measured: stack_count(
              subject:,
              spell4_id:,
              caster: Some(second_unit),
            ),
            value:,
          ))
      },
    )
    InCombat(comparison:) -> #(rolls, case comparison {
      Found -> verdict_of(subject.in_combat)
      NotFound -> verdict_of(!subject.in_combat)
      OtherComparison(..) -> Fails
    })
    Roll(relation:, value:) ->
      case rolls {
        [roll, ..left] -> #(
          left,
          verdict_of(compare(relation:, measured: roll, value:)),
        )
        [] -> #([], NotRead(prerequisite_type: 37))
      }
    VitalPercent(prerequisite_type:, relation:, vital:, value:) -> #(
      rolls,
      case dict.get(subject.vitals, vital) {
        Ok(held) -> verdict_of(percent_compares(relation:, vital: held, value:))
        Error(Nil) -> NotRead(prerequisite_type:)
      },
    )
    VitalCurrent(relation:, vital:, value:) -> #(
      rolls,
      case dict.get(subject.vitals, vital) {
        Ok(held) ->
          verdict_of(compare(
            relation:,
            measured: float.truncate(held.current),
            value:,
          ))
        Error(Nil) -> NotRead(prerequisite_type: 73)
      },
    )
    Nested(comparison:, row:, ..) -> {
      let #(nested, rolls) = case row {
        Some(nested) ->
          evaluated(prerequisite: nested, subject:, rolls:, purpose:)
        None -> #(Fails, rolls)
      }
      #(rolls, case comparison {
        NotFound -> negated(verdict: nested)
        Found | OtherComparison(..) -> nested
      })
    }
    ResourceSlot(relation:, slot:, value:) -> #(
      rolls,
      case subject.resource_slots {
        None -> NotRead(prerequisite_type: 64)
        Some(slots) ->
          verdict_of(floats_compare(
            relation:,
            measured: float32.rounded(slot_value(slots:, slot:)),
            value: float32.rounded(int.to_float(signed(value))),
          ))
      },
    )
    UnderGroup(comparison:, group:) -> #(rolls, case comparison {
      Found -> verdict_of(is_under_group(subject:, group:))
      NotFound -> verdict_of(!is_under_group(subject:, group:))
      OtherComparison(..) -> Fails
    })
    Stealthed(comparison:) -> #(rolls, stealthed_verdict(comparison:, subject:))
    Difficulty(relation:, object_id:) -> #(rolls, case subject.difficulty {
      Some(difficulty) ->
        verdict_of(compare(relation:, measured: difficulty, value: object_id))
      None -> NotRead(prerequisite_type: 179)
    })
    CurrentFaction(comparison:, value:) -> #(
      rolls,
      faction_verdict(
        comparison:,
        value:,
        subject:,
        prerequisite_type: 4,
        read: fn(factions) { factions.current },
      ),
    )
    BaseFaction(comparison:, value:) -> #(
      rolls,
      faction_verdict(
        comparison:,
        value:,
        subject:,
        prerequisite_type: 250,
        read: fn(factions) { factions.base },
      ),
    )
    UnitLevel(relation:, value:) -> #(rolls, case subject.player {
      Some(player) ->
        verdict_of(compare(relation:, measured: player.level, value:))
      None -> NotRead(prerequisite_type: 1)
    })
    TrueLevel(relation:, value:) -> #(rolls, case subject.player {
      Some(player) ->
        verdict_of(compare(relation:, measured: player.true_level, value:))
      None -> NotRead(prerequisite_type: 177)
    })
    DeathState(comparison:, value:) -> #(
      rolls,
      death_state_verdict(comparison:, value:, subject:),
    )
    CcStateSet(comparison:, value:) -> #(
      rolls,
      cc_state_verdict(comparison:, value: Some(value), subject:),
    )
    AnyCcState(comparison:) -> #(
      rolls,
      cc_state_verdict(comparison:, value: None, subject:),
    )
    JumpFlag(comparison:) -> #(
      rolls,
      state_flag_verdict(
        comparison:,
        prerequisite_type: 86,
        bit: jump_flag_bit,
        subject:,
      ),
    )
    MovingFlag(comparison:) -> #(
      rolls,
      state_flag_verdict(
        comparison:,
        prerequisite_type: 87,
        bit: moving_flag_bit,
        subject:,
      ),
    )
    EffectHeld(comparison:, effect_id:) -> #(
      rolls,
      effect_held_verdict(comparison:, effect_id:, subject:),
    )
    PlayerRace(comparison:, value:) -> #(rolls, case subject.player {
      Some(player) ->
        equality_verdict(
          comparison:,
          equal: compare(relation: Equal, measured: player.race_id, value:),
        )
      None -> NotRead(prerequisite_type: 2)
    })
    UnitClass(comparison:, value:) -> #(rolls, case subject.player {
      Some(player) ->
        equality_verdict(
          comparison:,
          equal: compare(relation: Equal, measured: player.class_id, value:),
        )
      None -> NotRead(prerequisite_type: 3)
    })
    InZone(comparison:, value:) -> #(rolls, case subject.player {
      Some(player) ->
        equality_verdict(comparison:, equal: list.contains(player.zones, value))
      None -> NotRead(prerequisite_type: 26)
    })
    IsPlayer(comparison:) -> #(rolls, case subject.first_unit {
      TheChecker | OtherPlayer -> equality_verdict(comparison:, equal: True)
      NonPlayer(..) -> equality_verdict(comparison:, equal: False)
      UnknownUnit -> NotRead(prerequisite_type: 39)
    })
    PlayerPath(comparison:, value:) -> #(rolls, case subject.player {
      Some(player) ->
        equality_verdict(
          comparison:,
          equal: compare(relation: Equal, measured: player.path, value:),
        )
      None -> NotRead(prerequisite_type: 52)
    })
    Gender(comparison:, value:) -> #(rolls, case subject.player {
      Some(player) ->
        equality_verdict(
          comparison:,
          equal: compare(relation: Equal, measured: player.gender, value:),
        )
      None -> NotRead(prerequisite_type: 10)
    })
    InWorld(comparison:, world_id:) -> #(rolls, case subject.player {
      Some(player) ->
        equality_verdict(
          comparison:,
          equal: compare(
            relation: Equal,
            measured: player.world_id,
            value: world_id,
          ),
        )
      None -> NotRead(prerequisite_type: 109)
    })
    QuestState(comparison:, value:, quest:) -> #(
      rolls,
      with_quest_log(subject:, prerequisite_type: 6, decide: fn(view) {
        let state = case quest {
          Some(quest) -> quest_view.state(view:, quest:)
          None -> 0
        }
        state_verdict(comparison:, value:, state:)
      }),
    )
    ObjectiveDone(comparison:, index:, quest:) -> #(
      rolls,
      with_quest_log(subject:, prerequisite_type: 68, decide: fn(view) {
        let done = case quest {
          Some(quest) -> quest_view.objective_done(view:, quest:, index:)
          None -> False
        }
        asked(comparison:, holds: done)
      }),
    )
    ObjectiveOpen(comparison:, index:, quest:) -> #(
      rolls,
      with_quest_log(subject:, prerequisite_type: 43, decide: fn(view) {
        let open = case quest {
          Some(quest) -> quest_view.objective_open(view:, quest:, index:)
          None -> False
        }
        asked(comparison:, holds: open)
      }),
    )
    TargetCounted(comparison:, index:, quest:) -> #(
      rolls,
      case subject.creature_index, quest {
        Some(creature_index), Some(quest) ->
          with_quest_log(subject:, prerequisite_type: 94, decide: fn(view) {
            asked(
              comparison:,
              holds: quest_view.is_marked(
                view:,
                quest:,
                index:,
                bit: creature_index,
              ),
            )
          })
        // No creature or an unknown quest: only comparison 2 passes, and the quest log
        // is not read (`0x14049f5b0`).
        None, _ | _, None ->
          case comparison {
            NotFound -> Passes
            Found | OtherComparison(..) -> Fails
          }
      },
    )
    ObjectiveProgress(prerequisite_type:, relation:, index:, value:, quest:) -> #(
      rolls,
      with_quest_log(subject:, prerequisite_type:, decide: fn(view) {
        let progress = case quest {
          Some(quest) -> quest_view.objective_progress(view:, quest:, index:)
          None -> 0
        }
        verdict_of(compare(relation:, measured: progress, value:))
      }),
    )
    // No 0xc7 is ever sent, so the client's challenge list is empty and no challenge
    // flag is set: not in cooldown, not active, not unlocked (`opcode.0xc7`,
    // `0x140c65948`). No pet flair is stored or sent.
    NeverHeld(comparison:) -> #(rolls, asked(comparison:, holds: False))
    // Type 295 reads only that the first unit exists: comparison 2 passes, any other fails
    // (`0x1404a2100` case 295). Each subject here has a first unit, so no other answer exists;
    // a subject with none would have to fail, and this case then needs an arm for it.
    FirstUnitPresent(comparison:) -> #(rolls, case subject.first_unit {
      UnknownUnit | TheChecker | OtherPlayer | NonPlayer(..) ->
        case comparison {
          NotFound -> Passes
          Found | OtherComparison(..) -> Fails
        }
    })
    TitleOwned(comparison:) -> #(rolls, case subject.first_unit {
      UnknownUnit -> NotRead(prerequisite_type: 288)
      TheChecker | OtherPlayer -> asked(comparison:, holds: False)
      NonPlayer(..) -> Fails
    })
    AmpUnlocked(comparison:) -> #(rolls, case subject.first_unit {
      UnknownUnit -> NotRead(prerequisite_type: 231)
      TheChecker | OtherPlayer -> asked(comparison:, holds: False)
      NonPlayer(..) -> Fails
    })
    NeverMet -> #(rolls, Fails)
    // Types 47, 27, 30, 76, 142, 167, 193 and 203 are never met by a cast, an effect or a gossip
    // entry; the visibility check does not decide them, so the creature stays shown.
    ServerGated(prerequisite_type:) ->
      case purpose {
        Gating -> #(rolls, Fails)
        Showing -> #(rolls, NotRead(prerequisite_type:))
      }
    IsCreature(comparison:, value:) -> #(rolls, case subject.first_unit {
      UnknownUnit -> NotRead(prerequisite_type: 38)
      TheChecker | OtherPlayer ->
        equality_verdict(comparison:, equal: value == 0)
      NonPlayer(creature2_id:) ->
        equality_verdict(comparison:, equal: creature2_id == value)
    })
    InTargetGroup(comparison:, tree:) -> #(
      rolls,
      target_group_verdict(comparison:, tree:, subject:),
    )
    SpellKnown(comparison:, spell4_base_id:) -> #(
      rolls,
      case subject.first_unit, subject.checker {
        UnknownUnit, _ -> NotRead(prerequisite_type: 214)
        NonPlayer(..), _ -> Fails
        TheChecker, None | OtherPlayer, None -> NotRead(prerequisite_type: 214)
        TheChecker, Some(checker) | OtherPlayer, Some(checker) ->
          equality_verdict(
            comparison:,
            equal: list.contains(checker.book, Spell4BaseId(spell4_base_id)),
          )
      },
    )
    BarHolds(comparison:, spell4_base_id:) -> #(
      rolls,
      case subject.first_unit, subject.checker {
        // The client returns 0 (the condition fails) for a missing first unit
        // (`0x1404a2100` case 0xdd); the server reads it as not read, as it does for the other
        // conditions of a unit (214, 204, 269), which is its own choice.
        UnknownUnit, _ -> NotRead(prerequisite_type: 221)
        OtherPlayer, _ | NonPlayer(..), _ -> Fails
        TheChecker, Some(Checker(bar: Some(bar), ..)) ->
          equality_verdict(
            comparison:,
            equal: bar_holds(bar:, base: Spell4BaseId(spell4_base_id)),
          )
        TheChecker, _ -> NotRead(prerequisite_type: 221)
      },
    )
    AmpHeld(comparison:, eldan_augmentation_id:) -> #(
      rolls,
      case subject.first_unit, subject.checker {
        // The client returns 0 (the condition fails) for a missing first unit; the server reads
        // it as not read, as for type 221, which is its own choice.
        UnknownUnit, _ -> NotRead(prerequisite_type: 227)
        OtherPlayer, _ | NonPlayer(..), _ -> Fails
        TheChecker, Some(Checker(amps: Some(amps), ..)) ->
          equality_verdict(
            comparison:,
            equal: list.contains(amps, eldan_augmentation_id),
          )
        TheChecker, _ -> NotRead(prerequisite_type: 227)
      },
    )
    EntitlementCount(relation:, entitlement_id:, value:) -> #(
      rolls,
      case subject.first_unit, subject.checker {
        TheChecker, Some(Checker(entitlements: Some(counts), ..)) ->
          verdict_of(compare(
            relation:,
            measured: account_entitlement.count(counts:, id: entitlement_id),
            value:,
          ))
        NonPlayer(..), Some(Checker(entitlements: Some(_), ..)) -> Fails
        TheChecker, _ | NonPlayer(..), _ | OtherPlayer, _ | UnknownUnit, _ ->
          NotRead(prerequisite_type: 273)
      },
    )
    // Another player's sets are not held here: the client's check is of the unit's own
    // record, and no cast asks it of another player.
    ActionSetOpen(comparison:, action_set:) -> #(
      rolls,
      case subject.first_unit, subject.player {
        UnknownUnit, _ -> NotRead(prerequisite_type: 239)
        OtherPlayer, _ | NonPlayer(..), _ -> Fails
        TheChecker, None -> NotRead(prerequisite_type: 239)
        TheChecker, Some(player) ->
          asked(comparison:, holds: list.contains(player.open_sets, action_set))
      },
    )
    ItemHeld(prerequisite_type:, comparison:, item2_id:, locations:) -> #(
      rolls,
      case subject.checker {
        None -> NotRead(prerequisite_type:)
        Some(checker) ->
          asked(
            comparison:,
            holds: list.any(checker.items, fn(item) {
              item.item2_id.value == item2_id
              && int.bitwise_and(
                locations,
                int.bitwise_shift_left(1, item.location),
              )
              != 0
            }),
          )
      },
    )
    WorldDifficulty(comparison:, value:) -> #(rolls, case subject.checker {
      None -> NotRead(prerequisite_type: 143)
      Some(checker) ->
        equality_verdict(comparison:, equal: checker.world_difficulty == value)
    })
    // The client's world prime level is the one the server tells every player: no unit or
    // checker is read (`0x14049efa0`).
    WorldPrimeLevel(relation:, value:) -> #(
      rolls,
      verdict_of(compare(relation:, measured: world_prime_level, value:)),
    )
    // The first unit must be the client's own player (`0x14049db50`); the duel the client
    // holds is the checker's `in_duel`.
    InDuel(comparison:) -> #(rolls, case subject.first_unit, subject.checker {
      UnknownUnit, _ -> NotRead(prerequisite_type: 204)
      NonPlayer(..), _ | OtherPlayer, _ -> Fails
      TheChecker, None -> NotRead(prerequisite_type: 204)
      TheChecker, Some(checker) -> asked(comparison:, holds: checker.in_duel)
    })
    // A player character or a ghost, which the client holds the one state for
    // (`0x14049cb30`); a creature fails.
    HealthyGamingState(relation:, object_id:) -> #(
      rolls,
      case subject.first_unit, subject.checker {
        UnknownUnit, _ -> NotRead(prerequisite_type: 269)
        NonPlayer(..), _ -> Fails
        TheChecker, None | OtherPlayer, None -> NotRead(prerequisite_type: 269)
        TheChecker, Some(checker) | OtherPlayer, Some(checker) ->
          verdict_of(compare(
            relation:,
            measured: checker.healthy_gaming_state,
            value: object_id,
          ))
      },
    )
    ObjectiveStatus(comparison:, objective:, value:) -> {
      let status =
        goals.status(goals: subject.goals, objective:)
        |> public_event_objective_status.to_value
      #(rolls, equality_verdict(comparison:, equal: status == value))
    }
    // With no creature in the check no bit is counted, as for type 94.
    ObjectiveBit(comparison:, objective:) -> #(rolls, case purpose {
      Showing -> NotRead(prerequisite_type: 119)
      Gating ->
        equality_verdict(
          comparison:,
          equal: option.map(subject.creature_index, goals.counted(
            goals: subject.goals,
            objective:,
            index: _,
          ))
            |> option.unwrap(False),
        )
    })
    // The checks do not read the map's public events, so every objective counts 0, whoever
    // the unit is; the value is compared as an unsigned 32-bit number by the six comparisons,
    // any other code being false (`Prerequisite.prerequisiteTypeId.123`, `0x1404a09d0`, `0x1404a2090`).
    // A marked guess: the public event manager exists in every session. The client's record
    // says the check fails when the manager is absent; if it is absent in some sessions, the
    // conditions that pass here fail there.
    ObjectiveCount(relation:, value:, ..) -> #(
      rolls,
      verdict_of(compare(relation:, measured: 0, value:)),
    )
    // The checks do not read the map's public events, so none is active: comparison 1 fails and
    // comparison 2 passes, whoever the unit is (`Prerequisite.prerequisiteTypeId.117`).
    PublicEventActive(comparison:) -> #(
      rolls,
      equality_verdict(comparison:, equal: False),
    )
    // The mask is the value; the objectId is not read, and any first unit is asked
    // (`0x14049e610`). Without a player the plane mask is not held.
    PlaneShared(comparison:, value:) -> #(rolls, case subject.player {
      Some(player) ->
        asked(comparison:, holds: int.bitwise_and(player.planes, value) != 0)
      None -> NotRead(prerequisite_type: 232)
    })
    // The client asks the first unit if it is its own player; no other unit may call a mount
    // (`0x14049ced0`), so comparison 1 fails and 2 passes for it. For the player the mount is
    // allowed where no zone it is in holds flag 0x10; the scene state that flag 0x100 may
    // allow it under is read as not set (a guess, see `gaps`).
    MountAllowedHere(comparison:, prerequisite_type:) -> #(
      rolls,
      case subject.first_unit, subject.player {
        UnknownUnit, _ -> NotRead(prerequisite_type:)
        NonPlayer(..), _ | OtherPlayer, _ -> asked(comparison:, holds: False)
        TheChecker, None -> NotRead(prerequisite_type:)
        TheChecker, Some(player) ->
          asked(
            comparison:,
            holds: !list.any(player.zone_flags, fn(flags) {
              int.bitwise_and(flags, no_mount_zone_flag) != 0
            }),
          )
      },
    )
    CreatureNearby(comparison:, creature_id:, within:) -> #(
      rolls,
      // Which unit the server shows stays its own choice: a visibility prerequisite of this
      // type is not decided, so its unit stays shown.
      case purpose, subject.surroundings {
        Gating, Some(surroundings) ->
          asked(
            comparison:,
            holds: holds_nearby(surroundings:, creature_id:, within:),
          )
        Gating, None | Showing, _ -> NotRead(prerequisite_type: 31)
      },
    )
    CarriesCasterGroup(comparison:, group:) -> #(
      rolls,
      case subject.second_unit {
        None -> equality_verdict(comparison:, equal: False)
        Some(second_unit) ->
          asked(
            comparison:,
            holds: group != 0
              && list.any(subject.under, fn(held) {
              held.caster == second_unit && list.contains(held.groups, group)
            }),
          )
      },
    )
    InArc(comparison:, arc:) -> #(
      rolls,
      arc_verdict(comparison:, arc:, positions: subject.positions),
    )
    WorldDistance(relation:, location:, value:) -> #(
      rolls,
      world_distance_verdict(relation:, location:, value:, subject:),
    )
    // The tier is the player's own whatever the first unit is (`0x14049f0f0` reads neither
    // unit); an objectId with no row is false before any entry is read.
    HeldTradeskillTier(relation:, row:) -> #(rolls, case row, subject.checker {
      None, _ -> Fails
      Some(_), None -> NotRead(prerequisite_type: 19)
      Some(row), Some(checker) ->
        verdict_of(compare(
          relation:,
          measured: result.unwrap(
            dict.get(checker.tradeskill_tiers, row.tradeskill_id),
            0,
          ),
          value: row.tier,
        ))
    })
    // The client asks a player or ghost (a ghost reads as a player, a marked guess, see `gaps`);
    // another unit fails both comparisons. Held is the account's unlock entry, and the ramp's own
    // prerequisite is asked for the checker's own player only when the entry is held
    // (`0x1403c16e0`); the value is not read.
    DyeUnlocked(comparison:, entry:, ramp_prerequisite:) ->
      case subject.first_unit, comparison {
        UnknownUnit, _ -> #(rolls, NotRead(prerequisite_type: 245))
        NonPlayer(..), _ | _, OtherComparison(..) -> #(rolls, Fails)
        TheChecker, Found | OtherPlayer, Found ->
          dye_held(entry:, ramp_prerequisite:, subject:, rolls:, purpose:)
        TheChecker, NotFound | OtherPlayer, NotFound -> {
          let #(rolls, held) =
            dye_held(entry:, ramp_prerequisite:, subject:, rolls:, purpose:)
          #(rolls, negated(verdict: held))
        }
      }
    // The client asks a player or ghost, as for a dye; another unit fails both comparisons.
    LookUnlocked(comparison:, item2_id:) -> #(rolls, case subject.first_unit {
      UnknownUnit -> NotRead(prerequisite_type: 275)
      NonPlayer(..) -> Fails
      TheChecker | OtherPlayer ->
        case subject.checker {
          Some(Checker(looks: Some(looks), ..)) ->
            asked(comparison:, holds: set.contains(looks, item2_id))
          None | Some(Checker(looks: None, ..)) ->
            NotRead(prerequisite_type: 275)
        }
    })
    // Both achievement types read the achievement entries of the client's own manager whatever
    // the first unit is (`0x14049f770`, `0x14049f810`): an Achievement id not in them measures 0,
    // and a checker that holds no entries leaves them not read.
    AchievementCompleted(comparison:, achievement_id:, value:) -> #(
      rolls,
      with_achievements(subject:, prerequisite_type: 7, decide: fn(entries) {
        let measured = case dict.get(entries, achievement_id) {
          Ok(entry) if entry.completed_filetime != 0 -> 1
          Ok(_) | Error(Nil) -> 0
        }
        asked(comparison:, holds: measured == value)
      }),
    )
    AchievementBitSet(comparison:, achievement_id:, bit:) -> #(
      rolls,
      with_achievements(subject:, prerequisite_type: 201, decide: fn(entries) {
        asked(comparison:, holds: case dict.get(entries, achievement_id) {
          Ok(entry) -> checklist_bit_set(entry:, bit:)
          Error(Nil) -> False
        })
      }),
    )
    // The client asks its one active interaction, whatever the units are.
    InteractionActive(comparison:, interaction_id:) -> #(
      rolls,
      case subject.open_interactions {
        None -> NotRead(prerequisite_type: 170)
        Some(open) ->
          asked(comparison:, holds: case interaction_id {
            0 -> !list.is_empty(open)
            _ -> list.contains(open, interaction_id)
          })
      },
    )
    NoCase -> #(rolls, Fails)
    Unread(prerequisite_type:) -> #(rolls, NotRead(prerequisite_type:))
  }
}

/// What an achievement condition gives from the entries the subject's checker holds:
/// `NotRead` of its type when the checker holds none.
fn with_achievements(
  subject subject: Subject,
  prerequisite_type prerequisite_type: Int,
  decide decide: fn(Dict(Int, AchievementEntry)) -> Verdict,
) -> Verdict {
  case subject.checker {
    Some(Checker(achievements: Some(entries), ..)) -> decide(entries)
    Some(_) | None -> NotRead(prerequisite_type:)
  }
}

/// Whether bit `bit` of an entry's two words is set, the way `0x140642a00` reads it: 0 to 31 in
/// the first word, 32 to 63 in the second, and a bit outside them reads 0.
fn checklist_bit_set(entry entry: AchievementEntry, bit bit: Int) -> Bool {
  let word = case bit {
    _ if bit >= 0 && bit < 32 -> Ok(#(entry.word_a, bit))
    _ if bit >= 32 && bit < 64 -> Ok(#(entry.word_b, bit - 32))
    _ -> Error(Nil)
  }
  case word {
    Ok(#(word, place)) ->
      int.bitwise_and(word, int.bitwise_shift_left(1, place)) != 0
    Error(Nil) -> False
  }
}

/// Whether a unit of the Creature2 row the player holds is at most `within` from it, in x, y
/// and z (`0x14049ed50`).
fn holds_nearby(
  surroundings surroundings: Surroundings,
  creature_id creature_id: Int,
  within within: Int,
) -> Bool {
  let limit = int.to_float(within)
  list.any(surroundings.held(creature_id), fn(place) {
    start_place.squared_distance(first: surroundings.player, second: place)
    <=. limit *. limit
  })
}

/// What a quest condition gives from the subject's quest log: `NotRead` of its type when
/// the subject holds none (a creature's side).
fn with_quest_log(
  subject subject: Subject,
  prerequisite_type prerequisite_type: Int,
  decide decide: fn(QuestView) -> Verdict,
) -> Verdict {
  case subject.quests {
    Some(log) -> decide(log)
    None -> NotRead(prerequisite_type:)
  }
}

/// A condition that asks whether something holds: comparison 1 passes when it does, 2
/// when it does not, any other fails.
fn asked(comparison comparison: Comparison, holds holds: Bool) -> Verdict {
  case comparison {
    Found -> verdict_of(holds)
    NotFound -> verdict_of(!holds)
    OtherComparison(..) -> Fails
  }
}

/// Type 108's verdict (`0x14049d940`). The client decides "no arc" first, with no unit's
/// place read: no second unit or no arc, and comparison 2 passes while any other fails. Else
/// comparison 1 passes inside the arc and 2 outside it, and any other fails; a unit whose
/// place is not held leaves it `NotRead(108)`.
fn arc_verdict(
  comparison comparison: Comparison,
  arc arc: Option(Arc),
  positions positions: Positions,
) -> Verdict {
  case arc, positions {
    None, _ | Some(_), NoSecondUnit ->
      case comparison {
        NotFound -> Passes
        Found | OtherComparison(..) -> Fails
      }
    Some(_), NotPlaced -> NotRead(prerequisite_type: 108)
    Some(arc), Placed(first:, second:) ->
      case comparison {
        Found -> verdict_of(in_arc(arc:, first:, second:))
        NotFound -> verdict_of(!in_arc(arc:, first:, second:))
        OtherComparison(..) -> Fails
      }
  }
}

/// Type 16's verdict (`0x14049e490`). An objectId with no row is false before any unit is read; a
/// row of another world than the player's is false; else the 32-bit distance from the first unit's
/// (x, height, z) to the row's point is compared with the value (`0x1404a2010`). A subject that
/// holds no player leaves it `NotRead(16)`, and so does one of the player's world that holds no
/// height or first place.
fn world_distance_verdict(
  relation relation: Relation,
  location location: Option(WorldLocation2),
  value value: Int,
  subject subject: Subject,
) -> Verdict {
  case location, subject.player {
    None, _ -> Fails
    Some(_), None -> NotRead(prerequisite_type: 16)
    Some(location), Some(player) if location.world_id != player.world_id -> Fails
    Some(location), Some(_) ->
      case subject.height, subject.positions {
        Some(height), Placed(first:, ..) ->
          verdict_of(floats_compare(
            relation:,
            measured: world_distance(
              from: #(first.at.x, height, first.at.z),
              to: location,
            ),
            value: float32.rounded(int.to_float(signed(value))),
          ))
        Some(_), NoSecondUnit
        | Some(_), NotPlaced
        | None, Placed(..)
        | None, NoSecondUnit
        | None, NotPlaced
        -> NotRead(prerequisite_type: 16)
      }
  }
}

/// The distance 0x14049e490 measures, in 32-bit floats: the square root of the sum of the
/// squared differences (`subps`, `mulps`, two `addss`, `sqrtss`).
fn world_distance(
  from from: #(Float, Float, Float),
  to location: WorldLocation2,
) -> Float {
  let squared = fn(unit: Float, point: Float) {
    let apart =
      float32.difference(
        left: float32.rounded(unit),
        right: float32.rounded(point),
      )
    float32.product(left: apart, right: apart)
  }
  let sum =
    float32.sum(
      left: float32.sum(
        left: squared(from.0, location.position0),
        right: squared(from.1, location.position1),
      ),
      right: squared(from.2, location.position2),
    )
  case float.square_root(sum) {
    Ok(root) -> float32.rounded(root)
    Error(Nil) ->
      panic as "a sum of squares is never negative, so it has a square root"
  }
}

/// pi, 2 pi and 1/180 as the client holds them, 32-bit floats: 0x40490fdb at 0x140b79fac
/// and 0x140c3b438, 0x40c90fdb at 0x140b7a018 and 0x3bb60b61 at 0x140b79d28.
const half_turn = 3.1415927410125732

const full_turn = 6.2831854820251465

const one_over_180 = 0.0055555556900799274

/// Whether the direction from the turning unit to the other lies in the arc turned by the
/// turning unit's yaw, in 32-bit floats in the client's order (`0x14049d940`): the arc's
/// ends are `(center - half) * radians_per_degree + yaw` and `(half + center) *
/// radians_per_degree + yaw` for half the range and radians_per_degree = pi * (1/180), each
/// wrapped into -pi..pi; an end below the start crosses the wrap.
/// Flags bit 0 makes the second unit the turning one. `atan2` has no 32-bit form in the
/// BEAM: it is taken in 64 bits and rounded.
fn in_arc(arc arc: Arc, first first: Pose, second second: Pose) -> Bool {
  let #(turning, other) = case arc.turns_with_second {
    False -> #(first, second)
    True -> #(second, first)
  }
  let yaw = float32.rounded(turning.yaw)
  let radians_per_degree = float32.product(left: half_turn, right: one_over_180)
  let center = float32.rounded(int.to_float(unsigned(arc.center)))
  let half =
    float32.product(
      left: float32.rounded(int.to_float(unsigned(arc.range))),
      right: 0.5,
    )
  let start =
    wrapped(angle: float32.sum(
      left: float32.product(
        left: float32.difference(left: center, right: half),
        right: radians_per_degree,
      ),
      right: yaw,
    ))
  let end =
    wrapped(angle: float32.sum(
      left: float32.product(
        left: float32.sum(left: half, right: center),
        right: radians_per_degree,
      ),
      right: yaw,
    ))
  let direction =
    float32.rounded(maths.atan2(
      float.negate(float32.difference(
        left: float32.rounded(other.at.x),
        right: float32.rounded(turning.at.x),
      )),
      float.negate(float32.difference(
        left: float32.rounded(other.at.z),
        right: float32.rounded(turning.at.z),
      )),
    ))
  case end <. start {
    True -> direction >=. start || direction <=. end
    False -> direction >=. start && direction <=. end
  }
}

/// An arc end wrapped into -pi..pi: for x at least 0, fmod(x + pi, 2 pi) - pi, else
/// fmod(x - pi, 2 pi) + pi, each step in 32 bits (`0x14049d940`). The remainder of two
/// 32-bit floats is exact.
fn wrapped(angle angle: Float) -> Float {
  case angle <. 0.0 {
    True ->
      float32.sum(
        left: remainder(
          float32.difference(left: angle, right: half_turn),
          full_turn,
        ),
        right: half_turn,
      )
    False ->
      float32.difference(
        left: remainder(float32.sum(left: angle, right: half_turn), full_turn),
        right: half_turn,
      )
  }
}

/// C's `fmod`: the remainder of x over y with the sign of x. No Gleam library has it:
/// `float.modulo` is the floored modulo, which differs for a negative x, and the maths
/// package's modulo is Euclidean.
@external(erlang, "math", "fmod")
fn remainder(x: Float, y: Float) -> Float

/// A nested row's verdict under comparison 2: passes when it fails, and a row that is
/// not read stays not read.
fn negated(verdict verdict: Verdict) -> Verdict {
  case verdict {
    Passes -> Fails
    Fails -> Passes
    NotRead(..) -> verdict
  }
}

/// The slot's value, read from the slots the subject holds: a slot from 0 to 10 the
/// class does not hold, 11 or more and a number below 0 (the server's choice: no row
/// names one) read 0.0 (`0x1404a24bd`).
fn slot_value(slots slots: Dict(Int, Float), slot slot: Int) -> Float {
  use <- bool.guard(when: slot < 0 || slot >= 11, return: 0.0)
  result.unwrap(dict.get(slots, slot), 0.0)
}

/// Whether the subject is under a cast whose spell is in the spell group; group 0
/// matches none.
fn is_under_group(subject subject: Subject, group group: Int) -> Bool {
  group != 0
  && list.any(subject.under, fn(held) { list.contains(held.groups, group) })
}

/// Type 12's verdict: the flag is 1 for a dead subject and 0 for a living one; comparison 1
/// passes when it equals the value, 2 when it differs, any other fails, and a subject that
/// holds no death state is `NotRead(12)` (`Prerequisite.prerequisiteTypeId.12`).
fn death_state_verdict(
  comparison comparison: Comparison,
  value value: Int,
  subject subject: Subject,
) -> Verdict {
  case subject.dead {
    None -> NotRead(prerequisite_type: 12)
    Some(dead) -> {
      let flag = case dead {
        True -> 1
        False -> 0
      }
      equality_verdict(comparison:, equal: flag == value)
    }
  }
}

/// The verdict of a crowd-control state condition: type 56 (`value` is `Some`) asks whether
/// entry `value` of the subject's 28-entry table is set, type 77 (`value` is `None`) whether
/// any entry is; comparison 1 passes when it is set, 2 when it is not, any other fails, and
/// a value of 28 or more is an entry that is not set (`Prerequisite.prerequisiteTypeId.56`,
/// `Prerequisite.prerequisiteTypeId.77`, `0x14045d440.count`). A subject that holds no table
/// is `NotRead`.
fn cc_state_verdict(
  comparison comparison: Comparison,
  value value: Option(Int),
  subject subject: Subject,
) -> Verdict {
  case subject.cc_states, value {
    None, Some(_) -> NotRead(prerequisite_type: 56)
    None, None -> NotRead(prerequisite_type: 77)
    Some(states), Some(value) ->
      equality_verdict(
        comparison:,
        equal: value < crowd_control_state_count && list.contains(states, value),
      )
    Some(states), None -> equality_verdict(comparison:, equal: states != [])
  }
}

/// The verdict of a movement state flag condition: type 86 reads `bit` 0x40 of the first
/// unit's word and type 87 bit 0x2; comparison 1 passes when it is set, 2 when it is clear, any
/// other fails (`Prerequisite.prerequisiteTypeId.86`, `Prerequisite.prerequisiteTypeId.87`).
/// A subject that holds no word is `NotRead`, and so is type 87 for a creature, whose moving
/// flag the server does not hold.
fn state_flag_verdict(
  comparison comparison: Comparison,
  prerequisite_type prerequisite_type: Int,
  bit bit: Int,
  subject subject: Subject,
) -> Verdict {
  case subject.state_flags, subject.first_unit, prerequisite_type {
    None, _, _ -> NotRead(prerequisite_type:)
    Some(_), NonPlayer(..), 87 -> NotRead(prerequisite_type:)
    Some(word), _, _ ->
      equality_verdict(comparison:, equal: int.bitwise_and(word, bit) != 0)
  }
}

/// The verdict of a type 102 condition: comparison 1 passes when the subject's effect list
/// holds `effect_id`, 2 when it does not, and any other fails; a subject that holds no list
/// is `NotRead` (`Prerequisite.prerequisiteTypeId.102`, `0x1404a4fe0`).
fn effect_held_verdict(
  comparison comparison: Comparison,
  effect_id effect_id: Int,
  subject subject: Subject,
) -> Verdict {
  case subject.effects_held {
    None -> NotRead(prerequisite_type: 102)
    Some(held) ->
      equality_verdict(comparison:, equal: list.contains(held, effect_id))
  }
}

/// Type 116's verdict: comparison 1 passes for a stealthed subject and 2 for one that is
/// not, any other fails, and a subject that holds no stealth is `NotRead(116)`
/// (`Prerequisite.prerequisiteTypeId.116`).
fn stealthed_verdict(
  comparison comparison: Comparison,
  subject subject: Subject,
) -> Verdict {
  case subject.stealthed {
    None -> NotRead(prerequisite_type: 116)
    Some(stealthed) ->
      case comparison {
        Found -> verdict_of(stealthed)
        NotFound -> verdict_of(!stealthed)
        OtherComparison(..) -> Fails
      }
  }
}

/// The verdict of a faction condition (type 4 on the current faction, type 250 on the
/// base faction; `read` picks it): comparison 1 passes when the faction equals the value,
/// 2 when it does not, any other fails, and a subject that holds no factions is
/// `NotRead`. The faction and the value are compared as 32-bit numbers
/// (`0x14049c620`, `0x14049c6a0`).
fn faction_verdict(
  comparison comparison: Comparison,
  value value: Int,
  subject subject: Subject,
  prerequisite_type prerequisite_type: Int,
  read read: fn(Factions) -> Int,
) -> Verdict {
  case subject.factions {
    None -> NotRead(prerequisite_type:)
    Some(factions) -> {
      equality_verdict(
        comparison:,
        equal: compare(relation: Equal, measured: read(factions), value:),
      )
    }
  }
}

/// The verdict of a type 44 condition: comparison 1 passes when the first unit is in the tree, 2
/// when it is not, any other fails (`0x14049ee40`). The unit is tested by the Creature2 id of its
/// row (a player has 0) and its current faction, the only two values of it the server holds for a
/// gate's unit (`value_not_held`). A first unit the check cannot name is `NotRead`, and so is a
/// tree that tests a faction when the subject holds none, so a unit is never judged on a faction
/// it was not given.
fn target_group_verdict(
  comparison comparison: Comparison,
  tree tree: target_group.Tree,
  subject subject: Subject,
) -> Verdict {
  use <- bool.guard(
    when: option.is_none(subject.factions)
      && list.any(target_group.kinds_read(tree:), reads_faction),
    return: NotRead(prerequisite_type: 44),
  )
  let faction =
    option.map(subject.factions, fn(factions) { factions.current })
    |> option.unwrap(or: 0)
  let in_tree = fn(creature2_id) {
    equality_verdict(
      comparison:,
      equal: target_group.holds(
        tree:,
        unit: target_group.Unit(
          creature_id: Creature2Id(creature2_id),
          faction_id: Faction2Id(faction),
          unit_race_id: UnitRaceId(0),
          set_id: 0,
        ),
      ),
    )
  }
  case subject.first_unit {
    UnknownUnit -> NotRead(prerequisite_type: 44)
    NonPlayer(creature2_id:) -> in_tree(creature2_id)
    TheChecker | OtherPlayer -> in_tree(0)
  }
}

/// The verdict of a condition that asks whether two numbers are equal: comparison 1
/// passes when they are, 2 when they are not, any other fails.
fn equality_verdict(
  comparison comparison: Comparison,
  equal equal: Bool,
) -> Verdict {
  case comparison {
    Found -> verdict_of(equal)
    NotFound -> verdict_of(!equal)
    OtherComparison(..) -> Fails
  }
}

/// Whether a cast of the Spell4 holds a node on the subject.
fn is_under(subject subject: Subject, spell4_id spell4_id: Spell4Id) -> Bool {
  list.any(subject.under, fn(held) { held.spell4_id == spell4_id })
}

/// Whether a cast of the Spell4 by the subject's second unit holds a node on the
/// subject: with no second unit, a second unit 0 or a Spell4 0 none does
/// (`Prerequisite.prerequisiteTypeId.50`).
fn is_under_cast_by(
  subject subject: Subject,
  spell4_id spell4_id: Spell4Id,
) -> Bool {
  case subject.second_unit {
    None | Some(0) -> False
    Some(second_unit) ->
      spell4_id.value != 0
      && list.any(subject.under, fn(held) {
        held.spell4_id == spell4_id && held.caster == second_unit
      })
  }
}

/// The stack count of the Spell4 on the subject: the sum of the instance counts of the
/// casts that hold a node on it, over every caster (`None`, type 59) or over one caster
/// alone (`Some(unit_id)`, type 60), which counts 0 for unit id 0 (`0x14046a110`).
fn stack_count(
  subject subject: Subject,
  spell4_id spell4_id: Spell4Id,
  caster caster: Option(Int),
) -> Int {
  use <- bool.guard(when: caster == Some(0), return: 0)
  int.sum(
    list.filter_map(subject.under, fn(held) {
      let by_caster = case caster {
        None -> True
        Some(unit_id) -> held.caster == unit_id
      }
      case held.spell4_id == spell4_id && by_caster {
        True -> Ok(held.count)
        False -> Error(Nil)
      }
    }),
  )
}

fn verdict_of(holds: Bool) -> Verdict {
  use <- bool.guard(when: holds, return: Passes)
  Fails
}

/// Type 71's comparison: the vital's percentage of its maximum against the value
/// made a 32-bit float, in 32-bit floats as the client computes it
/// (`0x1404a4e30`). Nothing held of nothing is not a number, which counts as equal
/// and fails every other comparison; something held of nothing is positive infinity,
/// beyond every value. Gleam's `/.` gives 0.0 for a zero divisor, so both cases are
/// decided here and never by the division.
fn percent_compares(
  relation relation: Relation,
  vital vital: Vital,
  value value: Int,
) -> Bool {
  let wanted = float32.rounded(int.to_float(unsigned(value)))
  case vital.maximum == 0.0, vital.current == 0.0 {
    True, True ->
      case relation {
        Equal -> True
        NotEqual | Greater | AtLeast | Less | AtMost | NeverRelation(..) ->
          False
      }
    True, False -> floats_compare(relation:, measured: 3.4e38, value: wanted)
    False, _ ->
      floats_compare(
        relation:,
        measured: float32.rounded(
          float32.rounded(vital.current *. 100.0) /. vital.maximum,
        ),
        value: wanted,
      )
  }
}

fn floats_compare(
  relation relation: Relation,
  measured measured: Float,
  value value: Float,
) -> Bool {
  // ucomiss takes -0.0 as equal to 0.0 (`0x1404a2010`), which Gleam's `==` on the BEAM does
  // not, and a 0 current over a negative maximum is -0.0.
  let measured = case measured <. 0.0 || measured >. 0.0 {
    True -> measured
    False -> 0.0
  }
  holds(relation:, ordering: float.compare(measured, value))
}

/// What the prerequisite conditions read that the server does not hold.
pub fn gaps() -> List(gap.Entry) {
  [
    gap.Entry(
      area: "Prerequisites",
      missing: "type 31 (a unit within a distance of the player) outside a player's press: only a press of a unit, a cast in the world and a summoned unit's go-to read it, so the spell plan treats an effect row behind it as unread, and the visibility of a creature and the character's checks read it as not read",
    ),
    gap.Entry(
      area: "Prerequisites",
      missing: "types 7 and 201 where the spell plan checks a gate: it treats them as unread on the unit side, so it refuses an effect row and a Proxy's press gate behind one, while a cast's own gates and a creature's activate, animation state, animation priority and visibility gates read the unit's copy of the entries",
    ),
    gap.Entry(
      area: "Prerequisites",
      missing: "the visibility of a creature behind types 7 or 201 at an entry: the check the entry makes holds no achievement entries, so the creature is shown until the unit's first step",
    ),
    gap.Entry(
      area: "Prerequisites",
      missing: "type 170 (the client's active interaction) outside the gate of a pressed unit: the choice between a creature's activate spells, a cast's and an effect's gates, the visibility of a creature and the character's checks read it as not read",
    ),
    gap.Entry(
      area: "Prerequisites",
      missing: "a question the client drops without an answer: the server has no timer for it, so every press, shortcut and item of the player is refused as already casting, and a gate that asks for the question to be closed (12979, on Creature2 27196) stays closed, until the player cancels the cast, dies or leaves the map",
    ),
    gap.Entry(
      area: "Prerequisites",
      missing: "a public event (types 117, 118, 119 and 123): to every check none is active (type 117: comparison 1 fails, comparison 2 passes) and every goal counts 0 (type 123); the visibility of a creature reads the goals its player is told of (type 118), each inactive again once the event ends or is left, and leaves type 119 not read, so such a creature stays shown; the character's checks (quests, gossip and equipment), and a creature's own gates, read every goal as inactive and no bit as counted; and the public event manager the client checks first exists in every session (a guess: the client fails the check when the manager is absent)",
    ),
    gap.Entry(
      area: "Prerequisites",
      missing: "the plane and the mount ground a player stands on (types 232, 194 and 195): the server sends no plane message (0x172) and applies no ChangePlane effect, so every player holds plane 1 and none is in the Void (a guess from Spell4Effects 208264, the client's start mask is not read); the server holds no scene state (word 0x398), so it reads it as not set and refuses a mount only where a zone of the chain holds flag 0x10 (586 of 3,436 zones), while the client also refuses one when the scene state is set and no zone of the chain holds flag 0x10 or 0x100 (2,838 zones)",
    ),
    gap.Entry(
      area: "Prerequisites",
      missing: "the rule of type 115, which the server reads for no character (what it checks is not read from the client): a cast or an effect behind one is not decided and is not started or applied, for any character, so the six items whose Proxy rows sit behind it (61514, 61735, 85543, 86550, 90286 and 91771, by Prerequisite rows 39856, 39857, 39839, 39840, 39841, 43594 and 43595 on the Proxy rows of Spell4 83602, 83566 and 87369) give no buff to any character",
    ),
    gap.Entry(
      area: "Prerequisites",
      missing: "a player's challenge records (types 125, 69 and 74): the server holds none, so every flag reads clear",
    ),
    gap.Entry(
      area: "Prerequisites",
      missing: "the vehicle a player rides (type 83): the server seats no unit, so every unit reads as on foot; what the two unit words the client tests hold (0xc0 and 0xc8) is not read",
    ),
    gap.Entry(
      area: "Prerequisites",
      missing: "a player's owned titles (type 288): the checker reads an empty set while the character holds saved titles",
    ),
    gap.Entry(
      area: "Prerequisites",
      missing: "the unit an item's cast at a unit names, in the spell's TargetCast: the check reads the player in its place, so a condition on the unit (a faction, types 4 and 250, among them) is judged on the wrong unit; the one item spell known to hold a faction check, Spell4 26688, belongs to a proxy item and is never cast",
    ),
    gap.Entry(
      area: "Prerequisites",
      missing: "a player's unlocked AMPs (type 231): the server grants no AMP and sends an empty list, so every AMP reads locked; whether a subclass overrides slot 0x1a0 of the prerequisite class is not read",
    ),
    gap.Entry(
      area: "Prerequisites",
      missing: "an item held only in the supply satchel (types 14 and 246, whose masks hold bit 1; `0x1403ac590` reads the satchel's count for bits 1 and 2): the checker's satchel counts are not read, so the condition reads the item as not held, where a collect objective's count (`quest.held_count`) does count the satchel",
    ),
    gap.Entry(
      area: "Prerequisites",
      missing: "an item in the item locations 5, 8 and 9 (types 13, 14 and 246): the server saves items only in locations 0, 1, 2 and 10, so an item there reads as not held",
    ),
    gap.Entry(
      area: "Prerequisites",
      missing: "the real test of a type 47, 27, 30, 76, 142, 167, 193 or 203 condition, whose ids the client never reads (the client's check of the last seven calls an empty slot): a cast, an effect or a gossip entry behind it fails, and a creature it hides stays shown",
    ),
    gap.Entry(
      area: "Prerequisites",
      missing: "what a persistence column of a spell or an effect does behind a type 27, 30, 76, 142, 167, 193 or 203 condition: the client never evaluates those columns, so the server ends the cast as a failed check does (a choice, not a client rule)",
    ),
    gap.Entry(
      area: "Prerequisites",
      missing: "the membership of a unit in a TargetGroup that tests a creature set (type 9), a UnitRace (types 12 and 13), a race (types 5 and 6) or a class (types 7 and 8), under a type 44 condition: the server holds none of those values of the unit a gate is tested on, so the condition stays undecoded and the gate behind it is not decided",
    ),
    gap.Entry(
      area: "Prerequisites",
      missing: "Type 16 is decided for a player's own caster only: the client reads another unit's height with a ground lift (0x1324) that the server does not hold for a server-placed creature, and the persistence check and a creature's check have no client reading, so these gates are refused as not read. For the player's own caster the height is the y it sent, where the client clamps it into the world's box and adds a pivot tilt on a slope, so a distance at the edge of a comparison can differ",
    ),
    gap.Entry(
      area: "Prerequisites",
      missing: "the faction of a creature the caster struck, which a type 44 condition over a faction group reads: the caster's picture of the creature holds none, so an effect row behind such a gate on a struck creature is not built",
    ),
    gap.Entry(
      area: "Prerequisites",
      missing: "which unit the client tests a Proxy's apply gates on: a type 44 gate there is tested on the unit the caster's picture holds, the server's choice and not a client rule",
    ),
    gap.Entry(
      area: "Prerequisites",
      missing: "the casts held on a unit by a ledger that does not hold them (types 15, 59 and 129): a creature a strike names answers these from its ledger of the casts of players, but a row aimed at the primary target of a press, or at a player a heal reaches, has no ledger to read, so the gate is refused; the ledger lists no cast of a creature caster, of a spell with no stack-bearing lasting row, or of an instant or no-life node, which the client keeps for a time not read; it lists one node of count 1 for each cast, where the client sums the instance counts of the go's nodes; and the gate runs before the strike's own cast is lodged, so the cast's own node does not count at its own gate, where the client's order is not read",
    ),
    gap.Entry(
      area: "Prerequisites",
      missing: "a creature's gate on type 12 that needs a dead unit (comparison 1 with value 1, or comparison 2 with value 0) is met by no creature: the server reads a creature's gate only for a living creature, and refuses a strike on a corpse as dead before any gate",
    ),
    gap.Entry(
      area: "Prerequisites",
      missing: "a unit of type 23 (a ghost) that is not a dead player's own, which the client's check of type 12 counts as dead: the server holds one dead flag for each player and each creature, and reads none for another unit",
    ),
    gap.Entry(
      area: "Prerequisites",
      missing: "the crowd-control states a player's own unit holds (types 56 and 77): the unit holds only the states its own casts put on it (a CCStateSet row aimed at the caster); the server has no source for a state a creature or another player puts on a player's own unit, so a gate on the caster reads those states alone",
    ),
    gap.Entry(
      area: "Prerequisites",
      missing: "when a crowd-control state is counted (types 56 and 77): the server reads a state as held from the moment its rule applies it, while the client counts it after message 0x87f and the CCStateSet effect have both arrived, and never counts a state whose effect has a delay above 0; a gate checked between the two moments reads the server's",
    ),
    gap.Entry(
      area: "Prerequisites",
      missing: "the crowd-control states of a unit the caster's picture does not hold (types 56 and 77): there is no table to read, so a gate on such a unit is not read",
    ),
    gap.Entry(
      area: "Prerequisites",
      missing: "the movement flags of a creature (types 86 and 87): the server sends a creature no jump flag, so its word is read as clear for type 86, and holds no moving flag for it, so type 87 is not read for a creature",
    ),
    gap.Entry(
      area: "Prerequisites",
      missing: "the movement flags of another player (types 86 and 87): the caster's picture of a player holds no state flags word, so a gate on a player other than the caster is not read",
    ),
    gap.Entry(
      area: "Prerequisites",
      missing: "the caster's state flags word when it joins from inside the world: the join carries only the moving bit, so the other bits of the word, the jump bit among them, read clear until the client's next kind 24 entry",
    ),
    gap.Entry(
      area: "Prerequisites",
      missing: "the effects a unit holds (type 102): the server reads them on the caster's own unit alone, as the Spell4Effects ids its own casts list from their go until their node ends, a choice and not a client rule; an instant heal and a restriction are not counted as held, and the effects another caster lists on the unit are not read; a gate on a struck unit is refused as reading a list the server does not hold",
    ),
    gap.Entry(
      area: "Prerequisites",
      missing: "the dye a spell's Learn Dye effect (type 110) names: a gate of type 245 passes for a dye the account has not unlocked and the cast goes through, but the cast unlocks no dye, so the gate passes again until the account gains the entry another way",
    ),
    gap.Entry(
      area: "Prerequisites",
      missing: "the prerequisite behind two dyes, DyeColorRamp 355 and 371 (Prerequisite 39265 and 39251, one type 270 condition each): type 270 is not read, so a type 245 gate on either dye gives an unread answer once the account holds the dye",
    ),
    gap.Entry(
      area: "Prerequisites",
      missing: "the character-scope flag of an unlocked dye and the unlock messages 0x983 and 0x984: the server holds the account's entries alone, so a dye counts as held when the account's entry is held. A unit of type 23 (a ghost) reads as a player, no subclass overrides the check's slot 0x698, and the character's own flag is never set: each is the server's guess, read from the client's code and table rows and checked against no recording",
    ),
  ]
}

/// The Vital id of Shield Capacity (Vital.tbl id 3).
pub const shield_vital = 3

/// What a prerequisite may read about a player entering a world, before its unit and
/// its casts exist: the player and the factions and the quest log they hold, `health`
/// (the health it enters at against its maximum, the value world entry makes the
/// player's life from; `None` leaves the vital unread), and the values a player starts
/// with: no casts, not in combat, not stealthed and a full shield. The class resource
/// slots and the positions are not held, so a prerequisite that reads those is
/// `NotRead`, never `Fails` (genesis_prime/shared/quest/visibility). None of the 68 condition
/// types that the Creature2 rows' `prerequisiteIdVisibility` reach (2285 distinct
/// root rows, nested rows followed) is type 64, which reads a resource slot, or type
/// 108, the only type that reads a position, so no unit's visibility depends on them;
/// types 71 and 73, which read a vital, are not among them either, but the health is
/// held for a prerequisite the tables may add. The first step's check decides it all
/// with the real values. The player's items and abilities arrive with the Joined message,
/// after this check, so the subject holds no checker: types 13, 14, 246, 143 and 214 are
/// `NotRead` and the creatures they gate stay shown until that first step's check.
pub fn entering_subject(
  player player: Player,
  factions factions: Factions,
  quests quests: QuestView,
  health health: Option(Vital),
) -> Subject {
  let full = Vital(current: 1.0, maximum: 1.0)
  Subject(
    under: [],
    second_unit: None,
    in_combat: False,
    vitals: dict.from_list(case health {
      Some(held) -> [
        #(health_vital, held),
        #(shield_vital, full),
      ]
      None -> [#(shield_vital, full)]
    }),
    difficulty: None,
    stealthed: Some(False),
    dead: None,
    cc_states: None,
    state_flags: None,
    effects_held: None,
    resource_slots: None,
    rolls: [],
    positions: NotPlaced,
    factions: Some(factions),
    player: Some(player),
    quests: Some(quests),
    creature_index: None,
    height: None,
    seen: WholeUnit,
    checker: None,
    first_unit: TheChecker,
    goals: goals.none(),
    open_interactions: None,
    surroundings: None,
  )
}
