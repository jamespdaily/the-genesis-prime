import gleam/list
import gleam/string
import simplifile
import support/chosen_tests
import support/planted_table
import tools/owned_test

fn write_test_file(root: String, name: String) -> Nil {
  let assert Ok(Nil) = simplifile.create_directory_all(root <> "/test")
    as "the scratch test folder could not be made"
  let assert Ok(Nil) =
    simplifile.write(
      root <> "/test/" <> name,
      "pub fn a_" <> string.drop_end(name, 11) <> "_test() { Nil }\n",
    )
    as "the scratch test file could not be written"
  Nil
}

fn linked_files(directory: String) -> List(#(String, String)) {
  let assert Ok(names) = simplifile.get_files(directory)
    as "the chosen folder can be listed"
  names
  |> list.map(fn(name) {
    assert simplifile.is_symlink(name) == Ok(True)
    let assert Ok(text) = simplifile.read(name)
      as "each link in the folder reads as its file"
    #(string.drop_start(name, string.length(directory) + 1), text)
  })
  |> list.sort(fn(a, b) { string.compare(a.0, b.0) })
}

/// A run reads one folder, so one start-up serves every named file: the folder
/// holds a link to each named file and to nothing else.
pub fn several_test_files_named_to_one_run_each_run_once_and_no_other_test_runs_test() -> Nil {
  // Deadline: a scratch folder and three small files, well under 100 ms; 5 s is
  // far more than 3 times that.
  use <- owned_test.run(5000)
  use root <- planted_table.with_folder("/tmp")
  list.each(["one_test.gleam", "two_test.gleam", "three_test.gleam"], fn(name) {
    write_test_file(root, name)
  })
  let assert Ok(directory) =
    chosen_tests.directory(
      files: ["test/one_test.gleam", "test/two_test.gleam"],
      root:,
      into: root <> "/chosen",
    )
  assert linked_files(directory)
    == [
      #("one_test.gleam", "pub fn a_one_test() { Nil }\n"),
      #("two_test.gleam", "pub fn a_two_test() { Nil }\n"),
    ]
}

/// A name with no file ends the run before any test runs, with the name.
pub fn a_named_test_file_that_does_not_exist_ends_the_run_with_its_name_test() -> Nil {
  // Deadline: a scratch folder and three small files, well under 100 ms; 5 s is
  // far more than 3 times that.
  use <- owned_test.run(5000)
  use root <- planted_table.with_folder("/tmp")
  write_test_file(root, "one_test.gleam")
  let assert Error(chosen_tests.NoSuchFile(name)) =
    chosen_tests.directory(
      files: ["test/one_test.gleam", "test/missing_test.gleam"],
      root:,
      into: root <> "/chosen",
    )
  assert name == "test/missing_test.gleam"
}

/// A run that names one test or one file reads that file's folder and no other
/// test file: the folder of `--test`'s module holds a link to that file only,
/// and a run by tag, which has no file to name, reads the whole test folder.
pub fn a_named_test_file_run_reads_only_the_named_files_test() -> Nil {
  // Deadline: a scratch folder and three small files, well under 100 ms; 5 s is
  // far more than 3 times that.
  use <- owned_test.run(5000)
  assert chosen_tests.files_named(
      arguments: ["--test=nested/two_test.a_two_test"],
      files_variable: "",
    )
    == ["test/nested/two_test.gleam"]
  assert chosen_tests.files_named(
      arguments: ["--test", "two_test.a_two_test"],
      files_variable: "",
    )
    == ["test/two_test.gleam"]
  assert chosen_tests.files_named(
      arguments: ["test/two_test.gleam:12"],
      files_variable: "",
    )
    == ["test/two_test.gleam"]
  assert chosen_tests.files_named(
      arguments: [],
      files_variable: "test/a_test.gleam  test/b_test.gleam",
    )
    == ["test/a_test.gleam", "test/b_test.gleam"]
  assert chosen_tests.files_named(
      arguments: ["--tag", "serial"],
      files_variable: "",
    )
    == []
  assert chosen_tests.files_named(arguments: [], files_variable: "") == []
  use root <- planted_table.with_folder("/tmp")
  list.each(["one_test.gleam", "two_test.gleam", "three_test.gleam"], fn(name) {
    write_test_file(root, name)
  })
  let files =
    chosen_tests.files_named(
      arguments: ["--test=two_test.a_two_test"],
      files_variable: "",
    )
  let assert Ok(directory) =
    chosen_tests.directory(files:, root:, into: root <> "/chosen")
  assert linked_files(directory)
    == [#("two_test.gleam", "pub fn a_two_test() { Nil }\n")]
}
