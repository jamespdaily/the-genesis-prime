//// The day's rotation essence the server tells the client (`genesis_prime/character/reward/reward_rotation`,
//// message 0x07CA). Expected values come from these places.
//// - `opcode.0x7ca`: an entry is its own id, a RewardRotationContent id, the days it lasts from
////   now, a list kind (2 is a RewardRotationEssence row) and the row id. `opcode.0x7ca.row_id`: the
////   client reads the row's `accountCurrencyTypeId`, so any row of the currency serves.
////   `opcode.0x7ca.entry_id`: the id only refuses a repeat in the same content and kind list, even
////   when the held entry expired, so a replacement needs a new id. `opcode.0x7ca.expiry`: the end is
////   the time of the message plus the days.
//// - `Quest2Reward.quest2RewardTypeId.10.rotation`: a type 10 reward lists the essence of the
////   unexpired kind 2 entries of its zone's content, and only one entry and no kind 3 entry gives
////   the row's own amount. `0x140638ad0` is the client's list.
//// - The committed rows: RewardRotationEssence ids 5 to 24 over AccountCurrencyType 15, 16, 17 and 18
////   in turn (so the lowest row of each currency is 5, 6, 7 and 8), all with `minPlayerLevel` 50;
////   RewardRotationContent ids 41 to 44 are `contentTypeEnum` 2, and no other content is read by a
////   zone; quest 7068's type 10 row is 9761 (24) in zone 1784 (content 41) and quest 8859's is 9829
////   (240) in a zone of content 43.
//// - The pick is the server's marked guess (`rotation_essence_reward.picked`): day `reset / 86_400`
////   of the pool, the same function the grant reads. The entry id and the days are guesses too: the
////   id is the Unix second the period began, the days are the time left to the next reset.
//// - Floats are compared at the 32-bit width the client reads them in, to 1.0e-6 of a day.

import genesis_prime/character/quest/rotation_essence_reward
import genesis_prime/character/reward/reward_rotation
import genesis_prime/data/message/float32
import genesis_prime/data/message/reward_rotation as reward_rotation_message
import genesis_prime/data/message/reward_rotation_entry.{
  type RewardRotationEntry,
}
import genesis_prime/data/table/id.{
  Quest2Id, Quest2RewardId, RewardRotationEssenceId, WorldZoneId,
}
import genesis_prime/data/table/loader/store as table_store
import genesis_prime/data/table/quest2
import genesis_prime/data/table/quest2_reward
import genesis_prime/data/table/reward_rotation_essence
import genesis_prime/data/table/world_zone
import genesis_prime/platform/socket/frame.{Frame}
import genesis_prime/platform/store/store.{AccountCurrencyChange}
import gleam/float
import gleam/int
import gleam/list
import gleam/result
import gleam/string
import support/fixture_tables
import support/planted_table.{Integer}
import tools/coverage/gaps
import tools/owned_test
import unitest

const day = 86_400

const day_ms = 86_400_000

/// The contents of RewardRotationContent whose `contentTypeEnum` is 2.
const type_2_contents = [41, 42, 43, 44]

/// The reset of day 4 of the clock, the first of a cycle of the pool's four currencies.
const first_cycle_day = 4

fn entries_of(
  tables tables: table_store.Tables,
  level level: Int,
  told_reset told_reset: Int,
  ms_left ms_left: Int,
  content_type content_type: Int,
) -> List(RewardRotationEntry) {
  reward_rotation.entries(tables:, level:, told_reset:, ms_left:, content_type:)
}

/// The days of an entry as the float the client reads.
fn days_of(entry: RewardRotationEntry) -> Float {
  let assert Ok(days) =
    float32.bits(number: entry.days) |> result.try(float32.value)
    as "an entry's days are the bits of a finite 32-bit float"
  days
}

fn is_days(entry entry: RewardRotationEntry, expected expected: Float) -> Bool {
  float.loosely_equals(days_of(entry), with: expected, tolerating: 1.0e-6)
}

