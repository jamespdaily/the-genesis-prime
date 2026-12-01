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
//// - The script is the Exile's: the entry grants Quest2 10513 (the Exile's first
////   quest; 10521 is the Dominion's, `tutorial_quest` and Quest2 `questPlayerFactionEnum`),
////   and its fights press the abilities of the bag by the fight plan (an item at location 4 is
////   an ability: `opcode.0x111.ability_bag`), here the Medic's.
//// - A press the server refuses is answered with a 0x7fc that names the client's cast id
////   (`opcode.0x7fc`); a bot's read that finds nothing is no answer.

import bots/bot_measure
import bots/game_client.{type Game}
import bots/socket_read
import bots/tutorial_bot.{Units}
import genesis_prime/data/message/cast_result
import genesis_prime/data/message/combat_result
import genesis_prime/data/message/crowd_control_state
import genesis_prime/data/message/float32
import genesis_prime/data/message/relayed_movement
import genesis_prime/data/message/spell_cast_refused.{SpellCastRefused}
import genesis_prime/data/message/spell_go.{SpellGo}
import genesis_prime/data/message/spell_position.{SpellPosition}
import genesis_prime/data/message/spell_started.{type SpellStarted, SpellStarted}
import genesis_prime/data/message/spell_target_info.{SpellTargetInfo}
import genesis_prime/data/message/spell_targets_removed.{SpellTargetsRemoved}
import genesis_prime/data/message/unit_death_state.{UnitDeathState}
import genesis_prime/data/message/unit_movement.{UnitMovement}
import genesis_prime/data/message/unit_position_command.{UnitPositionCommand}
import genesis_prime/data/table/id.{Spell4Id}
import genesis_prime/platform/socket/encrypted_frame.{GameWrapper}
import genesis_prime/platform/socket/frame.{type Frame, Frame}
import genesis_prime/unit/cast/frame as cast_frame
import gleam/dict
import gleam/list
import gleam/option.{None, Some}
import gleam/set
import gleam/string
import support/message_support
import support/tutorial_bot_support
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

