//// The save of a bug report and of a suggestion on the real store, against a migrated database
//// of the test's own (`test/support/database_support.gleam`). Expected values come from these
//// places.
//// - `priv/migrations/0094_support_report.sql`: one row for each report, its character cleared
////   when the character is deleted, a bug report holding a subcategory and a suggestion holding
////   none, and a text of 1 to 500 characters, each check named below.
//// - The store's contract in the doc comments of `SupportRequest` and `SupportAnswer`
////   (`genesis_prime/platform/store/store`): a number the client sent as 0 is stored absent, and
////   the answer is the new row's id, or the name of the check that refused the row.
//// - `opcode.0x830` and `opcode.0x833` in `client-facts.toml`: the numbers a bug report holds
////   (a subcategory, a unit, a quest) and that a suggestion holds the text alone.

import genesis_prime/platform/store/store.{Select}
import gleam/list
import gleam/option.{None, Some}
import gleam/string
import platform/store/account_store_support
import support/support_report_store_support as db
import tools/owned_test

const text_fits = "support_report_text_fits"

const subcategory_by_kind = "support_report_subcategory_by_kind"

pub fn bug_report_stored_with_category_test() -> Nil {
  use <- owned_test.run(60_000)
  let store = account_store_support.start_store(pool_size: 2)
  let #(_account, mine, _theirs) =
    account_store_support.two_characters(store:, class_id: 1)
  let who = store.character_id(mine)
  let saved =
    db.save(
      store:,
      request: store.SaveReport(
        character_id: who,
        kind: store.BugKind,
        subcategory_id: Some(7),
        unit_id: Some(4_000_001),
        quest_id: Some(88),
        text: "The door does not open",
      ),
    )
  let assert store.ReportSaved(report_id:) = saved
    as "a report with a subcategory is saved"
  assert db.rows(pool: store.pool)
    == [
      db.Row(
        report_id:,
        kind: "bug",
        character_id: Some(mine),
        subcategory_id: Some(7),
        unit_id: Some(4_000_001),
        quest_id: Some(88),
        text: "The door does not open",
      ),
    ]
    as "one row holds the kind, the category and the numbers the client sent"
  // The numbers the client sent as 0 are stored as no value.
  let assert store.ReportSaved(second) =
    db.save(
      store:,
      request: store.SaveReport(
        character_id: who,
        kind: store.BugKind,
        subcategory_id: Some(1),
        unit_id: None,
        quest_id: None,
        text: string.repeat("a", 500),
      ),
    )
    as "a text of 500 characters is saved"
  assert second != report_id as "each report is a row of its own"
  let assert [_, row] = db.rows(pool: store.pool)
  assert row.unit_id == None && row.quest_id == None
    as "a unit and a quest the client left at 0 are absent"
  // The table's checks refuse a bug report with no category and a text over 500 characters.
  assert db.save(
      store:,
      request: store.SaveReport(
        character_id: who,
        kind: store.BugKind,
        subcategory_id: None,
        unit_id: None,
        quest_id: None,
        text: "No category",
      ),
    )
    == store.ReportRefused(constraint: subcategory_by_kind)
    as "a bug report without a category is refused by the table"
  assert db.save(
      store:,
      request: store.SaveReport(
        character_id: who,
        kind: store.BugKind,
        subcategory_id: Some(1),
        unit_id: None,
        quest_id: None,
        text: string.repeat("a", 501),
      ),
    )
    == store.ReportRefused(constraint: text_fits)
    as "a text over 500 characters is refused by the table"
  assert db.rows(pool: store.pool) |> list.length == 2
    as "a refused report writes no row"
  account_store_support.stop(store)
}

pub fn suggestion_stored_test() -> Nil {
  use <- owned_test.run(60_000)
  let store = account_store_support.start_store(pool_size: 2)
  let #(_account, mine, _theirs) =
    account_store_support.two_characters(store:, class_id: 1)
  let who = store.character_id(mine)
  let assert store.ReportSaved(report_id:) =
    db.save(
      store:,
      request: store.SaveReport(
        character_id: who,
        kind: store.SuggestionKind,
        subcategory_id: None,
        unit_id: None,
        quest_id: None,
        text: "Let me sit on benches",
      ),
    )
    as "a suggestion is saved"
  assert db.rows(pool: store.pool)
    == [
      db.Row(
        report_id:,
        kind: "suggestion",
        character_id: Some(mine),
        subcategory_id: None,
        unit_id: None,
        quest_id: None,
        text: "Let me sit on benches",
      ),
    ]
    as "one row holds the kind and the text, and no category"
  assert db.save(
      store:,
      request: store.SaveReport(
        character_id: who,
        kind: store.SuggestionKind,
        subcategory_id: Some(3),
        unit_id: None,
        quest_id: None,
        text: "With a category",
      ),
    )
    == store.ReportRefused(constraint: subcategory_by_kind)
    as "a suggestion holds no category, which the table's check keeps"
  assert db.save(
      store:,
      request: store.SaveReport(
        character_id: who,
        kind: store.SuggestionKind,
        subcategory_id: None,
        unit_id: None,
        quest_id: None,
        text: "",
      ),
    )
    == store.ReportRefused(constraint: text_fits)
    as "an empty text is refused by the table"
  account_store_support.stop(store)
}

pub fn report_outlives_its_deleted_character_test() -> Nil {
  use <- owned_test.run(60_000)
  let store = account_store_support.start_store(pool_size: 2)
  let #(account, mine, theirs) =
    account_store_support.two_characters(store:, class_id: 1)
  let assert store.ReportSaved(report_id:) =
    db.save(
      store:,
      request: store.SaveReport(
        character_id: store.character_id(theirs),
        kind: store.SuggestionKind,
        subcategory_id: None,
        unit_id: None,
        quest_id: None,
        text: "Written before the delete",
      ),
    )
    as "a suggestion of the character is saved"
  let assert store.ReportSaved(_) =
    db.save(
      store:,
      request: store.SaveReport(
        character_id: store.character_id(mine),
        kind: store.SuggestionKind,
        subcategory_id: None,
        unit_id: None,
        quest_id: None,
        text: "Written by the one that stays",
      ),
    )
    as "a suggestion of the other character is saved"
  let assert store.ForSelect(store.Deleted(store.CharacterDeleted)) =
    account_store_support.ask(
      store:,
      request: Select(store.DeleteCharacter(account, store.character_id(theirs))),
    )
    as "the account's character is deleted"
  let assert [deleted, kept] = db.rows(pool: store.pool)
    as "both rows stay after the delete"
  assert deleted.report_id == report_id && deleted.character_id == None
    as "the deleted character's report stays with its character cleared"
  assert deleted.text == "Written before the delete"
    as "the report keeps its text"
  assert kept.character_id == Some(mine)
    as "the other character's report keeps its character"
  account_store_support.stop(store)
}
