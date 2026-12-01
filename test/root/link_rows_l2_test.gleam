//// Rows of the decisions that tests of the combined connection rule in
//// `game_connection_held_map_test` and `game_connection_entry_test` made, each at the pure rule
//// that decides it: the character's rule, taking a kill after the answer of an ask, a quest's
//// deadline timer and its reset timer; the unit's entry, the frames it writes to the client;
//// the client's reader of 0x038C; and the link, in the stages that wait to claim.
//// The shell takes no message during an ask and gives each after its answer
//// (`client_connection_test`, `a_session_that_is_asking_takes_no_item_and_a_session_that_is_not_takes_them_all_test`),
//// so each character row takes the answer and then the message. Expected values come from these
//// places.
//// - A kill of the Beast (Creature2 73464) that completes the one objective of quest 1857
////   (QuestObjective 1961 changed to type 2's data 73464, count 1) is written as the
////   experience, 0x01AC (`opcode.0x1ac`), the objective's progress, 0x0361 (`opcode.0x361`), and
////   the quest's state Achieved, 0x035C (`opcode.0x35c`); the 0x01AC names the killed unit.
//// - Quest 1872 with a time limit of 60,000 ms, taken into the log at 0 ms, is due at 60,000 ms;
////   its timer's firing at 61,000 ms is written as 0x035C {quest 1872, state 4, objective 0}
////   (`opcode.0x35c`, state 4 is Botched) and the quest is saved with the next pull of the report.
//// - The daily reset at 10:00 UTC of Monday 2025-04-28 is 0x0362 with the time 1,745,834,400 and
////   one period (`opcode.0x362`), and the next reset's timer is a day, 86,400,000 ms.
//// - 0xAD is the saved world and position as 32-bit floats, 0.0 in its last two floats
////   (`opcode.0xad`, `opcode.0xad.last_floats`): WorldLocation2 row 51596 is World 3460 at
////   29.1286, -853.8716 and -560.1880, which are 0x41E9075F, 0xC45577C8 and 0xC40C0C08. The
////   client keeps the position as sent and bounds a unit's position to x and z within 32768.0
////   (0x47000000) and y within 2048.0 (0x45000000) (`opcode.0xad.position`, 0x1405b5070), so the
////   box's edge is written and the unit's own place is the one saved.
//// - 0x262 places the unit with a kind 2 position command and turns it with a kind 14 rotation
////   (0x1404586e0, 0x140715350); a place never turned faces 0, 0, 0.
//// - The frames after 0x262: 0x19B names the unit (`opcode.0x19b`), 0x636 gives the player control
////   of it with echo 0 and the reset bit (`vector.opcode.0x636.body`), 0xF1 keeps the client's own
////   interval of 125 ms (`opcode.0xf1.fields`, 0x140c3a004), 0x61 is empty (`opcode.0x61`), and
////   0x6BC holds the stored path 3 with no experience, its own path unlocked and -1.0 days
////   (0xBF800000, GameFormula 2366: a cooldown of 1800 seconds) (`opcode.0x6bc`).
//// - 0x038C is a 5-bit kind then one whole frame: a body with no kind, a kind and no frame, a
////   length cut short, a length longer than the bytes or a byte after the frame is one the client
////   never writes (`opcode.0x38c`, 0x14007e180).
//// - A unit's watch (`WatchId(2)`) ends only while the connection holds a player in the world;
////   an id the link did not open is a bug (`genesis_prime/link/link`).