pub fn an_entry_that_grants_another_factions_first_quest_stops_with_the_quest_granted_test() -> Nil {
  use <- owned_test.run(10_000)
  let entry =
    tutorial_bot_support.entry_with(
      quest_id: 10_521,
      bag: tutorial_bot_support.medic_bag,
    )
  let assert Ok(played) =
    tutorial_bot.play(
      game: tutorial_bot_support.peer_game(limit: socket_read.Open),
      have: <<>>,
      entry:,
      env: tutorial_bot_support.env(spawns: None),
    )
    as "a stop is a played run"
  assert played.stopped == Some(tutorial_bot.QuestGranted(quest_id: 10_521))
    as "the entry granted 10521, the Dominion's first quest, and the script is the Exile's"
  assert bot_measure.reached(played.frames) == 1
    as "the entry's frames show the character entered and nothing beyond"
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
      game: tutorial_bot_support.peer_game(limit: socket_read.Open),
      have: <<>>,
      entry: tutorial_bot_support.entry_with(quest_id: 10_513, bag: []),
      env: tutorial_bot_support.env(spawns: None),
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
    tutorial_bot_support.peer_game(limit: socket_read.Open),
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
    list.append(
      tutorial_bot_support.entry_with(
        quest_id: 10_513,
        bag: tutorial_bot_support.medic_bag,
      ),
      [
        created_beast(unit_id: 0x1001),
        moved_beside_the_player(unit_id: 0x1001),
      ],
    )
  let assert Ok(played) =
    tutorial_bot.play_slay(
      game:,
      have:,
      entry:,
      env: tutorial_bot_support.env(spawns: None),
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

const turret = 0x3001

const player = 0x1

/// The Spell4 of the interrupting press's cast, whose root its Proxy child names.
const interrupter_spell4 = 58_591

fn started(
  cast_id cast_id: Int,
  spell4_id spell4_id: Int,
  root root: Int,
  caster caster: Int,
) -> SpellStarted {
  SpellStarted(
    cast_id:,
    spell4_id:,
    root_spell4_id: root,
    parent_spell4_id: 0,
    caster_unit_id: caster,
    caster_item_level: 0,
    primary_target_unit_id: 0,
    position: SpellPosition(x: 0, y: 0, z: 0),
    yaw: 0,
    initial_positions: [],
    telegraph_positions: [],
    own_cast: 1,
    creature_activate: 0,
  )
}

fn go_of(cast_id cast_id: Int, units units: List(Int)) -> Frame {
  cast_frame.went_frame(go: SpellGo(
    cast_id:,
    ignore_cooldown: 0,
    destination: SpellPosition(x: 0, y: 0, z: 0),
    targets: list.index_map(units, fn(unit_id, index) {
      SpellTargetInfo(
        unit_id:,
        index:,
        flags: 0,
        instance_count: 1,
        combat_result: combat_result.Hit,
        effects: [],
      )
    }),
    initial_positions: [],
    telegraph_positions: [],
    missiles: [],
    phase: 0,
  ))
}

/// The press with client cast id 9 confirmed as the server's cast 70 and started, with a
/// Proxy child 71 that names its spell as the root.
fn the_press() -> List(Frame) {
  let own =
    started(
      cast_id: 70,
      spell4_id: interrupter_spell4,
      root: interrupter_spell4,
      caster: player,
    )
  [
    cast_frame.confirmed_frame(client_cast_id: 9, start: own),
    cast_frame.started_frame(start: own),
    cast_frame.started_frame(start: started(
      cast_id: 71,
      spell4_id: 140_382,
      root: interrupter_spell4,
      caster: player,
    )),
  ]
}

/// The four frames of a broken charge (charge 50, guard 60): the charge's 0x7fe, the 0x7ff of
/// 85472, the guard's target removal and 0x87F.
fn the_break() -> List(Frame) {
  [
    cast_frame.finished_frame(cast_id: 50),
    cast_frame.started_frame(start: started(
      cast_id: 80,
      spell4_id: 85_472,
      root: 85_472,
      caster: turret,
    )),
    cast_frame.targets_removed_frame(
      removed: SpellTargetsRemoved(cast_id: 60, unit_ids: [turret]),
    ),
    cast_frame.control_applied_frame(
      unit_id: turret,
      state: crowd_control_state.Stun,
      instance_id: 1,
    ),
  ]
}

fn verdict_of(
  frames frames: List(Frame),
  strikes_damage strikes_damage: Bool,
) -> tutorial_bot.ChargeVerdict {
  tutorial_bot.charge_verdict(
    frames:,
    client_cast_id: 9,
    charge_cast: 50,
    guard_cast: 60,
    turret:,
    strikes_damage:,
  )
}

pub fn a_stun_that_lands_on_the_turret_and_leaves_its_charge_is_a_stop_and_one_that_lands_nowhere_is_not_test() -> Nil {
  use <- owned_test.run(5000)
  // Each row: the frames after the press, and the verdict. The turret's own go (cast 50)
  // names the turret too; only the gos of the press's cast 70 and its child 71 count.
  let cases = [
    #(
      list.append(the_press(), [go_of(cast_id: 71, units: [turret])]),
      tutorial_bot.StunnedUnbroken(struck: [turret]),
      "the child's go names the turret and the charge stands: the stun did not break it",
    ),
    #(
      list.append(the_press(), [go_of(cast_id: 70, units: [])]),
      tutorial_bot.NotStunned(struck: []),
      "a go that names no unit stunned nothing: a bot's failure, no stop",
    ),
    #(
      list.append(the_press(), [
        go_of(cast_id: 50, units: [turret]),
        go_of(cast_id: 70, units: [0x4004]),
      ]),
      tutorial_bot.NotStunned(struck: [0x4004]),
      "the turret's own go and a go on another unit leave the turret unstunned",
    ),
  ]
  list.each(cases, fn(row) {
    let #(frames, verdict, why) = row
    assert verdict_of(frames:, strikes_damage: False) == verdict as why
  })
}

pub fn a_press_that_strikes_damage_with_its_stun_needs_the_turrets_immunity_log_test() -> Nil {
  use <- owned_test.run(5000)
  // 0x247 of type 18 (`opcode.0x247.immunity`) is what the turret writes for a damage effect
  // that strikes it while it is guarded.
  let immune =
    cast_frame.immunity_logged_frame(
      caster_unit_id: player,
      unit_id: turret,
      spell4_id: Spell4Id(interrupter_spell4),
    )
  let broken = list.append(the_press(), the_break())
  assert verdict_of(frames: broken, strikes_damage: True)
    == tutorial_bot.ImmunityMissing
    as "a damaging stun that broke the charge with no immunity log shows nothing of the guard"
  assert verdict_of(frames: [immune, ..broken], strikes_damage: True)
    == tutorial_bot.Broken
    as "the immunity log completes the break"
  assert verdict_of(frames: broken, strikes_damage: False)
    == tutorial_bot.Broken
    as "a stun with no damage in its tree writes no immunity log"
}
