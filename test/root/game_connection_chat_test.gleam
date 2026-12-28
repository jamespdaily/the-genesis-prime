//// The game connection's rule (`genesis_prime/connection/connection`), run as the
//// pure function it is: inputs in, new state and effects out, with the
//// client's messages built by `game_client`. These tests cover chat: the
//// speaker, the zone and the whisper.

import character/world_entry_support
import genesis_prime/character/ability/limited_action_set
import genesis_prime/connection/connection as game_connection
import genesis_prime/connection/state as connection_state
import genesis_prime/data/message/bit_stream
import genesis_prime/data/message/disconnect_reason.{LostUserServer}
import genesis_prime/data/message/friendship_presence
import genesis_prime/data/message/residence_privacy_level
import genesis_prime/data/message/send_chat_line
import genesis_prime/data/message/send_whisper.{SendWhisper}
import genesis_prime/map/message.{Left, SeenBy, Summoned} as map_message
import genesis_prime/platform/address/unit_address.{type UnitAddress}
import genesis_prime/platform/socket/exchange.{FromGame, FromStore} as connection_exchange
import genesis_prime/platform/step/step.{
  type ConnectionEvent, type ConnectionStep, type Event, ConnectionId, LogError,
  OwnEffect, OwnEvent, StoppedWaiting, Unwatch, Watch, WatchEnded, WatchId,
  Woken,
}
import genesis_prime/platform/store/store.{
  CharacterLoaded, ForSelect, ForWorld, Listed,
}
import genesis_prime/shared/chat/chat_channel
import genesis_prime/shared/chat/chat_tell
import genesis_prime/unit/exchange.{
  type Answer, type Message, type Request, FromMap,
}
import gleam/list
import gleam/option.{None, Some}
import gleam/string
import support/character_support
import support/connection_rule_support as support
import support/game_connection_support
import support/message_support
import tools/owned_test

// ---- chat: the speaker, the reader and the routing ----

