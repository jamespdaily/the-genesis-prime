//// What the tests of the add and the removal of an ignore or rival entry share
//// (`friendship_rule_test`, `friendship_remove_rule_test`, `friendship_results_test`,
//// `character_ask_friendship_test`, `game_connection_friendship_test`): the client's 0x03B4,
//// 0x03C1 and 0x03C2 as they arrive, the asks the rule makes, the answers of the store, the
//// 0x03B5, 0x03CB, 0x03C3 and 0x03C4 the server writes read back into their fields, and the
//// entries a character holds.
//// Expected values come from `opcode.0x3b4`, `opcode.0x3b5`, `opcode.0x3cb`, `opcode.0x3c1`,
//// `opcode.0x3c2`, `opcode.0x3c3` and `opcode.0x3c4` (the layouts the generated codecs hold) and
//// from the tests' own choices, which each test names.

import bots/bot_frames
import character/character_loot_support
import character/world_entry_support
import genesis_prime/character/character.{type State}
import genesis_prime/character/character_ask.{Answered}
import genesis_prime/character/character_name
import genesis_prime/character/character_out.{type Out, Ask, AskMap}
import genesis_prime/character/character_rule
import genesis_prime/character/character_settings.{type Rules}
import genesis_prime/character/friendship/friendship
import genesis_prime/character/message as character_message
import genesis_prime/data/message/bit_stream
import genesis_prime/data/message/friendship_add_by_identity.{
  FriendshipAddByIdentity,
}
import genesis_prime/data/message/friendship_add_request.{
  type FriendshipAddRequest, FriendshipAddRequest,
}
import genesis_prime/data/message/friendship_added.{type FriendshipAdded}
import genesis_prime/data/message/friendship_entry.{FriendshipEntry}
import genesis_prime/data/message/friendship_note_changed.{
  type FriendshipNoteChanged,
}
import genesis_prime/data/message/friendship_remove_by_identity.{
  FriendshipRemoveByIdentity,
}
import genesis_prime/data/message/friendship_remove_by_name.{
  FriendshipRemoveByName,
}
import genesis_prime/data/message/friendship_removed.{type FriendshipRemoved}
import genesis_prime/data/message/friendship_result.{type FriendshipResult}
import genesis_prime/data/message/friendship_set_note.{FriendshipSetNote}
import genesis_prime/data/message/friendship_type_changed.{
  type FriendshipTypeChanged,
}
import genesis_prime/platform/socket/frame.{type Frame}
import genesis_prime/platform/store/store
import gleam/int
import gleam/list
import gleam/option.{None, Some}
import gleam/string
import support/character_rule_driver_support as driver
import support/game_connection_support

/// The least friendship id the table gives: 2^48, the first id the client does not draw as
/// "(Temporary)" (`0x1405dab80`).
pub const first_id = 281_474_976_710_656

/// The most entries of one kind a character holds: the server's own guess, since the client
/// holds no limit (`GameFormula.friend_list_limit`).
pub const list_limit = 100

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

/// The kind the add by identity and the removals take besides the two of `marks()`: a friend, the
/// client's type 0.
pub fn friend_row() -> Row {
  Row(number: 0, mark: friendship.Friend, stored: store.Friend)
}

/// The row of the client's number 0, 1 or 3.
pub fn any_row_of(number number: Int) -> Row {
  let assert Ok(row) =
    list.find([friend_row(), ..marks()], fn(row) { row.number == number })
    as "the number is a friend's, an ignore's or a rival's"
  row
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

/// The notes text rule 12 refuses: past 32 units, and each refused unit
/// (`0x1403e0b60.rule_12.refused_units`).
pub fn notes_past_the_rule() -> List(#(String, String)) {
  let units = [
    0x09,
    0x0a,
    0x0d,
    0x1e,
    0x7f,
    0x80,
    0x9f,
    0xa0,
    0xad,
    0x2028,
    0xfeff,
    0xfdd0,
    0xfffe,
  ]
  [
    #("33 units", string.repeat("a", 33)),
    #("17 emoji, 34 units", string.repeat("😀", 17)),
    ..list.map(units, fn(unit) {
      #("the unit 0x" <> int.to_base16(unit), text(units: [unit]))
    })
  ]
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
  taken_asked(state:, rules:, asked: friendship.AddByName(message:), own_realm:)
}

/// The rule's step on the client's request `asked`, on a server of the realm id `own_realm`.
pub fn taken_asked(
  state state: State,
  rules rules: Rules,
  asked asked: friendship.Asked,
  own_realm own_realm: Int,
) -> #(State, List(Out)) {
  character_rule.step(
    state:,
    rules:,
    now: world_entry_support.now(),
    message: character_message.Friended(asked:, own_realm:),
  )
}

