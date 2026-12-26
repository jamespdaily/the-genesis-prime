//// The client's equip rule against the server's, for every Item2 row. The rule is written here
//// from the columns of the client's tables alone (never from server code) and each answer is
//// compared with the server's. Expected values come from these places.
//// - `0x1403b11b0` (CheckItemEquipSlot), in its order. A location with a bit outside 0 and 3, or
////   location 1, gives 31 (Item_NotValidforSlot); locations 8 and 9 have names the client's code
////   does not give. At location 0 a bag (joined flags 0x100) goes only to the slots 17 to 30; bag
////   slot 17 + n needs n below GetUnlockedBagSlots, slot 21 + n needs GetUnlockedBankBagSlots (the
////   bank, state); the slot's bit must be in the item's slot flags (record word 0x180); the
////   joined flags need 0x400 and the slot flags must be non-zero; then the requirement check
////   answers. In combat the answer is 63 except for equipped slots 16 to 30 (state).
//// - `0x1403b4710` (CheckEquipRequirements), in its order: race 39 (mask Item2.raceRequired, bit
////   `race - 1`), class 40, faction 132, prerequisite 144 (the evaluator, state), proficiency 41
////   (HasItemProficiency `0x1403ca2b0`: the character's proficiencies and the ItemProficiency
////   mask share a bit, a missing row or a mask of 0 needs none), level 42.
//// - `FillItemInfo 0x1404445d0` builds the record the two checks read: the joined flags are the
////   Item2Type, Item2Category and Item2Family flags; a proxy (Item2.flags 0x4000) has the
////   constant 0x10004 and slot flags 0; the slot flags are the ItemSlot row's of the type, joined
////   with Item2.equippedSlotFlags; the level is requiredLevel, or 1 when it is 0 or Item2.flags
////   holds bit 0.
//// - `0x140417f60` (Item:IsEquippable): the joined flags hold 0x400 and the slot flags are
////   non-zero. `0x14041ca70` (Item:IsDeprecated): Item2.flags bit 14, 0x4000.
//// - The profiles are the 36 distinct (faction, race, class) of the enabled, non-costume
////   CharacterCreation rows, with the item proficiencies of the class
////   (`Class.startingItemProficiencies`). The requirement sweep compares each slotted row at two
////   levels for each profile: one below the row's level and the level itself. The slot sweep asks
////   the whole of the server's `wearable_at` (slot check, then requirements) for the Engineer
////   profile at level 50.
//// - The cells a table cannot decide are counted and named, never dropped: a prerequisite (the
////   evaluator's state), a bank bag slot, combat, locations 8 and 9, and the build failures of
////   FillItemInfo (0x80004005).

import character/item/equip_requirement_support
import character/item/item_flags_support
import genesis_prime/character/item/equip_requirement.{
  type Verdict, type Wearer, PrerequisiteNotRead, Refused, Wearable, Wearer,
}
import genesis_prime/character/item/inventory
import genesis_prime/data/message/item_place.{ItemPlace}
import genesis_prime/data/table/class
import genesis_prime/data/table/id.{
  ClassId, Item2CategoryId, Item2FamilyId, Item2Id, Item2TypeId,
  ItemProficiencyId, ItemSlotId, ItemSpecialId,
}
import genesis_prime/data/table/item2.{type Item2}
import genesis_prime/data/table/item2_category
import genesis_prime/data/table/item2_family
import genesis_prime/data/table/item2_type
import genesis_prime/data/table/item_proficiency
import genesis_prime/data/table/item_slot
import genesis_prime/data/table/item_special
import genesis_prime/data/table/loader/store as table_store
import genesis_prime/shared/item/item_property
import genesis_prime/shared/item/loadout
import gleam/bool
import gleam/int
import gleam/list
import gleam/option.{None}
import support/bank_support
import support/client_tables
import support/database_support
import support/fixture_tables
import support/planted_table.{Integer}
import tools/owned_test
import unitest

// ------------------------------------------------------------ the written rule

/// An item's joined type, category and family flags: bag, stack, the slot flag 0x400.
const bag_flag = 0x100

const slot_flag = 0x400

/// The Item2Family (runes) that has no ItemSlot.
const family_without_slot = 33

/// Item2.flags 0x4000.
const proxy_flag = 0x4000

/// The joined flags FillItemInfo gives a proxy.
const proxy_joined_flags = 0x10004

/// Item2.flags bit 0.
const no_level_flag = 1

/// Item_NotValidforSlot.
const not_valid_for_slot = 31

/// What the two checks read of an item: the words FillItemInfo leaves in its record.
type Record {
  Record(
    item2_id: Int,
    /// Record word 0x154.
    joined_flags: Int,
    /// Record word 0x180.
    slot_flags: Int,
    race_mask: Int,
    class_mask: Int,
    faction: Int,
    /// The item's own prerequisite, or its ItemSpecial's (kept only with a spell4IdOnActivate,
    /// as `item_property` reads it), is set.
    prerequisite: Bool,
    /// The bit mask of the ItemProficiency row of the category; 0 for no row.
    proficiency_mask: Int,
    level: Int,
  )
}

/// One (faction, race, class) the client lets a player create, with the class's proficiencies.
type Profile {
  Profile(faction: Int, race: Int, class: Int, proficiencies: Int)
}

/// Why a cell is not judged.
type Why {
  BankBagSlot
  UnnamedLocation
  Prerequisite
}

