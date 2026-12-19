//// The communicator calls the server starts (`genesis_prime/character/quest/communicator_call`)
//// and the path from the client's zone report to the mention it answers with. Expected values
//// come from these places.
//// - `opcode.0x757`, handler `0x14043b7b0`: the client takes a CommunicatorMessages row from
////   0x757 only when the row's flags have bit 1; the rows without it the client fires itself
////   from its own conditions (`0x14043d1f0`). With the check bit set it runs the row's
////   conditions (`0x14043d3d0`), so the server sends the row and reads none of them.
//// - `0x14043c1a0` (`CommunicatorQueueQuest`): a call that delivers a quest the player has no
////   state of marks the quest Mentioned and sends 0x0360; a quest the log holds a state of is
////   dropped. The server's own rule for that is `quest_log.stored_state == 0`.
//// - `0x14043bf30` (the giver gate, fairly sure): the call is shown for a quest only when the
////   row's creature gives it, a creature whose Creature2 questIdGiven00 to 24 name it.
//// - `0x14043d7e0`: the row's zone holds when it is the player's zone or one of its parents
////   (`top_zone.chain_or_zone`).
//// - Marked guess: a row that names no zone rings in the zone of the quest it delivers (the
////   client reads no zone of such a row, and bezgelor's `communicator.ex` checks the quest's);
////   a quest and row that name no zone never ring.
//// - Marked guess: the calls of one entry are not spaced apart; the client marks the quest
////   Mentioned before it shows the call.
//// - The rows are the committed fixture's (`roots.tsv`): row 2083 delivers quest 4536 (flags
////   0x404, zone 459 under 13) and its creature 16661 gives it; row 2060 delivers quest 4922,
////   which has no zone, and the row has none; row 5433 delivers quest 9171, whose giver is
////   creature 65328, not the row's creature 54754; row 2291 names zone 455 (under 13) and
////   delivers quest 8857; row 2032 has the bit and delivers no quest; row 1281 delivers quest
////   3673 and has flags 0. Zones 20 and 21 are children of 455, zone 23 of 459.

import genesis_prime/character/message as character_message
import genesis_prime/character/quest/communicator_call
import genesis_prime/character/quest/quest.{Acceptable, Refused}
import genesis_prime/character/quest/quest_log
import genesis_prime/data/message/communicator_message
import genesis_prime/data/message/quest_mention.{QuestMention}
import genesis_prime/data/table/id.{Quest2Id}
import genesis_prime/data/table/quest2
import genesis_prime/platform/socket/frame.{type Frame}
import genesis_prime/platform/store/store.{type QuestRow}
import genesis_prime/shared/player/top_zone
import gleam/list
import gleam/set
import support/character_intent_support
import support/character_rule_driver_support as driver
import support/character_tables
import support/facts_support
import support/message_support
import support/quest_request_support
import support/quest_support
import tools/owned_test

/// The rows the server rings for a player who holds these quest rows and enters this zone.
fn due(rows rows: List(QuestRow), zone zone: Int) -> List(Int) {
  let tables = character_tables.shared()
  communicator_call.calls_due(
    tables:,
    log: quest_support.log_of(rows:),
    zone_chain: top_zone.chain_or_zone(tables:, world_zone_id: zone),
  )
}

pub fn a_server_started_row_is_sent_with_the_check_bit_set_test() -> Nil {
  use <- owned_test.run(10_000)
  // Row 2083 has flags bit 1, so the client does not fire it: the server sends it in the zone
  // of its quest (459) with the check bit set, which the shell writes as 0x757.
  let tables = character_tables.shared()
  assert list.contains(due(rows: [], zone: 459), 2083)
    as "the row rings for a player who holds no state of its quest"
  assert list.contains(
    communicator_call.server_started(tables:),
    communicator_call.Call(
      row_id: 2083,
      quest_id: 4536,
      outcome: communicator_call.Rings(zone_id: 459),
    ),
  )
    as "the row is listed as one the server starts, with its quest and zone"
}

pub fn a_row_without_flags_bit_1_is_never_sent_test() -> Nil {
  use <- owned_test.run(10_000)
  // Row 1281 (quest 3673, flags 0) is the client's own: neither the list of rows the server
  // starts nor a call in the quest's zone (35) holds it, while row 2081, the other row of the
  // quest, which has bit 1, is in the list.
  let tables = character_tables.shared()
  let started =
    list.map(communicator_call.server_started(tables:), fn(call) { call.row_id })
  assert list.contains(started, 2081)
    as "a row with bit 1 is one the server starts"
  assert !list.contains(started, 1281)
    as "a row without bit 1 is not one the server starts"
  assert !list.contains(due(rows: [], zone: 35), 1281)
    as "a row without bit 1 is not sent in the zone of its quest"
}

