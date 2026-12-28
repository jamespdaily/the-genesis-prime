//// Generated from `schema.toml` by `tools/generate_messages`;
//// never edited by hand.
////
//// Message 0x0255 (costume_save_request), client to server: the client's save
//// of one costume: its index, its kind (0 the player's own, 1 a mannequin's),
//// the mannequin's decor id, the seven pieces, the mask of the shown slots and
//// whether to pay in service tokens. Its fields are listed in `schema.toml`
//// with the client's evidence, and the fact file's `opcode.0x255` names the
//// message.

import genesis_prime/data/message/bit_stream.{type DecodeError, type EncodeError}
import genesis_prime/data/message/costume_piece.{type CostumePiece}
import gleam/result

/// The message's number.
pub const message_id = 0x0255

/// The body of message 0x0255, its fields in wire order. A field named
/// `field_N` is the Nth of the body: its own doc names the fact that shows its
/// value is safe, and one with no such doc has no use the client's code shows.
pub type CostumeSaveRequest {
  CostumeSaveRequest(
    index: Int,
    kind: Int,
    mannequin_decor_id: Int,
    chest: CostumePiece,
    legs: CostumePiece,
    head: CostumePiece,
    shoulder: CostumePiece,
    feet: CostumePiece,
    hands: CostumePiece,
    weapon: CostumePiece,
    shown_slots: Int,
    service_token: Int,
  )
}

/// The message as the bytes of its body, or the first field that cannot be
/// written.
pub fn encode(message: CostumeSaveRequest) -> Result(BitArray, EncodeError) {
  bit_stream.new_writer()
  |> bit_stream.write_unsigned("index", message.index, 32)
  |> bit_stream.write_unsigned("kind", message.kind, 2)
  |> bit_stream.write_unsigned(
    "mannequin_decor_id",
    message.mannequin_decor_id,
    64,
  )
  |> costume_piece.write(message.chest)
  |> costume_piece.write(message.legs)
  |> costume_piece.write(message.head)
  |> costume_piece.write(message.shoulder)
  |> costume_piece.write(message.feet)
  |> costume_piece.write(message.hands)
  |> costume_piece.write(message.weapon)
  |> bit_stream.write_unsigned("shown_slots", message.shown_slots, 32)
  |> bit_stream.write_unsigned("service_token", message.service_token, 1)
  |> bit_stream.finish
}

/// The message read from the bytes of a body, or why they are not one.
pub fn decode(body: BitArray) -> Result(CostumeSaveRequest, DecodeError) {
  let reader = bit_stream.new_reader(body)
  use #(index, reader) <- result.try(bit_stream.read_unsigned(reader, 32))
  use #(kind, reader) <- result.try(bit_stream.read_unsigned(reader, 2))
  use #(mannequin_decor_id, reader) <- result.try(bit_stream.read_unsigned(
    reader,
    64,
  ))
  use #(chest, reader) <- result.try(costume_piece.read(reader))
  use #(legs, reader) <- result.try(costume_piece.read(reader))
  use #(head, reader) <- result.try(costume_piece.read(reader))
  use #(shoulder, reader) <- result.try(costume_piece.read(reader))
  use #(feet, reader) <- result.try(costume_piece.read(reader))
  use #(hands, reader) <- result.try(costume_piece.read(reader))
  use #(weapon, reader) <- result.try(costume_piece.read(reader))
  use #(shown_slots, reader) <- result.try(bit_stream.read_unsigned(reader, 32))
  use #(service_token, reader) <- result.try(bit_stream.read_unsigned(reader, 1))
  use Nil <- result.try(bit_stream.finish_reading(reader))
  Ok(CostumeSaveRequest(
    index:,
    kind:,
    mannequin_decor_id:,
    chest:,
    legs:,
    head:,
    shoulder:,
    feet:,
    hands:,
    weapon:,
    shown_slots:,
    service_token:,
  ))
}