/// What the client's slot check says of an item at a place.
type Slot {
  Fits
  NotValidForSlot
  Unjudged(why: Why)
}

/// What the client's requirement check says of an item and a character.
type Answer {
  Passes
  Code(code: Int)
  Withheld(why: Why)
}

/// What one whole check ends with, the client's by the written rule and the server's:
/// the item is allowed, refused with a code, or the server could not read the prerequisite.
type Outcome {
  Allows
  Refuses(code: Int)
  NotRead
}

fn bit_set(mask mask: Int, bit bit: Int) -> Bool {
  int.bitwise_and(mask, int.bitwise_shift_left(1, bit)) != 0
}

/// Item:IsDeprecated 0x14041ca70 of an Item2 row.
fn is_deprecated(row: Item2) -> Bool {
  int.bitwise_and(row.flags, proxy_flag) != 0
}

/// The record FillItemInfo builds for the row from the client's tables.
fn record(tables tables: table_store.Tables, row row: Item2) -> Record {
  let assert Ok(type_row) =
    item2_type.get(tables:, id: Item2TypeId(row.item2_type_id))
    as "the row's Item2Type is in the tables"
  let assert Ok(category) =
    item2_category.get(tables:, id: Item2CategoryId(row.item2_category_id))
    as "the row's Item2Category is in the tables"
  let assert Ok(family) =
    item2_family.get(tables:, id: Item2FamilyId(row.item2_family_id))
    as "the row's Item2Family is in the tables"
  let proxy = is_deprecated(row)
  let slot_row_flags = case
    item_slot.get(tables:, id: ItemSlotId(type_row.item_slot_id))
  {
    Ok(slot) -> slot.equipped_slot_flags
    Error(Nil) -> 0
  }
  let special_prerequisite = case row.item_special_id00 {
    0 -> 0
    special_id ->
      case item_special.get(tables:, id: ItemSpecialId(special_id)) {
        Ok(special) ->
          case special.spell4_id_on_activate {
            0 -> 0
            _ -> special.prerequisite_id_generic00
          }
        Error(Nil) -> 0
      }
  }
  Record(
    item2_id: row.id,
    joined_flags: case proxy {
      True -> proxy_joined_flags
      False ->
        int.bitwise_or(
          int.bitwise_or(type_row.flags, category.flags),
          family.flags,
        )
    },
    slot_flags: case proxy {
      True -> 0
      False -> int.bitwise_or(slot_row_flags, row.equipped_slot_flags)
    },
    race_mask: row.race_required,
    class_mask: row.class_required,
    faction: row.faction2_id_required,
    prerequisite: row.prerequisite_id != 0 || special_prerequisite != 0,
    proficiency_mask: case
      item_proficiency.get(
        tables:,
        id: ItemProficiencyId(category.item_proficiency_id),
      )
    {
      Ok(proficiency) -> proficiency.bit_mask
      Error(Nil) -> 0
    },
    level: case
      row.required_level == 0 || int.bitwise_and(row.flags, no_level_flag) != 0
    {
      True -> 1
      False -> row.required_level
    },
  )
}

/// The records of the rows, each built once.
fn records(
  tables tables: table_store.Tables,
  rows rows: List(Item2),
) -> List(Record) {
  list.map(rows, fn(row) { record(tables:, row:) })
}

/// Whether the record is a bag.
fn is_bag(record: Record) -> Bool {
  int.bitwise_and(record.joined_flags, bag_flag) != 0
}

/// Whether the record takes a slot at all: the joined flags hold 0x400 and the item is no proxy
/// (a proxy's joined flags are 0x10004, which do not).
fn is_slotted(record: Record) -> Bool {
  int.bitwise_and(record.joined_flags, slot_flag) != 0
}

/// Whether the record is one the item may take a slot with (Item:IsEquippable 0x140417f60).
fn is_equippable(record: Record) -> Bool {
  is_slotted(record) && record.slot_flags != 0
}

/// CheckItemEquipSlot 0x1403b11b0 for the item at the place, `bag_slots` the bag slots the
/// player has unlocked (GetUnlockedBagSlots), out of combat.
fn slot_answer(
  record record: Record,
  location location: Int,
  index index: Int,
  bag_slots bag_slots: Int,
) -> Slot {
  use <- bool.guard(
    when: int.bitwise_and(location, 0xfffffff6) != 0 || location == 1,
    return: NotValidForSlot,
  )
  use <- bool.guard(when: location != 0, return: Unjudged(UnnamedLocation))
  let misplaced_bag = is_bag(record) && { index < 17 || index > 30 }
  let locked_bag_slot = index >= 17 && index <= 20 && bag_slots <= index - 17
  let missing_bit = !bit_set(mask: record.slot_flags, bit: index)
  case
    misplaced_bag || locked_bag_slot || missing_bit || !is_equippable(record)
  {
    True -> NotValidForSlot
    False ->
      case index >= 21 && index <= 30 {
        True -> Unjudged(BankBagSlot)
        False -> Fits
      }
  }
}

/// Whether the mask is set and lacks the bit of the number (race or class, bit `number - 1`).
fn excludes(mask mask: Int, number number: Int) -> Bool {
  mask != 0 && !bit_set(mask:, bit: number - 1)
}

