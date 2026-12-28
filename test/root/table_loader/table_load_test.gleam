//// Loading the client's game tables. The real-client tests read the extracted
//// files and are skipped where `GENESIS_NO_CLIENT=1`; the planted tests write
//// small `.tbl` files laid out as the fact file's `game_table.file` says and
//// run everywhere.
////
//// Expected values and their sources:
//// - the client has 384 game tables, 2,116,954 records in all, each file's
////   record count in its header at 0x30, lookup count at 0x48 and lookup
////   offset at 0x50 (counted from 0x60): `game_tables.ClientData`,
////   `game_table.file`.
//// - a lookup holds, for each id from 0, the row index of the record with that
////   id or 0xFFFFFFFF, and the lookup entry of every row equals its index
////   (`game_table.file`: "lookup[ID] equals the row index for every row"); the
////   client rejects an entry at or past the record count when a record is
////   fetched (0x1407c1115 `cmp edx, [r8 + 0x30]`).
//// - every string field points past the records into the string data, at
////   UTF-16 text ending in a zero character (`game_table.file`, parsing all
////   384 files).
//// - a type-11 column holds 0 or 1 in every file (`game_table.column_type`).
//// - the client loads a file only when its table name, record size, column
////   count and every column's name and type equal the schema's, and otherwise
////   logs "Your Tbl file does not match the Header file"
////   (`game_table.schema`, `MatchGameTableSchema` 0x1407c19f0).
//// - a missing row fails the load: CLAUDE.md, "Game tables load once at start
////   into named records; a missing row fails the load".
//// - a load's digest is SHA-256 over each `.tbl` file of the folder, in name
////   order, each as its name, a zero byte and its bytes, as upper-case hex,
////   whatever entries the load reads: the folder holds exactly the client's
////   index files (`scripts/setup/extract_tables.py` `verify_staged`), so the
////   digest changes only when a client table file does
////   (genesis_prime/data/table/loader/store).
//// - a derived value is built once when the tables load, after the
////   requirements hold, and kept with the tables, so a reader takes it
////   without building it (genesis_prime/data/table/loader/store).
//// - the server's tables are stored under one fixed key and held for the life
////   of the VM, so the tables a rule's settings hold are the same value in
////   every run (genesis_prime/data/table/loader/store).

import exception
import genesis_prime/data/table/class
import genesis_prime/data/table/creature2
import genesis_prime/data/table/creature2_outfit_info
import genesis_prime/data/table/id
import genesis_prime/data/table/loader/store
import genesis_prime/data/table/loader/tbl_file
import genesis_prime/data/table/localized_text
import genesis_prime/data/table/spell4
import genesis_prime/data/world/dungeon
import genesis_prime/root/table_loader/table
import gleam/bit_array
import gleam/crypto
import gleam/dynamic
import gleam/dynamic/decode
import gleam/erlang/atom
import gleam/erlang/process
import gleam/erlang/reference
import gleam/int
import gleam/list
import gleam/option.{Some}
import gleam/result
import gleam/set
import root/ask_support
import simplifile
import support/already_there
import support/character_tables
import support/client_tables
import support/dungeon_content
import support/fixture_tables
import support/fresh_node
import support/literal_area
import support/owned_key
import support/planted_table.{Integer, Text, TextAt}
import tools/owned_test
import unitest

/// Every table file of the client, as the file's name without `.tbl`.
fn the_clients_table_files() -> List(String) {
  client_tables.files()
}

/// The header's record count (u64 at 0x30) and the ids the lookup array names,
/// read from the file's bytes without the code under test.
fn counted_by_the_file(file: String) -> #(Int, List(Int)) {
  let bytes = client_tables.read(file)
  let assert <<
    _:bytes-size(0x30),
    record_count:size(64)-little,
    _:bytes-size(16),
    lookup_count:size(64)-little,
    lookup_offset:size(64)-little,
    _:bits,
  >> = bytes
    as "the client's table file is shorter than its header"
  let assert Ok(lookup) =
    bit_array.slice(bytes, 0x60 + lookup_offset, lookup_count * 4)
    as "the lookup lies outside the file"
  #(record_count, ids_of_lookup(lookup:, id: 0, found: []))
}

fn ids_of_lookup(
  lookup lookup: BitArray,
  id id: Int,
  found found: List(Int),
) -> List(Int) {
  case lookup {
    <<0xFFFFFFFF:size(32)-little, rest:bits>> ->
      ids_of_lookup(lookup: rest, id: id + 1, found:)
    <<_:size(32)-little, rest:bits>> ->
      ids_of_lookup(lookup: rest, id: id + 1, found: [id, ..found])
    _ -> list.reverse(found)
  }
}