/// The lines of local chat a step tells the map, in the order of the step's effects: the
/// unit each names and the line.
fn said_to_the_map(
  taken: ConnectionStep(Request),
) -> List(#(UnitAddress, chat_tell.Said)) {
  list.filter_map(support.effects_of(taken), fn(effect) {
    case effect {
      OwnEffect(step.Tell(
        to: step.Map(..),
        request: connection_exchange.AskGame(exchange.TellMap(told: map_message.FromCharacter(map_message.Say(
          from: unit,
          said:,
        )))),
      )) -> Ok(#(unit, said))
      OwnEffect(_) | Watch(..) | Unwatch(..) | step.Log(..) | step.Stop ->
        Error(Nil)
    }
  })
}

/// A Say line of another player's unit 9, as the map relays it to a viewer.
fn a_said_line() -> chat_tell.Said {
  chat_tell.Said(
    speaker: chat_tell.Speaker(
      realm_id: 1,
      character_id: 7,
      name: "Zed Other",
      faction_id: 167,
      unit_id: 9,
      map: game_connection_support.camp_map(),
      incarnation: game_connection_support.incarnation,
      presence: friendship_presence.Available,
    ),
    line: chat_tell.Line(
      channel_type: chat_channel.Say,
      channel_id: 0,
      text: [0x48, 0x69],
      formats: [],
    ),
  )
}

/// A Say line of another player's unit 9 as a chat tell between characters is never built:
/// the same speaker's zone line, for a test that sends a tell of another kind.
fn a_zone_line() -> chat_tell.Tell {
  let chat_tell.Said(speaker:, line:) = a_said_line()
  chat_tell.ZoneLine(speaker:, top_zone_id: 1, line:)
}

pub fn a_say_line_in_the_world_writes_the_accept_and_tells_the_map_once_test() -> Nil {
  use <- owned_test.run(10_000)
  let state =
    game_connection_support.watched_by(game_connection_support.in_world(), [
      2,
      3,
    ])
  let #(_, taken) =
    game_connection_support.read(
      state,
      game_connection_support.chat_line_message(4, "Hello"),
    )
  assert game_connection_support.written_ids(taken) == [0x01C2]
    as "opcode.0x1c2: the speaker's own line is shown by the accept alone"
  assert game_connection_support.chat_tells(taken) == []
    && game_connection_support.tells_to_players_but_moves(taken) == []
    as "the speaker tells no viewer's connection: the map's relations name the viewers"
  let assert [#(unit, chat_tell.Said(speaker:, line:))] = said_to_the_map(taken)
    as "one tell to the map, which the shell sends with no answer"
  assert unit == game_connection_support.own_address()
    as "the tell names the speaker's unit, the address it entered as, which the map checks against its own"
  assert speaker.name == "Ab Cd" && speaker.character_id == 42
  assert line.channel_type == chat_channel.Say && line.channel_id == 0
  assert support.logs(taken) == [] && !support.stops(taken)
}

// Kept: the order of the unit's tells to the map across two inputs is the host's.
pub fn the_speaker_tells_its_map_its_snapshot_and_its_line_in_the_order_it_took_them_whatever_the_order_of_seen_and_the_line_test() -> Nil {
  use <- owned_test.run(10_000)
  // The line first: the player 2 is no viewer yet, so the map relays it nothing.
  let #(state, line_first) =
    game_connection_support.read(
      game_connection_support.in_world(),
      game_connection_support.chat_line_message(4, "Hello"),
    )
  let #(_, appears) =
    game_connection_support.feed(
      state,
      game_connection_support.sent_by_the_map(SeenBy(
        by: game_connection_support.viewer_address(2),
        unit_id: game_connection_support.viewer_unit_id(2),
        generation: game_connection_support.viewer_sight(2),
      )),
    )
  assert list.length(said_to_the_map(line_first)) == 1
    && game_connection_support.snapshot_items(line_first) == []
    as "the line is told to the map whoever sees the speaker: the map's relation decides"
  assert game_connection_support.tells_to_players_but_moves(appears) == []
    && list.length(game_connection_support.snapshot_items(appears)) == 1
    as "the speaker's connection builds its 0x262 as the map says the player sees it and tells it to the map, not to the viewer"
  // Seen first: the 0x262 is told in the step before the line, by the same sender, so the
  // map takes them in that order and relays them to the viewer in it.
  let #(state, appears) =
    game_connection_support.feed(
      game_connection_support.in_world(),
      game_connection_support.sent_by_the_map(SeenBy(
        by: game_connection_support.viewer_address(2),
        unit_id: game_connection_support.viewer_unit_id(2),
        generation: game_connection_support.viewer_sight(2),
      )),
    )
  let #(_, line) =
    game_connection_support.read(
      state,
      game_connection_support.chat_line_message(4, "Hello"),
    )
  assert list.length(game_connection_support.snapshot_items(appears)) == 1
    && said_to_the_map(appears) == []
    && list.length(said_to_the_map(line)) == 1
    && game_connection_support.tells_to_players_but_moves(line) == []
    as "the snapshot and then the line go to the map, from the one sender, so the viewer is relayed them in that order (test 32)"
}

// Kept: the hold of a send while an ask is out is the host's.

/// A line for the viewer's current stay that arrives while an ask the connection made
/// (the periodic place save) is out is taken when the answer returns the player to the
/// world, and written. The line's stay is the fence either way (`stay_sent`).
pub fn a_line_for_the_viewers_stay_that_arrives_during_the_place_save_is_written_after_it_test() -> Nil {
  use <- owned_test.run(10_000)
  let #(state, saving) =
    game_connection_support.fired_at(
      state: game_connection_support.in_world(),
      timer: connection_state.save_timer,
      ms: 1000,
    )
  assert support.asked(saving) != None
    as "the periodic save asks the store and waits"
  let #(_, answered) =
    game_connection_support.taken_after(
      answered: game_connection_support.answer(
        state:,
        taken: saving,
        outcome: game_connection_support.place_saved(),
      ),
      arrived: [
        fn(state) {
          game_connection_support.feed(
            state,
            game_connection_support.for_unit(
              game_connection_support.own_address(),
              exchange.SentByLine(a_said_line()),
            ),
          )
        },
      ],
    )
  assert game_connection_support.written_ids(answered) == [0x01C8]
    as "the save's answer returns the player to the world, and the line that arrived during it is written"
}

// Kept: that a send for a stay finds no unit in character select is the host's; the zone line's drop is a row of `character_rule_test`.
pub fn a_chat_tell_with_no_player_in_the_world_is_dropped_and_the_connection_goes_on_test() -> Nil {
  use <- owned_test.run(10_000)
  list.each(
    [
      #(
        "a zone line sent as a chat tell",
        OwnEvent(Woken(exchange.SentByChat(a_zone_line()))),
      ),
      #(
        "a Said line sent for the stay",
        game_connection_support.for_unit(
          game_connection_support.own_address(),
          exchange.SentByLine(a_said_line()),
        ),
      ),
    ],
    fn(row) {
      let #(reason, event) = row
      let #(_, taken) =
        game_connection_support.feed(game_connection_support.in_select(), event)
      assert game_connection_support.written_ids(taken) == []
        && support.logs(taken) == []
        && !support.stops(taken)
        as {
          reason
          <> ": a player in character select has no chat, so it is dropped"
        }
    },
  )
}

