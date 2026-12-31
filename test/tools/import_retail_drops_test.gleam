//// The drop import's writes (`tools/retail_drop_import`) over a database of the test's own,
//// planted with spawn rows. Expected values come from these places.
//// - The import's header and the spell importer it follows (`tools/import_retail_record`):
////   a run records itself, retires the lists it no longer produces or has changed and writes
////   the rest in one transaction; a second run of the same input retires and writes nothing
////   but still records itself; a read that writes fewer lists than half of the active
////   `retail_record` lists is refused unless `--accept-smaller-read`; a spawn table with no
////   row of unit type 0 or 13 refuses the run (`creature_unit_type`).
//// - A list is the same when its creature, page address, capture stamp, version, kills and
////   its set of (item, drops) are the same; lists of another source are never counted or
////   touched, and a creature that holds an active one gets no list of the run, which names it
////   and writes the rest (the table holds one active list for each creature).
//// - A refused file or a failed write leaves the tables as they were: one transaction.
//// - The migrated database holds hand-written lists, of source `server_choice` and no run
////   (`priv/migrations/0072_coldburrow_xenobreeder.sql`, `0183_quest_start_drops.sql`,
////   `0188_skeech_hag_drops.sql`): the importer's queries
////   (`retire_lists.sql`, `active_lists.sql`) own only `retail_record` lists, and the table's
////   check `creature_drop_list_only_a_retail_record_has_a_run` keeps a list of another source
////   free of a run.

import gleam/dict
import gleam/int
import gleam/list
import gleam/option.{None, Some}
import gleam/string
import support/content_support
import support/database_support
import support/retail_drops_support as support
import tools/dev_database
import tools/jabbithole_page
import tools/owned_test
import tools/retail_creature_drops
import tools/retail_drop_import.{Counts, DryRun, Write}

const ant = 101

const bee = 102

const cat = 103

/// A creature with a list of another source, which has no spawn and no page.
const dog = 104

/// The Skeech Hag (Creature2 26620), whose list a migration writes by hand.
const skeech_hag = 26_620

