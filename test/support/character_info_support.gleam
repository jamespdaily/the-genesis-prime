//// What the tests of the character info answer share (`character_info_rule_test`,
//// `character_info_store_test`, `game_connection_info_test`, `game_wire_info_test`): the client's 0x0597
//// as it arrives, the 0x0599 the server writes read back into its fields, the float the
//// last-online field holds, and the row the store answers.
//// Expected values come from `opcode.0x597` and `opcode.0x599` (the layouts the generated codecs
//// hold) and from the tests' own choices, which each test names.

import bots/bot_frames
import bots/game_client
import character/character_loot_support
import character/world_entry_support
import genesis_prime/character/character.{type State}
import genesis_prime/character/character_ask.{Answered}
import genesis_prime/character/character_out.{type Out}
import genesis_prime/character/character_rule
import genesis_prime/character/character_settings.{type Rules}
import genesis_prime/character/message as character_message
import genesis_prime/data/message/character_info_full_answer.{
  type CharacterInfoFullAnswer,
}
import genesis_prime/data/message/character_info_request.{
  type CharacterInfoRequest, CharacterInfoRequest,
}
import genesis_prime/data/message/float32
import genesis_prime/data/table/id.{ClassId}
import genesis_prime/platform/socket/frame.{type Frame}
import genesis_prime/platform/store/store.{type CharacterInfo, CharacterInfo}
import gleam/result
import support/game_connection_support

/// The realm the tests' server holds (`game_connection_support.settings`).
pub fn realm() -> Int {
  game_connection_support.settings().realm_id
}

/// The request the client writes for a lookup of `character_id` in `realm` of this `kind`.
pub fn request(
  kind kind: Int,
  realm realm: Int,
  character_id character_id: Int,
) -> CharacterInfoRequest {
  CharacterInfoRequest(kind:, realm:, character_id:)
}

/// The body of the request as the codec writes it.
pub fn body_of(request request: CharacterInfoRequest) -> BitArray {
  let assert Ok(body) = character_info_request.encode(request)
    as "the request encodes"
  body
}

/// The bytes the client sends for the request: 0x038C at the kind 11 the client sends 0x0597
/// through (`opcode.0x38c.send_kind`), under the session key.
pub fn client_bytes(request request: CharacterInfoRequest) -> BitArray {
  game_connection_support.keyed_message(
    message_id: 0x038C,
    body: game_client.world_message_body(
      message_id: character_info_request.message_id,
      body: body_of(request:),
    ),
  )
}

/// A lookup of the character the client of this realm names, of kind 1.
pub fn lookup_bytes(character_id character_id: Int) -> BitArray {
  client_bytes(request: request(kind: 1, realm: realm(), character_id:))
}

/// The 0x0599 frames among these frames, each read back into its fields.
pub fn answers_in(frames frames: List(Frame)) -> List(CharacterInfoFullAnswer) {
  bot_frames.decoded(
    frames,
    character_info_full_answer.message_id,
    character_info_full_answer.decode,
  )
}

/// The one 0x0599 among these frames.
pub fn the_answer_in(frames frames: List(Frame)) -> CharacterInfoFullAnswer {
  let assert [answer] = answers_in(frames:) as "one 0x0599 is written"
  answer
}

/// The last-online field of an answer as the number the client reads.
pub fn days_of(answer answer: CharacterInfoFullAnswer) -> Float {
  days(word: answer.last_online_days)
}

/// A last-online word as the number the client reads: the 32 bits are an IEEE 754 single
/// (`opcode.0x599.last_online`).
pub fn days(word word: Int) -> Float {
  let assert Ok(days) = float32.bits(number: word) |> result.try(float32.value)
    as "the field holds a finite single"
  days
}

/// The row the store answers for a character of this name, faction, class, path and level.
pub fn row(
  character_id character_id: Int,
  name name: String,
  faction_id faction_id: Int,
  class_id class_id: Int,
  path path: Int,
  level level: Int,
) -> CharacterInfo {
  CharacterInfo(
    character_id: store.character_id(number: character_id),
    name:,
    faction_id:,
    class_id: ClassId(class_id),
    path:,
    level:,
    last_saved_ms: 0,
  )
}

/// The rule's step on the client's request `asked`, on a server of the realm `own_realm`.
pub fn informed(
  state state: State,
  rules rules: Rules,
  asked asked: CharacterInfoRequest,
  own_realm own_realm: Int,
) -> #(State, List(Out)) {
  character_rule.step(
    state:,
    rules:,
    now: world_entry_support.now(),
    message: character_message.Informed(asked:, own_realm:),
  )
}

/// The rule's step on the store's answer of the lookup it asked.
pub fn answered(
  state state: State,
  rules rules: Rules,
  answer answer: store.InfoAnswer,
) -> #(State, List(Out)) {
  character_rule.step(
    state:,
    rules:,
    now: world_entry_support.now(),
    message: character_message.Answered(
      outcome: Answered(answer: store.ForInfo(answer:)),
    ),
  )
}

/// The rule's step on the registry's answer for the row, as the shell tells it.
pub fn present(
  state state: State,
  rules rules: Rules,
  row row: CharacterInfo,
  asked asked: CharacterInfoRequest,
  online online: Bool,
) -> #(State, List(Out)) {
  character_rule.step(
    state:,
    rules:,
    now: world_entry_support.now(),
    message: character_message.Presence(row:, asked:, online:),
  )
}

/// The 0x0599 frames the outs write to the link, in order.
pub fn written_answers(outs outs: List(Out)) -> List(CharacterInfoFullAnswer) {
  answers_in(frames: character_loot_support.written(outs:))
}
