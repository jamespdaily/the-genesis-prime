//// Generated from `schema.toml` by `tools/generate_messages`;
//// never edited by hand.
////
//// Message 0x06BB (path_mission_update), server to client: gives the client
//// the new progress of one path mission it holds, in the form of one mission
//// of message 0x06B5; the client ignores a mission it does not hold and a
//// mission whose progress did not change (0x14056ded0). Its fields are listed
//// in `schema.toml` with the client's evidence, and the fact file's
//// `opcode.0x6bb` names the message.

import genesis_prime/data/message/bit_stream.{type DecodeError, type EncodeError}
import genesis_prime/data/message/path_mission_progress.{
  type PathMissionProgress,
}
import gleam/result

/// The message's number.
pub const message_id = 0x06BB

/// The body of message 0x06BB, its fields in wire order. A field named
/// `field_N` is the Nth of the body: its own doc names the fact that shows its
/// value is safe, and one with no such doc has no use the client's code shows.
pub type PathMissionUpdate {
  PathMissionUpdate(mission: PathMissionProgress)
}

/// The message as the bytes of its body, or the first field that cannot be
/// written.
pub fn encode(message: PathMissionUpdate) -> Result(BitArray, EncodeError) {
  bit_stream.new_writer()
  |> path_mission_progress.write(message.mission)
  |> bit_stream.finish
}

/// The message read from the bytes of a body, or why they are not one.
pub fn decode(body: BitArray) -> Result(PathMissionUpdate, DecodeError) {
  let reader = bit_stream.new_reader(body)
  use #(mission, reader) <- result.try(path_mission_progress.read(reader))
  use Nil <- result.try(bit_stream.finish_reading(reader))
  Ok(PathMissionUpdate(mission:))
}
