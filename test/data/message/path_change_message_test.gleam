//// The four messages of a path change and a path unlock against the client's own writers and
//// readers: 0x06B2 and 0x06BD, which the client sends, and 0x06B3 and 0x06BE, which it reads.
//// Expected values come from these places.
//// - `opcode.0x6b2`, writer 0x14008bc60: the path in 3 bits (PlayerPathLib.PlayerPathType), then
////   one bit that is 1 when the player pays to skip the change cooldown.
//// - `opcode.0x6b3`, reader 0x14008d560: one 8-bit result, a CodeEnumGenericError value. The
////   sender 0x14056f650 of 0x6b2 and the Lua of PlayerPath name the codes the client itself
////   reports: 162 (0xa2) to 168 (0xa8).
//// - `opcode.0x6bd`, writer 0x14007edf0: the path in 3 bits.
//// - `opcode.0x6be`, reader 0x14008d500: the result in 8 bits, then the unlocked paths in 4 bits,
////   bit n for path n.
//// No recording holds a vector for any of the four: none of 739 recording folders (738 sittings
//// of this server and the one folder of test/wire_recording) has a frame of 0x06B2, 0x06B3, 0x06BD
//// or 0x06BE, so the client's writers and readers above are the only evidence.
//// The bit stream puts a field from the lowest bit up (`message_support.packed`), so the bodies
//// below are the widths of the client's code in its order, and a few are written byte by byte, so
//// their bytes owe nothing to the codec under test.

import genesis_prime/data/message/bit_stream
import genesis_prime/data/message/path_change_request.{PathChangeRequest}
import genesis_prime/data/message/path_change_result.{PathChangeResult}
import genesis_prime/data/message/path_unlock_request.{PathUnlockRequest}
import genesis_prime/data/message/path_unlock_result.{PathUnlockResult}
import gleam/bit_array
import gleam/int
import gleam/list
import support/message_support
import tools/owned_test

/// The results the tests write: the success 0, the codes 162 to 168 the client's own checks give,
/// and the end of the 8 bits.
fn results() -> List(Int) {
  [0, 162, 163, 164, 165, 166, 167, 168, 255]
}

