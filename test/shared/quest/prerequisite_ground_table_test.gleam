//// The player's plane mask and zone flags, and the client's rows that hold types 232, 194 and
//// 195 (`Prerequisite.prerequisiteTypeId.232`, `.194`, `.195`). Expected values come from these
//// places:
//// - The rows, by `gleam run -m tools/table_rows -- Prerequisite 29468 34027 34083 28187 10672
////   16018 35363 36098 37819 38853` (type 232: comparison 2 on 7, comparison 1 on 3, value 4 on 8,
////   1 on row 34027, 2 on row 34083) and `-- Prerequisite 35184 35364 36099 37820` (type 194 in
////   slot 0 and type 195 in slot 1, comparison 1, objectId 0, value 0).
//// - The WorldZone rows, by `-- WorldZone 271 1220 1271 263 262 1240 12 147`: zone 271 holds flags
////   210 (0x10 among them); 1271 holds 0 under 1220, which holds 210; 263 holds 256 (0x100)
////   under 262 and 1240, which hold 0; 12 holds 0; 147 holds a parent 1132 that has no row.
//// - The starting plane: Spell4Effects 208264 (Spell4 79237, effectType 133 ChangePlane with
////   dataBits00 1 and dataBits01 1) is the one effect that names plane 1; the server sends no
////   message 0x172, so the player holds plane mask 1 (a marked guess; the client's mask before a
////   0x172 arrives is not read).

import genesis_prime/data/table/id.{ClassId, RaceId, WorldZoneId}
import genesis_prime/data/table/loader/store as table_store
import genesis_prime/data/table/world_zone
import genesis_prime/shared/quest/prerequisite.{Fails, Passes}
import gleam/int
import gleam/list
import gleam/option.{None, Some}
import shared/quest/prerequisite_support
import support/client_tables
import tools/owned_test
import unitest

/// The player of a character in this zone of the World 870, as the server builds it.
fn player_in(
  tables tables: table_store.Tables,
  zone zone: Int,
) -> prerequisite.Player {
  prerequisite.player_of(
    tables:,
    race_id: RaceId(1),
    class_id: ClassId(1),
    path: 0,
    gender: 0,
    world_id: 870,
    zone:,
    level: 1,
    true_level: 1,
  )
}

fn subject_of(player player: prerequisite.Player) -> prerequisite.Subject {
  prerequisite.Subject(
    ..prerequisite_support.holding(held: [], second_unit: None),
    player: Some(player),
  )
}

pub fn player_starts_in_plane_1_test() -> Nil {
  use <- owned_test.run(60_000)
  use <- unitest.guard(client_tables.present())
  let tables = client_tables.shared()
  list.each([12, 271, 1271, 263, 147], fn(zone) {
    assert player_in(tables:, zone:).planes == 1
      as {
        "a player in zone "
        <> int.to_string(zone)
        <> " holds plane mask 1: the server sends no plane message"
      }
  })
}

pub fn player_zone_flags_come_from_the_table_test() -> Nil {
  use <- owned_test.run(60_000)
  use <- unitest.guard(client_tables.present())
  let tables = client_tables.shared()
  let flags_of = fn(zone) { player_in(tables:, zone:).zone_flags }
  let zones_of = fn(zone) { player_in(tables:, zone:).zones }
  assert flags_of(271) == [210] as "zone 271 holds flags 210, 0x10 among them"
  assert zones_of(1271) == [1271, 1220]
    as "zone 1271 is under 1220, which has no parent"
  assert flags_of(1271) == [0, 210]
    as "its flags are its own 0 then its parent's 210, in the order of the zones"
  assert zones_of(263) |> list.take(2) == [263, 262] as "zone 263 is under 262"
  assert flags_of(263) |> list.take(2) == [256, 0]
    as "zone 263 holds flags 256, which is 0x100 alone, and 262 holds 0"
  assert flags_of(12) == [0] as "zone 12 holds flags 0"
  // Every entry is the flags of the row of the zone at its place.
  list.each([12, 271, 1271, 263, 147, 2879, 4616], fn(zone) {
    let player = player_in(tables:, zone:)
    assert list.length(player.zone_flags) == list.length(player.zones)
      as "one flags entry for each zone"
    assert player.zone_flags
      == list.map(player.zones, fn(id) {
        let assert Ok(row) = world_zone.get(tables:, id: WorldZoneId(id))
          as "the chain holds only zones with a row here"
        row.flags
      })
      as "each entry is the WorldZone row's flags"
  })
}

