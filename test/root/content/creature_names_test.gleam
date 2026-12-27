//// The names the content load and the coverage run read from the client's text file
//// (`genesis_prime/root/content/creature_names`):
//// - only the texts of the creatures the attack plan can judge are read: those with a stored
////   NonPlayer spawn, those an objective names and those a spell summons, each by its Creature2
////   row's text id;
//// - a creature the file holds no text for has no name, so the plan falls back to its
////   description;
//// - a file that is missing, refused, or holds a name that is not UTF-16 is a failure that says
////   so;
//// - a read that never answers is ended at its deadline, and a reader that dies gives no
////   answer: each is a failure that names the file, and the caller lives.

import genesis_prime/data/language_file
import genesis_prime/root/content/creature_names
import genesis_prime/shared/creature/spawn
import gleam/dict
import gleam/erlang/process
import gleam/int
import gleam/list
import gleam/set
import shared/creature/spawn_support
import support/already_there
import support/fixture_tables
import support/language_file_support
import tools/owned_test

/// Creature2 24066 (an Outbreak Squirg critter) holds name text 203078, 51597 (an Augmented
/// Spiderling) 472907 and 766 (a teleporter) 4913 in the fixture's Creature2 table.
const squirg_text = 203_078

const spiderling_text = 472_907

const teleporter_text = 4913

/// The bots of the Engineer that a SummonPet effect of the fixture names, with the name texts of
/// their Creature2 rows: the plan reaches a summoned creature whatever is spawned or named, and
/// these tests' files hold none of the texts.
const bots = [
  #(42_682, 392_856),
  #(42_683, 392_857),
  #(42_684, 392_858),
  #(42_685, 392_859),
  #(59_845, 570_478),
  #(59_846, 570_479),
  #(59_847, 570_480),
  #(59_848, 570_481),
]

