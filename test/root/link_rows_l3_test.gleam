//// Rows of the decisions that tests of the combined connection rule in
//// `game_connection_login_test` and `game_connection_select_test` made, each at the layer
//// that decides it: the shared frame opening (`client_connection.open`), the shared inputs
//// (`client_connection.hear`), the frame loop (`client_connection.settle`), the link
//// (`genesis_prime/link/link`), character select and the world entry. Expected values come
//// from these places.
//// - The client's network layer: a ping gets a bare pong with its number, a ping of 20 or
////   more is no message the client sends (opcode.0x0, opcode.0x1), and the wrapper 0x0244
////   holds one whole inner frame (ParseWrappedMessage 0x140331620) under the cipher the
////   connection holds (vector.0x14003827c.session_fold).
//// - The server ends a connection it cannot tell nothing to: a stop before the client's
////   first message writes nothing, and a socket the peer closed is no failure
////   (`client_connection.hear`).
//// - 0x0117: the server's time, one entry per character as the client's list shows it, the
////   realm's id, `max_characters`, and 0 in the fields the client never reads or no feature
////   gives (opcode.0x117, 0x14007f720, opcode.0x117.character_unread, 0x140027380).
//// - The client's own readers refuse a body of another shape than a message has (opcode.0x25c
////   carries one whole 0x025B, opcode.0x7dd, opcode.0x352 and opcode.0x786 are 64 bits, the
////   last with a wide text), and the connection ends with 0x036A's reason 8 for every store ask
////   that gets no answer (0x1400168a0, lua.Character.OnCharacterList).
//// - A play of a character the account does not have, or that has no saved place, is refused
////   (opcode.0xad needs a World row; opcode.0x162); CharacterCreation row 539 is a Level50 row
////   that costs currency the account lacks (lua.Character.OnCreateCharacterFailed: 4).

import bots/frame_reader
import bots/game_client
import character/world_entry_support
import genesis_prime/character/ability/limited_action_set
import genesis_prime/character/world_entry
import genesis_prime/connection/intent
import genesis_prime/connection/state as connection_state
import genesis_prime/data/message/character_list
import genesis_prime/data/message/character_list_entry.{CharacterListEntry}
import genesis_prime/data/message/create_character.{CreateCharacter}
import genesis_prime/data/message/create_result
import genesis_prime/data/message/delete_character
import genesis_prime/data/message/disconnect_reason.{LostUserServer}
import genesis_prime/data/message/play_character.{PlayCharacter}
import genesis_prime/data/message/rename_character
import genesis_prime/data/message/residence_privacy_level
import genesis_prime/link/character_select
import genesis_prime/link/intent/reader as intent_reader
import genesis_prime/link/link.{
  type Out, type Stage, AskAnswered, ClientSent, Do, InCharacterSelect,
  Log as LinkLog,
} as game_link
import genesis_prime/platform/client_connection.{
  type Opened, Broken, Inside, Settled,
}
import genesis_prime/platform/hand_off.{type Holder}
import genesis_prime/platform/socket/cipher.{type Cipher}
import genesis_prime/platform/socket/encrypted_frame.{GameWrapper}
import genesis_prime/platform/socket/exchange.{
  AskStore, Continue, Done, FromStore,
}
import genesis_prime/platform/socket/frame.{type Frame, Frame}
import genesis_prime/platform/step/step.{
  Effects, EffectsThenAsk, EndedBeforeAnswer, LogError, LogLine, LogWarning,
  NoAnswerInTime, NotRunning, OwnEffect, OwnEvent, Stop, StoppedWaiting,
  Stopping, Write,
}
import genesis_prime/platform/store/store.{
  AccountId, ForSelect, ListCharacters, Listed, Select, Unavailable,
}
import gleam/list
import gleam/option.{None}
import gleam/string
import platform/client_connection_test
import root/link_rule_test
import support/character_support
import support/character_tables
import support/connection_rule_support as support
import support/game_connection_support as connection_support
import tools/owned_test

