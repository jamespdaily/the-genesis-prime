//// A message's frame on the wire: a 32-bit length, a 16-bit message id, then
//// the body, both header fields little-endian. The length counts the whole
//// frame, its own 4 bytes and the id's 2 included, and no frame is over 131,070
//// bytes (WriteMessageFrame 0x1403355e0, MessageSizeLimit 0x140335ec0). The
//// decoder reads frames from the received bytes, as the client's
//// frame reader does: a frame may span reads and one read may hold several
//// (ReadConnectionMessages 0x1403321a0, ReadMessageFrame 0x140331990).
////
//// A message id is a plain `Int` here, not a typed id: the frame is read for
//// every packet, and a typed id costs about 5% of a hot path's time (median
//// +5.09%, about 20 ns per message) and 3 words per id held (a typed-id
//// benchmark of a read, an update and a reply). The message layer above turns
//// the id into its own type.

import genesis_prime/data/message/bit_stream
import gleam/bit_array
import gleam/bool
import gleam/int
import gleam/option.{type Option, None, Some}
import gleam/result
import gleam/string

/// The bytes of a frame before its body: the 32-bit length and the 16-bit id
/// (WriteMessageFrame 0x1403355e0 writes widths 0x20 and 0x10).
pub const header_size = 6

/// The most bytes a whole frame may hold, header included. The client's size
/// limit is 131070 (0x1FFFE) for every message in the decode (MessageSizeLimit
/// 0x140335ec0).
pub const size_limit = 131_070

/// The most bytes one read of a socket holds: the buffer the connection shell
/// gives each socket. A server choice, large enough that a whole frame takes a
/// few reads and small enough that the bytes a rule holds past a whole frame
/// (`genesis_prime/platform/client_connection.held_limit`) stay small.
pub const read_limit = 16_384

/// One message: its id and the body bytes after the header.
pub type Frame {
  Frame(message_id: Int, body: BitArray)
}

/// The frame of a message the server sends, its body written by the message's own encoder. A
/// message the server built that cannot be written is a bug.
pub fn of(
  message_id message_id: Int,
  message message: a,
  encode encode: fn(a) -> Result(BitArray, bit_stream.EncodeError),
) -> Frame {
  Frame(message_id:, body: bit_stream.must(message, encode))
}

/// Why bytes are not a frame. Every one ends the connection.
pub type FrameError {
  /// A frame held whole has fewer bytes than the header.
  ShorterThanHeader(bytes: Int)
  /// The length field is below the 6 bytes of the header
  /// (ParseWrappedMessage 0x140331620 refuses a length under 6).
  LengthBelowHeader(length: Int)
  /// The length field is above the size limit.
  LengthOverLimit(length: Int)
  /// A frame held whole has a different number of bytes than its length field
  /// says.
  LengthDisagrees(length: Int, bytes: Int)
  /// A message id that does not fit in 16 bits.
  MessageIdOutOfRange(message_id: Int)
}

/// The bytes of a frame for a message id and body: the length, the id, then
/// the body. Fails when the id does not fit in 16 bits or the whole frame
/// would be over the size limit, which the client does not write either.
pub fn encode(
  message_id message_id: Int,
  body body: BitArray,
) -> Result(BitArray, FrameError) {
  use <- bool.guard(
    when: message_id < 0 || message_id > 0xFFFF,
    return: Error(MessageIdOutOfRange(message_id)),
  )
  let length = header_size + bit_array.byte_size(body)
  use <- bool.guard(
    when: length > size_limit,
    return: Error(LengthOverLimit(length)),
  )
  Ok(<<length:size(32)-little, message_id:size(16)-little, body:bits>>)
}

/// The bytes of `encode`, for a frame whose id and body the caller keeps within
/// the header's limits. A failure is the server's bug, so it ends the process
/// naming the message id and the error, never the body, which may be 131 KB.
pub fn must_encode(
  message_id message_id: Int,
  body body: BitArray,
) -> BitArray {
  case encode(message_id:, body:) {
    Ok(bytes) -> bytes
    Error(error) ->
      panic as {
        "message "
        <> message_text(message_id:)
        <> ": "
        <> describe(error:)
        <> " ("
        <> string.inspect(error)
        <> ")"
      }
  }
}

/// A message id as the log and every crash write it: four hex digits, as in
/// `0x0244`, or plainly in decimal when it is negative, which no header holds.
pub fn message_text(message_id message_id: Int) -> String {
  case message_id < 0 {
    True -> int.to_string(message_id)
    False ->
      "0x"
      <> string.pad_start(string.uppercase(int.to_base16(message_id)), 4, "0")
  }
}

/// The first frame whole in the received bytes and the bytes after it, or
/// `None` when its end has not arrived. A length below the header or over the
/// size limit is an error as soon as its 4 bytes have arrived. A rule that
/// must stop between two frames of one read keeps the bytes after the first.
pub fn take(
  received received: BitArray,
) -> Result(Option(#(Frame, BitArray)), FrameError) {
  case received {
    <<length:size(32)-little, _:bits>> -> {
      use Nil <- result.try(check_length(length))
      case received {
        <<whole:bytes-size(length), rest:bytes>> ->
          result.map(read(whole), fn(frame) { Some(#(frame, rest)) })
        _ -> Ok(None)
      }
    }
    _ -> Ok(None)
  }
}

/// A sentence that says why bytes are not a frame, for the log.
pub fn describe(error error: FrameError) -> String {
  case error {
    ShorterThanHeader(..) -> "a frame shorter than its header"
    LengthBelowHeader(..) -> "a length below the header"
    LengthOverLimit(..) -> "a frame over the size limit"
    LengthDisagrees(..) -> "a length that disagrees with the frame"
    MessageIdOutOfRange(..) -> "a message id out of range"
  }
}

fn check_length(length: Int) -> Result(Nil, FrameError) {
  use <- bool.guard(
    when: length < header_size,
    return: Error(LengthBelowHeader(length)),
  )
  use <- bool.guard(
    when: length > size_limit,
    return: Error(LengthOverLimit(length)),
  )
  Ok(Nil)
}

fn read(whole: BitArray) -> Result(Frame, FrameError) {
  case whole {
    <<_:size(32), message_id:size(16)-little, body:bytes>> ->
      Ok(Frame(message_id:, body:))
    _ -> Error(ShorterThanHeader(bit_array.byte_size(whole)))
  }
}

/// Reads one frame held whole in memory, such as the inner frame of a wrapper
/// message. Its length field must equal the number of bytes.
pub fn parse(whole whole: BitArray) -> Result(Frame, FrameError) {
  let bytes = bit_array.byte_size(whole)
  case whole {
    <<length:size(32)-little, _:bits>> ->
      case check_length(length) {
        Error(error) -> Error(error)
        Ok(Nil) ->
          case bytes < header_size {
            True -> Error(ShorterThanHeader(bytes))
            False ->
              case length == bytes {
                True -> read(whole)
                False -> Error(LengthDisagrees(length:, bytes:))
              }
          }
      }
    _ -> Error(ShorterThanHeader(bytes))
  }
}