fn currency_of_row(
  tables tables: table_store.Tables,
  row_id row_id: Int,
) -> Int {
  let assert Ok(row) =
    reward_rotation_essence.get(tables:, id: RewardRotationEssenceId(row_id))
    as "an entry names a RewardRotationEssence row of the table"
  row.account_currency_type_id
}

pub fn the_pool_names_the_lowest_row_of_the_days_currency_for_each_type_2_content_test() -> Nil {
  use <- owned_test.run(10_000)
  let tables = fixture_tables.shared()
  // Day 4 to 7 of the clock are the pool's four currencies in turn: 4 % 4 is the first.
  [#(4, 15, 5), #(5, 16, 6), #(6, 17, 7), #(7, 18, 8)]
  |> list.each(fn(pick) {
    let #(clock_day, currency, row) = pick
    let told_reset = clock_day * day + 36_000
    let entries =
      entries_of(
        tables:,
        level: 50,
        told_reset:,
        ms_left: day_ms,
        content_type: 2,
      )
    assert list.map(entries, fn(entry) { entry.content_id }) == type_2_contents
      as "one entry for each content of type 2, in id order"
    assert list.all(entries, fn(entry) { entry.kind == 2 })
      as "each entry is kind 2, a RewardRotationEssence row"
    assert list.all(entries, fn(entry) { entry.row_id == row })
      as {
        "day "
        <> int.to_string(clock_day)
        <> " picks the lowest row of currency "
        <> int.to_string(currency)
        <> ": row "
        <> int.to_string(row)
      }
    assert list.all(entries, fn(entry) { entry.entry_id == told_reset })
      as "the four entries share one id, the told reset"
    assert rotation_essence_reward.picked(
        tables:,
        level: 50,
        reset_time: told_reset,
      )
      == Ok(currency_of_row(tables:, row_id: row))
      as "the window and the grant read one function, so the row's currency is the grant's pick"
  })
}

pub fn an_entry_id_is_the_period_start_and_days_is_the_rest_of_the_period_test() -> Nil {
  use <- owned_test.run(10_000)
  let tables = fixture_tables.shared()
  // Friday 2025-04-25 10:00 UTC, the reset of the committed calendar.
  let reset = 1_745_575_200
  [
    #("at the reset", 0, 1.0),
    #("an hour after it", 3600, 0.958333),
    #("a second before the next", day - 1, 0.0000115741),
  ]
  |> list.each(fn(row) {
    let #(when, seconds_after, days) = row
    let ms_left = day_ms - seconds_after * 1000
    let entries =
      entries_of(
        tables:,
        level: 50,
        told_reset: reset,
        ms_left:,
        content_type: 2,
      )
    assert list.length(entries) == 4 as { when <> ": four entries" }
    assert list.all(entries, fn(entry) { entry.entry_id == reset })
      as { when <> ": the id is the second the period began" }
    assert list.all(entries, fn(entry) { is_days(entry:, expected: days) })
      as {
        when
        <> ": the days are the rest of the period, "
        <> float.to_string(days)
      }
    assert entries_of(
        tables:,
        level: 50,
        told_reset: reset,
        ms_left:,
        content_type: 2,
      )
      == entries
      as { when <> ": the same state asked twice gives the same entries" }
  })
  [0, -1, -86_400_000]
  |> list.each(fn(ms_left) {
    assert entries_of(
        tables:,
        level: 50,
        told_reset: reset,
        ms_left:,
        content_type: 2,
      )
      == []
      as "a period with no time left gives no entry: the reset timer is about to send the next day"
  })
}

pub fn an_entry_id_changes_when_the_rotation_changes_and_is_never_reused_test() -> Nil {
  use <- owned_test.run(10_000)
  // Eight consecutive resets, two cycles of the four currencies.
  let resets =
    [0, 1, 2, 3, 4, 5, 6, 7]
    |> list.map(fn(offset) { first_cycle_day + offset })
    |> list.map(fn(clock_day) { clock_day * day + 36_000 })
  let ids = fn(tables) {
    list.map(resets, fn(told_reset) {
      let assert [first, ..rest] =
        entries_of(
          tables:,
          level: 50,
          told_reset:,
          ms_left: day_ms,
          content_type: 2,
        )
        as "a level 50 character has entries"
      assert list.all(rest, fn(entry) { entry.entry_id == first.entry_id })
      first.entry_id
    })
  }
  let four_currencies = ids(fixture_tables.shared())
  assert four_currencies == resets
    as "the id is the reset itself, so eight resets give eight distinct ids, increasing"
  assert list.unique(four_currencies) == four_currencies
  // A pool of the one currency 15: every row of another currency needs level 51, so the pick
  // is the same each day, and the id must still change or the client refuses the entry.
  let others =
    [5, 6, 7, 8, 9, 10, 11, 12, 13, 14, 15, 16, 17, 18, 19, 20, 21, 22, 23, 24]
    |> list.filter(fn(row) { { row - 5 } % 4 != 0 })
  let one_currency =
    fixture_tables.changes(
      edits: list.map(others, fn(row) {
        #("RewardRotationEssence", row, [#("minPlayerLevel", Integer(51))])
      }),
      body: ids,
    )
  assert one_currency == resets
    as "with a pool of one currency the pick repeats every day and the ids still differ"
}

pub fn a_level_with_an_empty_pool_has_no_entry_and_a_character_not_in_the_world_gets_none_test() -> Nil {
  use <- owned_test.run(10_000)
  let tables = fixture_tables.shared()
  let told_reset = first_cycle_day * day + 36_000
  let at_level = fn(level) {
    entries_of(tables:, level:, told_reset:, ms_left: day_ms, content_type: 2)
  }
  assert at_level(49) == []
    as "every RewardRotationEssence row needs level 50, so level 49 has an empty pool"
  assert at_level(1) == [] as "level 1 has an empty pool"
  assert list.length(at_level(50)) == 4 as "level 50 opens the pool"
  assert list.length(at_level(80)) == 4 as "a higher level has the same pool"
  list.each([1, 49, 50, 80], fn(level) {
    assert entries_of(
        tables:,
        level:,
        told_reset: 0,
        ms_left: day_ms,
        content_type: 2,
      )
      == []
      as "a told reset of 0 means the quest log was not sent, a character not in the world: none, at any level"
  })
}

pub fn a_request_for_a_type_other_than_2_gets_no_frame_and_type_2_gets_the_four_entries_test() -> Nil {
  use <- owned_test.run(10_000)
  let tables = fixture_tables.shared()
  let told_reset = first_cycle_day * day + 36_000
  let frames_of = fn(level, content_type) {
    reward_rotation.frames(
      tables:,
      level:,
      told_reset:,
      ms_left: day_ms,
      content_type:,
    )
  }
  let assert [Frame(message_id:, body:)] = frames_of(50, 2)
    as "type 2 at level 50 gets one frame"
  assert message_id == 0x07CA as "the frame is 0x07CA"
  let assert Ok(told) = reward_rotation_message.decode(body)
    as "the frame's body is one the client's reader reads"
  assert list.map(told.entries, fn(entry) { entry.content_id })
    == type_2_contents
    as "the four contents of type 2 (RewardRotationContent 41 to 44)"
  assert told.entries
    == entries_of(
      tables:,
      level: 50,
      told_reset:,
      ms_left: day_ms,
      content_type: 2,
    )
    as "the frame carries the entries of the rule"
  [0, 1, 3, 4, 5, 6]
  |> list.each(fn(content_type) {
    assert frames_of(50, content_type) == []
      as {
        "type "
        <> int.to_string(content_type)
        <> " gets no frame: the contents of other types name no zone, and a count 0 frame changes nothing (opcode.0x7ca.count_zero)"
      }
  })
  assert frames_of(49, 2) == [] as "type 2 below level 50 gets no frame"
}

pub fn the_rotation_for_quest_7068_holds_one_essence_entry_for_its_zone_and_the_grant_pays_that_essence_test() -> Nil {
  use <- owned_test.run(10_000)
  let tables = fixture_tables.shared()
  let told_reset = 10 * day + 36_000
  // Quest 7068 pays 24 (row 9761) in a zone of content 41, quest 8859 pays 240 (row 9829) in a
  // zone of content 43.
  [#(7068, 9761, 41, 24), #(8859, 9829, 43, 240)]
  |> list.each(fn(quest) {
    let #(quest_id, reward_id, content, amount) = quest
    let named = "quest " <> int.to_string(quest_id)
    let assert Ok(row) = quest2.get(tables:, id: Quest2Id(quest_id))
      as { named <> " is a Quest2 row" }
    let assert Ok(zone) =
      world_zone.get(tables:, id: WorldZoneId(row.world_zone_id))
      as { named <> "'s zone is a WorldZone row" }
    assert zone.reward_rotation_content_id == content
      as { named <> "'s zone names content " <> int.to_string(content) }
    let assert Ok(reward) =
      quest2_reward.get(tables:, id: Quest2RewardId(reward_id))
      as { named <> "'s type 10 reward row" }
    assert reward.object_amount == amount
      as { named <> " pays " <> int.to_string(amount) }
    let earlier =
      [1, 2, 3, 4, 5]
      |> list.flat_map(fn(back) {
        entries_of(
          tables:,
          level: 50,
          told_reset: told_reset - back * day,
          ms_left: day_ms,
          content_type: 2,
        )
      })
    let entries =
      entries_of(
        tables:,
        level: 50,
        told_reset:,
        ms_left: day_ms,
        content_type: 2,
      )
    assert list.all(entries, fn(entry) { entry.kind == 2 })
      as "no kind 1 entry (an item for every quest of the zone) and no kind 3 entry (a multiplier of the 24) under any content"
    let assert [held] =
      list.filter(entries, fn(entry) { entry.content_id == content })
      as { named <> "'s zone content holds exactly one entry" }
    assert days_of(held) >. 0.0 as "the entry has not expired when it arrives"
    assert !list.any(earlier, fn(old) { old.entry_id == held.entry_id })
      as "no earlier entry had its id"
    let given =
      rotation_essence_reward.rewarded(
        tables:,
        given: [reward],
        level: 50,
        reset_time: told_reset,
      )
    assert given.changes
      == [
        AccountCurrencyChange(
          account_currency_type_id: currency_of_row(
            tables:,
            row_id: held.row_id,
          ),
          amount:,
        ),
      ]
      as {
        named
        <> ": the turn-in pays the currency of the entry's row, the amount the window lists"
      }
  })
}

pub fn the_rotation_gap_names_items_only_as_unsent_test() -> Nil {
  use <- owned_test.run(5000)
  use <- unitest.tags(["registry", "coverage", "gaps"])
  let entries = reward_rotation.gaps()
  assert gaps.breaches(entries) == []
    as "the gap sentences hold no change-log word and are not blank"
  let about = fn(word) {
    list.filter_map(entries, fn(entry) {
      case string.contains(entry.missing, word) {
        True -> Ok(entry.missing)
        False -> Error(Nil)
      }
    })
  }
  // Kind 1 (items) is what the server does not send.
  let assert [items] = about("kind 1") as "exactly one entry speaks of kind 1"
  assert string.contains(items, "item")
    as "the kind 1 entry names the item the quest reward lists none of"
  assert !string.contains(items, "kind 3")
    && !string.contains(items, "modifier")
    as "the kind 1 entry holds no omission of a multiplier"
  // Kind 3 (a multiplier) is sent by no one, so every essence line is at 1.0.
  let assert [multiplier] = about("kind 3")
    as "exactly one entry speaks of kind 3"
  assert string.contains(multiplier, "1.0")
    as "the kind 3 entry says the client's multiplier is 1.0 while none is sent"
  assert !string.contains(multiplier, "kind 1")
    as "the kind 3 entry is its own sentence"
  list.each(entries, fn(entry) {
    assert !string.contains(entry.missing, "shows no multiplier")
      as "no sentence says a quest reward shows no multiplier: it shows 1.0"
  })
}
