//// The tables the server loads at its start (`genesis_prime/root/table_loader/
//// server_table`). Expected values are these.
//// - The list: `server_table.entries()` is the list, with its doc comment saying what reads each
////   table; each table of it has a committed fixture file.
//// - The load: one file for each table of the list and no other is read, the
////   rows the rules follow are required, and a missing row fails the load. The
////   load runs in a fresh node, since it is under the server's own key, which
////   a load in the test node would take from the tests that hold it.

import genesis_prime/data/message/item_visual.{ItemVisual}
import genesis_prime/data/table/customization_parameter
import genesis_prime/data/table/customization_parameter_map
import genesis_prime/data/table/id.{CharacterCustomizationLabelId, RaceId}
import genesis_prime/data/table/loader/store as table_store
import genesis_prime/platform/store/store.{LookEntry}
import genesis_prime/root/table_loader/server_table
import genesis_prime/shared/item/appearance
import gleam/list
import gleam/result
import gleam/string
import simplifile
import support/fixture_tables
import support/fresh_node
import support/planted_table
import tools/owned_test
import unitest

pub fn every_server_table_entry_has_a_fixture_file_without_a_literal_list_test() -> Nil {
  use <- owned_test.run(5000)
  use <- unitest.tag("registry")
  let assert Ok(present) = simplifile.read_directory(fixture_tables.folder)
    as "the fixture's folder is readable"
  list.each(server_table.entries(), fn(entry) {
    let file = table_store.schema(entry).file
    assert list.contains(present, file <> ".tsv")
      as {
        file
        <> ": the committed fixture holds a file for each table the server loads"
      }
  })
}

/// Runs a function of this module in a fresh node, which must return.
fn in_a_fresh_node(function: String) -> Nil {
  fresh_node.must_return(
    module: "root@table_loader@server_table_test",
    function:,
  )
}

/// Loads a folder of the committed fixture files of the server's tables, with
/// the server's own load, and reads the appearance index the load built.
pub fn fixture_load() -> Nil {
  use folder <- planted_table.in_folder(fixture_tables.server_files())
  let assert Ok(tables) = server_table.load(from: folder)
    as "a folder with a file for each of the server's tables and no other loads"
  let visuals =
    appearance.body_visuals(
      index: appearance.index(tables:),
      race_id: RaceId(1),
      sex: 0,
      faction_id: 167,
      look: [
        LookEntry(label: CharacterCustomizationLabelId(2), value: 1),
        LookEntry(label: CharacterCustomizationLabelId(22), value: 1),
      ],
    )
  assert visuals
    == [ItemVisual(slot: 25, display_id: 135, item_color_set_id: 0, dye: 0)]
    as "CharacterCustomization row 2 (race 1, gender 0, slot 25, display 135, labels 22 = 1 and 2 = 1; label 22 is faction 167's): an Exile human male shows display 135 in slot 25, from the index the load built"
}

pub fn the_server_load_reads_the_committed_fixture_files_test() -> Nil {
  use <- owned_test.run(60_000)
  in_a_fresh_node("fixture_load")
}

/// Loads the committed fixture files of the server's tables but for
/// CustomizationParameter's.
pub fn load_without_the_parameter_file() -> Nil {
  let files =
    list.filter(fixture_tables.server_files(), fn(file) {
      file.0 != customization_parameter.schema.file
    })
  use folder <- planted_table.in_folder(files)
  assert server_table.load(from: folder)
    == Error(table_store.TableFileUnreadable(
      file: "CustomizationParameter",
      reason: simplifile.Enoent,
    ))
    as "the server's load fails on a folder without a file of its list, naming the file"
}

pub fn a_folder_without_the_customization_parameter_file_is_refused_naming_it_test() -> Nil {
  use <- owned_test.run(60_000)
  in_a_fresh_node("load_without_the_parameter_file")
}

pub fn the_servers_load_refuses_a_map_naming_a_missing_parameter_row_test() -> Nil {
  use <- owned_test.run(60_000)
  let assert Ok([_, _, _, _, planted_table.Integer(parameter_id), ..]) =
    list.first(fixture_tables.committed_rows(customization_parameter_map.schema))
    as "a committed CustomizationParameterMap row holds customizationParameterId fifth"
  let files =
    list.key_set(
      fixture_tables.server_files(),
      customization_parameter.schema.file,
      planted_table.file(
        customization_parameter.schema,
        planted_table.without(
          rows: fixture_tables.committed_rows(customization_parameter.schema),
          ids: [parameter_id],
        ),
      ).1,
    )
  use folder <- planted_table.in_folder(files)
  assert server_table.read(from: folder)
    == Error(table_store.RowMissing(
      from_table: "CustomizationParameterMap",
      column: "customizationParameterId",
      to_table: "CustomizationParameter",
      id: parameter_id,
    ))
    as "the server's load fails on a CustomizationParameterMap row that names a CustomizationParameter row the table lacks, naming it"
}

pub fn a_load_without_a_type_2_rotation_content_row_fails_the_load_naming_the_table_test() -> Nil {
  use <- owned_test.run(60_000)
  // The client's RewardRotationContent rows 41 to 44 are `contentTypeEnum` 2, the type the
  // quest reward window asks for (`opcode.0x7cc`), and no other row is. Without them the server
  // has no content to list a rotation under.
  let assert Ok(without) =
    list.try_fold([41, 42, 43, 44], fixture_tables.rows(), fn(rows, id) {
      fixture_tables.remove(rows:, table: "RewardRotationContent", id:)
    })
    |> result.map_error(fixture_tables.describe)
    as "the fixture holds the RewardRotationContent rows 41 to 44"
  let assert Error(table_store.DerivationFailed(name:, reason:)) =
    fixture_tables.load(rows: without)
    as "a load with no type 2 rotation content fails in the derivation that reads it"
  assert name == "RotationContents"
    as "the failed derivation is the one that reads the rotation contents"
  assert string.contains(reason, "RewardRotationContent")
    as { "the reason names the table, it is: " <> reason }
  assert string.contains(reason, "contentTypeEnum 2")
    as { "the reason names the type, it is: " <> reason }
}
