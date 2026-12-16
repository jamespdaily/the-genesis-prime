//// What a grant of a title does (`title_grant.decide`) and what the coverage measure says the
//// titles leave out (`title_grant.gaps`). Expected values come from these places.
//// - `0x1403d6d10` (`IsOwnedTitleHeld`): the client holds an entry only until its remaining time
////   ends when the title's CharacterTitle row has a `lifeTimeSeconds` above 0 (the clock must stay
////   below the receipt time plus the remaining time, so the end itself is expired). The store keeps
////   the receipt time, so a grant takes such a row and the 0x18B entry carries the time left
////   (`opcode.0x18b.remaining_unit`: milliseconds, counted from when the client reads the
////   message). The rule reads the column of the table, not a list of ids. The committed rows (`table_rows -- CharacterTitle`): 427 rows, 11
////   with a lifetime (ids 4, 5, 6, 7, 8, 11, 12, 13, 14, 15 and 46) and 416 without; ids 1, 2 and
////   3 have none; the highest id is 440.
//// - `opcode.0x18a`: the client's entry has a revoked bit, and a revoked title is still an entry
////   it holds, so a grant of a title the character holds (revoked or not) changes nothing, and a
////   revoke is sent only for a title the character owns and has not had revoked
////   (`opcode.0x18a.alert_text`: the client marks only a title already in its set).
//// - The cases are the issue's case table; the names of the outcomes are this project's.

import genesis_prime/character/title_grant.{
  AlreadyOwned, Expired, Granted, NoSuchTitle,
}
import genesis_prime/data/message/owned_title_entry.{OwnedTitleEntry}
import genesis_prime/data/table/character_title
import genesis_prime/platform/store/store.{type HeldTitle, HeldTitle}
import gleam/int
import gleam/list
import gleam/string
import support/character_tables
import tools/coverage/gaps
import tools/owned_test
import unitest

pub fn a_grant_is_new_owned_unknown_or_timed_by_the_tables_test() -> Nil {
  use <- owned_test.run(60_000)
  let tables = character_tables.shared()
  let decide = fn(owned, title_id) {
    title_grant.decide(tables:, owned:, title_id:)
  }
  assert decide([], 1) == Granted
    as "a title with a row and no lifetime that the character does not own is granted"
  assert decide(
      [HeldTitle(title_id: 3, revoked: False, received_unix_seconds: 0)],
      1,
    )
    == Granted
    as "a title is new whatever else the character owns"
  assert decide(
      [HeldTitle(title_id: 1, revoked: False, received_unix_seconds: 0)],
      1,
    )
    == AlreadyOwned
    as "a title the character owns is not granted again"
  assert decide(
      [HeldTitle(title_id: 1, revoked: True, received_unix_seconds: 0)],
      1,
    )
    == AlreadyOwned
    as "a revoked entry is an owned one: the grant changes nothing, as the earn of a revoked title leaves it revoked, the server's own marked guess"
  assert decide([], 0) == NoSuchTitle as "id 0 has no CharacterTitle row"
  assert decide([], 441) == NoSuchTitle
    as "an id past the table's highest has no row"
  assert decide([], 16_384) == NoSuchTitle
    as "an id past the 14 bits the client's messages carry has no row"
  assert decide([], -5) == NoSuchTitle as "a negative number has no row"
  let forty_digits = 1_234_567_890_123_456_789_012_345_678_901_234_567_890
  assert string.length(int.to_string(forty_digits)) == 40
    as "the number is 40 digits"
  assert decide([], forty_digits) == NoSuchTitle
    as "a number of 40 digits has no row, and is no overflow"
  let rows = character_title.all(tables)
  let timed = list.filter(rows, fn(row) { row.life_time_seconds > 0 })
  assert list.length(timed) == 11
    as "the table has 11 rows with a lifetime, the count the coverage measure states"
  list.each(timed, fn(row) {
    assert decide([], row.id) == Granted
      as {
        "title "
        <> int.to_string(row.id)
        <> " has a lifetime of "
        <> int.to_string(row.life_time_seconds)
        <> " seconds, which the client counts itself, so it is granted"
      }
  })
  let untimed = list.filter(rows, fn(row) { row.life_time_seconds == 0 })
  assert list.length(untimed) == 416 as "the other 416 rows have no lifetime"
  list.each(untimed, fn(row) {
    assert decide([], row.id) == Granted
      as {
        "title "
        <> int.to_string(row.id)
        <> " has no lifetime, so it is granted"
      }
  })
}