/// CheckEquipRequirements 0x1403b4710 for the item and the character at the level.
fn requirement_answer(
  record record: Record,
  profile profile: Profile,
  level level: Int,
) -> Answer {
  use <- bool.guard(
    excludes(mask: record.race_mask, number: profile.race),
    Code(39),
  )
  use <- bool.guard(
    excludes(mask: record.class_mask, number: profile.class),
    Code(40),
  )
  use <- bool.guard(
    record.faction != 0 && record.faction != profile.faction,
    Code(132),
  )
  use <- bool.guard(record.prerequisite, Withheld(Prerequisite))
  use <- bool.guard(
    record.proficiency_mask != 0
      && int.bitwise_and(profile.proficiencies, record.proficiency_mask) == 0,
    Code(41),
  )
  use <- bool.guard(level < record.level, Code(42))
  Passes
}

/// The outcome of a requirement answer, or why it is not judged.
fn outcome_of(answer: Answer) -> Result(Outcome, Why) {
  case answer {
    Passes -> Ok(Allows)
    Code(code:) -> Ok(Refuses(code:))
    Withheld(why:) -> Error(why)
  }
}

/// The whole of the client's check of an item at a place: the slot answer first, and the
/// requirement answer only where the slot fits (the order of 0x1403b11b0), or why it is not judged.
fn placed(
  slot slot: Slot,
  record record: Record,
  profile profile: Profile,
  level level: Int,
) -> Result(Outcome, Why) {
  case slot {
    NotValidForSlot -> Ok(Refuses(code: not_valid_for_slot))
    Unjudged(why:) -> Error(why)
    Fits -> outcome_of(requirement_answer(record:, profile:, level:))
  }
}

fn show_outcome(outcome: Outcome) -> String {
  case outcome {
    Allows -> "wearable"
    Refuses(code:) -> "refused " <> int.to_string(code)
    NotRead -> "prerequisite not read"
  }
}

fn show_served(served: Result(Outcome, String)) -> String {
  case served {
    Ok(outcome) -> show_outcome(outcome)
    Error(reason) -> reason
  }
}

// ------------------------------------------------------------------ the sweeps

/// One cell where the written rule and the server answer differently.
type Disagreement {
  Disagreement(item2_id: Int, cell: String, client: String, server: String)
}

/// How many disagreements a sweep keeps to show.
const shown = 12

/// What both sweeps count: the cells compared and the first cells where the server differs.
type Found {
  Found(judged: Int, first: List(Disagreement))
}

/// Compares the client's outcome with the server's for one cell; `cell` names it when they differ.
fn compare(
  found found: Found,
  record record: Record,
  cell cell: fn() -> String,
  client client: Outcome,
  server server: Result(Outcome, String),
) -> Found {
  let judged = found.judged + 1
  use <- bool.guard(when: server == Ok(client), return: Found(..found, judged:))
  use <- bool.guard(
    when: list.length(found.first) >= shown,
    return: Found(..found, judged:),
  )
  let disagreement =
    Disagreement(
      item2_id: record.item2_id,
      cell: cell(),
      client: show_outcome(client),
      server: show_served(server),
    )
  Found(judged:, first: list.append(found.first, [disagreement]))
}

fn one_if(condition: Bool) -> Int {
  use <- bool.guard(when: condition, return: 1)
  0
}

/// The indices first..last, both included, in ascending order.
fn indices(first: Int, last: Int) -> List(Int) {
  int.range(from: last, to: first - 1, with: [], run: list.prepend)
}

