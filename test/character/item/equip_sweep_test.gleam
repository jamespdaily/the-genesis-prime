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
//// - The profiles are the 36 distinct (faction, race, class) of the non-costume CharacterCreation
////   rows, with the item proficiencies of the class (`Class.startingItemProficiencies`), at two
////   levels for each row: one below the row's level and the level itself.
//// - The cells a table cannot decide are counted and named, never dropped: a prerequisite (the
////   evaluator's state), a bank bag slot, combat, locations 8 and 9, and the build failures of
////   FillItemInfo (0x80004005).

import character/item/equip_requirement_support
import genesis_prime/character/item/equip_requirement.{
  type Verdict, type Wearer, PrerequisiteNotRead, Refused, Wearable, Wearer,
}
import genesis_prime/character/item/inventory
import genesis_prime/data/message/item_place.{ItemPlace}
import genesis_prime/data/table/character_creation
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
import genesis_prime/platform/store/store
import genesis_prime/shared/item/item_property
import genesis_prime/shared/quest/prerequisite.{Player}
import gleam/bool
import gleam/int
import gleam/list
import gleam/option.{None, Some}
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
    /// The item's own prerequisite, or its ItemSpecial's, is set.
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

fn bit_set(mask mask: Int, bit bit: Int) -> Bool {
  int.bitwise_and(mask, int.bitwise_shift_left(1, bit)) != 0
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
  let proxy = int.bitwise_and(row.flags, proxy_flag) != 0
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
        Ok(special) -> special.prerequisite_id_generic00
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

/// Whether the record is a bag.
fn is_bag(record: Record) -> Bool {
  int.bitwise_and(record.joined_flags, bag_flag) != 0
}

/// Whether the record is one the item may take a slot with (Item:IsEquippable 0x140417f60).
fn is_equippable(record: Record) -> Bool {
  int.bitwise_and(record.joined_flags, slot_flag) != 0 && record.slot_flags != 0
}

/// Item:IsDeprecated 0x14041ca70 of an Item2 row.
fn is_deprecated(row: Item2) -> Bool {
  int.bitwise_and(row.flags, proxy_flag) != 0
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

fn show_why(why: Why) -> String {
  case why {
    BankBagSlot -> "BankBagSlot"
    UnnamedLocation -> "UnnamedLocation"
    Prerequisite -> "Prerequisite"
  }
}

fn show_slot(slot: Slot) -> String {
  case slot {
    Fits -> "fits"
    NotValidForSlot -> "refused 31"
    Unjudged(why:) -> "not judged: " <> show_why(why)
  }
}

fn show_answer(answer: Answer) -> String {
  case answer {
    Passes -> "wearable"
    Code(code:) -> "refused " <> int.to_string(code)
    Withheld(why:) -> "not judged: " <> show_why(why)
  }
}

fn show_verdict(verdict: Result(Verdict, String)) -> String {
  case verdict {
    Ok(Wearable) -> "wearable"
    Ok(Refused(code:)) -> "refused " <> int.to_string(code)
    Ok(PrerequisiteNotRead(prerequisite_type:)) ->
      "prerequisite of type " <> int.to_string(prerequisite_type) <> " not read"
    Error(reason) -> reason
  }
}

// ------------------------------------------------------------------ the sweeps

/// One cell where the written rule and the server answer differently.
type Disagreement {
  Disagreement(item2_id: Int, cell: String, client: String, server: String)
}

/// How many disagreements a tally keeps to show.
const shown = 12

fn note(
  found found: List(Disagreement),
  disagreement disagreement: Disagreement,
) -> List(Disagreement) {
  use <- bool.guard(when: list.length(found) >= shown, return: found)
  list.append(found, [disagreement])
}

/// What a sweep of the slot rule counted, over the destinations of location 0.
type SlotTally {
  SlotTally(
    /// Cells compared.
    judged: Int,
    /// Compared cells the written rule fits.
    fitting: Int,
    disagreements: Int,
    first: List(Disagreement),
    /// Cells at the bank bag slots 21 to 30 whose answer rests on the unlocked bank slots.
    bank: Int,
    /// Fitting cells outside the slots 16 to 30, which the client answers 63 in combat.
    combat: Int,
    /// Cells at locations 8 and 9, indices 0 to 16.
    locations: Int,
  )
}

/// The destinations of location 0 a sweep tries: indices 0 to 16 and 21 to 30 with 4 bag slots
/// unlocked, the bag slots 17 to 20 with 0 to 4 unlocked.
/// The indices first..last, both included, in ascending order.
fn indices(first: Int, last: Int) -> List(Int) {
  int.range(from: last, to: first - 1, with: [], run: list.prepend)
}

fn one_if(condition: Bool) -> Int {
  use <- bool.guard(when: condition, return: 1)
  0
}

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

/// Whether the server's slot check refuses the item at the index with the bag slots unlocked
/// (31), or why it cannot answer.
type Asking =
  fn(Int, Int, Int) -> Result(Bool, String)

/// The server's slot check: `wearable_at` for the Engineer of the tests, out of combat.
fn server_slot(tables tables: table_store.Tables) -> Asking {
  fn(item2_id, index, bag_slots) {
    let item =
      store.HeldItem(
        item_guid: 1,
        item2_id: Item2Id(item2_id),
        location: 0,
        bag_index: index,
        stack_count: 1,
        words: store.ItemWords(
          random_stats: 0,
          charges: 0,
          item_flags: 0,
          expires_at_unix_ms: None,
        ),
      )
    case
      inventory.wearable_at(
        tables:,
        wearer: equip_requirement_support.engineer(),
        bag_slots:,
        item:,
        to: ItemPlace(location: 0, bag_index: index),
      )
    {
      Ok(Nil) | Error(inventory.Unread(..)) -> Ok(False)
      Error(inventory.Code(code:)) -> Ok(code == not_valid_for_slot)
      Error(inventory.Broken(inventory.NoItemRow(..))) ->
        Error("broken: no row")
      Error(inventory.Broken(inventory.EquipCheckBroken(error:, ..))) ->
        Error("broken: " <> equip_requirement.describe(error:))
    }
  }
}

fn slot_sweep(
  tables tables: table_store.Tables,
  rows rows: List(Item2),
  asking asking: Asking,
) -> SlotTally {
  let cells = destinations()
  let empty =
    SlotTally(
      judged: 0,
      fitting: 0,
      disagreements: 0,
      first: [],
      bank: 0,
      combat: 0,
      locations: 0,
    )
  list.fold(rows, empty, fn(tally, row) {
    let record = record(tables:, row:)
    let tally =
      list.fold(cells, tally, fn(tally, cell) {
        let #(index, bag_slots) = cell
        let client = slot_answer(record:, location: 0, index:, bag_slots:)
        case client {
          Unjudged(_) -> SlotTally(..tally, bank: tally.bank + 1)
          Fits | NotValidForSlot -> {
            let server = asking(record.item2_id, index, bag_slots)
            let agrees = server == Ok(client == NotValidForSlot)
            let fitting = client == Fits
            SlotTally(
              ..tally,
              judged: tally.judged + 1,
              fitting: tally.fitting + one_if(fitting),
              combat: tally.combat + one_if(fitting && index < 16),
              disagreements: tally.disagreements + one_if(!agrees),
              first: case agrees {
                True -> tally.first
                False ->
                  note(
                    found: tally.first,
                    disagreement: Disagreement(
                      item2_id: record.item2_id,
                      cell: "index "
                        <> int.to_string(index)
                        <> ", "
                        <> int.to_string(bag_slots)
                        <> " bag slots",
                      client: show_slot(client),
                      server: case server {
                        Ok(True) -> "refused 31"
                        Ok(False) -> "not refused 31"
                        Error(reason) -> reason
                      },
                    ),
                  )
              },
            )
          }
        }
      })
    let unnamed =
      list.count(
        list.flat_map([8, 9], fn(location) {
          list.map(indices(0, 16), fn(index) {
            slot_answer(record:, location:, index:, bag_slots: 4)
          })
        }),
        fn(slot) { slot == Unjudged(UnnamedLocation) },
      )
    SlotTally(..tally, locations: tally.locations + unnamed)
  })
}

/// What a sweep of the requirement rule counted.
type RequirementTally {
  RequirementTally(
    /// Rows the rule applies to: the joined flags hold 0x400 and the row is no proxy.
    rows: Int,
    /// Cells compared.
    judged: Int,
    disagreements: Int,
    first: List(Disagreement),
    /// Rows with a prerequisite, own or ItemSpecial's.
    prerequisite_rows: Int,
    /// Cells that reach the prerequisite check and so rest on the evaluator.
    prerequisite_cells: Int,
  )
}

/// The server's verdict for an item and a wearer, or why it has none.
type Asked =
  fn(Int, Wearer) -> Result(Verdict, String)

fn server_verdict(tables tables: table_store.Tables) -> Asked {
  fn(item2_id, wearer) {
    case
      equip_requirement.check(tables:, item2_id: Item2Id(item2_id), wearer:)
    {
      Ok(verdict) -> Ok(verdict)
      Error(error) ->
        Error("no verdict: " <> equip_requirement.describe(error:))
    }
  }
}

fn wearer_of(profile profile: Profile, level level: Int) -> Wearer {
  let engineer = equip_requirement_support.engineer()
  Wearer(
    ..engineer,
    faction_id: profile.faction,
    level:,
    player: Player(
      ..engineer.player,
      race_id: profile.race,
      class_id: profile.class,
      level:,
    ),
    item_proficiencies: profile.proficiencies,
  )
}

/// The profiles of the tables: each distinct (faction, race, class) of a CharacterCreation row
/// that is not costume-only, with its class's item proficiencies.
fn profiles(tables tables: table_store.Tables) -> List(Profile) {
  character_creation.all(tables)
  |> list.filter(fn(row) { !row.costume_only })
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
  tables tables: table_store.Tables,
  rows rows: List(Item2),
  profiles profiles: List(Profile),
  asked asked: Asked,
) -> RequirementTally {
  let empty =
    RequirementTally(
      rows: 0,
      judged: 0,
      disagreements: 0,
      first: [],
      prerequisite_rows: 0,
      prerequisite_cells: 0,
    )
  list.fold(rows, empty, fn(tally, row) {
    let record = record(tables:, row:)
    use <- bool.guard(when: !is_slotted(record), return: tally)
    let tally =
      RequirementTally(
        ..tally,
        rows: tally.rows + 1,
        prerequisite_rows: tally.prerequisite_rows + one_if(record.prerequisite),
      )
    list.fold(profiles, tally, fn(tally, profile) {
      list.fold([record.level - 1, record.level], tally, fn(tally, level) {
        let client = requirement_answer(record:, profile:, level:)
        case client {
          Withheld(_) ->
            RequirementTally(
              ..tally,
              prerequisite_cells: tally.prerequisite_cells + 1,
            )
          Passes | Code(_) -> {
            let server = asked(record.item2_id, wearer_of(profile:, level:))
            let agrees = case client, server {
              Passes, Ok(Wearable) -> True
              Code(code:), Ok(Refused(code: served)) -> code == served
              _, _ -> False
            }
            RequirementTally(
              ..tally,
              judged: tally.judged + 1,
              disagreements: tally.disagreements + one_if(!agrees),
              first: case agrees {
                True -> tally.first
                False ->
                  note(
                    found: tally.first,
                    disagreement: Disagreement(
                      item2_id: record.item2_id,
                      cell: "faction "
                        <> int.to_string(profile.faction)
                        <> " race "
                        <> int.to_string(profile.race)
                        <> " class "
                        <> int.to_string(profile.class)
                        <> " level "
                        <> int.to_string(level),
                      client: show_answer(client),
                      server: show_verdict(server),
                    ),
                  )
              },
            )
          }
        }
      })
    })
  })
}

/// Whether the record takes a slot at all: the joined flags hold 0x400 and the item is no proxy
/// (a proxy's joined flags are 0x10004, which do not).
fn is_slotted(record: Record) -> Bool {
  int.bitwise_and(record.joined_flags, slot_flag) != 0
}

// -------------------------------------------------------------------- the real run

/// The slot sweep of every Item2 row of the client's tables, read once for the run.
fn real_slot_sweep() -> SlotTally {
  database_support.once("equip_sweep_slot", fn() {
    let tables = client_tables.every_table()
    slot_sweep(tables:, rows: item2.all(tables), asking: server_slot(tables:))
  })
}

/// The requirement sweep of every Item2 row of the client's tables, read once for the run.
fn real_requirement_sweep() -> RequirementTally {
  database_support.once("equip_sweep_requirement", fn() {
    let tables = client_tables.every_table()
    requirement_sweep(
      tables:,
      rows: item2.all(tables),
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
}

pub fn the_written_requirement_rule_checks_race_class_faction_proficiency_level_in_the_clients_order_test() -> Nil {
  use <- owned_test.run(10_000)
  let dominion_human_engineer =
    Profile(faction: 166, race: 1, class: 2, proficiencies: 66)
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
  use <- owned_test.run(600_000)
  use <- unitest.tag("real_tables")
  use <- unitest.guard(client_tables.present())
  let found = real_slot_sweep()
  assert found.first == []
    as "the server and the client's slot rule agree at every destination of every row"
  assert found.disagreements == 0 as "no cell disagrees"
  assert #(found.judged, found.fitting) == #(3_387_562, 47_756)
    as "cells compared, and the cells among them where an item fits: 72,106 rows at 47 destinations less the bank bag slots the written rule cannot decide"
}

pub fn every_slotted_item_agrees_with_the_clients_requirement_rule_for_every_profile_test() -> Nil {
  use <- owned_test.run(600_000)
  use <- unitest.tag("real_tables")
  use <- unitest.guard(client_tables.present())
  let found = real_requirement_sweep()
  assert found.first == []
    as "the server and the client's requirement rule agree for every slotted row, profile and level"
  assert found.disagreements == 0 as "no cell disagrees"
  assert #(found.rows, found.judged) == #(46_533, 3_347_784)
    as "46,533 slotted rows at 36 profiles and two levels, less the cells that reach a prerequisite"
}

pub fn every_proxy_row_is_refused_a_slot_and_is_not_equippable_test() -> Nil {
  use <- owned_test.run(600_000)
  use <- unitest.tag("real_tables")
  use <- unitest.guard(client_tables.present())
  let tables = client_tables.every_table()
  let proxies = list.filter(item2.all(tables), is_deprecated)
  assert list.length(proxies) == 13_086
    as "13,086 of the 72,106 Item2 rows hold flags 0x4000"
  let asking = server_slot(tables:)
  let strays =
    list.filter(proxies, fn(row) {
      let record = record(tables:, row:)
      is_equippable(record)
      || is_bag(record)
      || !item_property.is_deprecated(tables:, item: Item2Id(row.id))
      || list.any(indices(0, 20), fn(index) {
        asking(row.id, index, 4) != Ok(True)
      })
    })
  assert list.map(strays, fn(row) { row.id }) == []
    as "a proxy is deprecated, not equippable and refused at every slot: its joined flags are 0x10004 and its slot flags 0 (FillItemInfo 0x1404445d0)"
}

pub fn every_bag_row_goes_only_to_a_bag_slot_and_no_other_item_does_test() -> Nil {
  use <- owned_test.run(600_000)
  use <- unitest.tag("real_tables")
  use <- unitest.guard(client_tables.present())
  let tables = client_tables.every_table()
  let rows = item2.all(tables)
  let #(bags, others) =
    list.partition(rows, fn(row) { is_bag(record(tables:, row:)) })
  assert list.length(bags) == 142 as "142 Item2 rows are bags"
  let found = slot_sweep(tables:, rows: bags, asking: server_slot(tables:))
  assert found.first == [] as "the server agrees with the client for every bag"
  assert found.judged > 0 as "bags were compared"
  let asking = server_slot(tables:)
  let accepted = fn(rows: List(Item2), indices: List(Int)) {
    list.filter(rows, fn(row) {
      list.any(indices, fn(index) { asking(row.id, index, 4) == Ok(False) })
    })
  }
  assert accepted(bags, indices(0, 16)) == []
    as "a bag fits no slot below 17 (0x1403b11b0: 0xd < index - 0x11 gives 31)"
  assert accepted(others, indices(17, 30)) == []
    as "no item that is not a bag fits a slot from 17 to 30: none holds those bits"
}

pub fn a_row_that_requires_a_faction_is_refused_to_the_other_faction_test() -> Nil {
  use <- owned_test.run(10_000)
  // No Item2 row of the client requires a faction (faction2IdRequired is 0 in every row), so
  // the chest piece 50770 is edited to require faction 167.
  use tables <- fixture_tables.changed(
    table: "Item2",
    id: fixture_tables.root(table: "Item2", id: 50_770),
    with: [#("faction2IdRequired", Integer(167))],
  )
  let assert Ok(row) = item2.get(tables:, id: Item2Id(50_770))
  let all = profiles(tables:)
  let found =
    requirement_sweep(
      tables:,
      rows: [row],
      profiles: all,
      asked: server_verdict(tables:),
    )
  assert found.first == [] as "the server and the written rule agree"
  assert list.length(all) == 36 as "the tables hold the 36 profiles"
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
  use <- owned_test.run(600_000)
  use <- unitest.tag("real_tables")
  use <- unitest.guard(client_tables.present())
  let tables = client_tables.every_table()
  let all = profiles(tables:)
  let rows = item2.all(tables)
  let race_rows = list.filter(rows, fn(row) { row.race_required != 0 })
  let class_masks =
    list.map(rows, fn(row) { row.class_required })
    |> list.filter(fn(mask) { mask != 0 })
    |> list.unique
  let class_rows =
    list.filter_map(class_masks, fn(mask) {
      list.find(rows, fn(row) { row.class_required == mask })
    })
  assert #(list.length(race_rows), list.length(class_masks)) == #(9, 15)
    as "the rows with a race mask, and the distinct class masks, in the client's Item2"
  let asked = server_verdict(tables:)
  let wrong =
    list.flat_map(list.append(race_rows, class_rows), fn(row) {
      let record = record(tables:, row:)
      list.filter_map(all, fn(profile) {
        let expected = case requirement_answer(record:, profile:, level: 50) {
          Code(code: 39) -> Some(39)
          Code(code: 40) -> Some(40)
          _ -> None
        }
        let given = case asked(row.id, wearer_of(profile:, level: 50)) {
          Ok(Refused(code: 39)) -> Some(39)
          Ok(Refused(code: 40)) -> Some(40)
          _ -> None
        }
        case expected == given {
          True -> Error(Nil)
          False -> Ok(#(row.id, profile))
        }
      })
    })
  assert wrong == []
    as "a player outside a row's race or class mask is refused 39 or 40, and a player inside is not"
}

pub fn the_sweep_counts_every_cell_it_does_not_judge_and_names_why_test() -> Nil {
  use <- owned_test.run(600_000)
  use <- unitest.tag("real_tables")
  use <- unitest.guard(client_tables.present())
  let tables = client_tables.every_table()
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
  let proxies = list.count(rows, is_deprecated)
  assert #(
      requirement.prerequisite_rows,
      requirement.prerequisite_cells,
      slot.bank,
      slot.combat,
      slot.locations,
      out_of_range,
      missing_special,
      proxies,
    )
    == #(41, 2592, 1420, 39_944, 2_451_604, 0, 0, 13_086)
    as "not judged: slotted rows with a prerequisite and the cells that reach it (the evaluator, state); bank bag slot cells (the unlocked bank slots, state); fitting cells outside slots 16 to 30 (63 in combat); cells at locations 8 and 9 (no names); rows with supportPowerPercentage outside -1..1 and with no ItemSpecial row (FillItemInfo returns 0x80004005, none); proxies, built from a source row FUN_140444550 may refuse"
}

pub fn the_sweep_fails_when_the_server_rule_is_changed_on_one_row_test() -> Nil {
  use <- owned_test.run(10_000)
  let tables = fixture_tables.shared()
  let rows = item2.all(tables)
  let chest_piece = 50_770
  let real_slot = server_slot(tables:)
  let slot_found =
    slot_sweep(tables:, rows:, asking: fn(item2_id, index, bag_slots) {
      case item2_id == chest_piece && index == 0 {
        True -> Ok(True)
        False -> real_slot(item2_id, index, bag_slots)
      }
    })
  assert slot_found.disagreements == 1 as "one slot cell was changed"
  assert slot_found.first
    == [
      Disagreement(
        item2_id: chest_piece,
        cell: "index 0, 4 bag slots",
        client: "fits",
        server: "refused 31",
      ),
    ]
    as "the sweep names the changed cell"
  let real_verdict = server_verdict(tables:)
  let requirement_found =
    requirement_sweep(
      tables:,
      rows:,
      profiles: profiles(tables:),
      asked: fn(item2_id, wearer) {
        case item2_id == chest_piece && wearer.player.race_id == 1 {
          True -> Ok(Refused(code: 42))
          False -> real_verdict(item2_id, wearer)
        }
      },
    )
  assert requirement_found.disagreements > 0
    as "a verdict changed on one row is found"
  assert list.all(requirement_found.first, fn(found) {
    found.item2_id == chest_piece
  })
    as "only the changed row disagrees"
  let real_found =
    requirement_sweep(
      tables:,
      rows:,
      profiles: profiles(tables:),
      asked: real_verdict,
    )
  assert real_found.disagreements == 0
    as "the unchanged server agrees on the same rows"
}

pub fn a_row_whose_source_has_the_no_level_flag_is_worn_from_level_one_test() -> Nil {
  use <- owned_test.run(10_000)
  // FillItemInfo 0x1404445d0 gives the record level 1 when the row's flags hold bit 0 or its
  // requiredLevel is 0. The chest piece 50770 needs level 3; it is edited to hold bit 0 in one
  // case and requiredLevel 0 in the other.
  let assert Ok(original) =
    item2.get(tables: fixture_tables.shared(), id: Item2Id(50_770))
  let worn_from_level_one = fn(tables) {
    let assert Ok(row) = item2.get(tables:, id: Item2Id(50_770))
    assert record(tables:, row:).level == 1 as "the written rule gives level 1"
    let engineer = Profile(faction: 166, race: 1, class: 2, proficiencies: 66)
    let found =
      requirement_sweep(
        tables:,
        rows: [row],
        profiles: [engineer],
        asked: server_verdict(tables:),
      )
    assert found.first == [] as "the server agrees at levels 0 and 1"
    assert #(found.rows, found.judged) == #(1, 2) as "both levels are compared"
    assert server_verdict(tables:)(
        50_770,
        wearer_of(profile: engineer, level: 1),
      )
      == Ok(Wearable)
      as "a level 1 character wears it"
    assert server_verdict(tables:)(
        50_770,
        wearer_of(profile: engineer, level: 0),
      )
      == Ok(Refused(code: 42))
      as "a level 0 character does not"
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
