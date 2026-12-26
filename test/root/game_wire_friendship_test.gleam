//// A bot's ignore and rival entries on the real tree, over real sockets: the cipher, the 0x038C
//// wrapper at kind 11, the connection, the character and the store, with the login's entry burst
//// after a real drop. The targets are characters made over the wire by accounts of their own, which
//// then leave, so the find reads a stored row and no session. Expected values come from these
//// places.
//// - `opcode.0x3b5`, `opcode.0x3be`, `opcode.0x3c3`: an entry the client's window shows is told by
////   a 0x03B5 with its friendship id, the other character's id, the note and the type (1 Ignore,
////   3 Rival: `lua.FriendshipLib.CharacterFriendshipType`), and the list the client holds after a
////   login is the 0x03BE of that login's entry burst alone, so an entry must come back in it with
////   the id the 0x03B5 gave and one removed must not.
//// - `opcode.0xdc`: a create's result gives the new character's id, which the entry of a target
////   names as its other character.
//// - `opcode.0x3c1`, `opcode.0x3c2`: the removal by identity names the realm, the character's id
////   and the type, and the removal by name names the character, the realm and the type; each is
////   told by one 0x03C3 with the friendship id the entry holds.
//// - The friendship id is 2^48 or more: below it the client draws the entry as "(Temporary)"
////   (`friendship_support.first_id`).
//// - The names reach the server in lower case, the ignore with the empty realm name of the context
////   menu and the rival with the realm's own name, as `game_connection_friendship_test` sends them.

import bots/friend_bot
import bots/game_client
import genesis_prime/data/message/create_result
import genesis_prime/data/message/friendship_entry.{type FriendshipEntry}
import genesis_prime/platform/store/store.{type AccountId, AccountId}
import gleam/int
import support/connection_rule_support as support
import support/driven_time
import support/friendship_support
import support/game_wire_support.{
  connected_as, create_request, created_result, in_select, send_play, start,
}
import support/login_support
import tools/owned_test

/// The ignore's note: the rival is added with none.
const ignore_note = "keeps spamming"

/// A character made over the wire by an account of its own, whose client then leaves: the target
/// of an add by name, found in the store and holding no session. Gives its id as the create result
/// tells it.
fn made_offline(
  started started: login_support.Started,
  port port: Int,
  number number: Int,
  name name: String,
) -> Int {
  let login_name = "player" <> int.to_string(number)
  let game_account_id = support.guid_of(0x20 + number)
  let account =
    AccountId(login_support.insert_other(
      started:,
      login_name:,
      game_account_id:,
    ))
  let game =
    connected_as(
      started:,
      port:,
      account:,
      login_name:,
      game_account_id:,
      key: support.guid_of(number),
    )
  game_client.send_create(game:, body: create_request(name))
  let created = created_result(game)
  assert created.result == create_result.CreateOk
    as "opcode.0xdc: a valid request is created"
  drops(started:, game:)
  created.character_id
}

/// The client leaves: its socket closes, and the server holds no connection once the end is saved.
fn drops(
  started started: login_support.Started,
  game game: game_client.Game,
) -> Nil {
  game_client.close(game:)
  login_support.await_no_game_connection(started)
}

/// The character plays: the entries the 0x03BE of the entry burst holds, and the bytes read
/// beyond the burst.
fn plays(
  game game: game_client.Game,
  character_id character_id: Int,
) -> #(List(FriendshipEntry), BitArray) {
  send_play(game:, character_id:)
  let #(burst, have) = game_client.read_entry_kept(game:, have: <<>>)
  #(friend_bot.listing_in(frames: burst), have)
}

/// The realm name the tree's game server holds, which the rival's add names.
fn realm_name_of(started started: login_support.Started) -> String {
  started.settings.game.settings().realm_name
}

/// The realm id the tree's game server holds, which an entry and a removal by identity name.
fn realm_of(started started: login_support.Started) -> Int {
  started.settings.game.settings().realm_id
}

/// What a bot's first login leaves: the characters of the two targets and of the bot, and the
/// entries the bot was told of for the ignore and the rival.
type Added {
  Added(
    zed: Int,
    yan: Int,
    bot: Int,
    ignore: FriendshipEntry,
    rival: FriendshipEntry,
  )
}