type Opening =
  Opened(Nil, Nil)

fn opened(frame frame: Frame, cipher cipher: Cipher) -> Opening {
  client_connection.open(
    session: Nil,
    about: step.no_one,
    server: "game",
    frame:,
    cipher:,
  )
}

// ---- 1. the frames every connection opens ----

pub fn login_rows_1_test() -> Nil {
  use <- owned_test.run(10_000)
  let keyed = connection_support.keyed()
  let base = connection_support.base()
  // 0x07E0 as the client sends it before the session key: under the base key.
  let under_the_base_key = {
    let assert Ok(#([outer], <<>>)) =
      frame_reader.decode(game_client.client_bytes(
        message_id: 0x07E0,
        body: <<>>,
        cipher: base,
      ))
      as "one whole wrapper"
    outer
  }
  let rows = [
    // #(name, frame, cipher, opened)
    #(
      "a ping gets a bare pong with its number, whatever the cipher",
      Frame(0x0000, <<9>>),
      keyed,
      Settled(Continue(Nil, [OwnEffect(Write(<<7, 0, 0, 0, 1, 0, 9>>))])),
    ),
    #(
      "a ping of 20 is no message the client sends",
      Frame(0x0000, <<20>>),
      keyed,
      Broken(text: "a network message 0x0000 does not decode"),
    ),
    #(
      "a wrapper whose inner length does not account for its body",
      Frame(0x0244, <<100, 0, 0, 0, 1, 2, 3>>),
      keyed,
      Broken(
        text: "the wrapped frame is no frame: "
        <> frame.describe(frame.LengthDisagrees(100, 7)),
      ),
    ),
    #(
      "a message of a wrapper under the cipher the connection holds",
      under_the_base_key,
      base,
      Inside(inner: Frame(0x07E0, <<>>)),
    ),
  ]
  list.each(rows, fn(row) {
    let #(name, frame, cipher, expected) = row
    assert opened(frame:, cipher:) == expected as name
  })
  // After 0x058F the client sends nothing under the base key: bytes opened under the session
  // key are not 0x07E0.
  assert opened(frame: under_the_base_key, cipher: keyed)
    != Inside(inner: Frame(0x07E0, <<>>))
    as "vector.0x14003827c.session_fold: a message under the base key, opened under the session key, is not the message the client sent"
}

// ---- 2. the list ----

fn at(stage: Stage) -> game_link.State {
  game_link.staged(
    settings: connection_state.link_settings(connection_support.settings()),
    connection: step.ConnectionId(1),
    cipher: connection_support.keyed(),
    stage:,
  )
}

fn now() -> step.Now {
  step.Now(monotonic_ms: support.now_ms, filetime: connection_support.filetime)
}

