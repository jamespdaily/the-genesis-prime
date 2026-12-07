//// The answer to the client's character info request (0x0597): the 0x0599 for a character the
//// store found, with whether it is online, and for one it did not find.

import genesis_prime/data/message/character_info_request.{
  type CharacterInfoRequest,
}
import genesis_prime/platform/socket/frame.{type Frame}
import genesis_prime/platform/store/store.{type CharacterInfo}

/// The 0x0599 for the character `row` the store found in `realm`, online or not.
pub fn answer(
  row _row: CharacterInfo,
  realm _realm: Int,
  online _online: Bool,
) -> Frame {
  panic as "not built: the 0x0599 for a found character"
}

/// The 0x0599 for a request that names no character this realm holds.
pub fn not_found(asked _asked: CharacterInfoRequest) -> Frame {
  panic as "not built: the 0x0599 for a character not found"
}