/// The destinations of location 0 a sweep tries: indices 0 to 16 and 21 to 30 with 4 bag slots
/// unlocked, the bag slots 17 to 20 with 0 to 4 unlocked.
fn destinations() -> List(#(Int, Int)) {
  let bag_slots = indices(0, 4)
  list.flatten([
    list.map(indices(0, 16), fn(index) { #(index, 4) }),
    list.flat_map(indices(17, 20), fn(index) {
      list.map(bag_slots, fn(unlocked) { #(index, unlocked) })
    }),
    list.map(indices(21, 30), fn(index) { #(index, 4) }),
  ])
}

/// The Engineer of the tests: Dominion, human, level 1 in the support's own wearer.
fn engineer_profile() -> Profile {
  let engineer = equip_requirement_support.engineer()
  Profile(
    faction: engineer.faction_id,
    race: engineer.player.race_id,
    class: engineer.player.class_id,
    proficiencies: engineer.item_proficiencies,
  )
}

/// The level of the wearer the slot sweep asks the server about.
const slot_level = 50

/// The wearer of a profile, at level 1 (the Engineer of the tests with the profile's race, class,
/// faction and proficiencies).
fn base_wearer(profile profile: Profile) -> Wearer {
  let engineer = equip_requirement_support.engineer()
  Wearer(
    ..equip_requirement_support.of_class(
      wearer: equip_requirement_support.of_race(
        wearer: engineer,
        race_id: profile.race,
      ),
      class_id: profile.class,
    ),
    faction_id: profile.faction,
    item_proficiencies: profile.proficiencies,
  )
}

fn wearer_of(profile profile: Profile, level level: Int) -> Wearer {
  equip_requirement_support.at_level(wearer: base_wearer(profile:), level:)
}

/// What the server's slot check answers for the item at the index with the bag slots unlocked,
/// or why it cannot answer.
type Asking =
  fn(Int, Int, Int) -> Result(Outcome, String)

/// The server's slot check: `wearable_at` for the Engineer at level 50, out of combat.
fn server_slot(tables tables: table_store.Tables) -> Asking {
  let wearer = wearer_of(profile: engineer_profile(), level: slot_level)
  fn(item2_id, index, bag_slots) {
    let item =
      item_flags_support.held_with(
        guid: 1,
        item2: item2_id,
        location: 0,
        bag_index: index,
        item_flags: 0,
      )
    case
      inventory.wearable_at(
        tables:,
        wearer:,
        allowed: bank_support.allowed(bag_slots:),
        item:,
        to: ItemPlace(location: 0, bag_index: index),
      )
    {
      Ok(Nil) -> Ok(Allows)
      Error(inventory.Code(code:)) -> Ok(Refuses(code:))
      Error(inventory.Unread(..)) -> Ok(NotRead)
      Error(inventory.Broken(inventory.NoItemRow(..))) ->
        Error("broken: no row")
      Error(inventory.Broken(inventory.EquipCheckBroken(error:, ..))) ->
        Error("broken: " <> equip_requirement.describe(error:))
    }
  }
}

/// What a sweep of the slot rule counted, over the destinations of location 0.
type SlotTally {
  SlotTally(
    found: Found,
    /// Cells where the slot rule fits, whatever the requirements say.
    fitting: Int,
    /// Fitting cells outside the slots 16 to 30, which the client answers 63 in combat.
    combat: Int,
    /// Cells at the bank bag slots 21 to 30 whose answer rests on the unlocked bank slots.
    bank: Int,
    /// Fitting cells whose requirements reach a prerequisite, the evaluator's state.
    prerequisite: Int,
  )
}

fn slot_sweep(
  records records: List(Record),
  asking asking: Asking,
) -> SlotTally {
  let cells = destinations()
  let profile = engineer_profile()
  let empty =
    SlotTally(
      found: Found(judged: 0, first: []),
      fitting: 0,
      combat: 0,
      bank: 0,
      prerequisite: 0,
    )
  list.fold(records, empty, fn(tally, record) {
    list.fold(cells, tally, fn(tally, cell) {
      let #(index, bag_slots) = cell
      let slot = slot_answer(record:, location: 0, index:, bag_slots:)
      let fits = slot == Fits
      let tally =
        SlotTally(
          ..tally,
          fitting: tally.fitting + one_if(fits),
          combat: tally.combat + one_if(fits && index < 16),
        )
      case placed(slot:, record:, profile:, level: slot_level) {
        Ok(client) ->
          SlotTally(
            ..tally,
            found: compare(
              found: tally.found,
              record:,
              cell: fn() {
                "index "
                <> int.to_string(index)
                <> ", "
                <> int.to_string(bag_slots)
                <> " bag slots"
              },
              client:,
              server: asking(record.item2_id, index, bag_slots),
            ),
          )
        Error(BankBagSlot) -> SlotTally(..tally, bank: tally.bank + 1)
        Error(Prerequisite) ->
          SlotTally(..tally, prerequisite: tally.prerequisite + 1)
        Error(UnnamedLocation) -> panic as "the sweep asks location 0 only"
      }
    })
  })
}

/// What a sweep of the requirement rule counted.
type RequirementTally {
  RequirementTally(
    found: Found,
    /// Cells that reach the prerequisite check and so rest on the evaluator.
    prerequisite: Int,
    /// Compared cells the written rule refuses 39 (race).
    outside_race: Int,
    /// Compared cells the written rule refuses 40 (class).
    outside_class: Int,
  )
}

/// The server's outcome for an item and a wearer, or why it has none.
type Asked =
  fn(Int, Wearer) -> Result(Outcome, String)

fn server_verdict(tables tables: table_store.Tables) -> Asked {
  fn(item2_id, wearer) {
    case
      equip_requirement.check(
        tables:,
        item2_id: Item2Id(item2_id),
        crafted: None,
        wearer:,
      )
    {
      Ok(verdict) -> Ok(outcome_of_verdict(verdict))
      Error(error) ->
        Error("no verdict: " <> equip_requirement.describe(error:))
    }
  }
}

fn outcome_of_verdict(verdict: Verdict) -> Outcome {
  case verdict {
    Wearable -> Allows
    Refused(code:) -> Refuses(code:)
    PrerequisiteNotRead(..) -> NotRead
  }
}

/// The profiles of the tables: each distinct (faction, race, class) of an enabled CharacterCreation
/// row that is not costume-only, with its class's item proficiencies.
fn profiles(tables tables: table_store.Tables) -> List(Profile) {
  loadout.playable_rows(tables:)
  |> list.map(fn(row) {
    let assert Ok(class) = class.get(tables:, id: ClassId(row.class_id))
      as "the class of a creation row is in the tables"
    Profile(
      faction: row.faction_id,
      race: row.race_id,
      class: row.class_id,
      proficiencies: class.starting_item_proficiencies,
    )
  })
  |> list.unique
}

fn requirement_sweep(
  records records: List(Record),
  profiles profiles: List(Profile),
  asked asked: Asked,
) -> RequirementTally {
  let wearers =
    list.map(profiles, fn(profile) { #(profile, base_wearer(profile:)) })
  let empty =
    RequirementTally(
      found: Found(judged: 0, first: []),
      prerequisite: 0,
      outside_race: 0,
      outside_class: 0,
    )
  list.fold(records, empty, fn(tally, record) {
    use <- bool.guard(when: !is_slotted(record), return: tally)
    list.fold(wearers, tally, fn(tally, wearer) {
      list.fold([record.level - 1, record.level], tally, fn(tally, level) {
        requirement_cell(tally:, record:, wearer:, level:, asked:)
      })
    })
  })
}

/// One cell: the written answer for a profile at a level, against the server's.
fn requirement_cell(
  tally tally: RequirementTally,
  record record: Record,
  wearer wearer: #(Profile, Wearer),
  level level: Int,
  asked asked: Asked,
) -> RequirementTally {
  let #(profile, base) = wearer
  case outcome_of(requirement_answer(record:, profile:, level:)) {
    Ok(client) ->
      RequirementTally(
        found: compare(
          found: tally.found,
          record:,
          cell: fn() { cell_words(profile:, level:) },
          client:,
          server: asked(
            record.item2_id,
            equip_requirement_support.at_level(wearer: base, level:),
          ),
        ),
        prerequisite: tally.prerequisite,
        outside_race: tally.outside_race + one_if(client == Refuses(code: 39)),
        outside_class: tally.outside_class + one_if(client == Refuses(code: 40)),
      )
    Error(Prerequisite) ->
      RequirementTally(..tally, prerequisite: tally.prerequisite + 1)
    Error(BankBagSlot) | Error(UnnamedLocation) -> tally
  }
}

fn cell_words(profile profile: Profile, level level: Int) -> String {
  "faction "
  <> int.to_string(profile.faction)
  <> " race "
  <> int.to_string(profile.race)
  <> " class "
  <> int.to_string(profile.class)
  <> " level "
  <> int.to_string(level)
}

// -------------------------------------------------------------------- the real run

/// The records of every Item2 row of the client's tables, built once for the run.
fn real_records() -> List(Record) {
  database_support.once("equip_sweep_records", fn() {
    let tables = client_tables.shared()
    records(tables:, rows: item2.all(tables))
  })
}

/// The slot sweep of every Item2 row of the client's tables, read once for the run.
fn real_slot_sweep() -> SlotTally {
  database_support.once("equip_sweep_slot", fn() {
    let tables = client_tables.shared()
    slot_sweep(records: real_records(), asking: server_slot(tables:))
  })
}

/// The requirement sweep of every Item2 row of the client's tables, read once for the run.
fn real_requirement_sweep() -> RequirementTally {
  database_support.once("equip_sweep_requirement", fn() {
    let tables = client_tables.shared()
    requirement_sweep(
      records: real_records(),
      profiles: profiles(tables:),
      asked: server_verdict(tables:),
    )
  })
}

// ------------------------------------------------------------------------- tests

/// A chest piece: slot flags bit 1, joined flags 0x400.
const chest =
  Record(
    item2_id: 0,
    joined_flags: 0x400,
    slot_flags: 2,
    race_mask: 0,
    class_mask: 0,
    faction: 0,
    prerequisite: False,
    proficiency_mask: 0,
    level: 1,
  )

/// A bag: joined flags 0x500, slot flags 0x7FFE0000 (bits 17 to 30).
const bag =
  Record(
    item2_id: 0,
    joined_flags: 0x500,
    slot_flags: 0x7FFE0000,
    race_mask: 0,
    class_mask: 0,
    faction: 0,
    prerequisite: False,
    proficiency_mask: 0,
    level: 1,
  )

pub fn the_written_client_rule_gives_the_clients_code_for_each_leaf_test() -> Nil {
  use <- owned_test.run(10_000)
  // Each row: what it shows, the item, the location, the index, the bag slots unlocked and the
  // answer of 0x1403b11b0.
  let rows = [
    #("a fitting chest piece", chest, 0, 1, 4, Fits),
    #("location 1 is the inventory", chest, 1, 1, 4, NotValidForSlot),
    #("location 2 is the bank", chest, 2, 1, 4, NotValidForSlot),
    #("location 10", chest, 10, 1, 4, NotValidForSlot),
    #(
      "locations 8 and 9 have no name",
      chest,
      8,
      1,
      4,
      Unjudged(UnnamedLocation),
    ),
    #("location 9", chest, 9, 1, 4, Unjudged(UnnamedLocation)),
    #(
      "no 0x400 in the joined flags",
      Record(..chest, joined_flags: 0),
      0,
      1,
      4,
      NotValidForSlot,
    ),
    #(
      "slot flags 0 take no slot",
      Record(..chest, slot_flags: 0),
      0,
      1,
      4,
      NotValidForSlot,
    ),
    #("the slot's bit is not in the flags", chest, 0, 2, 4, NotValidForSlot),
    #("a non-bag into a bag slot", chest, 0, 17, 4, NotValidForSlot),
    #(
      "a bag into slot 5",
      Record(..bag, slot_flags: 0x7FFE0020),
      0,
      5,
      4,
      NotValidForSlot,
    ),
    #(
      "a bag into slot 17 with no slot unlocked",
      bag,
      0,
      17,
      0,
      NotValidForSlot,
    ),
    #("a bag into slot 17 with one unlocked", bag, 0, 17, 1, Fits),
    #("a bag into slot 20 with three unlocked", bag, 0, 20, 3, NotValidForSlot),
    #("a bag into slot 20 with four unlocked", bag, 0, 20, 4, Fits),
    #("a bag into slot 18 with one unlocked", bag, 0, 18, 1, NotValidForSlot),
    #("a bank bag slot rests on the bank", bag, 0, 21, 4, Unjudged(BankBagSlot)),
    #(
      "a bank bag slot the bit does not allow",
      Record(..bag, slot_flags: 0x1E0000),
      0,
      21,
      4,
      NotValidForSlot,
    ),
    #("a bag into slot 31 is outside 17 to 30", bag, 0, 31, 4, NotValidForSlot),
  ]
  list.each(rows, fn(row) {
    let #(what, record, location, index, bag_slots, expected) = row
    assert slot_answer(record:, location:, index:, bag_slots:) == expected
      as what
  })
  // Each row: what it shows, the item, the index, the character's level and the whole answer of
  // 0x1403b11b0 for the Engineer: the slot answer first, then the requirements.
  let whole = [
    #("a fitting chest piece is allowed", chest, 1, 1, Ok(Allows)),
    #(
      "the requirements refuse where the slot fits",
      Record(..chest, level: 30),
      1,
      29,
      Ok(Refuses(42)),
    ),
    #(
      "the slot refuses before the requirements",
      Record(..chest, level: 30, race_mask: 4),
      2,
      1,
      Ok(Refuses(31)),
    ),
    #(
      "a prerequisite is the evaluator's",
      Record(..chest, prerequisite: True),
      1,
      1,
      Error(Prerequisite),
    ),
    #("a bank bag slot is the bank's", bag, 21, 1, Error(BankBagSlot)),
  ]
  list.each(whole, fn(row) {
    let #(what, record, index, level, expected) = row
    assert placed(
        slot: slot_answer(record:, location: 0, index:, bag_slots: 4),
        record:,
        profile: engineer_profile(),
        level:,
      )
      == expected
      as what
  })
}

