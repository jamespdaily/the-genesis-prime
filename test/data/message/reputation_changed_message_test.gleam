//// The server's message that changes one faction's standing, 0x1A5. Expected values come from
//// these places.
//// - `opcode.0x1a5`, reader 0x14008d430 (the reader 0x1a9 shares): the Faction2 id in 14 bits at
////   the record's start, then a 32-bit float, each from the lowest bit up; the handler 0x1403cae70
////   adds the float to the faction's standing.
//// - `vector.opcode.0x1a5.body`: the reader run on Ghidra's p-code emulator over the six bytes
////   34 12 00 00 f0 0f gives the faction 0x1234 (4,660) and the float bits 0x3FC00000 (1.5).
//// - The float is kept as its bits in the codec (`bit_stream.write_float32_bits`), so every bit
////   pattern round-trips.

import genesis_prime/data/message/reputation_changed.{ReputationChanged}
import qcheck
import support/message_support
import tools/owned_test

pub fn reputation_change_0x1a5_round_trips_test() -> Nil {
  use <- owned_test.run(60_000)
  message_support.assert_vector(
    name: "vector.opcode.0x1a5.body",
    body: <<0x34, 0x12, 0x00, 0x00, 0xF0, 0x0F>>,
    value: ReputationChanged(faction_id: 0x1234, delta: 0x3FC00000),
    encode: reputation_changed.encode,
    decode: reputation_changed.decode,
  )
  use #(faction_id, delta) <- qcheck.given(qcheck.tuple2(
    qcheck.bounded_int(from: 0, to: 0x3FFF),
    qcheck.bounded_int(from: 0, to: 0xFFFF_FFFF),
  ))
  let message = ReputationChanged(faction_id:, delta:)
  let assert Ok(body) = reputation_changed.encode(message)
    as "a faction of 14 bits and a float of 32 fit the message"
  assert reputation_changed.decode(body) == Ok(message)
    as "opcode.0x1a5: the message reads back as written"
}
