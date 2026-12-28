//// The save of a player report (0x06C5) on the real store, against a migrated database of the
//// test's own (`test/support/database_support.gleam`), and the ignore entry that follows a report
//// with the ignore bit. Expected values come from these places.
//// - `priv/migrations/0096_support_report_player.sql`: a report of kind player holds the reported
////   character (its key cleared when that character is deleted), a reason of 0 to 3, a source of
////   0 to 11, the days from now of the report's time and the ignore bit, and a text of up to 501
////   characters (the longest chat line, which a chat report holds) that may be empty; each check
////   is named below.
//// - The store's contract in the doc comments of `SupportRequest` and `SupportAnswer`
////   (`genesis_prime/platform/store/store`): the answer is the new row's id, or the name of the
////   check or key that refused the row; the unit id the client sent as 0 is stored absent.
//// - `opcode.0x6c5` in `client-facts.toml`: the client adds no ignore entry itself and sends the
////   ignore bit, so the entry is the server's part. The entry is the one the friendship rule adds
////   for the client's own add of an ignore by identity (`opcode.0x3b3`, type 1): the same
////   request, the same refusals and the same frames.

import character/world_entry_support
import genesis_prime/character/character.{type State}
import genesis_prime/character/character_ask
import genesis_prime/character/character_out.{type Out, Ask}
import genesis_prime/character/character_rule
import genesis_prime/character/character_settings.{type Rules}
import genesis_prime/character/message as character_message
import genesis_prime/character/support/report
import genesis_prime/data/message/player_report.{PlayerReport}
import genesis_prime/platform/store/store
import gleam/list
import gleam/option.{None, Some}
import gleam/string
import platform/store/account_store_support.{type Store}
import support/character_rule_driver_support as driver
import support/friendship_support
import support/support_report_store_support as db
import tools/owned_test

const reported_character_exists = "support_report_reported_character_exists"

const reason_known = "support_report_reason_known"

const source_known = "support_report_source_known"

const text_fits = "support_report_text_fits"

const ignore_number = 1

/// A report from `mine` of the character `reported` with this reason, source and text, the
/// values of a report made on a unit.
fn report_request(
  mine mine: Int,
  reported reported: Int,
  reason reason: Int,
  source source: Int,
  text text: String,
) -> store.SupportRequest {
  store.SavePlayerReport(
    character_id: store.character_id(mine),
    reported_character_id: store.character_id(reported),
    reason:,
    source:,
    unit_id: Some(4_000_001),
    days_from_now: -1.5,
    ignore_permanently: True,
    text:,
  )
}

pub fn player_report_stored_test() -> Nil {
  use <- owned_test.run(60_000)
  let store = account_store_support.start_store(pool_size: 2)
  let #(_account, mine, theirs) =
    account_store_support.two_characters(store:, class_id: 1)
  let assert store.ReportSaved(report_id:) =
    db.save(
      store:,
      request: report_request(
        mine:,
        reported: theirs,
        reason: 2,
        source: 4,
        text: "Moves through walls",
      ),
    )
    as "a report of a character that exists is saved"
  assert db.player_rows(pool: store.pool)
    == [
      db.PlayerRow(
        report_id:,
        character_id: Some(mine),
        reported_character_id: Some(theirs),
        reason: 2,
        source: 4,
        unit_id: Some(4_000_001),
        days_from_now: -1.5,
        ignore_permanently: True,
        text: "Moves through walls",
      ),
    ]
    as "one row holds the reporter, the reported character, the reason, the source, the unit, the days, the ignore bit and the text"
  assert list.length(db.rows(pool: store.pool)) == 1
    as "the report is a row of the table the bug reports and the suggestions use, of the kind player"
  // A report with no text and no unit, as the client sends one made on a name or a unit.
  let assert store.ReportSaved(second) =
    db.save(
      store:,
      request: store.SavePlayerReport(
        character_id: store.character_id(mine),
        reported_character_id: store.character_id(theirs),
        reason: 0,
        source: 0,
        unit_id: None,
        days_from_now: 0.0,
        ignore_permanently: False,
        text: "",
      ),
    )
    as "a report with an empty text and no unit is saved"
  assert second != report_id as "each report is a row of its own"
  let assert [_, row] = db.player_rows(pool: store.pool)
  assert row.unit_id == None && row.text == "" && !row.ignore_permanently
    as "the unit the client sent as 0 is absent and the empty text is kept"
  // A character that does not exist is refused by the table's key, the reason and the source by
  // their checks, and a text over 501 characters by the text's check.
  assert db.save(
      store:,
      request: report_request(
        mine:,
        reported: theirs + 1000,
        reason: 2,
        source: 4,
        text: "Moves through walls",
      ),
    )
    == store.ReportRefused(constraint: reported_character_exists)
    as "a report of a character that does not exist is refused by the key"
  assert db.save(
      store:,
      request: report_request(
        mine:,
        reported: theirs,
        reason: 4,
        source: 4,
        text: "Moves through walls",
      ),
    )
    == store.ReportRefused(constraint: reason_known)
    as "a reason above 3 is refused by the table"
  assert db.save(
      store:,
      request: report_request(
        mine:,
        reported: theirs,
        reason: 2,
        source: 12,
        text: "Moves through walls",
      ),
    )
    == store.ReportRefused(constraint: source_known)
    as "a source above 11 is refused by the table"
  assert db.save(
      store:,
      request: report_request(
        mine:,
        reported: theirs,
        reason: 2,
        source: 4,
        text: string.repeat("a", 502),
      ),
    )
    == store.ReportRefused(constraint: text_fits)
    as "a text over 501 characters is refused by the table"
  assert list.length(db.player_rows(pool: store.pool)) == 2
    as "a refused report writes no row"
  let assert store.ReportSaved(_) =
    db.save(
      store:,
      request: report_request(
        mine:,
        reported: theirs,
        reason: 0,
        source: 5,
        text: string.repeat("a", 501),
      ),
    )
    as "a text of 501 characters, the longest chat line, is saved by the table"
  account_store_support.stop(store)
}