/// The bot of the library's account makes its character, plays it, ignores one target with a note
/// and rivals the other with none, each by name as the client sends it, and drops.
fn ignores_and_rivals(
  started started: login_support.Started,
  port port: Int,
  account account: AccountId,
) -> Added {
  let zed = made_offline(started:, port:, number: 2, name: "Zed Qu")
  let yan = made_offline(started:, port:, number: 3, name: "Yan Ro")
  let game = in_select(started:, port:, account:)
  game_client.send_create(game:, body: create_request("Ab Cd"))
  let created = created_result(game)
  assert created.result == create_result.CreateOk
    as "opcode.0xdc: a valid request is created"
  let #(first_list, have) = plays(game:, character_id: created.character_id)
  assert first_list == [] as "a character that added nobody holds an empty list"
  let #(ignored, have) =
    friend_bot.add(
      game:,
      have:,
      name: "zed qu",
      realm_name: "",
      friendship_type: 1,
      note: ignore_note,
    )
  let #(rivaled, _) =
    friend_bot.add(
      game:,
      have:,
      name: "yan ro",
      realm_name: realm_name_of(started:),
      friendship_type: 3,
      note: "",
    )
  let assert [ignore] = ignored.added
    as "opcode.0x3b5: one entry tells the client of the ignore"
  let assert [rival] = rivaled.added
    as "opcode.0x3b5: one entry tells the client of the rival"
  assert ignored.results == [] && rivaled.results == []
    as "an add that is stored is told by the 0x03B5 alone"
  drops(started:, game:)
  Added(zed:, yan:, bot: created.character_id, ignore:, rival:)
}

// Whole server: a bot's ignore and rival entries need the cipher, the 0x038C wrapper, the connection, the character and the store together under a listener; no layer below holds the drop, the login and the entry burst with the friends list together
pub fn a_bot_that_ignores_and_rivals_characters_by_name_is_told_0x3b5_and_finds_both_in_the_0x3be_list_of_its_next_login_test() -> Nil {
  use <- owned_test.run(60_000)
  let time = driven_time.new()
  let #(started, port, account) = start(time:)
  let Added(zed:, yan:, bot:, ignore:, rival:) =
    ignores_and_rivals(started:, port:, account:)
  assert ignore.character_id == zed
    && ignore.friendship_type == 1
    && ignore.note == ignore_note
    && ignore.realm_id == realm_of(started:)
    as "the ignore's entry names the character the create result gave, the type 1, the note and the realm"
  assert rival.character_id == yan
    && rival.friendship_type == 3
    && rival.note == ""
    && rival.realm_id == realm_of(started:)
    as "the rival's entry names the character the create result gave, the type 3, no note and the realm"
  assert ignore.friendship_id >= friendship_support.first_id
    && rival.friendship_id > ignore.friendship_id
    as "the ids are 2^48 or more, the rival's after the ignore's"
  // The next login: the entry burst's one 0x03BE holds both, as the 0x03B5 told them.
  let game = in_select(started:, port:, account:)
  let #(listed, _) = plays(game:, character_id: bot)
  assert listed == [ignore, rival]
    as "the 0x03BE holds both entries in friendship id order, each as its 0x03B5 told it"
  game_client.close(game:)
  login_support.stop(started)
}

// Whole server: a bot's ignore and rival entries need the cipher, the 0x038C wrapper, the connection, the character and the store together under a listener; no layer below holds the drop, the login and the entry burst with the friends list together
pub fn a_bot_that_removes_an_entry_by_identity_or_by_name_is_told_0x3c3_and_the_next_login_list_lacks_it_test() -> Nil {
  use <- owned_test.run(60_000)
  let time = driven_time.new()
  let #(started, port, account) = start(time:)
  let Added(bot:, ..) = ignores_and_rivals(started:, port:, account:)
  // The list the next login sends gives the ids the removals are sent for.
  let game = in_select(started:, port:, account:)
  let #(listed, have) = plays(game:, character_id: bot)
  let assert [ignore, rival] = listed
    as "the 0x03BE holds the ignore and the rival the first login added"
  // The ignore goes by the character's identity, as the 0x03BE names it.
  let #(by_identity, have) =
    friend_bot.remove_by_identity(
      game:,
      have:,
      realm_id: ignore.realm_id,
      character_id: ignore.character_id,
      friendship_type: ignore.friendship_type,
    )
  assert by_identity.removed == [ignore.friendship_id]
    && by_identity.results == []
    as "opcode.0x3c3: the removal by identity is told by one 0x03C3 with the ignore's friendship id"
  // The rival goes by name, as the client sends it: lower case and the realm's own name.
  let #(by_name, _) =
    friend_bot.remove_by_name(
      game:,
      have:,
      name: "yan ro",
      realm_name: realm_name_of(started:),
      friendship_type: rival.friendship_type,
    )
  assert by_name.removed == [rival.friendship_id] && by_name.results == []
    as "opcode.0x3c3: the removal by name is told by one 0x03C3 with the rival's friendship id"
  drops(started:, game:)
  // The next login: the entry burst's 0x03BE holds neither.
  let game = in_select(started:, port:, account:)
  let #(listed, _) = plays(game:, character_id: bot)
  assert listed == [] as "the 0x03BE of the next login lacks both entries"
  game_client.close(game:)
  login_support.stop(started)
}