// Kept: no rule test pins that a refused chat body in the world ends the connection after its place is saved.
pub fn a_format_of_type_12_ends_the_connection_with_nothing_written_test() -> Nil {
  use <- owned_test.run(10_000)
  let body =
    message_support.hex(
      "04 00 00 00 00 00 00 00 00 80 00 1e 40 60 00 80 00 00 00 00 00 00 00 00 00 80 00 00",
    )
  let #(refusing, taken) =
    game_connection_support.read(
      game_connection_support.in_world(),
      game_connection_support.world_message(send_chat_line.message_id, body),
    )
  assert list.any(support.logs(taken), fn(line) { line.level == step.LogError })
    as "0x140085ca0: the client's reader refuses a format of type 12 to 15, so the frame is one the client never writes: an error line says so"
  assert support.writes(taken) == [] as "nothing is written to such a client"
  let #(_, taken) =
    game_connection_support.answer(
      state: refusing,
      taken:,
      outcome: game_connection_support.place_saved(),
    )
  assert support.effects_of(taken) == [step.Stop]
    as "the last good place is saved and the connection ends (CLAUDE.md: bytes the client's reader refuses end the connection)"
}

// Kept: the once-for-each-channel log is a set the host holds; the refusal is `chat_test`'s.
pub fn support_and_instance_are_logged_as_unhandled_once_for_each_channel_on_a_connection_test() -> Nil {
  use <- owned_test.run(10_000)
  let #(state, first) =
    game_connection_support.read(
      game_connection_support.in_world(),
      game_connection_support.chat_line_with(
        type_id: 19,
        text: "Hi",
        message_id: 1,
      ),
    )
  let #(state, second) =
    game_connection_support.read(
      state,
      game_connection_support.chat_line_with(
        type_id: 19,
        text: "Hi",
        message_id: 2,
      ),
    )
  let #(_, instance) =
    game_connection_support.read(
      state,
      game_connection_support.chat_line_with(
        type_id: 32,
        text: "Hi",
        message_id: 3,
      ),
    )
  let warnings = fn(taken) {
    list.filter(support.logs(taken), fn(line) { line.level == step.LogWarning })
  }
  assert list.length(warnings(first)) == 1
    as "the channel is named in a warning (the server's choice)"
  assert warnings(second) == [] as "once for each channel on a connection"
  assert list.length(warnings(instance)) == 1
    as "another channel is another line"
  assert game_connection_support.written_ids(second) == [0x01D3]
    as "each line still gets its one answer"
}

// ---- chat: the zone ----

/// The groups a step joins and leaves, in the order of its effects.
fn group_effects(
  taken: ConnectionStep(Request),
) -> List(step.ConnectionEffect(Request)) {
  list.filter_map(support.effects_of(taken), fn(effect) {
    case effect {
      OwnEffect(step.JoinGroup(address:)) -> Ok(step.JoinGroup(address:))
      OwnEffect(step.LeaveGroup(address:)) -> Ok(step.LeaveGroup(address:))
      OwnEffect(_) | Watch(..) | Unwatch(..) | step.Log(..) | step.Stop ->
        Error(Nil)
    }
  })
}