pub fn path_change_request_matches_the_clients_writer_test() -> Nil {
  use <- owned_test.run(5000)
  // Every path of the 3 bits with each value of the pay flag, in the writer's order: the path
  // first, then the flag.
  int.range(from: 0, to: 8, with: Nil, run: fn(_, path) {
    int.range(from: 0, to: 2, with: Nil, run: fn(_, pays_to_skip_cooldown) {
      message_support.assert_codec(
        name: "0x6b2 with the path "
          <> int.to_string(path)
          <> " and the flag "
          <> int.to_string(pays_to_skip_cooldown),
        body: message_support.packed([#(3, path), #(1, pays_to_skip_cooldown)]),
        value: PathChangeRequest(path:, pays_to_skip_cooldown:),
        encode: path_change_request.encode,
        decode: path_change_request.decode,
      )
    })
  })
  // Written out byte by byte: the path is the low 3 bits and the flag is bit 3. Path 5 with the
  // flag is 0x0D; a codec that wrote the flag first would give 0x0B.
  [
    #(<<0x00>>, 0, 0),
    #(<<0x01>>, 1, 0),
    #(<<0x08>>, 0, 1),
    #(<<0x0D>>, 5, 1),
    #(<<0x0F>>, 7, 1),
  ]
  |> list.each(fn(case_) {
    let #(body, path, pays_to_skip_cooldown) = case_
    message_support.assert_codec(
      name: "0x6b2 written byte by byte",
      body:,
      value: PathChangeRequest(path:, pays_to_skip_cooldown:),
      encode: path_change_request.encode,
      decode: path_change_request.decode,
    )
  })
  // The raw 3-bit value is the codec's: a value past the width is an error, never a wrapped one.
  assert path_change_request.encode(PathChangeRequest(
      path: 8,
      pays_to_skip_cooldown: 0,
    ))
    == Error(bit_stream.ValueDoesNotFit(field: "path", bits: 3, value: 8))
    as "a path of 4 bits does not fit the client's 3"
  assert path_change_request.encode(PathChangeRequest(
      path: 0,
      pays_to_skip_cooldown: 2,
    ))
    == Error(bit_stream.ValueDoesNotFit(
      field: "pays_to_skip_cooldown",
      bits: 1,
      value: 2,
    ))
    as "a flag of 2 bits does not fit the client's 1"
}

pub fn path_change_result_matches_the_clients_reader_test() -> Nil {
  use <- owned_test.run(5000)
  // Each result is the one byte of the reader's 8 bits.
  list.each(results(), fn(result) {
    message_support.assert_codec(
      name: "0x6b3 with the result " <> int.to_string(result),
      body: message_support.packed([#(8, result)]),
      value: PathChangeResult(result:),
      encode: path_change_result.encode,
      decode: path_change_result.decode,
    )
    assert path_change_result.encode(PathChangeResult(result:))
      == Ok(<<result>>)
      as { "0x6b3 with the result " <> int.to_string(result) <> " is one byte" }
  })
  assert path_change_result.encode(PathChangeResult(result: 256))
    == Error(bit_stream.ValueDoesNotFit(field: "result", bits: 8, value: 256))
    as "a result of 9 bits does not fit the client's 8"
}

pub fn path_unlock_request_matches_the_clients_writer_test() -> Nil {
  use <- owned_test.run(5000)
  // Every path of the 3 bits is the one byte of the writer's 3 bits.
  int.range(from: 0, to: 8, with: Nil, run: fn(_, path) {
    message_support.assert_codec(
      name: "0x6bd with the path " <> int.to_string(path),
      body: message_support.packed([#(3, path)]),
      value: PathUnlockRequest(path:),
      encode: path_unlock_request.encode,
      decode: path_unlock_request.decode,
    )
    assert path_unlock_request.encode(PathUnlockRequest(path:)) == Ok(<<path>>)
      as { "0x6bd with the path " <> int.to_string(path) <> " is one byte" }
  })
  assert path_unlock_request.encode(PathUnlockRequest(path: 8))
    == Error(bit_stream.ValueDoesNotFit(field: "path", bits: 3, value: 8))
    as "a path of 4 bits does not fit the client's 3"
}

pub fn path_unlock_result_matches_the_clients_reader_test() -> Nil {
  use <- owned_test.run(5000)
  // Each result with every set of unlocked paths of the 4 bits, in the reader's order: the result
  // first, then the paths. 8 + 4 bits are 2 bytes.
  list.each(results(), fn(result) {
    int.range(from: 0, to: 16, with: Nil, run: fn(_, unlocked_paths) {
      message_support.assert_codec(
        name: "0x6be with the result "
          <> int.to_string(result)
          <> " and the unlocked paths "
          <> int.to_string(unlocked_paths),
        body: message_support.packed([#(8, result), #(4, unlocked_paths)]),
        value: PathUnlockResult(result:, unlocked_paths:),
        encode: path_unlock_result.encode,
        decode: path_unlock_result.decode,
      )
    })
  })
  // Written out byte by byte: the result is byte 0 and the paths are the low 4 bits of byte 1.
  // Result 0xA7 with paths 5 (paths 0 and 2) is A7 05; a codec that wrote the paths first would
  // give 75 0A.
  [
    #(<<0x00, 0x00>>, 0, 0),
    #(<<0xA7, 0x05>>, 0xA7, 5),
    #(<<0x00, 0x0F>>, 0, 15),
    #(<<0xFF, 0x08>>, 255, 8),
  ]
  |> list.each(fn(case_) {
    let #(body, result, unlocked_paths) = case_
    message_support.assert_codec(
      name: "0x6be written byte by byte",
      body:,
      value: PathUnlockResult(result:, unlocked_paths:),
      encode: path_unlock_result.encode,
      decode: path_unlock_result.decode,
    )
    assert bit_array.byte_size(body) == 2 as "12 bits are 2 bytes"
  })
  assert path_unlock_result.encode(PathUnlockResult(
      result: 256,
      unlocked_paths: 0,
    ))
    == Error(bit_stream.ValueDoesNotFit(field: "result", bits: 8, value: 256))
    as "a result of 9 bits does not fit the client's 8"
  assert path_unlock_result.encode(PathUnlockResult(
      result: 0,
      unlocked_paths: 16,
    ))
    == Error(bit_stream.ValueDoesNotFit(
      field: "unlocked_paths",
      bits: 4,
      value: 16,
    ))
    as "an unlocked set of 5 bits does not fit the client's 4"
}
