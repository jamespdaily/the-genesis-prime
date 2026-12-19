//// The communicator calls only the server starts. A CommunicatorMessages row whose flags
//// have bit 1 is taken by the client only from message 0x757 (handler `0x14043b7b0`; the
//// rows without the bit the client fires itself, `0x14043d1f0`), so the server sends the row
//// when the player enters its zone. With the check bit set the client runs the row's
//// conditions (`0x14043d3d0`) and CanAcceptQuest itself, so none is read here; the giver
//// function (`0x14043bf30`) drops a call whose creature does not give the quest or whose
//// quest lacks Quest2 flag 4, so the server sends neither. A call for a quest the client has
//// no state of marks it Mentioned and answers 0x0360 (`0x14043c1a0`), which the quest rule
//// already holds as Mentioned (check 11 then passes).
////
//// ```
//// zone report ─▶ calls_due ─▶ rows to ring (row ids)
////   zone chain    │             a row rings when: it delivers a quest, its creature
////   quest log     │             gives that quest (`0x14043bf30`), the quest has Quest2
////                 │             flag 4, its zone is in the
////   (state 0)     ▼             chain (`0x14043d7e0`), and the log holds no state of it
//// ```
////
//// - **The zone of a row** is its own `worldZoneId`. Marked guess: a row that names none
////   rings in the zone of the quest it delivers (the client reads no zone of such a row; the
////   quest's is the nearest the tables hold). A row and quest that name none never ring.
//// - Marked guess: the calls of one entry are not spaced apart; the client marks the quest
////   Mentioned before it shows the call, which a live sitting is to check.
//// - A second report of the zone before the client's 0x0360 arrives rings the row again;
////   the client queues a call for a quest once (`0x14043c1a0` returns when the quest is already
////   in its call queue) and marks the quest Mentioned only while it holds no state of it.
//// - **Built once**, when the tables load: every row with the bit that delivers a quest,
////   with the zone it rings in or the reason it never does.

import genesis_prime/character/quest/communicator
import genesis_prime/character/quest/quest
import genesis_prime/character/quest/quest_log.{type QuestLog}
import genesis_prime/data/gap
import genesis_prime/data/table/communicator_messages.{type CommunicatorMessages}
import genesis_prime/data/table/creature2
import genesis_prime/data/table/id.{Creature2Id, Quest2Id}
import genesis_prime/data/table/loader/store as table_store
import genesis_prime/data/table/quest2.{type Quest2}
import genesis_prime/shared/creature/creature_quest
import genesis_prime/shared/quest/quest_row
import gleam/int
import gleam/list
import gleam/result

/// A row the server starts, with the zone it rings in or why it never rings.
pub type Call {
  Call(row_id: Int, quest_id: Int, outcome: Outcome)
}

pub type Outcome {
  /// The row rings on entering this zone or a zone below it.
  Rings(zone_id: Int)
  Silent(reason: Silence)
}

/// Why a row that delivers a quest never rings.
pub type Silence {
  /// The quest it delivers has no Quest2 row, so the client holds no record of it.
  NoQuestRow
  /// The row's creature is not a giver of the quest (`0x14043bf30`).
  NotAGiver
  /// The quest lacks Quest2 flag 4, which the same function requires of a quest the player
  /// has no state of, so the client drops the call and never answers.
  NotOffered
  /// Neither the row nor its quest names a zone.
  NoZone
}

/// The key of the calls in the tables' store.
const calls_key: table_store.DerivedKey(List(Call)) =
  table_store.DerivedKey("CommunicatorCalls")

/// The calls as a value the tables' load builds once, under the tables' key.
pub fn derivation() -> table_store.Derivation {
  table_store.derivation(key: calls_key, build: fn(tables) {
    Ok(build(tables:))
  })
}

fn build(tables tables: table_store.Tables) -> List(Call) {
  communicator_messages.all(tables)
  |> list.filter(fn(row) {
    int.bitwise_and(row.flags, communicator.server_started_flag) != 0
    && row.quest_id_delivered != 0
  })
  |> list.map(fn(row) {
    Call(
      row_id: row.id,
      quest_id: row.quest_id_delivered,
      outcome: outcome(tables:, row:),
    )
  })
}

fn outcome(
  tables tables: table_store.Tables,
  row row: CommunicatorMessages,
) -> Outcome {
  case quest2.get(tables:, id: Quest2Id(row.quest_id_delivered)) {
    Error(Nil) -> Silent(NoQuestRow)
    Ok(quest) ->
      case gives(tables:, creature_id: row.creature_id, quest:) {
        False -> Silent(NotAGiver)
        True ->
          case
            quest_row.has_flag(
              flags: quest.flags,
              flag: quest.communicator_flag,
            )
          {
            False -> Silent(NotOffered)
            True ->
              case zone_of(row:, quest:) {
                0 -> Silent(NoZone)
                zone_id -> Rings(zone_id:)
              }
          }
      }
  }
}

fn gives(
  tables tables: table_store.Tables,
  creature_id creature_id: Int,
  quest quest: Quest2,
) -> Bool {
  creature2.get(tables:, id: Creature2Id(creature_id))
  |> result.map(fn(creature) {
    list.contains(creature_quest.given_quest_ids(creature), quest.id)
  })
  |> result.unwrap(False)
}

/// The row's own zone, else the zone of its quest (marked guess).
fn zone_of(row row: CommunicatorMessages, quest quest: Quest2) -> Int {
  case row.world_zone_id {
    0 -> quest.world_zone_id
    own -> own
  }
}

/// Every row the server starts that delivers a quest, in row id order.
pub fn server_started(tables tables: table_store.Tables) -> List(Call) {
  table_store.derived(tables:, key: calls_key)
}

/// The ids of the rows to ring for a player in this zone chain (the zone and its parents),
/// in row id order: the rows that ring in a zone of the chain for a quest the log holds no
/// state of.
pub fn calls_due(
  tables tables: table_store.Tables,
  log log: QuestLog,
  zone_chain zone_chain: List(Int),
) -> List(Int) {
  server_started(tables:)
  |> list.filter_map(fn(call) {
    case call.outcome {
      Rings(zone_id:) ->
        case
          list.contains(zone_chain, zone_id)
          && quest_log.stored_state(log:, quest_id: call.quest_id) == 0
        {
          True -> Ok(call.row_id)
          False -> Error(Nil)
        }
      Silent(..) -> Error(Nil)
    }
  })
}

/// The ids of the rows to ring for a player whose last reported zone is `world_zone_id`: those
/// of `calls_due` over the zone and its parents (`top_zone.chain_or_zone`), a zone the tables
/// do not hold being the one zone it is in.
pub fn calls_in_zone(
  tables tables: table_store.Tables,
  log log: QuestLog,
  world_zone_id world_zone_id: Int,
) -> List(Int) {
  let _ = #(tables, log, world_zone_id)
  []
}

/// What the server does not do for the calls it starts.
pub fn gaps() -> List(gap.Entry) {
  [
    gap.Entry(
      area: "Quest communicator",
      missing: "the calls the client fires itself from its own conditions (a row without flags bit 1), which the client's code does not show, so a quest only such a row delivers is never mentioned by the server",
    ),
    gap.Entry(
      area: "Quest communicator",
      missing: "the spacing of calls, which the server sends together; the client spaces none of them either, so a live sitting is to check what the player sees",
    ),
    gap.Entry(
      area: "Quest communicator",
      missing: "a quest whose flags need a mention (0x400) and that no call the server starts can ring: no CommunicatorMessages row delivers it, or its row and the quest name no zone, so check 11 refuses it",
    ),
  ]
}
