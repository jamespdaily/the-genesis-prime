//// The Good contracts at the daily reset (`character_rule`'s quest reset timer). Expected values
//// come from these places.
//// - `opcode.0x252`: the client keeps the last Good contract ids it was sent and redraws the
////   Contracts window when it changes; it is sent after the periodic reset 0x362 of the same
////   firing (the reset time is the key of the day's pick, `good_contract`).
//// - The one deadline: a reset sends the new pick and starts the one existing timer for the
////   next reset (`StartsQuestResetTimer`); no second timer is started.
//// - The calendar: the committed reset instants of the quest log tests, Friday 2025-04-25 10:00
////   UTC (1_745_575_200) and Saturday 2025-04-26 10:00 UTC (1_745_661_600); the tests' entry is
////   Thursday 2025-04-24 20:26:40 UTC (1_745_526_400).

import character/character_loot_support
import character/world_entry_support
import genesis_prime/character/character_out.{StartsQuestResetTimer}
import genesis_prime/character/character_rule
import genesis_prime/character/message as character_message
import genesis_prime/data/message/float32
import genesis_prime/data/message/good_contracts
import genesis_prime/data/message/quest_periodic_reset
import genesis_prime/data/message/reward_rotation
import genesis_prime/data/table/quest2
import genesis_prime/platform/socket/frame.{type Frame}
import genesis_prime/platform/step/step.{Now}
import gleam/int
import gleam/list
import gleam/result
import support/character_rule_driver_support as driver
import support/character_tables
import tools/owned_test

/// The seconds a reset time is after the tests' entry, as FILETIME ticks (100 ns).
fn after_the_entry(unix_seconds unix_seconds: Int) -> Int {
  { unix_seconds - 1_745_526_400 } * 10_000_000
}

pub fn the_reset_sends_a_new_good_contract_with_no_new_deadline_test() -> Nil {
  use <- owned_test.run(60_000)
  let tables = character_tables.shared()
  let #(entered, rules) = driver.a_player_with(quests: [])
  let fired = character_message.Timer(timer: character_message.QuestResetTimer)
  let reset_at = fn(unix_seconds) {
    character_rule.step(
      state: entered.character,
      rules:,
      now: Now(
        monotonic_ms: 0,
        filetime: world_entry_support.now().filetime
          + after_the_entry(unix_seconds:),
      ),
      message: fired,
    )
  }
  let picks = fn(outs) {
    let frames: List(Frame) = character_loot_support.written(outs:)
    let assert Ok(good) =
      list.find(frames, fn(frame) {
        frame.message_id == good_contracts.message_id
      })
      as "the reset sends a 0x252"
    let assert Ok(decoded) = good_contracts.decode(good.body)
      as "the 0x252 decodes"
    #(frames, decoded)
  }
  let #(_, first) = reset_at(1_745_575_200)
  let #(first_frames, first_good) = picks(first)
  let #(_, second) = reset_at(1_745_661_600)
  let #(_, second_good) = picks(second)
  assert list.map(first_frames, fn(frame) { frame.message_id })
    == [quest_periodic_reset.message_id, good_contracts.message_id]
    as "the reset 0x362 first, then the day's Good contracts 0x252"
  assert list.count(first, fn(out) {
      case out {
        StartsQuestResetTimer(..) -> True
        _ -> False
      }
    })
    == 1
    as "one deadline: the timer the reset already starts, for the next reset"
  assert list.contains(first, StartsQuestResetTimer(after_ms: 86_400_000))
    as "the next reset is Saturday 10:00 UTC, 24 hours on"
  // The pool of each side in id order, read from the committed Quest2 rows of its group.
  let pool_of = fn(group) {
    quest2.all(tables)
    |> list.filter(fn(row) { row.periodic_quest_group_id == group })
    |> list.map(fn(row) { row.id })
    |> list.sort(int.compare)
  }
  let next_of = fn(pool, pick) {
    let #(_, rest) = list.split_while(pool, fn(id) { id != pick })
    case rest {
      [_, next, ..] -> next
      _ -> {
        let assert [first, ..] = pool
        first
      }
    }
  }
  assert second_good.pvp_quest_id
    == next_of(pool_of(49), first_good.pvp_quest_id)
    as "the next day's reset gives the next PvP Good contract of group 49"
  assert second_good.pve_quest_id
    == next_of(pool_of(52), first_good.pve_quest_id)
    as "the next day's reset gives the next PvE Good contract of group 52"
}

pub fn the_reset_sends_the_new_days_rotation_after_the_good_contracts_with_a_fresh_id_test() -> Nil {
  use <- owned_test.run(60_000)
  let tables = character_tables.shared()
  let #(entered, rules) = driver.a_player_in(tables:, level: 50, quests: [])
  let fired = character_message.Timer(timer: character_message.QuestResetTimer)
  let reset_at = fn(unix_seconds) {
    character_rule.step(
      state: entered.character,
      rules:,
      now: Now(
        monotonic_ms: 0,
        filetime: world_entry_support.now().filetime
          + after_the_entry(unix_seconds:),
      ),
      message: fired,
    )
  }
  let #(_, outs) = reset_at(1_745_661_600)
  let frames: List(Frame) = character_loot_support.written(outs:)
  assert list.map(frames, fn(frame) { frame.message_id })
    == [
      quest_periodic_reset.message_id,
      good_contracts.message_id,
      reward_rotation.message_id,
    ]
    as "the reset 0x362, the Good contracts 0x252, then the rotation 0x7CA"
  let assert [_, _, rotation] = frames
  let assert Ok(told) = reward_rotation.decode(rotation.body)
    as "the 0x7CA decodes"
  assert list.map(told.entries, fn(entry) { entry.content_id })
    == [41, 42, 43, 44]
    as "one entry for each content of type 2"
  assert list.all(told.entries, fn(entry) {
    entry.entry_id == 1_745_661_600 && entry.kind == 2
  })
    as "each entry's id is the new reset's Unix second, a fresh id, and its kind is 2"
  assert list.all(told.entries, fn(entry) {
    float32.bits(number: entry.days) |> result.try(float32.value) == Ok(1.0)
  })
    as "the day lasts one day from the reset, which is the time to the next reset"
  assert list.count(outs, fn(out) {
      case out {
        StartsQuestResetTimer(..) -> True
        _ -> False
      }
    })
    == 1
    as "one deadline: the timer the reset already starts, no second one"
  let #(_, early) = reset_at(1_745_575_200 - 3600)
  assert character_loot_support.written(outs: early) == []
    as "a firing that is not yet due writes nothing"
}