fn context() -> retail_creature_drops.Inputs {
  support.context(creatures: [#(ant, "Ant"), #(bee, "Bee"), #(cat, "Cat")])
}

fn planted() -> String {
  let database = database_support.new_database(on: database_support.shared())
  support.plant_spawns(database:, spawns: [
    #(ant, 0, 100),
    #(bee, 0, 100),
    #(cat, 13, 100),
  ])
  database
}

fn run(
  database database: String,
  pages pages: List(support.Page),
  mode mode: retail_drop_import.Mode,
) -> Result(retail_drop_import.Done, retail_drop_import.Failure) {
  retail_drop_import.run(
    db: content_support.connect(database:),
    text: support.file(pages:),
    context: context(),
    mode:,
  )
}

fn number(database database: String, sql sql: String) -> Int {
  content_support.count(database:, sql:)
}

/// The lists the importer owns: those of source `retail_record`. A migrated database also holds
/// hand-written lists (source `server_choice`), which no run counts or touches.
fn lists(database database: String) -> Int {
  number(
    database:,
    sql: "select count(*) from creature_drop_list where source = 'retail_record'",
  )
}

fn active(database database: String) -> Int {
  number(
    database:,
    sql: "select count(*) from creature_drop_list where source = 'retail_record' and retired_by_import is null",
  )
}

/// How many lists written by hand (the Xenobreeder's and the eight of the quest start items) no
/// run has retired and no run wrote.
fn hand_written_lists(database database: String) -> Int {
  number(
    database:,
    sql: "select count(*) from creature_drop_list where creature_id in (36884, "
      <> content_support.start_drop_creatures
      <> ") and source = 'server_choice' and import_id is null and retired_by_import is null",
  )
}

fn runs(database database: String) -> Int {
  number(database:, sql: "select count(*) from retail_drop_import")
}

fn counts_of(done: retail_drop_import.Done) -> retail_drop_import.Counts {
  done.counts
}

pub fn the_import_writes_retires_and_keeps_lists_test() -> Nil {
  use <- owned_test.run(60_000)
  let database = planted()
  let write = Write(accept_smaller: False)
  let both = [
    support.listed_page(name: "Ant", url: "page/ant", drops: 4),
    support.listed_page(name: "Bee", url: "page/bee", drops: 3),
    support.listed_page(name: "Cat", url: "page/cat", drops: 2),
  ]
  // the first run adds the three lists and records itself
  let assert Ok(first) = run(database:, pages: both, mode: write)
    as "the first run finishes"
  assert counts_of(first)
    == Counts(inserted: 3, changed: 0, retired: 0, unchanged: 0)
    as "three new lists"
  assert lists(database:) == 3 && runs(database:) == 1
    as "three lists and one run are in the tables"
  assert number(
      database:,
      sql: "select lists_added * 100 + lists_retired * 10 + lists_kept from retail_drop_import",
    )
    == 300
    as "the run records three added, none retired, none kept"
  assert number(
      database:,
      sql: "select count(*) from creature_drop where source = 'retail_record' and kills = 10",
    )
    == 3
    as "each list's row has the source retail_record and the page's kills"
  // a second run of the same input adds and retires nothing
  let assert Ok(second) = run(database:, pages: both, mode: write)
  assert counts_of(second)
    == Counts(inserted: 0, changed: 0, retired: 0, unchanged: 3)
    as "the second run keeps all three lists"
  assert lists(database:) == 3 as "and adds no list"
  assert runs(database:) == 2 as "it still records itself"
  // a changed weight retires the list and writes a new one
  let heavier = [
    support.listed_page(name: "Ant", url: "page/ant", drops: 5),
    support.listed_page(name: "Bee", url: "page/bee", drops: 3),
    support.listed_page(name: "Cat", url: "page/cat", drops: 2),
  ]
  let assert Ok(third) = run(database:, pages: heavier, mode: write)
  assert counts_of(third)
    == Counts(inserted: 0, changed: 1, retired: 0, unchanged: 2)
    as "one list changed"
  assert lists(database:) == 4 && active(database:) == 3
    as "the old list is retired and a new one written"
  assert number(
      database:,
      sql: "select count(*) from creature_drop_list where creature_id = 101 and retired_by_import is not null",
    )
    == 1
    as "the retired list is the creature's old one"
  // a changed page address, capture or version with equal weights does the same
  let moved = [
    support.listed_page(name: "Ant", url: "page/ant-moved", drops: 5),
    support.listed_page(name: "Bee", url: "page/bee", drops: 3),
    support.listed_page(name: "Cat", url: "page/cat", drops: 2),
  ]
  let assert Ok(fourth) = run(database:, pages: moved, mode: write)
  assert counts_of(fourth).changed == 1 as "a new page address changes the list"
  assert number(
      database:,
      sql: "select count(*) from creature_drop_list where creature_id = 101 and retired_by_import is null and page_url = 'page/ant-moved'",
    )
    == 1
    as "the new list carries the new address"
  let recaptured = [
    support.Page(
      ..support.listed_page(name: "Ant", url: "page/ant-moved", drops: 5),
      captured: "20180101000000",
    ),
    support.listed_page(name: "Bee", url: "page/bee", drops: 3),
    support.listed_page(name: "Cat", url: "page/cat", drops: 2),
  ]
  let assert Ok(fifth) = run(database:, pages: recaptured, mode: write)
  assert counts_of(fifth).changed == 1 as "a new capture changes the list"
  let reversioned = [
    support.Page(
      ..support.listed_page(name: "Ant", url: "page/ant-moved", drops: 5),
      captured: "20180101000000",
      drops: Some([
        support.table(version: "Drop 4", rows: [support.drop(5001, 5, 10)]),
      ]),
    ),
    support.listed_page(name: "Bee", url: "page/bee", drops: 3),
    support.listed_page(name: "Cat", url: "page/cat", drops: 2),
  ]
  let assert Ok(sixth) = run(database:, pages: reversioned, mode: write)
  assert counts_of(sixth).changed == 1 as "a new version changes the list"
  assert number(
      database:,
      sql: "select count(*) from creature_drop_list where creature_id = 101 and retired_by_import is null and version = 'Drop 4' and captured = '20180101000000'",
    )
    == 1
    as "the new list carries the new version and capture"
  // a list of another source is neither counted nor touched
  content_support.change(
    database:,
    sql: "insert into creature_drop_list (creature_id, kills, page_url, captured, source) values ("
      <> int.to_string(dog)
      <> ", 10, 'u', '20170902095552', 'server_choice')",
  )
  // a read under half of the active retail_record lists is refused: 3 are active, 1 is written
  let only_bee = [support.listed_page(name: "Bee", url: "page/bee", drops: 3)]
  let before = lists(database:)
  let runs_before = runs(database:)
  let assert Error(retail_drop_import.ReadTooSmall(writing: 1, active: 3)) =
    run(database:, pages: only_bee, mode: write)
    as "one list written of the three retail lists active and the other source's list not counted"
  assert lists(database:) == before && runs(database:) == runs_before
    as "the refused read wrote nothing"
  // --accept-smaller-read lets it through and leaves the other source's list alone
  let assert Ok(_) =
    run(database:, pages: only_bee, mode: Write(accept_smaller: True))
    as "the smaller read is accepted"
  assert active(database:) == 1
    as "the Bee list stays and the Ant and Cat lists are retired"
  assert number(
      database:,
      sql: "select count(*) from creature_drop_list where creature_id = "
        <> int.to_string(dog)
        <> " and source = 'server_choice' and retired_by_import is null",
    )
    == 1
    as "the dog's list of another source is still active (the migrated hand-written lists are other creatures')"
  // --dry-run writes nothing
  let lists_before = lists(database:)
  let runs_before = runs(database:)
  let assert Ok(dry) = run(database:, pages: both, mode: DryRun)
    as "a dry run finishes"
  assert dry.run == None as "a dry run records no run"
  assert dry.counts.inserted == 2
    as "it counts the Ant and Cat lists it would add"
  assert lists(database:) == lists_before && runs(database:) == runs_before
    as "and writes nothing"
  // a spawn query with no row of type 0 or 13 refuses with nothing written
  let bare = database_support.new_database(on: database_support.shared())
  content_support.change(database: bare, sql: "delete from spawn")
  let assert Error(retail_drop_import.NoSpawns(groups_read: 0)) =
    run(database: bare, pages: both, mode: write)
    as "no spawn row of a fighting type refuses the run"
  assert lists(database: bare) == 0 && runs(database: bare) == 0
    as "nothing was written"
}

pub fn a_drop_import_run_leaves_the_xenobreeders_hand_written_list_active_and_uncounted_test() -> Nil {
  use <- owned_test.run(60_000)
  let database = planted()
  assert hand_written_lists(database:) == 9
    as "the migrated database holds the nine hand-written lists before any run"
  let write = Write(accept_smaller: False)
  let both = [
    support.listed_page(name: "Ant", url: "page/ant", drops: 4),
    support.listed_page(name: "Bee", url: "page/bee", drops: 3),
    support.listed_page(name: "Cat", url: "page/cat", drops: 2),
  ]
  let assert Ok(first) = run(database:, pages: both, mode: write)
    as "the first run finishes"
  assert counts_of(first)
    == Counts(inserted: 3, changed: 0, retired: 0, unchanged: 0)
    as "the run writes its three lists and counts no hand-written list among them"
  assert hand_written_lists(database:) == 9
    as "the hand-written lists are still active after the run"
  // a read of one list against three active ones is refused: the hand-written lists are not
  // among the active lists the refusal compares with
  let only_bee = [support.listed_page(name: "Bee", url: "page/bee", drops: 3)]
  let assert Error(retail_drop_import.ReadTooSmall(writing: 1, active: 3)) =
    run(database:, pages: only_bee, mode: write)
    as "writing 1 against 3 active retail_record lists, with no hand-written list counted"
  assert hand_written_lists(database:) == 9
    as "the refused read left the hand-written lists active"
  // an accepted smaller read retires the Ant and Cat lists and no hand-written one
  let assert Ok(smaller) =
    run(database:, pages: only_bee, mode: Write(accept_smaller: True))
    as "the smaller read is accepted"
  assert counts_of(smaller)
    == Counts(inserted: 0, changed: 0, retired: 2, unchanged: 1)
    as "the run retires the two lists it no longer produces and keeps Bee's"
  assert active(database:) == 1 && hand_written_lists(database:) == 9
    as "one retail_record list is active, and the hand-written lists are still active"
}

pub fn a_drop_import_leaves_the_skeech_hags_list_active_test() -> Nil {
  use <- owned_test.run(60_000)
  let database = database_support.new_database(on: database_support.shared())
  // a planted stand and a page, so the run would write the Hag a list if it held none
  support.plant_spawns(database:, spawns: [
    #(ant, 0, 100),
    #(skeech_hag, 0, 100),
  ])
  let assert Ok(done) =
    retail_drop_import.run(
      db: content_support.connect(database:),
      text: support.file(pages: [
        support.listed_page(name: "Ant", url: "page/ant", drops: 4),
        support.listed_page(name: "Skeech Hag", url: "page/hag", drops: 3),
      ]),
      context: support.context(creatures: [
        #(ant, "Ant"),
        #(skeech_hag, "Skeech Hag"),
      ]),
      mode: Write(accept_smaller: False),
    )
    as "the run finishes"
  assert counts_of(done)
    == Counts(inserted: 1, changed: 0, retired: 0, unchanged: 0)
    as "only the Ant's list is written"
  assert content_support.psql(
      database:,
      sql: "select string_agg(source || ' ' || page_url || ' ' || coalesce(retired_by_import::text, 'active'), ', ') from creature_drop_list where creature_id = 26620",
    )
    == "server_choice http://www.jabbithole.com/npcs/skeech-hag-59 active"
    as "the Hag holds the one hand-written list, still active"
  assert number(
      database:,
      sql: "select drops from creature_drop where item2_id = 15028 and list_id = "
        <> content_support.list_of(creature: skeech_hag),
    )
    == 659
    as "and the list still holds the head"
}

pub fn a_creature_with_a_list_of_another_source_is_left_out_and_the_rest_is_written_test() -> Nil {
  use <- owned_test.run(60_000)
  let database = planted()
  content_support.change(
    database:,
    sql: "insert into creature_drop_list (creature_id, kills, page_url, captured, source) values (102, 10, 'u', '20170902095552', 'server_choice')",
  )
  let pages = [
    support.listed_page(name: "Ant", url: "page/ant", drops: 4),
    support.listed_page(name: "Bee", url: "page/bee", drops: 3),
    support.listed_page(name: "Cat", url: "page/cat", drops: 2),
  ]
  let printed = fn(done, dry_run) {
    retail_drop_import.report(
      done:,
      names: dict.from_list([#(bee, "Bee")]),
      list_all: False,
      dry_run:,
    )
  }
  let left_out =
    "\nheld by a list of another source, not written: 1\n  102 Bee\n"
  let assert Ok(done) =
    run(database:, pages:, mode: Write(accept_smaller: False))
    as "the run is not refused"
  assert counts_of(done)
    == Counts(inserted: 2, changed: 0, retired: 0, unchanged: 0)
    as "the Ant and Cat lists are written"
  assert string.contains(printed(done, False), left_out)
    as "the run names Bee as left out"
  assert active(database:) == 2
    && number(
      database:,
      sql: "select count(*) from creature_drop_list where creature_id = 102",
    )
    == 1
    && number(
      database:,
      sql: "select count(*) from creature_drop_list where creature_id = 102 and source = 'server_choice' and retired_by_import is null",
    )
    == 1
    as "Bee keeps its one list, of the other source"
  let assert Ok(dry) = run(database:, pages:, mode: DryRun)
    as "a dry run finishes"
  assert dry.counts == Counts(inserted: 0, changed: 0, retired: 0, unchanged: 2)
    as "a dry run counts the two written lists, without Bee's"
  assert string.contains(printed(dry, True), left_out)
    as "and names Bee as left out, with the reason"
  // a second run keeps the two and leaves Bee out again
  let assert Ok(again) =
    run(database:, pages:, mode: Write(accept_smaller: False))
  assert counts_of(again)
    == Counts(inserted: 0, changed: 0, retired: 0, unchanged: 2)
    as "the second run keeps the two lists"
}

pub fn the_import_marks_exactly_the_rank_guess_lists_test() -> Nil {
  use <- owned_test.run(60_000)
  let database = planted()
  // Ant's page names its creature's own rank (difficulty 1 is Fodder); Bee's and Cat's name
  // another rank and no creature of the name fits better
  let agreeing =
    support.Page(
      ..support.listed_page(name: "Ant", url: "page/ant", drops: 4),
      rank: Some("Fodder"),
    )
  let pages = [
    agreeing,
    support.listed_page(name: "Bee", url: "page/bee", drops: 3),
    support.listed_page(name: "Cat", url: "page/cat", drops: 2),
  ]
  let assert Ok(done) =
    run(database:, pages:, mode: Write(accept_smaller: False))
    as "the run finishes"
  assert done.outcomes |> list.length == 3
  let marked = fn(creature) {
    number(
      database:,
      sql: "select count(*) from creature_drop_list where rank_guess and creature_id = "
        <> int.to_string(creature),
    )
  }
  assert marked(ant) == 0 as "the list of an agreeing page is not marked"
  assert marked(bee) == 1 && marked(cat) == 1
    as "the lists taken for a rank guess are marked"
  // a page that changes only its rank label replaces the list: the marker is part of the list
  let assert Ok(again) =
    run(database:, pages:, mode: Write(accept_smaller: False))
  assert counts_of(again)
    == Counts(inserted: 0, changed: 0, retired: 0, unchanged: 3)
    as "a second run keeps the marked lists"
  let flipped = [
    support.Page(..agreeing, rank: Some("Challenger")),
    ..list.drop(pages, 1)
  ]
  let assert Ok(third) =
    run(database:, pages: flipped, mode: Write(accept_smaller: False))
  assert counts_of(third)
    == Counts(inserted: 0, changed: 1, retired: 0, unchanged: 2)
    as "a list whose marker turns from false to true is a changed list"
  assert marked(ant) == 1 as "the new list of Ant is marked"
}

pub fn a_refused_read_or_a_failed_write_leaves_the_previous_import_whole_test() -> Nil {
  use <- owned_test.run(60_000)
  let database = planted()
  let write = Write(accept_smaller: False)
  let only_ant = [support.listed_page(name: "Ant", url: "page/ant", drops: 4)]
  let assert Ok(_) = run(database:, pages: only_ant, mode: write)
  let lists_before = lists(database:)
  let runs_before = runs(database:)
  // a malformed Drops line refuses the file: no run row, no list
  let malformed =
    support.file(pages: [
      support.listed_page(name: "Cat", url: "page/cat", drops: 2),
    ])
    <> "{\"zone\": 15, \"variant\": null, \"name\": \"Dog\", \"url\": \"u\", \"captured\": \"20170902095552\", \"info\": {}, \"tabs\": {\"Drops\": [{\"columns\": [], \"rows\": [{\"Name\": {\"id\": 5001}, \"Drop chance\": {\"text\": \"oops\", \"percent\": 1.0, \"drops\": 1, \"kills\": 10}}], \"version\": \"Drop 5\"}]}}\n"
  let assert Error(retail_drop_import.RecordRefused(jabbithole_page.Refusal(
    line: 2,
    ..,
  ))) =
    retail_drop_import.run(
      db: content_support.connect(database:),
      text: malformed,
      context: context(),
      mode: Write(accept_smaller: False),
    )
    as "the malformed Drops line refuses the file, naming its line"
  assert lists(database:) == lists_before && runs(database:) == runs_before
    as "the refused file wrote no run and no list"
  // a failure after the retire step: a check the test plants refuses Bee's list, so its
  // insert is refused after the Ant list was retired
  content_support.change(
    database:,
    sql: "alter table content.creature_drop_list add constraint the_test_refuses_bee check (creature_id <> 102)",
  )
  let active_before = active(database:)
  let runs_before = runs(database:)
  let only_bee = [support.listed_page(name: "Bee", url: "page/bee", drops: 3)]
  let assert Error(retail_drop_import.Database(dev_database.Refused(constraint:))) =
    run(database:, pages: only_bee, mode: Write(accept_smaller: True))
    as "the insert of Bee's list is refused by the table"
  assert constraint == "the_test_refuses_bee" as "the planted check names it"
  assert active(database:) == active_before
    as "the Ant list the run retired before the insert is not retired"
  assert runs(database:) == runs_before as "no run is recorded"
}
