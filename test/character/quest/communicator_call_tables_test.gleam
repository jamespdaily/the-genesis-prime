//// What the server rings over the client's own CommunicatorMessages, Quest2 and Creature2
//// rows (`genesis_prime/character/quest/communicator_call`). Expected values are read from the
//// raw rows here, not from the index under test.
//// - `0x14043b7b0`: the client takes a row from 0x757 only when its flags have bit 1.
//// - Quest2 flag 0x400 is the one check 11 reads (`0x1405fb350`): a quest with it is refused
////   with code 11 until the client has mentioned it.
//// - The rule is the one of `communicator_call_test`: the row's creature gives the quest
////   (Creature2 questIdGiven00 to 24), and the zone is the row's own or, when it names none,
////   the zone of the quest it delivers (marked guess).

import genesis_prime/character/quest/communicator_call.{
  Call, NoZone, NotAGiver, NotOffered, Rings, Silent,
}
import genesis_prime/character/quest/quest_log
import genesis_prime/data/table/communicator_messages.{type CommunicatorMessages}
import genesis_prime/data/table/creature2
import genesis_prime/data/table/id.{Quest2Id}
import genesis_prime/data/table/quest2
import genesis_prime/shared/creature/creature_quest
import genesis_prime/shared/player/top_zone
import gleam/int
import gleam/list
import support/client_tables
import tools/owned_test
import unitest

/// The Quest2 flag that makes check 11 wait for a mention.
const needs_mention_flag = 0x400

pub fn every_server_started_row_that_delivers_a_flag_0x400_quest_rings_or_names_why_not_test() -> Nil {
  use <- owned_test.run(60_000)
  use <- unitest.guard(client_tables.present())
  let tables = client_tables.shared()
  let assert Ok(empty_log) = quest_log.from_rows(rows: [], tables:)
  let givers =
    creature2.all(tables)
    |> list.flat_map(fn(creature) {
      creature_quest.given_quest_ids(creature)
      |> list.filter(fn(quest_id) { quest_id != 0 })
      |> list.map(fn(quest_id) { #(creature.id, quest_id) })
    })
  let started = communicator_call.server_started(tables:)
  // The client's rows with bit 1 that deliver a quest carrying flag 0x400, read here.
  let rows: List(#(CommunicatorMessages, quest2.Quest2)) =
    communicator_messages.all(tables)
    |> list.filter(fn(row) {
      int.bitwise_and(row.flags, 1) == 1 && row.quest_id_delivered != 0
    })
    |> list.filter_map(fn(row) {
      case quest2.get(tables:, id: Quest2Id(row.quest_id_delivered)) {
        Ok(quest) ->
          case int.bitwise_and(quest.flags, needs_mention_flag) != 0 {
            True -> Ok(#(row, quest))
            False -> Error(Nil)
          }
        Error(Nil) -> Error(Nil)
      }
    })
  assert list.length(rows) == 133
    as "build 16042 has 133 rows with bit 1 that deliver a quest with flag 0x400"
  let silent =
    list.filter_map(rows, fn(pair) {
      let #(row, quest) = pair
      let listed = list.find(started, fn(call) { call.row_id == row.id })
      let zone = case row.world_zone_id {
        0 -> quest.world_zone_id
        own -> own
      }
      let gives = list.contains(givers, #(row.creature_id, quest.id))
      case listed, gives, zone {
        Ok(Call(outcome: Rings(zone_id:), ..)), True, _
          if zone_id == zone && zone != 0
        -> {
          let chain = top_zone.chain_or_zone(tables:, world_zone_id: zone)
          let calls =
            communicator_call.calls_due(
              tables:,
              log: empty_log,
              zone_chain: chain,
            )
          assert list.contains(calls, row.id)
            as "a row that rings is due on entering its zone"
          Error(Nil)
        }
        Ok(Call(outcome: Silent(reason: NotAGiver), ..)), False, _ ->
          Ok(#(row.id, NotAGiver))
        Ok(Call(outcome: Silent(reason: NoZone), ..)), True, 0 ->
          Ok(#(row.id, NoZone))
        _, _, _ ->
          panic as "a row neither rings in its zone nor names the reason it does not"
      }
    })
  assert list.sort(silent, fn(a, b) { int.compare(a.0, b.0) })
    == [#(2060, NoZone), #(5433, NotAGiver)]
    as "only the row with no zone anywhere and the row whose creature is no giver are silent"
}

/// Quests whose only calling rows (bit 1, a creature that gives the quest) deliver a quest
/// without Quest2 flag 4, which the client's giver function refuses (`0x14043bf30`) and so
/// never answers: read from the build 16042 rows.
pub fn a_row_that_delivers_a_quest_without_the_communicator_flag_is_silent_test() -> Nil {
  use <- owned_test.run(60_000)
  use <- unitest.guard(client_tables.present())
  let tables = client_tables.shared()
  let started = communicator_call.server_started(tables:)
  let without_flag =
    list.filter(started, fn(call) {
      case quest2.get(tables:, id: Quest2Id(call.quest_id)) {
        Ok(quest) -> int.bitwise_and(quest.flags, 4) == 0
        Error(Nil) -> False
      }
    })
  assert without_flag != []
    as "build 16042 has calling rows for quests without flag 4"
  list.each(without_flag, fn(call) {
    case call.outcome {
      Rings(..) ->
        panic as "a row for a quest without Quest2 flag 4 rings, which the client drops"
      Silent(..) -> Nil
    }
  })
  let by_row = fn(row_id) {
    let assert Ok(call) = list.find(started, fn(call) { call.row_id == row_id })
    call.outcome
  }
  // Quest 4667 is delivered by a row that has the creature and a zone but no flag 4.
  let assert Ok(call) =
    list.find(without_flag, fn(call) { call.quest_id == 4667 })
  assert by_row(call.row_id) == Silent(NotOffered)
    as "a giver row for a quest without flag 4 is silent as not offered"
}
