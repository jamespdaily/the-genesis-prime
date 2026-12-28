//// The client's rows as the server's tables: loading, editing and making them
//// again.

import envoy
import genesis_prime/data/table/creature2
import genesis_prime/data/table/faction2
import genesis_prime/data/table/faction2_relationship
import genesis_prime/data/table/id.{Spell4EffectsId, Spell4Id}
import genesis_prime/data/table/loader/tbl_file
import genesis_prime/data/table/prerequisite
import genesis_prime/data/table/spell4
import genesis_prime/data/table/spell4_effects
import genesis_prime/data/table/world
import genesis_prime/data/table/xp_per_level
import gleam/bit_array
import gleam/dict
import gleam/int
import gleam/list
import gleam/result
import gleam/set
import gleam/string
import qcheck
import simplifile
import support/client_tables
import support/fixture_tables
import support/literal_area
import support/planted_table
import tools/fixture_rows
import tools/owned_test
import tools/table_rows
import unitest

fn the_spell(id: Int) -> spell4.Spell4 {
  let assert Ok(row) =
    spell4.get(tables: fixture_tables.shared(), id: Spell4Id(id))
    as { "Spell4 " <> string.inspect(id) <> " is not in the fixture" }
  row
}

// 1
pub fn the_committed_rows_load_with_the_servers_requirements_and_derivations_test() -> Nil {
  use <- owned_test.run(20_000)
  // `server_table.read` adds `requirement.all()` and `derivation.all()`; a table
  // that fails one makes `shared()` crash with the load's own error.
  let tables = fixture_tables.shared()
  assert spell4.all(tables) != []
    as "the fixture holds Spell4 rows once it loads"
}

// 2
pub fn a_file_whose_header_differs_from_the_schema_names_the_table_and_the_first_column_test() -> Nil {
  use <- owned_test.run(5000)
  // The second column of the client's Spell4 table is `description`
  // (`spell4.schema`, from the client file's header).
  assert fixture_tables.parse_table(
      schema: spell4.schema,
      text: "ID\tdescribed\n",
    )
    == Error(
      fixture_tables.Malformed(fixture_rows.HeaderDiffers(
        table: "Spell4",
        position: 2,
        expected: "description",
        found: "described",
      )),
    )
  // A header that ends early differs where the schema goes on.
  assert fixture_tables.parse_table(schema: spell4.schema, text: "ID\n")
    == Error(
      fixture_tables.Malformed(fixture_rows.HeaderDiffers(
        table: "Spell4",
        position: 2,
        expected: "description",
        found: "",
      )),
    )
}

// 3
// The generator reads the client's whole tables, so the test runs alone in the
// client-suite part of `./check` (tag `client_rows`).
pub fn the_committed_files_are_what_the_generator_makes_from_the_client_test() -> Nil {
  use <- owned_test.run(570_000)
  use <- unitest.tag("client_rows")
  use <- unitest.guard(client_tables.present())
  let assert Ok(topics) = fixture_rows.read_topics(fixture_rows.topics_folder)
    as "the topic files are read"
  let assert Ok(base_roots) =
    simplifile.read(fixture_tables.folder <> "/roots.tsv")
  let assert Ok(base_roots) = fixture_rows.parse_roots(base_roots)
  let assert Ok(client) = fixture_rows.client(client_tables.folder())
  let assert Ok(fixture) =
    fixture_rows.generate_from(client:, roots: base_roots)
  // A base file against the generator: what the base lacks, a topic may hold.
  let compare = fn(section, file, regenerated, key_columns) {
    case simplifile.read(fixture_tables.folder <> "/" <> file <> ".tsv") {
      Ok(committed) ->
        fixture_rows.differences(file:, committed:, regenerated:, key_columns:)
        |> fixture_rows.beyond_topics(topics:, section:, key_columns:)
      Error(error) -> {
        assert error == simplifile.Enoent as { file <> ".tsv is read" }
        assert list.any(topics, fn(topic) {
          dict.has_key(topic.sections, section)
        })
          as { "no file holds the table " <> section }
        []
      }
    }
  }
  let base_differences =
    list.flatten([
      list.flat_map(fixture_rows.files(), fn(pair) {
        let #(table, file) = pair
        let assert Ok(regenerated) = dict.get(fixture.tables, table)
        compare(table, file, regenerated, 1)
      }),
      compare(
        fixture_rows.stale_file,
        fixture_rows.stale_file,
        fixture.stale,
        4,
      ),
      compare(
        fixture_rows.whole_file,
        fixture_rows.whole_file,
        fixture.whole,
        1,
      ),
    ])
  let topic_differences = case topics {
    [] -> []
    _ -> {
      let assert Ok(base) =
        fixture_rows.read_base(client:, folder: fixture_tables.folder)
      list.flat_map(topics, fn(topic) {
        let assert Ok(made) =
          fixture_rows.topic_text(client:, base:, topic:, topics:)
          as { "the topic " <> topic.path <> " is made" }
        let assert Ok(differences) =
          fixture_rows.topic_differences(
            base: fixture_tables.folder,
            topic:,
            made:,
          )
        differences
      })
    }
  }
  let differences = list.append(base_differences, topic_differences)
  assert differences == []
    as string.join(
      list.map(differences, fixture_rows.describe_difference),
      "\n",
    )
  // The roots name every tier row of Quick Draw (Spell4Base 27638) and Ignite (20718), so the
  // fixture holds tiers 1 to 9 of both (`table_rows -- Spell4 spell4BaseIdBaseSpell=27638`).
  let tiers_of = fn(base) {
    spell4.all(fixture_tables.shared())
    |> list.filter(fn(row) { row.spell4_base_id_base_spell == base })
    |> list.map(fn(row) { row.tier_index })
    |> list.sort(int.compare)
  }
  assert tiers_of(27_638) == [1, 2, 3, 4, 5, 6, 7, 8, 9]
    as "the fixture holds the nine tiers of Quick Draw"
  assert tiers_of(20_718) == [1, 2, 3, 4, 5, 6, 7, 8, 9]
    as "the fixture holds the nine tiers of Ignite"
}

