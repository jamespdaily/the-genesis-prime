//// The messages of the neighbour list against the client's own readers and writers. Expected
//// values come from these places.
//// - `vector.opcode.0x507.body`, `vector.opcode.0x514.body`, `vector.opcode.0x519.body`: the
////   bytes the client's reader takes whole.
//// - `opcode.0x512` and `opcode.0x515`: a realm (14 bits), a character (64) and a wide text.
////   `opcode.0x513`: one bit. `opcode.0x518`: the first three and the level (32 bits). The bytes
////   of these are the widths of the client's code in its order (`message_support.packed`), so
////   they owe nothing to the codec under test.

import genesis_prime/data/message/neighbour_change
import genesis_prime/data/message/neighbour_changed.{NeighbourChanged}
import genesis_prime/data/message/neighbour_entry.{NeighbourEntry}
import genesis_prime/data/message/neighbour_evict_request.{NeighbourEvictRequest}
import genesis_prime/data/message/neighbour_invite_answer.{NeighbourInviteAnswer}
import genesis_prime/data/message/neighbour_invite_request.{
  NeighbourInviteRequest,
}
import genesis_prime/data/message/neighbour_invited.{NeighbourInvited}
import genesis_prime/data/message/neighbour_level
import genesis_prime/data/message/neighbour_level_request.{NeighbourLevelRequest}
import genesis_prime/data/message/neighbour_list.{NeighbourList}
import gleam/list
import qcheck
import support/message_support
import tools/owned_test

fn entry(
  character_id: Int,
  level: neighbour_level.NeighbourLevel,
) -> neighbour_entry.NeighbourEntry {
  NeighbourEntry(
    key: character_id,
    unread_2: 0,
    realm_id: 1,
    character_id:,
    level:,
  )
}

pub fn neighbour_message_vectors_test() -> Nil {
  use <- owned_test.run(10_000)
  message_support.assert_vector(
    name: "vector.opcode.0x507.body",
    body: message_support.hex(
      "02000000 07000000 00000000 00000000 00000000 01c00100 00000000 00000000 00400200 00000000 00000000 00000000 00400090 00000000 00000010 00000000",
    ),
    value: NeighbourList(neighbours: [
      entry(7, neighbour_level.Normal),
      entry(9, neighbour_level.Roommate),
    ]),
    encode: neighbour_list.encode,
    decode: neighbour_list.decode,
  )
  message_support.assert_vector(
    name: "vector.opcode.0x514.body",
    body: message_support.hex(
      "01c00100 00000000 00804413 401a801c 40180008 80154018 001b4019 00",
    ),
    value: NeighbourInvited(realm_id: 1, character_id: 7, name: "Mira Vale"),
    encode: neighbour_invited.encode,
    decode: neighbour_invited.decode,
  )
  let changes = [
    #(
      "09000000 00000000 00000000 00000000 01400200 00000000 00400000 000000",
      neighbour_change.Added,
    ),
    #(
      "09000000 00000000 00000000 00000000 01400200 00000000 00400000 004000",
      neighbour_change.LevelSet,
    ),
    #(
      "09000000 00000000 00000000 00000000 01400200 00000000 00400000 008000",
      neighbour_change.Removed,
    ),
    #(
      "09000000 00000000 00000000 00000000 01400200 00000000 00400000 00c000",
      neighbour_change.AskAgain,
    ),
  ]
  list.each(changes, fn(row) {
    let #(bytes, change) = row
    message_support.assert_vector(
      name: "vector.opcode.0x519.body",
      body: message_support.hex(bytes),
      value: NeighbourChanged(
        entry: entry(9, neighbour_level.Roommate),
        change:,
      ),
      encode: neighbour_changed.encode,
      decode: neighbour_changed.decode,
    )
  })
}

/// The bits of the target a message names: the realm, the character and the name.
fn target_bits(
  realm_id: Int,
  character_id: Int,
  name: String,
) -> List(#(Int, Int)) {
  [
    #(14, realm_id),
    #(64, character_id),
    ..message_support.basic_text_bits(name)
  ]
}

fn a_target() -> qcheck.Generator(#(Int, Int, String)) {
  qcheck.tuple3(
    message_support.unsigned_of(14),
    message_support.unsigned_of(64),
    message_support.short_text(),
  )
}

pub fn neighbour_messages_round_trip_test() -> Nil {
  use <- owned_test.run(60_000)
  list.each([0, 1], fn(accept) {
    message_support.assert_codec(
      name: "0x513",
      body: message_support.packed([#(1, accept)]),
      value: NeighbourInviteAnswer(accept:),
      encode: neighbour_invite_answer.encode,
      decode: neighbour_invite_answer.decode,
    )
  })
  qcheck.run(
    qcheck.default_config() |> qcheck.with_test_count(200),
    qcheck.tuple2(a_target(), message_support.unsigned_of(32)),
    fn(drawn) {
      let #(#(realm_id, character_id, name), level) = drawn
      let bits = target_bits(realm_id, character_id, name)
      message_support.assert_codec(
        name: "0x512",
        body: message_support.packed(bits),
        value: NeighbourInviteRequest(realm_id:, character_id:, name:),
        encode: neighbour_invite_request.encode,
        decode: neighbour_invite_request.decode,
      )
      message_support.assert_codec(
        name: "0x515",
        body: message_support.packed(bits),
        value: NeighbourEvictRequest(realm_id:, character_id:, name:),
        encode: neighbour_evict_request.encode,
        decode: neighbour_evict_request.decode,
      )
      message_support.assert_codec(
        name: "0x518",
        body: message_support.packed(list.append(bits, [#(32, level)])),
        value: NeighbourLevelRequest(
          realm_id:,
          character_id:,
          name:,
          level: neighbour_level.from_value(level),
        ),
        encode: neighbour_level_request.encode,
        decode: neighbour_level_request.decode,
      )
    },
  )
}
