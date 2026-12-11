//// The client's auto-attack press (`genesis_prime/data/message/client_default_attack`).
//// Expected values come from these places.
//// - `opcode.0xe3`: the body is one bit, `ButtonPressed`, written by the sender
////   `0x140397850`, so the body is one byte holding the bit in its lowest place
////   (the bit stream's order, least significant bit first) and the rest of the byte is
////   zero padding. The sender writes a 1 on every click.

import connection/intent_support
import genesis_prime/connection/intent
import genesis_prime/data/message/client_default_attack.{ClientDefaultAttack}
import genesis_prime/data/message/client_message
import tools/owned_test

pub fn client_default_attack_decodes_one_bit_test() -> Nil {
  use <- owned_test.run(5000)
  assert client_default_attack.decode(<<0>>)
    == Ok(ClientDefaultAttack(button_pressed: 0))
    as "the bit 0 is read"
  assert client_default_attack.decode(<<1>>)
    == Ok(ClientDefaultAttack(button_pressed: 1))
    as "the bit 1, which the client sends on every click, is read"
  assert client_message.decode(message_id: client_default_attack.message_id, body: <<
      1,
    >>)
    == Ok(
      client_message.ClientDefaultAttack(
        message: ClientDefaultAttack(button_pressed: 1),
      ),
    )
    as "message 0xE3 is the client's auto-attack press"
  assert client_default_attack.encode(ClientDefaultAttack(button_pressed: 1))
    == Ok(<<1>>)
    as "the body is written as the client writes it"
  assert client_default_attack.encode(ClientDefaultAttack(button_pressed: 0))
    == Ok(<<0>>)
    as "a 0 is written as the byte 0"
}

pub fn client_default_attack_wrong_length_ends_connection_test() -> Nil {
  use <- owned_test.run(5000)
  assert client_default_attack.decode(<<1>>)
    == Ok(ClientDefaultAttack(button_pressed: 1))
    as "the one byte the client writes is read, so the refusals below are of the length"
  let assert Error(_) = client_default_attack.decode(<<>>)
    as "an empty body ends inside the bit: the client's reader refuses it"
  let assert Error(_) = client_default_attack.decode(<<1, 0>>)
    as "a byte after the bit is more than the client writes"
  let assert Error(_) =
    client_message.decode(message_id: client_default_attack.message_id, body: <<
      1,
      0,
    >>)
    as "a body of two bytes under 0xE3 is refused"
  assert intent_support.refused_as_undecoded(
      outcome: intent.for_unit(
        message_id: client_default_attack.message_id,
        body: <<1, 0>>,
      ),
      message_id: client_default_attack.message_id,
    )
    as "the connection takes that refusal as a body the client's reader refuses, which ends the connection"
}
