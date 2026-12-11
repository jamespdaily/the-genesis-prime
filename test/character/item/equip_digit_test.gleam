//// The server's answer for one item id, in the alphabet of the add-on's equip string, against
//// the client's two functions the add-on's Item:IsEquippable and Item:CanEquip call. Expected
//// values come from these places.
//// - `0x140417f60` (IsEquippable): the item's joined flags hold 0x400 and its equipped slot flags
////   (record word 0x180) are non-zero. `0x140417fc0` (CanEquip): IsEquippable and the requirement
////   check `0x1403b4710` passes. The digit is 2 * IsEquippable + CanEquip, so 3 is wearable, 2 is
////   equippable and refused, and 0 is not equippable.
//// - `0x1403b4710` (CheckEquipRequirements), in its order: race 39, class 40, faction 132,
////   prerequisite 144, proficiency 41, level 42. Every row here is judged at the wearer by the
////   first of these its columns fail.
//// - `FillItemInfo 0x1404445d0`: a proxy (Item2.flags 0x4000) has the joined flags 0x10004 and
////   slot flags 0, so it is not equippable whatever the requirement check says.
//// - `Item.GetDataFromId` (0x140416000) is nil for an id with no Item2 row, which the add-on
////   writes as `x`.
//// - A prerequisite of the item that the server does not read gives `?`, which the add-on never
////   writes: id 74914's prerequisite is of a type the server does not evaluate.
//// Rows are taken from the client's tables at test time by their columns, never by a count
//// made earlier, so the test names the property and not a row that may move.

import character/item/equip_requirement_support
import genesis_prime/character/item/equip_requirement.{
  type Wearer, Wearable, Wearer,
}
import genesis_prime/data/table/class
import genesis_prime/data/table/id.{Item2Id}
import genesis_prime/data/table/item2.{type Item2}
import genesis_prime/data/table/loader/store as table_store
import genesis_prime/shared/item/item_property
import genesis_prime/shared/quest/prerequisite.{Player}
import genesis_prime/shared/spell/class_resource
import gleam/int
import gleam/list
import gleam/string
import simplifile
import support/client_tables
import support/fixture_tables
import support/planted_table.{Integer}
import tools/equip_digit
import tools/equip_string.{Profile}
import tools/owned_test
import unitest

/// Every item proficiency bit set: a row's proficiency check passes for the wearer.
const every_proficiency = 0x7fffffff

/// Item2.flags 0x4000: a proxy row.
const proxy_flag = 0x4000

/// Item2.flags bit 0: the row's required level is not read.
const no_level_flag = 1

/// The Engineer of the tests (faction 166, race 1, class 2) at the level, holding every item
/// proficiency, so that the row's proficiency never refuses it.
fn engineer_at(level level: Int) -> Wearer {
  let engineer = equip_requirement_support.engineer()
  Wearer(
    ..engineer,
    level:,
    player: Player(..engineer.player, level:),
    item_proficiencies: every_proficiency,
  )
}

fn digit(
  tables tables: table_store.Tables,
  id id: Int,
  wearer wearer: Wearer,
) -> String {
  equip_digit.digit_of(tables:, item2_id: id, wearer:)
}

/// Whether the row takes an equipped slot (`IsEquippable`): slotted, with slot flags.
fn equippable(tables tables: table_store.Tables, row row: Item2) -> Bool {
  item_property.is_slotted(tables:, item2_id: row.id) == Ok(True)
  && item_property.equipped_slot_flags(tables:, item2_id: row.id) != Ok(0)
}

/// Whether the row asks the wearer nothing but, at most, its level and a proficiency: no race,
/// class or faction, no prerequisite of its own or its special's.
fn asks_only_level(tables tables: table_store.Tables, row row: Item2) -> Bool {
  row.race_required == 0
  && row.class_required == 0
  && row.faction2_id_required == 0
  && row.prerequisite_id == 0
  && row.item_special_id00 == 0
  && equippable(tables:, row:)
}