pub fn every_client_table_loads_and_holds_the_rows_its_header_and_lookup_name_test() -> Nil {
  use <- owned_test.run(60_000)
  use <- unitest.guard(client_tables.present())
  let entries = table.entries()
  assert list.length(entries) == 384
    as "game_tables.ClientData: 384 game tables in ClientData"
  assert list.map(entries, store.file) == the_clients_table_files()
    as "one entry per table file, in file-name order"
  let tables = client_tables.every_table()
  let counted =
    list.map(entries, fn(entry) {
      let #(record_count, lookup_ids) = counted_by_the_file(store.file(entry))
      let ids = store.ids(entry, tables)
      assert list.length(ids) == record_count
        as { store.file(entry) <> ".tbl: the header's record count at 0x30" }
      assert ids == lookup_ids
        as {
          store.file(entry)
          <> ".tbl: the ids with a row are the ids the lookup array names"
        }
      record_count
    })
  assert int.sum(counted) == 2_116_954
    as "game_tables.ClientData: 2,116,954 records in all"
}

pub fn a_table_file_that_is_missing_fails_the_load_naming_the_file_test() -> Nil {
  use <- owned_test.run(5000)
  use folder <- planted_table.in_folder([])
  assert store.read(
      from: folder,
      entries: [localized_text.entry()],
      requirements: [],
      derivations: [],
    )
    == Error(store.TableFileUnreadable("LocalizedText", simplifile.Enoent))
    as "LocalizedText.tbl is not in the folder, so reading it fails with enoent"
}

fn localized_text_file(rows: List(List(planted_table.Cell))) -> BitArray {
  planted_table.bytes(planted_table.table(localized_text.schema, rows))
}

fn localized_text_row(id: Int, version: Int) -> List(planted_table.Cell) {
  planted_table.row(localized_text.schema, [
    #("ID", Integer(id)),
    #("version", Integer(version)),
  ])
}