/// These creatures without a text and the bots, in the order of their ids.
fn lacking_with_the_bots(others: List(#(Int, Int))) -> List(#(Int, Int)) {
  list.append(others, bots)
  |> list.sort(fn(one, other) { int.compare(one.0, other.0) })
}

fn spawn_of(number number: Int, creature_id creature_id: Int) -> spawn.Row {
  spawn.Row(..spawn_support.beast_row(number:), creature_id:)
}

fn read_with(
  texts texts: List(#(Int, String)),
  named named: set.Set(Int),
  spawn_rows spawn_rows: List(spawn.Row),
) -> Result(creature_names.Names, creature_names.Failure) {
  use file <- language_file_support.with_texts(texts:)
  creature_names.read(
    file:,
    tables: fixture_tables.shared(),
    named:,
    spawn_rows:,
  )
}

pub fn only_the_names_of_the_creatures_the_plan_reaches_are_read_test() -> Nil {
  use <- owned_test.run(60_000)
  let texts = [
    #(squirg_text, "Outbreak Squirg{p:Outbreak Squirg}"),
    #(spiderling_text, "Augmented Spiderling"),
    #(teleporter_text, "Northern Wilds Teleporter"),
  ]
  assert read_with(texts:, named: set.new(), spawn_rows: [
      spawn_of(number: 1, creature_id: 24_066),
    ])
    == Ok(creature_names.Names(
      named: dict.from_list([#(24_066, "Outbreak Squirg{p:Outbreak Squirg}")]),
      lacking: lacking_with_the_bots([]),
    ))
    as "a spawned creature is read; the file's other texts are not"
  assert read_with(texts:, named: set.from_list([51_597]), spawn_rows: [
      spawn_of(number: 1, creature_id: 24_066),
    ])
    == Ok(creature_names.Names(
      named: dict.from_list([
        #(24_066, "Outbreak Squirg{p:Outbreak Squirg}"),
        #(51_597, "Augmented Spiderling"),
      ]),
      lacking: lacking_with_the_bots([]),
    ))
    as "a creature an objective names is read too"
}

pub fn a_creature_with_a_text_id_the_file_lacks_or_no_row_has_no_name_and_the_first_is_counted_test() -> Nil {
  use <- owned_test.run(60_000)
  assert read_with(
      texts: [#(spiderling_text, "Augmented Spiderling")],
      named: set.new(),
      spawn_rows: [
        spawn_of(number: 1, creature_id: 24_066),
        spawn_of(number: 2, creature_id: 987_654_321),
      ],
    )
    == Ok(creature_names.Names(
      named: dict.new(),
      lacking: lacking_with_the_bots([#(24_066, squirg_text)]),
    ))
    as "24066's text is not in the file, so it is counted with its text id; 987654321 has no Creature2 row, so it is not reached"
}

pub fn a_missing_text_file_is_a_failure_that_names_the_file_test() -> Nil {
  use <- owned_test.run(60_000)
  let result =
    creature_names.read(
      file: "/nonexistent/folder/en-US.bin",
      tables: fixture_tables.shared(),
      named: set.new(),
      spawn_rows: [],
    )
  let assert Error(
    creature_names.File(language_file.Unreadable(file:, ..)) as failure,
  ) = result
    as "the missing file is the unreadable failure"
  assert file == "/nonexistent/folder/en-US.bin"
  assert creature_names.describe(failure:)
    == "the client's text file /nonexistent/folder/en-US.bin is unreadable: No such file or directory"
}

pub fn a_refused_text_file_is_a_failure_that_says_why_test() -> Nil {
  use <- owned_test.run(60_000)
  let result = {
    use file <- language_file_support.with_bytes(bytes: <<"not a text file">>)
    creature_names.read(
      file:,
      tables: fixture_tables.shared(),
      named: set.new(),
      spawn_rows: [],
    )
  }
  assert result
    == Error(creature_names.File(language_file.Refused(language_file.TooShort)))
}

pub fn a_name_text_that_is_not_utf_16_is_a_failure_that_names_the_creature_test() -> Nil {
  use <- owned_test.run(60_000)
  let result = {
    use file <- language_file_support.with_bytes(
      bytes: language_file_support.bytes_of_units(texts: [
        #(squirg_text, [0xD800]),
      ]),
    )
    creature_names.read(
      file:,
      tables: fixture_tables.shared(),
      named: set.new(),
      spawn_rows: [spawn_of(number: 1, creature_id: 24_066)],
    )
  }
  assert result
    == Error(creature_names.Text(
      creature_id: 24_066,
      text_id: squirg_text,
      refusal: language_file.NotUtf16(text_id: squirg_text),
    ))
}

pub fn text_id_0_is_no_name_by_design_and_a_nonzero_id_the_file_lacks_is_counted_with_its_creature_test() -> Nil {
  use <- owned_test.run(60_000)
  let result = {
    use file <- language_file_support.with_texts(texts: [#(5, "Five")])
    creature_names.names_in(
      file:,
      ids: dict.from_list([#(30, 5), #(20, 0), #(10, 99), #(40, 99)]),
    )
  }
  assert result
    == Ok(
      creature_names.Names(named: dict.from_list([#(30, "Five")]), lacking: [
        #(10, 99),
        #(40, 99),
      ]),
    )
    as "creature 20's text id 0 is neither named nor counted; 10 and 40 hold id 99, which the file lacks, counted in creature order"
}

pub fn text_id_0_is_not_looked_up_in_the_file_test() -> Nil {
  use <- owned_test.run(60_000)
  let result = {
    use file <- language_file_support.with_texts(texts: [#(0, "Entry zero")])
    creature_names.names_in(file:, ids: dict.from_list([#(20, 0)]))
  }
  assert result == Ok(creature_names.Names(named: dict.new(), lacking: []))
    as "a file that holds a text under id 0 still gives a creature of text id 0 no name"
}

const never_in_a_test_ms = 3_600_000

pub fn a_normal_read_returns_the_names_test() -> Nil {
  use <- owned_test.run(60_000)
  let result = {
    use file <- language_file_support.with_texts(texts: [
      #(squirg_text, "Outbreak Squirg{p:Outbreak Squirg}"),
    ])
    creature_names.read(
      file:,
      tables: fixture_tables.shared(),
      named: set.from_list([51_597]),
      spawn_rows: [spawn_of(number: 1, creature_id: 24_066)],
    )
  }
  assert result
    == Ok(creature_names.Names(
      named: dict.from_list([#(24_066, "Outbreak Squirg{p:Outbreak Squirg}")]),
      lacking: lacking_with_the_bots([#(51_597, spiderling_text)]),
    ))
    as "the name the file holds comes back, and the creature whose text it lacks is counted"
}

pub fn a_name_read_that_never_answers_fails_at_the_deadline_with_the_file_named_test() -> Nil {
  use <- owned_test.run(60_000)
  let result =
    creature_names.read_within(
      file: "/folder/en-US.bin",
      within_ms: 100,
      reader: fn() { process.receive_forever(process.new_subject()) },
    )
  let assert Error(creature_names.TimedOut(file:, within_ms:) as failure) =
    result
    as "a reader that blocks is a timeout"
  assert file == "/folder/en-US.bin"
  assert within_ms == 100
  assert creature_names.describe(failure:)
    == "the client's text file /folder/en-US.bin gave no names within 0.1 seconds, so its read was ended"
}

pub fn a_reader_that_crashes_is_a_failure_not_a_crash_of_the_caller_test() -> Nil {
  use <- owned_test.run(60_000)
  let result =
    creature_names.read_within(
      file: "/folder/en-US.bin",
      within_ms: never_in_a_test_ms,
      reader: fn() {
        process.kill(process.self())
        process.receive_forever(process.new_subject())
      },
    )
  let assert Error(creature_names.ReaderEnded(file:) as failure) = result
    as "a reader that dies is a failure"
  assert file == "/folder/en-US.bin"
  assert creature_names.describe(failure:)
    == "the reader of the client's text file /folder/en-US.bin ended before it answered"
  assert process.is_alive(process.self()) as "the caller lives"
}

pub fn a_timed_out_reader_is_killed_test() -> Nil {
  use <- owned_test.run(60_000)
  let pids = process.new_subject()
  let result =
    creature_names.read_within(
      file: "/folder/en-US.bin",
      within_ms: 1000,
      reader: fn() {
        process.send(pids, process.self())
        process.receive_forever(process.new_subject())
      },
    )
  assert result
    == Error(creature_names.TimedOut(file: "/folder/en-US.bin", within_ms: 1000))
  // The reader sends its pid as its first act and `read_within` has waited its whole deadline,
  // so the pid is in the mailbox; a reader that never ran in the deadline fails here by name and
  // does not hang the test.
  let reader =
    already_there.message(
      from: pids,
      because: "the reader sent its pid before it blocked and read_within waited its whole deadline",
    )
  assert !process.is_alive(reader)
    as "the reader is dead when read_within returns"
}
