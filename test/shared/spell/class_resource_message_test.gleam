//// The messages a class resource travels in: the player's own 0x262, which sets a
//// resource slot only by a stat in the float form and its maximum by the slot's
//// ResourceMax property, and 0x935, the only message that changes a slot after it.
//// Expected values come from these places:
//// - The client: `0x140096230` (a 0x262 stat is a 5-bit id, a 2-bit form and its
////   value: form 0 a 32-bit integer, form 1 a 32-bit float), `0x140458140` and
////   `opcode.0x262.resource_stats` (stats 2 to 9 set slots 0 to 7 only in form 1),
////   `UnitProperty2.ResourceMax_0` and `0x140466360` (ResourceMax_n is property 9 +
////   n for slots 0 to 6), `0x1404584b0` (a property's base and value),
////   `0x1400975b0` and `opcode.0x935` (0x935 is a 32-bit unit, a 5-bit stat and a
////   float), `opcode.0x938.resource_stats` (0x938 of stats 2 to 9 zeroes the slot).
//// - The step's design (issue 403, the Design artifact's values table): each
////   class's slot, maximum and start.
//// - The bit stream writes each field from its lowest bit up, in field order, as
////   the client's reader reads it (the 0x938 vector of combat_message_vector_test).
////
//// - The design of issue 945: Focus is stat 1 (`ApplyUnitStat` 0x1403d9a60 case 1,
////   `SetUnitStatsFromCreate` 0x140458140 case 1: the float form only, at the unit's
////   +0x218) with its maximum as property 5 (`GetMaxFocus` 0x14064a810), for the
////   classes whose level grants cost it, at the pool of 1000 (the server's choice).
////
//// Gap: no vector here is a client's or a recording's bytes. The 0x935 vector and
//// the bytes of each 0x262 resource stat are built by hand from the schema's field
//// order and sizes. The loadout session recorded live (`wire_recording`) shows the
//// client taking the 0x262 with the stat and the ResourceMax property (its verdict
//// holds no failure), but it holds no 0x935 and does not state the stat's bytes.

import genesis_prime/data/message/bit_stream
import genesis_prime/data/message/float32
import genesis_prime/data/message/unit_create_player.{type UnitCreatePlayer}
import genesis_prime/data/message/unit_float_stat_changed.{UnitFloatStatChanged}
import genesis_prime/data/message/unit_stat.{type UnitStat, UnitStat}
import genesis_prime/data/message/unit_stat_changed
import genesis_prime/data/message/unit_stat_float.{UnitStatFloat}
import genesis_prime/data/message/unit_stat_value
import genesis_prime/data/table/id.{ClassId}
import genesis_prime/platform/store/store
import genesis_prime/shared/spell/class_resource
import genesis_prime/shared/unit/player_unit
import genesis_prime/shared/unit/unit_fields
import gleam/list
import gleam/result
import support/game_connection_support
import support/message_support
import support/place_support
import support/unit_support
import tools/owned_test
import unit/cast/class_resource_support

/// The bytes a stat is written as, alone.
fn stat_bytes(stat: UnitStat) -> BitArray {
  let assert Ok(bytes) =
    bit_stream.new_writer()
    |> unit_stat.write(stat)
    |> bit_stream.finish
    as "a stat fits its fields"
  bytes
}

/// The record of a new player of the class, as its own client is created with it.
fn player_of(class_id: Int) -> UnitCreatePlayer {
  let character =
    store.Character(
      ..game_connection_support.world_character(),
      class_id: ClassId(class_id),
    )
  let unit =
    unit_support.bare_unit(
      character:,
      place: place_support.live_character_place(),
      unit_id: 9,
      body: [],
    )
  player_unit.with_resource(
    record: player_unit.create(unit:, realm_id: 1),
    resource: class_resource_support.resource_of(class_id),
  )
}

// ---- 1: the start value, as a stat in the float form ----

pub fn a_new_players_0x262_carries_its_slots_stat_in_the_float_form_at_its_start_for_each_class_test() -> Nil {
  use <- owned_test.run(30_000)
  // Class id, the stat (slot + 2) and the bytes of the stat at its start: the stat
  // in 5 bits, form 1 in 2, then the float's 32 bits.
  let expected = [
    #(1, 3, "23 00 00 00 00"),
    #(2, 3, "23 00 00 00 00"),
    #(3, 3, "23 00 00 00 00"),
    #(4, 3, "23 00 00 40 20"),
    #(5, 5, "25 00 00 64 21"),
    #(7, 6, "26 00 00 64 21"),
  ]
  list.each(expected, fn(class) {
    let #(class_id, stat_id, bytes) = class
    let player = player_of(class_id)
    let assert [stat] =
      list.filter(player.tail.stats, fn(stat) {
        stat.stat_id >= 2 && stat.stat_id <= 9
      })
      as "one resource stat: the slot the class's bar reads (0x14064fdb0)"
    assert stat.stat_id == stat_id
    assert stat_bytes(stat) == message_support.hex(bytes)
      as "Warrior, Engineer and Esper start at 0.0; the Medic at 4.0 (0x40800000); the Stalker and Spellslinger at 100.0 (0x42C80000); the bytes are built by hand from the schema (module gap)"
  })
}