fn first_row(
  tables tables: table_store.Tables,
  where where: fn(Item2) -> Bool,
  because because: String,
) -> Item2 {
  let assert Ok(row) = list.find(item2.all(tables), where)
    as { "the client's tables hold no row that " <> because }
  row
}

pub fn the_server_digit_of_a_slotted_row_test() -> Nil {
  use <- owned_test.run(60_000)
  use <- unitest.tag("real_tables")
  use <- unitest.guard(client_tables.present())
  let tables = client_tables.shared()
  // A row with no requirement: 3 at any level.
  let plain =
    first_row(tables:, because: "needs only level 1", where: fn(row) {
      asks_only_level(tables:, row:) && row.required_level == 0
    })
  assert digit(tables:, id: plain.id, wearer: engineer_at(level: 1)) == "3"
    as "an equippable row the wearer meets in every check is 3"
  // The level check (42) is last: one level below the row's gives 2, its level gives 3.
  let leveled =
    first_row(tables:, because: "needs a level above 1", where: fn(row) {
      asks_only_level(tables:, row:)
      && row.required_level > 1
      && int.bitwise_and(row.flags, no_level_flag) == 0
    })
  assert [
      digit(
        tables:,
        id: leveled.id,
        wearer: engineer_at(level: leveled.required_level - 1),
      ),
      digit(
        tables:,
        id: leveled.id,
        wearer: engineer_at(level: leveled.required_level),
      ),
    ]
    == ["2", "3"]
    as "a level below the row's is refused with 42, so 2; the row's level wears it, so 3"
  // The class check (40): the Engineer is class 2, bit 1 of the mask.
  let outside_class =
    first_row(
      tables:,
      because: "is for classes that are not the Engineer",
      where: fn(row) {
        row.class_required != 0
        && int.bitwise_and(row.class_required, 2) == 0
        && row.race_required == 0
        && row.faction2_id_required == 0
        && row.prerequisite_id == 0
        && row.item_special_id00 == 0
        && equippable(tables:, row:)
      },
    )
  assert digit(tables:, id: outside_class.id, wearer: engineer_at(level: 100))
    == "2"
    as "a class mask without the Engineer's bit is refused with 40, so 2"
  let for_class =
    first_row(tables:, because: "is for the Engineer", where: fn(row) {
      int.bitwise_and(row.class_required, 2) != 0
      && row.race_required == 0
      && row.faction2_id_required == 0
      && row.prerequisite_id == 0
      && row.item_special_id00 == 0
      && equippable(tables:, row:)
    })
  assert digit(tables:, id: for_class.id, wearer: engineer_at(level: 100))
    == "3"
    as "a class mask with the Engineer's bit is wearable at a level that meets the row, so 3"
  // The proficiency check (41): the category's mask must share a bit with the wearer's.
  let needing_proficiency =
    first_row(tables:, because: "needs a proficiency", where: fn(row) {
      asks_only_level(tables:, row:)
      && {
        let assert Ok(required) =
          item_property.equip_requirements(tables:, item2_id: row.id)
          as "every Item2 row has its category"
        required.proficiency_mask != 0
      }
    })
  let without = Wearer(..engineer_at(level: 100), item_proficiencies: 0)
  assert digit(tables:, id: needing_proficiency.id, wearer: without) == "2"
    as "a wearer with no proficiency bit is refused with 41, so 2"
  assert digit(
      tables:,
      id: needing_proficiency.id,
      wearer: engineer_at(level: 100),
    )
    == "3"
    as "a wearer with every proficiency bit meets the row, so 3"
  the_faction_row()
}