import bots/game_client
import character/world_entry_support
import genesis_prime/character/character_ask
import genesis_prime/character/character_rule.{type Out, StartsQuestResetTimer}
import genesis_prime/character/message as character_message
import genesis_prime/character/world_entry
import genesis_prime/connection/state as connection_state
import genesis_prime/data/message/client_control_granted.{ClientControlGranted}
import genesis_prime/data/message/client_message
import genesis_prime/data/message/enter_world.{EnterWorld}
import genesis_prime/data/message/experience_gained
import genesis_prime/data/message/movement_rotation.{MovementRotation}
import genesis_prime/data/message/movement_send_interval.{MovementSendInterval}
import genesis_prime/data/message/player_entered_world
import genesis_prime/data/message/player_path.{PlayerPath}
import genesis_prime/data/message/quest_periodic_reset.{QuestPeriodicReset}
import genesis_prime/data/message/start_movement
import genesis_prime/data/message/unit_is_player.{UnitIsPlayer}
import genesis_prime/data/message/unit_position_command.{UnitPositionCommand}
import genesis_prime/data/table/id.{Creature2Id, Faction2Id, Item2Id}
import genesis_prime/data/world/start_place
import genesis_prime/link/link as game_link
import genesis_prime/link/message as link_message
import genesis_prime/map/message as map_message
import genesis_prime/platform/socket/frame.{type Frame}
import genesis_prime/platform/step/step.{
  ConnectionId, LogDebug, LogError, LogWarning, Now,
}
import genesis_prime/platform/store/store.{Character}
import genesis_prime/shared/combat/kill_credit.{Credit}
import genesis_prime/shared/unit/player_unit
import genesis_prime/unit/entry as unit_entry
import genesis_prime/unit/message as unit_message
import genesis_prime/unit/out as unit_out
import genesis_prime/unit/start.{UnitStart}
import genesis_prime/unit/state as unit_state
import gleam/list
import gleam/option.{None, Some}
import shared/item/item_expiry_support
import support/character_rule_driver_support as driver
import support/character_tables
import support/connection_rule_support as support
import support/facts_support
import support/fixture_tables
import support/game_connection_support as connection_support
import support/place_support
import support/planted_table
import support/quest_support
import support/unit_support
import tools/owned_test

/// The frames a step's outs write to the client: those for the link, and those a copy for the
/// unit carries to write first.
fn written(outs: List(Out)) -> List(Frame) {
  list.flat_map(outs, fn(out) {
    case out {
      character_rule.ToLink(link_message.Frames(frames:)) -> frames
      character_rule.ToUnit(unit_message.Copy(before:, ..)) -> before
      _ -> []
    }
  })
}

fn ids(outs: List(Out)) -> List(Int) {
  list.map(written(outs), fn(frame) { frame.message_id })
}

/// A Monday 2025-04-28 10:00:00 UTC FILETIME: a daily reset has passed since the tests'
/// entry on the Thursday before.
const monday_10 = 133_903_080_000_000_000

pub fn held_map_rows_1_test() -> Nil {
  use <- owned_test.run(10_000)
  a_kill_taken_after_the_answer_of_a_buy_counts_once()
  a_quest_deadline_that_has_passed_botches_the_quest_and_saves()
  a_daily_reset_that_has_passed_is_sent_once_and_the_next_timer_started()
}

fn a_kill_taken_after_the_answer_of_a_buy_counts_once() -> Nil {
  use tables <- fixture_tables.changed(table: "QuestObjective", id: 1961, with: [
    #("type", planted_table.Integer(2)),
    #("data", planted_table.Integer(73_464)),
    #("count", planted_table.Integer(1)),
  ])
  let #(entered, rules) =
    driver.a_player_in(tables:, level: 1, quests: [
      quest_support.accepted(quest_id: 1857, progress: [0]),
    ])
  let made =
    item_expiry_support.held(
      guid: 900,
      item2: 14_838,
      location: 1,
      bag_index: 0,
      count: 1,
      expires_at_unix_ms: None,
    )
  let #(asked, _) =
    driver.steps(state: entered.character, rules:, messages: [
      character_message.ItemsGiven(
        facts: facts_support.none(),
        item2_id: Item2Id(14_838),
        count: 1,
        logged_as: "a buy",
      ),
    ])
  assert asked.asking != None as "the buy is out"
  let #(answered, _) =
    driver.steps(state: asked, rules:, messages: [
      character_message.Answered(
        outcome: character_ask.Answered(
          answer: store.ForItems(store.Bought(amount: 0, made: [made])),
        ),
      ),
    ])
  assert answered.asking == None as "the answer ends the ask"
  let #(_, outs) =
    driver.steps(state: answered, rules:, messages: [
      character_message.Event(
        from: entered.unit.address,
        facts: facts_support.none(),
        event: character_message.Killed(credit: Credit(
          unit_id: 7,
          creature_id: Creature2Id(73_464),
          faction_id: Faction2Id(0),
          level: 1,
        )),
      ),
    ])
  assert ids(outs) == [0x01AC, 0x0361, 0x035C]
    as "the kill taken after the buy's answer: the experience, then objective 0 of quest 1857 at 1 of 1 and the quest Achieved"
  let assert [gained, ..] =
    list.filter(written(outs), fn(frame) { frame.message_id == 0x01AC })
  let assert Ok(gained) = experience_gained.decode(gained.body)
    as "the 0x1ac decodes"
  assert gained.source_unit_id == 7
    as "one experience, for the unit that was killed"
}

