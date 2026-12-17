//// Owned titles on the whole server: a real connection, listener and store play a character whose
//// saved title the entry burst sends, a development command grants another, and the next login
//// sends both. Expected values come from these places.
//// - `opcode.0x18b`: the title list the client holds after a login is the one 0x018B of that
////   login's entry burst, so a stored title comes back in it.
//// - `opcode.0x18a`: a grant is told by one 0x018A with the title, the already-owned bit 0 and
////   the revoked bit 0; the chat lines the command writes around it are not read here.
//// - The grant reaches the next login only when the store saved it: the second burst's 0x018B
////   holds both titles in id order, the stored one and the granted one.
//// - `opcode.0x78e` and `opcode.0x189`: a title chosen in the character window is sent as 0x78E; the
////   client sets its own unit's title only from a 0x189 the server writes, so the player reads one
////   for its own unit, a viewer in sight reads one for the player's unit, a viewer that arrives
////   later reads the title in the player's 0x262, and the next login's own 0x262 holds the saved
////   choice.
//// The setting `dev_commands` is on, as the play container sets it. Every wait is for bytes the
//// server writes, with a deadline a passing test never reaches.

import bots/game_client
import character/world_entry_support as entry_support
import genesis_prime/connection/state as connection_state
import genesis_prime/data/message/bit_stream
import genesis_prime/data/message/owned_title_entry.{
  type OwnedTitleEntry, OwnedTitleEntry,
}
import genesis_prime/data/message/owned_title_update.{OwnedTitleUpdate}
import genesis_prime/data/message/owned_titles.{OwnedTitles}
import genesis_prime/data/message/title_show_request.{TitleShowRequest}
import genesis_prime/data/message/unit_title
import genesis_prime/platform/game_settings
import genesis_prime/platform/socket/frame.{type Frame}
import genesis_prime/platform/store/store.{AccountId}
import genesis_prime/root/server
import gleam/list
import gleam/result
import platform/store/account_store_support
import pog
import support/driven_time
import support/game_wire_support.{
  in_select, new_player_at_level, read_settled, send_play,
  two_players_enter_after,
}
import support/login_support
import support/path_unlock_support.{account_of}
import tools/owned_test

/// The server's settings with the development commands on, which the play container sets.
fn with_dev_commands(settings: server.Settings) -> server.Settings {
  server.Settings(
    ..settings,
    game: server.Served(
      ..settings.game,
      settings: connection_state.Settings(
        ..settings.game.settings,
        game: game_settings.GameSettings(
          ..settings.game.settings.game,
          dev_commands: True,
        ),
      ),
    ),
  )
}

/// An entry of a title the client holds with no lifetime: not revoked, not scheduled, no time left.
fn held(title_id title_id: Int) -> OwnedTitleEntry {
  OwnedTitleEntry(title_id:, revoked: 0, scheduled: 0, remaining_time: 0)
}

// Whole server: the owned and the shown title need the character's store save, the unit's copy, the map's relay to a viewer and the next login's create together under a listener
pub fn a_saved_title_is_sent_at_entry_and_a_dev_grant_sends_0x18a_on_the_wire_test() -> Nil {
  use <- owned_test.run(60_000)
  let time = driven_time.new()
  let started = login_support.start_with(time:, change: with_dev_commands)
  let pool = pog.named_connection(started.settings.pool.pool_name)
  let port = login_support.ports(started).game_port
  let #(game, character) =
    new_player_at_level(
      started:,
      number: 1,
      character_name: "Zed Qu",
      class_id: 4,
      level: 9,
    )
  account_store_support.insert_title(
    pool:,
    character_id: character,
    title_id: 1,
    revoked: False,
  )
  send_play(game:, character_id: character)
  let #(burst, have) = game_client.read_entry_kept(game:, have: <<>>)
  assert entry_support.owned_title_lists(frames: burst)
    == [OwnedTitles(entries: [held(title_id: 1)])]
    as "opcode.0x18b: the burst holds one 0x018B with the stored title"
  // The grant of title 2: one 0x018A, which the chat lines around it do not change.
  game_client.say(game:, text: "!title 2", chat_message_id: 1)
  let #(granted, _) = read_settled(time:, game:, have:)
  assert entry_support.owned_title_updates(frames: granted)
    == [OwnedTitleUpdate(title_id: 2, already_owned: 0, revoked: 0)]
    as "opcode.0x18a: the grant is told by one 0x018A of title 2, neither owned before nor revoked"
  // The client leaves: the connection holds no more once its end is saved.
  game_client.close(game:)
  login_support.await_no_game_connection(started)
  // The next login: the burst's 0x018B holds the stored title and the granted one.
  let again =
    in_select(
      started:,
      port:,
      account: AccountId(account_of(pool:, character:)),
    )
  send_play(game: again, character_id: character)
  let #(second, _) = game_client.read_entry_kept(game: again, have: <<>>)
  assert entry_support.owned_title_lists(frames: second)
    == [OwnedTitles(entries: [held(title_id: 1), held(title_id: 2)])]
    as "opcode.0x18b: the next login's burst holds both titles in id order, the grant saved"
  game_client.close(game: again)
  login_support.stop(started)
}

