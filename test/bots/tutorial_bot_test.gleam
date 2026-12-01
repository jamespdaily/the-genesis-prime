//// The tutorial bot's choice of the unit to strike (`tutorial_bot.nearest`) over what it
//// has heard (`tutorial_bot.hear`). Expected values come from these places.
//// - A creature's 0x262 is the client's vector of a Virtual Battle Beast
////   (`opcode.0x262.creature`): Creature2 73464 at (-131.5, -875.25, 333.5), its unit id
////   in the first 32 bits. The second unit is the same bytes under another id.
//// - 0x88c marks a unit dead (`opcode.0x88c`: the unit id, then the dead bit); the server
////   writes it for a unit killed by a strike that is no part of the fight that reads it.
//// - The quest counts each unit of its creature that dies while it is open, whichever
////   press killed it: the count the bot keeps is the units marked dead since its slay
////   began.
//// - A dead unit is never struck: a press at it selects no unit, so its go is empty.
//// - The script is the Exile Medic's: the entry grants Quest2 10513 (the Exile's first
////   quest; 10521 is the Dominion's, `tutorial_quest` and Quest2 `questPlayerFactionEnum`),
////   and its fights press the ability in bag slot 2, Paralytic Surge, Spell4 42352 of
////   Spell4Base 26543 (an item at location 4 is an ability: `opcode.0x111.ability_bag`).
//// - A press the server refuses is answered with a 0x7fc that names the client's cast id
////   (`opcode.0x7fc`); a bot's read that finds nothing is no answer.

import bots/bot_measure
import bots/game_client.{type Game}
import bots/login_client
import bots/socket_read
import bots/tutorial_bot.{Units}
import genesis_prime/data/message/cast_result
import genesis_prime/data/message/chat_channel_joined.{ChatChannelJoined}
import genesis_prime/data/message/client_control_granted.{ClientControlGranted}
import genesis_prime/data/message/float32
import genesis_prime/data/message/relayed_movement
import genesis_prime/data/message/spell_cast_refused.{SpellCastRefused}
import genesis_prime/data/message/unit_death_state.{UnitDeathState}
import genesis_prime/data/message/unit_movement.{UnitMovement}
import genesis_prime/data/message/unit_position_command.{UnitPositionCommand}
import genesis_prime/platform/socket/encrypted_frame.{GameWrapper}
import genesis_prime/platform/socket/frame.{type Frame, Frame}
import gleam/dict
import gleam/erlang/process
import gleam/list
import gleam/option.{type Option, None, Some}
import gleam/set.{type Set}
import gleam/string
import root/ask_support
import support/frame_peer
import support/loadout_support
import support/message_support
import tools/owned_test

const battle_beast = 73_464

const beast_at = #(-131.5, -875.25, 333.5)

const beast_vector =
  "01 10 00 00 00 be 47 00 00 02 40 03 00 00 a0 08 00 00 00 00 00 00 00 10 02 00 70 60 18 00 5a 8b 18 00 d8 74 88 03 00 00 fe 01 00 00 00 00 00 00 00 00 00 00 00 00 00 00 10 5a 84 16 00 00 00 00 00 00 00 00 00 00 00 00 08 00 00 00 00 00 00 00 00 00 08 00 00 00 00 00 00 00 a0 f8 0c 00 00"

fn created_beast(unit_id unit_id: Int) -> Frame {
  let assert <<_:size(32), rest:bits>> = message_support.hex(beast_vector)
    as "the vector starts with the unit id"
  Frame(message_id: 0x0262, body: <<unit_id:size(32)-little, rest:bits>>)
}

fn death(unit_id unit_id: Int, dead dead: Int) -> Frame {
  let assert Ok(body) =
    unit_death_state.encode(UnitDeathState(
      unit_id:,
      dead:,
      unread_3: 0,
      health: 0,
    ))
    as "0x88c encodes"
  Frame(message_id: 0x088C, body:)
}

fn heard(frames: List(Frame)) -> tutorial_bot.Units {
  tutorial_bot.hear(
    units: Units(
      creatures: dict.new(),
      others: dict.new(),
      spent: set.new(),
      dead: set.new(),
    ),
    frames:,
  )
}