// Kept: the once-for-each-zone warning is a set the host holds; the rest is `chat_test`'s.
pub fn a_report_of_a_zone_with_no_row_is_no_zone_with_one_warning_for_each_such_zone_and_the_connection_goes_on_test() -> Nil {
  use <- owned_test.run(10_000)
  let #(state, taken) =
    game_connection_support.read(
      game_connection_support.in_world(),
      game_connection_support.terrain_loaded_message(1132),
    )
  assert game_connection_support.written_ids(taken)
    == [0x01DA, 0x01BC, 0x01BC, 0x01BC, 0x01BC]
    && group_effects(taken)
    == [step.LeaveGroup(game_connection_support.zone_group(4961))]
    && !support.stops(taken)
    as "0x140403670: the client accepts a zone with no row (0x1da names no channel then), so the connection goes on: the player is in no zone"
  let warnings = fn(taken) {
    list.filter(support.logs(taken), fn(line) { line.level == step.LogWarning })
  }
  assert list.length(warnings(taken)) == 1
    && support.logs_of(step: taken, level: LogError) == []
    as "one warning names the zone, and no error"
  let #(state, again) =
    game_connection_support.read(
      state,
      game_connection_support.terrain_loaded_message(1132),
    )
  assert warnings(again) == []
    as "the same zone is logged once for each connection"
  let #(_, other) =
    game_connection_support.read(
      state,
      game_connection_support.terrain_loaded_message(1131),
    )
  assert list.length(warnings(other)) == 1
    as "another such zone is another line: WorldZone has no row 1131, as it has none of 1132"
}

// ---- chat: the whisper ----

fn whisper_message(
  target target: String,
  text text: String,
  message_id message_id: Int,
) -> BitArray {
  let assert Ok(body) =
    send_whisper.encode(SendWhisper(
      target_name: bit_stream.utf16_units(target),
      target_realm_name: [],
      text: bit_stream.utf16_units(text),
      formats: [],
      chat_message_id: message_id,
      account: 0,
    ))
  game_connection_support.world_message(send_whisper.message_id, body)
}

fn incoming_whisper(whisper: Int) -> Event(ConnectionEvent(Message, Answer)) {
  OwnEvent(
    Woken(
      exchange.SentByChat(chat_tell.Whisper(
        whisper:,
        speaker: chat_tell.Speaker(
          realm_id: 1,
          character_id: 7,
          name: "Zed Other",
          faction_id: 167,
          unit_id: 9,
          map: game_connection_support.camp_map(),
          incarnation: game_connection_support.incarnation,
          presence: friendship_presence.Available,
        ),
        from: ConnectionId(8),
        line: chat_tell.Line(
          channel_type: chat_channel.Whisper,
          channel_id: 0,
          text: [0x48, 0x69],
          formats: [],
        ),
      )),
    ),
  )
}

fn whisper_watch_effects(
  taken: ConnectionStep(Request),
) -> List(step.Effect(step.ConnectionEffect(Request))) {
  list.filter(support.effects_of(taken), fn(effect) {
    case effect {
      Watch(..) | OwnEffect(step.TellWatched(..)) -> True
      OwnEffect(_) | Unwatch(..) | step.Log(..) | step.Stop -> False
    }
  })
}

// Kept: what the connection takes while it waits to claim again is the host's.
pub fn a_pending_whisper_and_a_whisper_to_the_player_are_taken_while_the_connection_claims_again_after_sessions_ended_test() -> Nil {
  use <- owned_test.run(10_000)
  let #(state, _) =
    game_connection_support.read(
      game_connection_support.in_world(),
      whisper_message(target: "Cd Ef", text: "Hi", message_id: 3),
    )
  let #(state, waiting) =
    game_connection_support.feed(state, WatchEnded(WatchId(1), step.Crashed))
  assert !support.stops(waiting)
    as "Sessions ended: the connection waits to claim again"
  let #(state, taken) =
    game_connection_support.feed(state, WatchEnded(WatchId(101), step.Crashed))
  assert game_connection_support.written_ids(taken) == [0x01D9]
    && !support.stops(taken)
    && support.logs(taken) == []
    as "the finding: the end of a whisper's watch is taken in the wait, the speaker still gets its 0x1d9, and the connection goes on"
  let #(_, taken) = game_connection_support.feed(state, incoming_whisper(5))
  assert game_connection_support.written_ids(taken) == [0x01C8]
    as "a whisper to the player is written while it waits to claim, since its client holds the world"
}

