//// The answer to the client's character info request (0x0597): the 0x0599 for a character the
//// store found, with whether it is online, and for one it did not find.

import genesis_prime/data/gap
import genesis_prime/data/message/bit_stream
import genesis_prime/data/message/character_info_full_answer.{
  CharacterInfoFullAnswer,
}
import genesis_prime/data/message/character_info_request.{
  type CharacterInfoRequest,
}
import genesis_prime/data/message/float32
import genesis_prime/platform/socket/frame.{type Frame, Frame}
import genesis_prime/platform/store/store.{type CharacterInfo}

/// The most 16-bit units of a name the 0x0599 holds (`opcode.0x599`, the counted text of
/// `0x1400a2eb0`): a name over it cannot be sent whole.
pub const name_limit = 32

/// The result of a 0x0599 that holds a character: the client's callbacks get the record only
/// for 0 (`opcode.0x598.result`).
const found = 0

/// The result of a 0x0599 for a character this server does not hold. The client gives results 1
/// to 7 no names and treats each as not found (`opcode.0x598.result`).
const not_found_result = 1

/// How long ago a character that is offline was last online, in days: one minute, the least the
/// client draws (it shows anything under a minute as 1 minute, `opcode.0x599.last_online`).
/// Nothing the server stores says when a character last logged out, so this is the server's own
/// guess, not a time. A float below 0 is that many days ago, which makes the client show the
/// character offline; 0 or more would show it online.
const days_since_last_online = -0.000694444444444444

/// The 0x0599 for the character `row` the store found in `realm`, online or not. The first flag
/// (`online`) is 1 for every character found: it only gates the class and path the client
/// reads. The offline flag and the float say whether the character is shown online: online is
/// flag 0 and a float of 0, offline is flag 1 and a float below 0 (`opcode.0x599`,
/// `opcode.0x599.last_online`). The row's name holds at most `name_limit` units: the rule has
/// checked.
pub fn answer(
  row row: CharacterInfo,
  realm realm: Int,
  online online: Bool,
) -> Frame {
  let #(offline_flag, days) = case online {
    True -> #(0, 0.0)
    False -> #(1, days_since_last_online)
  }
  frame_of(CharacterInfoFullAnswer(
    result: found,
    realm:,
    character_id: store.character_id_number(row.character_id),
    name: row.name,
    faction: row.faction_id,
    online: 1,
    path: row.path,
    class: row.class_id.value,
    level: row.level,
    offline_flag:,
    last_online_days: float32.to_bits(value: days),
  ))
}

/// The 0x0599 for a request that names no character this realm holds. It echoes the realm and
/// the id asked and keeps the full length of the body with empty values: the client treats any
/// result but 0 as not found and reads no more (`opcode.0x598.result`).
pub fn not_found(asked asked: CharacterInfoRequest) -> Frame {
  frame_of(CharacterInfoFullAnswer(
    result: not_found_result,
    realm: asked.realm,
    character_id: asked.character_id,
    name: "",
    faction: 0,
    online: 0,
    path: 0,
    class: 0,
    level: 0,
    offline_flag: 0,
    last_online_days: float32.to_bits(value: 0.0),
  ))
}

fn frame_of(
  message: character_info_full_answer.CharacterInfoFullAnswer,
) -> Frame {
  Frame(
    message_id: character_info_full_answer.message_id,
    body: bit_stream.must(message, character_info_full_answer.encode),
  )
}

/// What the info answer leaves undone, for the coverage measure.
pub fn gaps() -> List(gap.Entry) {
  [
    gap.Entry(
      area: "Character info",
      missing: "a peer close behind held frames that write nothing: it is seen only after those frames, since the wait for an answer does not take the close and only a write that fails as closed ends the connection earlier",
    ),
  ]
}
