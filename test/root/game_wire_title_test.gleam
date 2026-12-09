//// Owned titles on the whole server: a real connection, listener and store play a character whose
//// saved title the entry burst sends, a development command grants another, and the next login
//// sends both. Expected values come from these places.
//// - `opcode.0x18b`: the title list the client holds after a login is the one 0x018B of that
////   login's entry burst, so a stored title comes back in it.
//// - `opcode.0x18a`: a grant is told by one 0x018A with the title, the already-owned bit 0 and
////   the revoked bit 0; the chat lines the command writes around it are not read here.
//// - The grant reaches the next login only when the store saved it: the second burst's 0x018B
////   holds both titles in id order, the stored one and the granted one.
//// The setting `dev_commands` is on, as the play container sets it. Every wait is for bytes the
//// server writes, with a deadline a passing test never reaches.

import bots/game_client
import character/world_entry_support as entry_support
import genesis_prime/connection/state as connection_state
import genesis_prime/data/message/owned_title_entry.{
  type OwnedTitleEntry, OwnedTitleEntry,
}
import genesis_prime/data/message/owned_title_update.{OwnedTitleUpdate}
import genesis_prime/data/message/owned_titles.{OwnedTitles}
import genesis_prime/platform/game_settings
import genesis_prime/platform/store/store.{AccountId}
import genesis_prime/root/server
import platform/store/account_store_support
import pog
import support/driven_time
import support/game_wire_support.{
  in_select, new_player_at_level, read_settled, send_play,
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

pub fn a_saved_title_is_sent_at_entry_and_a_dev_grant_sends_0x18a_on_the_wire_test() -> Nil {
  use <- owned_test.run(120_000)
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