// Kept: the whisper counter and the watch numbers the connection carries across its stays are the host's.
pub fn the_whisper_numbers_count_for_the_connections_life_across_a_camp_and_a_new_entry_test() -> Nil {
  use <- owned_test.run(10_000)
  let #(state, first) =
    game_connection_support.read(
      game_connection_support.in_world(),
      whisper_message(target: "Cd Ef", text: "Hi", message_id: 3),
    )
  let #(state, _) =
    game_connection_support.read(
      state,
      game_connection_support.camp_request_message(True),
    )
  let #(state, taken) =
    game_connection_support.read(
      state,
      game_connection_support.camp_finished_message(),
    )
  let #(state, taken) =
    game_connection_support.answer(
      state:,
      taken:,
      outcome: game_connection_support.place_saved(),
    )
  let #(state, _) =
    game_connection_support.answer(
      state:,
      taken:,
      outcome: step.Answer(FromGame(FromMap(Left))),
    )
  let #(state, taken) =
    game_connection_support.read(state, game_connection_support.select_start())
  let #(state, _) =
    game_connection_support.answer(
      state:,
      taken:,
      outcome: step.Answer(FromStore(ForSelect(Listed([], [])))),
    )
  let #(state, taken) = game_connection_support.playing_from(state, 42)
  let #(state, taken) =
    game_connection_support.answer(
      state:,
      taken:,
      outcome: step.Answer(
        FromStore(
          ForWorld(CharacterLoaded(
            game_connection_support.world_character(),
            character_support.epoch(1),
            None,
            None,
            [],
            [],
            [],
            [],
            limited_action_set.rows(saved: limited_action_set.none()),
            [],
            [],
            collected: [],
            reward_tracks: [],
            bind_point_id: 0,
            account_currencies: [],
            tradeskills: [],
            current_craft: None,
            talent_picks: [],
            hidden_centres: [],
            achievements: [],
            path_missions: [],
            path_rewards: [],
            titles: [],
            materials: [],
            daily_login: store.no_daily_login,
            taxi_nodes: [],
            generic_unlocks: [],
            account_items: [],
            account_entitlements: [],
            own_status: store.no_own_status,
            friendships: [],
            friend_cards: [],
            neighbours: [],
            privacy: residence_privacy_level.Public,
            residence: None,
            decor: [],
            rest_experience: 0,
            path_experience: character_support.no_path_experience,
            unlocked_paths: character_support.only_its_own_path(
              character: game_connection_support.world_character(),
            ),
            path_changed_at: None,
            saved_at_unix_ms: world_entry_support.saved_at_entry(),
            return_place: None,
            copy: None,
          )),
        ),
      ),
    )
  let #(_, joined) =
    game_connection_support.mapped(
      map_state: game_connection_support.map_with_four_players(),
      taken:,
    )
  let #(state, _) =
    game_connection_support.answer(
      state:,
      taken:,
      outcome: step.Answer(FromGame(FromMap(joined))),
    )
  let #(_, second) =
    game_connection_support.read(
      state,
      whisper_message(target: "Cd Ef", text: "Hi", message_id: 3),
    )
  let assert [Watch(watch, _), ..] = whisper_watch_effects(second)
  assert watch == WatchId(102)
    as "the design's finding: a reply to a whisper of the first stay never meets the second stay's first whisper"
  assert list.length(whisper_watch_effects(first)) == 2
}

// ---- the development summon ----
//
// Expected values: the setting, the `!` grammar and the answers' texts are the
// design's choices (a test tool for the play container); the 0x1c2 for
// each 0x1c3 is `opcode.0x1c2`; a system line is `chat.system_line` (ChatChannel
// row 2, flags 8) as a 0x1c8 (`opcode.0x1c8`); the ask is the map's `Summon`
// to the run that took the player, with the settings' deadline, 4000 ms.

/// The connection with the development commands on, after the player said a
/// summon of Commander Durek (Creature2 75048): the map is asked.
fn summoning() -> #(game_connection.State, ConnectionStep(Request)) {
  game_connection_support.read(
    game_connection_support.in_world_with_dev_commands(),
    game_connection_support.chat_line_message(4, "!summon 75048"),
  )
}

// Kept: the ask's deadline is the host's; the line's frames and ask are rows of `character_rows_c1_test`.
pub fn with_the_setting_on_a_summon_line_is_answered_told_to_no_viewer_and_asks_the_map_test() -> Nil {
  use <- owned_test.run(10_000)
  let state =
    game_connection_support.watched_by(
      game_connection_support.in_world_with_dev_commands(),
      [2, 3],
    )
  let #(_, taken) =
    game_connection_support.read(
      state,
      game_connection_support.chat_line_message(4, "!summon 75048"),
    )
  assert game_connection_support.written_ids(taken) == [0x01C2]
    as "opcode.0x1c2: the speaker's own line is answered before the ask"
  assert said_to_the_map(taken) == []
    as "the design: the line is told to no viewer, the map relays nothing of it"
  let assert Some(ask) = support.asked(taken)
  assert ask.request == game_connection_support.summon_asked(75_048, None)
    as "the design: the connection asks the run of the map that took the player to summon Creature2 75048, with its own id"
  assert ask.deadline_ms == support.now_ms + 4000
    as "the settings' ask deadline from the time of the input"
}

