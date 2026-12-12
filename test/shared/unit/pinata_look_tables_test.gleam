//// The load of the pickup looks (`genesis_prime/shared/unit/pinata_look`) over the client's
//// LootPinataInfo, Creature2, Creature2DisplayGroupEntry and Creature2DisplayInfo tables.
//// Expected values come from these places.
//// - CLAUDE.md: a table row the server reads and the client holds is required, so a load that
////   lacks one fails with its name.
//// - The client's chooser 0x1403da850 names the default creature 17512 and the cash creatures
////   19830, 19828, 19829 and 19831 itself; LootPinataInfo rows 1, 2, 16, 17 and 18 name the
////   same creatures. A pickup unit with no display is the crash the step fixes (the toss
////   0x14045f080 reads the icon model with no null check), so a chest creature with no display
////   fails the load.
//// - Creature2 29195 (group 28712) is the chest creature of Item2 7439, and its display is 26493.
//// The check over the real tables skips where `GENESIS_NO_CLIENT=1`.

import genesis_prime/data/table/creature2
import genesis_prime/data/table/creature2_display_group_entry
import genesis_prime/data/table/creature2_display_info
import genesis_prime/data/table/id.{Creature2Id}
import genesis_prime/data/table/loader/store
import genesis_prime/data/table/loot_pinata_info
import genesis_prime/shared/unit/pinata_look
import gleam/list
import gleam/result
import gleam/string
import support/client_tables
import support/fixture_tables
import support/pinata_support
import tools/owned_test
import unitest

pub fn the_load_fails_when_a_chest_creature_has_no_creature2_row_test() -> Nil {
  use <- owned_test.run(60_000)
  let assert Ok(without) =
    fixture_tables.remove(
      rows: fixture_tables.rows(),
      table: "Creature2",
      id: 29_195,
    )
    as "the fixture holds Creature2 29195, the chest creature of Item2 7439"
  let assert Error(store.RowMissing(
    from_table: "LootPinataInfo",
    column: "creature2IdChest",
    to_table: "Creature2",
    id: 29_195,
  )) = fixture_tables.load(rows: without)
    as "CLAUDE.md: a row the server reads is required; LootPinataInfo row 82 names Creature2 29195"
  Nil
}

pub fn the_load_fails_when_a_chest_creature_has_no_display_group_entry_or_display_info_row_test() -> Nil {
  use <- owned_test.run(60_000)
  let tables = fixture_tables.shared()
  let assert Ok(creature) = creature2.get(tables:, id: Creature2Id(29_195))
    as "the fixture holds Creature2 29195"
  // Every entry of the creature's group is gone: the group gives no display.
  let entries =
    creature2_display_group_entry.all(tables)
    |> list.filter(fn(entry) {
      entry.creature2_display_group_id == creature.creature2_display_group_id
    })
  assert entries != [] as "the creature's group has entries in the fixture"
  let assert Ok(without_entries) =
    list.try_fold(entries, fixture_tables.rows(), fn(rows, entry) {
      fixture_tables.remove(
        rows:,
        table: "Creature2DisplayGroupEntry",
        id: entry.id,
      )
    })
    as "the fixture holds the entries"
  let assert Error(store.DerivationFailed(name: "PinataLooks", reason:)) =
    fixture_tables.load(rows: without_entries)
    as "a chest creature with no display would be sent as display 0, which crashes the client"
  assert string.contains(reason, "29195")
    as "the load's message names the creature"
  // The first entry's DisplayInfo row is gone: the display names no model.
  let assert Ok(without_info) =
    fixture_tables.remove(
      rows: fixture_tables.rows(),
      table: "Creature2DisplayInfo",
      id: 26_493,
    )
    as "the fixture holds Creature2DisplayInfo 26493, the display of Creature2 29195"
  let assert Error(store.DerivationFailed(name: "PinataLooks", reason:)) =
    fixture_tables.load(rows: without_info)
    as "a display with no Creature2DisplayInfo row names no model"
  assert string.contains(reason, "26493")
    as "the load's message names the display"
  Nil
}