pub fn a_planted_table_loads_and_gives_each_row_by_id_and_nothing_for_a_gap_test() -> Nil {
  use <- owned_test.run(5000)
  let file =
    localized_text_file([localized_text_row(1, 7), localized_text_row(3, 9)])
  use folder <- planted_table.in_folder([#("LocalizedText", file)])
  let assert Ok(tables) =
    store.read(
      from: folder,
      entries: [localized_text.entry()],
      requirements: [],
      derivations: [],
    )
    as "a planted table with two rows loads"
  let assert Ok(one) = localized_text.get(tables, id.LocalizedTextId(1))
    as "id 1 has a record: lookup entry 0"
  assert one.version == 7 as "the planted version of id 1"
  let assert Ok(three) = localized_text.get(tables, id.LocalizedTextId(3))
    as "id 3 has a record: lookup entry 1"
  assert three.version == 9 as "the planted version of id 3"
  assert localized_text.get(tables, id.LocalizedTextId(2)) == Error(Nil)
    as "GameTableRecordById 0x1407c10d0: an id whose lookup entry is 0xffffffff has no record"
  assert localized_text.get(tables, id.LocalizedTextId(0)) == Error(Nil)
    as "id 0 has lookup entry 0xffffffff"
  assert localized_text.get(tables, id.LocalizedTextId(4)) == Error(Nil)
    as "0x1407c1108 cmp edi, [r8 + 0x48]: an id at or past the lookup count (4) has no record"
  assert list.map(localized_text.all(tables), fn(row) { row.id }) == [1, 3]
    as "the rows in id order"
}

/// A planted Class table, a table the tests below read or leave unread.
fn class_file(id: Int) -> BitArray {
  planted_table.bytes(
    planted_table.table(class.schema, [
      planted_table.row(class.schema, [#("ID", Integer(id))]),
    ]),
  )
}

/// The digest of a read of the localized text table alone from a folder that
/// holds these files.
fn digest_of_localized_text_read_from(
  files: List(#(String, BitArray)),
) -> String {
  planted_table.digest_of_read(files:, entries: [localized_text.entry()])
}

pub fn the_tables_digest_is_of_every_table_file_in_the_folder_by_name_test() -> Nil {
  use <- owned_test.run(5000)
  let text = localized_text_file([localized_text_row(1, 7)])
  let class_bytes = class_file(9)
  let files = [#("LocalizedText", text), #("Class", class_bytes)]
  assert digest_of_localized_text_read_from(files)
    == bit_array.base16_encode(
      crypto.hash(crypto.Sha256, <<
        "Class":utf8,
        0,
        class_bytes:bits,
        "LocalizedText":utf8,
        0,
        text:bits,
      >>),
    )
    as "the digest is SHA-256 of each file's name, a zero byte and its bytes, in name order, the Class file included though the read names only LocalizedText"
  assert digest_of_localized_text_read_from(files)
    == digest_of_localized_text_read_from(list.reverse(files))
    as "the same files give the same digest, whatever order they were written in"
  assert digest_of_localized_text_read_from(files)
    != digest_of_localized_text_read_from([
      #("LocalizedText", localized_text_file([localized_text_row(1, 8)])),
      #("Class", class_bytes),
    ])
    as "another byte in a file the read names gives another digest"
  assert digest_of_localized_text_read_from(files)
    != digest_of_localized_text_read_from([
      #("LocalizedText", text),
      #("Class", class_file(10)),
    ])
    as "another byte in a file the read does not name gives another digest"
}

pub fn reading_one_more_table_from_the_same_folder_keeps_the_tables_digest_test() -> Nil {
  use <- owned_test.run(5000)
  let files = [
    #("LocalizedText", localized_text_file([localized_text_row(1, 7)])),
    #("Class", class_file(9)),
  ]
  let digest_of = fn(entries) { planted_table.digest_of_read(files:, entries:) }
  assert digest_of([localized_text.entry()])
    == digest_of([localized_text.entry(), class.entry()])
    as "a recording made on these files replays when the server reads one more table of them"
}

pub fn the_content_tables_read_beside_the_servers_keep_its_digest_test() -> Nil {
  use <- owned_test.run(5000)
  let class_bytes = class_file(9)
  use servers_folder <- planted_table.in_folder([
    #("LocalizedText", localized_text_file([localized_text_row(1, 7)])),
  ])
  use content_folder <- planted_table.in_folder([#("Class", class_bytes)])
  let assert Ok(Nil) =
    simplifile.create_directory(content_folder <> "/Unread.tbl")
    as "a directory named like a table file, which a hash of the folder cannot read"
  let assert Ok(servers) =
    store.read(
      from: servers_folder,
      entries: [localized_text.entry()],
      requirements: [],
      derivations: [],
    )
    as "the server's table loads from its folder"
  let assert Ok(with_content) =
    store.read_more(over: servers, from: content_folder, entries: [
      class.entry(),
    ])
    as "the table beside it loads, though a hash of its folder would fail on Unread.tbl"
  assert class.all(with_content) != []
    as "the table read beside the server's is there"
  assert store.digest(with_content) == store.digest(servers)
    as "the digest is the server's tables', the first read's"
}

/// What the test below runs in a fresh node, where no other test holds the
/// server's key: loads one planted table for the server, reads the same folder
/// again, and loads for the server a second time in a process of its own. It is
/// no test itself, as a load under the server's key is held for the life of the
/// VM.
pub fn load_planted_tables_for_the_server_and_read_them_again() -> Nil {
  let file = localized_text_file([localized_text_row(1, 7)])
  use folder <- planted_table.in_folder([#("LocalizedText", file)])
  let load_for_server = fn() {
    store.load_for_server(
      from: folder,
      entries: [localized_text.entry()],
      requirements: [],
      derivations: [],
    )
  }
  let assert Ok(first) = load_for_server() as "the first load for the server"
  let assert Ok(again) =
    store.read(
      from: folder,
      entries: [localized_text.entry()],
      requirements: [],
      derivations: [],
    )
    as "a read of the same folder"
  assert store.digest(first) == store.digest(again)
    as "the server's tables are read from the same files as a read of the folder, so a recording of settings that hold them replays"
  assert localized_text.all(first) == localized_text.all(again)
    as "the server's tables hold the rows a read of the same files holds"
  assert localized_text.get(first, id.LocalizedTextId(1)) |> result.is_ok
    as "the tables are read from the stored value"
  let ended =
    ask_support.ended_running(fn() {
      let assert Ok(_) = load_for_server()
        as "the second load stops this process before it returns"
      Nil
    })
  let held =
    dynamic.array([
      atom.to_dynamic(atom.create("load_key_held")),
      dynamic.array([
        atom.to_dynamic(atom.create("server_key")),
        atom.to_dynamic(atom.create("tables_term")),
      ]),
    ])
  assert ask_support.raised(ended) == held
    as "a second load under the server's key stops its caller with the key held: replacing a held value copies the whole of it into every holder"
}

pub fn the_servers_tables_are_one_value_held_for_the_life_of_the_vm_test() -> Nil {
  use <- owned_test.run(60_000)
  use <- unitest.tag("real_process")
  fresh_node.must_return_function(
    load_planted_tables_for_the_server_and_read_them_again,
  )
}

pub fn a_content_table_key_written_twice_stops_the_load_test() -> Nil {
  use <- owned_test.run(60_000)
  let key = owned_key.new_fixture_key()
  store.put_content(key:, table: "T", id: 1, value: 10)
  let ended =
    ask_support.ended_running(fn() {
      store.put_content(key:, table: "T", id: 1, value: 20)
    })
  let held_term =
    dynamic.array([
      atom.to_dynamic(atom.create("content_term")),
      dynamic.string("T"),
      dynamic.int(1),
    ])
  let decoder = {
    use name <- decode.field(0, decode.dynamic)
    use term <- decode.subfield([1, 1], decode.dynamic)
    decode.success(#(name, term))
  }
  assert decode.run(ask_support.raised(ended), decoder)
    == Ok(#(atom.to_dynamic(atom.create("load_key_held")), held_term))
    as "a second write of a content table's key stops its caller with the key held: replacing a held value copies the whole of it into every holder"
  let kept: Int = store.content(key:, table: "T", id: 1)
  assert kept == 10 as "the first value stays under the key"
}

pub fn ids_that_share_a_value_read_it_and_an_id_never_put_stops_its_reader_test() -> Nil {
  use <- owned_test.run(60_000)
  let key = owned_key.new_fixture_key()
  store.put_content(key:, table: "T", id: 1, value: 10)
  store.put_shared_content(
    key:,
    table: "T",
    ids: set.from_list([2, 3]),
    value: 0,
  )
  let read = fn(id) -> Int { store.content(key:, table: "T", id:) }
  assert list.map([1, 2, 3], read) == [10, 0, 0]
    as "id 1 has a value of its own, and 2 and 3 share one"
  assert owned_key.terms_under(key) == 2 as "the shared value is one term"
  let ended =
    ask_support.ended_running(fn() {
      let _never: Int = read(4)
      Nil
    })
  assert ended != process.Normal
    as "id 4 was put with no value, so its reader stops and never gets the shared one"
}

/// A content table value of `None` holds its key like any other value: Gleam's
/// `None` is the atom `none`, which a read of an empty key must not take for
/// "no value". Each row writes a first value, then a second, under a key of its
/// own, and the second write stops the caller with the key held.
pub fn a_stored_none_holds_its_key_test() -> Nil {
  use <- owned_test.run(60_000)
  let rows = [
    #("None then None", option.None, option.None),
    #("None then Some", option.None, Some(20)),
    #("Some then None", Some(10), option.None),
  ]
  list.each(rows, fn(row) {
    let #(name, first, second) = row
    let key = owned_key.new_fixture_key()
    store.put_content(key:, table: "T", id: 1, value: first)
    let ended =
      ask_support.ended_running(fn() {
        store.put_content(key:, table: "T", id: 1, value: second)
      })
    let held_term =
      dynamic.array([
        atom.to_dynamic(atom.create("content_term")),
        dynamic.string("T"),
        dynamic.int(1),
      ])
    let decoder = {
      use name <- decode.field(0, decode.dynamic)
      use term <- decode.subfield([1, 1], decode.dynamic)
      decode.success(#(name, term))
    }
    assert decode.run(ask_support.raised(ended), decoder)
      == Ok(#(atom.to_dynamic(atom.create("load_key_held")), held_term))
      as {
        name
        <> ": a second write of a content table's key stops its caller with the key held"
      }
    let kept: option.Option(Int) = store.content(key:, table: "T", id: 1)
    assert kept == first as { name <> ": the first value stays under the key" }
  })
}

/// What the test below runs in a fresh node: the tables of the committed
/// fixture and the tables of a folder with one small table, each loaded under a
/// key of its own, and the words each takes copied whole.
pub fn the_words_a_stored_load_takes_copied_whole_do_not_depend_on_its_tables() -> Nil {
  let committed = fixture_tables.shared()
  let file = localized_text_file([localized_text_row(1, 7)])
  use folder <- planted_table.in_folder([#("LocalizedText", file)])
  let assert Ok(small) =
    store.load(
      under: reference.new(),
      from: folder,
      entries: [localized_text.entry()],
      requirements: [],
      derivations: [],
    )
    as "one small table loads"
  assert list.length(spell4.all(committed))
    > list.length(localized_text.all(small))
    as "the fixture holds far more rows than the one small table, so the two sizes below differ only by what the tables hold"
  // The committed tables name a content key (`dungeon_content`), so the small ones name the
  // same: the key is beside the tables, and no content value is in either.
  assert literal_area.flat_size(committed)
    == literal_area.flat_size(dungeon_content.named(small))
    as "a stored load is the key and the digest: a copy of it, to another heap or into ETS, takes the same words whatever the tables hold"
}

pub fn a_stored_load_copied_whole_takes_the_same_words_whatever_its_tables_hold_test() -> Nil {
  use <- owned_test.run(60_000)
  use <- unitest.tag("real_process")
  fresh_node.must_return_function(
    the_words_a_stored_load_takes_copied_whole_do_not_depend_on_its_tables,
  )
}

pub fn a_failed_load_leaves_no_persistent_term_behind_test() -> Nil {
  use <- owned_test.run(5000)
  let file = localized_text_file([localized_text_row(1, 7)])
  use folder <- planted_table.in_folder([#("LocalizedText", file)])
  let key = reference.new()
  let loaded =
    store.load(
      under: key,
      from: folder,
      entries: [localized_text.entry(), creature2.entry()],
      requirements: [],
      derivations: [],
    )
  assert result.is_error(loaded)
    as "Creature2.tbl is not in the folder, so the load fails"
  assert planted_table.persistent_terms_under(key) == 0
    as "the load erased LocalizedText's term, written before Creature2 failed"
}

pub fn a_derivation_that_fails_fails_the_load_and_leaves_no_persistent_term_behind_test() -> Nil {
  use <- owned_test.run(5000)
  let file = localized_text_file([localized_text_row(1, 7)])
  use folder <- planted_table.in_folder([#("LocalizedText", file)])
  let key = reference.new()
  let loaded =
    store.load(
      under: key,
      from: folder,
      entries: [localized_text.entry()],
      requirements: [],
      derivations: [
        store.derivation(key: store.DerivedKey("Succeeds"), build: fn(_tables) {
          Ok(1)
        }),
        store.derivation(key: store.DerivedKey("Fails"), build: fn(_tables) {
          Error("a cycle")
        }),
      ],
    )
  assert loaded
    == Error(store.DerivationFailed(name: "Fails", reason: "a cycle"))
    as "CLAUDE.md: a table the server cannot read fails the load; a derivation that cannot be built is the same"
  assert planted_table.persistent_terms_under(key) == 0
    as "the load erased the table's term and the derivation that was built"
}

fn creature2_file(
  localized_text_id_name: Int,
  more: List(#(String, planted_table.Cell)),
) -> BitArray {
  planted_table.bytes(
    planted_table.table(creature2.schema, [
      planted_table.row(creature2.schema, [
        #("ID", Integer(1)),
        #("localizedTextIdName", Integer(localized_text_id_name)),
        ..more
      ]),
    ]),
  )
}

/// The rule that Creature2's `localizedTextIdName` names a LocalizedText row,
/// as a requirement written with the generated modules.
fn creature2_names_a_localized_text() -> store.Requirement {
  store.Requirement(
    from_table: "Creature2",
    column: "localizedTextIdName",
    to_table: "LocalizedText",
    missing: fn(tables) {
      creature2.all(tables)
      |> list.map(creature2.localized_text_id_name)
      |> list.filter(fn(text_id) {
        result.is_error(localized_text.get(tables, text_id))
      })
      |> list.map(fn(text_id) { text_id.value })
    },
  )
}

pub fn a_row_another_table_requires_that_is_missing_fails_the_load_naming_both_tables_test() -> Nil {
  use <- owned_test.run(5000)
  use folder <- planted_table.in_folder([
    #("Creature2", creature2_file(14_610, [])),
    #("LocalizedText", localized_text_file([localized_text_row(1, 7)])),
  ])
  let key = reference.new()
  assert store.load(
      under: key,
      from: folder,
      entries: [creature2.entry(), localized_text.entry()],
      requirements: [creature2_names_a_localized_text()],
      derivations: [],
    )
    == Error(store.RowMissing(
      from_table: "Creature2",
      column: "localizedTextIdName",
      to_table: "LocalizedText",
      id: 14_610,
    ))
    as "CLAUDE.md: a missing row fails the load; Creature2 row 1 names LocalizedText id 14610, which the planted LocalizedText lacks"
  assert planted_table.persistent_terms_under(key) == 0
    as "a load that fails on a missing row erases its terms"
}

pub fn a_row_another_table_requires_that_is_present_loads_test() -> Nil {
  use <- owned_test.run(5000)
  use folder <- planted_table.in_folder([
    #("Creature2", creature2_file(14_610, [])),
    #(
      "LocalizedText",
      localized_text_file([
        localized_text_row(1, 7),
        localized_text_row(14_610, 3),
      ]),
    ),
  ])
  let assert Ok(_) =
    store.read(
      from: folder,
      entries: [creature2.entry(), localized_text.entry()],
      requirements: [creature2_names_a_localized_text()],
      derivations: [],
    )
    as "the required LocalizedText row 14610 is present, so the load succeeds"
  Nil
}

pub fn a_file_whose_table_name_differs_from_the_schema_fails_the_load_test() -> Nil {
  use <- owned_test.run(5000)
  let other = tbl_file.Schema(..localized_text.schema, table: "SomethingElse")
  assert load_planted_localized_text(other, [localized_text_row(1, 7)])
    == Error(store.TableFileInvalid(
      "LocalizedText",
      tbl_file.TableNameDiffers(
        expected: "LocalizedText",
        found: "SomethingElse",
      ),
    ))
    as "MatchGameTableSchema 0x1407c19f0 compares the table name with the schema's"
}

pub fn a_file_whose_column_count_differs_from_the_schema_fails_the_load_test() -> Nil {
  use <- owned_test.run(5000)
  let other =
    tbl_file.Schema(
      ..localized_text.schema,
      columns: list.take(localized_text.schema.columns, 6),
    )
  assert load_planted_localized_text(other, [localized_text_row_for(other)])
    == Error(store.TableFileInvalid(
      "LocalizedText",
      tbl_file.ColumnCountDiffers(expected: 7, found: 6),
    ))
    as "0x1407c1a30 cmp ebp, [rbx + 0x18]: the column count must equal the schema's"
}

pub fn a_file_whose_column_name_differs_from_the_schema_fails_the_load_test() -> Nil {
  use <- owned_test.run(5000)
  let renamed =
    list.map(localized_text.schema.columns, fn(column) {
      case column.name {
        "version" -> tbl_file.Column(..column, name: "revision")
        _ -> column
      }
    })
  let other = tbl_file.Schema(..localized_text.schema, columns: renamed)
  assert load_planted_localized_text(other, [localized_text_row_for(other)])
    == Error(store.TableFileInvalid(
      "LocalizedText",
      tbl_file.ColumnDiffers(
        position: 3,
        expected: tbl_file.Column("version", tbl_file.Integer32),
        found: tbl_file.Column("revision", tbl_file.Integer32),
      ),
    ))
    as "0x1407c1a68 compares each column's name with the schema's"
}

pub fn a_file_whose_column_type_differs_from_the_schema_fails_the_load_test() -> Nil {
  use <- owned_test.run(5000)
  let retyped =
    list.map(localized_text.schema.columns, fn(column) {
      case column.name {
        "version" -> tbl_file.Column(..column, column_type: tbl_file.Float32)
        _ -> column
      }
    })
  let other = tbl_file.Schema(..localized_text.schema, columns: retyped)
  assert load_planted_localized_text(other, [localized_text_row_for(other)])
    == Error(store.TableFileInvalid(
      "LocalizedText",
      tbl_file.ColumnDiffers(
        position: 3,
        expected: tbl_file.Column("version", tbl_file.Integer32),
        found: tbl_file.Column("version", tbl_file.Float32),
      ),
    ))
    as "0x1407c1a74 compares each column's type with the schema's"
}

pub fn a_file_whose_record_size_differs_from_the_schema_fails_the_load_test() -> Nil {
  use <- owned_test.run(5000)
  let file =
    planted_table.Planted(
      ..planted_table.table(localized_text.schema, [localized_text_row(1, 7)]),
      header_record_size: Some(32),
    )
    |> planted_table.bytes
  assert load_file("LocalizedText", file)
    == Error(store.TableFileInvalid(
      "LocalizedText",
      tbl_file.RecordSizeDiffers(expected: 28, found: 32),
    ))
    as "0x1407c1a23 cmp [rdi + 0x8], eax: the record size must equal the schema's; LocalizedText's is 28 (game_tables.ClientData)"
}

/// A planted LocalizedText file laid out by `schema`, loaded as the real one.
fn load_planted_localized_text(
  schema: tbl_file.Schema,
  rows: List(List(planted_table.Cell)),
) -> Result(store.Tables, store.LoadError) {
  let #(name, bytes) = planted_table.file(schema, rows)
  load_file(name, bytes)
}

fn localized_text_row_for(schema: tbl_file.Schema) -> List(planted_table.Cell) {
  planted_table.row(schema, [#("ID", Integer(1))])
}

fn load_file(
  file: String,
  bytes: BitArray,
) -> Result(store.Tables, store.LoadError) {
  use folder <- planted_table.in_folder([#(file, bytes)])
  store.read(
    from: folder,
    entries: [localized_text.entry()],
    requirements: [],
    derivations: [],
  )
}

pub fn a_lookup_that_names_a_record_of_another_id_fails_the_load_test() -> Nil {
  use <- owned_test.run(5000)
  let file =
    planted_table.Planted(
      ..planted_table.table(localized_text.schema, [
        localized_text_row(1, 7),
        localized_text_row(2, 9),
      ]),
      lookup: Some([0xFFFFFFFF, 1, 0]),
    )
    |> planted_table.bytes
  assert load_file("LocalizedText", file)
    == Error(store.TableFileInvalid(
      "LocalizedText",
      tbl_file.LookupDisagrees(id: 1, found: 2),
    ))
    as "game_table.file: lookup[ID] equals the row index for every row; the planted lookup sends id 1 to row 1, which holds id 2"
}

pub fn a_lookup_entry_past_the_record_count_fails_the_load_test() -> Nil {
  use <- owned_test.run(5000)
  let file =
    planted_table.Planted(
      ..planted_table.table(localized_text.schema, [
        localized_text_row(1, 7),
        localized_text_row(2, 9),
      ]),
      lookup: Some([0xFFFFFFFF, 5, 1]),
    )
    |> planted_table.bytes
  assert load_file("LocalizedText", file)
    == Error(store.TableFileInvalid(
      "LocalizedText",
      tbl_file.LookupPointsOutside(id: 1, row: 5),
    ))
    as "0x1407c1115 cmp edx, [r8 + 0x30]: a lookup entry at or past the record count (2) is no record"
}

pub fn a_lookup_entry_equal_to_the_record_count_fails_the_load_test() -> Nil {
  use <- owned_test.run(5000)
  let file =
    planted_table.Planted(
      ..planted_table.table(localized_text.schema, [
        localized_text_row(1, 7),
        localized_text_row(2, 9),
      ]),
      lookup: Some([0xFFFFFFFF, 2, 1]),
    )
    |> planted_table.bytes
  assert load_file("LocalizedText", file)
    == Error(store.TableFileInvalid(
      "LocalizedText",
      tbl_file.LookupPointsOutside(id: 1, row: 2),
    ))
    as "0x1407c1115 cmp edx, [r8 + 0x30]: a lookup entry at or past the record count (2) is no record, so entry 2 is the first one past the last record"
}

pub fn a_record_the_lookup_never_names_fails_the_load_test() -> Nil {
  use <- owned_test.run(5000)
  let file =
    planted_table.Planted(
      ..planted_table.table(localized_text.schema, [
        localized_text_row(1, 7),
        localized_text_row(2, 9),
      ]),
      lookup: Some([0xFFFFFFFF, 0, 0xFFFFFFFF]),
    )
    |> planted_table.bytes
  assert load_file("LocalizedText", file)
    == Error(store.TableFileInvalid(
      "LocalizedText",
      tbl_file.RecordsNotInLookup(expected: 2, found: 1),
    ))
    as "game_table.file: the lookup names every record; the header counts 2 records and the planted lookup names 1"
}

fn creature2_with(
  changes: List(#(String, planted_table.Cell)),
) -> Result(store.Tables, store.LoadError) {
  let file =
    planted_table.bytes(
      planted_table.table(creature2.schema, [
        planted_table.row(creature2.schema, [#("ID", Integer(1)), ..changes]),
      ]),
    )
  use folder <- planted_table.in_folder([#("Creature2", file)])
  store.read(
    from: folder,
    entries: [creature2.entry()],
    requirements: [],
    derivations: [],
  )
}

pub fn a_string_offset_into_the_records_fails_the_load_test() -> Nil {
  use <- owned_test.run(5000)
  assert creature2_with([#("description", TextAt(offset: 0))])
    == Error(store.TableFileInvalid(
      "Creature2",
      tbl_file.BadRecord(
        row: 0,
        error: tbl_file.TextOutsideStrings(column: "description", offset: 0),
      ),
    ))
    as "game_table.file: every string points past the records into the string data; offset 0 is the first record"
}

pub fn a_string_offset_past_the_end_of_the_string_data_fails_the_load_test() -> Nil {
  use <- owned_test.run(5000)
  assert creature2_with([#("description", TextAt(offset: 1_000_000))])
    == Error(store.TableFileInvalid(
      "Creature2",
      tbl_file.BadRecord(
        row: 0,
        error: tbl_file.TextOutsideStrings(
          column: "description",
          offset: 1_000_000,
        ),
      ),
    ))
    as "game_table.file: every string ends inside the string data; the planted block is under 1000000 bytes"
}

pub fn a_string_in_the_string_data_loads_with_its_text_test() -> Nil {
  use <- owned_test.run(5000)
  let assert Ok(tables) =
    creature2_with([#("description", Text("Planted Creature"))])
    as "a string written into the string data resolves"
  let assert Ok(row) = creature2.get(tables, id.Creature2Id(1))
    as "id 1 has a record"
  assert row.description == "Planted Creature"
    as "the UTF-16 text the planted string data holds"
}

fn cut_off(bytes: BitArray, last count: Int) -> BitArray {
  let assert Ok(kept) =
    bit_array.slice(bytes, 0, bit_array.byte_size(bytes) - count)
    as "the planted file is longer than the cut"
  kept
}

pub fn a_file_that_ends_inside_its_record_block_fails_the_load_test() -> Nil {
  use <- owned_test.run(5000)
  let file = cut_off(localized_text_file([localized_text_row(1, 7)]), last: 18)
  assert load_file("LocalizedText", file)
    == Error(store.TableFileInvalid(
      "LocalizedText",
      tbl_file.OutsideFile(tbl_file.RecordBlock),
    ))
    as "ResolveGameTableHeader 0x1407c1f00: the record block (header 0x40 offset, 0x38 size) must lie inside the file; this one loses 10 bytes of its 28-byte record and the 8-byte lookup"
}

pub fn a_file_that_ends_inside_its_lookup_fails_the_load_test() -> Nil {
  use <- owned_test.run(5000)
  let file = cut_off(localized_text_file([localized_text_row(1, 7)]), last: 4)
  assert load_file("LocalizedText", file)
    == Error(store.TableFileInvalid(
      "LocalizedText",
      tbl_file.OutsideFile(tbl_file.Lookup),
    ))
    as "0x1407c1f9a..0x1407c1fc6: the lookup (header 0x50 offset, 0x48 count of 4-byte entries) must lie inside the file; this one loses its last entry"
}

/// The key of the derived ids of the planted LocalizedText rows.
const ids_key: store.DerivedKey(List(Int)) = store.DerivedKey("LocalizedTextIds")

/// A derivation of the ids of the planted LocalizedText rows, which tells the
/// subject each time it is built.
fn ids_derivation(built: process.Subject(Nil)) -> store.Derivation {
  store.derivation(key: ids_key, build: fn(tables) {
    process.send(built, Nil)
    Ok(store.ids(localized_text.entry(), tables))
  })
}

pub fn a_derived_value_is_built_once_from_the_loaded_tables_and_every_read_gives_it_test() -> Nil {
  use <- owned_test.run(5000)
  let file =
    localized_text_file([localized_text_row(1, 7), localized_text_row(3, 9)])
  use folder <- planted_table.in_folder([#("LocalizedText", file)])
  let built = process.new_subject()
  let assert Ok(tables) =
    store.read(
      from: folder,
      entries: [localized_text.entry()],
      requirements: [],
      derivations: [ids_derivation(built)],
    )
    as "a planted table loads with a derivation"
  assert already_there.look(
      built,
      because: "store.read runs the derivation in this process, so its send ran before read returned",
    )
    == Ok(Nil)
    as "the load built the derived value once"
  let first: List(Int) = store.derived(tables:, key: ids_key)
  let second: List(Int) = store.derived(tables:, key: ids_key)
  assert first == [1, 3] as "the ids of the two planted rows, read by the build"
  assert second == first as "every read gives the value the load built"
  assert already_there.look(
      built,
      because: "reading the value runs no derivation, and the one the load ran sent in this process before read returned",
    )
    == Error(Nil)
    as "reading the value does not build it again"
}

/// A derived key that is spelt like the Creature2 table's key.
const creature2_named_derived_key: store.DerivedKey(List(String)) =
  store.DerivedKey("Creature2")

pub fn a_derived_value_named_like_a_table_neither_reads_nor_overwrites_the_tables_rows_test() -> Nil {
  use <- owned_test.run(5000)
  use folder <- planted_table.in_folder([
    #("Creature2", creature2_file(14_610, [])),
  ])
  let assert Ok(tables) =
    store.read(
      from: folder,
      entries: [creature2.entry()],
      requirements: [],
      derivations: [
        store.derivation(key: creature2_named_derived_key, build: fn(_tables) {
          Ok(["a derived value"])
        }),
      ],
    )
    as "a planted Creature2 table loads with a derivation spelt like it"
  assert list.map(creature2.all(tables), creature2.id) == [id.Creature2Id(1)]
    as "the table's rows are still the table's, not the derived value"
  assert store.derived(tables:, key: creature2_named_derived_key)
    == ["a derived value"]
    as "the derived value is its own entry, not the table's rows, though both are named Creature2"
}

pub fn a_derived_value_is_not_built_when_a_required_row_is_missing_test() -> Nil {
  use <- owned_test.run(5000)
  use folder <- planted_table.in_folder([
    #("Creature2", creature2_file(14_610, [])),
    #("LocalizedText", localized_text_file([localized_text_row(1, 7)])),
  ])
  let built = process.new_subject()
  assert result.is_error(
    store.read(
      from: folder,
      entries: [creature2.entry(), localized_text.entry()],
      requirements: [creature2_names_a_localized_text()],
      derivations: [ids_derivation(built)],
    ),
  )
    as "Creature2 row 1 names a LocalizedText row the planted table lacks, so the load fails"
  assert already_there.look(
      built,
      because: "store.read returned its error in this process, and a derivation it ran would have sent before that",
    )
    == Error(Nil)
    as "a derivation reads tables the requirements have vouched for, so it is not built when one fails"
}

/// An edit table of the client's committed rows, Creature2OutfitInfo (a table only the content
/// load reads: `server_table.content_entries`), and a stored one, Creature2, are dropped
/// together: the edit table goes, and the stored table stays, since the term holds it whatever
/// the value does.
pub fn without_drops_an_edit_table_and_keeps_a_stored_one_test() -> Nil {
  use <- owned_test.run(30_000)
  let stored = fixture_tables.shared()
  let with_content = character_tables.content_over(tables: stored)
  assert creature2_outfit_info.all(with_content) != []
    as "the committed rows hold Creature2OutfitInfo, in the edits beside the stored tables"
  let dropped =
    store.without(tables: with_content, entries: [
      creature2_outfit_info.entry(),
      creature2.entry(),
    ])
  assert result.is_error(
    exception.rescue(fn() { creature2_outfit_info.all(dropped) }),
  )
    as "a read of a dropped edit table stops the caller, and does not give an empty table"
  assert creature2.all(dropped) == creature2.all(stored)
    as "Creature2 is in the stored value, which a drop leaves"
  assert store.digest(dropped) == store.digest(with_content)
    as "a drop leaves the digest"
  let left_alone = store.without(tables: with_content, entries: [])
  assert creature2_outfit_info.all(left_alone)
    == creature2_outfit_info.all(with_content)
    as "no entry drops no table"
}

// ---- the content terms the tables are read with ----

/// Tables of no table and no content key, as a read leaves them.
fn tables_of_no_content() -> store.Tables {
  let assert Ok(tables) = store.read_without_digest(folder: ".", entries: [])
    as "a read of no table"
  tables
}

/// Some dungeons, as a load puts them.
fn stored_dungeons() -> dungeon.Dungeons {
  let records = dungeon_content.records()
  dungeon.indexed(records: records.dungeons, pads: records.pads)
}

pub fn tables_keep_the_content_they_are_read_with_test() -> Nil {
  use <- owned_test.run(60_000)
  let key = owned_key.new_fixture_key()
  store.put_content(
    key:,
    table: dungeon.content_table,
    id: 0,
    value: stored_dungeons(),
  )
  let read = store.with_content(tables: character_tables.shared(), key:)
  let assert Ok(edited) =
    store.edit(
      read,
      with: [store.remove_rows(creature2.entry(), ids: [1])],
      requirements: [],
      derivations: [],
    )
    as "an edit of one row"
  list.each(
    [
      #("as bound", read),
      #("after an edit", edited),
      #(
        "after a merge",
        store.merge(tables: read, more: tables_of_no_content()),
      ),
      #(
        "after a drop",
        store.without(tables: read, entries: [creature2.entry()]),
      ),
    ],
    fn(row) {
      let #(name, tables) = row
      assert store.content_of(tables:, table: dungeon.content_table, id: 0)
        == stored_dungeons()
        as name
    },
  )
}

pub fn tables_with_no_content_beside_them_crash_naming_it_test() -> Nil {
  use <- owned_test.run(5000)
  let tables = tables_of_no_content()
  let assert Error(exception.Errored(panic_term)) =
    exception.rescue(fn() -> dungeon.Dungeons {
      store.content_of(tables:, table: dungeon.content_table, id: 0)
    })
    as "tables that name no content key give no value"
  assert decode.run(
      panic_term,
      decode.field(
        atom.to_dynamic(atom.create("message")),
        decode.string,
        decode.success,
      ),
    )
    == Ok("the tables name no content key, so they hold no value dungeon")
    as "the crash names the missing value"
}