fn a_quest_deadline_that_has_passed_botches_the_quest_and_saves() -> Nil {
  use tables <- quest_support.with_time_limits(limits: [#(1872, 60_000)])
  let #(entered, rules) =
    driver.a_player_in(tables:, level: 1, quests: [
      quest_support.timed(1872, progress: [], quest_ms_left: 0),
    ])
  let #(_, outs) =
    character_rule.step(
      state: entered.character,
      rules:,
      now: Now(
        monotonic_ms: 61_000,
        filetime: world_entry_support.now().filetime,
      ),
      message: character_message.Timer(
        timer: character_message.QuestDeadlineTimer,
      ),
    )
  assert list.map(written(outs), fn(frame) { #(frame.message_id, frame.body) })
    == [#(0x035C, <<0x50, 0x07, 0x02, 0, 0, 0, 0, 0, 0, 0>>)]
    as "quest 1872's time ran out at 61,000 ms: the client is told Botched once"
  assert list.any(outs, fn(out) {
    case out {
      character_rule.ToUnit(unit_message.ReportNow(..)) -> True
      _ -> False
    }
  })
    as "the botch is saved: the unit is asked for its place"
}

fn a_daily_reset_that_has_passed_is_sent_once_and_the_next_timer_started() -> Nil {
  let #(entered, rules) = driver.a_player_with(quests: [])
  let #(_, outs) =
    character_rule.step(
      state: entered.character,
      rules:,
      now: Now(monotonic_ms: 0, filetime: monday_10),
      message: character_message.Timer(timer: character_message.QuestResetTimer),
    )
  let resets =
    written(outs)
    |> list.filter(fn(frame) { frame.message_id == 0x0362 })
    |> list.map(fn(frame) {
      let assert Ok(message) = quest_periodic_reset.decode(frame.body)
        as "0x362 decodes"
      message
    })
  assert resets == [QuestPeriodicReset(reset_time: 1_745_834_400, periods: 1)]
    as "the Monday's daily reset is sent once"
  assert list.contains(outs, StartsQuestResetTimer(after_ms: 86_400_000))
    as "the reset timer starts again for the next day's reset"
}

// ---- entry_rows_1: what the entry writes to the client and how the link takes the client's frames ----

/// The place of WorldLocation2 row 51596 in World 3460.
fn saved_place() -> start_place.Place {
  place_support.at(
    world_id: 3460,
    world_zone_id: 6009,
    x: 29.128599166870117,
    y: -853.87158203125,
    z: -560.18798828125,
  )
}

/// The unit of a Dominion Engineer entering at `place`, begun: the unit and the frames the burst
/// writes.
fn begun_at(
  place place: start_place.Place,
) -> #(unit_state.State, List(Frame)) {
  let #(start, placement) =
    world_entry_support.start_inputs(class_id: 4, level: 1)
  let assert Ok(unit) =
    unit_entry.start(
      start: UnitStart(..start, place:),
      placement:,
      rules: world_entry_support.unit_rules(),
    )
    as "the tables hold the level's rows"
  let #(begun, outs) =
    unit_entry.begin(
      state: unit,
      from: start.character,
      block: [],
      rules: world_entry_support.unit_rules(),
      now: world_entry_support.now(),
    )
  #(begun, unit_out.frames(outs:))
}

fn the_first_frame_of(
  frames frames: List(Frame),
  message_id message_id: Int,
) -> Frame {
  let assert Ok(frame) =
    list.find(frames, fn(frame) { frame.message_id == message_id })
    as "the burst holds the frame"
  frame
}

pub fn entry_rows_1_test() -> Nil {
  use <- owned_test.run(60_000)
  the_0xad_carries_the_saved_world_and_position_bounded_to_the_clients_box()
  the_0x262_places_the_unit_at_the_saved_place_and_a_place_never_turned_faces_0_0_0()
  the_frames_after_the_0x262_hold_the_clients_values()
  the_reader_of_0x038c_refuses_a_body_that_is_not_one_kind_and_one_whole_frame()
  a_watch_that_ends_while_the_link_waits_to_claim_is_a_bug()
  an_unhandled_id_is_a_warning_the_first_time_each_and_a_debug_line_after()
}

fn the_0xad_carries_the_saved_world_and_position_bounded_to_the_clients_box() -> Nil {
  let far =
    place_support.at(
      world_id: 3460,
      world_zone_id: 6009,
      x: 1.0e9,
      y: 5000.0,
      z: -1.0e9,
    )
  list.each(
    [
      #("the saved place", saved_place(), #(0x41E9075F, 0xC45577C8, 0xC40C0C08)),
      #(
        "a place beyond the world's box",
        far,
        #(0x47000000, 0x45000000, 0xC7000000),
      ),
    ],
    fn(row) {
      let #(why, place, bits) = row
      let #(begun, frames) = begun_at(place:)
      assert list.map(frames, fn(frame) { frame.message_id })
        |> list.first
        == Ok(0x00AD)
        as { why <> ": 0xAD is the first frame" }
      let assert Ok(entering) =
        enter_world.decode(the_first_frame_of(frames:, message_id: 0x00AD).body)
      assert entering
        == EnterWorld(
          world_id: 3460,
          position_x: bits.0,
          position_y: bits.1,
          position_z: bits.2,
          unread_5: 0,
          unread_6: 0,
        )
        as { why <> ": the world and the position as floats, 0.0 after them" }
      assert begun.entered_at == place
        as {
          why
          <> ": the unit holds, and the character saves, the place it was given"
        }
    },
  )
  let character =
    Character(
      ..world_entry_support.character(class: 4, faction: 166, level: 1),
      place: Some(far),
    )
  let #(_, loaded) =
    world_entry_support.loaded(
      tables: character_tables.shared(),
      character:,
      items: world_entry_support.novice_items(character:),
    )
  let assert world_entry.Join(effects:, ..) = loaded
    as "the load goes on to the join"
  let asked =
    list.filter_map(effects, fn(effect) {
      case effect {
        world_entry.AskMap(message: map_message.Join(place:, ..), ..) ->
          Ok(place)
        world_entry.AskMap(..)
        | world_entry.AskStore(..)
        | world_entry.Send(..)
        | world_entry.Warn(..) -> Error(Nil)
      }
    })
  assert list.map(asked, fn(place) {
      #(start_place.x(place), start_place.y(place), start_place.z(place))
    })
    == [#(32_768.0, 2048.0, -32_768.0)]
    as "the place the map is asked to join at, which the unit's 0x262 carries, is the box's edge"
}

fn the_0x262_places_the_unit_at_the_saved_place_and_a_place_never_turned_faces_0_0_0() -> Nil {
  let unit =
    player_unit.create(
      unit: unit_support.bare_unit(
        character: world_entry_support.character(
          class: 4,
          faction: 166,
          level: 1,
        ),
        place: saved_place(),
        unit_id: 5,
        body: [],
      ),
      realm_id: 1,
    )
  assert unit.tail.movement_commands
    == [
      start_movement.Position(UnitPositionCommand(
        x: 0x41E9075F,
        y: 0xC45577C8,
        z: 0xC40C0C08,
        blends: 0,
      )),
      start_movement.Rotation(MovementRotation(
        yaw: 0,
        pitch: 0,
        roll: 0,
        blends: 0,
      )),
    ]
    as "0x1404586e0: without a kind 2 the unit stands at 0, 0, 0, so a place never turned still gets a position at its saved place; its facing is 0, 0, 0"
}

fn the_frames_after_the_0x262_hold_the_clients_values() -> Nil {
  let #(frames, entered) = world_entry_support.entering(class_id: 4, level: 1)
  let body_of = fn(message_id) { the_first_frame_of(frames:, message_id:).body }
  assert unit_is_player.decode(body_of(0x019B))
    == Ok(UnitIsPlayer(unit_id: entered.unit_id, unread_2: 0))
    as "opcode.0x19b: the first value is the unit id the map gave, which must be the unit 0x262 created; the second is never read"
  assert client_control_granted.decode(body_of(0x0636))
    == Ok(ClientControlGranted(
      echo_value: 0,
      reset_movement: 1,
      unit_id: entered.unit_id,
    ))
    as "vector.opcode.0x636.body: the value 0, the reset bit 1 and the unit id"
  assert movement_send_interval.decode(body_of(0x00F1))
    == Ok(MovementSendInterval(
      world_difficulty: 0,
      world_prime_level: 0,
      world_flags: 0,
      interval_milliseconds: 125,
    ))
    as "opcode.0xf1.fields: Normal difficulty, prime level 0 and no flags for an open world; the interval 125 ms, the client's own until 0xF1 arrives (opcode.0xf1, 0x140c3a004; below 25 the client raises it to 25)"
  assert player_entered_world.decode(body_of(0x0061))
    == Ok(player_entered_world.PlayerEnteredWorld)
    as "opcode.0x61: the body is empty"
  assert player_path.decode(body_of(0x06BC))
    == Ok(PlayerPath(
      path: 3,
      soldier_experience: 0,
      settler_experience: 0,
      scientist_experience: 0,
      explorer_experience: 0,
      unlocked_paths: 8,
      last_path_change_days: 0xBF800000,
    ))
    as "opcode.0x6bc: the stored path 3 (Explorer); experience 0 on each path, which is path level 1 (PathLevel); only the character's own path unlocked, bit 3 is 8; -1.0 days (0xBF800000), so no path change cooldown is left (GameFormula 2366: 1800 seconds)"
}

fn the_reader_of_0x038c_refuses_a_body_that_is_not_one_kind_and_one_whole_frame() -> Nil {
  let whole = game_client.world_body(kind: 3, message_id: 0x082D, body: <<1>>)
  let assert Ok(_) = client_message.decode(message_id: 0x038C, body: whole)
    as "opcode.0x38c: a kind and one whole frame is read"
  list.each(
    [
      #(<<>>, "no kind byte"),
      #(<<3>>, "a kind and no frame"),
      #(<<3, 8, 0, 0>>, "a length cut short"),
      #(<<3, 20, 0, 0, 0, 0x2D, 0x08, 1>>, "a length of 20 and 3 bytes"),
      #(<<whole:bits, 0>>, "a byte after the frame"),
    ],
    fn(row) {
      let #(body, what) = row
      let assert Error(client_message.Malformed(message_id: 0x038C, ..)) =
        client_message.decode(message_id: 0x038C, body:)
        as { "opcode.0x38c: " <> what <> " is one the client never writes" }
    },
  )
}

fn a_watch_that_ends_while_the_link_waits_to_claim_is_a_bug() -> Nil {
  let stage =
    game_link.WaitingToClaim(
      holder: connection_support.holder(),
      retries: 0,
      resume: game_link.ResumeSelect,
    )
  let state =
    game_link.staged(
      settings: connection_state.link_settings(connection_support.settings()),
      connection: ConnectionId(1),
      cipher: connection_support.keyed(),
      stage:,
    )
  let #(after, outs) =
    game_link.step(
      state,
      Now(monotonic_ms: support.now_ms, filetime: 0),
      game_link.WatchEnded(connection_state.unit_watch),
    )
  assert game_link.stage(after) == stage
    as "a watch the link did not open ending while character select waits to claim leaves the stage"
  assert outs
    == [
      game_link.Log(
        level: LogError,
        text: "a watch the rule did not open ended",
      ),
      game_link.Do(step.Stop),
    ]
    as "is a bug: an error and the end"
}

fn an_unhandled_id_is_a_warning_the_first_time_each_and_a_debug_line_after() -> Nil {
  let state =
    game_link.staged(
      settings: connection_state.link_settings(connection_support.settings()),
      connection: ConnectionId(1),
      cipher: connection_support.keyed(),
      stage: game_link.Playing(connection_support.holder()),
    )
  let now = Now(monotonic_ms: support.now_ms, filetime: 0)
  let #(state, first) = game_link.step(state, now, game_link.NotTaken(0x082D))
  assert first == [game_link.Unhandled(0x082D, LogWarning)]
    as "the first 0x82d of the connection is logged as unhandled, as a warning"
  let #(state, again) = game_link.step(state, now, game_link.NotTaken(0x082D))
  assert again == [game_link.Unhandled(0x082D, LogDebug)]
    as "a repeat of an id already logged is a debug line, since the client sends some messages again and again"
  let #(_, other) = game_link.step(state, now, game_link.NotTaken(0x0123))
  assert other == [game_link.Unhandled(0x0123, LogWarning)]
    as "another id is its first: a warning"
}