/// The frames an output list writes, as the client reads them under the session key.
fn written(outs: List(Out)) -> List(Frame) {
  list.flat_map(outs, fn(out) {
    case out {
      Do(OwnEffect(Write(bytes:))) -> {
        let assert Ok(#(frames, <<>>)) = frame_reader.decode(bytes)
          as "the link writes whole frames"
        list.map(frames, game_client.in_the_game_wrapper(
          _,
          connection_support.keyed(),
        ))
      }
      _ -> []
    }
  })
}

/// The list the store's rows become, as the link writes it with character select waiting.
fn list_written(characters: List(store.Character)) -> List(Frame) {
  let #(_, outs) =
    game_link.step(
      at(link_rule_test.in_select_waiting()),
      now(),
      AskAnswered(
        step.Answer(
          FromStore(
            ForSelect(
              Listed(
                characters: character_support.unequipped(characters),
                account_currencies: [],
              ),
            ),
          ),
        ),
      ),
    )
  written(outs)
}

pub fn login_rows_2_test() -> Nil {
  use <- owned_test.run(10_000)
  // No characters: the realm's id and the character limit are the settings', the creation
  // lists are empty so the client offers the rows its enabled column sets, and every field no
  // feature gives is 0.
  let assert [
    Frame(message_id: 0x097F, ..),
    Frame(message_id: 0x0968, ..),
    Frame(message_id: 0x0966, ..),
    Frame(message_id: 0x0036, ..),
    Frame(message_id: 0x0117, body:),
  ] = list_written([])
    as "opcode.0x97f, opcode.0x968, opcode.0x966, opcode.0x36 and opcode.0x117 under the session key"
  assert character_list.decode(body)
    == Ok(character_list.CharacterList(
      server_time: connection_support.filetime,
      characters: [],
      enabled_creation_ids: [],
      disabled_creation_ids: [],
      realm_id: 5,
      in_world_realm_id: 0,
      in_world_character_id: 0,
      in_world_logoff_ms: 0,
      reservations: 0,
      max_characters: 9,
      unread_11: 0,
      faction_restriction: 0,
      free_level_50_available: 0,
    ))
    as "opcode.0x117: the input's system time as the server's time, no characters, the settings' realm id and max_characters, the creation id lists empty (0x140021bb0), and 0 in every field no feature gives"
  // Two characters: each field of an entry is its row's.
  let first = connection_support.character(id: 42, name: "Ab", seed: 3)
  let second = connection_support.character(id: 9, name: "Zéd Qu", seed: 8)
  let assert [_, _, _, _, Frame(message_id: 0x0117, body:)] =
    list_written([first, second])
  let assert Ok(sent) = character_list.decode(body)
  assert sent.characters
    == [
      CharacterListEntry(
        character_id: 42,
        name: "Ab",
        gender: 3,
        race_id: 4,
        class_id: 4,
        faction_id: 165,
        level: 13,
        body_visuals: [],
        worn_visuals: [],
        world_id: 1003,
        world_zone_id: 2003,
        unread_12: 0,
        position_x: 0x3FC00000,
        position_y: 0x40200000,
        position_z: 0x40600000,
        unread_16: 0,
        unread_17: 0,
        path: 3,
        disabled: 0,
        requires_rename: 0,
        costume_slot_mask: 0,
        costume_item_ids: [],
        costume_dyes: [],
        bone_values: [],
        last_logged_out_days: 0,
      ),
      CharacterListEntry(
        character_id: 9,
        name: "Zéd Qu",
        gender: 2,
        race_id: 9,
        class_id: 9,
        faction_id: 166,
        level: 18,
        body_visuals: [],
        worn_visuals: [],
        world_id: 1008,
        world_zone_id: 2008,
        unread_12: 0,
        position_x: 0x3FC00000,
        position_y: 0x40200000,
        position_z: 0x40600000,
        unread_16: 0,
        unread_17: 0,
        path: 0,
        disabled: 0,
        requires_rename: 0,
        costume_slot_mask: 0,
        costume_item_ids: [],
        costume_dyes: [],
        bone_values: [],
        last_logged_out_days: 0,
      ),
    ]
    as "0x14007f720 and the rows: each field of the entry is the row's, in the order given; the three unread fields 0 (opcode.0x117.character_unread); not disabled, no rename; no costume, since the characters have no look and no CharacterCustomization row has their gender (0x140027380); no bones; 0 days since logout; floats 1.5, 2.5 and 3.5 as the bits 0x3FC00000, 0x40200000 and 0x40600000"
  assert sent.server_time == connection_support.filetime && sent.realm_id == 5
}

// ---- 3. a second 0x07E0 ----

pub fn login_rows_3_test() -> Nil {
  use <- owned_test.run(10_000)
  // The list was sent, so character select is at rest again.
  let #(sent, _) =
    game_link.step(
      at(link_rule_test.in_select_waiting()),
      now(),
      AskAnswered(
        step.Answer(
          FromStore(ForSelect(Listed(characters: [], account_currencies: []))),
        ),
      ),
    )
  let #(asking, outs) =
    game_link.step(sent, now(), ClientSent(Frame(0x07E0, <<>>)))
  assert outs == [game_link.Ask(AskStore(Select(ListCharacters(AccountId(7)))))]
    as "the client asked for its list again, so the store is asked again"
  assert game_link.asking(asking)
    as "and the client's next frame waits for the new list"
  let eve = connection_support.character(id: 5, name: "Eve", seed: 1)
  let #(_, outs) =
    game_link.step(
      asking,
      now(),
      AskAnswered(
        step.Answer(
          FromStore(
            ForSelect(
              Listed(
                characters: character_support.unequipped([eve]),
                account_currencies: [],
              ),
            ),
          ),
        ),
      ),
    )
  let assert [_, _, _, _, Frame(message_id: 0x0117, body:)] = written(outs)
  let assert Ok(list) = character_list.decode(body)
  assert list.map(list.characters, fn(entry) { entry.name }) == ["Eve"]
    as "the new list holds what the store gave this time"
}

// ---- 4. the inputs every connection takes alike ----

pub fn login_rows_4_test() -> Nil {
  use <- owned_test.run(10_000)
  let to_tell = [OwnEffect(Write(<<1, 2, 3>>))]
  let socket_failed = fn(failure) {
    Effects([
      step.Log(LogLine(
        level: LogWarning,
        text: "the socket failed (" <> failure <> ")",
        about: step.no_one,
      )),
      Stop,
    ])
  }
  let rows = [
    // #(name, event, expected)
    #(
      "the server stopping tells the client first, when the rule has one to tell",
      Stopping(deadline_ms: 9000),
      Effects(list.append(to_tell, [Stop])),
    ),
    #(
      "the peer closed: nothing to tell it, nothing to log",
      OwnEvent(step.PeerClosed),
      Effects([Stop]),
    ),
    #(
      "a read of a socket already closed is a close",
      OwnEvent(step.ReadFailed(failure: step.Closed)),
      Effects([Stop]),
    ),
    #(
      "a write to a socket already closed is a close",
      OwnEvent(step.WriteFailed(failure: step.Closed)),
      Effects([Stop]),
    ),
    #(
      "a read that failed otherwise is warned about",
      OwnEvent(
        step.ReadFailed(failure: step.OtherSocketFailure(reason: "broken")),
      ),
      socket_failed("broken"),
    ),
    #(
      "a write that failed otherwise is warned about",
      OwnEvent(
        step.WriteFailed(failure: step.OtherSocketFailure(reason: "broken")),
      ),
      socket_failed("broken"),
    ),
  ]
  list.each(rows, fn(row) {
    let #(name, event, expected) = row
    let assert client_connection.Otherwise(step: taken) =
      client_connection.hear(event, about: step.no_one, stopping: fn() {
        to_tell
      })
      as name
    assert taken == expected as name
  })
  // Before the client's first message there is nobody to tell: the rule gives no notice.
  let assert client_connection.Otherwise(step: taken) =
    client_connection.hear(
      Stopping(deadline_ms: 9000),
      about: step.no_one,
      stopping: fn() { [] },
    )
  assert taken == Effects([Stop])
    as "a stop with no notice to write writes nothing"
}