fn the_faction_row() -> Nil {
  // No Item2 row of the client requires a faction (`equip_sweep_test` counts them), so the chest
  // piece 50770 is edited to require a faction, as that test edits it.
  let id = fixture_tables.root(table: "Item2", id: 50_770)
  use exile <- fixture_tables.changed(table: "Item2", id:, with: [
    #("faction2IdRequired", Integer(167)),
  ])
  assert digit(tables: exile, id:, wearer: engineer_at(level: 50)) == "2"
    as "the Engineer is Dominion (166), so a row for faction 167 is refused with 132: 2"
  use dominion <- fixture_tables.changed(table: "Item2", id:, with: [
    #("faction2IdRequired", Integer(166)),
  ])
  assert digit(tables: dominion, id:, wearer: engineer_at(level: 50)) == "3"
    as "a row for the wearer's own faction is wearable: 3"
}

pub fn a_proxy_row_has_digit_0_test() -> Nil {
  use <- owned_test.run(120_000)
  use <- unitest.tag("real_tables")
  use <- unitest.guard(client_tables.present())
  let tables = client_tables.shared()
  let wearer = engineer_at(level: 100)
  let proxies =
    list.filter(item2.all(tables), fn(row) {
      int.bitwise_and(row.flags, proxy_flag) != 0
    })
  assert list.length(proxies) == 13_086
    as "13,086 of the 72,106 Item2 rows hold flags 0x4000"
  let wearable_proxies =
    list.filter(proxies, fn(row) {
      equip_requirement.check(tables:, item2_id: Item2Id(row.id), wearer:)
      == Ok(Wearable)
    })
  assert wearable_proxies != []
    as "some proxy rows pass every check of 0x1403b4710, so only the slot says 0"
  assert list.filter(wearable_proxies, fn(row) {
      digit(tables:, id: row.id, wearer:) != "0"
    })
    == []
    as "a proxy has joined flags 0x10004 and slot flags 0 (FillItemInfo 0x1404445d0), so IsEquippable is false and the digit 0 though the requirement check says Wearable"
}

pub fn a_slotted_row_with_no_slot_flags_has_digit_0_test() -> Nil {
  use <- owned_test.run(120_000)
  use <- unitest.tag("real_tables")
  use <- unitest.guard(client_tables.present())
  let tables = client_tables.shared()
  let wearer = engineer_at(level: 100)
  let bare =
    list.filter(item2.all(tables), fn(row) {
      item_property.is_slotted(tables:, item2_id: row.id) == Ok(True)
      && item_property.equipped_slot_flags(tables:, item2_id: row.id) == Ok(0)
    })
  assert list.length(bare) == 55
    as "55 slotted rows have slot flags 0, for example 7245"
  assert list.any(bare, fn(row) { row.id == 7245 }) as "7245 is one of them"
  assert list.filter(bare, fn(row) {
      digit(tables:, id: row.id, wearer:) != "0"
    })
    == []
    as "IsEquippable (0x140417f60) needs slot flags other than 0, so a slotted row without them is 0"
}

pub fn an_id_with_no_row_has_digit_x_test() -> Nil {
  use <- owned_test.run(60_000)
  use <- unitest.tag("real_tables")
  use <- unitest.guard(client_tables.present())
  let tables = client_tables.shared()
  let wearer = engineer_at(level: 100)
  let last =
    list.fold(item2.all(tables), 0, fn(last, row) { int.max(last, row.id) })
  assert last == 93_022 as "the last Item2 id is 93,022"
  let without_row =
    int.range(from: last, to: 0, with: [], run: list.prepend)
    |> list.filter(fn(id) { item2.get(tables, Item2Id(id)) == Error(Nil) })
  assert without_row != [] as "some ids below the last have no row"
  assert list.filter(without_row, fn(id) { digit(tables:, id:, wearer:) != "x" })
    == []
    as "Item.GetDataFromId is nil for an id with no row (0x140416000): x"
  assert digit(tables:, id: last + 1, wearer:) == "x"
    as "an id above the last row has none"
  assert digit(tables:, id: 0, wearer:) == "x" as "id 0 has no row"
}

