//// The messages of a challenge to a duel and of the duel. Expected values come from these
//// places.
//// - `opcode.0xec` and `opcode.0xe9`: the client's two have no body.
//// - `opcode.0xeb`: the reason in 5 bits, 16 for a dead player (`enum.DuelFailure`).
//// - `opcode.0x896`: the challenger's unit id and the opponent's, 32 bits each.
//// - `opcode.0x894`: the winner's, the loser's and a reason of 3 bits, 4 for declined.
//// - `opcode.0xe8` and `opcode.0xea`: the client's yes and its give-up have no body.
//// - `opcode.0x893` and `opcode.0x895`: the challenger's unit id and the opponent's, 32 bits
////   each, by the reader of 0x896 (`0x14007a040`).
//// - `opcode.0x114` and `opcode.0xc1`: the warning of the duel's area and its end have no body.
//// - `opcode.0x8bd`: a unit's id in 32 bits and its PvP flags in 3, 1 for flagged.
//// - `opcode.0x170`: the client's wish to ignore duel requests is 1 bit (`0x14007e610`).
////
//// Gap: no vector is a client's or a recording's bytes. The live sitting of this step shows
//// the client taking them.

import genesis_prime/data/message/client_message
import genesis_prime/data/message/duel_end_reason
import genesis_prime/data/message/duel_failure
import genesis_prime/map/message as map_message
import genesis_prime/platform/socket/frame.{Frame}
import genesis_prime/unit/player/duel
import genesis_prime/unit/sight/frames
import gleam/list
import gleam/result
import support/message_support
import tools/owned_test

pub fn each_duel_request_message_has_the_clients_bytes_test() -> Nil {
  use <- owned_test.run(5000)
  let named = fn(message_id) {
    client_message.decode(message_id:, body: <<>>)
    |> result.map(client_message.name)
  }
  assert named(0x00EC) == Ok("duel_request") as "0xEC has no body"
  assert named(0x00E9) == Ok("duel_decline") as "0xE9 has no body"
  assert duel.frame_of(map_message.DuelFailed(reason: duel_failure.Dead))
    == Frame(message_id: 0x00EB, body: message_support.packed([#(5, 16)]))
  assert duel.frame_of(map_message.DuelChallenged(
      challenger_unit_id: 0x8000_0001,
      opponent_unit_id: 9,
    ))
    == Frame(
      message_id: 0x0896,
      body: message_support.packed([#(32, 0x8000_0001), #(32, 9)]),
    )
  assert duel.frame_of(map_message.DuelEnded(
      winner_unit_id: 0x8000_0001,
      loser_unit_id: 9,
      reason: duel_end_reason.Declined,
    ))
    == Frame(
      message_id: 0x0894,
      body: message_support.packed([#(32, 0x8000_0001), #(32, 9), #(3, 4)]),
    )
}

pub fn each_duel_start_message_has_the_clients_bytes_test() -> Nil {
  use <- owned_test.run(5000)
  let named = fn(message_id) {
    client_message.decode(message_id:, body: <<>>)
    |> result.map(client_message.name)
  }
  assert named(0x00E8) == Ok("duel_accept") as "0xE8 has no body"
  assert named(0x00EA) == Ok("duel_forfeit") as "0xEA has no body"
  let both = message_support.packed([#(32, 0x8000_0001), #(32, 9)])
  assert duel.frame_of(map_message.DuelCountsDown(
      challenger_unit_id: 0x8000_0001,
      opponent_unit_id: 9,
    ))
    == Frame(message_id: 0x0893, body: both)
  assert duel.frame_of(map_message.DuelStarted(
      challenger_unit_id: 0x8000_0001,
      opponent_unit_id: 9,
    ))
    == Frame(message_id: 0x0895, body: both)
}

pub fn the_circle_messages_have_the_clients_bytes_test() -> Nil {
  use <- owned_test.run(5000)
  assert duel.frame_of(map_message.DuelLeftArea)
    == Frame(message_id: 0x0114, body: <<>>)
  assert duel.frame_of(map_message.DuelWarningCancelled)
    == Frame(message_id: 0x00C1, body: <<>>)
}

pub fn a_units_pvp_flags_message_has_the_clients_bytes_test() -> Nil {
  use <- owned_test.run(5000)
  assert frames.unit_pvp_flags_frame(unit_id: 0x8000_0001, pvp_flags: 1)
    == Frame(
      message_id: 0x08BD,
      body: message_support.packed([#(32, 0x8000_0001), #(3, 1)]),
    )
    as "35 bits: the unit id and the flags"
  assert frames.unit_pvp_flags_frame(unit_id: 9, pvp_flags: 0)
    == Frame(
      message_id: 0x08BD,
      body: message_support.packed([#(32, 9), #(3, 0)]),
    )
  assert frames.unit_pvp_flags_frame(unit_id: 9, pvp_flags: 7)
    == Frame(
      message_id: 0x08BD,
      body: message_support.packed([#(32, 9), #(3, 7)]),
    )
    as "the client's reader takes 3 bits of flags"
}

pub fn the_ignore_message_has_the_clients_bytes_test() -> Nil {
  use <- owned_test.run(5000)
  // (what, the byte read, the byte its one bit makes)
  list.each(
    [
      #("the wish off", <<0x00>>, <<0x00>>),
      #("the wish on", <<0x01>>, <<0x01>>),
      #("only the first bit is the field", <<0xFF>>, <<0x01>>),
      #("so the seven above it are not", <<0xFE>>, <<0x00>>),
    ],
    fn(row) {
      let #(what, read, written) = row
      let assert Ok(message) =
        client_message.decode(message_id: 0x0170, body: read)
        as { what <> ": 0x170 is a message the client sends" }
      assert client_message.name(message) == "duel_ignore_requests" as what
      assert client_message.encode(message) == Ok(written) as what
    },
  )
  assert result.is_error(client_message.decode(message_id: 0x0170, body: <<>>))
    as "the body holds the bit"
}
