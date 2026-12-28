//// 0x82f, the request to summon or dismiss a vanity pet, and 0x1ae, the message of a new
//// one. Expected values come from the client's writer `0x140085420`, one Spell4Base id of 18
//// bits, and its reader `0x140080d30`, one Spell4 id of 18 bits.

import genesis_prime/data/message/vanity_pet_request.{VanityPetRequest}
import genesis_prime/data/message/vanity_pet_unlocked.{VanityPetUnlocked}
import support/message_support
import tools/owned_test

pub fn the_pet_messages_have_the_clients_layout_test() -> Nil {
  use <- owned_test.run(10_000)
  assert vanity_pet_request.decode(message_support.packed([#(18, 54_313)]))
    == Ok(VanityPetRequest(spell4_base_id: 54_313))
  let assert Ok(body) =
    vanity_pet_unlocked.encode(VanityPetUnlocked(spell4_id: 78_503))
    as "0x1ae encodes"
  assert body == message_support.packed([#(18, 78_503)])
}
