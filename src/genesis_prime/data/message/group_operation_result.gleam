//// Generated from `schema.toml` by `tools/generate_messages`;
//// never edited by hand.
////
//// Message 0x0443 (group_operation_result), server to client: the result of a
//// group operation the player asked for: the group id, a member's identity and
//// a 6-bit result of the GroupLib.ActionResult values; the client raises
//// Group_Operation_Result with the member's name and the result. Its fields
//// are listed in `schema.toml` with the client's evidence, and the fact file's
//// `opcode.0x443` names the message.

import genesis_prime/data/message/bit_stream.{type DecodeError, type EncodeError}
import genesis_prime/data/message/group_action_result.{type GroupActionResult}
import gleam/result

/// The message's number.
pub const message_id = 0x0443

/// The body of message 0x0443, its fields in wire order. A field named
/// `field_N` is the Nth of the body: its own doc names the fact that shows its
/// value is safe, and one with no such doc has no use the client's code shows.
pub type GroupOperationResult {
  GroupOperationResult(
    group_id: Int,
    realm_id: Int,
    character_id: Int,
    result: GroupActionResult,
  )
}

/// The message as the bytes of its body, or the first field that cannot be
/// written.
pub fn encode(message: GroupOperationResult) -> Result(BitArray, EncodeError) {
  bit_stream.new_writer()
  |> bit_stream.write_unsigned("group_id", message.group_id, 64)
  |> bit_stream.write_unsigned("realm_id", message.realm_id, 14)
  |> bit_stream.write_unsigned("character_id", message.character_id, 64)
  |> bit_stream.write_unsigned(
    "result",
    group_action_result.to_value(message.result),
    6,
  )
  |> bit_stream.finish
}

/// The message read from the bytes of a body, or why they are not one.
pub fn decode(body: BitArray) -> Result(GroupOperationResult, DecodeError) {
  let reader = bit_stream.new_reader(body)
  use #(group_id, reader) <- result.try(bit_stream.read_unsigned(reader, 64))
  use #(realm_id, reader) <- result.try(bit_stream.read_unsigned(reader, 14))
  use #(character_id, reader) <- result.try(bit_stream.read_unsigned(reader, 64))
  use #(result, reader) <- result.try(bit_stream.read_unsigned(reader, 6))
  let result = group_action_result.from_value(result)
  use Nil <- result.try(bit_stream.finish_reading(reader))
  Ok(GroupOperationResult(group_id:, realm_id:, character_id:, result:))
}
