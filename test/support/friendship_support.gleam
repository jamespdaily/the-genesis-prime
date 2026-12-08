//// What the tests of the add of an ignore or rival entry by name share
//// (`friendship_rule_test`, `friendship_results_test`, `character_ask_friendship_test`,
//// `game_connection_friendship_test`): the client's 0x03B4 as it arrives, the asks the rule
//// makes, the answers of the store, the 0x03B5, 0x03CB and 0x03C4 the server writes read back
//// into their fields, and the entries a character holds.
//// Expected values come from `opcode.0x3b4`, `opcode.0x3b5`, `opcode.0x3cb` and `opcode.0x3c4`
//// (the layouts the generated codecs hold) and from the tests' own choices, which each test names.

import bots/bot_frames
import bots/game_client
import character/character_loot_support
import character/world_entry_support
import genesis_prime/character/character.{type State}
import genesis_prime/character/character_ask.{Answered}
import genesis_prime/character/character_name
import genesis_prime/character/character_rule.{type Out, type Rules, Ask}
import genesis_prime/character/friendship/friendship
import genesis_prime/character/message as character_message
import genesis_prime/data/message/bit_stream
import genesis_prime/data/message/friendship_add_request.{
  type FriendshipAddRequest, FriendshipAddRequest,
}
import genesis_prime/data/message/friendship_added.{type FriendshipAdded}
import genesis_prime/data/message/friendship_entry.{FriendshipEntry}
import genesis_prime/data/message/friendship_result.{type FriendshipResult}
import genesis_prime/data/message/friendship_type_changed.{
  type FriendshipTypeChanged,
}
import genesis_prime/platform/socket/frame.{type Frame}
import genesis_prime/platform/store/store
import gleam/int
import gleam/list
import support/game_connection_support

/// The least friendship id the table gives: 2^48, the first id the client does not draw as
/// "(Temporary)" (`0x1405dab80`).
pub const first_id = 281_474_976_710_656

/// The realm id the tests' server holds (`game_connection_support.settings`).
pub fn realm() -> Int {
  game_connection_support.settings().realm_id
}

/// The realm name the tests' server holds, the one the rule's `Rules` carries
/// (`world_entry_support.character_rules`).
pub fn realm_name() -> String {
  game_connection_support.settings().realm_name
}

/// A kind of entry the server adds: the client's number in 0x03B4, the rule's mark and the
/// store's type.
pub type Row {
  Row(number: Int, mark: friendship.Mark, stored: store.FriendshipType)
}

/// The two kinds the server adds: Ignore, the client's type 1, and Rival, type 3
/// (`lua.FriendshipLib.CharacterFriendshipType`).
pub fn marks() -> List(Row) {
  [
    Row(number: 1, mark: friendship.Ignore, stored: store.Ignore),
    Row(number: 3, mark: friendship.Rival, stored: store.Rival),
  ]
}

/// The mark the client's number 1 or 3 names.
pub fn row_of(number number: Int) -> Row {
  let assert Ok(row) = list.find(marks(), fn(row) { row.number == number })
    as "the number is an ignore's or a rival's"
  row
}

/// The other mark.
pub fn other_row(row row: Row) -> Row {
  let assert Ok(other) =
    list.find(marks(), fn(each) { each.number != row.number })
    as "there are two marks"
  other
}

/// A text of these UTF-16 units.
pub fn text(units units: List(Int)) -> String {
  let assert Ok(text) = bit_stream.from_utf16(units)
    as "the units are a text a string holds"
  text
}

/// The client's 0x03B4 for the target `name` in the realm named `realm_name`, of the type
/// `number`, with `note`.
pub fn message(
  name name: String,
  realm_name realm_name: String,
  number number: Int,
  note note: String,
) -> FriendshipAddRequest {
  FriendshipAddRequest(
    target_name: name,
    realm_name:,
    friendship_type: number,
    note:,
  )
}

/// The request the rule holds for an add as `message` of this mark: the name and note as sent
/// and the tests' realm id.
pub fn request(
  name name: String,
  row row: Row,
  note note: String,
) -> friendship.Request {
  friendship.Request(name:, mark: row.mark, note:, own_realm: realm())
}

/// The rule's step on the client's add `message`, on a server of the realm id `own_realm`.
pub fn taken(
  state state: State,
  rules rules: Rules,
  message message: FriendshipAddRequest,
  own_realm own_realm: Int,
) -> #(State, List(Out)) {
  character_rule.step(
    state:,
    rules:,
    now: world_entry_support.now(),
    message: character_message.Friended(
      asked: friendship.AddByName(message:),
      own_realm:,
    ),
  )
}

/// The rule's step on the store's answer of the ask it made.
pub fn answered(
  state state: State,
  rules rules: Rules,
  answer answer: store.FriendshipsAnswer,
) -> #(State, List(Out)) {
  character_rule.step(
    state:,
    rules:,
    now: world_entry_support.now(),
    message: character_message.Answered(
      outcome: Answered(answer: store.ForFriendships(answer:)),
    ),
  )
}

/// The ask for the find of `request`'s name: the store's read of the folded name, held as the
/// kind `Finding`.
pub fn the_find(request request: friendship.Request) -> Out {
  Ask(
    request: store.Friendships(
      request: store.FindCharacterByName(folded_name: character_name.fold(
        name: request.name,
      )),
    ),
    kind: character_ask.Finding(then: friendship.AddAs(request:)),
  )
}