pub fn a_prerequisite_row_has_digit_unread_test() -> Nil {
  use <- owned_test.run(60_000)
  use <- unitest.tag("real_tables")
  use <- unitest.guard(client_tables.present())
  let tables = client_tables.shared()
  // Item 74914 requires class 3 (class mask 4) and level 1, then prerequisite 39260.
  let esper =
    equip_requirement_support.of_class(engineer_at(level: 100), class_id: 3)
  assert digit(tables:, id: 74_914, wearer: esper) == "?"
    as "item 74914's prerequisite is of a type the server does not read: the client would decide it, the server cannot"
}

/// The text of a source file, which must read.
fn source(path path: String) -> String {
  let assert Ok(text) = simplifile.read(path)
    as { "the source file reads: " <> path }
  text
}

/// The `src` files that build an `equip_requirement.Wearer` by name.
fn builders_of_a_wearer() -> List(String) {
  let assert Ok(names) = simplifile.get_files("src") as "the src folder lists"
  list.filter(names, fn(name) {
    string.ends_with(name, ".gleam")
    && string.contains(source(path: name), "Wearer(")
  })
  |> list.sort(string.compare)
}

pub fn one_builder_makes_every_wearer_test() -> Nil {
  use <- owned_test.run(60_000)
  // The connection's equip check, the quest turn-in's reward choice and the session's
  // comparison each read a wearer, and each must be the one `wearer.of` builds: the equip
  // verdict compares the client with the server's rule only when that rule is the connection's.
  assert builders_of_a_wearer()
    == [
      "src/genesis_prime/character/item/equip_requirement.gleam",
      "src/genesis_prime/character/item/wearer.gleam",
    ]
    as "only the type's own module and the shared builder write `Wearer(`"
  assert string.contains(
    source(path: "src/genesis_prime/character/character_rule.gleam"),
    "wearer.of(",
  )
    as "the connection's equip check and its turn-in take their wearer from the shared builder"
  assert !string.contains(
    source(path: "src/genesis_prime/character/quest/quest_turn_in.gleam"),
    "item_proficiencies",
  )
    as "the turn-in takes the connection's wearer and has no proficiency parameter of its own"
  assert string.contains(
    source(path: "dev/tools/equip_string.gleam"),
    "wearer.of(",
  )
    as "the session's comparison takes its wearer from the shared builder"
}

pub fn a_profile_defines_its_character_test() -> Nil {
  use <- owned_test.run(60_000)
  use <- unitest.tag("real_tables")
  use <- unitest.guard(client_tables.present())
  let tables = client_tables.shared()
  let assert Ok(engineer) =
    equip_string.wearer_of(
      tables:,
      profile: Profile(faction_id: 166, class_id: 2, level: 30),
    )
  assert engineer.item_proficiencies == 66
    as "the Engineer's Class.startingItemProficiencies are 66 (bits 2 and 64)"
  let classes = class_resource.playable_class_ids()
  assert classes != [] as "the tables hold playable classes"
  list.each(classes, fn(class_id) {
    list.each([166, 167], fn(faction_id) {
      let profile = Profile(faction_id:, class_id:, level: 30)
      let assert Ok(wearer) = equip_string.wearer_of(tables:, profile:)
      let assert Ok(row) = class.get(tables:, id: id.ClassId(class_id))
      assert #(
          wearer.faction_id,
          wearer.level,
          wearer.player.level,
          wearer.player.race_id,
          wearer.player.class_id,
          wearer.player.path,
          wearer.player.gender,
        )
        == #(faction_id, 30, 30, 1, class_id, 0, 0)
        as "the profile gives faction, class and level; race Human (1), path 0 and gender 0 are pinned"
      assert wearer.item_proficiencies == row.starting_item_proficiencies
        as "the proficiencies are the class's own"
      assert wearer.checker.items == [] as "the pinned character holds no items"
    })
  })
  assert equip_string.wearer_of(
      tables:,
      profile: Profile(faction_id: 166, class_id: 99, level: 30),
    )
    == Error(equip_string.UnknownClass(class_id: 99))
    as "a class the Class table lacks has no wearer"
}