pub fn a_difference_names_the_file_the_row_and_whether_it_was_added_removed_or_changed_test() -> Nil {
  use <- owned_test.run(5000)
  assert fixture_rows.differences(
      file: "Spell4",
      committed: "ID\tx\n1\ta\n2\tb\n",
      regenerated: "ID\tx\n2\tc\n3\td\n",
      key_columns: 1,
    )
    == [
      fixture_rows.Difference("Spell4", "1", fixture_rows.Removed),
      fixture_rows.Difference("Spell4", "2", fixture_rows.Changed),
      fixture_rows.Difference("Spell4", "3", fixture_rows.Added),
    ]
  assert fixture_rows.differences(
      file: "Spell4",
      committed: "ID\tx\n1\ta\n",
      regenerated: "ID\ty\n1\ta\n",
      key_columns: 1,
    )
    == [fixture_rows.Difference("Spell4", "header", fixture_rows.Changed)]
}

// 4
pub fn every_reference_of_a_committed_row_reaches_a_committed_row_or_one_the_client_lacks_test() -> Nil {
  use <- owned_test.run(20_000)
  let assert Ok(topics) = fixture_rows.read_topics(fixture_rows.topics_folder)
  let assert Ok(rows) = fixture_rows_of_folder(topics)
  let assert Ok(stale) = fixture_rows.stale_in(rows)
  let assert Ok(base_stale) =
    simplifile.read(
      fixture_tables.folder <> "/" <> fixture_rows.stale_file <> ".tsv",
    )
  // Each topic's `[stale]` lines, without the header, after the base's.
  let recorded =
    list.fold(topics, base_stale, fn(recorded, topic) {
      case dict.get(topic.sections, fixture_rows.stale_file) {
        Ok(text) -> {
          let assert Ok(#(_header, lines)) = string.split_once(text, "\n")
          recorded <> lines
        }
        Error(Nil) -> recorded
      }
    })
  // `stale.tsv` holds what the generator found the client has no row for, from
  // the client's whole tables: a reference left over here is a row the closure
  // should have brought in.
  assert fixture_rows.differences(
      file: fixture_rows.stale_file,
      committed: recorded,
      regenerated: fixture_rows.stale_text(stale),
      key_columns: 4,
    )
    == []
}

// T3c-1 test 1
pub fn the_content_tables_are_committed_and_each_root_reaches_a_committed_row_test() -> Nil {
  use <- owned_test.run(20_000)
  use <- unitest.tag("registry")
  // `server_table.content_entries` are the tables only the content load reads:
  // the client's Faction2 holds 1189 rows and Faction2Relationship 1964, kept
  // whole (`the_whole_content_tables_hold_every_row_the_client_holds_test`); the
  // server's World is the rows the committed rows name.
  assert list.length(fixture_tables.committed_ids(faction2.schema)) == 1189
    as "Faction2 is whole"
  assert list.length(fixture_tables.committed_ids(faction2_relationship.schema))
    == 1964
    as "Faction2Relationship is whole"
  list.each(
    [
      #(creature2.schema, 73_464),
      #(creature2.schema, 73_465),
      #(spell4.schema, 5649),
      #(world.schema, 22),
    ],
    fn(root) {
      let #(schema, id) = root
      assert fixture_tables.root(table: schema.table, id:) == id
        as "the row is a root"
      assert list.contains(fixture_tables.committed_ids(schema), id)
        as { schema.table <> " " <> int.to_string(id) <> " is committed" }
    },
  )
}

// T3c-1 test 1
// Reads the client's own tables, so the test runs alone in the client-suite part
// of `./check` (tag `client_rows`).
pub fn the_whole_content_tables_hold_every_row_the_client_holds_test() -> Nil {
  use <- owned_test.run(60_000)
  use <- unitest.tag("client_rows")
  use <- unitest.guard(client_tables.present())
  list.each(
    [
      #(faction2.schema, 1189),
      #(faction2_relationship.schema, 1964),
      #(world.schema, 2729),
    ],
    fn(entry) {
      let #(schema, expected) = entry
      let client_ids = client_ids(schema)
      assert list.length(client_ids) == expected
        as { "the client's " <> schema.table <> " row count" }
      case schema.table {
        "World" ->
          // The client's World holds 2729 rows and the tests' maps run in 7 of
          // them, so the fixture keeps those 7 and no more.
          list.each(fixture_tables.committed_ids(schema), fn(id) {
            assert list.contains(client_ids, id)
              as { "the client's World holds row " <> int.to_string(id) }
          })
        _ -> {
          assert fixture_tables.committed_ids(schema) == client_ids
            as {
              schema.table <> " holds every row of the client's, in id order"
            }
          Nil
        }
      }
    },
  )
}

/// The ids of the client's own rows of a table, in the client's order.
fn client_ids(schema: tbl_file.Schema) -> List(Int) {
  let assert Ok(client) =
    table_rows.read(bytes: client_tables.read(schema.file), table: schema.table)
    as { "the client's " <> schema.table <> " reads" }
  list.map(client.rows, fn(row) {
    let assert [table_rows.Cell(_, table_rows.Integer32(id)), ..] =
      table_rows.cells(row)
      as "a client row holds its id first"
    id
  })
}

/// The rows read from the kept files, the base's and the topics'.
fn fixture_rows_of_folder(
  topics: List(fixture_rows.Topic),
) -> Result(
  dict.Dict(String, List(List(table_rows.Cell))),
  fixture_rows.TextRefusal,
) {
  list.try_map(fixture_tables.schemas(), fn(schema) {
    let assert Ok(files) =
      fixture_rows.table_files(schema:, base: fixture_tables.folder, topics:)
    fixture_rows.parse_files(schema:, files:)
    |> result.map(fn(rows) { #(schema.table, rows) })
  })
  |> result.map(dict.from_list)
}

// 5
pub fn a_root_in_a_table_the_server_does_not_load_is_refused_by_the_walk_test() -> Nil {
  use <- owned_test.run(5000)
  let reach = fixture_tables.reach()
  let roots = [#("NoSuchTable", 1)]
  assert fixture_rows.reached(reach:, roots:)
    == Error(fixture_rows.RootTableNotLoaded("NoSuchTable"))
    as "reached refuses a root in a table the server does not load"
  assert fixture_rows.closure_of(reach:, roots:)
    == Error(fixture_rows.RootTableNotLoaded("NoSuchTable"))
    as "closure_of refuses a root in a table the server does not load"
}

pub fn a_row_that_is_not_a_root_fails_with_the_fix_test() -> Nil {
  use <- owned_test.run(5000)
  let roots = fixture_tables.roots()
  assert fixture_tables.check_root(roots:, table: "Spell4", id: 1)
    == Error(fixture_tables.NotARoot(table: "Spell4", id: 1))
  let text =
    fixture_tables.describe(fixture_tables.NotARoot(table: "Spell4", id: 1))
  // A step's new roots go in its topic's file, not in the base's roots.tsv.
  assert string.contains(text, "[roots]")
    && string.contains(text, "client_topics")
    as "the text says which file to add the root to"
  assert string.contains(text, "tools/fixture_rows")
    as "the text says which command makes the rows"
  assert fixture_tables.check_root(roots:, table: "Spell4", id: 41_276)
    == Ok(41_276)
}

// 6
pub fn a_float_cells_bits_are_written_back_unchanged_test() -> Nil {
  use <- owned_test.run(20_000)
  // Spectral Form's effect 178144 (Spell4Effects, spell 58586) holds the Assault
  // Power coefficient 2.531 in parameterValue00: f32 0x4021fbe7 in the client's
  // table (`gleam run -m tools/table_rows -- Spell4Effects 178144`).
  let expected = <<0x4021fbe7:size(32)>>
  let id = Spell4EffectsId(178_144)
  let spell = fixture_tables.root("Spell4", 58_586)
  let assert Ok(effect) =
    spell4_effects.get(tables: fixture_tables.shared(), id:)
  assert effect.spell_id == spell as "the effect is a row of the root's spell"
  assert <<effect.parameter_value00:float-size(32)>> == expected
    as "the loaded float has the client's 32 bits"
}

// 7
pub fn changed_and_added_edit_on_their_own_heap_and_leave_the_shared_tables_alone_test() -> Nil {
  use <- owned_test.run(30_000)
  let id = fixture_tables.root("Spell4", 41_276)
  let before = the_spell(id).cast_time
  let edited = before + 1
  // The edit is the point of the test: a value the client's row does not hold.
  fixture_tables.changed(
    table: "Spell4",
    id:,
    with: [#("castTime", planted_table.Integer(edited))],
    body: fn(tables) {
      let assert Ok(row) = spell4.get(tables:, id: Spell4Id(id))
      assert row.cast_time == edited as "the changed row holds the new cell"
      assert spell4_effects.get(tables:, id: Spell4EffectsId(178_144))
        == spell4_effects.get(
          tables: fixture_tables.shared(),
          id: Spell4EffectsId(178_144),
        )
        as "a table the edit left alone loads the client's rows"
    },
  )
  // An id below the table's highest: a loaded table is a tuple as long as its
  // highest id, so an id above it makes the load larger. The fixture holds no
  // Spell4 row 1 (`added` refuses an id the table holds).
  // The copy names Spell4Base 8, the activation system spell that no ability book holds: the
  // load refuses two Spell4 rows of one tier only for a base the book holds (`spell_tier`).
  let new_id = 1
  fixture_tables.added(
    table: "Spell4",
    copy_of: id,
    id: new_id,
    with: [
      #("castTime", planted_table.Integer(edited)),
      #("spell4BaseIdBaseSpell", planted_table.Integer(8)),
    ],
    body: fn(tables) {
      let assert Ok(row) = spell4.get(tables:, id: Spell4Id(new_id))
      assert row.cast_time == edited as "the added row holds the new cell"
      assert row.spell_duration == the_spell(id).spell_duration
        as "the added row keeps the cells of the row it copies"
    },
  )
  assert the_spell(id).cast_time == before
    as "the shared load is unchanged by an edit"
  assert spell4.get(tables: fixture_tables.shared(), id: Spell4Id(new_id))
    == Error(Nil)
    as "the shared load holds no row an edit added"
}

pub fn an_edit_of_an_unknown_table_row_or_column_is_refused_test() -> Nil {
  use <- owned_test.run(20_000)
  let rows = fixture_tables.rows()
  let id = fixture_tables.root("Spell4", 41_276)
  let cell = planted_table.Integer(1)
  assert fixture_tables.change(rows:, table: "NoSuchTable", id:, with: [
      #("castTime", cell),
    ])
    == Error(fixture_tables.NoTable(table: "NoSuchTable"))
  assert fixture_tables.change(rows:, table: "Spell4", id: 2_000_000_002, with: [
      #("castTime", cell),
    ])
    == Error(fixture_tables.NoRow(table: "Spell4", id: 2_000_000_002))
  assert fixture_tables.change(rows:, table: "Spell4", id:, with: [
      #("noSuchColumn", cell),
    ])
    == Error(fixture_tables.NoColumn(table: "Spell4", column: "noSuchColumn"))
  assert fixture_tables.add(
      rows:,
      table: "NoSuchTable",
      copy_of: id,
      id: 2_000_000_003,
      with: [],
    )
    == Error(fixture_tables.NoTable(table: "NoSuchTable"))
  assert fixture_tables.add(
      rows:,
      table: "Spell4",
      copy_of: 2_000_000_002,
      id: 2_000_000_003,
      with: [],
    )
    == Error(fixture_tables.NoRow(table: "Spell4", id: 2_000_000_002))
  assert fixture_tables.add(
      rows:,
      table: "Spell4",
      copy_of: id,
      id: 2_000_000_003,
      with: [#("noSuchColumn", cell)],
    )
    == Error(fixture_tables.NoColumn(table: "Spell4", column: "noSuchColumn"))
}

pub fn an_edit_of_a_content_table_is_refused_naming_the_table_test() -> Nil {
  use <- owned_test.run(20_000)
  let rows = fixture_tables.rows()
  let tutorial = fixture_tables.ContentTable(table: "Tutorial")
  assert fixture_tables.change(rows:, table: "Tutorial", id: 1, with: [
      #("flags", planted_table.Integer(1)),
    ])
    == Error(tutorial)
    as "a change of a content row is refused, not dropped"
  assert fixture_tables.add(
      rows:,
      table: "Tutorial",
      copy_of: 1,
      id: 2_000_000_004,
      with: [],
    )
    == Error(tutorial)
    as "an added content row is refused, not dropped"
  assert fixture_tables.remove(rows:, table: "Tutorial", id: 1)
    == Error(tutorial)
    as "a removed content row is refused, not dropped"
  assert string.contains(fixture_tables.describe(tutorial), "Tutorial")
    as "the refusal names the table"
}

pub fn a_removed_row_is_gone_and_an_unknown_table_or_row_is_refused_test() -> Nil {
  use <- owned_test.run(20_000)
  let rows = fixture_tables.rows()
  let id = fixture_tables.root("Spell4", 41_276)
  let assert Ok(without) = fixture_tables.remove(rows:, table: "Spell4", id:)
    as "the fixture holds the row"
  let assert Ok(before) = dict.get(rows, "Spell4")
  let assert Ok(after) = dict.get(without, "Spell4")
  assert list.length(after) == list.length(before) - 1
    as "one row is gone and no other"
  assert fixture_tables.remove(rows: without, table: "Spell4", id:)
    == Error(fixture_tables.NoRow(table: "Spell4", id:))
    as "a row already removed is not held"
  assert fixture_tables.remove(rows:, table: "NoSuchTable", id:)
    == Error(fixture_tables.NoTable(table: "NoSuchTable"))
  assert spell4.get(tables: fixture_tables.shared(), id: Spell4Id(id))
    != Error(Nil)
    as "the shared load still holds the row"
}

pub fn a_row_added_under_an_id_the_table_holds_is_refused_test() -> Nil {
  use <- owned_test.run(20_000)
  let id = fixture_tables.root("Spell4", 41_276)
  assert fixture_tables.add(
      rows: fixture_tables.rows(),
      table: "Spell4",
      copy_of: id,
      id:,
      with: [],
    )
    == Error(fixture_tables.RowHeld(table: "Spell4", id:))
}

pub fn changes_apply_each_edit_in_order_and_stop_at_the_first_refused_edit_test() -> Nil {
  use <- owned_test.run(30_000)
  let id = fixture_tables.root("Spell4", 41_276)
  let other = fixture_tables.root("Spell4", 42_276)
  let cast_time = fn(value) {
    #("Spell4", id, [#("castTime", planted_table.Integer(value))])
  }
  // The values are the point of the test: none is a value the client's rows hold.
  fixture_tables.changes(
    edits: [
      cast_time(7001),
      #("Spell4", other, [#("castTime", planted_table.Integer(7003))]),
      cast_time(7002),
    ],
    body: fn(tables) {
      let assert Ok(first) = spell4.get(tables:, id: Spell4Id(id))
      assert first.cast_time == 7002
        as "of two edits of one row's cell, the later one stands"
      let assert Ok(second) = spell4.get(tables:, id: Spell4Id(other))
      assert second.cast_time == 7003
        as "an edit of another row stands beside them"
    },
  )
  assert fixture_tables.change_all(rows: fixture_tables.rows(), edits: [
      cast_time(7001),
      #("Spell4", id, [#("ID", planted_table.Integer(other))]),
      #("Spell4", 2_000_000_004, [#("castTime", planted_table.Integer(7002))]),
    ])
    == Error(fixture_tables.RowHeld(table: "Spell4", id: other))
    as "an edit of the ID column to a held id stops the edits, and the one after it is not reached"
}

pub fn a_row_changed_to_an_id_the_table_holds_is_refused_test() -> Nil {
  use <- owned_test.run(20_000)
  let id = fixture_tables.root("Spell4", 41_276)
  let held = fixture_tables.root("Spell4", 42_276)
  let rows = fixture_tables.rows()
  assert fixture_tables.change(rows:, table: "Spell4", id:, with: [
      #("ID", planted_table.Integer(held)),
    ])
    == Error(fixture_tables.RowHeld(table: "Spell4", id: held))
    as "an edit of the ID column to an id the table holds would hold the id twice"
  let free = 2_000_000_004
  let assert Ok(changed) =
    fixture_tables.change(rows:, table: "Spell4", id:, with: [
      #("ID", planted_table.Integer(free)),
    ])
    as "an edit of the ID column to an id the table does not hold is allowed"
  let assert Ok(spell4_rows) = dict.get(changed, "Spell4")
  assert list.any(spell4_rows, fn(row) {
    row == [planted_table.Integer(free), ..list.drop(row, 1)]
  })
    as "the changed row holds the new id"
}

// 11
pub fn the_fixture_is_read_once_and_every_call_gives_the_same_tables_test() -> Nil {
  use <- owned_test.run(20_000)
  let first = fixture_tables.shared()
  assert fixture_tables.shared() == first
    as "a second call to shared() returns the same tables"
  assert spell4.all(first) != []
    as "the shared tables hold the fixture's Spell4 rows"
}

/// A Prerequisite row of id 1 with every cell zero, empty or false except the
/// columns given.
fn prerequisite_row(changes: List(#(String, Int))) -> List(table_rows.Cell) {
  let assert Ok(schema) =
    list.find(fixture_tables.schemas(), fn(schema) {
      schema.table == "Prerequisite"
    })
  list.map(schema.columns, fn(column) {
    let given = list.key_find(changes, column.name)
    let value = case column.column_type, given {
      tbl_file.Integer32, Ok(number) -> table_rows.Integer32(number)
      tbl_file.Integer32, Error(Nil) -> table_rows.Integer32(0)
      tbl_file.Integer64, Ok(number) -> table_rows.Integer64(number)
      tbl_file.Integer64, Error(Nil) -> table_rows.Integer64(0)
      tbl_file.Float32, _ -> table_rows.Float32(value: 0.0, bits: 0)
      tbl_file.Boolean32, _ -> table_rows.Boolean(False)
      tbl_file.Utf16Text, _ -> table_rows.Text("")
    }
    table_rows.Cell(column.name, value)
  })
  |> list.map(fn(cell) {
    case cell.column == "ID" {
      True -> table_rows.Cell("ID", table_rows.Integer32(1))
      False -> cell
    }
  })
}

/// The references a Prerequisite row makes to rows the table lacks.
fn stale_of_prerequisite(changes: List(#(String, Int))) -> List(String) {
  let assert Ok(stale) =
    fixture_rows.stale_in(
      dict.from_list([#("Prerequisite", [prerequisite_row(changes)])]),
    )
  list.map(stale, fn(entry) {
    entry.target_table <> " " <> int.to_string(entry.target_id)
  })
}

pub fn a_type_11_condition_after_a_condition_of_type_0_is_not_followed_test() -> Nil {
  use <- owned_test.run(5000)
  // The client keeps a row's conditions only up to the first of type 0
  // (`prerequisite.kept_conditions`, 0x1404a5190), so a type 11 condition behind
  // it names no row the server reads.
  assert stale_of_prerequisite([
      #("prerequisiteTypeId1", 11),
      #("objectId1", 999),
    ])
    == []
    as "slot 1 holds type 11 behind a type 0 in slot 0"
  assert stale_of_prerequisite([
      #("prerequisiteTypeId0", 5),
      #("prerequisiteTypeId2", 11),
      #("objectId2", 999),
    ])
    == []
    as "slot 2 holds type 11 behind a type 0 in slot 1"
  // The control: the same condition in a kept slot is followed.
  assert stale_of_prerequisite([
      #("prerequisiteTypeId0", 5),
      #("prerequisiteTypeId1", 11),
      #("objectId1", 999),
    ])
    == ["Prerequisite 999"]
    as "slot 1 holds type 11 after a kept slot 0"
  assert stale_of_prerequisite([
      #("prerequisiteTypeId0", 11),
      #("objectId0", 999),
    ])
    == ["Prerequisite 999"]
    as "slot 0 holds type 11"
}

pub fn one_table_is_read_alone_and_a_table_the_fixture_lacks_is_refused_by_name_test() -> Nil {
  use <- owned_test.run(5000)
  let assert Ok(rows) = fixture_tables.table("XpPerLevel")
    as "XpPerLevel is a table the fixture holds"
  assert rows != [] as "the fixture holds XpPerLevel rows"
  assert dict.get(fixture_tables.rows(), "XpPerLevel") == Ok(rows)
    as "the rows of all tables are the rows of each table read alone"
  assert fixture_tables.table("NoSuchTable")
    == Error(fixture_tables.NoTable(table: "NoSuchTable"))
    as "a table the server does not load is refused by its name, not read as empty"
}

pub fn every_table_of_the_rows_is_the_term_the_table_was_stored_as_not_a_second_copy_test() -> Nil {
  use <- owned_test.run(20_000)
  // A persistent term is copied whole when it is put again, rows included, so
  // the rows of a table stand in the literal area once only when `rows()` holds
  // the very terms `table()` stored.
  let rows = fixture_tables.rows()
  assert dict.size(rows) == list.length(fixture_tables.schemas())
    as "rows() holds every table the server loads"
  list.each(fixture_tables.schemas(), fn(schema) {
    let assert Ok(stored) = fixture_tables.table(schema.table)
      as "the fixture holds the table"
    let assert Ok(held) = dict.get(rows, schema.table)
      as "rows() holds the table"
    assert literal_area.same_term(held, stored)
      as { schema.table <> " in rows() is a copy of the stored table" }
  })
}

pub fn the_escapes_of_a_text_cell_are_read_back_as_they_are_written_test() -> Nil {
  use <- owned_test.run(5000)
  let schema =
    tbl_file.Schema(table: "T", file: "T", record_size: 16, columns: [
      tbl_file.Column("ID", tbl_file.Integer32),
      tbl_file.Column("text", tbl_file.Utf16Text),
    ])
  // A backslash before a letter, a backslash before an escape, a tab, a line
  // break and a carriage return, and a backslash before a combining mark, which
  // is one grapheme with it.
  let texts = [
    "a\\tb", "\\\\n", "x\ty\nz\r", "\\", "plain", "", "e\u{301}t ✓",
    "a\\\u{301}b",
  ]
  list.each(texts, fn(text) {
    let line = "1\t" <> table_rows.escaped(text)
    assert fixture_rows.parse_table(schema:, text: "ID\ttext\n" <> line <> "\n")
      == Ok([
        [
          table_rows.Cell("ID", table_rows.Integer32(1)),
          table_rows.Cell("text", table_rows.Text(text)),
        ],
      ])
      as { "the text " <> string.inspect(text) <> " is read back" }
  })
  // A backslash that starts no escape is refused with the cell it is in.
  assert fixture_rows.parse_table(schema:, text: "ID\ttext\n1\ta\\x\n")
    == Error(fixture_rows.BadCell(
      table: "T",
      line: 2,
      column: "text",
      reason: fixture_rows.BadEscape,
    ))
  assert fixture_rows.parse_table(schema:, text: "ID\ttext\n1\ta\\\n")
    == Error(fixture_rows.BadCell(
      table: "T",
      line: 2,
      column: "text",
      reason: fixture_rows.BadEscape,
    ))
}

pub fn the_roots_are_read_once_and_every_call_gives_the_same_roots_test() -> Nil {
  use <- owned_test.run(5000)
  let first = fixture_tables.roots()
  assert first != [] as "the fixture holds roots"
  assert literal_area.same_term(first, fixture_tables.roots())
    as "a second call gives the very term the first read, not a second parse of roots.tsv"
  // The base's roots.tsv, then the `[roots]` of each topic file.
  assert first
    == {
      let assert Ok(text) =
        simplifile.read(fixture_tables.folder <> "/roots.tsv")
        as "roots.tsv is readable"
      let assert Ok(parsed) = fixture_rows.parse_roots(text)
        as "roots.tsv is roots"
      let assert Ok(topics) =
        fixture_rows.read_topics(fixture_rows.topics_folder)
        as "the topic files are read"
      let assert Ok(topic_roots) =
        list.try_map(topics, fixture_rows.topic_roots)
        as "each topic's roots are roots"
      list.append(parsed, list.flatten(topic_roots))
    }
    as "the roots are the files' roots"
  let assert [root, ..] = first
  assert fixture_tables.root(root.table, root.id) == root.id
    as "a root is named through the one read"
}

pub fn a_row_added_for_a_test_takes_the_id_after_the_tables_last_row_so_no_slot_is_empty_past_the_table_end_test() -> Nil {
  use <- owned_test.run(20_000)
  // A table's file holds one lookup entry per id up to its highest id
  // (`tbl_file.table_of`), so a row added far past the end makes the file, and
  // the table a load builds from it, millions of entries longer.
  list.each(
    [
      #(prerequisite.schema, 8237, "Prerequisite's highest id is 44652"),
      #(spell4.schema, 49_023, "Spell4's highest id is 88569"),
    ],
    fn(case_) {
      let #(schema, copy_of, why) = case_
      let assert Ok(id) = fixture_tables.next_id(table: schema.table) as why
      let assert Ok(rows) =
        fixture_tables.add(
          rows: fixture_tables.rows(),
          table: schema.table,
          copy_of:,
          id:,
          with: [],
        )
        as why
      let committed = fixture_tables.committed_rows(schema)
      let assert Ok(added) = dict.get(rows, schema.table) as why
      assert list.length(added) == list.length(committed) + 1
        as { why <> ": one row more" }
      let grown =
        bit_array.byte_size({ planted_table.file(schema, added) }.1)
        - bit_array.byte_size({ planted_table.file(schema, committed) }.1)
      // One row, one lookup entry and the row's padding; a slot per id of a
      // gap is 4 bytes or more each.
      assert grown < 4096
        as {
          why
          <> ": the added row grows the file by "
          <> int.to_string(grown)
          <> " bytes"
        }
    },
  )
}

pub fn the_next_id_of_a_table_is_its_highest_committed_id_plus_one_and_an_unknown_table_is_refused_test() -> Nil {
  use <- owned_test.run(20_000)
  // The committed rows' highest ids: `table_rows -- Prerequisite` ends at 44652,
  // `table_rows -- Spell4` at 88569.
  assert fixture_tables.next_id(table: "Prerequisite") == Ok(44_653)
    as "Prerequisite's rows end at 44652"
  assert fixture_tables.next_id(table: "Spell4") == Ok(88_570)
    as "Spell4's rows end at 88569"
  assert fixture_tables.next_id(table: "NoSuchTable")
    == Error(fixture_tables.NoTable(table: "NoSuchTable"))
    as "a table the fixture lacks is refused by its name"
}

/// The header and the rows' lines of the committed Spell4 file.
fn spell4_lines() -> #(String, List(String)) {
  let assert Ok(text) =
    simplifile.read(
      fixture_tables.folder <> "/" <> spell4.schema.file <> ".tsv",
    )
  let assert [header, ..lines] =
    string.split(text, "\n") |> list.filter(fn(line) { line != "" })
  #(header, lines)
}

/// The line of Electrocute (Spell4 41276), a root.
fn electrocute_line(lines: List(String)) -> String {
  let id = fixture_tables.root("Spell4", 41_276)
  let assert Ok(line) =
    list.find(lines, string.starts_with(_, int.to_string(id) <> "\t"))
  line
}

/// The rows of a Spell4 file of these lines.
fn spell4_rows(
  header header: String,
  lines lines: List(String),
) -> Result(List(List(planted_table.Cell)), fixture_tables.Refusal) {
  fixture_tables.parse_table(
    schema: spell4.schema,
    text: string.join([header, ..lines], "\n") <> "\n",
  )
}

pub fn a_row_both_sides_of_a_join_added_is_read_once_test() -> Nil {
  use <- owned_test.run(10_000)
  let #(header, lines) = spell4_lines()
  let twice = electrocute_line(lines)
  let once = spell4_rows(header:, lines:)
  assert result.is_ok(once) as "the committed lines are rows of Spell4"
  assert spell4_rows(header:, lines: list.append(lines, [twice])) == once
    as "the row is held once, and no row differs"
}

pub fn two_different_rows_of_one_id_are_refused_test() -> Nil {
  use <- owned_test.run(10_000)
  let #(header, lines) = spell4_lines()
  let line = electrocute_line(lines)
  // The second column is the row's `description`.
  let assert [id, _, ..rest] = string.split(line, "\t")
  let other = string.join([id, "1", ..rest], "\t")
  assert other != line as "the two lines differ"
  let refusal = fixture_rows.TwoRowsOfOneId(table: "Spell4", id: 41_276)
  assert spell4_rows(header:, lines: [line, other])
    == Error(fixture_tables.Malformed(refusal))
  let text = fixture_rows.describe_text(refusal)
  assert string.contains(text, "Spell4") as "the text names the table"
  assert string.contains(text, "41276") as "the text names the id"
}

pub fn rows_out_of_id_order_load_the_same_table_test() -> Nil {
  use <- owned_test.run(10_000)
  let #(header, lines) = spell4_lines()
  // A table holds its rows by id, the first cell.
  let by_id = fn(rows: List(List(planted_table.Cell))) {
    list.map(rows, fn(row) {
      let assert [planted_table.Integer(id), ..] = row
        as "a row holds its id first"
      #(id, row)
    })
    |> dict.from_list
  }
  let assert Ok(in_order) = spell4_rows(header:, lines:)
  let assert Ok(reversed) = spell4_rows(header:, lines: list.reverse(lines))
    as "rows out of id order are read"
  assert list.length(reversed) == list.length(in_order)
  assert by_id(reversed) == by_id(in_order)
}

// A union join of `roots.tsv` and of the table files holds the rows of both
// sides: this is what makes those rows what the two root lists together reach.
pub fn the_closure_of_two_root_lists_is_the_two_closures_together_test() -> Nil {
  use <- owned_test.run(60_000)
  let reach = fixture_tables.reach()
  let roots =
    list.map(fixture_tables.roots(), fn(root) { #(root.table, root.id) })
  let by_index =
    dict.from_list(list.index_map(roots, fn(root, index) { #(index, root) }))
  let subset =
    qcheck.list_from(qcheck.bounded_int(from: 0, to: dict.size(by_index) - 1))
  let closure = fn(indices) {
    let assert Ok(selected) =
      fixture_rows.closure_of(
        reach:,
        roots: list.filter_map(indices, dict.get(by_index, _)),
      )
      as "the committed roots reach committed rows"
    selected
  }
  qcheck.run(
    qcheck.default_config() |> qcheck.with_test_count(25),
    qcheck.tuple2(subset, subset),
    fn(drawn) {
      let #(one, other) = drawn
      assert closure(list.append(one, other))
        == dict.combine(closure(one), closure(other), set.union)
    },
  )
}

// ---------------------------------------------------------------- topics

const roots_header = "table\tid\tname\tused_by"

/// Runs the body with an empty base folder and an empty topics folder.
fn in_topic_folders(body: fn(String, String) -> a) -> a {
  use folder <- planted_table.with_folder(result.unwrap(
    envoy.get("TMPDIR"),
    "/tmp",
  ))
  let base = folder <> "/client_tables"
  let topics = folder <> "/client_topics"
  let assert Ok(Nil) = simplifile.create_directory_all(base)
  let assert Ok(Nil) = simplifile.create_directory_all(topics)
  body(base, topics)
}

fn text_of(lines: List(String)) -> String {
  string.join(lines, "\n") <> "\n"
}

fn put_file(path: String, lines: List(String)) -> Nil {
  let assert Ok(Nil) = simplifile.write(path, text_of(lines))
    as { "the file " <> path <> " is written" }
  Nil
}

/// The header of the committed XpPerLevel file and its first three rows' lines.
fn xp_lines() -> #(String, String, String, String) {
  let assert Ok(text) =
    simplifile.read(
      fixture_tables.folder <> "/" <> xp_per_level.schema.file <> ".tsv",
    )
  let assert [header, one, two, three, ..] = string.split(text, "\n")
  #(header, one, two, three)
}

fn xp_rows(
  lines: List(String),
) -> Result(List(List(planted_table.Cell)), fixture_tables.Refusal) {
  fixture_tables.parse_table(schema: xp_per_level.schema, text: text_of(lines))
}

pub fn a_topic_file_adds_its_rows_to_the_base_tables_test() -> Nil {
  use <- owned_test.run(10_000)
  use base, topics <- in_topic_folders
  let #(header, one, two, three) = xp_lines()
  put_file(base <> "/XpPerLevel.tsv", [header, one, two])
  put_file(base <> "/roots.tsv", [roots_header, "XpPerLevel\t1\ta\tone"])
  let read = fn(topics) {
    fixture_tables.rows_in(base:, topics:, schema: xp_per_level.schema)
  }
  assert read(topics <> "/absent") == xp_rows([header, one, two])
    as "a folder that does not exist holds no topic"
  put_file(topics <> "/levels.tsv", [
    "[roots]",
    roots_header,
    "XpPerLevel\t3\tc\ttwo",
    "",
    "[XpPerLevel]",
    header,
    three,
  ])
  assert read(topics) == xp_rows([header, one, two, three])
    as "the base's rows and the topic's are one table"
  assert fixture_tables.roots_in(base:, topics:)
    == Ok([
      fixture_rows.Root("XpPerLevel", 1, "a", "one"),
      fixture_rows.Root("XpPerLevel", 3, "c", "two"),
    ])
    as "the roots of the base and the topics are one list"
}

pub fn a_row_two_topics_hold_is_read_once_test() -> Nil {
  use <- owned_test.run(10_000)
  use base, topics <- in_topic_folders
  let #(header, one, two, three) = xp_lines()
  put_file(base <> "/XpPerLevel.tsv", [header, one])
  put_file(topics <> "/a.tsv", ["[XpPerLevel]", header, two, three])
  put_file(topics <> "/b.tsv", ["[XpPerLevel]", header, three, one])
  assert fixture_tables.rows_in(base:, topics:, schema: xp_per_level.schema)
    == xp_rows([header, one, two, three])
}

pub fn two_topics_with_different_rows_of_one_id_are_refused_test() -> Nil {
  use <- owned_test.run(10_000)
  use base, topics <- in_topic_folders
  let #(header, one, _, three) = xp_lines()
  // The second column is the row's `minXpForLevel`.
  let assert [id, _, ..rest] = string.split(three, "\t")
  let other = string.join([id, "1", ..rest], "\t")
  assert other != three as "the two lines differ"
  put_file(base <> "/XpPerLevel.tsv", [header, one])
  put_file(topics <> "/a.tsv", ["[XpPerLevel]", header, three])
  put_file(topics <> "/b.tsv", ["[XpPerLevel]", header, other])
  let refusal =
    fixture_rows.TwoFilesDiffer(
      table: "XpPerLevel",
      id: 3,
      first: topics <> "/a.tsv",
      second: topics <> "/b.tsv",
    )
  assert fixture_tables.rows_in(base:, topics:, schema: xp_per_level.schema)
    == Error(fixture_tables.Malformed(refusal))
  let text = fixture_rows.describe_text(refusal)
  list.each(
    [topics <> "/a.tsv", topics <> "/b.tsv", "XpPerLevel", " 3"],
    fn(part) {
      assert string.contains(text, part) as { "the text names " <> part }
    },
  )
}

/// Runs the body on a client of its own: a file of every table the server
/// loads, each empty but XpPerLevel, and Spell4 and Spell4Effects, which hold
/// the fixture's first 600 spells and their effects, too large to go in whole.
/// The base is made from it the old way, with the first spell as its root. The
/// body has the client, the base's folder, the topics' folder and the ids of
/// the other spells.
fn in_planted_client(
  body: fn(fixture_rows.Client, String, String, List(Int)) -> a,
) -> a {
  let committed = fixture_tables.committed_rows
  let id_of = fn(row) {
    let assert [planted_table.Integer(id), ..] = row
      as "a row holds its id first"
    id
  }
  let spells = list.take(committed(spell4.schema), 600)
  let ids = list.map(spells, id_of)
  let chosen = set.from_list(ids)
  let assert Ok(spell_column) =
    list.index_map(spell4_effects.schema.columns, fn(column, at) {
      #(column.name, at)
    })
    |> list.key_find("spellId")
  let effects =
    list.filter(committed(spell4_effects.schema), fn(row) {
      case list.drop(row, spell_column) {
        [planted_table.Integer(spell), ..] -> set.contains(chosen, spell)
        _ -> False
      }
    })
  let files =
    list.map(fixture_tables.schemas(), fn(schema) {
      planted_table.file(schema, case schema.table {
        "Spell4" -> spells
        "Spell4Effects" -> effects
        "XpPerLevel" -> list.take(committed(xp_per_level.schema), 3)
        _ -> []
      })
    })
  use client_folder <- planted_table.in_folder(files)
  use base, topics <- in_topic_folders
  let assert [first, ..others] = ids
  let root = fixture_rows.Root("Spell4", first, "first", "the base")
  let assert Ok(made) =
    fixture_rows.generate(roots: [root], folder: client_folder)
    as "the base is made from the planted client"
  let assert Ok(Nil) = fixture_rows.write(made, base)
  put_file(base <> "/roots.tsv", [roots_header, root_line(first)])
  let assert Ok(client) = fixture_rows.client(client_folder)
    as "the planted client is read"
  body(client, base, topics, others)
}

fn root_line(spell: Int) -> String {
  "Spell4\t" <> int.to_string(spell) <> "\ta spell\ta test"
}

/// A topic's file as a builder writes it: its roots alone.
fn put_roots(topics: String, name: String, spells: List(Int)) -> Nil {
  put_file(topics <> "/" <> name <> ".tsv", [
    "[roots]",
    roots_header,
    ..list.map(spells, root_line)
  ])
}

/// Removes a topic's file, which may not be there yet.
fn remove_topic(topics: String, name: String) -> Nil {
  case simplifile.delete(topics <> "/" <> name <> ".tsv") {
    Ok(Nil) -> Nil
    Error(error) -> {
      assert error == simplifile.Enoent
        as { "the topic " <> name <> " is gone" }
      Nil
    }
  }
}

pub fn a_topic_file_does_not_depend_on_another_topic_test() -> Nil {
  use <- owned_test.run(55_000)
  use client, base, topics, others <- in_planted_client
  let make = fn(name) {
    let assert Ok(text) =
      fixture_rows.make_topic(client:, base:, topics:, name:)
      as { "the topic " <> name <> " is made" }
    text
  }
  let store = fn(name) {
    let text = make(name)
    let assert Ok(Nil) = simplifile.write(topics <> "/" <> name <> ".tsv", text)
    text
  }
  // A spell the base does not hold is in each topic that names it.
  let assert Ok(shared) = list.last(others)
  let line = "\n" <> int.to_string(shared) <> "\t"
  put_roots(topics, "a", [shared])
  assert string.contains(store("a"), line) as "the first topic holds its spell"
  put_roots(topics, "b", [shared])
  assert string.contains(store("b"), line)
    as "a row another topic holds is not left out"
  let pool =
    dict.from_list(list.index_map(others, fn(id, index) { #(index, id) }))
  let spells =
    qcheck.list_from(qcheck.bounded_int(from: 0, to: dict.size(pool) - 1))
  qcheck.run(
    qcheck.default_config() |> qcheck.with_test_count(6),
    qcheck.tuple3(spells, spells, spells),
    fn(drawn) {
      let chosen = fn(indices) { list.filter_map(indices, dict.get(pool, _)) }
      remove_topic(topics, "b")
      remove_topic(topics, "c")
      put_roots(topics, "a", chosen(drawn.0))
      let alone = make("a")
      put_roots(topics, "b", chosen(drawn.1))
      assert store("b") != ""
      put_roots(topics, "c", list.append(chosen(drawn.0), chosen(drawn.2)))
      assert store("c") != ""
      assert make("a") == alone
    },
  )
}

pub fn a_loaded_table_no_file_holds_is_refused_test() -> Nil {
  use <- owned_test.run(30_000)
  use client, base, topics, others <- in_planted_client
  // A base made before the server loaded XpPerLevel: no file of it, and no line
  // of it among the tables that go in whole.
  let assert Ok(Nil) = simplifile.delete(base <> "/XpPerLevel.tsv")
  let assert Ok(whole) = simplifile.read(base <> "/whole.tsv")
  assert string.contains(whole, "XpPerLevel\n") as "the old way listed it"
  let assert Ok(Nil) =
    simplifile.write(
      base <> "/whole.tsv",
      string.replace(whole, "XpPerLevel\n", ""),
    )
  assert fixture_tables.rows_in(base:, topics:, schema: xp_per_level.schema)
    == Error(fixture_tables.NoFileHolds("XpPerLevel"))
    as "the reader refuses the table"
  assert string.contains(
    fixture_tables.describe(fixture_tables.NoFileHolds("XpPerLevel")),
    "XpPerLevel",
  )
  let assert [spell, ..] = others
  put_roots(topics, "levels", [spell])
  let made = fn() {
    fixture_rows.make_topic(client:, base:, topics:, name: "levels")
  }
  let refusal = fixture_rows.NoFileHolds("XpPerLevel")
  assert made() == Error(refusal) as "the generator refuses the table"
  assert string.contains(fixture_rows.describe(refusal), "XpPerLevel")
  // The topic that brings the table names it, and holds what the base would.
  put_file(topics <> "/levels.tsv", [
    "[roots]",
    roots_header,
    root_line(spell),
    "[tables]",
    "table",
    "XpPerLevel",
  ])
  let assert Ok(text) = made() as "the table is named, so a file holds it"
  assert string.contains(text, "[whole]\ntable\nXpPerLevel\n")
    as "the topic says the table goes in whole"
  assert string.contains(text, "[XpPerLevel]\nID\t")
    as "the topic holds the table"
  let assert Ok(Nil) = simplifile.write(topics <> "/levels.tsv", text)
  let assert Ok(rows) =
    fixture_tables.rows_in(base:, topics:, schema: xp_per_level.schema)
  assert list.length(rows) == 3 as "every row of the whole table"
}
