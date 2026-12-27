//// The messages of a home's privacy and the random homes against the client's own reader and
//// writers. Expected values come from these places.
//// - `vector.opcode.0x527.body`: the bytes the client's reader takes whole, for two homes of
////   realm 1; a count of 0 is also accepted.
//// - `opcode.0xc9`: 0x00C9 is one 32-bit level, 0 to 3. `opcode.0x52d`: 0x052D has no body.

import genesis_prime/data/message/random_home.{RandomHome}
import genesis_prime/data/message/random_homes.{RandomHomes}
import genesis_prime/data/message/random_homes_request.{RandomHomesRequest}
import genesis_prime/data/message/residence_privacy_level.{
  NeighborsOnly, Private, Public, RoommatesOnly,
}
import genesis_prime/data/message/residence_privacy_request.{
  ResidencePrivacyRequest,
}
import gleam/list
import support/message_support
import tools/owned_test

pub fn privacy_message_vectors_test() -> Nil {
  use <- owned_test.run(10_000)
  message_support.assert_vector(
    name: "vector.opcode.0x527.body",
    body: message_support.hex(
      "02000000 01c00a00 00000000 00808410 40194018 0008c013 c01d801b 4019801c 00400090 00000000 000000c0 f0048007 0002c004 50065006 60800450 07400700",
    ),
    value: RandomHomes(homes: [
      RandomHome(
        realm_id: 1,
        character_id: 43,
        owner_name: "Bea Owner",
        home_name: "",
      ),
      RandomHome(
        realm_id: 1,
        character_id: 9,
        owner_name: "Ox Lee",
        home_name: "Hut",
      ),
    ]),
    encode: random_homes.encode,
    decode: random_homes.decode,
  )
  message_support.assert_codec(
    name: "0x0527 with no home",
    body: message_support.hex("00000000"),
    value: RandomHomes(homes: []),
    encode: random_homes.encode,
    decode: random_homes.decode,
  )
  list.each(
    [
      #(Public, "00000000"),
      #(NeighborsOnly, "01000000"),
      #(RoommatesOnly, "02000000"),
      #(Private, "03000000"),
    ],
    fn(row) {
      let #(level, bytes) = row
      message_support.assert_codec(
        name: "0x00C9",
        body: message_support.hex(bytes),
        value: ResidencePrivacyRequest(level:),
        encode: residence_privacy_request.encode,
        decode: residence_privacy_request.decode,
      )
    },
  )
  assert random_homes_request.encode(RandomHomesRequest) == Ok(<<>>)
  assert random_homes_request.decode(<<>>) == Ok(RandomHomesRequest)
}