// Kept: no rule test pins that a refusal naming a 494-digit level encodes whole in one line.
pub fn a_longest_line_of_digits_gets_a_system_answer_that_encodes_whole_test() -> Nil {
  use <- owned_test.run(10_000)
  // `is_a_line` allows 501 UTF-16 units (`0x140402720`); `!level ` takes 7 and
  // the other 494 are the number the answer repeats.
  let digits = "9" <> string.repeat("0", 493)
  let #(_, taken) =
    game_connection_support.read(
      game_connection_support.in_world_with_dev_commands(),
      game_connection_support.chat_line_message(4, "!level " <> digits),
    )
  let assert [answer] = game_connection_support.system_lines(taken)
    as "one system line answers the refused level"
  assert string.contains(answer, digits)
    as "the answer names all 494 digits of the level and fits the 32,767-unit field"
}

// Kept: the hold of the client's frames while an ask is out is the host's.
pub fn a_line_the_client_sent_while_the_summon_was_asked_is_taken_when_the_answer_comes_test() -> Nil {
  use <- owned_test.run(10_000)
  let #(state, taken) = summoning()
  let #(state, held) =
    game_connection_support.read(
      state,
      game_connection_support.chat_line_message(4, "Hello"),
    )
  assert support.writes(held) == [] && support.asked(held) == None
    as "the client's frames are held while the ask is out"
  let #(_, answered) =
    game_connection_support.answer(
      state:,
      taken:,
      outcome: step.Answer(FromGame(FromMap(Summoned(unit_id: 9)))),
    )
  assert game_connection_support.written_ids(answered) == [0x01C2]
    as "opcode.0x1c2: the held line is taken once the player is back in the world, and answered"
}

// Kept: the save a stop makes while an ask is out is the host's.
pub fn the_server_stopping_during_the_summon_ends_the_connection_as_a_stop_does_test() -> Nil {
  use <- owned_test.run(10_000)
  let #(state, taken) = summoning()
  let #(_, answered) =
    game_connection_support.answer(state:, taken:, outcome: StoppedWaiting)
  assert game_connection_support.system_lines(answered) == []
    as "no line is written to a player the server is stopping for"
  assert game_connection_support.ask_request(answered)
    == game_connection_support.save_asked(
      1,
      game_connection_support.entry_place(),
    )
    as "a stop saves the player in the world, as in any status that holds one"
}

// Kept: the end of a connection on a bug, its save and its 0x036A, is the host's.
pub fn an_answer_that_is_none_a_summon_asked_for_ends_the_connection_as_a_bug_test() -> Nil {
  use <- owned_test.run(10_000)
  list.each(
    [
      step.Answer(FromStore(store.Unavailable)),
      ..game_connection_support.answers_to_other_asks()
    ],
    fn(outcome) {
      let #(state, taken) = summoning()
      let #(state, answered) =
        game_connection_support.answer(state:, taken:, outcome:)
      assert list.length(support.logs_of(step: answered, level: LogError)) == 1
        as "a bug is an error line"
      assert game_connection_support.system_lines(answered) == []
      let #(_, saved) =
        game_connection_support.answer(
          state:,
          taken: answered,
          outcome: game_connection_support.place_saved(),
        )
      assert game_connection_support.disconnect(
          saved,
          game_connection_support.keyed(),
        )
        == LostUserServer
        as "the player's place is saved, then 0x036A reason 8 as for any bug"
    },
  )
}

// Kept: the save at a peer's close during an ask is the host's.
pub fn a_connection_that_ends_while_the_summon_is_asked_still_saves_the_player_test() -> Nil {
  use <- owned_test.run(10_000)
  let #(state, _) = summoning()
  let #(_, taken) =
    game_connection_support.feed(state, OwnEvent(step.PeerClosed))
  assert game_connection_support.ask_request(taken)
    == game_connection_support.save_asked(
      1,
      game_connection_support.entry_place(),
    )
    as "the player is in the world while the creature starts, so its place is saved as in InWorld"
}
// ---- the whole summon: the connection, the map and the creature ----