pub fn a_row_is_sent_only_for_a_quest_the_log_holds_no_state_of_test() -> Nil {
  use <- owned_test.run(10_000)
  // `0x14043c1a0` marks a quest Mentioned only when the client's state for it is 0, so a call
  // is dropped for a quest held in any state: Mentioned (5), accepted (1), completed (3).
  assert list.contains(due(rows: [], zone: 459), 2083)
    as "a quest the log holds nothing of: sent"
  list.each(
    [
      #("mentioned", quest_support.known(quest_id: 4536, state: 5)),
      #("accepted", quest_support.accepted(quest_id: 4536, progress: [0, 0])),
      #("completed", quest_support.completed(quest_id: 4536, at: 100)),
    ],
    fn(held) {
      assert !list.contains(due(rows: [held.1], zone: 459), 2083)
        as { "a quest held " <> held.0 <> ": not sent" }
    },
  )
}

pub fn a_row_rings_on_entering_its_world_zone_or_a_zone_below_it_test() -> Nil {
  use <- owned_test.run(10_000)
  // Row 2291 names zone 455. The zone itself and its children 20 and 21 rings; the sibling 459
  // and the parent 13 do not (the row's zone must be the player's zone or one of its parents).
  list.each(
    [#("zone 455 itself", 455), #("child 20", 20), #("child 21", 21)],
    fn(entered) {
      assert list.contains(due(rows: [], zone: entered.1), 2291)
        as { entered.0 <> ": rings" }
    },
  )
  list.each(
    [
      #("sibling 459", 459),
      #("parent 13", 13),
      #("a zone with no row", 999_999),
    ],
    fn(entered) {
      assert !list.contains(due(rows: [], zone: entered.1), 2291)
        as { entered.0 <> ": does not ring" }
    },
  )
}

pub fn a_row_whose_creature_is_not_a_giver_of_its_quest_is_not_sent_test() -> Nil {
  use <- owned_test.run(10_000)
  // Row 5433 names zone 2228 and delivers quest 9171, whose giver is creature 65328: its own
  // creature 54754 gives no such quest, so the giver gate `0x14043bf30` drops it.
  let tables = character_tables.shared()
  assert !list.contains(due(rows: [], zone: 2228), 5433)
    as "a row whose creature does not give its quest is not sent"
  assert list.contains(
    communicator_call.server_started(tables:),
    communicator_call.Call(
      row_id: 5433,
      quest_id: 9171,
      outcome: communicator_call.Silent(reason: communicator_call.NotAGiver),
    ),
  )
    as "the row is listed as silent, with its reason"
}

pub fn a_row_with_no_zone_rings_in_the_quests_own_zone_test() -> Nil {
  use <- owned_test.run(10_000)
  // Row 2083 names no zone (marked guess: it rings in the zone of quest 4536). The quest's
  // zone 459 and its child 23 ring; the sibling 455 does not.
  assert list.contains(due(rows: [], zone: 459), 2083)
    as "the quest's own zone rings"
  assert list.contains(due(rows: [], zone: 23), 2083)
    as "a zone below the quest's zone rings"
  assert !list.contains(due(rows: [], zone: 455), 2083)
    as "a sibling of the quest's zone does not"
}

pub fn a_row_in_neither_zone_never_rings_test() -> Nil {
  use <- owned_test.run(10_000)
  // Row 2060 and its quest 4922 name no zone: no zone chain holds a zone to ring in, so it
  // rings nowhere, whatever zone the player enters, and the list names the reason.
  let tables = character_tables.shared()
  list.each([0, 13, 459, 455, 51, 1163], fn(zone) {
    assert !list.contains(due(rows: [], zone:), 2060)
      as "a row that names no zone and whose quest names none never rings"
  })
  assert list.contains(
    communicator_call.server_started(tables:),
    communicator_call.Call(
      row_id: 2060,
      quest_id: 4922,
      outcome: communicator_call.Silent(reason: communicator_call.NoZone),
    ),
  )
    as "the row is listed as silent, with its reason"
}

pub fn a_call_is_not_sent_twice_after_the_client_mentions_the_quest_test() -> Nil {
  use <- owned_test.run(10_000)
  // The client answers a call with 0x0360, which the server holds as Mentioned (5): a second
  // entry of the zone sends nothing for that quest.
  assert list.contains(due(rows: [], zone: 459), 2083)
    as "the first entry of the zone rings the row"
  let asker = quest_request_support.asker(log: [])
  let taken =
    quest.take(
      asked: character_intent_support.quest(
        message_id: quest_mention.message_id,
        body: mention_body(quest_id: 4536),
      ),
      asker:,
      standing: quest_request_support.standing(),
      facts: facts_support.none(),
      tables: character_tables.shared(),
      now_ms: 0,
      logged: set.new(),
    )
  assert quest_log.stored_state(log: taken.log, quest_id: 4536) == 5
    as "the mention is held"
  let tables = character_tables.shared()
  assert communicator_call.calls_due(
      tables:,
      log: taken.log,
      zone_chain: top_zone.chain_or_zone(tables:, world_zone_id: 459),
    )
    == []
    as "the second entry of the zone rings nothing for the mentioned quest"
}

pub fn a_message_only_row_is_not_sent_test() -> Nil {
  use <- owned_test.run(10_000)
  // Row 2032 has bit 1 and delivers no quest: the client shows only text for it and nothing
  // follows, so the server starts no call for it, in its zone (993) or any other.
  let tables = character_tables.shared()
  assert list.any(communicator_call.server_started(tables:), fn(call) {
    call.row_id == 2083
  })
    as "a row with bit 1 that delivers a quest is one the server starts"
  assert !list.contains(due(rows: [], zone: 993), 2032)
    as "a row that delivers no quest is not sent"
  assert !list.any(communicator_call.server_started(tables:), fn(call) {
    call.row_id == 2032
  })
    as "it is not listed as a call the server starts"
}

pub fn a_quest_mentioned_by_a_call_passes_check_11_test() -> Nil {
  use <- owned_test.run(10_000)
  // Quest 4536 has flags 0x404, so CanAcceptQuest check 11 (mask 0x200, `0x1405fb350`) refuses
  // it with 11 until the log holds a state of 4 to 7. The client's 0x0360 after a call gives
  // it 5.
  let tables = character_tables.shared()
  assert list.contains(due(rows: [], zone: 459), 2083)
    as "the call that makes the client mention the quest is sent"
  let assert Ok(row) = quest2.get(tables:, id: Quest2Id(4536))
  let before = quest_request_support.asker(log: [])
  assert quest.can_accept(tables:, quest: row, asker: before, mask: 0x200)
    == Ok(Refused(code: 11))
    as "before the mention the check refuses with 11"
  let taken =
    quest.take(
      asked: character_intent_support.quest(
        message_id: quest_mention.message_id,
        body: mention_body(quest_id: 4536),
      ),
      asker: before,
      standing: quest_request_support.standing(),
      facts: facts_support.none(),
      tables:,
      now_ms: 0,
      logged: set.new(),
    )
  let after = quest.Asker(..before, log: taken.log)
  assert quest.can_accept(tables:, quest: row, asker: after, mask: 0x200)
    == Ok(Acceptable)
    as "after the mention the check passes"
}

pub fn a_zone_report_rings_calls_through_the_character_process_and_a_later_0x360_holds_the_mention_test() -> Nil {
  use <- owned_test.run(60_000)
  // Both reports of the zone (0x63a and 0xf2) ring row 2083 as 0x757 (the row in 15 bits, the
  // check bit 1); the client's 0x0360 then holds quest 4536 Mentioned in the character's log,
  // and a second report rings nothing for it.
  let calls = fn(frames: List(Frame)) -> List(BitArray) {
    list.filter_map(frames, fn(sent) {
      case sent.message_id == communicator_message.message_id {
        True -> Ok(sent.body)
        False -> Error(Nil)
      }
    })
  }
  let ring_of_2083 = message_support.packed([#(15, 2083), #(1, 1)])
  list.each(
    [
      #("0x63a", driver.a_zone_changed),
      #("0xf2", driver.a_terrain_ready),
    ],
    fn(report) {
      let #(player, rules) = driver.a_player_with(quests: [])
      let from = player.unit.address
      let #(entered, outs) =
        driver.steps(state: player.character, rules:, messages: [
          report.1(459, from),
        ])
      assert list.contains(calls(driver.link_frames(outs:)), ring_of_2083)
        as {
          report.0 <> ": the zone report rings row 2083 with the check bit set"
        }
      assert quest_log.stored_state(log: entered.quests, quest_id: 4536) == 0
        as {
          report.0 <> ": the server holds no state until the client answers"
        }
      let #(mentioned, _) =
        driver.steps(state: entered, rules:, messages: [
          character_message.Forwarded(
            seq: 1,
            intent: character_intent_support.quest_mention_of(quest_id: 4536),
            facts: facts_support.none(),
          ),
        ])
      assert quest_log.stored_state(log: mentioned.quests, quest_id: 4536) == 5
        as { report.0 <> ": the client's 0x0360 holds the mention" }
      let #(_, again) =
        driver.steps(state: mentioned, rules:, messages: [
          report.1(459, from),
        ])
      assert !list.contains(
        calls(driver.link_frames(outs: again)),
        ring_of_2083,
      )
        as {
          report.0 <> ": a second report rings nothing for the mentioned quest"
        }
    },
  )
}

fn mention_body(quest_id quest_id: Int) -> BitArray {
  let assert Ok(body) =
    quest_mention.encode(QuestMention(quest_id:, mentioned: 1))
    as "the request fits its fields"
  body
}