// ---- 5. the frames after an ask ----

pub fn login_rows_5_test() -> Nil {
  use <- owned_test.run(10_000)
  // The answer's own effects leave first, then the frames that waited are taken in the order
  // they came, up to the next that asks; the frames after it stay unread. An item 1 goes on
  // after two lines, a 2 asks after one, a 3 ends the connection.
  let #(_, taken) =
    client_connection.settle(
      handled: Continue(<<1, 2, 1>>, [client_connection_test.a_line("answer")]),
      flow: client_connection_test.byte_flow(),
      carried: [],
    )
  assert taken
    == EffectsThenAsk(
      [
        client_connection_test.a_line("answer"),
        client_connection_test.a_line("first"),
        client_connection_test.a_line("second"),
        client_connection_test.a_line("own"),
      ],
      client_connection_test.an_ask(),
    )
    as "settle: the answer's effects, the waiting frames in order, the ask last; the frame after the ask is not taken"
  // An answer that ends the connection takes no frame after it.
  let #(_, taken) =
    client_connection.settle(
      handled: Done(<<1, 1>>, [client_connection_test.a_line("answer"), Stop]),
      flow: client_connection_test.byte_flow(),
      carried: [],
    )
  assert taken == Effects([client_connection_test.a_line("answer"), Stop])
    as "settle: an end takes no waiting frame"
}