pub fn the_written_requirement_rule_checks_race_class_faction_proficiency_level_in_the_clients_order_test() -> Nil {
  use <- owned_test.run(10_000)
  let dominion_human_engineer = engineer_profile()
  // Each row: what it shows, the item, the character, its level and the answer of 0x1403b4710.
  let rows = [
    #("nothing is required", chest, dominion_human_engineer, 1, Passes),
    #(
      "race and class: race first",
      Record(..chest, race_mask: 4, class_mask: 4),
      dominion_human_engineer,
      1,
      Code(39),
    ),
    #(
      "class and faction: class first",
      Record(..chest, class_mask: 4, faction: 167),
      dominion_human_engineer,
      1,
      Code(40),
    ),
    #(
      "faction and prerequisite: faction first",
      Record(..chest, faction: 167, prerequisite: True),
      dominion_human_engineer,
      1,
      Code(132),
    ),
    #(
      "prerequisite and proficiency: the prerequisite is the evaluator's",
      Record(..chest, prerequisite: True, proficiency_mask: 8),
      dominion_human_engineer,
      1,
      Withheld(Prerequisite),
    ),
    #(
      "proficiency and level: proficiency first",
      Record(..chest, proficiency_mask: 8, level: 30),
      dominion_human_engineer,
      1,
      Code(41),
    ),
    #(
      "level",
      Record(..chest, level: 30),
      dominion_human_engineer,
      29,
      Code(42),
    ),
    #(
      "level reached",
      Record(..chest, level: 30),
      dominion_human_engineer,
      30,
      Passes,
    ),
    #(
      "one shared bit is enough for a proficiency",
      Record(..chest, proficiency_mask: 3),
      Profile(..dominion_human_engineer, proficiencies: 1),
      1,
      Passes,
    ),
    #(
      "no shared bit refuses a proficiency",
      Record(..chest, proficiency_mask: 3),
      Profile(..dominion_human_engineer, proficiencies: 4),
      1,
      Code(41),
    ),
    #(
      "a race in the mask passes",
      Record(..chest, race_mask: 5),
      Profile(..dominion_human_engineer, race: 3),
      1,
      Passes,
    ),
  ]
  list.each(rows, fn(row) {
    let #(what, record, profile, level, expected) = row
    assert requirement_answer(record:, profile:, level:) == expected as what
  })
}

