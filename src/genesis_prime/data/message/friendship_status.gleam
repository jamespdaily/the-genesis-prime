//// Generated from `schema.toml` by `tools/generate_messages`;
//// never edited by hand.
////
//// Message 0x03A6 (friendship_status), server to client: the player's own
//// account status in the friendship lists: the public note, the display name,
//// the presence state and whether stranger invites are ignored; the client
//// keeps them for FriendshipLib.GetPersonalStatus, whose strDisplayName the
//// Add Friend button formats (what an Add Friend error of 2026-12-02 was
//// caused by is open: the client hands Lua a text of no characters when this
//// message never arrives, so the unset name is not the cause). Its fields are
//// listed in `schema.toml` with the client's evidence, and the fact file's
//// `opcode.0x3a6` names the message.

import genesis_prime/data/message/bit_stream.{type DecodeError, type EncodeError}
import genesis_prime/data/message/friendship_presence.{type FriendshipPresence}
import gleam/result

/// The message's number.
pub const message_id = 0x03A6

/// The body of message 0x03A6, its fields in wire order. A field named
/// `field_N` is the Nth of the body: its own doc names the fact that shows its
/// value is safe, and one with no such doc has no use the client's code shows.
pub type FriendshipStatus {
  FriendshipStatus(
    public_note: String,
    display_name: String,
    presence: FriendshipPresence,
    ignore_stranger_invites: Int,
  )
}

/// The message as the bytes of its body, or the first field that cannot be
/// written.
pub fn encode(message: FriendshipStatus) -> Result(BitArray, EncodeError) {
  bit_stream.new_writer()
  |> bit_stream.write_wide_text("public_note", message.public_note)
  |> bit_stream.write_wide_text("display_name", message.display_name)
  |> bit_stream.write_unsigned(
    "presence",
    friendship_presence.to_value(message.presence),
    3,
  )
  |> bit_stream.write_unsigned(
    "ignore_stranger_invites",
    message.ignore_stranger_invites,
    1,
  )
  |> bit_stream.finish
}

/// The message read from the bytes of a body, or why they are not one.
pub fn decode(body: BitArray) -> Result(FriendshipStatus, DecodeError) {
  let reader = bit_stream.new_reader(body)
  use #(public_note, reader) <- result.try(bit_stream.read_wide_text(reader))
  use #(display_name, reader) <- result.try(bit_stream.read_wide_text(reader))
  use #(presence, reader) <- result.try(bit_stream.read_unsigned(reader, 3))
  let presence = friendship_presence.from_value(presence)
  use #(ignore_stranger_invites, reader) <- result.try(bit_stream.read_unsigned(
    reader,
    1,
  ))
  use Nil <- result.try(bit_stream.finish_reading(reader))
  Ok(FriendshipStatus(
    public_note:,
    display_name:,
    presence:,
    ignore_stranger_invites:,
  ))
}