// ---- 6. what character select's reader refuses ----

fn selecting() -> Stage {
  InCharacterSelect(
    holder: connection_support.holder(),
    select: character_select.new(),
  )
}

fn notice(reason: disconnect_reason.DisconnectReason) -> Out {
  Do(
    OwnEffect(
      Write(encrypted_frame.must_wrap(
        GameWrapper,
        game_link.notice_frame(reason:),
        connection_support.keyed(),
      )),
    ),
  )
}

/// The end of a connection told the server failed: the log line, 0x036A, the stop.
fn told(level level: step.LogLevel, text text: String) -> List(Out) {
  [LinkLog(level:, text:), notice(LostUserServer), Do(Stop)]
}

pub fn select_rows_1_test() -> Nil {
  use <- owned_test.run(10_000)
  let assert Ok(other_than_0x025b) = frame.encode(0x07DD, <<0:64>>)
  let assert Ok(cut_0x025b) = frame.encode(0x025B, <<1, 2>>)
  let rows = [
    // #(name, frame)
    #("0x025C whose carried bytes are no frame", Frame(0x025C, <<1, 2, 3>>)),
    #(
      "0x025C carrying another message than 0x025B",
      Frame(0x025C, other_than_0x025b),
    ),
    #("0x025C carrying a 0x025B cut short", Frame(0x025C, cut_0x025b)),
    #("0x07DD cut short", Frame(0x07DD, <<1, 2>>)),
    #("0x0352 cut short", Frame(0x0352, <<1, 2>>)),
    #("0x0786 cut short", Frame(0x0786, <<1, 2>>)),
  ]
  list.each(rows, fn(row) {
    let #(name, frame) = row
    let assert Error(refusal) =
      intent.for_link(message_id: frame.message_id, body: frame.body)
      as { name <> ": the client's reader refuses it" }
    let #(state, outs) =
      game_link.step(at(selecting()), now(), ClientSent(frame))
    assert game_link.stage(state) == selecting() as name
    assert outs
      == [
        LinkLog(level: LogError, text: intent_reader.describe(refusal:)),
        Do(Stop),
      ]
      as {
        name <> ": the connection ends with the reason logged and nothing asked"
      }
  })
}

// ---- 7. the store's ask that gets no answer, or the wrong one ----

fn creating(name: String) -> character_select.State {
  character_select.create_requested(
    account_id: AccountId(7),
    request: connection_support.a_create_request(name),
    tables: connection_support.settings().tables,
    character_slots: 3,
    starting_credits: connection_support.settings().numbers.starting_credits,
    now: now(),
  ).0
}

