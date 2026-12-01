//// The address of the character of a play: the name a unit holds its character by, and a
//// message from the character carries as `from` so the unit takes it only from the character
//// it was made for (the Design of #1483, 4.2a). Types only.
////
//// The link numbers each play it starts; a camp and the next play are two characters, so a
//// message of the first that is still in the unit's mailbox names an address the unit no
//// longer holds. When the character becomes its own process, the address is built from its
//// process id and nothing that holds one changes.

/// The character of one play, as the link numbered it.
pub type CharacterAddress {
  CharacterAddress(play: Int)
}
