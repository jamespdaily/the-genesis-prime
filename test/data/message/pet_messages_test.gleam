//// The layouts a bot's start and end are told with, against the client's readers: the data of
//// a type 24 create of 0x262 (`opcode.0x262.pet`, reader 0x140096b50), 0x68 (`opcode.0x68`,
//// reader 0x14008cdf0) and 0x77f (`opcode.0x77f`), and those of the pet bar's messages
//// (`opcode.0x68e`, `opcode.0x73`, `opcode.0x68a`, `opcode.0x96`). The bytes are written here
//// from the readers' and writers' widths, the stream's first bit the lowest of the first byte.

import genesis_prime/data/message/cast_bar_shortcut.{CastBarShortcut}
import genesis_prime/data/message/pet_added.{PetAdded}
import genesis_prime/data/message/pet_button_pressed.{PetButtonPressed}
import genesis_prime/data/message/pet_command_pressed.{PetCommandPressed}
import genesis_prime/data/message/pet_removed.{PetRemoved}
import genesis_prime/data/message/pet_stance_changed.{PetStanceChanged}
import genesis_prime/data/message/pet_stance_chosen.{PetStanceChosen}
import genesis_prime/data/message/unit_create_pet.{UnitCreatePet}
import genesis_prime/data/message/unit_create_tail.{UnitCreateTail}
import gleam/int
import tools/owned_test

fn tail() -> unit_create_tail.UnitCreateTail {
  UnitCreateTail(
    create_flags: 0,
    stats: [],
    server_time_estimate_start: 0,
    movement_commands: [],
    properties: [],
    item_visuals: [],
    casts: [],
    cast_id: 0,
    faction_id: 167,
    base_faction_id: 167,
    tagged_by_unit_id: 0,
    tagged_by_group_id: 0,
    unread_14: 0,
    world_object_id: 0,
    world_socket_id: 0,
    cluster_id: 0,
    field_20: 0,
    minimap_marker_id: 0,
    display_info_id: 31_000,
    outfit_info_id: 0,
  )
}

/// 2 to the power of `bits`.
fn past(bits: Int) -> Int {
  int.bitwise_shift_left(1, bits)
}

pub fn the_type_24_create_and_the_pet_messages_match_the_clients_layout_test() -> Nil {
  use <- owned_test.run(5000)
  let assert Ok(body) =
    unit_create_pet.encode(UnitCreatePet(
      unit_id: 1_073_748_993,
      creature_id: 42_683,
      owner_unit_id: 7,
      unread_4: 0,
      name: "",
      tail: tail(),
    ))
  // The unit id (32 bits), the type 24 (6), the creature (18), the owner (32) and the value
  // no reader takes for this type (15): 103 bits.
  let assert <<head:unsigned-little-size(104), _:bytes>> = body
  assert int.bitwise_and(head, past(103) - 1)
    == 1_073_748_993 + 24 * past(32) + 42_683 * past(38) + 7 * past(56)
  // The unit id (32), the Spell4 id (18), the valid stances (5) and the stance (5).
  assert pet_added.encode(PetAdded(
      unit_id: 1_073_748_993,
      spell4_id: 42_814,
      valid_stances: 0x1f,
      stance: 0x01,
    ))
    == Ok(<<0x01, 0x1C, 0x00, 0x40, 0x3E, 0xA7, 0xFC, 0x00>>)
  assert pet_removed.encode(PetRemoved(unit_id: 0x8000_0401))
    == Ok(<<0x01, 0x04, 0x00, 0x80>>)
}

pub fn the_pet_command_messages_match_the_clients_layout_test() -> Nil {
  use <- owned_test.run(5000)
  // 0x68e: the pet's unit id (32 bits) and the stance's bit (5).
  let stance = <<0x44, 0x33, 0x22, 0x11, 0x10>>
  assert pet_stance_chosen.decode(stance)
    == Ok(PetStanceChosen(unit_id: 0x1122_3344, stance: 0x10))
  assert pet_stance_changed.encode(PetStanceChanged(
      unit_id: 0x1122_3344,
      stance: 0x10,
    ))
    == Ok(stance)
  // 0x73 and 0x68a: the bar (32 bits) and the slot (32).
  let pressed = <<0x44, 0x33, 0x22, 0x11, 0x88, 0x77, 0x66, 0x55>>
  assert pet_command_pressed.decode(pressed)
    == Ok(PetCommandPressed(bar: 0x1122_3344, slot: 0x5566_7788))
  assert pet_button_pressed.decode(pressed)
    == Ok(PetButtonPressed(bar: 0x1122_3344, slot: 0x5566_7788))
  // 0x96: the cast id (32 bits), the slot (4), the bar (4), the target (32) and the point's
  // three floats: 1.5, -2.5 and 3.5.
  assert cast_bar_shortcut.decode(<<
      0x44, 0x33, 0x22, 0x11, 0x13, 0xDD, 0xCC, 0xBB, 0xAA, 0x00, 0x00, 0xC0,
      0x3F, 0x00, 0x00, 0x20, 0xC0, 0x00, 0x00, 0x60, 0x40,
    >>)
    == Ok(CastBarShortcut(
      client_cast_id: 0x1122_3344,
      slot: 3,
      bar: 1,
      target_unit_id: 0xAABB_CCDD,
      x: 0x3FC0_0000,
      y: 0xC020_0000,
      z: 0x4060_0000,
    ))
}
