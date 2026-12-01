//// The one list that gives each message of the client its owner
//// (`genesis_prime/link/intent/reader`). Expected values come from these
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

import data/message/client_message_test
import genesis_prime/connection/intent
import genesis_prime/data/message/client_message
import genesis_prime/link/intent/reader.{
  Character, Link, NotDecoded, NotTheOwners, Unit, Wire,
}
import genesis_prime/platform/socket/frame
import gleam/list
import tools/owned_test

pub fn every_client_message_has_exactly_one_owner_in_the_shared_list_test() -> Nil {
  use <- owned_test.run(10_000)
  list.each(client_message_test.client_samples(), fn(sample) {
    let #(message_id, message) = sample
    let named = frame.message_text(message_id:)
    let assert Ok(body) = client_message.encode(message)
      as "every sample field is within its width"
    // The three intent readers take what the list gives their owner, and refuse
    // the rest with the same refusal under the owner asked and the message's id.
    let refused_by_link =
      refused(outcome: intent.for_link(message_id:, body:), owner: Link, named:)
    let refused_by_unit =
      refused(outcome: intent.for_unit(message_id:, body:), owner: Unit, named:)
    let refused_by_character =
      refused(
        outcome: intent.for_character(message_id:, body:),
        owner: Character,
        named:,
      )
    let takers =
      list.filter(
        [
          #(Link, refused_by_link),
          #(Unit, refused_by_unit),
          #(Character, refused_by_character),
        ],
        fn(owner) { !owner.1 },
      )
      |> list.map(fn(owner) { owner.0 })
    assert takers
      == case intent.owner_of(message) {
        Wire -> []
        owner -> [owner]
      }
      as { named <> " is taken by the owner the list names and by no other" }
  })
  assert intent.for_unit(message_id: 0xFFFF, body: <<>>)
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

/// Whether the outcome is the refusal of a message that is not this owner's. A
/// message that decoded can be refused otherwise only as the link's own: a 0x025C
/// that carries no 0x025B.
fn refused(
  outcome outcome: Result(a, reader.Refusal),
  owner owner: reader.Owner,
  named named: String,
) -> Bool {
  case outcome {
    Ok(_) -> False
    Error(NotTheOwners(owner: refused_owner, message_id:)) -> {
      assert refused_owner == owner
        as { named <> " is refused under the owner asked" }
      assert frame.message_text(message_id:) == named
        as { named <> " is refused under its own id" }
      True
    }
    Error(NotDecoded(..))
    | Error(reader.CarrierHoldsNoFrame(..))
    | Error(reader.CarrierHolds(..)) -> {
      assert owner == Link
        as { named <> " is refused as its own only by the link" }
      False
    }
  }
}