pub fn the_title_gaps_are_listed_with_their_reason_test() -> Nil {
  use <- owned_test.run(10_000)
  use <- unitest.tags(["registry", "coverage", "gaps"])
  let entered = title_grant.gaps()
  let printed = list.map(gaps.registry(), fn(entry) { entry.missing })
  let rows = [
    #(
      "a shown title that is later revoked or expires",
      "nothing takes it off the unit, so it stays shown until the player chooses again",
    ),
    #(
      "a grant of a title the character owns, revoked or not",
      "the server sends nothing and a development command tells the player the title is held",
    ),
    #(
      "a title whose lifetime ran out is not granted again",
      "the stored row stays and the server sends no 0x18A for it",
    ),
  ]
  list.each(rows, fn(row) {
    let #(subject, reason) = row
    let assert Ok(entry) =
      list.find(entered, fn(entry) {
        string.contains(entry.missing, subject)
        && string.contains(entry.missing, reason)
      })
      as {
        "title_grant.gaps() names " <> subject <> " with its reason: " <> reason
      }
    assert entry.area == "Titles" as "the entry is under the titles' area"
    assert list.contains(printed, entry.missing)
      as { subject <> ": the coverage measure prints it" }
  })
  assert list.length(entered) == 3
    as "the titles' gaps are these three: a lifetime and a revoke are no gap, a lifetime that ran out is"
  assert !list.any(entered, fn(entry) {
    string.contains(entry.missing, "titles with a lifetime")
    || string.contains(entry.missing, "taking a title back")
  })
    as "no gap names a lifetime title or taking a title back: both are built"
  let assert Ok(checker) =
    list.find(printed, fn(line) {
      string.contains(line, "a player's owned titles (type 288)")
    })
    as "the prerequisite checker's gap on type 288 is printed"
  assert string.contains(
    checker,
    "the checker reads an empty set while the character holds saved titles",
  )
    as "and says the checker's set is empty while the character holds saved titles"
}

const received = 1_745_526_400

fn entries_at(
  held held: List(HeldTitle),
  now_unix_seconds now_unix_seconds: Int,
) -> title_grant.Entries {
  title_grant.entries(
    tables: character_tables.shared(),
    held:,
    now_unix_seconds:,
  )
}

pub fn a_lifetime_title_is_sent_with_its_remaining_time_and_left_out_when_expired_test() -> Nil {
  use <- owned_test.run(60_000)
  let timed =
    list.filter(character_title.all(character_tables.shared()), fn(row) {
      row.life_time_seconds > 0
    })
  assert list.map(timed, fn(row) { #(row.id, row.life_time_seconds) })
    == [
      #(4, 120),
      #(5, 15),
      #(6, 10),
      #(7, 60),
      #(8, 300),
      #(11, 300),
      #(12, 300),
      #(13, 300),
      #(14, 300),
      #(15, 300),
      #(46, 600),
    ]
    as "the 11 real rows with a lifetime, and their lifeTimeSeconds"
  list.each(timed, fn(row) {
    let id = row.id
    let life = row.life_time_seconds
    let held = [
      HeldTitle(title_id: id, revoked: False, received_unix_seconds: received),
    ]
    let named = "title " <> int.to_string(id) <> ": "
    let entry = fn(remaining_ms) {
      OwnedTitleEntry(
        title_id: id,
        revoked: 0,
        scheduled: 0,
        remaining_time: remaining_ms,
      )
    }
    assert entries_at(held:, now_unix_seconds: received).sent
      == [entry(life * 1000)]
      as { named <> "at the grant the whole lifetime is left, in milliseconds" }
    assert entries_at(held:, now_unix_seconds: received - 1000).sent
      == [entry(life * 1000)]
      as {
        named
        <> "a receipt later than the clock, which a clock stepped back makes, leaves the lifetime at most: the client counts the lifetime from the entry it reads"
      }
    assert entries_at(held:, now_unix_seconds: received + life - 1)
      == title_grant.Entries(sent: [entry(1000)], left_out: [])
      as { named <> "one second before the end 1000 ms are left" }
    assert entries_at(held:, now_unix_seconds: received + life)
      == title_grant.Entries(sent: [], left_out: [#(id, Expired(life))])
      as {
        named
        <> "at the end the title is expired: the client holds it only while its clock is below the end (IsOwnedTitleHeld)"
      }
    assert entries_at(held:, now_unix_seconds: received + life + 1)
      == title_grant.Entries(sent: [], left_out: [#(id, Expired(life))])
      as { named <> "after the end it is left out and named" }
  })
  let revoked = [
    HeldTitle(title_id: 4, revoked: True, received_unix_seconds: received),
  ]
  assert entries_at(held: revoked, now_unix_seconds: received + 20).sent
    == [
      OwnedTitleEntry(
        title_id: 4,
        revoked: 1,
        scheduled: 0,
        remaining_time: 100_000,
      ),
    ]
    as "a revoked title that has time left is sent revoked, with its remaining time"
  let mixed = [
    HeldTitle(title_id: 1, revoked: False, received_unix_seconds: 0),
    HeldTitle(title_id: 4, revoked: False, received_unix_seconds: received),
  ]
  assert entries_at(held: mixed, now_unix_seconds: received + 500).sent
    == [
      OwnedTitleEntry(title_id: 1, revoked: 0, scheduled: 0, remaining_time: 0),
    ]
    as "a title with no lifetime keeps remaining time 0 and no end, whatever the clock says"
}