/// The character `mine` of the account, held as the rule holds it: the login's epoch and the
/// account.
fn held(
  store store: Store,
  account account: store.AccountId,
  mine mine: Int,
) -> #(State, Rules) {
  let epoch =
    account_store_support.login_epoch(
      store:,
      account:,
      character_id: store.character_id(mine),
    )
  let #(player, rules) = driver.a_medic_at(level: 3)
  #(
    character.State(
      ..player.character,
      character_id: store.character_id(mine),
      saves: character.Saves(..player.character.saves, session_epoch: epoch),
    ),
    character_settings.Rules(..rules, account_id: account),
  )
}

/// The rule's step on the client's report of `theirs`, with the ignore bit as given.
fn reported(
  state state: State,
  rules rules: Rules,
  theirs theirs: Int,
  ignore ignore: Int,
) -> #(State, List(Out)) {
  character_rule.step(
    state:,
    rules:,
    now: world_entry_support.now(),
    message: character_message.ReportAsked(
      asked: report.ReportsPlayer(message: PlayerReport(
        realm_id: friendship_support.realm(),
        character_id: theirs,
        reason: 0,
        source: 4,
        text: "",
        context_id: 0,
        days_from_now: 0,
        ignore_permanently: ignore,
      )),
      own_realm: friendship_support.realm(),
    ),
  )
}

/// The single ask the outs make, carried out on the real store, and the rule's step on its answer.
fn carried_out(
  store store: Store,
  state state: State,
  rules rules: Rules,
  outs outs: List(Out),
) -> #(State, List(Out)) {
  let assert [Ask(request:, ..)] = list.filter(outs, is_ask)
    as "the rule asks the store once"
  let answer = account_store_support.ask(store:, request:)
  character_rule.step(
    state:,
    rules:,
    now: world_entry_support.now(),
    message: character_message.Answered(outcome: character_ask.Answered(answer:)),
  )
}

fn is_ask(out: Out) -> Bool {
  case out {
    Ask(..) -> True
    _ -> False
  }
}

pub fn player_report_with_the_ignore_bit_adds_a_server_side_ignore_test() -> Nil {
  use <- owned_test.run(60_000)
  let store = account_store_support.start_store(pool_size: 2)
  let #(account, mine, theirs) =
    account_store_support.two_characters(store:, class_id: 1)
  let #(state, rules) = held(store:, account:, mine:)
  // A report without the ignore bit saves the row and adds no entry.
  let #(state, outs) = reported(state:, rules:, theirs:, ignore: 0)
  let #(state, after) = carried_out(store:, state:, rules:, outs:)
  assert list.filter(after, is_ask) == []
    as "a report without the ignore bit asks nothing after the save"
  assert account_store_support.friendships_of(
      pool: store.pool,
      character_id: mine,
    )
    == []
    as "a report without the ignore bit adds no entry"
  // A report with the ignore bit saves the row, and then the rule asks for the ignore entry of the
  // reported character, which the real store writes.
  let #(state, outs) = reported(state:, rules:, theirs:, ignore: 1)
  let #(state, after) = carried_out(store:, state:, rules:, outs:)
  let assert [Ask(kind: character_ask.Listing(..), ..)] =
    list.filter(after, is_ask)
    as "the save is followed by the write of an ignore entry"
  let #(state, _) = carried_out(store:, state:, rules:, outs: after)
  let assert [entry] =
    account_store_support.friendships_of(pool: store.pool, character_id: mine)
    as "the real store holds one entry of the reporter"
  assert entry.other_character_id == theirs
    && entry.friendship_type == ignore_number
    as "the entry ignores the reported character"
  assert list.map(state.friendships, fn(held) { held.other_character_id })
    == [theirs]
    as "the character's held list has the entry too, so the client is told"
  assert list.length(db.player_rows(pool: store.pool)) == 2
    as "both reports are saved"
  // The same report again finds the entry held, and the rule tells the client as it does for an
  // add of an ignore the character holds.
  let #(state, outs) = reported(state:, rules:, theirs:, ignore: 1)
  let #(_state, after) = carried_out(store:, state:, rules:, outs:)
  assert list.filter(after, is_ask) == []
    as "a report of a player already ignored asks no second write"
  assert list.length(account_store_support.friendships_of(
      pool: store.pool,
      character_id: mine,
    ))
    == 1
    as "a second report adds no second entry"
  account_store_support.stop(store)
}