pub fn a_creature_whose_death_news_came_in_an_earlier_read_is_not_chosen_test() -> Nil {
  use <- owned_test.run(5000)
  let units =
    heard([created_beast(unit_id: 0x1001), created_beast(unit_id: 0x1002)])
  assert tutorial_bot.nearest(units:, from: beast_at, creatures: [battle_beast])
    == Ok(#(0x1001, beast_at))
    as "both stand at the vector's place, so the lower id is the nearest"
  // The collateral kill of an earlier press: its 0x88c is read after that fight closed,
  // among the frames of some other wait.
  let units =
    tutorial_bot.hear(units:, frames: [death(unit_id: 0x1001, dead: 1)])
  assert tutorial_bot.nearest(units:, from: beast_at, creatures: [battle_beast])
    == Ok(#(0x1002, beast_at))
    as "a dead unit is skipped for the next"
}

pub fn a_unit_marked_alive_is_not_a_death_test() -> Nil {
  use <- owned_test.run(5000)
  let units =
    heard([created_beast(unit_id: 0x1001), death(unit_id: 0x1001, dead: 0)])
  assert tutorial_bot.nearest(units:, from: beast_at, creatures: [battle_beast])
    == Ok(#(0x1001, beast_at))
    as "a 0x88c with the dead bit clear marks the unit alive"
}

pub fn a_wanted_death_heard_outside_the_slays_own_reads_counts_toward_its_kills_test() -> Nil {
  use <- owned_test.run(5000)
  let units =
    heard([
      created_beast(unit_id: 0x1001),
      created_beast(unit_id: 0x1002),
      created_beast(unit_id: 0x1003),
    ])
  let before = units.dead
  let units =
    tutorial_bot.hear(units:, frames: [death(unit_id: 0x1001, dead: 1)])
  assert tutorial_bot.kills_since(units:, creatures: [battle_beast], before:)
    == 1
    as "a collateral kill heard between two presses is a kill"
  assert tutorial_bot.kills_since(
      units:,
      creatures: [battle_beast + 1],
      before:,
    )
    == 0
    as "a death of another creature is none"
  let before = units.dead
  let units =
    tutorial_bot.hear(units:, frames: [death(unit_id: 0x1002, dead: 1)])
  assert tutorial_bot.kills_since(units:, creatures: [battle_beast], before:)
    == 1
    as "a death from before the slay began is not counted again"
}

/// The unit of the character of the client's vector `vector.opcode.0x262.roxo_alive`
/// (`character_message_vector_test`), which the bot places itself by.
const player_vector =
  "0100000054000000000000004000e02105f0068007f006000230054007f006d006000730074007f006e006500630020000000000000000000000000000000001800800000000000010c44cfb639168913c70dfdffd908003000084210000842100000000008053e0140000000000000000000000004000000000000000000040000000000000000000000000"

/// Spell4Base 26543, Paralytic Surge (Spell4 42352's spell4BaseId).
const paralytic_surge_base = 26_543

/// The frames of an entry that granted `quest_id` and gave the ability bag `bag`, as
/// bag slot and Spell4Base: the player's unit, the control grant, the zone channel and
/// the grant's 0x35C.
fn entry_with(
  quest_id quest_id: Int,
  bag bag: List(#(Int, Int)),
) -> List(Frame) {
  let #(state_id, state_body) =
    message_support.quest_state_frame(quest: quest_id, state: 1)
  list.flatten([
    [
      Frame(message_id: 0x0262, body: message_support.hex(player_vector)),
      message_support.encoded_frame(
        0x0636,
        client_control_granted.encode(ClientControlGranted(
          echo_value: 5,
          reset_movement: 0,
          unit_id: 1,
        )),
      ),
      message_support.encoded_frame(
        0x01BC,
        chat_channel_joined.encode(ChatChannelJoined(
          channel_type: 9,
          channel_id: 1,
          name: "",
          unread_4: 0,
          custom_channel_slot: 0,
          unread_6: 0,
        )),
      ),
    ],
    list.map(bag, fn(held) {
      loadout_support.added(item: loadout_support.item(
        location: 4,
        index: held.0,
        id: held.1,
      ))
    }),
    [Frame(message_id: state_id, body: state_body)],
  ])
}

/// A connection to a peer that writes nothing, whose reads give up after 20 ms.
fn silent_game() -> Game {
  let #(listener, port) = frame_peer.listen()
  frame_peer.write_once_accepted(listener, <<>>)
  game_client.new(
    socket: login_client.connect(port),
    cipher: game_client.session_cipher(session_key: <<1:128>>),
    limit: socket_read.Within(wait_ms: 20),
  )
}

fn env(spawns spawns: Option(Set(Int))) -> tutorial_bot.Env {
  tutorial_bot.Env(
    advance: fn(_) { Nil },
    recharge_ms: 0,
    settled: fn(_) { Nil },
    reading: fn(_, have) { #([], have) },
    spawns:,
  )
}

pub fn an_entry_that_grants_another_factions_first_quest_stops_with_the_quest_granted_test() -> Nil {
  use <- owned_test.run(10_000)
  let entry = entry_with(quest_id: 10_521, bag: [#(2, paralytic_surge_base)])
  let assert Ok(played) =
    tutorial_bot.play(
      game: silent_game(),
      have: <<>>,
      entry:,
      env: env(spawns: None),
    )
    as "a stop is a played run"
  assert played.stopped == Some(tutorial_bot.QuestGranted(quest_id: 10_521))
    as "the entry granted 10521, the Dominion's first quest, and the script is the Exile's"
  assert bot_measure.reached(played.frames) == 1
    as "the entry's frames show the character entered and nothing beyond"
}

pub fn a_slot_that_holds_another_ability_stops_with_the_slot_contents_test() -> Nil {
  use <- owned_test.run(10_000)
  let cases = [
    #(
      [#(2, 12_345)],
      tutorial_bot.AbilityInSlot(bag_index: 2, spell4_base_id: Some(12_345)),
      "slot 2 holds another ability",
    ),
    #(
      [#(1, paralytic_surge_base)],
      tutorial_bot.AbilityInSlot(bag_index: 2, spell4_base_id: None),
      "the bag arrived with the ability in another slot: slot 2 holds nothing",
    ),
  ]
  list.each(cases, fn(row) {
    let #(bag, stop, why) = row
    let assert Ok(played) =
      tutorial_bot.play(
        game: silent_game(),
        have: <<>>,
        entry: entry_with(quest_id: 10_513, bag:),
        env: env(spawns: None),
      )
      as why
    assert played.stopped == Some(stop) as why
  })
  assert tutorial_bot.entry_stop(
      entry_with(quest_id: 10_513, bag: [#(2, paralytic_surge_base)]),
    )
    == None
    as "the Medic's entry gives no stop"
}

pub fn a_refused_press_stops_with_its_cast_result_test() -> Nil {
  use <- owned_test.run(10_000)
  let refused = fn(client_cast_id, result) {
    message_support.encoded_frame(
      0x07FC,
      spell_cast_refused.encode(SpellCastRefused(
        client_cast_id:,
        spell4_id: 42_352,
        result: cast_result.from_value(result),
      )),
    )
  }
  let frames = [refused(4, 5), refused(3, 4)]
  assert tutorial_bot.press_answer(frames:, client_cast_id: 3)
    == tutorial_bot.PressRefusedWith(results: [4])
    as "the refusal of cast 3 is its own, whichever other press was refused"
  assert tutorial_bot.press_answer(frames: [refused(4, 5)], client_cast_id: 3)
    == tutorial_bot.PressUnanswered
    as "a refusal of another press is no answer to this one"
  assert tutorial_bot.describe(
      tutorial_bot.PressRefused(client_cast_id: 3, results: [4]),
    )
    == "press 3 refused with result 4"
    as "the stop's words hold the result"
}

pub fn a_wait_that_runs_out_is_an_execution_failure_and_never_a_stop_test() -> Nil {
  use <- owned_test.run(20_000)
  let entry = entry_with(quest_id: 10_513, bag: [#(2, paralytic_surge_base)])
  let ended =
    ask_support.ended_running(fn() {
      let _played =
        tutorial_bot.play(
          game: silent_game(),
          have: <<>>,
          entry:,
          env: env(spawns: None),
        )
      Nil
    })
  case ended {
    process.Abnormal(reason) -> {
      assert string.contains(
        ask_support.panic_message(ask_support.raised(process.Abnormal(reason))),
        "the server wrote nothing while a client waited for a message",
      )
        as "the run crashed in its wait, and returned neither a stop nor a played route"
      Nil
    }
    process.Normal | process.Killed ->
      panic as "a wait that ran out returned instead of failing"
  }
}

pub fn a_missing_creature_stop_needs_its_absence_from_the_loaded_spawns_test() -> Nil {
  use <- owned_test.run(5000)
  let cases = [
    #(
      Some(set.from_list([73_735])),
      [73_419],
      Some(tutorial_bot.MissingSpawn(creature_id: 73_419)),
      "no spawn row of the creature: a stop with its id",
    ),
    #(
      Some(set.from_list([73_419])),
      [73_419],
      None,
      "a spawn row exists: an unseen unit is waited for, and a wait that runs out fails the run",
    ),
    #(
      None,
      [73_419],
      None,
      "the caller knows no spawn rows: nothing is said of their absence",
    ),
    #(
      Some(set.from_list([73_567])),
      [73_492, 73_567],
      None,
      "one of the creatures is spawned: the others may still come",
    ),
  ]
  list.each(cases, fn(row) {
    let #(spawns, creatures, stop, why) = row
    assert tutorial_bot.missing_spawn(spawns:, creatures:) == stop as why
  })
}

pub fn an_entry_with_no_bag_is_an_execution_failure_and_never_an_empty_slot_stop_test() -> Nil {
  use <- owned_test.run(10_000)
  let played =
    tutorial_bot.play(
      game: silent_game(),
      have: <<>>,
      entry: entry_with(quest_id: 10_513, bag: []),
      env: env(spawns: None),
    )
  case played {
    Error(stuck) -> {
      assert string.contains(stuck.reason, "no 0x111")
        as { "the step names the frame that never came: " <> stuck.reason }
      Nil
    }
    Ok(played) ->
      panic as {
        "an entry with no bag frame gave "
        <> option.unwrap(
          option.map(played.stopped, tutorial_bot.describe),
          "no stop",
        )
        <> ", a stop with no frame behind it"
      }
  }
}

pub fn a_search_for_a_spawned_creature_that_runs_out_crashes_and_never_stops_test() -> Nil {
  use <- owned_test.run(20_000)
  let entry = entry_with(quest_id: 10_513, bag: [#(2, paralytic_surge_base)])
  let search = fn(spawns) {
    tutorial_bot.play_search(
      game: silent_game(),
      have: <<>>,
      entry:,
      env: env(spawns:),
      creatures: [73_419],
    )
  }
  assert search(Some(set.from_list([73_735])))
    == Ok(tutorial_bot.Played(
      frames: entry,
      stopped: Some(tutorial_bot.MissingSpawn(creature_id: 73_419)),
    ))
    as "positive control: a creature with no loaded spawn row is a stop at the search"
  let ended =
    ask_support.ended_running(fn() {
      let _played = search(Some(set.from_list([73_419])))
      Nil
    })
  case ended {
    process.Abnormal(reason) -> {
      let message =
        ask_support.panic_message(ask_support.raised(process.Abnormal(reason)))
      assert string.contains(message, "the server wrote nothing")
        as { "the crash is the wait's own: " <> message }
      Nil
    }
    process.Normal | process.Killed ->
      panic as "a search for a spawned creature that found nothing returned"
  }
}

/// The 0x0638 that puts the unit `unit_id` 5 metres from where the player's vector stands
/// (4605.65, -7.571, 494.996), well inside the player's sight.
fn moved_beside_the_player(unit_id unit_id: Int) -> Frame {
  let assert Ok(body) =
    unit_movement.encode(
      UnitMovement(
        unit_id:,
        server_time: 0,
        reset_movement: 0,
        kept: 0,
        commands: [
          relayed_movement.Position(UnitPositionCommand(
            x: float32.to_bits(4600.65),
            y: float32.to_bits(-7.571),
            z: float32.to_bits(494.996),
            blends: 0,
          )),
        ],
      ),
    )
    as "a 0x0638 encodes"
  Frame(message_id: 0x0638, body:)
}

/// The Medic's bag: Discharge, Gamma Rays and Paralytic Surge at bag index 0 to 2.
const medic_bag = [#(0, 38_201), #(1, 16_322), #(2, 26_543)]

/// A game whose connection is held whole in the bytes the server wrote before the bot reads:
/// each frame in the 0x3DC wrapper under the session cipher, each pong as the connection's own
/// frame. The peer writes nothing more.
fn game_that_wrote(frames frames: List(Frame)) -> #(Game, BitArray) {
  let cipher = game_client.session_cipher(session_key: <<1:128>>)
  let bytes =
    list.map(frames, fn(frame) {
      case frame.message_id {
        0x0001 -> {
          let assert Ok(bytes) = frame.encode(frame.message_id, frame.body)
            as "a pong encodes"
          bytes
        }
        _ -> {
          let assert Ok(bytes) =
            encrypted_frame.wrap(GameWrapper, frame, cipher)
            as "a game message wraps"
          bytes
        }
      }
    })
  #(
    silent_game(),
    list.fold(bytes, <<>>, fn(held, next) { <<held:bits, next:bits>> }),
  )
}

pub fn a_refused_press_in_a_fight_keeps_the_fights_frames_in_the_played_run_test() -> Nil {
  use <- owned_test.run(10_000)
  // The fight's first press: the server credits objective 0 of the quest (a collateral kill
  // of an earlier press), refuses the press (0x7fc, result 14: a cooldown running) and
  // answers both pings.
  let #(credit_id, credit_body) =
    message_support.quest_progress_frame(quest: 10_513, index: 0, progress: 1)
  let credit = Frame(message_id: credit_id, body: credit_body)
  let refusal =
    message_support.encoded_frame(
      0x07FC,
      spell_cast_refused.encode(SpellCastRefused(
        client_cast_id: 1,
        spell4_id: 58_832,
        result: cast_result.from_value(14),
      )),
    )
  let #(game, have) =
    game_that_wrote(frames: [
      credit,
      refusal,
      Frame(message_id: 0x0001, body: <<1>>),
      Frame(message_id: 0x0001, body: <<2>>),
    ])
  let entry =
    list.append(entry_with(quest_id: 10_513, bag: medic_bag), [
      created_beast(unit_id: 0x1001),
      moved_beside_the_player(unit_id: 0x1001),
    ])
  let assert Ok(played) =
    tutorial_bot.play_slay(
      game:,
      have:,
      entry:,
      env: env(spawns: None),
      creatures: [battle_beast],
      kills: 1,
    )
    as "a refused press is a stop, a played run"
  assert played.stopped
    == Some(tutorial_bot.PressRefused(client_cast_id: 1, results: [14]))
    as "the press was refused with its result"
  assert list.contains(played.frames, refusal)
    as "the refusal's 0x7fc is among the frames the run holds"
  assert bot_measure.reached(played.frames) == 3
    as "the entered zone, the grant of 10513 and the credit the fight read"
}

pub fn a_run_that_stopped_is_an_error_for_the_real_start_node_test() -> Nil {
  use <- owned_test.run(5000)
  let stopped =
    tutorial_bot.Played(
      frames: [],
      stopped: Some(tutorial_bot.PressRefused(client_cast_id: 3, results: [4])),
    )
  assert tutorial_bot.require_no_stop(played: stopped)
    == Error(
      tutorial_bot.RunStopped(
        stop: tutorial_bot.PressRefused(client_cast_id: 3, results: [4]),
      ),
    )
    as "a run that stopped is refused with its stop"
  let finished = tutorial_bot.Played(frames: [], stopped: None)
  assert tutorial_bot.require_no_stop(played: finished) == Ok(finished)
    as "a run that reached its landing is the played run"
}

pub fn a_stuck_run_is_described_by_its_step_and_reason_and_never_its_frames_test() -> Nil {
  use <- owned_test.run(5000)
  let stuck =
    tutorial_bot.Stuck(
      step: "10518: beasts, mines, turrets, ring",
      reason: "the unit 4097 did not die",
      frames: [created_beast(unit_id: 0x1001), death(unit_id: 0x1001, dead: 1)],
    )
  assert tutorial_bot.describe_stuck(stuck:)
    == "10518: beasts, mines, turrets, ring: the unit 4097 did not die"
    as "the line is the step and the reason, with none of the frames' bytes"
}
