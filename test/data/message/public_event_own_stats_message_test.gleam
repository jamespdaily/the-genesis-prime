//// The player's own stats in a public event, 0x0137 (`opcode.0x137`): the event id in 14 bits,
//// then the stats block of the record 0x14007b930, a mask of the stats held, their number in 5
//// bits and each value. No captured vector holds the message, so it is written here bit by bit.
//// The server sends stat 13, MedalPoints, alone: bit 13 of the mask.

import genesis_prime/data/message/bit_stream
import genesis_prime/data/table/id.{PublicEventId}
import genesis_prime/platform/socket/frame.{Frame}
import genesis_prime/shared/public_event/frame as public_event_frame
import genesis_prime/shared/public_event/news.{PointsChanged}
import support/fixture_tables
import tools/owned_test

pub fn the_own_stats_message_is_the_event_and_its_stats_test() -> Nil {
  use <- owned_test.run(5000)
  let sent =
    public_event_frame.of(
      fixture_tables.shared(),
      PointsChanged(event_id: PublicEventId(166), points: 300),
    )
  let assert Ok(body) =
    bit_stream.new_writer()
    |> bit_stream.write_unsigned("event_id", 166, 14)
    |> bit_stream.write_unsigned("mask", 8192, 32)
    |> bit_stream.write_unsigned("values", 1, 5)
    |> bit_stream.write_unsigned("value", 300, 32)
    |> bit_stream.finish
  assert sent == Frame(message_id: 0x0137, body:)
}
