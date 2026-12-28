//// A player's bot as the client creates it: the 0x262 of unit type 24, which its owner and
//// each viewer are written (`opcode.0x262.pet`). The create holds the health, the level and
//// Base Health: for type 24 a property left out takes the UnitProperty2 default, so the
//// bot's maximum health would be 1.

import genesis_prime/data/message/bit_stream
import genesis_prime/data/message/unit_create_pet.{
  type UnitCreatePet, UnitCreatePet,
}
import genesis_prime/data/table/creature2
import genesis_prime/data/table/id.{type Creature2Id}
import genesis_prime/data/table/loader/store as table_store
import genesis_prime/platform/socket/frame.{type Frame, Frame}
import genesis_prime/shared/creature/spawn
import genesis_prime/shared/unit/player_unit
import genesis_prime/shared/unit/unit_fields
import genesis_prime/shared/unit/unit_news.{type Pet}
import gleam/option.{None, Some}
import gleam/result

/// Why the create of a unit that stands at its owner's level, a bot or a mount, cannot be
/// made from its creature's rows.
pub type BodyError {
  NoCreatureRow
  NoHealthAtLevel
  NoDisplay
}

/// The row such a create lacks, for its log line.
pub fn body_error_text(error error: BodyError) -> String {
  case error {
    NoCreatureRow -> "Creature2 holds no row of it"
    NoHealthAtLevel -> "it has no health at this level"
    NoDisplay -> "its display group holds no display"
  }
}

/// The health and the display of a creature that stands at another unit's level: its own
/// health at that level and the first display of its group.
pub fn body_at(
  tables tables: table_store.Tables,
  creature_id creature_id: Creature2Id,
  level level: Int,
) -> Result(#(Int, Int), BodyError) {
  use row <- result.try(
    creature2.get(tables, creature_id)
    |> result.replace_error(NoCreatureRow),
  )
  use health <- result.try(
    spawn.health_at(tables:, row:, level:)
    |> result.replace_error(NoHealthAtLevel),
  )
  use display_info_id <- result.map(
    spawn.group_display(tables:, group: row.creature2_display_group_id)
    |> result.replace_error(NoDisplay),
  )
  #(health, display_info_id)
}

/// Message 0x262 for the bot as unit `unit_id`, standing at the pet's place and stamped with
/// the server's time, which the client takes a sample of from each create
/// (`0x1404586e0`). The name is empty: the client names a pet from its creature.
pub fn create(
  unit_id unit_id: Int,
  pet pet: Pet,
  server_time_ms server_time_ms: Int,
) -> UnitCreatePet {
  UnitCreatePet(
    unit_id:,
    creature_id: pet.creature_id.value,
    owner_unit_id: pet.owner_unit_id,
    unread_4: 0,
    name: "",
    tail: unit_fields.spawned_tail(
      create_flags: 0,
      health: Some(pet.health),
      level: Some(pet.level),
      interrupt_armor: None,
      base_health: Some(pet.health),
      standing: player_unit.standing(place: pet.place),
      faction_id: pet.faction_id,
      base_faction_id: pet.faction_id,
      world_object_id: 0,
      world_socket_id: 0,
      display_info_id: pet.display_info_id,
      outfit_info_id: 0,
      server_time_estimate_start: server_time_ms,
    ),
  )
}

/// The frame of `create`.
pub fn create_frame(
  unit_id unit_id: Int,
  pet pet: Pet,
  server_time_ms server_time_ms: Int,
) -> Frame {
  let body =
    bit_stream.must(
      create(unit_id:, pet:, server_time_ms:),
      unit_create_pet.encode,
    )
  Frame(message_id: unit_create_pet.message_id, body:)
}