pub fn every_item_row_agrees_with_the_clients_slot_rule_at_every_destination_test() -> Nil {
  use <- owned_test.run(60_000)
  use <- unitest.tag("real_tables")
  use <- unitest.guard(client_tables.present())
  let found = real_slot_sweep()
  assert found.found.first == []
    as "the server's whole answer, slot check then requirements, is the client's at every destination of every row"
  assert #(found.found.judged, found.fitting) == #(3_387_526, 47_756)
    as "cells compared, and the cells among them where the slot fits: 72,106 rows at 47 destinations less the bank bag slots and the prerequisite cells"
}

pub fn every_slotted_item_agrees_with_the_clients_requirement_rule_for_every_profile_test() -> Nil {
  use <- owned_test.run(60_000)
  use <- unitest.tag("real_tables")
  use <- unitest.guard(client_tables.present())
  let found = real_requirement_sweep()
  assert found.found.first == []
    as "the server and the client's requirement rule agree for every slotted row, profile and level"
  assert #(list.count(real_records(), is_slotted), found.found.judged)
    == #(46_533, 3_347_784)
    as "46,533 slotted rows at 36 profiles and two levels, less the cells that reach a prerequisite"
}

pub fn every_proxy_row_is_refused_a_slot_and_is_not_equippable_test() -> Nil {
  use <- owned_test.run(60_000)
  use <- unitest.tag("real_tables")
  use <- unitest.guard(client_tables.present())
  let tables = client_tables.shared()
  let proxies = list.filter(item2.all(tables), is_deprecated)
  assert list.length(proxies) == 13_086
    as "13,086 of the 72,106 Item2 rows hold flags 0x4000"
  let strays =
    list.filter(proxies, fn(row) {
      let record = record(tables:, row:)
      is_equippable(record)
      || is_bag(record)
      || !item_property.is_deprecated(tables:, item: Item2Id(row.id))
      || list.any(indices(0, 20), fn(index) {
        slot_answer(record:, location: 0, index:, bag_slots: 4)
        != NotValidForSlot
      })
    })
  assert list.map(strays, fn(row) { row.id }) == []
    as "a proxy is deprecated, not equippable and refused at every slot: its joined flags are 0x10004 and its slot flags 0 (FillItemInfo 0x1404445d0); the slot sweep compares the server at every one of these cells"
}

