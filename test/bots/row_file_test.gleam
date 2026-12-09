//// The file of one row of the bot (`bots/row_run.write_row`) on a real folder: the line goes
//// to the sibling `<key>.tsv.tmp` and is renamed onto `<key>.tsv`, so a reader sees nothing or
//// one whole line, never a cut one. Expected values come from these places.
//// - `look_file_test` is the model: the same write by a temporary name and a rename, and the
////   same measurement in `look_file`'s header (400 renames, no cut read).
//// - A rename replaces the name in one step (POSIX `rename`, which `simplifile.rename` calls as
////   `file:rename`); a cut of a line is a whole wrong run (the "Redesign" comment on issue 2018,
////   part 2.5: 254 of about 400 cuts of an Exile line parse as a complete wrong run), so only the
////   writer can promise a whole line.
//// - A file error is returned, never raised, and is a tool failure: no file, the error's words
////   (`simplifile.describe_error`).

import bots/bot_measure
import bots/row_run.{NotWritten}
import gleam/erlang/process
import gleam/int
import gleam/option.{None}
import gleam/result
import gleam/string
import simplifile
import support/already_there
import support/recording_support
import support/row_support
import tools/owned_test

const key = "Warrior Exile"

fn rows_file(folder: String) -> String {
  folder <> "/rows/Warrior Exile.tsv"
}

pub fn a_row_file_is_written_by_rename_replaces_an_older_file_and_leaves_no_temporary_name_test() -> Nil {
  use <- owned_test.run(30_000)
  recording_support.in_folder(fn(folder) {
    let path = rows_file(folder)
    assert simplifile.is_directory(folder <> "/rows") == Ok(False)
      as "the folder starts with no rows folder"

    assert row_run.write_row(
        dir: folder,
        key:,
        line: "a first line that is the longer one",
      )
      == Ok(path)
      as "the first write makes the rows folder and returns the path"
    assert simplifile.read(path) == Ok("a first line that is the longer one\n")
      as "the file holds the line and a newline"
    assert simplifile.is_file(path <> ".tmp") == Ok(False)
      as "no temporary name is left after the first write"

    assert row_run.write_row(dir: folder, key:, line: "a second line")
      == Ok(path)
    assert simplifile.read(path) == Ok("a second line\n")
      as "the second write replaces the first whole, with no tail of it"
    assert simplifile.is_file(path <> ".tmp") == Ok(False)
      as "no temporary name is left after the second write"
    assert simplifile.read_directory(folder <> "/rows")
      == Ok(["Warrior Exile.tsv"])
      as "the rows folder holds the file and nothing else"
    Nil
  })
}

pub fn a_write_or_a_rename_that_fails_returns_the_error_and_leaves_no_row_file_test() -> Nil {
  use <- owned_test.run(30_000)
  recording_support.in_folder(fn(folder) {
    // `rows` is a file, so the folder cannot be made.
    let blocked = folder <> "/blocked"
    let assert Ok(Nil) = simplifile.create_directory_all(blocked)
    let assert Ok(Nil) = simplifile.write(blocked <> "/rows", "not a folder")
    assert result.is_error(row_run.write_row(dir: blocked, key:, line: "a line"))
      as "a rows folder that cannot be made is an error"
    assert result.is_error(simplifile.read(rows_file(blocked)))
      as "no row file stands under a rows that is a file"

    // The temporary name is a directory, so the write fails; the last whole file stays.
    let tmp_dir = folder <> "/tmp_dir"
    assert row_run.write_row(dir: tmp_dir, key:, line: "the last whole line")
      == Ok(rows_file(tmp_dir))
    let assert Ok(Nil) =
      simplifile.create_directory_all(rows_file(tmp_dir) <> ".tmp")
    let assert Error(write_error) =
      row_run.write_row(
        dir: tmp_dir,
        key:,
        line: "a line that cannot be written",
      )
      as "a write into a directory's name is an error"
    assert simplifile.read(rows_file(tmp_dir)) == Ok("the last whole line\n")
      as "the file at the final name is still the last whole one"

    // The final name is a non-empty directory, so the rename fails.
    let final_dir = folder <> "/final_dir"
    let assert Ok(Nil) =
      simplifile.create_directory_all(rows_file(final_dir) <> "/inner")
    assert result.is_error(row_run.write_row(
      dir: final_dir,
      key:,
      line: "a line that cannot be renamed",
    ))
      as "a rename onto a non-empty directory is an error"
    assert simplifile.is_directory(rows_file(final_dir)) == Ok(True)
      as "the directory at the final name is unchanged"
    assert result.is_error(simplifile.read(rows_file(final_dir)))
      as "the final name never holds a line"

    // One row through `run` with the temporary name taken: no file, the error's words.
    let frames = row_support.route_frames(faction_id: bot_measure.exile_faction)
    let outcome =
      row_run.run(
        row: row_support.warrior_exile(),
        stood_in: fn(_) { False },
        limit_ms: 600_000,
        dir: tmp_dir,
        work: fn(tell) {
          tell(frames, [])
          Ok(row_support.played(frames:, stopped: None, aside: []))
        },
        hooks: row_support.waiting_hooks(first: fn() { Nil }),
      )
    let assert NotWritten(words:) = outcome
      as "a row whose file cannot be written is not written"
    assert string.contains(words, simplifile.describe_error(write_error))
      as words
    assert result.is_error(simplifile.read(rows_file(tmp_dir)))
      as "the older file is gone and no line is left in its place"
  })
}

/// Reads the file until the writer has ended and at least `reads` reads were made; each read
/// must see nothing or one of the two whole lines. Gives the number of reads made.
fn read_until_done(
  path path: String,
  done done: process.Subject(Nil),
  reads reads: Int,
  made made: Int,
  ended ended: Bool,
  line_a line_a: String,
  line_b line_b: String,
) -> Int {
  let whole_or_nothing = case simplifile.read(path) {
    Ok(text) -> text == line_a || text == line_b
    Error(simplifile.Enoent) -> True
    Error(error) ->
      panic as { "the read failed: " <> simplifile.describe_error(error) }
  }
  assert whole_or_nothing
    as "a read sees nothing or exactly one of the two whole lines"
  let ended =
    ended
    || case
      already_there.look(
        from: done,
        because: "the writer sends its end after its last write",
      )
    {
      Ok(Nil) -> True
      Error(Nil) -> False
    }
  case ended && made + 1 >= reads {
    True -> made + 1
    False ->
      read_until_done(
        path:,
        done:,
        reads:,
        made: made + 1,
        ended:,
        line_a:,
        line_b:,
      )
  }
}

pub fn a_reader_that_reads_while_the_row_file_is_rewritten_sees_nothing_or_one_whole_line_test() -> Nil {
  use <- owned_test.run(60_000)
  recording_support.in_folder(fn(folder) {
    let path = rows_file(folder)
    // Long lines, so that a write that opened the final name would show a cut one.
    let line_a = string.repeat("a", 5000)
    let line_b = string.repeat("b", 12_000)
    let done = process.new_subject()
    let _writer =
      process.spawn(fn() {
        int.range(from: 1, to: 201, with: Nil, run: fn(_, number) {
          let line = case number % 2 {
            0 -> line_a
            _ -> line_b
          }
          assert row_run.write_row(dir: folder, key:, line:) == Ok(path)
        })
        process.send(done, Nil)
      })
    let reads =
      read_until_done(
        path:,
        done:,
        reads: 2000,
        made: 0,
        ended: False,
        line_a: line_a <> "\n",
        line_b: line_b <> "\n",
      )
    assert reads >= 2000 as "the reader made its 2,000 reads"
    Nil
  })
}