pub fn the_same_stat_in_the_integer_form_is_another_form_on_the_wire_test() -> Nil {
  use <- owned_test.run(5000)
  let float_form =
    UnitStat(
      stat_id: 5,
      value: unit_stat_value.Float(UnitStatFloat(value: float32.to_bits(100.0))),
    )
  let integer_form = unit_fields.integer_stat(stat_id: 5, value: 100)
  assert stat_bytes(integer_form) == message_support.hex("05 32 00 00 00")
    as "form 0 (bits 5 and 6 clear), then the integer 100: the client stores 0 in the slot for it (opcode.0x262.resource_stats)"
  assert stat_bytes(float_form) == message_support.hex("25 00 00 64 21")
    as "form 1, then the float 100.0; both vectors are built by hand from the schema (module gap)"
  let assert Ok(#(read, _)) =
    unit_stat.read(bit_stream.new_reader(stat_bytes(float_form)))
  assert read == float_form as "the float form reads back as written"
}

// ---- 2: the maximum, as the slot's ResourceMax property ----

pub fn a_new_players_0x262_carries_its_slots_resource_max_at_the_classes_maximum_test() -> Nil {
  use <- owned_test.run(30_000)
  let expected = [
    #(1, 10, 1000.0),
    #(2, 10, 100.0),
    #(3, 10, 5.0),
    #(4, 10, 4.0),
    #(5, 12, 100.0),
    #(7, 13, 100.0),
  ]
  list.each(expected, fn(class) {
    let #(class_id, property_id, max) = class
    let player = player_of(class_id)
    let assert Ok(property) =
      list.find(player.tail.properties, fn(property) {
        property.property_id == property_id
      })
      as "ResourceMax_1 is property 10, ResourceMax_3 12, ResourceMax_4 13 (UnitProperty2.ResourceMax_0)"
    assert property.value == float32.to_bits(max)
      && property.base == float32.to_bits(max)
      as "base and value alike (0x1404584b0), at the design's maximum"
    assert list.filter(player.tail.properties, fn(property) {
        property.property_id >= 9 && property.property_id <= 15
      })
      == [property]
      as "no other resource slot is given a maximum"
  })
}

// ---- 3: 0x935, and never 0x938, for a slot's change ----

pub fn a_slot_change_is_0x935_of_a_32_bit_unit_a_5_bit_stat_and_a_float_test() -> Nil {
  use <- owned_test.run(5000)
  assert unit_float_stat_changed.message_id == 0x935
    as "opcode.0x935: message 0x935 (2357)"
  message_support.assert_codec(
    name: "opcode.0x935: unit 0x1001, stat 5 (slot 3), 35.0 (0x420C0000); bytes built by hand from the schema, no recorded 0x935 (module gap)",
    body: message_support.hex("01 10 00 00 05 00 80 41 08"),
    value: UnitFloatStatChanged(
      unit_id: 0x1001,
      stat_id: 5,
      value: float32.to_bits(35.0),
    ),
    encode: unit_float_stat_changed.encode,
    decode: unit_float_stat_changed.decode,
  )
}

pub fn the_server_writes_0x938_only_for_the_shield_never_a_resource_stat_test() -> Nil {
  use <- owned_test.run(5000)
  // A 0x938 of stat 3 (slot 1), value 123: the stat's 5 bits are 3.
  let resource = message_support.hex("01 10 00 00 63 0f 00 00 00")
  assert unit_stat_changed.decode(resource) |> result.is_error
    as "opcode.0x938.resource_stats: a 0x938 of stats 2 to 9 sets the slot to 0, so the server's 0x938 holds stat 20 alone"
}

// ---- Focus: stat 1 and property 5 ----

/// The player's own 0x262 of a new character of the class, as the connection writes it
/// at entry.
fn entered_player_of(class_id: Int) -> UnitCreatePlayer {
  game_connection_support.player_in(
    game_connection_support.entered_as(
      store.Character(
        ..game_connection_support.world_character(),
        class_id: ClassId(class_id),
      ),
    ).1,
  )
}

pub fn a_healers_0x262_carries_stat_1_in_the_float_form_at_the_pool_and_property_5_at_the_pool_and_no_other_class_carries_either_test() -> Nil {
  use <- owned_test.run(60_000)
  // Class id, whether the class holds Focus.
  [
    #(1, False),
    #(2, False),
    #(3, True),
    #(4, True),
    #(5, False),
    #(7, True),
  ]
  |> list.each(fn(row) {
    let #(class_id, holds_focus) = row
    let player = entered_player_of(class_id)
    let focus_stats =
      list.filter(player.tail.stats, fn(stat) { stat.stat_id == 1 })
    let pools =
      list.filter(player.tail.properties, fn(property) {
        property.property_id == 5
      })
    case holds_focus {
      True -> {
        let assert [stat] = focus_stats as "one stat 1 in the 0x262 of a healer"
        assert stat
          == UnitStat(
            stat_id: 1,
            value: unit_stat_value.Float(
              UnitStatFloat(value: float32.to_bits(1000.0)),
            ),
          )
          as "form 1, the float form the client keeps (0x140458140 case 1), at the pool of 1000 (the server's choice)"
        assert stat_bytes(stat) == message_support.hex("21 00 00 3d 22")
          as "stat 1 in 5 bits, form 1 in 2, then 1000.0 (0x447A0000); built by hand from the schema (module gap)"
        let assert [pool] = pools as "one property 5"
        assert pool.base == float32.to_bits(1000.0)
          && pool.value == float32.to_bits(1000.0)
          as "base and value alike (0x1404584b0)"
      }
      False -> {
        assert focus_stats == [] && pools == []
          as "a Warrior, Engineer or Stalker holds no Focus: no stat 1 and no property 5"
      }
    }
  })
  assert stat_bytes(unit_fields.integer_stat(stat_id: 1, value: 1000))
    == message_support.hex("01 f4 01 00 00")
    as "stat 1 in the integer form is form 0, which the client stores as 0 (0x140458140 case 1: the float form only), as the same stat of a slot is (the_same_stat_in_the_integer_form_is_another_form_on_the_wire_test)"
}

pub fn a_focus_change_is_0x935_of_stat_1_and_the_server_never_writes_0x938_for_it_test() -> Nil {
  use <- owned_test.run(5000)
  message_support.assert_codec(
    name: "opcode.0x935: unit 0x1001, stat 1 (Focus), 35.0 (0x420C0000); bytes built by hand from the schema, no recorded 0x935 (module gap)",
    body: message_support.hex("01 10 00 00 01 00 80 41 08"),
    value: UnitFloatStatChanged(
      unit_id: 0x1001,
      stat_id: 1,
      value: float32.to_bits(35.0),
    ),
    encode: unit_float_stat_changed.encode,
    decode: unit_float_stat_changed.decode,
  )
  let focus = message_support.hex("01 10 00 00 61 0f 00 00 00")
  assert unit_stat_changed.decode(focus) |> result.is_error
    as "opcode.0x938.resource_stats: a 0x938 passes a float of 0 for the stat, so it cannot set Focus: the server's 0x938 holds stat 20 alone"
}

pub fn resource_max_property_answers_5_for_slot_minus_1_and_a_healers_0x262_resource_max_is_its_class_slots_only_test() -> Nil {
  use <- owned_test.run(60_000)
  assert unit_fields.resource_max_property(slot: -1) == 5
    as "UnitProperty2 5 is BaseFocusPool, Focus's maximum (GetMaxFocus 0x14064a810); without a case slot -1 would answer 8, HealthRegenMultiplier"
  assert unit_fields.resource_max_property(slot: 1) == 10
    as "ResourceMax_1 (0x140466360)"
  // Class id, the class slot's ResourceMax property and its maximum.
  [#(3, 10, 5.0), #(4, 10, 4.0), #(7, 13, 100.0)]
  |> list.each(fn(row) {
    let #(class_id, resource_max, maximum) = row
    let player = entered_player_of(class_id)
    let max_of = fn(property_id) {
      list.find(player.tail.properties, fn(property) {
        property.property_id == property_id
      })
    }
    let assert Ok(slot_max) = max_of(resource_max)
      as "the class slot's ResourceMax is listed"
    assert slot_max.value == float32.to_bits(maximum)
    let assert Ok(pool) = max_of(5) as "property 5 is listed"
    assert pool.value == float32.to_bits(1000.0)
    assert max_of(8) == Error(Nil)
      as "property 8 (HealthRegenMultiplier) stays at its default: the Focus maximum is not written to it"
    let assert Ok(sprint_max) = max_of(9)
      as "property 9, ResourceMax_0, is the sprint energy's maximum, which every class holds"
    assert sprint_max.value == float32.to_bits(1000.0)
    assert list.filter(player.tail.properties, fn(property) {
        property.property_id >= 9 && property.property_id <= 15
      })
      == [sprint_max, slot_max]
      as "no other resource slot is given a maximum: the sprint energy's (slot 0) and the class slot's alone"
  })
}

// ---- Dash energy: stat 9 and property 38 ----

pub fn a_new_players_0x262_carries_stat_9_as_a_float_at_the_dash_maximum_and_property_38_at_it_for_every_class_test() -> Nil {
  use <- owned_test.run(10_000)
  class_resource.playable_class_ids()
  |> list.each(fn(class_id) {
    let player = entered_player_of(class_id)
    let assert [stat] =
      list.filter(player.tail.stats, fn(stat) { stat.stat_id == 9 })
      as "one stat 9, the dash energy (slot 7, ApplyUnitStat case 9), whatever the class"
    assert stat
      == UnitStat(
        stat_id: 9,
        value: unit_stat_value.Float(
          UnitStatFloat(value: float32.to_bits(200.0)),
        ),
      )
      as "form 1, the float form the client keeps, at the maximum of 200 (the client's rows: Spell4Effects take 200 off property 38 to disable dashing and add 100 for one more; full at entry is a server choice)"
    assert stat_bytes(stat) == message_support.hex("29 00 00 a4 21")
      as "stat 9 in 5 bits, form 1 in 2, then 200.0 (0x43480000); built by hand from the schema (module gap)"
    let assert [maximum] =
      list.filter(player.tail.properties, fn(property) {
        property.property_id == 38
      })
      as "one property 38, ResourceMax_7"
    assert maximum.base == float32.to_bits(200.0)
      && maximum.value == float32.to_bits(200.0)
      as "base and value alike (0x1404584b0)"
  })
  assert stat_bytes(unit_fields.integer_stat(stat_id: 9, value: 200))
    == message_support.hex("09 64 00 00 00")
    as "stat 9 in the integer form is form 0, which the client stores as 0 (the_same_stat_in_the_integer_form_is_another_form_on_the_wire_test)"
}

// ---- Sprint energy: stat 2 and properties 9 and 16 ----

pub fn a_new_players_0x262_carries_stat_2_as_a_float_at_the_sprint_maximum_and_properties_9_and_16_at_it_and_the_factor_for_every_class_test() -> Nil {
  use <- owned_test.run(10_000)
  class_resource.playable_class_ids()
  |> list.each(fn(class_id) {
    let player = entered_player_of(class_id)
    let assert [stat] =
      list.filter(player.tail.stats, fn(stat) { stat.stat_id == 2 })
      as "one stat 2, the sprint energy (slot 0, ApplyUnitStat case 2), whatever the class"
    assert stat
      == UnitStat(
        stat_id: 2,
        value: unit_stat_value.Float(
          UnitStatFloat(value: float32.to_bits(1000.0)),
        ),
      )
      as "form 1, the float form the client keeps, at the maximum of 1000 (a marked guess: no client table holds the maximum; full at entry is a guess too)"
    assert stat_bytes(stat) == message_support.hex("22 00 00 3d 22")
      as "stat 2 in 5 bits, form 1 in 2, then 1000.0 (0x447A0000); built by hand from the schema (module gap)"
    let assert [maximum] =
      list.filter(player.tail.properties, fn(property) {
        property.property_id == 9
      })
      as "one property 9, ResourceMax_0 (UnitProperty2.ResourceMax_0)"
    assert maximum.base == float32.to_bits(1000.0)
      && maximum.value == float32.to_bits(1000.0)
      as "base and value alike (0x1404584b0)"
    let assert [factor] =
      list.filter(player.tail.properties, fn(property) {
        property.property_id == 16
      })
      as "one property 16, ResourceRegenMultiplier_0"
    assert factor.base == float32.to_bits(1.0)
      && factor.value == float32.to_bits(1.0)
      as "base and value alike, at 1: a marked guess, since the client's default of 0 would stop the refill"
  })
  assert stat_bytes(unit_fields.integer_stat(stat_id: 2, value: 1000))
    == message_support.hex("02 f4 01 00 00")
    as "stat 2 in the integer form is form 0, which the client stores as 0 (the_same_stat_in_the_integer_form_is_another_form_on_the_wire_test)"
}
