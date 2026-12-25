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
import genesis_prime/data/table/loader/store as table_store
import genesis_prime/data/table/quest2
import genesis_prime/data/table/world_zone
import genesis_prime/shared/creature/creature_quest
import genesis_prime/shared/player/top_zone
import gleam/dict
import gleam/int
import gleam/list
import gleam/set.{type Set}
import gleam/string
import support/client_tables
import tools/owned_test
import unitest

/// Every (creature, quest) pair a Creature2 row gives, a slot with no quest left out, as one
/// set: a look-up costs one probe, where a list of the 1.4 M slots of the table cost a scan
/// of it for each row asked about.
fn giver_pairs(tables tables: table_store.Tables) -> Set(#(Int, Int)) {
  creature2.all(tables)
  |> list.flat_map(fn(creature) {
    creature_quest.given_quest_ids(creature)
    |> list.filter(fn(quest_id) { quest_id != 0 })
    |> list.map(fn(quest_id) { #(creature.id, quest_id) })
  })
  |> set.from_list
}

/// The Quest2 flag that makes check 11 wait for a mention.
const needs_mention_flag = 0x400

pub fn every_server_started_row_that_delivers_a_flag_0x400_quest_rings_or_names_why_not_test() -> Nil {
  use <- owned_test.run(60_000)
  use <- unitest.guard(client_tables.present())
  let tables = client_tables.shared()
  let assert Ok(empty_log) = quest_log.from_rows(rows: [], tables:)
  let givers = giver_pairs(tables:)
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
      let gives = set.contains(givers, #(row.creature_id, quest.id))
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

/// The ids of the rows the server rings for a player with an empty log in this zone.
fn due_in(tables tables: table_store.Tables, zone zone: Int) -> List(Int) {
  let assert Ok(empty_log) = quest_log.from_rows(rows: [], tables:)
  communicator_call.calls_in_zone(tables:, log: empty_log, world_zone_id: zone)
}

/// The zone each row with bit 1 that delivers a quest of the tables rings in, read from the raw
/// rows: the row's own zone, or the zone of its quest when the row names none.
fn zones_of_bit_1_rows(tables tables: table_store.Tables) -> List(Int) {
  communicator_messages.all(tables)
  |> list.filter(fn(row) {
    int.bitwise_and(row.flags, 1) == 1 && row.quest_id_delivered != 0
  })
  |> list.filter_map(fn(row) {
    case quest2.get(tables:, id: Quest2Id(row.quest_id_delivered)) {
      Ok(quest) ->
        Ok(case row.world_zone_id {
          0 -> quest.world_zone_id
          own -> own
        })
      Error(Nil) -> Error(Nil)
    }
  })
}

/// Every zone a player can report: the zones of the table and the zones the rows name.
fn zones_to_report(tables tables: table_store.Tables) -> List(Int) {
  list.append(
    list.map(world_zone.all(tables), fn(zone) { zone.id }),
    zones_of_bit_1_rows(tables:),
  )
  |> list.unique
}

pub fn no_re_ring_sends_a_row_with_flag_bit_1_clear_test() -> Nil {
  use <- owned_test.run(60_000)
  use <- unitest.guard(client_tables.present())
  // The client rings the rows without flags bit 1 itself (`0x14043b7b0` takes only the others
  // from 0x757), so a re-ring in any zone of the tables sends none of them: every row the
  // rule names in any zone's chain has the bit in the raw row.
  let tables = client_tables.shared()
  let raw_flags =
    communicator_messages.all(tables)
    |> list.map(fn(row) { #(row.id, row.flags) })
    |> dict.from_list
  let sent =
    zones_to_report(tables:)
    |> list.flat_map(fn(zone) { due_in(tables:, zone:) })
    |> list.unique
  assert sent != [] as "build 16042 rings rows in some zones"
  list.each(sent, fn(row_id) {
    let assert Ok(flags) = dict.get(raw_flags, row_id)
      as "a row that rings is a row of the table"
    assert int.bitwise_and(flags, 1) == 1
      as "the row has flags bit 1, the bit the client takes from 0x757"
  })
  let clear =
    communicator_messages.all(tables)
    |> list.filter(fn(row) { int.bitwise_and(row.flags, 1) == 0 })
  assert clear != [] as "the table has rows the client rings itself"
  assert list.all(clear, fn(row) { !list.contains(sent, row.id) })
    as "none of them is sent in any zone"
}

pub fn a_re_ring_never_sends_more_than_the_largest_zone_chain_of_rows_test() -> Nil {
  use <- owned_test.run(60_000)
  use <- unitest.guard(client_tables.present())
  // One event sends the due rows of one zone chain, at most the rows of the chain's zones
  // that carry bit 1 and a quest: the zone's own rows, or the quest's when a row names none.
  // The third count of a zone is the rows that ring in that zone alone, the first the rows
  // due over its chain.
  let tables = client_tables.shared()
  let rows = zones_of_bit_1_rows(tables:)
  let counts =
    zones_to_report(tables:)
    |> list.map(fn(zone) {
      let chain = top_zone.chain_or_zone(tables:, world_zone_id: zone)
      let raw =
        list.count(rows, fn(row_zone) { list.contains(chain, row_zone) })
      let due = list.length(due_in(tables:, zone:))
      assert due <= raw
        as "a chain sends no more than the rows of its zones that carry the bit"
      let alone =
        communicator_call.server_started(tables:)
        |> list.count(fn(call) { call.outcome == Rings(zone_id: zone) })
      #(due, raw, alone)
    })
  let largest = fn(of: fn(#(Int, Int, Int)) -> Int) {
    list.fold(counts, 0, fn(most, count) { int.max(most, of(count)) })
  }
  assert largest(fn(count) { count.2 }) == 11
    as "build 16042: the busiest single zone rings 11 rows of its own, the rest of a chain coming from its parents"
  assert largest(fn(count) { count.0 }) == 19
    as "the busiest chain (a zone and its parents) is due 19 rows at most, one frame each"
  assert largest(fn(count) { count.1 }) == 19
    as "and holds no more rows with the bit and a quest than that"
}

pub fn the_communicator_gaps_name_the_91_quests_no_call_can_mention_test() -> Nil {
  use <- owned_test.run(20_000)
  use <- unitest.tags(["registry", "coverage", "gaps"])
  use <- unitest.guard(client_tables.present())
  // The quests with Quest2 flag 0x400 that no call the server starts rings and that no row
  // without flags bit 1 delivers (the client rings those itself): no row delivers them at all,
  // or only a row with the bit that the server holds silent. Counted from the raw rows.
  let tables = client_tables.shared()
  let rung_quests =
    communicator_call.server_started(tables:)
    |> list.filter_map(fn(call) {
      case call.outcome {
        Rings(..) -> Ok(call.quest_id)
        Silent(..) -> Error(Nil)
      }
    })
  let givers = giver_pairs(tables:)
  let rows = communicator_messages.all(tables)
  let client_rung =
    rows
    |> list.filter(fn(row) { int.bitwise_and(row.flags, 1) == 0 })
    |> list.filter(fn(row) {
      set.contains(givers, #(row.creature_id, row.quest_id_delivered))
    })
    |> list.map(fn(row) { row.quest_id_delivered })
  let delivered = list.map(rows, fn(row) { row.quest_id_delivered })
  let unmentioned =
    quest2.all(tables)
    |> list.filter(fn(quest) {
      int.bitwise_and(quest.flags, needs_mention_flag) != 0
      && !list.contains(rung_quests, quest.id)
      && !{
        int.bitwise_and(quest.flags, 4) != 0
        && list.contains(client_rung, quest.id)
      }
    })
    |> list.map(fn(quest) { quest.id })
  let with_no_row =
    list.filter(unmentioned, fn(id) { !list.contains(delivered, id) })
  let measured = #(
    list.length(unmentioned),
    list.length(with_no_row),
    list.length(unmentioned) - list.length(with_no_row),
  )
  assert measured == #(91, 87, 4)
    as "build 16042: 91 quests with flag 0x400 are neither rung by a call the server starts nor by a row the client fires with its giver and flag 4, 87 of them with no row at all"
  let assert [gap] =
    list.filter(communicator_call.gaps(), fn(entry) {
      string.contains(entry.missing, "91 quests")
    })
    as "one gap sentence names the 91 quests"
  assert string.contains(gap.missing, "87 have no row")
    && string.contains(gap.missing, "4 have only rows")
    as "it splits them into those with no row and those with rows that name no giver"
  assert list.any(communicator_call.gaps(), fn(entry) {
    string.contains(entry.missing, "the client rings")
    && string.contains(entry.missing, "trigger")
  })
    as "a gap sentence says the client rings the rows without flags bit 1 from its own triggers"
  assert list.all(communicator_call.gaps(), fn(entry) {
    !string.contains(entry.missing, "which the client's code does not show")
  })
    as "no gap sentence says the client's code does not show the calls it fires"
}
