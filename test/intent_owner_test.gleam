//// The one list that gives each message of the client its owner
//// (`genesis_prime/game/intent/reader`). Expected values come from these
//// places.
//// - The messages are `client_message_test`'s samples: one of each kind the
////   schema says the client sends, so a message the client gains is a sample
////   there before it is an owner here.
//// - The owners are the rows of the routing table (`routing_test`): the link
////   takes the hello's reply, character select, 0x038C and the dropped
////   reports; the unit what moves, camps, casts, dashes and chooses; the
////   character chat, quests, items and the vendor. The ping, the pong, the
////   close notice, the login, realm select and the wrapper are read by the
////   connection's wire before any intent; 0x025B alone and the realm choice
////   are taken by no owner (the intent modules refused them as the link's,
////   the unit's and the character's alike).

import client_message_test
import genesis_prime/connection/frame
import genesis_prime/game/intent/character
import genesis_prime/game/intent/link
import genesis_prime/game/intent/reader.{
  Character, Link, NotDecoded, NotTheOwners, Unit, Wire,
}
import genesis_prime/game/intent/unit
import genesis_prime/message/client_message
import gleam/list
import owned_test

pub fn every_client_message_has_exactly_one_owner_in_the_shared_list_test() -> Nil {
  use <- owned_test.run(10_000)
  list.each(client_message_test.client_samples(), fn(sample) {
    let #(message_id, message) = sample
    let named = frame.message_text(message_id:)
    let assert Ok(body) = client_message.encode(message)
      as "every sample field is within its width"
    let takers =
      list.filter([Link, Unit, Character], fn(owner) {
        case reader.read_by(owner:, message_id:, body:) {
          Ok(read) -> {
            assert read == message
              as { named <> " is read as the message it is" }
            True
          }
          Error(NotTheOwners(owner: refused, message_id: refused_id)) -> {
            assert refused == owner && refused_id == message_id
              as { named <> " is refused under the owner asked and its own id" }
            False
          }
          Error(NotDecoded(..)) ->
            panic as { named <> " is a body the client's reader reads" }
        }
      })
    // The three intent modules take what the list gives them and refuse the rest
    // with the same refusal.
    let refused_by_link = case link.decode(message_id:, body:) {
      Error(link.Unread(NotTheOwners(..))) -> True
      _ -> False
    }
    let refused_by_unit = case unit.decode(message_id:, body:) {
      Error(NotTheOwners(..)) -> True
      _ -> False
    }
    let refused_by_character = case character.decode(message_id:, body:) {
      Error(NotTheOwners(..)) -> True
      _ -> False
    }
    assert list.filter([Link, Unit, Character], fn(owner) {
        case owner {
          Link -> !refused_by_link
          Unit -> !refused_by_unit
          Character -> !refused_by_character
          Wire -> False
        }
      })
      == takers
      as {
        named <> " is taken by the modules of its owner and refused by the rest"
      }
    assert takers
      == case reader.owner_of(message) {
        Wire -> []
        owner -> [owner]
      }
      as { named <> " is taken by the owner the list names and by no other" }
  })
  assert reader.read_by(owner: Unit, message_id: 0xFFFF, body: <<>>)
    == Error(NotTheOwners(owner: Unit, message_id: 0xFFFF))
    as "a number no message of the client has is no owner's"
  assert reader.describe(NotTheOwners(owner: Link, message_id: 0x0167))
    == frame.message_text(message_id: 0x0167) <> " is not a message of the link"
  assert reader.describe(NotTheOwners(owner: Unit, message_id: 0x0167))
    == frame.message_text(message_id: 0x0167) <> " is not a message of the unit"
  assert reader.describe(NotTheOwners(owner: Character, message_id: 0x07E0))
    == frame.message_text(message_id: 0x07E0)
    <> " is not a message of the character"
}