pub fn the_load_fails_when_the_default_creature_or_a_cash_creature_is_missing_test() -> Nil {
  use <- owned_test.run(60_000)
  // The chooser's default is the constant 17512 (0x1403da850), not a row of the table, so the
  // default row goes together with its creature (a creature a row names is required).
  let assert Ok(no_default_row) =
    fixture_tables.remove(
      rows: fixture_tables.rows(),
      table: "LootPinataInfo",
      id: 1,
    )
    as "the fixture holds LootPinataInfo row 1, the default's"
  let assert Ok(no_default) =
    fixture_tables.remove(rows: no_default_row, table: "Creature2", id: 17_512)
    as "the fixture holds Creature2 17512"
  let assert Error(store.DerivationFailed(name: "PinataLooks", reason:)) =
    fixture_tables.load(rows: no_default)
    as "an item no row names would have no creature to be sent with"
  assert string.contains(reason, "17512")
    as "the load's message names the default creature"
  // The cash creature of the second step, 19828 (LootPinataInfo row 16), the same way.
  let assert Ok(no_cash_row) =
    fixture_tables.remove(
      rows: fixture_tables.rows(),
      table: "LootPinataInfo",
      id: 16,
    )
    as "the fixture holds LootPinataInfo row 16, the cash step's"
  let assert Ok(no_cash) =
    fixture_tables.remove(rows: no_cash_row, table: "Creature2", id: 19_828)
    as "the fixture holds Creature2 19828"
  let assert Error(store.DerivationFailed(name: "PinataLooks", reason:)) =
    fixture_tables.load(rows: no_cash)
    as "an amount of cash of 100 or more would have no creature to be sent with"
  assert string.contains(reason, "19828")
    as "the load's message names the cash creature"
  Nil
}

pub fn every_chest_creature_of_the_client_tables_has_a_display_with_an_asset_path_test() -> Nil {
  use <- owned_test.run(600_000)
  use <- unitest.guard(client_tables.present())
  let tables = client_tables.every_table()
  let creatures =
    loot_pinata_info.all(tables)
    |> list.map(fn(row) { row.creature2_id_chest })
    |> list.append([17_512, 19_830, 19_828, 19_829, 19_831])
    |> list.unique
  assert list.length(creatures) == 119
    as "LootPinataInfo names 119 chest creatures, and the five fixed ones are among them"
  let entry_counts =
    list.map(creatures, fn(creature_id) {
      let assert Ok(creature) =
        creature2.get(tables:, id: Creature2Id(creature_id))
        as "the tables hold the chest creature"
      list.count(creature2_display_group_entry.all(tables), fn(entry) {
        entry.creature2_display_group_id == creature.creature2_display_group_id
      })
    })
  assert list.count(entry_counts, fn(count) { count == 1 }) == 117
    as "117 chest creatures have one display entry"
  assert list.count(entry_counts, fn(count) { count == 6 }) == 2
    as "2 chest creatures (58320 and 65527) have six display entries"
  list.each(creatures, fn(creature_id) {
    let assert Ok(look) = pinata_look.look_of_creature(tables:, creature_id:)
      as { "Creature2 " <> string.inspect(creature_id) <> " has a look" }
    assert look.creature_id == creature_id
    assert look.display_info_id
      == pinata_support.first_display(tables:, creature_id:)
      as "the first entry of the creature's group by id"
    let assert Ok(display) =
      creature2_display_info.get(
        tables:,
        id: id.Creature2DisplayInfoId(look.display_info_id),
      )
      as "the display has a Creature2DisplayInfo row"
    assert display.asset_path != ""
      as "the display's row names the model the client loads (a chest the client cannot draw crashes it)"
    assert creature2.get(tables:, id: Creature2Id(creature_id)) |> result.is_ok
  })
}
