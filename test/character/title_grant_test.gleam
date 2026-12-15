//// What a grant of a title does (`title_grant.decide`) and what the coverage measure says the
//// titles leave out (`title_grant.gaps`). Expected values come from these places.
//// - `0x1403d6d10` (`IsOwnedTitleHeld`): the client holds an entry only until its remaining time
////   ends when the title's CharacterTitle row has a `lifeTimeSeconds` above 0, and the store keeps
////   no remaining time, so the grant leaves such a row alone. The rule reads the column of the
////   table, not a list of ids. The committed rows (`table_rows -- CharacterTitle`): 427 rows, 11
////   with a lifetime (ids 4, 5, 6, 7, 8, 11, 12, 13, 14, 15 and 46) and 416 without; ids 1, 2 and
////   3 have none; the highest id is 440.
//// - `opcode.0x18a`: the client's entry has a revoked bit, and a revoked title is still an entry
////   it holds, so a grant of a title the character holds (revoked or not) changes nothing: no step
////   revokes a title.
//// - The cases are the issue's case table; the names of the outcomes are this project's.

import genesis_prime/character/title_grant.{
  AlreadyOwned, Granted, HasALifetime, NoSuchTitle,
}
import genesis_prime/data/table/character_title
import genesis_prime/platform/store/store.{HeldTitle}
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
  assert decide([HeldTitle(title_id: 3, revoked: False)], 1) == Granted
    as "a title is new whatever else the character owns"
  assert decide([HeldTitle(title_id: 1, revoked: False)], 1) == AlreadyOwned
    as "a title the character owns is not granted again"
  assert decide([HeldTitle(title_id: 1, revoked: True)], 1) == AlreadyOwned
    as "a revoked entry is an owned one: the grant changes nothing, as no step takes a title back"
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
    assert decide([], row.id) == HasALifetime
      as {
        "title "
        <> int.to_string(row.id)
        <> " has a lifetime of "
        <> int.to_string(row.life_time_seconds)
        <> " seconds, so it is not granted"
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
  let timed =
    list.filter(character_title.all(character_tables.shared()), fn(row) {
      row.life_time_seconds > 0
    })
    |> list.length
  let rows = [
    #(
      "titles with a lifetime (",
      int.to_string(timed)
        <> " CharacterTitle rows): a grant refuses them and the entry list leaves them out, since the store keeps no remaining time",
    ),
    #(
      "taking a title back",
      "nothing sets a saved title's revoked flag, and a grant always sends revoked 0",
    ),
    #(
      "a shown title that is later revoked or expires",
      "nothing takes it off the unit, so it stays shown until the player chooses again",
    ),
    #(
      "a grant of a title the character owns",
      "the server sends nothing and tells the player the title is held",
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
  assert list.length(entered) == 4
    as "the titles' gaps are these four: nothing else is left out"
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
