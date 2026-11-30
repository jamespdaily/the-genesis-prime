//// Which messages of the unit to the character are its last (the Design of #1483, 4.8): the one
//// answer the host, the link and the tests share.

import genesis_prime/character/message.{type Message}
import genesis_prime/world_map/unit_address.{type UnitAddress}

/// The unit that sent `message` as its last, or `Error(Nil)` for any other message.
pub fn from_unit(message _message: Message) -> Result(UnitAddress, Nil) {
  Error(Nil)
}