pub fn every_bag_row_goes_only_to_a_bag_slot_and_no_other_item_does_test() -> Nil {
  use <- owned_test.run(60_000)
  use <- unitest.tag("real_tables")
  use <- unitest.guard(client_tables.present())
  let all = real_records()
  let bags = list.filter(all, is_bag)
  assert list.length(bags) == 142 as "142 Item2 rows are bags"
  let bag_slot_bits = 0x7FFE0000
  let in_bag_slots = fn(record: Record) {
    int.bitwise_and(record.slot_flags, bag_slot_bits) != 0
  }
  assert list.filter(all, fn(record) {
      is_equippable(record) && !is_bag(record) && in_bag_slots(record)
    })
    == []
    as "no equippable item that is not a bag holds a slot bit from 17 to 30"
  assert list.filter(bags, fn(record) { record.slot_flags != 0 })
    |> list.all(fn(record) {
      in_bag_slots(record)
      && int.bitwise_and(record.slot_flags, int.bitwise_not(bag_slot_bits)) == 0
    })
    as "a bag with slot flags holds bits from 17 to 30 and no other bit"
}

pub fn a_row_that_requires_a_faction_is_refused_to_the_other_faction_test() -> Nil {
  use <- owned_test.run(10_000)
  // No Item2 row of the client requires a faction (the count test asserts it), so the chest
  // piece 50770 is edited to require faction 167.
  use tables <- fixture_tables.changed(
    table: "Item2",
    id: fixture_tables.root(table: "Item2", id: 50_770),
    with: [#("faction2IdRequired", Integer(167))],
  )
  let assert Ok(row) = item2.get(tables:, id: Item2Id(50_770))
  let all = profiles(tables:)
  let found =
    requirement_sweep(
      records: [record(tables:, row:)],
      profiles: all,
      asked: server_verdict(tables:),
    )
  assert found.found.first == [] as "the server and the written rule agree"
  assert list.length(all) == 36 as "the tables hold the 36 profiles"
  assert found.found.judged == 72 as "36 profiles at two levels"
  let refused =
    list.filter(all, fn(profile) {
      requirement_answer(record: record(tables:, row:), profile:, level: 50)
      == Code(132)
    })
  assert list.all(refused, fn(profile) { profile.faction == 166 })
    as "only a Dominion character is refused"
  assert list.length(refused) == 18 as "all 18 Dominion profiles are refused"
}

pub fn a_row_with_a_race_or_class_mask_is_refused_to_a_player_outside_it_test() -> Nil {
  use <- owned_test.run(60_000)
  use <- unitest.tag("real_tables")
  use <- unitest.guard(client_tables.present())
  let slotted = list.filter(real_records(), is_slotted)
  let class_masks =
    list.map(slotted, fn(record) { record.class_mask })
    |> list.filter(fn(mask) { mask != 0 })
    |> list.unique
  assert #(
      list.count(slotted, fn(record) { record.race_mask != 0 }),
      list.length(class_masks),
    )
    == #(1, 12)
    as "the slotted rows with a race mask, and the distinct class masks of the slotted rows"
  let found = real_requirement_sweep()
  assert #(found.outside_race, found.outside_class) == #(48, 11_488)
    as "the compared cells the written rule refuses 39 and 40, which the sweep found the server refuses the same"
}

