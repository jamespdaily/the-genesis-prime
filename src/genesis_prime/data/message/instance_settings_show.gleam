//// Generated from `schema.toml` by `tools/generate_messages`;
//// never edited by hand.
////
//// Message 0x0164 (instance_settings_show), server to client: shows the
//// instance settings dialog for a portal, whatever the portal's type; only for
//// a type 1 portal does the client also start interaction 0x24. Its fields are
//// listed in `schema.toml` with the client's evidence, and the fact file's
//// `opcode.0x164` names the message.

import genesis_prime/data/message/bit_stream.{type DecodeError, type EncodeError}
import gleam/result

/// The message's number.
pub const message_id = 0x0164

/// The body of message 0x0164, its fields in wire order. A field named
/// `field_N` is the Nth of the body: its own doc names the fact that shows its
/// value is safe, and one with no such doc has no use the client's code shows.
pub type InstanceSettingsShow {
  InstanceSettingsShow(
    unit_id: Int,
    allowed_difficulties: Int,
    /// Open: What did the nine flag bits the client does not read mean? Bit 0
    /// lets the player choose level scaling and bit 9 says the instance has
    /// prime levels (opcode.0x164).
    flags: Int,
    existing_difficulty: Int,
    max_prime_level_world: Int,
    max_prime_level_group: Int,
    /// Open: What did retail put in the scaling level? The stock dialog does
    /// not use it (opcode.0x164).
    scaling_level: Int,
    existing_scaling: Int,
    existing_prime_level: Int,
    is_raid: Int,
    prime_allowed: Int,
  )
}

/// The message as the bytes of its body, or the first field that cannot be
/// written.
pub fn encode(message: InstanceSettingsShow) -> Result(BitArray, EncodeError) {
  bit_stream.new_writer()
  |> bit_stream.write_unsigned("unit_id", message.unit_id, 32)
  |> bit_stream.write_unsigned(
    "allowed_difficulties",
    message.allowed_difficulties,
    2,
  )
  |> bit_stream.write_unsigned("flags", message.flags, 11)
  |> bit_stream.write_unsigned(
    "existing_difficulty",
    message.existing_difficulty,
    2,
  )
  |> bit_stream.write_unsigned(
    "max_prime_level_world",
    message.max_prime_level_world,
    8,
  )
  |> bit_stream.write_unsigned(
    "max_prime_level_group",
    message.max_prime_level_group,
    8,
  )
  |> bit_stream.write_unsigned("scaling_level", message.scaling_level, 8)
  |> bit_stream.write_unsigned("existing_scaling", message.existing_scaling, 1)
  |> bit_stream.write_unsigned(
    "existing_prime_level",
    message.existing_prime_level,
    8,
  )
  |> bit_stream.write_unsigned("is_raid", message.is_raid, 1)
  |> bit_stream.write_unsigned("prime_allowed", message.prime_allowed, 1)
  |> bit_stream.finish
}

/// The message read from the bytes of a body, or why they are not one.
pub fn decode(body: BitArray) -> Result(InstanceSettingsShow, DecodeError) {
  let reader = bit_stream.new_reader(body)
  use #(unit_id, reader) <- result.try(bit_stream.read_unsigned(reader, 32))
  use #(allowed_difficulties, reader) <- result.try(bit_stream.read_unsigned(
    reader,
    2,
  ))
  use #(flags, reader) <- result.try(bit_stream.read_unsigned(reader, 11))
  use #(existing_difficulty, reader) <- result.try(bit_stream.read_unsigned(
    reader,
    2,
  ))
  use #(max_prime_level_world, reader) <- result.try(bit_stream.read_unsigned(
    reader,
    8,
  ))
  use #(max_prime_level_group, reader) <- result.try(bit_stream.read_unsigned(
    reader,
    8,
  ))
  use #(scaling_level, reader) <- result.try(bit_stream.read_unsigned(reader, 8))
  use #(existing_scaling, reader) <- result.try(bit_stream.read_unsigned(
    reader,
    1,
  ))
  use #(existing_prime_level, reader) <- result.try(bit_stream.read_unsigned(
    reader,
    8,
  ))
  use #(is_raid, reader) <- result.try(bit_stream.read_unsigned(reader, 1))
  use #(prime_allowed, reader) <- result.try(bit_stream.read_unsigned(reader, 1))
  use Nil <- result.try(bit_stream.finish_reading(reader))
  Ok(InstanceSettingsShow(
    unit_id:,
    allowed_difficulties:,
    flags:,
    existing_difficulty:,
    max_prime_level_world:,
    max_prime_level_group:,
    scaling_level:,
    existing_scaling:,
    existing_prime_level:,
    is_raid:,
    prime_allowed:,
  ))
}