/// The client's choice of a title in the character window.
fn choose(game game: game_client.Game, title_id title_id: Int) -> Nil {
  game_client.send_world(
    game:,
    message_id: 0x078E,
    body: bit_stream.must(
      TitleShowRequest(title_id:),
      title_show_request.encode,
    ),
  )
}

/// The titles the frames show on units: each 0x0189 as its unit and title.
fn shown_in(frames frames: List(Frame)) -> List(#(Int, Int)) {
  list.filter(frames, fn(frame) { frame.message_id == unit_title.message_id })
  |> list.filter_map(fn(frame) {
    unit_title.decode(frame.body)
    |> result.map(fn(shown) { #(shown.unit_id, shown.title_id) })
    |> result.replace_error(Nil)
  })
}

// Whole server: the owned and the shown title need the character's store save, the unit's copy, the map's relay to a viewer and the next login's create together under a listener
pub fn a_chosen_title_shows_for_the_player_and_a_viewer_and_after_a_relog_test() -> Nil {
  use <- owned_test.run(60_000)
  let time = driven_time.new()
  let started = login_support.start_with(time:, change: with_dev_commands)
  let pool = pog.named_connection(started.settings.pool.pool_name)
  let port = login_support.ports(started).game_port
  // The first player owns title 2 and chooses it before the second player plays.
  let entered =
    two_players_enter_after(
      started:,
      first_class: 4,
      level: 1,
      first_acts: fn(first, have) {
        game_client.say(game: first, text: "!title 2", chat_message_id: 1)
        let #(_, have) = read_settled(time:, game: first, have:)
        choose(game: first, title_id: 2)
        read_settled(time:, game: first, have:)
      },
    )
  let first_unit =
    game_client.unit_create_player_in(frames: entered.first_burst)
  assert shown_in(frames: entered.first_acted) == [#(first_unit.unit_id, 2)]
    as "opcode.0x189: the player is told its own unit's title, once, after the choice"
  let assert Ok(seen_first) = list.last(entered.second_burst)
    as "the second player's entry ends with the 0x262 of the first"
  assert game_client.unit_create_player_in(frames: [seen_first]).title_id == 2
    as "opcode.0x262: a viewer that arrives after the choice is created with the title"
  // The first player owns title 3 and chooses it with the second in sight.
  game_client.say(game: entered.first, text: "!title 3", chat_message_id: 2)
  let #(_, first_have) =
    read_settled(time:, game: entered.first, have: entered.first_have)
  choose(game: entered.first, title_id: 3)
  let #(own, _) = read_settled(time:, game: entered.first, have: first_have)
  assert shown_in(frames: own) == [#(first_unit.unit_id, 3)]
    as "opcode.0x189: the player is told its own unit's new title"
  let #(seen, _) =
    read_settled(time:, game: entered.second, have: entered.second_have)
  assert shown_in(frames: seen) == [#(first_unit.unit_id, 3)]
    as "opcode.0x189: the viewer in sight is told the player's unit's new title"
  // The client leaves and plays again: the saved choice is in the new unit's own 0x262.
  game_client.close(game: entered.first)
  game_client.close(game: entered.second)
  login_support.await_no_game_connection(started)
  let again =
    in_select(
      started:,
      port:,
      account: AccountId(account_of(pool:, character: entered.first_character)),
    )
  send_play(game: again, character_id: entered.first_character)
  let #(burst, _) = game_client.read_entry_kept(game: again, have: <<>>)
  assert game_client.unit_create_player_in(frames: burst).title_id == 3
    as "the next login's own 0x262 holds the saved title"
  game_client.close(game: again)
  login_support.stop(started)
}
