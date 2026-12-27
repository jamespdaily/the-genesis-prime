//// The layouts a bot's start and end are told with, against the client's readers: the data of
//// a type 24 create of 0x262 (`opcode.0x262.pet`, reader 0x140096b50), 0x68 (`opcode.0x68`,
//// reader 0x14008cdf0) and 0x77f (`opcode.0x77f`). The bytes are written here from the
//// readers' widths, the stream's first bit the lowest of the first byte.

import genesis_prime/data/message/pet_added.{PetAdded}
import genesis_prime/data/message/pet_removed.{PetRemoved}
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