/// The ask for the add of an entry about the character `other` for `request`, as the character
/// `state` holds it under `rules`, held as the kind `Listing`.
pub fn the_add(
  state state: State,
  rules rules: Rules,
  request request: friendship.Request,
  other other: Int,
) -> Out {
  Ask(
    request: store.Friendships(request: store.AddFriendship(
      account_id: rules.account_id,
      character_id: state.character_id,
      session_epoch: state.saves.session_epoch,
      other_character_id: store.character_id(number: other),
      friendship_type: stored_type(request.mark),
      note: request.note,
    )),
    kind: character_ask.Listing(change: friendship.Add(
      request:,
      other: store.character_id(number: other),
    )),
  )
}

/// The ask for the retype of the entry `friendship_id` to an ignore for `request`, held as the
/// kind `Listing`.
pub fn the_retype(
  state state: State,
  rules rules: Rules,
  request request: friendship.Request,
  friendship_id friendship_id: Int,
) -> Out {
  Ask(
    request: store.Friendships(request: store.RetypeFriendship(
      account_id: rules.account_id,
      character_id: state.character_id,
      session_epoch: state.saves.session_epoch,
      friendship_id:,
      friendship_type: store.Ignore,
    )),
    kind: character_ask.Listing(change: friendship.Retype(
      request:,
      friendship_id:,
    )),
  )
}

fn stored_type(mark mark: friendship.Mark) -> store.FriendshipType {
  case mark {
    friendship.Ignore -> store.Ignore
    friendship.Rival -> store.Rival
  }
}

/// The store's answer to a find that found the character `number`, whose name it holds as
/// `name`.
pub fn found(number number: Int, name name: String) -> store.FriendshipsAnswer {
  store.CharacterFound(character_id: store.character_id(number:), name:)
}

/// The entry the character holds about `other`, of the client's type `number`.
pub fn entry(
  id id: Int,
  other other: Int,
  number number: Int,
  note note: String,
) -> store.HeldFriendship {
  store.HeldFriendship(
    friendship_id: id,
    other_character_id: other,
    friendship_type: number,
    note:,
  )
}

/// `count` entries of the type `number`, about the characters 5000 up, ids ascending.
pub fn entries(
  count count: Int,
  number number: Int,
) -> List(store.HeldFriendship) {
  int.range(from: 1, to: count + 1, with: [], run: fn(entries, index) {
    [
      entry(id: first_id + index, other: 5000 + index, number:, note: ""),
      ..entries
    ]
  })
  |> list.reverse
}

/// The character holding these entries.
pub fn holding(
  state state: State,
  entries entries: List(store.HeldFriendship),
) -> State {
  character.State(..state, friendships: entries)
}

/// The frames the outs write to the link.
pub fn written(outs outs: List(Out)) -> List(Frame) {
  character_loot_support.written(outs:)
}

/// The asks the outs make.
pub fn asks_of(outs outs: List(Out)) -> List(Out) {
  list.filter(outs, fn(out) {
    case out {
      Ask(..) -> True
      _ -> False
    }
  })
}

/// The 0x03C4 frames among these frames, each read back into its fields.
pub fn results_in(frames frames: List(Frame)) -> List(FriendshipResult) {
  bot_frames.decoded(
    frames,
    friendship_result.message_id,
    friendship_result.decode,
  )
}

/// The name and the result of each 0x03C4 the outs write, in order.
pub fn results_of(outs outs: List(Out)) -> List(#(String, Int)) {
  list.map(results_in(frames: written(outs:)), fn(sent) {
    #(sent.name, sent.result)
  })
}

/// The 0x03B5 frames among these frames, each read back into its fields.
pub fn added_in(frames frames: List(Frame)) -> List(FriendshipAdded) {
  bot_frames.decoded(
    frames,
    friendship_added.message_id,
    friendship_added.decode,
  )
}

/// The entry of each 0x03B5 the outs write, in order.
pub fn added_of(
  outs outs: List(Out),
) -> List(friendship_entry.FriendshipEntry) {
  list.map(added_in(frames: written(outs:)), fn(added) { added.entry })
}

/// The 0x03CB frames among these frames, each read back into its fields.
pub fn changed_in(frames frames: List(Frame)) -> List(FriendshipTypeChanged) {
  bot_frames.decoded(
    frames,
    friendship_type_changed.message_id,
    friendship_type_changed.decode,
  )
}

/// The entry the client's list holds for the held entry `held` on a server of the realm id
/// `realm_id`.
pub fn listed_as(
  held held: store.HeldFriendship,
  realm_id realm_id: Int,
) -> friendship_entry.FriendshipEntry {
  FriendshipEntry(
    friendship_id: held.friendship_id,
    realm_id:,
    character_id: held.other_character_id,
    note: held.note,
    friendship_type: held.friendship_type,
  )
}

/// The bytes the client sends for the add: 0x038C at the kind 11 the client sends 0x03B4
/// through (`opcode.0x38c.send_kind`), under the session key.
pub fn client_bytes(message message: FriendshipAddRequest) -> BitArray {
  let assert Ok(body) = friendship_add_request.encode(message)
    as "the request encodes"
  game_connection_support.keyed_message(
    message_id: 0x038C,
    body: game_client.world_message_body(
      message_id: friendship_add_request.message_id,
      body:,
    ),
  )
}

/// The add of `name` as the client sends it for a click in the context menu: an empty realm, the
/// type `number` and an empty note.
pub fn menu_bytes(name name: String, number number: Int) -> BitArray {
  client_bytes(message: message(name:, realm_name: "", number:, note: ""))
}