pub fn select_rows_2_test() -> Nil {
  use <- owned_test.run(10_000)
  let holder: Holder = connection_support.holder()
  let asks = [
    #("the list", character_select.started(account_id: AccountId(7)).0),
    #("a create", creating("Ab Cd")),
    #(
      "a delete",
      character_select.delete_requested(
        account_id: AccountId(7),
        request: delete_request(11),
      ).0,
    ),
    #(
      "a rename",
      character_select.rename_requested(
        account_id: AccountId(7),
        request: rename_request(11, "Ab Cd"),
      ).0,
    ),
  ]
  let outcomes = [
    // #(outcome, outs)
    #(
      step.Answer(FromStore(Unavailable)),
      told(level: LogWarning, text: "the store is unavailable"),
    ),
    #(
      NoAnswerInTime,
      told(level: LogWarning, text: "the store gave no answer in time"),
    ),
    #(NotRunning, told(level: LogWarning, text: "the store was not running")),
    #(
      EndedBeforeAnswer,
      told(level: LogWarning, text: "the store ended before it answered"),
    ),
    #(StoppedWaiting, [notice(LostUserServer), Do(Stop)]),
  ]
  list.each(asks, fn(ask) {
    let #(which, select) = ask
    let stage = InCharacterSelect(holder:, select:)
    list.each(outcomes, fn(outcome) {
      let #(answer, outs) = outcome
      let #(state, taken) =
        game_link.step(at(stage), now(), AskAnswered(answer))
      assert taken == outs
        as {
          which
          <> " asked, "
          <> string.inspect(answer)
          <> ": the client is told reason 8"
        }
      assert game_link.stage(state) == stage
    })
  })
}

fn delete_request(character_id: Int) -> delete_character.DeleteCharacter {
  delete_character.DeleteCharacter(character_id:)
}

fn rename_request(
  character_id: Int,
  name: String,
) -> rename_character.RenameCharacter {
  rename_character.RenameCharacter(character_id:, name:)
}

// ---- 8. a play or a create the client would not send ----

pub fn select_rows_3_test() -> Nil {
  use <- owned_test.run(10_000)
  let tables = character_tables.shared()
  let #(loading, _) =
    world_entry.take(
      account_id: AccountId(7),
      request: PlayCharacter(character_id: 11),
      now_unix_ms: support.unix_ms_of_filetime(connection_support.filetime),
    )
  assert world_entry_support.answered(
      state: loading,
      answer: store.NotTheAccounts,
      tables:,
    )
    == Ok(world_entry.Refused(
      character_id: 11,
      warning: "a play of character 11, which the account does not have",
    ))
    as "a character the account does not have is refused, and the map is not asked"
  let no_place =
    store.Character(..connection_support.world_character(), place: None)
  let #(loading, _) =
    world_entry.take(
      account_id: AccountId(7),
      request: PlayCharacter(character_id: 42),
      now_unix_ms: support.unix_ms_of_filetime(connection_support.filetime),
    )
  assert world_entry_support.answered(
      state: loading,
      answer: store.CharacterLoaded(
        character: no_place,
        session_epoch: character_support.epoch(1),
        saved_health: None,
        saved_experience: None,
        items: [],
        unset: [],
        currencies: [],
        reputations: [],
        quests: [],
        action_sets: limited_action_set.rows(saved: limited_action_set.none()),
        schematics: [],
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
        unlocked_paths: character_support.only_its_own_path(character: no_place),
        path_changed_at: None,
        saved_at_unix_ms: world_entry_support.saved_at_entry(),
        materials: [],
        return_place: None,
        copy: None,
      ),
      tables:,
    )
    == Ok(world_entry.Refused(
      character_id: 42,
      warning: "a play of character 42, which has no saved place",
    ))
    as "the world 0 a character made before create wrote its start place has no World row, which 0xAD needs (opcode.0xad)"
  // A create the client would not send: CharacterCreation row 539 costs currency the
  // account lacks.
  let #(state, effects) =
    character_select.create_requested(
      account_id: AccountId(7),
      request: CreateCharacter(
        ..connection_support.a_create_request("Ab Cd"),
        creation_id: 539,
      ),
      tables:,
      character_slots: 3,
      starting_credits: 1000,
      now: now(),
    )
  assert !character_select.waiting(state) as "nothing is stored"
  let assert [character_select.Warn(text:), character_select.Send(frame:)] =
    effects
    as "the refusal is one 0x00DC and one warning, and nothing is asked"
  assert character_support.create_result_in([frame]).result
    == create_result.CreateFailed
    as "lua.Character.OnCreateCharacterFailed: 4 is 'due to an error'"
  assert text
    == "creation row 539 costs account currency the account does not hold"
    as "the warning names the creation row and why it is refused"
}