/// The client's 0x03C1 for the entry of the type `number` about the character `character_id` of
/// the realm `realm_id`.
pub fn remove_by_identity(
  realm_id realm_id: Int,
  character_id character_id: Int,
  number number: Int,
) -> friendship.Asked {
  friendship.RemoveByIdentity(message: FriendshipRemoveByIdentity(
    realm_id:,
    character_id:,
    friendship_type: number,
  ))
}

/// The client's 0x03C2 for the entry of the type `number` about the character `name` of the
/// realm named `realm_name`.
pub fn remove_by_name(
  name name: String,
  realm_name realm_name: String,
  number number: Int,
) -> friendship.Asked {
  friendship.RemoveByName(message: FriendshipRemoveByName(
    name:,
    realm_name:,
    friendship_type: number,
  ))
}

/// The value for the row's kind: `ignore` for an Ignore, `rival` for a Rival. It is for the rows
/// of `marks()`: a friend row has no value here.
pub fn by_mark(row row: Row, ignore ignore: a, rival rival: a) -> a {
  case row.mark {
    friendship.Ignore -> ignore
    friendship.Rival -> rival
    friendship.Friend ->
      panic as "by_mark takes the rows of marks(), not the friend row"
  }
}

/// A refusal as the character sees it: the result `result` carrying `name` as the client sent
/// it, no ask, no change to the held list, and the ask in flight ended.
pub fn refused_with(
  before before: State,
  after after: State,
  outs outs: List(Out),
  name name: String,
  result result: Int,
  as_well as_well: String,
) -> Nil {
  assert results_of(outs:) == [#(name, result)]
    as { as_well <> ": one 0x03C4 with the result and the name as sent" }
  assert driver.written_ids(outs:) == [0x03C4]
    as { as_well <> ": and nothing else is written" }
  assert asks_of(outs:) == [] as { as_well <> ": nothing more is asked" }
  assert after.asking == None as { as_well <> ": the ask in flight is ended" }
  assert after.friendships == before.friendships
    as { as_well <> ": the held list is as it was" }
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
  find_ask(request:, then: friendship.AddAs(request:))
}

/// The ask for the find of `request`'s name when the request is a removal, held as the kind
/// `Finding`.
pub fn the_removal_find(request request: friendship.Request) -> Out {
  find_ask(request:, then: friendship.RemoveAs(request:))
}

/// The character after the rule took the request `asked` and asked the store to find the name
/// of `request`, which the step must do and nothing else. `what` names the request in the failure
/// text.
pub fn asked_to_find(
  state state: State,
  rules rules: Rules,
  asked asked: friendship.Asked,
  request request: friendship.Request,
  then then: friendship.Then,
  what what: String,
) -> State {
  let #(held, outs) = taken_asked(state:, rules:, asked:, own_realm: realm())
  assert outs == [find_ask(request:, then:)]
    as {
      what
      <> " that passes the checks asks the store to find the name, and nothing else"
    }
  assert held.asking == Some(character_ask.Finding(then:))
    as "the character holds the find as the ask in flight"
  assert held.friendships == state.friendships
    as "the held list is as it was until the store answers"
  held
}

/// The ask for the find of `request`'s name when the request sets a note by name, held as the
/// kind `Finding`.
pub fn the_note_find(request request: friendship.Request) -> Out {
  find_ask(request:, then: friendship.NoteAs(request:))
}

fn find_ask(
  request request: friendship.Request,
  then then: friendship.Then,
) -> Out {
  Ask(
    request: store.Friendships(
      request: store.FindCharacterByName(folded_name: character_name.fold(
        name: request.name,
      )),
    ),
    kind: character_ask.Finding(then:),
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
  listing_ask(
    write: store.AddFriendship(
      account_id: rules.account_id,
      character_id: state.character_id,
      session_epoch: state.saves.session_epoch,
      other_character_id: store.character_id(number: other),
      friendship_type: stored_type(request.mark),
      note: request.note,
    ),
    change: friendship.Add(request:, other: store.character_id(number: other)),
  )
}

/// The ask for the retype of the entry `friendship_id` to the kind `request` names, held as the
/// kind `Listing`.
pub fn the_retype(
  state state: State,
  rules rules: Rules,
  request request: friendship.Request,
  friendship_id friendship_id: Int,
) -> Out {
  listing_ask(
    write: store.RetypeFriendship(
      account_id: rules.account_id,
      character_id: state.character_id,
      session_epoch: state.saves.session_epoch,
      friendship_id:,
      friendship_type: stored_type(request.mark),
    ),
    change: friendship.Retype(request:, friendship_id:),
  )
}

/// The ask for the removal of the entry `friendship_id` for `request`, held as the kind
/// `Listing`.
pub fn the_removal(
  state state: State,
  rules rules: Rules,
  request request: friendship.Request,
  friendship_id friendship_id: Int,
) -> Out {
  listing_ask(
    write: store.RemoveFriendship(
      account_id: rules.account_id,
      character_id: state.character_id,
      session_epoch: state.saves.session_epoch,
      friendship_id:,
    ),
    change: friendship.Remove(request:, friendship_id:),
  )
}

/// The ask for the store's write `write`, held as the kind `Listing` for the change `change`.
fn listing_ask(
  write write: store.FriendshipsRequest,
  change change: friendship.Change,
) -> Out {
  Ask(
    request: store.Friendships(request: write),
    kind: character_ask.Listing(change:),
  )
}

fn stored_type(mark mark: friendship.Mark) -> store.FriendshipType {
  case mark {
    friendship.Friend -> store.Friend
    friendship.Ignore -> store.Ignore
    friendship.Rival -> store.Rival
  }
}

/// The client's 0x03B3 for the character `character_id` of the realm `realm_id`, as the type
/// `number` with `note`.
pub fn add_by_identity(
  realm_id realm_id: Int,
  character_id character_id: Int,
  number number: Int,
  note note: String,
) -> friendship.Asked {
  friendship.AddsByIdentity(message: FriendshipAddByIdentity(
    realm_id:,
    character_id:,
    friendship_type: number,
    note:,
  ))
}

/// The request the rule holds for an add by identity: no name (the message names none, and the
/// 0x03C4 of a refusal carries none), the mark, the note as sent and the tests' realm id.
pub fn identity_request(row row: Row, note note: String) -> friendship.Request {
  friendship.Request(name: "", mark: row.mark, note:, own_realm: realm())
}

/// The client's 0x03C7 for the entry of the character `character_id` of the realm `realm_id`.
pub fn sets_note(
  realm_id realm_id: Int,
  character_id character_id: Int,
  note note: String,
) -> friendship.Asked {
  friendship.SetsNote(message: FriendshipSetNote(
    realm_id:,
    character_id:,
    note:,
  ))
}

/// The ask for the set of the note of the entry `friendship_id` to `note`, held as the kind
/// `Listing`. The 0x03C4 of a refusal of it carries no name.
pub fn the_set_note(
  state state: State,
  rules rules: Rules,
  note note: String,
  friendship_id friendship_id: Int,
) -> Out {
  listing_ask(
    write: store.SetFriendshipNote(
      account_id: rules.account_id,
      character_id: state.character_id,
      session_epoch: state.saves.session_epoch,
      friendship_id:,
      note:,
    ),
    change: friendship.SetNote(note:, friendship_id:),
  )
}

/// The store's answer to a find that found the character `number`, whose name it holds as
/// `name`.
pub fn found(number number: Int, name name: String) -> store.FriendshipsAnswer {
  store.CharacterFound(
    character_id: store.character_id(number:),
    account_id: store.AccountId(8),
    name:,
    faction_id: 166,
  )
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
  character.State(
    ..state,
    friendships: entries,
    ignored: friendship.ignored(held: entries),
  )
}

/// A medic of level 3 holding no entries, and the rules it runs under.
pub fn a_player() -> #(State, Rules) {
  let #(player, rules) = driver.a_medic_at(level: 3)
  #(player.character, rules)
}

/// The id of the character the state holds.
pub fn own_number(state state: State) -> Int {
  store.character_id_number(id: state.character_id)
}

/// Nothing more is asked of the store or the map.
pub fn asks_nothing(outs outs: List(Out)) -> Bool {
  list.all(outs, fn(out) {
    case out {
      Ask(..) | AskMap(..) -> False
      _ -> True
    }
  })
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

/// The 0x03C3 frames among these frames, each read back into its fields.
pub fn removed_in(frames frames: List(Frame)) -> List(FriendshipRemoved) {
  bot_frames.decoded(
    frames,
    friendship_removed.message_id,
    friendship_removed.decode,
  )
}

/// The friendship id of each 0x03C3 the outs write, in order.
pub fn removed_of(outs outs: List(Out)) -> List(Int) {
  list.map(removed_in(frames: written(outs:)), fn(removed) {
    removed.friendship_id
  })
}

/// The 0x03CB frames among these frames, each read back into its fields.
pub fn changed_in(frames frames: List(Frame)) -> List(FriendshipTypeChanged) {
  bot_frames.decoded(
    frames,
    friendship_type_changed.message_id,
    friendship_type_changed.decode,
  )
}

/// The 0x03C9 frames among these frames, each read back into its fields.
pub fn note_changes_in(
  frames frames: List(Frame),
) -> List(FriendshipNoteChanged) {
  bot_frames.decoded(
    frames,
    friendship_note_changed.message_id,
    friendship_note_changed.decode,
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
  game_connection_support.keyed_world_message(
    message_id: friendship_add_request.message_id,
    body:,
  )
}

/// The bytes the client sends for the removal by identity (0x03C1) of the entry of the type
/// `number` about the character `character_id` of the realm `realm_id`.
pub fn remove_by_identity_bytes(
  realm_id realm_id: Int,
  character_id character_id: Int,
  number number: Int,
) -> BitArray {
  let assert friendship.RemoveByIdentity(message:) =
    remove_by_identity(realm_id:, character_id:, number:)
    as "the removal by identity is a message by identity"
  let assert Ok(body) = friendship_remove_by_identity.encode(message)
    as "the request encodes"
  game_connection_support.keyed_world_message(
    message_id: friendship_remove_by_identity.message_id,
    body:,
  )
}

/// The bytes the client sends for the removal by name (0x03C2) of the entry of the type `number`
/// about the character `name` of the realm named `realm_name`.
pub fn remove_by_name_bytes(
  name name: String,
  realm_name realm_name: String,
  number number: Int,
) -> BitArray {
  let assert friendship.RemoveByName(message:) =
    remove_by_name(name:, realm_name:, number:)
    as "the removal by name is a message by name"
  let assert Ok(body) = friendship_remove_by_name.encode(message)
    as "the request encodes"
  game_connection_support.keyed_world_message(
    message_id: friendship_remove_by_name.message_id,
    body:,
  )
}

/// The add of `name` as the client sends it for a click in the context menu: an empty realm, the
/// type `number` and an empty note.
pub fn menu_bytes(name name: String, number number: Int) -> BitArray {
  client_bytes(message: message(name:, realm_name: "", number:, note: ""))
}

/// An entry without its realm id, as what a client's list shows of it: the id, the other
/// character, the note and the type. The add is told with the realm the connection serves, and
/// the tests that compare an entry with a stored row are built on realm 1.
pub fn without_realm(
  entry entry: friendship_entry.FriendshipEntry,
) -> #(Int, Int, String, Int) {
  #(entry.friendship_id, entry.character_id, entry.note, entry.friendship_type)
}