pub fn the_sweep_counts_every_cell_it_does_not_judge_and_names_why_test() -> Nil {
  use <- owned_test.run(60_000)
  use <- unitest.tag("real_tables")
  use <- unitest.guard(client_tables.present())
  let tables = client_tables.shared()
  let rows = item2.all(tables)
  let slot = real_slot_sweep()
  let requirement = real_requirement_sweep()
  let out_of_range =
    list.count(rows, fn(row) {
      row.support_power_percentage <. -1.0
      || row.support_power_percentage >. 1.0
    })
  let missing_special =
    list.count(rows, fn(row) {
      row.item_special_id00 != 0
      && item_special.get(tables:, id: ItemSpecialId(row.item_special_id00))
      == Error(Nil)
    })
  // FillItemInfo 0x1404445d0 also returns 0x80004005 for slot flags without the joined flag
  // 0x400 on a row that is not family 33, and for a quest2IdActivation with an ItemSpecial that
  // has a spell4IdOnActivate (counted without the call's own parameter, so a superset).
  let rows_and_records = list.zip(rows, real_records())
  let slot_flags_without_slot_flag =
    list.count(rows_and_records, fn(pair) {
      let #(row, record) = pair
      !is_deprecated(row)
      && record.slot_flags != 0
      && !is_slotted(record)
      && row.item2_family_id != family_without_slot
    })
  let activation_with_spell =
    list.count(rows, fn(row) {
      row.quest2_id_activation != 0
      && case
        item_special.get(tables:, id: ItemSpecialId(row.item_special_id00))
      {
        Ok(special) -> special.spell4_id_on_activate != 0
        Error(Nil) -> False
      }
    })
  assert list.filter(real_records(), fn(record) {
      is_slotted(record) && record.prerequisite
    })
    |> list.map(fn(record) { record.item2_id })
    |> list.sort(int.compare)
    == [
      12_631,
      16_051,
      17_978,
      19_023,
      19_024,
      19_025,
      19_026,
      22_154,
      22_155,
      22_156,
      22_157,
      22_158,
      22_159,
      22_160,
      22_161,
      73_672,
      74_914,
      74_915,
      74_916,
      74_917,
      74_918,
      74_919,
      77_689,
      81_259,
      81_260,
      81_261,
      81_262,
      81_263,
      81_264,
      83_649,
      83_650,
      83_651,
      83_652,
      83_653,
      83_654,
      90_054,
      90_055,
      90_056,
      90_057,
      90_058,
      90_059,
    ]
    as "the slotted rows whose own or ItemSpecial prerequisite the evaluator decides: no cell of them is judged, so a row swapped in or out of this list is seen"
  assert #(
      requirement.prerequisite,
      slot.bank,
      slot.prerequisite,
      slot.combat,
      out_of_range,
      missing_special,
      slot_flags_without_slot_flag,
      activation_with_spell,
      list.count(rows, is_deprecated),
      list.count(rows, fn(row) { row.faction2_id_required != 0 }),
    )
    == #(2592, 1420, 36, 39_944, 0, 0, 0, 0, 13_086, 0)
    as "not judged: cells that reach a prerequisite in the requirement sweep and in the slot sweep (the evaluator, state); bank cells (a fitting cell at location 0, index 21 to 30, rests on the unlocked bank slots, state); combat cells (a fitting cell at location 0, index 0 to 15, which the client answers 63 in combat); rows the client fails to build (FillItemInfo 0x1404445d0 returns 0x80004005): supportPowerPercentage outside -1..1, no ItemSpecial row, slot flags without the joined 0x400 outside family 33, quest2IdActivation with an on-activate ItemSpecial. Its BuildItemProperties call is not read for a failure; 0x14040ec60, 0x14040efb0 and 0x14040eed0 fail for no Item2 row (their records). Also: proxies, built from a source row FUN_140444550 may refuse; rows that require a faction. Cells at locations 8 and 9 are not asked by the sweep, so none is counted (the unit rows hold their leaf)"
}

pub fn the_sweep_fails_when_the_server_rule_is_changed_on_one_row_test() -> Nil {
  use <- owned_test.run(10_000)
  let tables = fixture_tables.shared()
  let all = records(tables:, rows: item2.all(tables))
  let chest_piece = 50_770
  let real_slot = server_slot(tables:)
  let slot_found =
    slot_sweep(records: all, asking: fn(item2_id, index, bag_slots) {
      case item2_id == chest_piece && index == 0 {
        True -> Ok(Refuses(code: 31))
        False -> real_slot(item2_id, index, bag_slots)
      }
    })
  assert slot_found.found.first
    == [
      Disagreement(
        item2_id: chest_piece,
        cell: "index 0, 4 bag slots",
        client: "wearable",
        server: "refused 31",
      ),
    ]
    as "the sweep names the one changed slot cell"
  let real_verdict = server_verdict(tables:)
  let requirement_found =
    requirement_sweep(
      records: all,
      profiles: profiles(tables:),
      asked: fn(item2_id, wearer) {
        case item2_id == chest_piece && wearer.player.race_id == 1 {
          True -> Ok(Refuses(code: 42))
          False -> real_verdict(item2_id, wearer)
        }
      },
    )
  assert requirement_found.found.first != []
    as "a verdict changed on one row is found"
  assert list.all(requirement_found.found.first, fn(found) {
    found.item2_id == chest_piece
  })
    as "only the changed row disagrees"
  assert requirement_sweep(
      records: all,
      profiles: profiles(tables:),
      asked: real_verdict,
    ).found.first
    == []
    as "the unchanged server agrees on the same rows"
}

pub fn a_row_whose_source_has_the_no_level_flag_is_worn_from_level_one_test() -> Nil {
  use <- owned_test.run(10_000)
  // FillItemInfo 0x1404445d0 gives the record level 1 when the row's flags hold bit 0 or its
  // requiredLevel is 0. The chest piece 50770 needs level 3; it is edited to hold bit 0 in one
  // case and requiredLevel 0 in the other. The sweep compares the server at level 0 and level 1.
  let assert Ok(original) =
    item2.get(tables: fixture_tables.shared(), id: Item2Id(50_770))
  let worn_from_level_one = fn(tables) {
    let assert Ok(row) = item2.get(tables:, id: Item2Id(50_770))
    let record = record(tables:, row:)
    assert record.level == 1 as "the written rule gives level 1"
    let found =
      requirement_sweep(
        records: [record],
        profiles: [engineer_profile()],
        asked: server_verdict(tables:),
      )
    assert found.found.first == [] as "the server agrees at levels 0 and 1"
    assert found.found.judged == 2 as "both levels are compared"
  }
  use tables <- fixture_tables.changed(
    table: "Item2",
    id: fixture_tables.root(table: "Item2", id: 50_770),
    with: [#("flags", Integer(int.bitwise_or(original.flags, 1)))],
  )
  worn_from_level_one(tables)
  use tables <- fixture_tables.changed(
    table: "Item2",
    id: fixture_tables.root(table: "Item2", id: 50_770),
    with: [#("requiredLevel", Integer(0))],
  )
  worn_from_level_one(tables)
}