pub fn mount_gate_zone_without_row_has_no_flags_test() -> Nil {
  use <- owned_test.run(60_000)
  use <- unitest.guard(client_tables.present())
  let tables = client_tables.shared()
  // Zone 1132 has no WorldZone row (zones 147 and 149 name it as their parent). The client's
  // lookup of a zone with no node is not read (an open question for the decoder), so the server
  // gives such a zone no flags and the mount is allowed there (a marked guess).
  assert world_zone.get(tables:, id: WorldZoneId(1132)) == Error(Nil)
    as "zone 1132 has no row"
  let player = player_in(tables:, zone: 1132)
  assert player.zones == [1132] as "the player is in the one zone it names"
  assert player.zone_flags == [0] as "a zone with no row holds no flags"
  list.each([194, 195], fn(type_id) {
    let subject = subject_of(player:)
    assert prerequisite_support.verdict(
        condition: #(type_id, 1, 0, 0),
        subject:,
      )
      == Passes
      as "so comparison 1 allows the mount"
    assert prerequisite_support.verdict(
        condition: #(type_id, 2, 0, 0),
        subject:,
      )
      == Fails
      as "and comparison 2 fails"
  })
}

pub fn plane_gate_rows_decode_test() -> Nil {
  use <- owned_test.run(60_000)
  use <- unitest.guard(client_tables.present())
  let tables = client_tables.shared()
  let rows = [
    10_672,
    16_018,
    28_187,
    29_468,
    34_027,
    34_083,
    35_363,
    36_098,
    37_819,
    38_853,
  ]
  list.each(rows, fn(id) {
    let assert Ok(gate) = prerequisite_support.from_tables(tables:, row: id)
      as "the client's row loads"
    assert !list.contains(prerequisite.unread_types(prerequisite: gate), 232)
      as {
        "Prerequisite "
        <> int.to_string(id)
        <> " holds a type 232 condition that the server reads"
      }
  })
  // The mask a player starts with, 1, against the rows that hold nothing else.
  let in_plane_1 = subject_of(player: player_in(tables:, zone: 12))
  let decided = fn(id) {
    let assert Ok(gate) = prerequisite_support.from_tables(tables:, row: id)
      as "the client's row loads"
    prerequisite.check(prerequisite: gate, subject: in_plane_1)
  }
  assert decided(34_027) == Passes
    as "34027 (comparison 1, value 1): mask 1 shares bit 1"
  assert decided(34_083) == Fails
    as "34083 (comparison 1, value 2): mask 1 shares no bit with 2"
  assert decided(28_187) == Fails
    as "28187 (comparison 1, value 4): mask 1 shares no bit with 4, the Void"
  assert decided(29_468) == Passes
    as "29468 (comparison 2, value 4, 'You cannot be in the Void.'): outside the Void it passes"
}

pub fn mount_gate_rows_decode_test() -> Nil {
  use <- owned_test.run(60_000)
  use <- unitest.guard(client_tables.present())
  let tables = client_tables.shared()
  let rows = [35_184, 35_364, 36_099, 37_820]
  list.each(rows, fn(id) {
    let assert Ok(gate) = prerequisite_support.from_tables(tables:, row: id)
      as "the client's row loads"
    let unread = prerequisite.unread_types(prerequisite: gate)
    assert !list.contains(unread, 194) && !list.contains(unread, 195)
      as {
        "Prerequisite "
        <> int.to_string(id)
        <> " holds types 194 and 195, which the server reads"
      }
  })
  // Row 35184 holds 194, 195 and 129 (not under cast 12): the mount gate alone decides it.
  let assert Ok(gate) = prerequisite_support.from_tables(tables:, row: 35_184)
    as "the client's row 35184 loads"
  assert prerequisite.unread_types(prerequisite: gate) == []
    as "35184 reads whole"
  assert prerequisite.check(
      prerequisite: gate,
      subject: subject_of(player: player_in(tables:, zone: 12)),
    )
    == Passes
    as "in zone 12, which no flag refuses, the row passes"
  assert prerequisite.check(
      prerequisite: gate,
      subject: subject_of(player: player_in(tables:, zone: 271)),
    )
    == Fails
    as "in zone 271, which holds flag 0x10, the row fails"
  assert prerequisite.check(
      prerequisite: gate,
      subject: subject_of(player: player_in(tables:, zone: 1271)),
    )
    == Fails
    as "in zone 1271, whose parent holds flag 0x10, the row fails"
  assert subject_of(player: player_in(tables:, zone: 12)).first_unit
    == prerequisite.TheChecker
    as "the subject is the checker"
}
