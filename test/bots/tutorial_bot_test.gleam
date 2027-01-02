//// The tutorial bot's choice of the unit to strike (`finding.nearest`) over what it
//// has heard (`hearing.hear`). Expected values come from these places.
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

import bots/aside_kind
import bots/bot_frames
import bots/bot_measure
import bots/fight_plan
import bots/game_client.{type Game}
import bots/quest_bot
import bots/quest_plan
import bots/route_bot/bot_state
import bots/route_bot/finding
import bots/route_bot/hearing
import bots/route_bot/moving
import bots/route_bot/presses
import bots/route_bot/report
import bots/route_bot/stops
import bots/route_bot/turrets
import bots/silence
import bots/socket_failure
import bots/socket_read
import bots/tutorial_bot
import genesis_prime/character/chat/chat
import genesis_prime/data/message/achievement_entry.{
  type AchievementEntry, AchievementEntry,
}
import genesis_prime/data/message/achievement_list.{AchievementList}
import genesis_prime/data/message/achievement_update.{AchievementUpdate}
import genesis_prime/data/message/action_set.{ActionSet}
import genesis_prime/data/message/action_set_save
import genesis_prime/data/message/bit_stream
import genesis_prime/data/message/cast_ability
import genesis_prime/data/message/cast_activate
import genesis_prime/data/message/cast_objective_ability
import genesis_prime/data/message/cast_result
import genesis_prime/data/message/choose_resurrection
import genesis_prime/data/message/client_activate_unit
import genesis_prime/data/message/client_control_echoed
import genesis_prime/data/message/client_control_granted.{ClientControlGranted}
import genesis_prime/data/message/client_side_interaction_result.{
  ClientSideInteractionResult,
}
import genesis_prime/data/message/combat_result
import genesis_prime/data/message/crowd_control_state
import genesis_prime/data/message/currency_changed.{CurrencyChanged}
import genesis_prime/data/message/damage_type
import genesis_prime/data/message/enter_world.{EnterWorld}
import genesis_prime/data/message/float32
import genesis_prime/data/message/generic_error.{GenericError}
import genesis_prime/data/message/interaction_request
import genesis_prime/data/message/interaction_result
import genesis_prime/data/message/item_action_failed.{ItemActionFailed}
import genesis_prime/data/message/item_delete
import genesis_prime/data/message/item_move.{type ItemMove, ItemMove}
import genesis_prime/data/message/item_moved.{ItemMoved}
import genesis_prime/data/message/item_place.{type ItemPlace, ItemPlace}
import genesis_prime/data/message/loot_vacuum
import genesis_prime/data/message/movement_command
import genesis_prime/data/message/player_health.{PlayerHealth}
import genesis_prime/data/message/player_movement
import genesis_prime/data/message/quest_abandon
import genesis_prime/data/message/quest_accept
import genesis_prime/data/message/quest_mention
import genesis_prime/data/message/quest_turn_in
import genesis_prime/data/message/rapid_transport_request
import genesis_prime/data/message/resurrection_window.{ResurrectionWindow}
import genesis_prime/data/message/soldier_event_end.{SoldierEventEnd}
import genesis_prime/data/message/soldier_event_mode
import genesis_prime/data/message/soldier_event_result.{type SoldierEventResult}
import genesis_prime/data/message/soldier_event_status.{SoldierEventStatus}
import genesis_prime/data/message/spell_cast_refused.{SpellCastRefused}
import genesis_prime/data/message/spell_damage_description.{
  SpellDamageDescription,
}
import genesis_prime/data/message/spell_effect_damage.{SpellEffectDamage}
import genesis_prime/data/message/spell_effect_info.{SpellEffectInfo}
import genesis_prime/data/message/spell_effect_result
import genesis_prime/data/message/spell_go.{SpellGo}
import genesis_prime/data/message/spell_initial_position.{SpellInitialPosition}
import genesis_prime/data/message/spell_position.{SpellPosition}
import genesis_prime/data/message/spell_started.{SpellStarted}
import genesis_prime/data/message/spell_target_info.{SpellTargetInfo}
import genesis_prime/data/message/spell_targets_removed.{SpellTargetsRemoved}
import genesis_prime/data/message/static_unit_type
import genesis_prime/data/message/terrain_loaded.{TerrainLoaded}
import genesis_prime/data/message/unit_cc_state_applied.{UnitCcStateApplied}
import genesis_prime/data/message/unit_cc_state_ended.{UnitCcStateEnded}
import genesis_prime/data/message/unit_combat_state.{UnitCombatState}
import genesis_prime/data/message/unit_create_player
import genesis_prime/data/message/unit_create_plug
import genesis_prime/data/message/unit_destroyed.{UnitDestroyed}
import genesis_prime/data/message/unit_float_stat_changed.{UnitFloatStatChanged}
import genesis_prime/data/message/unit_health.{UnitHealth}
import genesis_prime/data/message/unit_position_command.{UnitPositionCommand}
import genesis_prime/data/message/unit_properties_changed.{UnitPropertiesChanged}
import genesis_prime/data/message/unit_property.{UnitProperty}
import genesis_prime/data/message/unit_target.{UnitTarget}
import genesis_prime/data/message/world_zone_changed.{WorldZoneChanged}
import genesis_prime/data/table/id.{Quest2Id, Spell4Id}
import genesis_prime/data/table/loader/store
import genesis_prime/data/table/quest2
import genesis_prime/data/table/spell4
import genesis_prime/data/world/cave_pads
import genesis_prime/data/world/soldier_event
import genesis_prime/data/world/start_place
import genesis_prime/platform/socket/frame.{type Frame, Frame}
import genesis_prime/shared/chat/chat_channel
import genesis_prime/shared/creature/static_object
import genesis_prime/shared/spell/spell_plan.{Limits}
import genesis_prime/unit/cast/frame as cast_frame
import gleam/bool
import gleam/dict
import gleam/erlang/process
import gleam/float
import gleam/int
import gleam/list
import gleam/option.{type Option, None, Some}
import gleam/result
import gleam/set
import gleam/string
import load/load_sight
import support/already_there
import support/driven_time
import support/fixture_tables
import support/loadout_support
import support/message_support
import support/planted_table.{Integer}
import support/quest_plan_support
import support/soldier_event_support
import support/tutorial_bot_support
import tools/owned_test

const battle_beast = 73_464

const beast_at = #(-131.5, -875.25, 333.5)

fn heard(frames: List(Frame)) -> bot_state.Units {
  hearing.hear(units: bot_state.no_units(), frames:)
}

pub fn a_creature_whose_death_news_came_in_an_earlier_read_is_not_chosen_test() -> Nil {
  use <- owned_test.run(5000)
  let units =
    heard([
      tutorial_bot_support.created_beast(unit_id: 0x1001),
      tutorial_bot_support.created_beast(unit_id: 0x1002),
    ])
  assert finding.nearest(units:, from: beast_at, creatures: [battle_beast])
    == Ok(#(0x1001, beast_at))
    as "both stand at the vector's place, so the lower id is the nearest"
  // The collateral kill of an earlier press: its 0x88c is read after that fight closed,
  // among the frames of some other wait.
  let units =
    hearing.hear(units:, frames: [
      tutorial_bot_support.death(unit_id: 0x1001, dead: 1),
    ])
  assert finding.nearest(units:, from: beast_at, creatures: [battle_beast])
    == Ok(#(0x1002, beast_at))
    as "a dead unit is skipped for the next"
}

pub fn combat(unit_id unit_id: Int, in_combat in_combat: Int) -> Frame {
  let assert Ok(body) =
    unit_combat_state.encode(UnitCombatState(unit_id:, in_combat:))
    as "0x89a encodes"
  Frame(message_id: 0x089A, body:)
}

pub fn a_unit_is_fighting_from_its_0x89a_until_a_later_one_clears_it_test() -> Nil {
  use <- owned_test.run(5000)
  let units = heard([combat(unit_id: 0x1001, in_combat: 1)])
  assert set.contains(units.fighting, 0x1001)
    as "a 0x89a with the flag set puts the unit in a fight"
  let units = hearing.hear(units:, frames: [])
  assert set.contains(units.fighting, 0x1001)
    as "a read with no 0x89a keeps the unit in the fight: the flag stays until a message with 0"
  let units =
    hearing.hear(units:, frames: [combat(unit_id: 0x1001, in_combat: 0)])
  assert !set.contains(units.fighting, 0x1001)
    as "a later 0x89a with the flag clear ends the fight"
}

pub fn a_unit_marked_alive_is_not_a_death_test() -> Nil {
  use <- owned_test.run(5000)
  let units =
    heard([
      tutorial_bot_support.created_beast(unit_id: 0x1001),
      tutorial_bot_support.death(unit_id: 0x1001, dead: 0),
    ])
  assert finding.nearest(units:, from: beast_at, creatures: [battle_beast])
    == Ok(#(0x1001, beast_at))
    as "a 0x88c with the dead bit clear marks the unit alive"
}

/// The client creates a unit dead when its 0x262 gives it health 0 (`0x140457bc5`).
pub fn a_creature_created_with_health_0_is_a_corpse_and_no_kill_test() -> Nil {
  use <- owned_test.run(5000)
  let units =
    heard([
      tutorial_bot_support.created_beast(unit_id: 0x1002),
      tutorial_bot_support.created_beast(unit_id: 0x1003),
    ])
  let before = units.deaths
  let corpse =
    tutorial_bot_support.created_corpse(
      unit_id: 0x1001,
      creature_id: battle_beast,
    )
  let units = hearing.hear(units:, frames: [corpse])
  assert finding.nearest(units:, from: beast_at, creatures: [battle_beast])
    == Ok(#(0x1002, beast_at))
    as "the corpse is skipped for the next"
  let kills = fn(units) {
    hearing.kills_since(units:, creatures: [battle_beast], before:)
  }
  assert kills(units) == 0 as "a corpse that came in sight is no kill"
  // The bot's own kill, whose corpse goes out of sight and is created again.
  let units =
    hearing.hear(units:, frames: [
      tutorial_bot_support.death(unit_id: 0x1002, dead: 1),
      tutorial_bot_support.created_corpse(
        unit_id: 0x1002,
        creature_id: battle_beast,
      ),
    ])
  assert kills(units) == 1 as "a kill seen again as a corpse is still the kill"
  let units =
    hearing.hear(units:, frames: [
      tutorial_bot_support.death(unit_id: 0x1001, dead: 0),
    ])
  assert finding.nearest(units:, from: beast_at, creatures: [battle_beast])
    == Ok(#(0x1001, beast_at))
    as "a 0x88c with the dead bit clear marks the corpse alive"
}

/// A respawn removes the corpse (0x355) and creates the next life under the same unit id with
/// its health (`death.creature_respawn`).
pub fn a_corpse_that_respawns_is_wanted_again_and_its_death_is_a_kill_test() -> Nil {
  use <- owned_test.run(5000)
  let units =
    heard([
      tutorial_bot_support.created_corpse(
        unit_id: 0x1001,
        creature_id: battle_beast,
      ),
    ])
  let before = units.deaths
  let respawned = [
    message_support.encoded_frame(
      0x0355,
      unit_destroyed.encode(UnitDestroyed(
        unit_id: 0x1001,
        chest_world_object_delay: 0,
      )),
    ),
    tutorial_bot_support.created_beast(unit_id: 0x1001),
  ]
  let units = hearing.hear(units:, frames: respawned)
  assert finding.nearest(units:, from: beast_at, creatures: [battle_beast])
    == Ok(#(0x1001, beast_at))
    as "the next life is alive"
  let killed = [tutorial_bot_support.death(unit_id: 0x1001, dead: 1)]
  let kills = fn(units) {
    hearing.kills_since(units:, creatures: [battle_beast], before:)
  }
  let units = hearing.hear(units:, frames: killed)
  assert kills(units) == 1 as "its death is a kill, though it lay dead before"
  let units = hearing.hear(units:, frames: list.append(respawned, killed))
  assert kills(units) == 2 as "the next life's death is one more"
}

/// The types the client creates dead with health 0, and one it never does (`0x140457bc5`).
pub fn a_static_object_created_with_health_0_is_a_corpse_when_its_type_can_die_test() -> Nil {
  use <- owned_test.run(5000)
  let rows = [
    #(static_unit_type.Turret, 0, True),
    #(static_unit_type.Turret, 100, False),
    #(static_unit_type.SimpleCollidable, 0, True),
    #(static_unit_type.Simple, 0, False),
  ]
  list.each(rows, fn(row) {
    let #(unit_type, health, corpse) = row
    let units =
      heard([
        tutorial_bot_support.created_object(
          unit_id: 0x1001,
          unit_type:,
          creature_id: battle_beast,
          health:,
        ),
      ])
    assert set.contains(units.dead, 0x1001) == corpse
      as {
        string.inspect(unit_type) <> " with health " <> int.to_string(health)
      }
  })
}

pub fn a_wanted_death_heard_outside_the_slays_own_reads_counts_toward_its_kills_test() -> Nil {
  use <- owned_test.run(5000)
  let units =
    heard([
      tutorial_bot_support.created_beast(unit_id: 0x1001),
      tutorial_bot_support.created_beast(unit_id: 0x1002),
      tutorial_bot_support.created_beast(unit_id: 0x1003),
    ])
  let before = units.deaths
  let units =
    hearing.hear(units:, frames: [
      tutorial_bot_support.death(unit_id: 0x1001, dead: 1),
    ])
  assert hearing.kills_since(units:, creatures: [battle_beast], before:) == 1
    as "a collateral kill heard between two presses is a kill"
  assert hearing.kills_since(units:, creatures: [battle_beast + 1], before:)
    == 0
    as "a death of another creature is none"
  let before = units.deaths
  let units =
    hearing.hear(units:, frames: [
      tutorial_bot_support.death(unit_id: 0x1002, dead: 1),
    ])
  assert hearing.kills_since(units:, creatures: [battle_beast], before:) == 1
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
      route_start: tutorial_bot_support.route_start,
      start_zone: tutorial_bot_support.start_zone(),
      until: tutorial_bot_support.never,
    )
    as "a stop is a played run"
  assert played.stopped == Some(stops.QuestGranted(quest_id: 10_521))
    as "the entry granted 10521, the Dominion's first quest, and the script is the Exile's"
  assert bot_measure.reached(
      faction_id: bot_measure.exile_faction,
      frames: played.frames,
    )
    == 1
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
  assert presses.press_answer(frames:, client_cast_id: 3)
    == presses.PressRefusedWith(results: [4])
    as "the refusal of cast 3 is its own, whichever other press was refused"
  assert presses.press_answer(frames: [refused(4, 5)], client_cast_id: 3)
    == presses.PressUnanswered
    as "a refusal of another press is no answer to this one"
  assert stops.describe(stops.PressRefused(client_cast_id: 3, results: [4]))
    == "press 3 refused with result 4"
    as "the stop's words hold the result"
}

pub fn a_missing_creature_stop_needs_its_absence_from_the_loaded_spawns_test() -> Nil {
  use <- owned_test.run(5000)
  let cases = [
    #(
      Some(set.from_list([73_735])),
      [73_419],
      Some(stops.MissingSpawn(creature_id: 73_419)),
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
    assert stops.missing_spawn(spawns:, creatures:) == stop as why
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
      route_start: tutorial_bot_support.route_start,
      start_zone: tutorial_bot_support.start_zone(),
      until: tutorial_bot_support.never,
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
        <> option.unwrap(option.map(played.stopped, stops.describe), "no stop")
        <> ", a stop with no frame behind it"
      }
  }
}

/// A game whose connection is held whole in the bytes the server wrote before the bot reads:
/// each frame in the 0x3DC wrapper under the session cipher, each pong as the connection's own
/// frame. The peer writes nothing more.
fn game_that_wrote(frames frames: List(Frame)) -> #(Game, BitArray) {
  #(
    tutorial_bot_support.peer_game(limit: socket_read.Open),
    tutorial_bot_support.wrapped(frames:),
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
        tutorial_bot_support.created_beast(unit_id: 0x1001),
        tutorial_bot_support.moved_beside_the_player(unit_id: 0x1001),
      ],
    )
  let advances = process.new_subject()
  let assert Ok(played) =
    tutorial_bot.play_slay(
      game:,
      have:,
      entry:,
      env: tutorial_bot_support.env_with(
        spawns: None,
        sources: quest_plan_support.sources(),
        advance: fn(ms) { process.send(advances, ms) },
        reading: fn(_, have) { #([], have) },
      ),
      route_start: tutorial_bot_support.route_start,
      start_zone: tutorial_bot_support.start_zone(),
      creatures: [battle_beast],
      kills: 1,
    )
    as "a refused press is a stop, a played run"
  assert played.stopped
    == Some(stops.PressRefused(client_cast_id: 1, results: [14]))
    as "the press was refused with its result"
  assert list.contains(played.frames, refusal)
    as "the refusal's 0x7fc is among the frames the run holds"
  assert bot_measure.reached(
      faction_id: bot_measure.exile_faction,
      frames: played.frames,
    )
    == 3
    as "the entered zone, the grant of 10513 and the credit the fight read"
  // The press waits the plan's own wait of the killer, which holds the next press back (the
  // global cooldown at the least), before it is made.
  let assert Ok(plan) =
    fight_plan.plan(
      bag: tutorial_bot_support.medic_bag,
      rows: tutorial_bot_support.fight_rows(),
    )
    as "the Medic's bag plans"
  assert list.first(already_there.drained(
      from: advances,
      because: "the run advanced the clock itself, in this process",
    ))
    == Ok(plan.killer.wait_ms)
    as "the fight's first wait is the killer's wait in the plan"
}

pub fn a_run_that_stopped_is_an_error_for_the_real_start_node_test() -> Nil {
  use <- owned_test.run(5000)
  let stopped =
    tutorial_bot.Played(
      frames: [],
      stopped: Some(stops.PressRefused(client_cast_id: 3, results: [4])),
      aside: [],
      refusals: Ok(quest_plan.no_refusals),
    )
  assert tutorial_bot.require_no_stop(played: stopped)
    == Error(
      tutorial_bot.RunStopped(
        stop: stops.PressRefused(client_cast_id: 3, results: [4]),
      ),
    )
    as "a run that stopped is refused with its stop"
  let finished =
    tutorial_bot.Played(
      frames: [],
      stopped: None,
      aside: [],
      refusals: Ok(quest_plan.no_refusals),
    )
  assert tutorial_bot.require_no_stop(played: finished) == Ok(finished)
    as "a run that reached its landing is the played run"
}

pub fn a_stuck_run_is_described_by_its_step_and_reason_and_never_its_frames_test() -> Nil {
  use <- owned_test.run(5000)
  let stuck =
    tutorial_bot.Stuck(
      step: "10518: beasts, mines, turrets, ring",
      reason: "the unit 4097 did not die",
      frames: [
        tutorial_bot_support.created_beast(unit_id: 0x1001),
        tutorial_bot_support.death(unit_id: 0x1001, dead: 1),
      ],
    )
  assert tutorial_bot.describe_stuck(stuck:)
    == "10518: beasts, mines, turrets, ring: the unit 4097 did not die"
    as "the line is the step and the reason, with none of the frames' bytes"
}

const turret = 0x3001

const player = 0x1

/// The Spell4 of the interrupting press's cast, whose root its Proxy child names.
const interrupter_spell4 = 58_591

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
  the_press_of(client_cast_id: 9)
}

/// The press with this client cast id, confirmed as the server's cast 70 and started, with a
/// Proxy child 71 that names its spell as the root.
fn the_press_of(client_cast_id client_cast_id: Int) -> List(Frame) {
  press_cast_as(client_cast_id:, cast_id: 70)
}

/// The same as the server's cast `cast_id`, its child the next one.
fn press_cast_as(
  client_cast_id client_cast_id: Int,
  cast_id cast_id: Int,
) -> List(Frame) {
  let own =
    tutorial_bot_support.started(
      cast_id:,
      spell4_id: interrupter_spell4,
      root: interrupter_spell4,
      caster: player,
    )
  [
    cast_frame.confirmed_frame(client_cast_id:, start: own),
    cast_frame.started_frame(start: own),
    cast_frame.started_frame(start: tutorial_bot_support.started(
      cast_id: cast_id + 1,
      spell4_id: 140_382,
      root: interrupter_spell4,
      caster: player,
    )),
  ]
}

/// The four frames of a broken charge (charge 50, guard 60): the charge's 0x7fe, the 0x7ff of
/// 85472, the guard's target removal and 0x87F.
fn the_break() -> List(Frame) {
  break_of(charge: 50, guard: 60)
}

fn break_of(charge charge: Int, guard guard: Int) -> List(Frame) {
  [
    cast_frame.finished_frame(cast_id: charge),
    cast_frame.started_frame(start: tutorial_bot_support.started(
      cast_id: 80,
      spell4_id: 85_472,
      root: 85_472,
      caster: turret,
    )),
    cast_frame.targets_removed_frame(
      removed: SpellTargetsRemoved(cast_id: guard, unit_ids: [turret]),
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
) -> turrets.ChargeVerdict {
  turrets.charge_verdict(
    frames:,
    client_cast_id: 9,
    charge_cast: 50,
    guard_cast: 60,
    opening_spell4_id: 85_472,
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
      turrets.StunnedUnbroken(struck: [turret]),
      "the child's go names the turret and the charge stands: the stun did not break it",
    ),
    #(
      list.append(the_press(), [go_of(cast_id: 70, units: [])]),
      turrets.NotStunned(struck: []),
      "a go that names no unit stunned nothing: a bot's failure, no stop",
    ),
    #(
      list.append(the_press(), [
        go_of(cast_id: 50, units: [turret]),
        go_of(cast_id: 70, units: [0x4004]),
      ]),
      turrets.NotStunned(struck: [0x4004]),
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
    == turrets.ImmunityMissing
    as "a damaging stun that broke the charge with no immunity log shows nothing of the guard"
  assert verdict_of(frames: [immune, ..broken], strikes_damage: True)
    == turrets.Broken
    as "the immunity log completes the break"
  assert verdict_of(frames: broken, strikes_damage: False) == turrets.Broken
    as "a stun with no damage in its tree writes no immunity log"
}

/// What a run over a scripted peer left: how it ended, every message the client sent, the
/// reads it made through the environment's reading and each move of the clock it asked for.
pub type PeerRun {
  PeerRun(ended: Ending, sent: List(Frame), reads: Int, advances: List(Int))
}

/// How a run over a scripted peer ended: it played to its end (`Played`), it was stuck (`Stuck`),
/// or it raised a socket failure (`Raised`), which a run that reads an absence as final never
/// does. Any other crash is the test's own (`run_over_peer_until`).
pub type Ending {
  Played(tutorial_bot.Played)
  Stuck(tutorial_bot.Stuck)
  Raised(socket_failure.Failure)
}

/// The message id of the game message that `settled_from_the_socket` writes after all the test
/// wrote; no message of the game has it, and the read takes it out of what it gives.
const settled_fence = 0x0FFF

/// What the peer wrote to the connection that the bot has not read, opened: the settled read of the
/// in-process measure holds all that the server wrote before it. The peer ends its writes with a
/// message of its own id and the read goes on to that message, so every byte written before it has
/// arrived (a stream keeps its order), whether the bot's own reads took part of it or not, and the
/// wait ends on the message, never on a time.
fn settled_from_the_socket(
  peer peer: tutorial_bot_support.Peer,
  game game: Game,
  have have: BitArray,
) -> #(List(Frame), BitArray) {
  tutorial_bot_support.write_frames(peer:, frames: [
    Frame(message_id: settled_fence, body: <<>>),
  ])
  let #(frames, have) =
    game_client.read_until(game:, have:, found: fn(frames) {
      list.any(frames, fn(frame) { frame.message_id == settled_fence })
    })
  let #(before, fence_and_after) =
    list.split_while(frames, fn(frame) { frame.message_id != settled_fence })
  #(list.append(before, list.drop(fence_and_after, 1)), have)
}

/// What a run over a scripted peer adds to the bot's environment and to its end: where it ends
/// (`until`), whether an absence is final or pending for `open_for_ms` of an injected clock
/// that moves `step_ms` at each read the run makes (`silence`), where each creature's spawn rows
/// put its units in the world the bot lands in (`places`), and what it records of the frames
/// the bot takes in (`heard`). Under `Final`, `socket_in_settled` says whether the settled read
/// also holds the frames the peer wrote to the connection since the last read (the go of a
/// cast the bot waited the cast time of); a run whose bot reads the connection's raw frames
/// itself (the turret fight's pongs) leaves it off.
pub type Watching {
  Watching(
    until: fn(quest_plan.Log) -> Bool,
    socket_in_settled: Bool,
    open_for_ms: Option(Int),
    step_ms: Int,
    places: dict.Dict(Int, List(#(Float, Float, Float))),
    heard: fn(List(Frame), List(quest_plan.Aside)) -> Nil,
    /// Runs at each move of the run's clock, with the milliseconds it moved.
    passing: fn(Int) -> Nil,
    /// The time the run reads, 0 for a run that moves none.
    now: fn() -> Int,
    /// What the bot tells of the run (`bot_state.Told`).
    told: fn(bot_state.Told) -> Nil,
  )
}

/// A run that ends at its last action, reads an absence as final and records nothing: the
/// in-process measure's.
pub fn unwatched() -> Watching {
  Watching(
    until: tutorial_bot_support.never,
    socket_in_settled: True,
    open_for_ms: None,
    step_ms: 0,
    places: dict.new(),
    heard: fn(_, _) { Nil },
    passing: fn(_) { Nil },
    now: fn() { 0 },
    told: fn(_) { Nil },
  )
}

/// A run that treats an absence as pending for `wait_ms` of a clock that moves `step_ms` at
/// each read, so a wait of 10 ms and a step of 1 ms is ten reads.
pub fn open_for(wait_ms wait_ms: Int, step_ms step_ms: Int) -> Watching {
  Watching(..unwatched(), open_for_ms: Some(wait_ms), step_ms:)
}

/// Plays the entry over a scripted peer. `answer` is given the messages the client sent
/// since its last read and gives the frames the reading returns; it may write to the peer.
fn run_over_peer(
  peer peer: tutorial_bot_support.Peer,
  entry entry: List(Frame),
  sources sources: quest_plan.Sources,
  route_start route_start: Int,
  answer answer: fn(List(Frame)) -> List(Frame),
) -> PeerRun {
  run_over_peer_knowing(
    spawns: None,
    peer:,
    entry:,
    sources:,
    route_start:,
    answer:,
  )
}

/// `run_over_peer` with the loaded spawns the caller knows: a creature missing from them is a
/// stop at once, not a search without end.
fn run_over_peer_knowing(
  spawns spawns: Option(set.Set(Int)),
  peer peer: tutorial_bot_support.Peer,
  entry entry: List(Frame),
  sources sources: quest_plan.Sources,
  route_start route_start: Int,
  answer answer: fn(List(Frame)) -> List(Frame),
) -> PeerRun {
  run_over_peer_until(
    spawns:,
    peer:,
    entry:,
    sources:,
    route_start:,
    watching: unwatched(),
    answer:,
  )
}

/// `run_over_peer_knowing` that ends where `watching.until` holds of what the server told,
/// reads an absence as `watching` says, and records what it takes in. A socket failure the
/// bot raises is the run's `Raised`; any other crash is the test's own.
fn run_over_peer_until(
  spawns spawns: Option(set.Set(Int)),
  peer peer: tutorial_bot_support.Peer,
  entry entry: List(Frame),
  sources sources: quest_plan.Sources,
  route_start route_start: Int,
  watching watching: Watching,
  answer answer: fn(List(Frame)) -> List(Frame),
) -> PeerRun {
  run_playing_over_peer(
    spawns:,
    peer:,
    sources:,
    watching:,
    answer:,
    playing: fn(env) {
      tutorial_bot.play(
        game: peer.game,
        have: <<>>,
        entry:,
        env:,
        route_start:,
        start_zone: tutorial_bot_support.start_zone(),
        until: watching.until,
      )
    },
  )
}

/// A run of `playing` over a scripted peer, in the environment that reads what the peer wrote
/// and answers what the bot sent.
fn run_playing_over_peer(
  spawns spawns: Option(set.Set(Int)),
  peer peer: tutorial_bot_support.Peer,
  sources sources: quest_plan.Sources,
  watching watching: Watching,
  answer answer: fn(List(Frame)) -> List(Frame),
  playing playing: fn(bot_state.Env) ->
    Result(tutorial_bot.Played, tutorial_bot.Stuck),
) -> PeerRun {
  let reads = process.new_subject()
  let advances = process.new_subject()
  let advanced_since_a_read = process.new_subject()
  let env =
    bot_state.Env(
      ..tutorial_bot_support.env_with(
        spawns:,
        sources:,
        advance: fn(ms) {
          process.send(advances, ms)
          process.send(advanced_since_a_read, Nil)
          watching.passing(ms)
        },
        reading: fn(game, have) {
          process.send(reads, Nil)
          // Under `Final` a read that follows the clock's move gives all that the peer wrote
          // to the connection before it (the go of a cast, written once its time has
          // passed), then what `answer` says to what the bot sent. The in-process measure's
          // settled read (`game_wire_support.read_settled`) reads the connection at every
          // read; this harness does so only after a move, which no test here needs more.
          let advanced =
            already_there.drained(
              from: advanced_since_a_read,
              because: "the run's own advance counted itself, in this process",
            )
          let #(written, have) = case
            advanced,
            watching.open_for_ms,
            watching.socket_in_settled
          {
            [_, ..], None, True -> settled_from_the_socket(peer:, game:, have:)
            _, _, _ -> #([], have)
          }
          let taken = tutorial_bot_support.take_sent(peer)
          let answered = answer(taken)
          #(
            list.flatten([written, answered, saves_refused(taken, answered)]),
            have,
          )
        },
      ),
      silence: case watching.open_for_ms {
        None -> silence.Final
        Some(wait_ms) ->
          silence.Open(wait_ms:, now: fn() {
            tutorial_bot_support.count(of: reads) * watching.step_ms
          })
      },
      places: watching.places,
      heard: watching.heard,
      now: watching.now,
      told: watching.told,
    )
  let ended = case socket_failure.rescued(fn() { playing(env) }) {
    Ok(Ok(played)) -> Played(played)
    Ok(Error(stuck)) -> Stuck(stuck)
    Error(raised) ->
      case raised {
        Ok(failure) -> Raised(failure)
        Error(caught) ->
          panic as {
            "the run crashed with no socket failure: " <> string.inspect(caught)
          }
      }
  }
  PeerRun(
    ended:,
    sent: tutorial_bot_support.all_sent(peer),
    reads: list.length(already_there.drained(
      from: reads,
      because: "the run read through its own environment, in this process",
    )),
    advances: already_there.drained(
      from: advances,
      because: "the run advanced the clock itself, in this process",
    ),
  )
}

/// The first action of 10513 over a peer that answers the move with a 0x361 that repeats
/// what the log holds (slot 0 at progress 0).
fn first_visit_run() -> PeerRun {
  let duplicate =
    quest_plan_support.credited(quest: 10_513, slot: 0, progress: 0)
  run_over_peer(
    peer: tutorial_bot_support.scripted_peer(limit: socket_read.Open),
    entry: tutorial_bot_support.entry_with(
      quest_id: 10_513,
      bag: tutorial_bot_support.medic_bag,
    ),
    sources: quest_plan_support.sources(),
    route_start: 10_513,
    answer: fn(sent) {
      case list.any(sent, fn(frame) { frame.message_id == 0x0637 }) {
        True -> [duplicate]
        False -> []
      }
    },
  )
}

pub fn a_credit_read_in_the_entrys_answer_is_in_the_log_before_the_first_action_test() -> Nil {
  use <- owned_test.run(20_000)
  // The server answers the control grant with the credit of 10513 slot 0 (the marker of
  // WorldLocation2 51735): the plan goes to the next slot and never visits that marker.
  let credit = quest_plan_support.credited(quest: 10_513, slot: 0, progress: 1)
  let run =
    run_over_peer(
      peer: tutorial_bot_support.scripted_peer(limit: socket_read.Open),
      entry: tutorial_bot_support.entry_with(
        quest_id: 10_513,
        bag: tutorial_bot_support.medic_bag,
      ),
      sources: quest_plan_support.sources(),
      route_start: 10_513,
      answer: fn(sent) {
        case list.any(sent, fn(frame) { frame.message_id == 0x0635 }) {
          True -> [credit]
          False -> []
        }
      },
    )
  let place = quest_plan_support.place_of(location_id: 51_735)
  let visited_the_credited_marker =
    list.any(
      list.filter(run.sent, fn(frame) { frame.message_id == 0x0637 }),
      fn(frame) {
        let assert Ok(report) = player_movement.decode(frame.body)
          as "the 0x637 decodes"
        list.contains(
          report.commands,
          movement_command.Position(UnitPositionCommand(
            x: float32.to_bits(start_place.x(place)),
            y: float32.to_bits(start_place.y(place)),
            z: float32.to_bits(start_place.z(place)),
            blends: 0,
          )),
        )
      },
    )
  assert !visited_the_credited_marker
    as "slot 0 was credited in the entry's answer, so its marker is not visited again"
}

pub fn an_action_with_no_relevant_change_is_stuck_after_the_bounded_wait_and_never_resent_test() -> Nil {
  use <- owned_test.run(20_000)
  let run = first_visit_run()
  let assert Stuck(stuck) = run.ended
    as "an action that changed nothing is a stuck run, no stop"
  assert string.contains(stuck.reason, "10513")
    as { "the reason names the quest: " <> stuck.reason }
  assert list.count(run.sent, fn(frame) { frame.message_id == 0x0637 }) == 1
    as "the visit was sent once and never again"
  // The entry's answer of the control grant is one read, the visit's own read the next, and
  // the bound's further reads the rest.
  assert run.reads == 1 + 1 + quest_plan.awaiting_reads
    as "the guard read the stated number of further times"
}

pub fn a_step_name_starts_with_its_quest_number_test() -> Nil {
  use <- owned_test.run(20_000)
  let assert Stuck(stuck) = first_visit_run().ended
    as "the run is stuck in the visit"
  let assert Ok(#(first, _)) = string.split_once(stuck.step, ": ")
    as { "the step is a number, a colon and its words: " <> stuck.step }
  assert int.parse(first) == Ok(10_513)
    as "the real start's scan for a quest step reads this number"
}

pub fn a_visit_sends_one_position_at_the_rows_place_test() -> Nil {
  use <- owned_test.run(20_000)
  let moves =
    list.filter(first_visit_run().sent, fn(frame) { frame.message_id == 0x0637 })
  let assert [moved] = moves as "one 0x637"
  let assert Ok(report) = player_movement.decode(moved.body)
    as "the 0x637 decodes"
  // WorldLocation2 51735, the marker of QuestObjective 21271 (10513 slot 0).
  let place = quest_plan_support.place_of(location_id: 51_735)
  assert report.commands
    == [
      movement_command.Position(UnitPositionCommand(
        x: float32.to_bits(start_place.x(place)),
        y: float32.to_bits(start_place.y(place)),
        z: float32.to_bits(start_place.z(place)),
        blends: 0,
      )),
    ]
    as "the position is the row's"
}

/// An answer that gives the frames of each read in turn, and nothing once they are given.
fn answering_in_turn(
  reads reads: List(List(Frame)),
) -> fn(List(Frame)) -> List(Frame) {
  let queue = process.new_subject()
  list.each(reads, process.send(queue, _))
  fn(_sent) {
    case
      already_there.look(
        queue,
        because: "the test sent each read's frames itself, in this process",
      )
    {
      Ok(frames) -> frames
      Error(Nil) -> []
    }
  }
}

/// A run of quest 3781 over the fixture, whose only slot is a stand-in (QuestObjective 4880
/// of type 5), that ends where the plan's next action is the quest's turn-in. The peer gives
/// each read the frames `reads` hold for it, and the run reads an absence as `silence` says.
fn stand_in_run(
  silence silence: Watching,
  reads reads: List(List(Frame)),
) -> PeerRun {
  let sources = quest_plan_support.sources()
  run_over_peer_until(
    spawns: None,
    peer: tutorial_bot_support.scripted_peer(limit: socket_read.Open),
    entry: tutorial_bot_support.entry_with(
      quest_id: 3781,
      bag: tutorial_bot_support.medic_bag,
    ),
    sources:,
    route_start: 3781,
    watching: Watching(..silence, until: fn(log) {
      case quest_plan.next(sources:, log:) {
        quest_plan.TurnIn(quest_id: 3781, ..) -> True
        quest_plan.Accept(..)
        | quest_plan.AcceptByCall(..)
        | quest_plan.Visit(..)
        | quest_plan.Talk(..)
        | quest_plan.UseUnit(..)
        | quest_plan.Press(..)
        | quest_plan.PressOneOf(..)
        | quest_plan.UseTool(..)
        | quest_plan.UseToolAlone(..)
        | quest_plan.VisitZone(..)
        | quest_plan.Project(..)
        | quest_plan.Slay(..)
        | quest_plan.PassThrough(..)
        | quest_plan.DestroyTurret(..)
        | quest_plan.Hold(..)
        | quest_plan.Depart(..)
        | quest_plan.TurnIn(..)
        | quest_plan.AwaitUpdate(..)
        | quest_plan.Pass(..)
        | quest_plan.Finished
        | quest_plan.Stop(..) -> False
      }
    }),
    answer: answering_in_turn(reads),
  )
}

/// The server's credit of the only slot of quest 3781, QuestObjective 4880 of type 5, which no
/// script of the server's sets plays: a stand-in, so the bot sends nothing for it and waits
/// for this credit. The quest's receivers are Creature2 12959 and 16622 (their
/// `questIdReceive05` and `questIdReceive15`).
fn credit_of_3781() -> Frame {
  quest_plan_support.credited(
    quest: 3781,
    slot: 0,
    progress: quest_plan_support.done_progress(quest: 3781, slot: 0),
  )
}

/// The messages of a move, a talk and a turn-in the run sent: a wait on a stand-in sends none.
fn stand_in_acts(run run: PeerRun) -> List(Frame) {
  list.flat_map([0x0637, 0x07EA, 0x035D], fn(id) { sent_of(run:, id:) })
}

/// Asserts that the run of `stand_in_run` ended at the quest's turn-in, with nothing sent.
fn ended_at_the_turn_in(run run: PeerRun, row row: String) -> Nil {
  let turn_in = quest_plan.TurnIn(quest_id: 3781, receivers: [12_959, 16_622])
  let assert Played(played) = run.ended
    as { row <> ": the credit ends the wait, the run does not fail" }
  assert played.stopped == None as { row <> ": a stand-in is no stop" }
  assert quest_plan.next(
      sources: quest_plan_support.sources(),
      log: quest_plan_support.heard(frames: played.frames),
    )
    == turn_in
    as { row <> ": the credit brings the same turn-in" }
  assert stand_in_acts(run:) == []
    as { row <> ": the wait moved, talked and turned in nothing" }
}

pub fn a_wait_on_a_stand_in_slot_ends_by_the_slots_credit_or_by_the_bound_test() -> Nil {
  use <- owned_test.run(60_000)
  // Quest 3781's one slot is a stand-in: the bot waits for the server's credit of it.
  let credit = credit_of_3781()
  // The credit comes in the entry's answer: the first action is already the turn-in.
  ended_at_the_turn_in(
    run: stand_in_run(silence: unwatched(), reads: [[credit]]),
    row: "credit in the entry's read",
  )
  // The credit comes in a read the wait makes.
  ended_at_the_turn_in(
    run: stand_in_run(silence: unwatched(), reads: [[], [credit]]),
    row: "credit in a later read",
  )
  // No credit comes: the bound ends the wait. Before the landing that fails the run, named by
  // the quest's step.
  let never = stand_in_run(silence: unwatched(), reads: [])
  let assert Stuck(stuck) = never.ended
    as "a wait the server never credits ends the run before the landing"
  assert string.starts_with(stuck.step, "3781: ")
    as { "the step names its quest: " <> stuck.step }
  assert string.contains(stuck.reason, "brought no relevant change")
    as { "the reason is the bound's: " <> stuck.reason }
  assert stand_in_acts(run: never) == []
    as "the bound ends the wait with nothing sent for the slot"
  // Past the landing the same wait sets the quest aside at its slot, and the run goes on.
  with_3480_a_stand_in(fn(tables) {
    let run =
      run_past_the_landing_over(
        watching: unwatched(),
        tables:,
        more: [],
        spawned: [],
        first: answering_the_accept_of_3480(credit_on_read: None),
      )
    let assert Played(played) = run.ended
      as "a wait that runs out past the landing does not fail the run"
    assert played.stopped == None as "no stop ends the run"
    let assert Ok(aside) =
      list.find(played.aside, fn(aside) { aside.quest_id == 3480 })
      as "3480 is set aside"
    assert aside.slot == Some(0) as "at the slot the wait was for"
    assert string.starts_with(aside.reason, "stuck at 3480: ")
      as { "with the step named: " <> aside.reason }
    assert string.contains(aside.reason, "brought no relevant change")
      as { "and the bound's reason: " <> aside.reason }
  })
}

/// Runs `body` over the fixture whose quest 3480, the zone's lowest quest, has both slots of
/// type 5 and whose Creature2 11070 has lost its link to slot 0 (its prerequisite 2672), so no
/// creature links the slots and they are stand-ins.
fn with_3480_a_stand_in(body body: fn(store.Tables) -> Nil) -> Nil {
  fixture_tables.changes(
    edits: [
      #("QuestObjective", 4470, [#("type", Integer(5))]),
      #("QuestObjective", 4565, [#("type", Integer(5))]),
      #("Creature2", 11_070, [#("prerequisiteIdAnimState", Integer(0))]),
    ],
    body:,
  )
}

/// The peer's `first` of a run past the landing: the accept of 3480 is told (state 1), and,
/// when `credit_on_read` is the number `n`, the `n`th read after that one holds the server's
/// credit of slot 0.
fn answering_the_accept_of_3480(
  credit_on_read credit_on_read: Option(Int),
) -> fn(tutorial_bot_support.Peer, List(Frame)) -> List(Frame) {
  let accepted = process.new_subject()
  let waited = process.new_subject()
  fn(_peer, sent: List(Frame)) {
    let accepts =
      list.any(sent, fn(frame) { frame.message_id == quest_accept.message_id })
    case accepts, tutorial_bot_support.count(of: accepted), credit_on_read {
      True, _, _ -> {
        process.send(accepted, Nil)
        [quest_plan_support.told(quest: 3480, state: 1)]
      }
      False, 0, _ | False, _, None -> []
      False, _, Some(nth) -> {
        process.send(waited, Nil)
        case tutorial_bot_support.count(of: waited) == nth {
          True -> [
            quest_plan_support.credited(
              quest: 3480,
              slot: 0,
              progress: quest_plan_support.done_progress(quest: 3480, slot: 0),
            ),
          ]
          False -> []
        }
      }
    }
  }
}

/// The wait of the `Open` rows in milliseconds, over a clock that moves 1 ms at each read the
/// run makes: ten reads, which is more than the plan's three.
const open_wait_ms = 10

/// What a hook of `Env.heard` was called with: the frames of a read and the quests set aside.
type Heard =
  #(List(Frame), List(quest_plan.Aside))

/// A `heard` hook that sends each call to the subject, in the run's process.
fn recording(
  into heard: process.Subject(Heard),
) -> fn(List(Frame), List(quest_plan.Aside)) -> Nil {
  fn(frames, aside) { process.send(heard, #(frames, aside)) }
}

/// The calls the hook of `recording` got, in order.
fn heard_so_far(heard heard: process.Subject(Heard)) -> List(Heard) {
  already_there.drained(
    from: heard,
    because: "the bot called the hook itself, in this process",
  )
}

/// The reads of a wait on quest 3781's stand-in slot in which the credit is the `nth` that
/// the wait makes: the entry's read comes first and holds nothing.
fn credit_at_read(nth nth: Int) -> List(List(Frame)) {
  list.flatten([[[]], list.repeat([], nth - 1), [[credit_of_3781()]]])
}

/// Asserts that the run raised `Silent` for the wait on `waiting_for`, which the bot's own
/// rule bounded at `open_wait_ms`, and that no stop or game verdict ended it.
fn raised_silent(
  run run: PeerRun,
  waiting_for waiting_for: String,
  row row: String,
) -> Nil {
  assert run.ended
    == Raised(socket_failure.Silent(waiting_for:, wait_ms: open_wait_ms))
    as { row <> ": a wait that ran out is the tool's timeout" }
}

pub fn under_open_silence_a_late_answer_is_brought_and_one_that_never_comes_raises_silent_test() -> Nil {
  use <- owned_test.run(60_000)
  // Under `Open` the plan's three reads are no bound: the credit of the stand-in slot of 3781
  // is brought in whichever read it comes while the clock (1 ms a read) is under the wait of
  // 10 ms, and a credit on the read where the clock reaches the wait is brought too, since
  // evidence is judged before time. With none by then the run raises `Silent`, not the
  // `Blocked` or stop the same absence is under `Final`.
  let open = open_for(wait_ms: open_wait_ms, step_ms: 1)
  let waiting_for = "3781: await the server's credit of a stand-in, slot 0"
  let credited =
    list.map([1, 2, 5, open_wait_ms - 1, open_wait_ms], fn(nth) {
      #(
        nth,
        "credit on read " <> int.to_string(nth),
        stand_in_run(silence: open, reads: credit_at_read(nth:)),
      )
    })
  list.each(credited, fn(row) { ended_at_the_turn_in(run: row.2, row: row.1) })
  let too_late =
    stand_in_run(silence: open, reads: credit_at_read(nth: open_wait_ms + 1))
  let never = stand_in_run(silence: open, reads: [])
  raised_silent(
    run: too_late,
    waiting_for:,
    row: "credit one read after the wait",
  )
  raised_silent(run: never, waiting_for:, row: "no credit")
  assert stand_in_acts(run: never) == [] as "the wait sent nothing for the slot"
  // The wait read ten times and no more: the credit on the tenth read is the last it brings,
  // and the run that gets none stops at the same read count.
  let assert [#(_, _, at_the_wait), ..] = list.reverse(credited)
  assert never.reads == at_the_wait.reads
    as "the wait that ran out read as often as the one the tenth read answered"
  assert too_late.reads == at_the_wait.reads
    as "the credit one read late was never read"
  // Past the landing the same wait raises as well: the quest is not set aside, and the
  // hook's list of quests set aside never holds it.
  with_3480_a_stand_in(fn(tables) {
    let past_the_landing = fn(credit_on_read) {
      let heard = process.new_subject()
      let run =
        run_past_the_landing_over(
          watching: Watching(..open, heard: recording(into: heard)),
          tables:,
          more: [],
          spawned: [],
          first: answering_the_accept_of_3480(credit_on_read:),
        )
      #(run, heard_so_far(heard:))
    }
    let #(silent, heard) = past_the_landing(None)
    raised_silent(
      run: silent,
      waiting_for: "3480: await the server's credit of a stand-in, slot 0",
      row: "no credit past the landing",
    )
    assert list.length(sent_of(run: silent, id: quest_accept.message_id)) == 1
      as "the accept of 3480 was sent once and no other quest's after it"
    assert list.all(heard, fn(call) {
      list.all(call.1, fn(aside) { aside.quest_id != 3480 })
    })
      as "the quest is not set aside"
    // A credit of slot 0 on the fifth read is brought, though the plan's three reads are
    // spent: the wait that raises is the one for slot 1.
    let #(late, _) = past_the_landing(Some(5))
    raised_silent(
      run: late,
      waiting_for: "3480: await the server's credit of a stand-in, slot 1",
      row: "slot 0 credited on the fifth read, none for slot 1",
    )
  })
}

/// The peer's `first` of a run past the landing in which the bot's own unit dies while it waits
/// for the credit of 3480's stand-in slot 0: the accept is told, the first read after it holds
/// what the server writes at a death (`dying`, no countdown), and the bot's 0x15a is answered
/// with the unit back and the credit of both slots. A death is the bot's own unit's, whatever
/// it waits for, so no step of the bot's is at fault.
fn dying_in_the_wait_for_3480() -> fn(tutorial_bot_support.Peer, List(Frame)) ->
  List(Frame) {
  let accepted = process.new_subject()
  let died = process.new_subject()
  let own = exile_unit()
  fn(_peer, sent: List(Frame)) {
    let accepts =
      list.any(sent, fn(frame) { frame.message_id == quest_accept.message_id })
    let chose =
      list.any(sent, fn(frame) {
        frame.message_id == choose_resurrection.message_id
      })
    case
      accepts,
      chose,
      tutorial_bot_support.count(of: accepted),
      tutorial_bot_support.count(of: died)
    {
      True, _, _, _ -> {
        process.send(accepted, Nil)
        [quest_plan_support.told(quest: 3480, state: 1)]
      }
      False, True, _, _ ->
        list.flatten([
          coming_back(own:),
          list.map([0, 1], fn(slot) {
            quest_plan_support.credited(
              quest: 3480,
              slot:,
              progress: quest_plan_support.done_progress(quest: 3480, slot:),
            )
          }),
        ])
      False, False, 1, 0 -> {
        process.send(died, Nil)
        dying(own:, cooldown_ms: 0)
      }
      False, False, _, _ -> []
    }
  }
}

/// 10527 with slots 0 to 3 credited, whose open slot 4 is the press of projector 73735
/// (QuestObjective 21325), over a peer that stands the projector beside the player and
/// answers its press with the confirmation and the 0x636 of the move.
fn projector_run(sources sources: quest_plan.Sources) -> PeerRun {
  let peer = tutorial_bot_support.scripted_peer(limit: socket_read.Open)
  tutorial_bot_support.write_frames(
    peer:,
    frames: tutorial_bot_support.standing_beside_the_player(
      unit_id: 0x2001,
      creature_id: 73_735,
    ),
  )
  let entry =
    list.append(
      tutorial_bot_support.entry_with(
        quest_id: 10_527,
        bag: tutorial_bot_support.medic_bag,
      ),
      list.map([0, 1, 2, 3], fn(slot) {
        quest_plan_support.credited(quest: 10_527, slot:, progress: 1)
      }),
    )
  run_over_peer(peer:, entry:, sources:, route_start: 10_527, answer: fn(sent) {
    case list.any(sent, fn(frame) { frame.message_id == 0x0097 }) {
      True -> {
        tutorial_bot_support.write_frames(peer:, frames: [
          message_support.encoded_frame(
            0x0636,
            client_control_granted.encode(ClientControlGranted(
              echo_value: 7,
              reset_movement: 0,
              unit_id: 1,
            )),
          ),
        ])
        [
          cast_frame.confirmed_frame(
            client_cast_id: 1,
            start: tutorial_bot_support.started(
              cast_id: 70,
              spell4_id: 86_744,
              root: 86_744,
              caster: 0x2001,
            ),
          ),
        ]
      }
      False -> []
    }
  })
}

/// A step that presses a creature is named by its quest, the creature pressed and its
/// slot: the words a failed real run reports as the last quest step the bot started.
/// 10527 with slots 0 and 1 credited opens slot 2 with the press of Creature2 73419
/// (QuestObjective 21324), which the peer stands beside the player and never answers.
pub fn a_press_step_that_changes_nothing_names_its_quest_creature_and_slot_test() -> Nil {
  use <- owned_test.run(20_000)
  let peer = tutorial_bot_support.scripted_peer(limit: socket_read.Open)
  tutorial_bot_support.write_frames(
    peer:,
    frames: tutorial_bot_support.standing_beside_the_player(
      unit_id: 0x2001,
      creature_id: 73_419,
    ),
  )
  let entry =
    list.append(
      tutorial_bot_support.entry_with(
        quest_id: 10_527,
        bag: tutorial_bot_support.medic_bag,
      ),
      list.map([0, 1], fn(slot) {
        quest_plan_support.credited(quest: 10_527, slot:, progress: 1)
      }),
    )
  let run =
    run_over_peer(
      peer:,
      entry:,
      sources: quest_plan_support.sources(),
      route_start: 10_527,
      answer: fn(_sent) { [] },
    )
  let assert Stuck(stuck) = run.ended
    as "the press is never confirmed, so the run is stuck at it"
  assert stuck.step == "10527: press 73419, slot 2"
    as {
      "the step names its quest, the creature pressed and its slot: "
      <> stuck.step
    }
}

pub fn a_projector_press_reports_the_landing_zone_test() -> Nil {
  use <- owned_test.run(20_000)
  let run = projector_run(sources: quest_plan_support.sources())
  let assert Stuck(_) = run.ended
    as "the run is stuck for the credit the peer never sends"
  let zone_reports =
    list.filter_map(run.sent, fn(frame) {
      case frame.message_id {
        0x063A -> Ok(world_zone_changed.decode(frame.body))
        _ -> Error(Nil)
      }
    })
  // WorldLocation2 51615, the landing of the projector (migration 0032), is in zone 5967.
  assert zone_reports
    == [
      Ok(WorldZoneChanged(
        old_world_zone_id: tutorial_bot_support.start_zone(),
        new_world_zone_id: 5967,
      )),
    ]
    as "the zone left and the zone entered"
  let terrain =
    list.filter_map(run.sent, fn(frame) {
      case frame.message_id {
        0x00F2 -> Ok(terrain_loaded.decode(frame.body))
        _ -> Error(Nil)
      }
    })
  assert list.last(terrain) == Ok(Ok(TerrainLoaded(world_zone_id: 5967)))
    as "the landing's terrain is reported after the zone"
  assert list.any(run.sent, fn(frame) { frame.message_id == 0x0635 })
    as "the control grant of the move is answered"
}

pub fn an_entry_that_grants_another_route_start_stops_with_the_quest_granted_test() -> Nil {
  use <- owned_test.run(10_000)
  // The caller expects 10521, the Dominion's first quest; the entry grants the Exile's 10513.
  let assert Ok(played) =
    tutorial_bot.play(
      game: tutorial_bot_support.peer_game(limit: socket_read.Open),
      have: <<>>,
      entry: tutorial_bot_support.entry_with(
        quest_id: 10_513,
        bag: tutorial_bot_support.medic_bag,
      ),
      env: tutorial_bot_support.env(spawns: None),
      route_start: 10_521,
      start_zone: tutorial_bot_support.start_zone(),
      until: tutorial_bot_support.never,
    )
    as "a stop is a played run"
  assert played.stopped == Some(stops.QuestGranted(quest_id: 10_513))
    as "the route's start is the caller's, not a constant of the bot"
}

pub fn a_stop_from_an_unhandled_kind_is_played_not_stuck_test() -> Nil {
  use <- owned_test.run(30_000)
  // No tutorial objective is of type 11 (cast a spell): QuestObjective 21286, the first
  // slot of 10518, is edited, and the entry grants 10518.
  fixture_tables.changed(
    table: "QuestObjective",
    id: 21_286,
    with: [#("type", Integer(11))],
    body: fn(tables) {
      let assert Ok(played) =
        tutorial_bot.play(
          game: tutorial_bot_support.peer_game(limit: socket_read.Open),
          have: <<>>,
          entry: tutorial_bot_support.entry_with(
            quest_id: 10_518,
            bag: tutorial_bot_support.medic_bag,
          ),
          env: tutorial_bot_support.env_with(
            spawns: None,
            sources: quest_plan_support.sources_over(tables:),
            advance: fn(_) { Nil },
            reading: fn(_, have) { #([], have) },
          ),
          route_start: 10_518,
          start_zone: tutorial_bot_support.start_zone(),
          until: tutorial_bot_support.never,
        )
        as "a slot with no action is a stop, a played run"
      assert played.stopped
        == Some(stops.Unplayable(quest_plan.UnhandledObjective(10_518, 0, 11)))
        as "the stop names the quest, the slot and the row's type"
    },
  )
}

pub fn the_ending_sends_no_turn_in_after_the_destination_is_entered_test() -> Nil {
  use <- owned_test.run(60_000)
  // Each faction's departure: Quest2 10528 and Terminal 73606 (Spell4 34680) for the Exile,
  // 10530 and Terminal 74773 (Spell4 50279) for the Dominion Cassian, whose Veteran start
  // WorldLocation2 42148 is the terminal's landing.
  list.each(
    [
      #(10_528, 73_606, 34_680, quest_plan_support.sources()),
      #(10_530, 74_773, 50_279, quest_plan_support.dominion_sources()),
    ],
    fn(row) {
      let #(quest, terminal, spell4_id, sources) = row
      the_ending_of(quest:, terminal:, spell4_id:, sources:)
    },
  )
}

fn the_ending_of(
  quest quest: Int,
  terminal terminal: Int,
  spell4_id spell4_id: Int,
  sources sources: quest_plan.Sources,
) -> Nil {
  let run =
    departure_run(
      quest:,
      terminal:,
      spell4_id:,
      sources:,
      landing: [],
      spawned: [terminal],
    )
  let assert Played(played) = run.ended
    as "the run ends at the destination, not stuck"
  assert played.stopped == None as "the run reached its landing"
  assert !list.any(run.sent, fn(frame) {
    frame.message_id == quest_turn_in.message_id
  })
    as "the departure quest is Achieved after the landing and is never turned in"
}

/// The departure of the quest at the terminal over a scripted peer: the yes counts the travel
/// and the choice, Achieves the quest, and enters the destination, whose own frames are
/// `landing` (written after its 0xAD and before its 0x1BC). `spawned` are the creatures the
/// bot knows a spawn of.
fn departure_run(
  quest quest: Int,
  terminal terminal: Int,
  spell4_id spell4_id: Int,
  sources sources: quest_plan.Sources,
  landing landing: List(Frame),
  spawned spawned: List(Int),
) -> PeerRun {
  departure_run_answering(
    watching: unwatched(),
    quest:,
    terminal:,
    spell4_id:,
    sources:,
    landing:,
    spawned:,
    first: fn(_, _) { [] },
  )
}

/// `departure_run` where `first` is asked about the peer and the messages the client sent
/// before the run's own answers: the frames it gives, when it gives any, are the reading, and
/// nothing else is answered then; it may write to the peer.
fn departure_run_answering(
  watching watching: Watching,
  quest quest: Int,
  terminal terminal: Int,
  spell4_id spell4_id: Int,
  sources sources: quest_plan.Sources,
  landing landing: List(Frame),
  spawned spawned: List(Int),
  first first: fn(tutorial_bot_support.Peer, List(Frame)) -> List(Frame),
) -> PeerRun {
  let peer = tutorial_bot_support.scripted_peer(limit: socket_read.Open)
  // The departures terminal stands beside the player (its landing is the bot's Veteran
  // landing).
  tutorial_bot_support.write_frames(
    peer:,
    frames: tutorial_bot_support.standing_beside_the_player(
      unit_id: 0x2002,
      creature_id: terminal,
    ),
  )
  let entry =
    list.append(
      tutorial_bot_support.entry_with(
        quest_id: quest,
        bag: tutorial_bot_support.medic_bag,
      ),
      [quest_plan_support.credited(quest:, slot: 0, progress: 1)],
    )
  // A regressed order would turn the quest in at its receivers (Creature2 53532 and 53533 for 10528, 53619 and 53620 for 10530); no
  // spawn holds them, so the run would stop with a missing creature rather than wait.
  let answered = fn(sent: List(Frame)) -> List(Frame) {
    let sent_ids = list.map(sent, fn(frame) { frame.message_id })
    case list.contains(sent_ids, 0x0097), list.contains(sent_ids, 0x0805) {
      True, _ -> [
        cast_frame.confirmed_frame(
          client_cast_id: 1,
          start: tutorial_bot_support.started(
            cast_id: 70,
            spell4_id:,
            root: spell4_id,
            caster: 0x2002,
          ),
        ),
      ]
      False, True -> {
        // The yes counts the travel and the choice, Achieves the quest, and enters the
        // destination.
        tutorial_bot_support.write_frames(
          peer:,
          frames: list.flatten([
            [
              quest_plan_support.credited(quest:, slot: 1, progress: 1),
              quest_plan_support.credited(quest:, slot: 2, progress: 1),
              quest_plan_support.told(quest:, state: 2),
              quest_plan_support.entered_world(),
            ],
            landing,
            list.map(chat_channel.joined(), chat.joined_frame),
          ]),
        )
        []
      }
      False, False -> {
        // The talk to the receiver in the landing (unit 0x2200) is answered with the
        // completion that its turn-in then reads.
        case talked_to(sent:, unit: 0x2200) {
          True -> [quest_plan_support.told(quest:, state: 3)]
          False -> []
        }
      }
    }
  }
  run_over_peer_until(
    spawns: Some(set.from_list(spawned)),
    peer:,
    entry:,
    sources:,
    route_start: quest,
    watching:,
    answer: fn(sent) {
      case first(peer, sent) {
        [] -> answered(sent)
        given -> given
      }
    },
  )
}

/// Whether the messages include a talk to the unit (0x07EA).
fn talked_to(sent sent: List(Frame), unit unit: Int) -> Bool {
  list.any(sent, fn(frame) {
    case interaction_request.decode(frame.body) {
      Ok(request) if frame.message_id == 0x07EA -> request.unit_id == unit
      _ -> False
    }
  })
}

/// The unit id of the Exile's own unit, as the entry's 0x262 holds it.
pub fn exile_unit() -> Int {
  game_client.unit_create_player_in(frames: tutorial_bot_support.entry_with(
    quest_id: 10_528,
    bag: tutorial_bot_support.medic_bag,
  )).unit_id
}

/// The frames the landing of the Exile's departure writes that the bot answers: the player's
/// 0x262, the control grant (0x636, echo 9), the receiver of 10528 (Creature2 53532, unit
/// 0x2200) and the giver of 3480 (Creature2 11061, unit 0x2300) standing beside the player.
fn exile_landing() -> List(Frame) {
  let assert [player, ..] =
    tutorial_bot_support.entry_with(
      quest_id: 10_528,
      bag: tutorial_bot_support.medic_bag,
    )
    as "the entry starts with the player's 0x262"
  [
    player,
    message_support.encoded_frame(
      0x0636,
      client_control_granted.encode(ClientControlGranted(
        echo_value: 9,
        reset_movement: 0,
        unit_id: 1,
      )),
    ),
    ..list.append(
      tutorial_bot_support.standing_beside_the_player(
        unit_id: 0x2200,
        creature_id: 53_532,
      ),
      tutorial_bot_support.standing_beside_the_player(
        unit_id: 0x2300,
        creature_id: 11_061,
      ),
    )
  ]
}

/// The run of the Exile's departure with a zone family, over the landing's frames, in which
/// nothing answers the turn-in.
fn run_past_the_exile_landing() -> PeerRun {
  run_past_the_landing_with(more: [], spawned: [])
}

/// `run_past_the_exile_landing` where the landing's frames go on with `more` (a quest the
/// server told, a creature beside the player) and the bot knows a spawn of these creatures
/// besides the terminal, the receiver and the giver of 3480.
fn run_past_the_landing_with(
  more more: List(Frame),
  spawned spawned: List(Int),
) -> PeerRun {
  run_past_the_landing_answering(
    more:,
    spawned:,
    first: fn(_, _) { [] },
    watching: unwatched(),
  )
}

/// `run_past_the_landing_with` where `first` is asked about the peer and the messages the
/// client sent before the run's own answers (`departure_run_answering`).
fn run_past_the_landing_answering(
  watching watching: Watching,
  more more: List(Frame),
  spawned spawned: List(Int),
  first first: fn(tutorial_bot_support.Peer, List(Frame)) -> List(Frame),
) -> PeerRun {
  run_past_the_landing_over(
    watching:,
    tables: fixture_tables.shared(),
    more:,
    spawned:,
    first:,
  )
}

/// `run_past_the_landing_answering` over these tables.
fn run_past_the_landing_over(
  watching watching: Watching,
  tables tables: store.Tables,
  more more: List(Frame),
  spawned spawned: List(Int),
  first first: fn(tutorial_bot_support.Peer, List(Frame)) -> List(Frame),
) -> PeerRun {
  departure_run_answering(
    watching:,
    quest: 10_528,
    terminal: 73_606,
    spell4_id: 34_680,
    sources: quest_plan_support.zone_sources_over(
      tables:,
      spawned: quest_plan_support.everyone_spawned(tables:),
    ),
    landing: list.append(exile_landing(), more),
    spawned: list.append([73_606, 53_532, 11_061], spawned),
    first:,
  )
}

/// The messages of an id the client sent, in order.
pub fn sent_of(run run: PeerRun, id id: Int) -> List(Frame) {
  list.filter(run.sent, fn(frame) { frame.message_id == id })
}

/// The echo values of the 0x635 the client sent, in order.
pub fn echoes_of(run run: PeerRun) -> List(Int) {
  list.map(sent_of(run:, id: client_control_echoed.message_id), fn(frame) {
    let assert Ok(echoed) = client_control_echoed.decode(frame.body)
      as "0x635 decodes"
    echoed.echo_value
  })
}

pub fn the_bot_enters_the_landing_like_the_first_world_test() -> Nil {
  use <- owned_test.run(60_000)
  // The entry's answer is 0x635 for the 0x636 and the first 0xF2 of the zone
  // (`entered`); the landing's frames are answered the same way, once the departure's
  // 0x01BC is read, and the bot goes on in the landing zone, WorldZone 648 of the
  // Exile's Northern Wilds (`quest_plan.zone_family`).
  let run = run_past_the_exile_landing()
  let assert Played(played) = run.ended
    as "the run goes on to its end, not a failure"
  assert echoes_of(run:) == [5, 9]
    as "the entry's 0x636 is answered with 5, the landing's with 9"
  let zones =
    list.map(sent_of(run:, id: 0x00F2), fn(frame) {
      let assert Ok(loaded) = terrain_loaded.decode(frame.body)
        as "0xF2 decodes"
      loaded.world_zone_id
    })
  assert list.last(zones) == Ok(648)
    as "the landing's terrain is the landing zone's"
  assert list.length(sent_of(run:, id: quest_turn_in.message_id)) == 1
    as "the bot turned the departure quest in at the receiver standing in the landing"
  assert played.stopped == None
    as "past the turn-in nothing answers the next accept and no other quest's giver has a spawn: each is set aside, so the run finishes"
  assert played.aside != [] as "the quests the bot could not play are recorded"
  // With no zone family the run ends at the departure and sends none of it.
  let ended = {
    let run =
      departure_run(
        quest: 10_528,
        terminal: 73_606,
        spell4_id: 34_680,
        sources: quest_plan_support.sources(),
        landing: exile_landing(),
        spawned: [73_606],
      )
    #(sent_of(run:, id: 0x0635), sent_of(run:, id: 0x00F2))
  }
  assert list.length(ended.0) == 1 && list.length(ended.1) == 1
    as "a run that ends at the departure answers only the entry's 0x636 and loads only the entry's terrain"
}

pub fn a_stop_that_names_a_quest_sets_it_aside_with_a_kind_and_one_that_names_the_bot_ends_the_run_with_none_test() -> Nil {
  use <- owned_test.run(5000)
  // Each stop is the end of a halt. The first four are about what a quest needs (a creature
  // with no spawn, none standing at its spawns, a step the quest's own objective cannot
  // carry out, a quest or slot the tables give no action for): the quest is set aside under
  // the kind of the stop, and a plan's stop carries the kind of its own reason, as
  // `quest_plan.passing_a_stop` gives it. The rest are about the bot's unit, loadout or fight,
  // which every later quest would meet again: a death refuses every press after it, so setting
  // a quest aside for it would set every later quest aside, and the same holds for a unit that
  // dies again and again or that no choice of the server's offer brings back. A plan's stop that
  // names no quest (nothing left to take, an accept check that cannot be made) ends the run,
  // and so does a turret step the bot's clock cannot play: a later quest would meet the same one.
  let killer = Some(stops.Killer(unit_id: 584, creature_id: Some(51_126)))
  let rows = [
    #(
      stops.MissingSpawn(creature_id: 26_072),
      Some(aside_kind.NoSpawnRow),
      "a creature with no spawn row",
    ),
    #(
      stops.NoUnitStands(creature_ids: [26_072, 26_199]),
      Some(aside_kind.NoUnitStands),
      "no unit of the creatures stands in sight",
    ),
    #(
      stops.StuckAfterTheLanding(
        step: "3480: accept from 11061",
        reason: "the accept of quest 3480 gave no quest state",
      ),
      Some(aside_kind.StuckAfterTheLanding),
      "a step that could not go on and names no evidence",
    ),
    #(
      stops.Unplayable(reason: quest_plan.NoGiver(quest_id: 3667)),
      Some(aside_kind.NoGiver),
      "a plan's stop carries its reason's kind: a quest with no giver",
    ),
    #(
      stops.Unplayable(reason: quest_plan.UnhandledObjective(
        quest_id: 5626,
        slot: 0,
        type_number: 11,
      )),
      Some(aside_kind.UnhandledObjective),
      "a plan's stop carries its reason's kind: a slot of type 11",
    ),
    #(
      stops.Unplayable(reason: quest_plan.NoNextQuest),
      None,
      "a plan's stop that names no quest ends the run",
    ),
    #(
      stops.Unplayable(reason: quest_plan.UnreadableCheck(why: "no Quest2 row")),
      None,
      "a plan's stop that names no quest ends the run",
    ),
    #(
      stops.PressRefusedDead(client_cast_id: 3, results: [57], killer:),
      None,
      "the bot's unit was dead",
    ),
    #(
      stops.RepeatedDeath(quest_id: Some(3480), deaths: 3, killer:),
      None,
      "the bot's unit died again and again",
    ),
    #(
      stops.NoChoiceOffered(choices: 4),
      None,
      "no choice of the server's offer brings the unit back",
    ),
    #(
      stops.ChoiceRefused(choice: 1, offered: 3, frame_count: 2),
      None,
      "the unit stayed dead after a choice",
    ),
    #(
      stops.PressRefused(client_cast_id: 3, results: [14]),
      None,
      "a press the server refused",
    ),
    #(
      stops.NoFightingAbility(error: fight_plan.NoKiller(bag: [#(0, 1)])),
      None,
      "the loadout holds no ability to kill with",
    ),
    #(
      stops.QuestGranted(quest_id: 10_521),
      None,
      "the entry granted the other faction's quest",
    ),
    #(
      stops.ChargeNotBroken(client_cast_id: 4, struck: [0x3001]),
      None,
      "the turret's charge was not broken",
    ),
    #(
      stops.TurretFlowNotOnARealClock(creature_id: 73_494),
      None,
      "the bot's run cannot be played on this clock, so every later quest would meet the same step",
    ),
  ]
  list.each(rows, fn(row) {
    let #(stop, expected, why) = row
    assert stops.sets_quest_aside(stop:) == expected
      as { "the halt of: " <> stops.describe(stop:) <> " (" <> why <> ")" }
  })
}

pub fn a_turn_in_with_no_spawned_receiver_sets_the_quest_aside_and_the_run_goes_on_test() -> Nil {
  use <- owned_test.run(60_000)
  // Quest2 5868 has four receivers (Creature2 26072, 26199, 26200 and 30240, by
  // `Creature2.questIdReceive`); the bot knows a spawn of none. The quest is Achieved when the
  // landing is entered (QuestObjective 19084 is optional, flags 0x28 holds 0x20).
  let tables = fixture_tables.shared()
  let run =
    departure_run(
      quest: 10_528,
      terminal: 73_606,
      spell4_id: 34_680,
      sources: quest_plan_support.zone_sources_over(
        tables:,
        spawned: quest_plan_support.everyone_spawned(tables:),
      ),
      landing: list.append(exile_landing(), [
        quest_plan_support.told(quest: 5868, state: 2),
      ]),
      spawned: [73_606, 53_532, 11_061],
    )
  let assert Played(played) = run.ended as "the run goes on, it does not fail"
  assert played.stopped == None
    as "a receiver with no spawn names its quest: no stop ends the run"
  let assert [first, ..] = played.aside as "the quest is set aside"
  assert first
    == quest_plan.Aside(
      quest_id: 5868,
      slot: None,
      kind: aside_kind.NoSpawnRow,
      reason: stops.describe(stop: stops.MissingSpawn(creature_id: 26_072)),
    )
    as "with the words of the stop that names the first receiver"
  let turned_in =
    list.map(sent_of(run:, id: quest_turn_in.message_id), fn(frame) {
      let assert Ok(turned) = quest_turn_in.decode(frame.body)
        as "0x35D decodes"
      turned.quest_id
    })
  assert turned_in == [10_528]
    as "the departure quest was turned in at its receiver and 5868 was not"
  let accepted =
    list.map(sent_of(run:, id: quest_accept.message_id), fn(frame) {
      let assert Ok(accept) = quest_accept.decode(frame.body) as "0x35B decodes"
      accept.quest_id
    })
  assert list.first(accepted) == Ok(3480)
    as "the next action is the accept of the zone's lowest quest, which the peer received"
}

pub fn a_stuck_step_past_the_landing_is_set_aside_and_one_before_it_fails_test() -> Nil {
  use <- owned_test.run(60_000)
  // Before the landing a step that changes nothing is a failed run (`Stuck`).
  let assert Stuck(stuck) = first_visit_run().ended
    as "a blocked step before the landing fails the run"
  assert string.contains(stuck.reason, "brought no relevant change")
  // Past it the same kind of step, the accept of 3480 (the lowest quest the zone offers) at
  // its giver that nothing answers with a quest state, names its quest: it is set aside with
  // the step and its reason, and the run goes on to the quests it is offered next. Only 11061
  // has a spawn the bot knows, so the others end at a giver with none and are set aside too:
  // nothing is left and the run is finished, not stopped.
  let run = run_past_the_exile_landing()
  let assert Played(played) = run.ended
    as "a blocked step past the landing does not fail the run"
  assert played.stopped == None
    as "the quests the zone offers were all set aside: the run finished"
  let assert [first, ..] = played.aside
    as "the blocked accept of 3480 is the first quest set aside"
  assert first.quest_id == 3480
  assert first.slot == None as "an accept names no slot"
  assert string.starts_with(first.reason, "stuck at 3480: accept from 11061")
    as { "the entry names the step: " <> first.reason }
  assert string.contains(first.reason, "gave no quest state")
    as { "and the reason: " <> first.reason }
}

pub fn a_played_run_carries_the_refusals_of_its_final_log_test() -> Nil {
  use <- owned_test.run(60_000)
  // The run past the Exile's landing (`run_past_the_exile_landing`) ends with 3480 set aside:
  // its accept at 11061 is never answered. The run holds where each Quest2 quest stands to its
  // final log: 3480 is offered although it is set aside, 3479 (whose Prerequisite row never
  // holds) is refused with code 12, 3487 (level 2) with code 3, and 5855, a quest of the
  // Dominion's zone, is outside the family.
  let run = run_past_the_exile_landing()
  let assert Played(played) = run.ended
    as "the run goes on to its end, not a failure"
  let assert Ok(refusals) = played.refusals
    as "the final log's checks are all readable"
  assert list.map(played.aside, fn(aside) { aside.quest_id }) != []
    as "the run set quests aside"
  assert list.contains(refusals.offered, 3480)
    as "3480 is offered, though the bot set it aside"
  assert list.contains(refusals.refused, quest_plan.Declined(3479, 12))
  assert list.contains(refusals.refused, quest_plan.Declined(3487, 3))
  assert list.contains(refusals.outside, 5855)
  assert quest_plan.counted(refusals:)
    == list.length(quest2.all(fixture_tables.shared()))
    as "each Quest2 row is in one group"
}

pub fn the_turret_fight_consumes_its_guard_data_test() -> Nil {
  use <- owned_test.run(60_000)
  // The first wait of a turret fight is the attack tick: the injected record's interval is
  // what the clock moves by (the peer writes no charge, so the run ends there).
  let waits_of = fn(interval_ms) {
    let run = turret_run_before_the_landing(watching: unwatched(), interval_ms:)
    let assert Stuck(stuck) = run.ended
      as "no charge came, so the fight cannot go on"
    assert string.contains(stuck.reason, "opened no charge")
      as { "the fight waited for the charge: " <> stuck.reason }
    run.advances
  }
  assert waits_of(3000) == [3000] as "the interval of migration 0029's row"
  assert waits_of(2500) == [2500] as "the interval of the injected record"
  // The presses that fit in an opening are the injected opening's: a shorter opening
  // holds fewer of them.
  let assert Ok(plan) =
    fight_plan.plan(
      bag: tutorial_bot_support.medic_bag,
      rows: tutorial_bot_support.fight_rows(),
    )
    as "the Medic's bag plans"
  let #(long_presses, long_used) =
    turrets.opening_presses(
      opening_ms: 15_000,
      interrupter: plan.interrupter,
      killer: plan.killer,
    )
  let #(short_presses, short_used) =
    turrets.opening_presses(
      opening_ms: 6000,
      interrupter: plan.interrupter,
      killer: plan.killer,
    )
  assert short_presses < long_presses && short_used < long_used
    as "an opening of 6 s holds fewer presses than one of 15 s"
  assert long_used <= 15_000 || long_presses == 1
    as "the presses fit in the opening unless one press is all that can be made"
  // The activation of a projector waits the cooldown of its own spell: SpellCoolDown 100
  // edited from 1500 to 1750.
  fixture_tables.changed(
    table: "SpellCoolDown",
    id: 100,
    with: [#("cooldownTime", Integer(1750))],
    body: fn(tables) {
      let run = projector_run(sources: quest_plan_support.sources_over(tables:))
      assert list.take(run.advances, 2) == [1750, 1000]
        as "the cooldown is the table's: then the creature's cast time"
    },
  )
  assert list.take(
      projector_run(sources: quest_plan_support.sources()).advances,
      2,
    )
    == [1500, 1000]
    as "SpellCoolDown 100 holds 1500 and Creature2 73735's cast time is 1000"
}

/// The advances of a fight against a turret whose opening is the Spell4 85472 record of
/// `tables`: its charge (cast 50) is open when the fight starts, the interrupting press is
/// answered with the broken charge, and the turret is never killed, so the fight waits out
/// the opening.
fn opening_waits_over(tables tables: store.Tables) -> List(Int) {
  let peer = tutorial_bot_support.scripted_peer(limit: socket_read.Open)
  let turret = 0x3001
  tutorial_bot_support.write_frames(peer:, frames: [
    unit_target_frame(unit_id: turret, target_unit_id: 1),
  ])
  let entry =
    list.flatten([
      tutorial_bot_support.entry_with(
        quest_id: 10_518,
        bag: tutorial_bot_support.medic_bag,
      ),
      list.map([#(0, 5), #(1, 1), #(2, 1), #(3, 1)], fn(credit) {
        quest_plan_support.credited(
          quest: 10_518,
          slot: credit.0,
          progress: credit.1,
        )
      }),
      tutorial_bot_support.standing_beside_the_player(
        unit_id: turret,
        creature_id: 73_494,
      ),
      [
        cast_frame.started_frame(start: tutorial_bot_support.started(
          cast_id: 60,
          spell4_id: 85_474,
          root: 85_474,
          caster: turret,
        )),
        cast_frame.started_frame(start: tutorial_bot_support.started(
          cast_id: 50,
          spell4_id: 85_469,
          root: 85_469,
          caster: turret,
        )),
      ],
    ])
  let answered = process.new_subject()
  let own =
    tutorial_bot_support.started(
      cast_id: 70,
      spell4_id: interrupter_spell4,
      root: interrupter_spell4,
      caster: player,
    )
  let broken = [
    cast_frame.confirmed_frame(client_cast_id: 1, start: own),
    cast_frame.started_frame(start: own),
    cast_frame.started_frame(start: tutorial_bot_support.started(
      cast_id: 71,
      spell4_id: 140_382,
      root: interrupter_spell4,
      caster: player,
    )),
    cast_frame.immunity_logged_frame(
      caster_unit_id: player,
      unit_id: turret,
      spell4_id: Spell4Id(interrupter_spell4),
    ),
    ..the_break()
  ]
  let run =
    run_over_peer_until(
      spawns: None,
      peer:,
      entry:,
      sources: quest_plan.Sources(
        ..quest_plan_support.sources_over(tables:),
        kinds: quest_plan_support.kinds_over(tables:, interval_ms: 3000),
      ),
      route_start: 10_518,
      watching: Watching(..unwatched(), socket_in_settled: False),
      answer: fn(sent) {
        let pressed = list.any(sent, fn(frame) { frame.message_id == 0x009A })
        let answered_before =
          already_there.look(
            from: answered,
            because: "this answer sent the flag itself, in this process",
          )
        // The killer's press is read to the server's pongs 1 and 3, which the peer writes for each press.
        case pressed {
          True ->
            tutorial_bot_support.write_frames(peer:, frames: [
              Frame(message_id: 0x0001, body: <<1>>),
              Frame(message_id: 0x0001, body: <<3>>),
            ])
          False -> Nil
        }
        case pressed, answered_before {
          True, Error(Nil) -> {
            process.send(answered, Nil)
            broken
          }
          True, Ok(Nil) -> {
            process.send(answered, Nil)
            // The killer's press strikes the turret and leaves it standing.
            [go_of(cast_id: 90, units: [turret])]
          }
          False, Ok(Nil) -> {
            process.send(answered, Nil)
            []
          }
          False, Error(Nil) -> []
        }
      },
    )
  let assert Stuck(_) = run.ended as "the turret is never killed"
  run.advances
}

pub fn the_opening_of_a_turret_fight_is_the_loaded_records_test() -> Nil {
  use <- owned_test.run(60_000)
  // Spell4Effects 224716, the Proxy of Spell4 85472 that puts the guard back, has delayTime
  // 15000 (read with `table_rows`): the advances of the fight sum to the opening: the interrupter's
  // landing and linger, each press, and the wait for the guard's return that is the rest.
  let opening_of = fn(tables) { int.sum(opening_waits_over(tables:)) }
  assert opening_of(fixture_tables.shared()) == 15_000
    as "the interrupter's landing, its linger, the presses and the rest fill the opening"
  fixture_tables.changed(
    table: "Spell4Effects",
    id: 224_716,
    with: [#("delayTime", Integer(9000))],
    body: fn(tables) {
      assert opening_of(tables) == 9000
        as "the clock runs the record's opening, not a constant"
    },
  )
}

/// What the peer of `recharge_run` has done: the bot's clock, the clock at each
/// interrupting press (the latest first) and which of the turret's later casts are written.
type Recharging {
  Recharging(clock: Int, pressed: List(Int), returned: Bool, recharged: Bool)
}

/// A value this process holds between the calls of a run's functions: its read and its change.
fn held(initial: a) -> #(fn() -> a, fn(fn(a) -> a) -> Nil) {
  let cell = process.new_subject()
  process.send(cell, initial)
  let taken = fn() {
    let assert Ok(value) =
      already_there.look(
        from: cell,
        because: "this process sent the value itself",
      )
    value
  }
  let read = fn() {
    let value = taken()
    process.send(cell, value)
    value
  }
  #(read, fn(change) { process.send(cell, change(taken())) })
}

/// The frames that answer an interrupting press of the turret's `charge` under its `guard`,
/// as the server's casts `cast_id` and the child after it.
fn interrupted(
  client_cast_id client_cast_id: Int,
  cast_id cast_id: Int,
  charge charge: Int,
  guard guard: Int,
) -> List(Frame) {
  list.flatten([
    press_cast_as(client_cast_id:, cast_id:),
    [
      cast_frame.immunity_logged_frame(
        caster_unit_id: player,
        unit_id: turret,
        spell4_id: Spell4Id(interrupter_spell4),
      ),
    ],
    break_of(charge:, guard:),
  ])
}

/// The route's run from a creation against a turret that stays standing, on a clock that is
/// the sum of the run's moves. The first interrupting press breaks the charge (cast 50). The
/// killer's strike leaves the turret up, which then casts its guard anew (61) and charges
/// (51) long before the interrupter has recharged, and charges again (53) 2000 ms after it
/// has. With `hunting`, the route first hunts a battle beast beside the player, with a saved
/// bar. Gives the clock at each interrupting press, in order, the clock at the hunt's press
/// and the charges the peer broke.
fn recharge_run(
  plan plan: fight_plan.Plan,
  hunting hunting: Bool,
) -> #(List(Int), List(Int), PeerRun) {
  let hunted = process.new_subject()
  let hunt_clocks = process.new_subject()
  let beast = case hunting {
    True ->
      tutorial_bot_support.standing_beside_the_player(
        unit_id: 0x2001,
        creature_id: battle_beast,
      )
    False -> []
  }
  let peer = tutorial_bot_support.scripted_peer(limit: socket_read.Open)
  // The hunt's press is read to the server's pong 1, on the socket before the run and ahead
  // of the turret's aggro.
  case hunting {
    True -> pongs(peer:, presses: 1)
    False -> Nil
  }
  tutorial_bot_support.write_frames(peer:, frames: [
    unit_target_frame(unit_id: turret, target_unit_id: 1),
  ])
  let cast = fn(cast_id, spell4_id) {
    cast_frame.started_frame(start: tutorial_bot_support.started(
      cast_id:,
      spell4_id:,
      root: spell4_id,
      caster: turret,
    ))
  }
  let entry =
    list.flatten([
      tutorial_bot_support.entry_with(
        quest_id: 10_518,
        bag: tutorial_bot_support.medic_bag,
      ),
      list.map([#(0, 5), #(1, 1), #(2, 1), #(3, 1)], fn(credit) {
        quest_plan_support.credited(
          quest: 10_518,
          slot: credit.0,
          progress: credit.1,
        )
      }),
      tutorial_bot_support.standing_beside_the_player(
        unit_id: turret,
        creature_id: 73_494,
      ),
      beast,
      [cast(60, 85_474), cast(50, 85_469)],
    ])
  let #(state, change) =
    held(Recharging(clock: 0, pressed: [], returned: False, recharged: False))
  let answer = fn(sent: List(Frame)) {
    let presses =
      list.filter_map(sent, fn(frame) {
        case frame.message_id == 0x009A {
          True -> cast_ability.decode(frame.body) |> result.replace_error(Nil)
          False -> Error(Nil)
        }
      })
    case presses {
      [] -> Nil
      _ ->
        case hunting && tutorial_bot_support.count(of: hunted) == 0 {
          True -> Nil
          False ->
            tutorial_bot_support.write_frames(peer:, frames: [
              Frame(message_id: 0x0001, body: <<1>>),
              Frame(message_id: 0x0001, body: <<3>>),
            ])
        }
    }
    let saves =
      list.filter(sent, fn(frame) { frame.message_id == 0x00B1 })
      |> list.map(fn(_) { saved_with(result: 1) })
    let answered =
      list.flat_map(presses, fn(press) {
        let now = state()
        // The hunt's press is the first of the run, and kills the beast.
        use <- bool.lazy_guard(
          when: hunting && tutorial_bot_support.count(of: hunted) == 0,
          return: fn() {
            process.send(hunted, Nil)
            process.send(hunt_clocks, now.clock)
            [
              tutorial_bot_support.confirmed_press(
                client_cast_id: press.client_cast_id,
                spell4_id: 42_352,
              ),
              go_of(cast_id: 90, units: [0x2001]),
              tutorial_bot_support.death(unit_id: 0x2001, dead: 1),
            ]
          },
        )
        case press.bag_index == plan.interrupter.bag_index, now.pressed {
          True, earlier -> {
            change(fn(run) {
              Recharging(..run, pressed: [now.clock, ..run.pressed])
            })
            case earlier {
              [] ->
                interrupted(
                  client_cast_id: press.client_cast_id,
                  cast_id: 70,
                  // After a hunt the bot waits past charge 50 for the next.
                  charge: case hunting {
                    True -> 53
                    False -> 50
                  },
                  guard: 60,
                )
              _ ->
                interrupted(
                  client_cast_id: press.client_cast_id,
                  cast_id: 72,
                  charge: 53,
                  guard: 61,
                )
            }
          }
          False, _ -> {
            let strike = [go_of(cast_id: 90, units: [turret])]
            case now.returned {
              True -> strike
              False -> {
                change(fn(run) { Recharging(..run, returned: True) })
                list.append(strike, [cast(61, 85_474), cast(51, 85_469)])
              }
            }
          }
        }
      })
    let answered = list.append(saves, answered)
    let now = state()
    let new_charge = fn() {
      change(fn(run) { Recharging(..run, recharged: True) })
      list.append(answered, [
        cast_frame.finished_frame(cast_id: 51),
        cast(53, 85_469),
      ])
    }
    case now.pressed, now.recharged {
      // The hunt's press is at the run's start, so 27 s on the stun has recharged.
      [], False if hunting ->
        case now.clock >= 27_000 {
          True -> new_charge()
          False -> answered
        }
      [first], False ->
        case now.clock >= first + plan.interrupter.wait_ms + 2000 {
          True -> new_charge()
          False -> answered
        }
      _, _ -> answered
    }
  }
  let tables = fixture_tables.shared()
  let turned = process.new_subject()
  let route =
    bot_state.Route(
      turn: fn(standing) {
        case hunting && tutorial_bot_support.count(of: turned) == 0 {
          True -> {
            process.send(turned, Nil)
            bot_state.HuntOne([battle_beast])
          }
          False -> quests_only(standing)
        }
      },
      moved: fn(_, _) { None },
      left: fn(_, _) { Nil },
    )
  let base = case hunting {
    True -> wilds_sources([battle_beast])
    False -> quest_plan_support.sources_over(tables:)
  }
  let run =
    run_playing_over_peer(
      spawns: None,
      peer:,
      sources: quest_plan.Sources(
        ..base,
        kinds: quest_plan_support.kinds_over(tables:, interval_ms: 3000),
      ),
      watching: Watching(
        ..unwatched(),
        socket_in_settled: False,
        passing: fn(ms) {
          change(fn(run) { Recharging(..run, clock: run.clock + ms) })
        },
      ),
      answer:,
      playing: fn(env) {
        tutorial_bot.play_route(
          game: peer.game,
          have: <<>>,
          entry:,
          env: bot_state.Env(..env, now: fn() { state().clock }),
          start_zone: tutorial_bot_support.start_zone(),
          begin: tutorial_bot.FromCreation(route_start: 10_518),
          route:,
        )
      },
    )
  #(
    list.reverse(state().pressed),
    already_there.drained(
      from: hunt_clocks,
      because: "the hunt's press was answered in this process",
    ),
    run,
  )
}

pub fn a_routes_interrupting_press_waits_out_the_recharge_and_takes_a_new_charge_test() -> Nil {
  use <- owned_test.run(60_000)
  let assert Ok(plan) =
    fight_plan.plan(
      bag: tutorial_bot_support.medic_bag,
      rows: tutorial_bot_support.fight_rows(),
    )
    as "the Medic's bag plans"
  // Spell4 85472's opening lasts 15000 ms, so the turret's next charge comes while the
  // interrupter still recharges.
  assert plan.interrupter.wait_ms > 20_000
    as "the interrupter's row holds a recharge longer than the opening"
  let #(pressed, _, run) = recharge_run(plan:, hunting: False)
  let assert [first, second] = pressed
    as { "two interrupting presses: " <> string.inspect(run.ended) }
  assert second - first >= plan.interrupter.wait_ms
    as { "the recharge is waited out: " <> int.to_string(second - first) }
  // The new charge (53) is the one broken: the charge (51) that opened meanwhile is let go.
  let assert Stuck(stuck) = run.ended as "the turret is never killed"
  assert string.contains(stuck.reason, "cast no guard anew")
    as { "the second opening was pressed out: " <> stuck.reason }
}

pub fn a_routes_turret_waits_out_the_recharge_of_a_stun_its_fight_pressed_test() -> Nil {
  use <- owned_test.run(60_000)
  let assert Ok(plan) =
    fight_plan.plan(
      bag: tutorial_bot_support.medic_bag,
      rows: tutorial_bot_support.fight_rows(),
    )
    as "the Medic's bag plans"
  // The interrupter is Paralytic Surge (Spell4Base 26543), which the bar's turn rule presses
  // in a fight too; its recharge (`Spell4.spellCoolDown`) is one for both presses.
  let #(pressed, hunted, run) = recharge_run(plan:, hunting: True)
  let assert [hunt] = hunted as { "one hunt: " <> string.inspect(run.ended) }
  let assert [first, ..] = pressed
    as { "an interrupting press: " <> string.inspect(run.ended) }
  assert first - hunt >= 25_000
    as { "the fight's recharge is waited out: " <> int.to_string(first - hunt) }
}

/// The 0x908 that targets the unit `target_unit_id` from the unit, at threat 1: a creature's
/// aggro on a player.
fn unit_target_frame(
  unit_id unit_id: Int,
  target_unit_id target_unit_id: Int,
) -> Frame {
  let assert Ok(body) =
    unit_target.encode(UnitTarget(unit_id:, target_unit_id:, threat: 1))
    as "0x908 encodes"
  Frame(message_id: 0x0908, body:)
}

/// The body of the 0x262 the server sent the bot for its own ghost after the bot died: unit
/// 0x100001, type 23 (`unit_id_range.ghost_unit_id`), as the bot measure's Exile runs read it.
const ghost_body = <<
  1,
  0,
  16,
  0,
  87,
  0,
  0,
  0,
  0,
  0,
  0,
  0,
  64,
  0,
  192,
  160,
  5,
  80,
  6,
  64,
  6,
  0,
  2,
  16,
  5,
  80,
  7,
  16,
  66,
  0,
  0,
  0,
  0,
  0,
  0,
  0,
  0,
  0,
  0,
  220,
  0,
  0,
  192,
  31,
  1,
  0,
  192,
  159,
  1,
  0,
  192,
  31,
  2,
  0,
  192,
  159,
  2,
  0,
  192,
  31,
  3,
  0,
  192,
  159,
  3,
  0,
  192,
  31,
  4,
  0,
  192,
  159,
  4,
  0,
  192,
  31,
  5,
  0,
  192,
  159,
  5,
  0,
  192,
  31,
  6,
  0,
  192,
  159,
  6,
  0,
  192,
  31,
  7,
  0,
  192,
  159,
  7,
  0,
  192,
  31,
  8,
  0,
  192,
  159,
  8,
  0,
  192,
  31,
  9,
  0,
  192,
  159,
  9,
  0,
  192,
  31,
  10,
  0,
  192,
  159,
  10,
  0,
  192,
  31,
  11,
  0,
  192,
  159,
  11,
  0,
  192,
  31,
  12,
  0,
  192,
  159,
  12,
  0,
  192,
  31,
  13,
  0,
  192,
  159,
  13,
  0,
  192,
  31,
  14,
  0,
  192,
  159,
  14,
  0,
  192,
  31,
  15,
  0,
  192,
  159,
  15,
  0,
  192,
  31,
  16,
  0,
  192,
  159,
  16,
  0,
  192,
  31,
  17,
  0,
  192,
  159,
  17,
  0,
  192,
  31,
  18,
  0,
  192,
  159,
  18,
  0,
  192,
  31,
  19,
  0,
  192,
  159,
  19,
  0,
  192,
  31,
  20,
  0,
  192,
  159,
  20,
  0,
  192,
  31,
  21,
  0,
  192,
  159,
  21,
  0,
  192,
  31,
  22,
  0,
  192,
  159,
  22,
  0,
  192,
  31,
  23,
  0,
  192,
  31,
  0,
  0,
  32,
  60,
  2,
  0,
  0,
  0,
  212,
  36,
  2,
  0,
  132,
  208,
  58,
  23,
  44,
  42,
  154,
  133,
  33,
  54,
  160,
  50,
  45,
  230,
  182,
  31,
  146,
  127,
  0,
  0,
  0,
  0,
  0,
  0,
  0,
  0,
  64,
  28,
  0,
  0,
  174,
  17,
  1,
  0,
  174,
  17,
  41,
  0,
  0,
  232,
  17,
  1,
  0,
  232,
  17,
  141,
  0,
  64,
  44,
  13,
  1,
  64,
  44,
  13,
  145,
  0,
  0,
  123,
  9,
  1,
  0,
  123,
  9,
  153,
  0,
  0,
  32,
  13,
  1,
  0,
  32,
  13,
  157,
  0,
  0,
  0,
  254,
  0,
  0,
  0,
  254,
  164,
  0,
  0,
  132,
  15,
  1,
  0,
  132,
  15,
  169,
  0,
  0,
  232,
  13,
  1,
  0,
  232,
  13,
  149,
  53,
  51,
  51,
  245,
  52,
  51,
  51,
  245,
  152,
  53,
  51,
  51,
  245,
  52,
  51,
  51,
  245,
  52,
  2,
  0,
  0,
  254,
  0,
  0,
  0,
  254,
  56,
  2,
  0,
  0,
  254,
  0,
  0,
  0,
  254,
  60,
  2,
  0,
  0,
  254,
  0,
  0,
  0,
  254,
  188,
  2,
  0,
  128,
  252,
  0,
  0,
  128,
  252,
  192,
  106,
  102,
  102,
  248,
  104,
  102,
  102,
  248,
  200,
  2,
  160,
  128,
  22,
  1,
  160,
  128,
  22,
  29,
  50,
  55,
  1,
  0,
  0,
  0,
  0,
  0,
  32,
  224,
  239,
  0,
  0,
  0,
  0,
  0,
  0,
  4,
  0,
  15,
  0,
  0,
  0,
  0,
  0,
  128,
  32,
  33,
  0,
  0,
  0,
  0,
  0,
  0,
  10,
  1,
  15,
  0,
  0,
  0,
  0,
  0,
  192,
  240,
  239,
  0,
  0,
  0,
  0,
  0,
  0,
  40,
  119,
  0,
  0,
  0,
  0,
  0,
  0,
  0,
  0,
  0,
  0,
  0,
  192,
  41,
  112,
  10,
  0,
  0,
  0,
  0,
  0,
  0,
  0,
  0,
  0,
  0,
  0,
  0,
  32,
  0,
  0,
  0,
  0,
  0,
  0,
  0,
  0,
  0,
  32,
  0,
  0,
  0,
  0,
  0,
  0,
  0,
  0,
  0,
  0,
  0,
  0,
>>

pub fn the_ghost_the_server_sends_after_the_bots_death_is_a_unit_the_bot_knows_test() -> Nil {
  use <- owned_test.run(5000)
  // The reader the client has for type 23 is `unit_create_ghost`; the bot reads the body,
  // and the unit stands where the ghost's own first position command puts it.
  let frame = Frame(message_id: 0x0262, body: ghost_body)
  let others = game_client.observe(others: dict.new(), frame:)
  assert dict.keys(others) == [0x100001]
    as "the ghost's unit is among the units the bot knows"
  assert game_client.created_unit(body: ghost_body)
    |> result.is_ok
    as "the body is a created unit"
}

pub fn a_press_refused_after_the_bots_death_names_its_killer_test() -> Nil {
  use <- owned_test.run(60_000)
  assert stops.describe(stop: stops.PressRefusedDead(
      client_cast_id: 3,
      results: [57],
      killer: Some(stops.Killer(unit_id: 584, creature_id: Some(51_126))),
    ))
    == "press 3 refused with result 57, the bot's unit was dead and the bot sent no choice for it, last struck by unit 584 of Creature2 51126"
  assert string.ends_with(
    stops.describe(stop: stops.PressRefusedDead(
      client_cast_id: 3,
      results: [57],
      killer: None,
    )),
    "with no strike on it in the frames",
  )

  // The same death before the landing is still a stop: the press on the departure's terminal
  // (unit 0x2002) kills the bot's own unit and the server offers the window (0x1b3), and the
  // bot sends no 0x15a, since the pre-landing plan keeps every stop it has. The death past the
  // landing is answered (the test of the bot that dies after the landing).
  let own = exile_unit()
  let run =
    departure_run_answering(
      watching: unwatched(),
      quest: 10_528,
      terminal: 73_606,
      spell4_id: 34_680,
      sources: quest_plan_support.sources(),
      landing: [],
      spawned: [73_606],
      first: fn(_, sent) {
        case presses_at(sent:, unit: 0x2002) {
          [client_cast_id, ..] ->
            list.flatten([
              the_killing_blow(own:),
              [
                tutorial_bot_support.death(unit_id: own, dead: 1),
                offer(dead: 1, cooldown_ms: 0),
                refused_as_dead(client_cast_id:),
              ],
            ])
          [] -> []
        }
      },
    )
  let assert Played(played) = run.ended
    as "a death before the landing ends the run in a stop, not in a failure"
  let assert Some(stops.PressRefusedDead(results:, killer:, ..)) =
    played.stopped
    as "the refused press of a dead bot is the stop"
  assert results == [57]
  assert killer
    == Some(stops.Killer(
      unit_id: killer_unit,
      creature_id: Some(killer_creature),
    ))
    as "the stop names the unit that struck the bot and its Creature2"
  assert choices_sent(run:) == []
    as "a death before the landing is not answered, whatever the server offers"

  // The press on the creature of 3480 past the landing kills the bot in the same way, and
  // there the offer is answered: the refused press is no stop, and the run goes on.
  let run =
    run_killed_at(
      watching: unwatched(),
      spots: [the_press_of_3480_kills(kills: 1)],
      aftermath: Revives(dying_again: 0),
      more: [],
      spawned: [],
    )
  let assert Played(played) = run.ended
    as "a death past the landing ends the run in no failure"
  assert case played.stopped {
    Some(stops.PressRefusedDead(..)) -> False
    _ -> True
  }
    as "a death past the landing is no refused-press stop"
  assert list.length(choices_sent(run:)) == 1
    as "a death past the landing is answered with one choice"
}

/// The unit that strikes the bot dead in the death scenarios: a unit of Creature2 51126, the
/// creature the baseline's deaths name (rows Warrior, ESPer, Spellslinger, Stalker and Medic
/// Exile, whose killers are Creature2 36331 and 51126).
const killer_unit = 0x2600

const killer_creature = 51_126

/// The server's 0x1b3 to a bot whose unit died, as it writes it (`death.server_choices`):
/// Wake Here and Holocrypt, no cost and no death penalty, and Wake Here's cooldown. The one
/// that closes the window when the unit is back has `dead` 0.
fn offer(dead dead: Int, cooldown_ms cooldown_ms: Int) -> Frame {
  message_support.encoded_frame(
    0x01B3,
    resurrection_window.encode(ResurrectionWindow(
      ghost_unit_id: ghost_unit,
      wake_here_cost: 0,
      death_penalty_ms: 0,
      dead:,
      choices: 3,
      caster_asked: 0,
      wake_here_cooldown_ms: cooldown_ms,
      forced_release_ms: 0,
    )),
  )
}

/// The ghost's unit in the death scenarios, as the offer names it.
const ghost_unit = 0x100001

/// The echo value of the 0x636 that gives the ghost control with the death
/// (`player_life.died`), and of the one that gives the body control when the unit comes back
/// (`player_life.came_back`): the values the bot's 0x635 must carry (`opcode.0x635`).
const ghost_echo = 21

const body_echo = 22

/// A 0x636 that gives the unit control, with the echo value the client answers it with.
fn control(unit_id unit_id: Int, echo_value echo_value: Int) -> Frame {
  message_support.encoded_frame(
    0x0636,
    client_control_granted.encode(ClientControlGranted(
      echo_value:,
      reset_movement: 0,
      unit_id:,
    )),
  )
}

/// What the server writes when the bot's unit dies, in its order (`player_life.died`): the
/// 0x88c of the unit, the offer with the cooldown, and the ghost's 0x636.
pub fn dying(own own: Int, cooldown_ms cooldown_ms: Int) -> List(Frame) {
  [
    tutorial_bot_support.death(unit_id: own, dead: 1),
    offer(dead: 1, cooldown_ms:),
    control(unit_id: ghost_unit, echo_value: ghost_echo),
  ]
}

/// What the server writes when the unit comes back, in its order (`player_life.came_back`):
/// the 0x88c of the unit alive, the offer closed and the body's 0x636.
pub fn coming_back(own own: Int) -> List(Frame) {
  [
    tutorial_bot_support.death(unit_id: own, dead: 0),
    offer(dead: 0, cooldown_ms: 0),
    control(unit_id: own, echo_value: body_echo),
  ]
}

/// The frames of the creature that kills the bot's unit: its creation, its cast (0x7ff) and
/// the go (0x7f4) with a killing blow on the bot's own unit. The cast's spell is not read.
pub fn the_killing_blow(own own: Int) -> List(Frame) {
  [
    tutorial_bot_support.created_creature(
      unit_id: killer_unit,
      creature_id: killer_creature,
    ),
    ..blow_from(caster: killer_unit, own:)
  ]
}

/// The cast (0x7ff) of a unit already told and its go (0x7f4) with a killing blow on the
/// bot's own unit.
pub fn blow_from(caster caster: Int, own own: Int) -> List(Frame) {
  [
    cast_frame.started_frame(start: tutorial_bot_support.started(
      cast_id: 90,
      spell4_id: 1000,
      root: 1000,
      caster:,
    )),
    cast_frame.went_frame(go: SpellGo(
      cast_id: 90,
      ignore_cooldown: 0,
      destination: SpellPosition(x: 0, y: 0, z: 0),
      targets: [
        SpellTargetInfo(
          unit_id: own,
          index: 0,
          flags: 0,
          instance_count: 1,
          combat_result: combat_result.Hit,
          effects: [
            SpellEffectInfo(
              spell4_effects_id: 1,
              instance_id: 1,
              delay_ms: 0,
              lifetime_ms: 0,
              result: spell_effect_result.Damage(
                SpellEffectDamage(
                  description: SpellDamageDescription(
                    raw_damage: 999,
                    scaled_raw_damage: 999,
                    absorbed: 0,
                    shield_absorbed: 0,
                    health_damage_with_overkill: 999,
                    overkill: 900,
                    glance: 0,
                    killed: 1,
                    combat_result: combat_result.Hit,
                    damage_type: damage_type.Physical,
                    hits: [],
                  ),
                ),
              ),
            ),
          ],
        ),
      ],
      initial_positions: [],
      telegraph_positions: [],
      missiles: [],
      phase: 0,
    )),
  ]
}

/// The 0x7fc that refuses a press with result 57, as a dead unit's press is refused.
pub fn refused_as_dead(client_cast_id client_cast_id: Int) -> Frame {
  tutorial_bot_support.refused_with(
    client_cast_id:,
    spell4_id: 1817,
    result: 57,
  )
}

/// A step of the bot at a unit that the scripted peer lets kill the bot: the unit the bot
/// presses or talks to, how many of its visits end in the bot's death (those after go through),
/// the visits counted so far (one send each), and what the peer answers a visit that goes
/// through, given the peer and the client cast id of the press (0 for a talk): the frames the
/// bot reads at once, after the peer has written to the connection what the bot waits for.
type Deadly {
  Deadly(
    unit: Int,
    kills: Int,
    visits: process.Subject(Nil),
    through: fn(tutorial_bot_support.Peer, Int) -> List(Frame),
  )
}

/// A deadly step at the unit; its visits are counted from none.
fn deadly(
  unit unit: Int,
  kills kills: Int,
  through through: fn(tutorial_bot_support.Peer, Int) -> List(Frame),
) -> Deadly {
  Deadly(unit:, kills:, visits: process.new_subject(), through:)
}

/// `answer` that crashes the run once it is asked more than `ceiling` times, so a wait that
/// never ends fails the test in a moment (a test's time limit only warns).
fn read_at_most(
  ceiling ceiling: Int,
  answer answer: fn(tutorial_bot_support.Peer, List(Frame)) -> List(Frame),
) -> fn(tutorial_bot_support.Peer, List(Frame)) -> List(Frame) {
  let asked = process.new_subject()
  fn(peer, sent) {
    process.send(asked, Nil)
    assert tutorial_bot_support.count(of: asked) <= ceiling
      as { "the run read more than " <> int.to_string(ceiling) <> " times" }
    answer(peer, sent)
  }
}

/// The press on the creature of 3480 (unit 0x2400) that kills the bot `kills` times, and goes
/// through after: the server confirms the press, and its go counts the objective, which the bot
/// waits for on the connection.
fn the_press_of_3480_kills(kills kills: Int) -> Deadly {
  deadly(unit: 0x2400, kills:, through: fn(peer, client_cast_id) {
    tutorial_bot_support.write_frames(peer:, frames: [
      quest_plan_support.credited(quest: 3480, slot: 0, progress: 3),
    ])
    [
      cast_frame.confirmed_frame(
        client_cast_id:,
        start: tutorial_bot_support.started(
          cast_id: 70,
          spell4_id: 1817,
          root: 1817,
          caster: 0x2001,
        ),
      ),
    ]
  })
}

/// The talk to Creature2 10334 (unit 0x2500) for 3170 that kills the bot `kills` times, and goes
/// through after: the server counts its objective.
fn the_talk_of_3170_kills(kills kills: Int) -> Deadly {
  deadly(unit: 0x2500, kills:, through: fn(_, _) {
    [quest_plan_support.credited(quest: 3170, slot: 0, progress: 1)]
  })
}

/// How the scripted peer answers the bot's unit once it has written the death.
type Aftermath {
  /// Writes nothing to the bot's choice: the server's way to refuse one.
  Refuses
  /// Brings the unit back at each choice; the first `dying_again` of the choices are answered
  /// with the unit back and dead again in the same write.
  Revives(dying_again: Int)
  /// Offers Wake Here with this cooldown, and brings the unit back at the choice the bot sends
  /// once it has waited the cooldown out.
  WaitedOut(cooldown_ms: Int)
  /// Offers Wake Here with this cooldown, and writes the unit back with the window closed in the
  /// first read the bot makes while it waits.
  ClosedWhileWaiting(cooldown_ms: Int)
  /// Writes nothing to the first `reads` reads after the bot sent its choice (the read that
  /// answers it is the first), and writes the unit back, once, in the next: back and dead again
  /// in the same write when `dying_again`.
  AnswersAfter(reads: Int, dying_again: Bool)
  /// Writes the death with no offer, and the offer (with the ghost's 0x636) in the `reads`-th
  /// read the bot makes after it, never for `None`; the bot's choice is answered with the unit
  /// back.
  OffersAfter(reads: Option(Int))
  /// Offers Wake Here with this cooldown, writes the window closed with the unit still dead in
  /// the first read the bot makes while it waits, and the unit back in the `reads`-th read the
  /// bot makes after that, never for `None`. The order is this test's own guess: this server
  /// writes the 0x88c that brings the unit back before the 0x1b3 that closes the window
  /// (`came_back_news`), so no read of this server holds the window closed with the unit still
  /// dead; the rows hold what the bot does where a server did.
  BackAfter(cooldown_ms: Int, reads: Option(Int))
}

/// The Wake Here cooldown the peer's offers hold.
fn cooldown_of(aftermath aftermath: Aftermath) -> Int {
  case aftermath {
    Refuses | Revives(..) | AnswersAfter(..) | OffersAfter(..) -> 0
    WaitedOut(cooldown_ms:)
    | ClosedWhileWaiting(cooldown_ms:)
    | BackAfter(cooldown_ms:, ..) -> cooldown_ms
  }
}

/// What a scripted peer that kills the bot has written and read, counted in the run's process:
/// the deaths it wrote, the choices it read, the reads in which the bot waited for the offer,
/// the windows it closed and the quiet reads it left unanswered.
type Tally {
  Tally(
    deaths: process.Subject(Nil),
    choices: process.Subject(Nil),
    waits: process.Subject(Nil),
    closes: process.Subject(Nil),
    silent: process.Subject(Nil),
  )
}

/// The answers of a scripted peer that kills the bot at its deadly steps. The accept of 3480 is
/// told. A visit to a deadly step the bot is to die at writes the killing blow, the death, and,
/// for a press, its refusal as a dead unit's; every later visit goes through. The bot's 0x15a
/// and the reads it makes while it waits are answered as the aftermath says.
fn killing_at(
  own own: Int,
  spots spots: List(Deadly),
  aftermath aftermath: Aftermath,
) -> fn(tutorial_bot_support.Peer, List(Frame)) -> List(Frame) {
  let tally =
    Tally(
      deaths: process.new_subject(),
      choices: process.new_subject(),
      waits: process.new_subject(),
      closes: process.new_subject(),
      silent: process.new_subject(),
    )
  fn(peer, sent: List(Frame)) -> List(Frame) {
    let accepted =
      list.any(sent, fn(frame) { frame.message_id == quest_accept.message_id })
    let chose =
      list.any(sent, fn(frame) {
        frame.message_id == choose_resurrection.message_id
      })
    let visited =
      list.find_map(spots, fn(spot) {
        case
          presses_at(sent:, unit: spot.unit),
          talked_to(sent:, unit: spot.unit)
        {
          [client_cast_id, ..], _ -> Ok(#(spot, client_cast_id))
          [], True -> Ok(#(spot, 0))
          [], False -> Error(Nil)
        }
      })
    case accepted, visited, chose {
      True, _, _ -> [quest_plan_support.told(quest: 3480, state: 1)]
      False, Ok(#(spot, client_cast_id)), _ ->
        at_a_visit(own:, spot:, client_cast_id:, aftermath:, tally:, peer:)
      False, Error(Nil), True -> to_a_choice(own:, aftermath:, tally:)
      False, Error(Nil), False -> to_a_wait(own:, aftermath:, tally:)
    }
  }
}

/// What the peer writes to a visit to a deadly step: the death when the step has kills left,
/// else what the step lets through.
fn at_a_visit(
  own own: Int,
  spot spot: Deadly,
  client_cast_id client_cast_id: Int,
  aftermath aftermath: Aftermath,
  tally tally: Tally,
  peer peer: tutorial_bot_support.Peer,
) -> List(Frame) {
  let before = tutorial_bot_support.count(of: spot.visits)
  process.send(spot.visits, Nil)
  case before < spot.kills {
    True -> {
      process.send(tally.deaths, Nil)
      list.flatten([
        the_killing_blow(own:),
        written_at_the_death(own:, aftermath:),
        case client_cast_id {
          0 -> []
          _ -> [refused_as_dead(client_cast_id:)]
        },
      ])
    }
    False -> spot.through(peer, client_cast_id)
  }
}

/// What the peer writes to the bot's 0x15a.
fn to_a_choice(
  own own: Int,
  aftermath aftermath: Aftermath,
  tally tally: Tally,
) -> List(Frame) {
  let before = tutorial_bot_support.count(of: tally.choices)
  process.send(tally.choices, Nil)
  case aftermath {
    Refuses -> []
    Revives(dying_again:) if before < dying_again -> {
      process.send(tally.deaths, Nil)
      list.append(coming_back(own:), dying(own:, cooldown_ms: 0))
    }
    AnswersAfter(reads:, ..) if reads > 0 -> {
      process.send(tally.silent, Nil)
      []
    }
    Revives(..)
    | WaitedOut(..)
    | ClosedWhileWaiting(..)
    | AnswersAfter(..)
    | OffersAfter(..)
    | BackAfter(..) -> coming_back(own:)
  }
}

/// What the peer writes to a read in which the bot sent nothing: when the bot's offer still
/// stands, the bot is waiting for its countdown. A bot that waits more than three times
/// for one offer is waiting without end, and the peer ends the run.
fn to_a_wait(
  own own: Int,
  aftermath aftermath: Aftermath,
  tally tally: Tally,
) -> List(Frame) {
  let standing =
    tutorial_bot_support.count(of: tally.deaths)
    > tutorial_bot_support.count(of: tally.choices)
    + tutorial_bot_support.count(of: tally.closes)
  let closed = tutorial_bot_support.count(of: tally.closes) > 0
  case standing, aftermath {
    _, AnswersAfter(reads:, dying_again:) ->
      to_a_late_answer(own:, reads:, dying_again:, tally:)
    True, OffersAfter(reads:) ->
      after_quiet_reads(
        reads:,
        tally:,
        then: list.drop(dying(own:, cooldown_ms: 0), 1),
      )
    False, BackAfter(reads:, ..) if closed ->
      after_quiet_reads(reads:, tally:, then: coming_back(own:))
    False, _ | True, Refuses | True, Revives(..) -> []
    True, ClosedWhileWaiting(..) -> {
      process.send(tally.closes, Nil)
      coming_back(own:)
    }
    True, BackAfter(..) -> {
      process.send(tally.closes, Nil)
      [offer(dead: 0, cooldown_ms: 0)]
    }
    True, WaitedOut(..) -> {
      process.send(tally.waits, Nil)
      case tutorial_bot_support.count(of: tally.waits) > 3 {
        True ->
          panic as "the bot waited out the same offer's countdown again and again"
        False -> []
      }
    }
  }
}

/// What the peer writes to a read the bot makes once it sent its choice and the answer is late:
/// nothing in the first `reads` reads after the choice (the choice's own read counted by
/// `to_a_choice`), then the unit back, once. A read before the choice is the offer's wait.
fn to_a_late_answer(
  own own: Int,
  reads reads: Int,
  dying_again dying_again: Bool,
  tally tally: Tally,
) -> List(Frame) {
  use <- bool.guard(
    when: tutorial_bot_support.count(of: tally.choices) == 0,
    return: [],
  )
  process.send(tally.silent, Nil)
  case tutorial_bot_support.count(of: tally.silent) == reads + 1, dying_again {
    True, False -> coming_back(own:)
    True, True -> list.append(coming_back(own:), dying(own:, cooldown_ms: 0))
    False, _ -> []
  }
}

/// What the peer writes to a read in which nothing new came to the bot's unit: nothing, until
/// the `reads`-th such read (counted in `tally.silent`) writes `then`; with no number, never.
fn after_quiet_reads(
  reads reads: Option(Int),
  tally tally: Tally,
  then then: List(Frame),
) -> List(Frame) {
  process.send(tally.silent, Nil)
  let quiet = tutorial_bot_support.count(of: tally.silent)
  case reads {
    Some(reads) if quiet == reads -> then
    Some(_) | None -> []
  }
}

/// What the server writes when the bot's unit dies, as the aftermath has it: the 0x88c, the
/// offer and the ghost's 0x636 (`dying`), or the 0x88c alone when the offer comes in a later
/// read.
fn written_at_the_death(
  own own: Int,
  aftermath aftermath: Aftermath,
) -> List(Frame) {
  let written = dying(own:, cooldown_ms: cooldown_of(aftermath:))
  case aftermath {
    OffersAfter(..) -> list.take(written, 1)
    Refuses
    | Revives(..)
    | WaitedOut(..)
    | ClosedWhileWaiting(..)
    | AnswersAfter(..)
    | BackAfter(..) -> written
  }
}

/// The run of the Exile's departure past the landing, over the peer that kills the bot at the
/// deadly steps; `more` are frames the landing holds besides the zone's, and the bot knows a
/// spawn of the creatures `spawned` besides the terminal, the receiver and the giver of 3480
/// and the creature it presses for 3480 (Creature2 11070, unit 0x2400, standing beside the
/// player).
fn run_killed_at(
  watching watching: Watching,
  spots spots: List(Deadly),
  aftermath aftermath: Aftermath,
  more more: List(Frame),
  spawned spawned: List(Int),
) -> PeerRun {
  run_past_the_landing_answering(
    watching:,
    more: list.append(
      tutorial_bot_support.standing_beside_the_player(
        unit_id: 0x2400,
        creature_id: 11_070,
      ),
      more,
    ),
    spawned: [11_070, ..spawned],
    first: killing_at(own: exile_unit(), spots:, aftermath:),
  )
}

/// The choices the bot sent in its 0x15a, in order.
fn choices_sent(
  run run: PeerRun,
) -> List(choose_resurrection.ChooseResurrection) {
  list.filter_map(sent_of(run:, id: choose_resurrection.message_id), fn(frame) {
    choose_resurrection.decode(frame.body)
    |> result.replace_error(Nil)
  })
}

/// The positions in the run's sent messages of the ones the test picks.
fn positions_of(run run: PeerRun, which which: fn(Frame) -> Bool) -> List(Int) {
  list.index_map(run.sent, fn(frame, index) { #(frame, index) })
  |> list.filter_map(fn(sent) {
    case which(sent.0) {
      True -> Ok(sent.1)
      False -> Error(Nil)
    }
  })
}

pub fn a_bot_that_dies_after_the_landing_answers_the_offer_and_plays_the_next_step_test() -> Nil {
  use <- owned_test.run(60_000)
  // The accept of 3480 is answered, and the first press on its creature (Creature2 11070, unit
  // 0x2400) kills the bot's own unit: the killing blow of a unit of Creature2 51126, its 0x88c,
  // the server's 0x1b3 (choices 3, no countdown) and the refusal of the press. The bot sends its
  // 0x15a (its own unit, choice 1, value 0), the peer marks the unit alive, and the bot presses
  // the creature again: the quest is resumed, not set aside.
  let own = exile_unit()
  let run =
    run_killed_at(
      watching: unwatched(),
      spots: [the_press_of_3480_kills(kills: 1)],
      aftermath: Revives(dying_again: 0),
      more: [],
      spawned: [],
    )
  let assert Played(played) = run.ended
    as "a death past the landing is answered: the run does not fail"
  assert choices_sent(run:)
    == [
      choose_resurrection.ChooseResurrection(
        unit_id: own,
        choice: 1,
        caster_unit_id: 0,
      ),
    ]
    as "one 0x15a, of the bot's own unit, Wake Here, value 0"
  let assert [first_press, second_press] =
    positions_of(run:, which: fn(frame) {
      presses_at(sent: [frame], unit: 0x2400) != []
    })
    as "the creature is pressed twice: the press the death interrupted, then again"
  let assert [choice] =
    positions_of(run:, which: fn(frame) {
      frame.message_id == choose_resurrection.message_id
    })
    as "the bot answers the offer once"
  assert first_press < choice && choice < second_press
    as "the choice is sent after the interrupted press and before the next one"
  assert list.length(list.unique(presses_at(sent: run.sent, unit: 0x2400))) == 2
    as "each press carries a cast id of its own"
  assert list.all(played.aside, fn(aside) {
    aside.quest_id != 3480 || aside.slot != Some(0)
  })
    as "the interrupted step is not set aside"
  assert case played.stopped {
    Some(stops.PressRefusedDead(..)) -> False
    _ -> True
  }
    as "the death is no stop"
}

pub fn the_bot_answers_the_control_the_server_gives_its_ghost_and_its_body_with_the_echo_test() -> Nil {
  use <- owned_test.run(60_000)
  // The client answers each 0x636 with a 0x635 of the same echo value (`opcode.0x635`, at
  // 0x14057a65c). The server ends the death's frames with the ghost's 0x636 and the answer's
  // with the body's (`player_life`), so the bot echoes the ghost's value before its choice and
  // the body's after it, and before the press it plays next.
  let run =
    run_killed_at(
      watching: unwatched(),
      spots: [the_press_of_3480_kills(kills: 1)],
      aftermath: Revives(dying_again: 0),
      more: [],
      spawned: [],
    )
  let assert Played(_) = run.ended
    as "a death past the landing is answered: the run does not fail"
  assert echoes_of(run:) == [5, 9, ghost_echo, body_echo]
    as "the entry's and the landing's echoes, then the ghost's and the body's"
  let assert [_, _, ghost_at, body_at] =
    positions_of(run:, which: fn(frame) {
      frame.message_id == client_control_echoed.message_id
    })
    as "four 0x635 are sent"
  let assert [choice] =
    positions_of(run:, which: fn(frame) {
      frame.message_id == choose_resurrection.message_id
    })
    as "the bot answers the offer once"
  let assert [_, second_press] =
    positions_of(run:, which: fn(frame) {
      presses_at(sent: [frame], unit: 0x2400) != []
    })
    as "the creature is pressed twice"
  assert ghost_at < choice
    as "the ghost's 0x636 is echoed before the choice, as the client does when it reads it"
  assert choice < body_at && body_at < second_press
    as "the body's 0x636 is echoed after the choice and before the next press"
}

pub fn a_second_death_in_the_answers_frames_is_answered_with_the_next_offer_test() -> Nil {
  use <- owned_test.run(60_000)
  // The first choice brings the unit back, and the same write kills it again (the server's
  // 0x88c alive and dead, with an offer after each): the bot's unit is dead after the answer,
  // and the server did take the choice. The next offer is answered, and the quest is resumed.
  let run =
    run_killed_at(
      watching: unwatched(),
      spots: [the_press_of_3480_kills(kills: 1)],
      aftermath: Revives(dying_again: 1),
      more: [],
      spawned: [],
    )
  let assert Played(played) = run.ended
    as "a second death does not fail the run"
  assert case played.stopped {
    Some(stops.ChoiceRefused(..)) | Some(stops.RepeatedDeath(..)) -> False
    _ -> True
  }
    as "a death after a taken choice is no refusal, and two deaths are under the limit"
  assert list.length(choices_sent(run:)) == 2
    as "each of the two offers is answered"
  assert list.length(list.unique(presses_at(sent: run.sent, unit: 0x2400))) == 2
    as "the quest is resumed after the second answer: the press is made again"

  // Three deaths of the same quest are the limit, whether each comes after the press or in the
  // answer's frames: the bot answers the first two and stops at the third, naming its killer.
  let run =
    run_killed_at(
      watching: unwatched(),
      spots: [the_press_of_3480_kills(kills: 1)],
      aftermath: Revives(dying_again: 2),
      more: [],
      spawned: [],
    )
  let assert Played(played) = run.ended as "the stop at the limit is no failure"
  assert played.stopped
    == Some(stops.RepeatedDeath(
      quest_id: Some(3480),
      deaths: 3,
      killer: Some(stops.Killer(
        unit_id: killer_unit,
        creature_id: Some(killer_creature),
      )),
    ))
    as "the third death, the second in an answer's frames, ends the run naming the quest and the killer"
  assert list.length(choices_sent(run:)) == 2
    as "the first and the second death are answered, the third is not"
}

pub fn a_bot_that_waits_for_the_countdown_chooses_once_after_it_test() -> Nil {
  use <- owned_test.run(60_000)
  // The offer holds a Wake Here cooldown of 4000 ms (`death.window`): the bot asks the
  // environment to move the clock by 4000 ms once, reads, and sends its choice, one 0x15a
  // for the one offer. A bot that forgot the time it had waited would ask for the 4000 ms again
  // and again; the peer ends the run at the fourth wait.
  let run =
    run_killed_at(
      watching: unwatched(),
      spots: [the_press_of_3480_kills(kills: 1)],
      aftermath: WaitedOut(cooldown_ms: 4000),
      more: [],
      spawned: [],
    )
  let assert Played(_) = run.ended
    as "a death with a countdown is answered: the run does not fail"
  assert list.filter(run.advances, fn(ms) { ms == 4000 }) == [4000]
    as "the clock is moved by the cooldown once"
  assert list.length(choices_sent(run:)) == 1 as "one choice, after the wait"
  let assert [choice] =
    positions_of(run:, which: fn(frame) {
      frame.message_id == choose_resurrection.message_id
    })
    as "the bot answers the offer once"
  let assert [first_press, second_press] =
    positions_of(run:, which: fn(frame) {
      presses_at(sent: [frame], unit: 0x2400) != []
    })
    as "the creature is pressed twice"
  assert first_press < choice && choice < second_press
    as "the choice comes between the press the death interrupted and the next one"
}

pub fn a_bot_whose_unit_is_back_before_the_countdown_ends_sends_no_choice_test() -> Nil {
  use <- owned_test.run(60_000)
  // The server writes the unit back with the window closed (0x88c alive, 0x1b3 closed) in the
  // read the bot makes while it waits for the cooldown (the unit came back by other means, as
  // the client's window closes when the server closes it). The offer the bot holds then is
  // none, and the unit is alive: the bot sends no 0x15a, and plays the quest on.
  let run =
    run_killed_at(
      watching: unwatched(),
      spots: [the_press_of_3480_kills(kills: 1)],
      aftermath: ClosedWhileWaiting(cooldown_ms: 4000),
      more: [],
      spawned: [],
    )
  let assert Played(played) = run.ended
    as "a unit that came back while the bot waited does not fail the run"
  assert list.contains(run.advances, 4000) as "the bot waited for the cooldown"
  assert choices_sent(run:) == []
    as "the window closed: the bot sends no choice for it"
  assert list.length(list.unique(presses_at(sent: run.sent, unit: 0x2400))) == 2
    as "the quest is resumed: the press is made again"
  assert case played.stopped {
    Some(stops.ChoiceRefused(..)) | Some(stops.RepeatedDeath(..)) -> False
    _ -> True
  }
    as "a unit that came back is no refusal and no repeated death"
}

pub fn a_bot_that_dies_on_the_same_quest_three_times_stops_naming_the_quest_and_its_killer_test() -> Nil {
  use <- owned_test.run(60_000)
  // The creature of 3480 kills the bot at every press: the first and the second death are
  // answered, the third ends the run with the stop that names the quest, the killer and 3.
  let killer =
    stops.Killer(unit_id: killer_unit, creature_id: Some(killer_creature))
  let run =
    run_killed_at(
      watching: unwatched(),
      spots: [the_press_of_3480_kills(kills: 3)],
      aftermath: Revives(dying_again: 0),
      more: [],
      spawned: [],
    )
  let assert Played(played) = run.ended
    as "the third death ends the run in a stop, not in a failure"
  assert played.stopped
    == Some(stops.RepeatedDeath(
      quest_id: Some(3480),
      deaths: 3,
      killer: Some(killer),
    ))
    as "the stop names the quest, the killer and the count"
  assert list.length(choices_sent(run:)) == 2
    as "the first and the second death are answered, the third is not"
  assert stops.describe(stop: stops.RepeatedDeath(
      quest_id: Some(3480),
      deaths: 3,
      killer: Some(killer),
    ))
    == "the bot's unit died 3 times on quest 3480, last struck by unit 9728 of Creature2 51126"
  assert played.aside == [] as "a stop that names the bot sets no quest aside"

  // A death on another quest starts its own count: the bot dies twice at the talk of 3170 and
  // twice at the press of 3480, four deaths in the run and two on each quest, and all four are
  // answered.
  let run =
    run_killed_at(
      watching: unwatched(),
      spots: [
        the_talk_of_3170_kills(kills: 2),
        the_press_of_3480_kills(kills: 2),
      ],
      aftermath: Revives(dying_again: 0),
      more: [
        quest_plan_support.told(quest: 3170, state: 1),
        ..tutorial_bot_support.standing_beside_the_player(
          unit_id: 0x2500,
          creature_id: 10_334,
        )
      ],
      spawned: [10_334],
    )
  let assert Played(played) = run.ended
    as "two deaths on each of two quests do not fail the run"
  assert list.length(choices_sent(run:)) == 4
    as "each of the four deaths is answered"
  assert case played.stopped {
    Some(stops.RepeatedDeath(..)) -> False
    _ -> True
  }
    as "a count of its own for each quest: no stop for the run's four deaths"
}

pub fn a_refusal_of_the_choice_stops_the_bot_with_the_servers_answer_test() -> Nil {
  use <- owned_test.run(60_000)
  // The server refuses a 0x15a it does not take with no frame (a log line only), so the peer
  // answers the bot's choice with nothing and the unit stays dead.
  let run =
    run_killed_at(
      watching: unwatched(),
      spots: [the_press_of_3480_kills(kills: 1)],
      aftermath: Refuses,
      more: [],
      spawned: [],
    )
  let assert Played(played) = run.ended
    as "a refused choice ends the run in a stop, not in a failure"
  assert played.stopped
    == Some(stops.ChoiceRefused(choice: 1, offered: 3, frame_count: 0))
    as "the stop names the choice, the offered byte and what the server wrote after it"
  assert stops.describe(stop: stops.ChoiceRefused(
      choice: 1,
      offered: 3,
      frame_count: 0,
    ))
    == "the bot chose 1 of the offered byte 3 and its unit stayed dead: the server wrote 0 frames after the choice and none marked the unit alive"
  assert list.length(choices_sent(run:)) == 1
    as "the choice is sent once: the bot does not wait for the unit without end"
  assert played.aside == [] as "a stop that names the bot sets no quest aside"
}

pub fn a_bot_that_dies_away_from_a_press_past_the_landing_ends_the_run_test() -> Nil {
  use <- owned_test.run(60_000)
  // A dead unit cannot act, and a bot can be brought back only by the server's offer
  // (`death_answer`): a halt of a bot whose own unit the server marked dead (0x88c) and made
  // no offer for is the end of the run whatever it names: an unanswered visit, talk or accept,
  // or a receiver with no spawn, each of which sets its quest aside while the bot lives. The
  // death comes in the landing's frames, before the step, with no 0x1b3 after it.
  let dead = tutorial_bot_support.death(unit_id: exile_unit(), dead: 1)
  let no_change = "brought no relevant change"
  // Each row: what the landing holds besides the death (a quest the server told, a creature
  // beside the player), the creatures the bot knows a spawn of, and the stop the halt is.
  // Quest2 3163 opens with a visit and 3170 with a talk to Creature2 10334; 3480 is the zone's
  // lowest quest, whose accept nothing answers; Creature2 26072, 26199, 26200 and 30240
  // receive 5868, and the bot knows a spawn of none.
  let rows = [
    #("a visit", [quest_plan_support.told(quest: 3163, state: 1)], [], fn(stop) {
      stop
      == stops.StuckAfterTheLanding(
        step: "3163: visit a place, slot 0",
        reason: no_change,
      )
    }),
    #(
      "a talk",
      list.append(
        [quest_plan_support.told(quest: 3170, state: 1)],
        tutorial_bot_support.standing_beside_the_player(
          unit_id: 0x2500,
          creature_id: 10_334,
        ),
      ),
      [10_334],
      fn(stop) {
        stop
        == stops.StuckAfterTheLanding(
          step: "3170: talk to 10334, slot 0",
          reason: "the talk to unit "
            <> int.to_string(0x2500)
            <> " of Creature2 10334 did not progress objective slot 0 of quest 3170",
        )
      },
    ),
    #("an accept", [], [], fn(stop) {
      case stop {
        stops.StuckAfterTheLanding(step:, reason:) ->
          step == "3480: accept from 11061"
          && string.contains(reason, "gave no quest state")
        _ -> False
      }
    }),
    #(
      "a turn-in at a receiver with no spawn",
      [quest_plan_support.told(quest: 5868, state: 2)],
      [],
      fn(stop) { stop == stops.MissingSpawn(creature_id: 26_072) },
    ),
  ]
  list.each(rows, fn(row) {
    let #(label, more, spawned, is_the_halt) = row
    let run = run_past_the_landing_with(more: [dead, ..more], spawned:)
    let assert Played(played) = run.ended
      as {
        label
        <> ": a death past the landing ends the run in a stop, not in a failure"
      }
    let assert Some(stop) = played.stopped
      as {
        label
        <> ": the run ends in the halt, it does not go on to the next quest"
      }
    assert is_the_halt(stop)
      as {
        label <> ": the stop is the step's own halt: " <> stops.describe(stop:)
      }
    assert played.aside == []
      as { label <> ": a bot that cannot act sets no quest aside" }
  })
  // With the unit alive the same visit sets its quest aside and the run goes on.
  let alive =
    run_past_the_landing_with(
      more: [quest_plan_support.told(quest: 3163, state: 1)],
      spawned: [],
    )
  let assert Played(played) = alive.ended
    as "a living bot's unanswered visit does not fail the run"
  assert played.stopped == None
    as "the quests the zone offers are set aside, so the run finishes"
  let assert [first, ..] = played.aside
    as "the unanswered visit sets its quest aside"
  assert first.quest_id == 3163 && first.slot == Some(0)
    as "the visit names quest 3163, slot 0"
}

/// The client cast ids of the presses among these frames, in order: the activate presses
/// (0x0097) and the ability presses (0x009A).
fn cast_ids_of(frames frames: List(Frame)) -> List(Int) {
  list.filter_map(frames, fn(frame) {
    case frame.message_id {
      0x0097 ->
        result.map(cast_activate.decode(frame.body), fn(press) {
          press.client_cast_id
        })
        |> result.replace_error(Nil)
      0x009A ->
        result.map(cast_ability.decode(frame.body), fn(press) {
          press.client_cast_id
        })
        |> result.replace_error(Nil)
      _ -> Error(Nil)
    }
  })
}

/// The client cast ids of the activate presses (0x0097) at the unit, in order.
fn presses_at(sent sent: List(Frame), unit unit: Int) -> List(Int) {
  activations_in(sent:)
  |> list.filter(fn(press) { press.target_unit_id == unit })
  |> list.map(fn(press) { press.client_cast_id })
}

pub fn a_press_after_a_halted_turret_fight_sends_a_new_cast_id_test() -> Nil {
  use <- owned_test.run(60_000)
  // `press_answer` matches an answer to a press by its client cast id, so a press that
  // repeats the id of an earlier one can be answered with the earlier one's confirmation or
  // refusal. Past the landing the fight of a turret that halts (the interrupting press
  // unanswered, its break without the turret's immunity log, its stun that broke no charge)
  // sets its quest aside and the run goes on to the accept of 3480 and the press on its
  // creature (Creature2 11070, unit 0x2400): that press has an id no press before it had.
  // Each row: the frames the server writes after the interrupting press with that client
  // cast id, and the words of the halt it ends in.
  let rows = [
    #("the interrupt unanswered", fn(_) { [] }, "neither confirmed"),
    #(
      "the break with no immunity log",
      fn(client_cast_id) {
        list.append(the_press_of(client_cast_id:), the_break())
      },
      "the turret wrote no 0x247 of type 18",
    ),
    #(
      "the stun that broke no charge",
      fn(client_cast_id) { the_press_of(client_cast_id:) },
      "broke no charge",
    ),
  ]
  list.each(rows, fn(row) {
    let #(label, after_the_interrupt, halt_words) = row
    let run =
      turret_run_past_the_landing(watching: unwatched(), after_the_interrupt:)
    let assert Played(played) = run.ended
      as { label <> ": the halt is past the landing, so the run goes on" }
    let assert [halted, ..] = played.aside
      as { label <> ": the turret's quest is set aside" }
    assert halted.quest_id == 10_518
      as { label <> ": the first quest set aside is the turret's" }
    assert string.contains(halted.reason, halt_words)
      as { label <> ": the halt is the fight's: " <> halted.reason }
    let pressed_on_the_creature = presses_at(sent: run.sent, unit: 0x2400)
    assert pressed_on_the_creature != []
      as { label <> ": the run went on to the press on the creature of 3480" }
    let ids = cast_ids_of(frames: run.sent)
    assert list.length(list.unique(ids)) == list.length(ids)
      as {
        label
        <> ": every press carries a cast id of its own, sent in order: "
        <> string.join(list.map(ids, int.to_string), " ")
      }
  })
}

/// The run of the turret step of quest 10518 before the landing: the four slots before the kill
/// are credited and the turret (Creature2 73494, unit 0x3001) stands beside the player with its
/// guard cast up (Spell4 85474, creature_kind 73494), so the turret is the plan's first action,
/// and the peer writes nothing after. The turret's attack tick is `interval_ms`.
fn turret_run_before_the_landing(
  watching watching: Watching,
  interval_ms interval_ms: Int,
) -> PeerRun {
  let peer = tutorial_bot_support.scripted_peer(limit: socket_read.Open)
  let turret = 0x3001
  tutorial_bot_support.write_frames(peer:, frames: [
    unit_target_frame(unit_id: turret, target_unit_id: 1),
  ])
  let entry =
    list.flatten([
      tutorial_bot_support.entry_with(
        quest_id: 10_518,
        bag: tutorial_bot_support.medic_bag,
      ),
      list.map([#(0, 5), #(1, 1), #(2, 1), #(3, 1)], fn(credit) {
        quest_plan_support.credited(
          quest: 10_518,
          slot: credit.0,
          progress: credit.1,
        )
      }),
      tutorial_bot_support.standing_beside_the_player(
        unit_id: turret,
        creature_id: 73_494,
      ),
      [
        cast_frame.started_frame(start: tutorial_bot_support.started(
          cast_id: 60,
          spell4_id: 85_474,
          root: 85_474,
          caster: turret,
        )),
      ],
    ])
  let tables = fixture_tables.shared()
  run_over_peer_until(
    spawns: None,
    peer:,
    entry:,
    sources: quest_plan.Sources(
      ..quest_plan_support.sources_over(tables:),
      kinds: quest_plan_support.kinds_over(tables:, interval_ms:),
    ),
    route_start: 10_518,
    watching:,
    answer: fn(_) { [] },
  )
}

/// The run of the turret step of quest 10518 past the landing, after the turn-in of the
/// departure quest 10528: the landing holds the turret as above, its first charge (cast 50)
/// open, and the creature of 3480 (unit 0x2400), whose accept comes after the turret's quest.
/// The turret's aggro on the player is read from the connection, so it is written once the
/// turn-in has talked to the receiver (the last step before the fight). The frames the server
/// writes after the interrupting press with a client cast id are `after_the_interrupt` of it.
fn turret_run_past_the_landing(
  watching watching: Watching,
  after_the_interrupt after_the_interrupt: fn(Int) -> List(Frame),
) -> PeerRun {
  let turret_unit = 0x3001
  let own = exile_unit()
  let landing =
    list.flatten([
      [quest_plan_support.told(quest: 10_518, state: 1)],
      list.map([#(0, 5), #(1, 1), #(2, 1), #(3, 1)], fn(credit) {
        quest_plan_support.credited(
          quest: 10_518,
          slot: credit.0,
          progress: credit.1,
        )
      }),
      tutorial_bot_support.standing_beside_the_player(
        unit_id: turret_unit,
        creature_id: 73_494,
      ),
      [
        cast_frame.started_frame(start: tutorial_bot_support.started(
          cast_id: 60,
          spell4_id: 85_474,
          root: 85_474,
          caster: turret_unit,
        )),
        cast_frame.started_frame(start: tutorial_bot_support.started(
          cast_id: 50,
          spell4_id: 85_469,
          root: 85_469,
          caster: turret_unit,
        )),
      ],
      tutorial_bot_support.standing_beside_the_player(
        unit_id: 0x2400,
        creature_id: 11_070,
      ),
    ])
  let first = fn(peer, sent: List(Frame)) -> List(Frame) {
    let interrupts =
      cast_ids_of(
        frames: list.filter(sent, fn(frame) {
          frame.message_id == cast_ability.message_id
        }),
      )
    let accepted =
      list.any(sent, fn(frame) { frame.message_id == quest_accept.message_id })
    case interrupts, accepted, talked_to(sent:, unit: 0x2200) {
      [client_cast_id, ..], _, _ -> after_the_interrupt(client_cast_id)
      [], True, _ -> [quest_plan_support.told(quest: 3480, state: 1)]
      [], False, True -> {
        tutorial_bot_support.write_frames(peer:, frames: [
          unit_target_frame(unit_id: turret_unit, target_unit_id: own),
        ])
        []
      }
      [], False, False -> []
    }
  }
  let tables = fixture_tables.shared()
  departure_run_answering(
    watching:,
    quest: 10_528,
    terminal: 73_606,
    spell4_id: 34_680,
    sources: quest_plan_support.zone_sources_over(
      tables:,
      spawned: quest_plan_support.everyone_spawned(tables:),
    ),
    landing: list.append(exile_landing(), landing),
    spawned: [73_606, 53_532, 11_061, 73_494, 11_070],
    first:,
  )
}

pub fn a_plan_that_reaches_a_turret_under_open_silence_ends_with_the_typed_stop_and_sends_no_press_test() -> Nil {
  use <- owned_test.run(60_000)
  // `quest_plan.kill` gives `DestroyTurret(creature: 73494)` for the kill of quest 10518, and
  // `carry_out` is the one entry to the turret flow, whose waits end on a count of reads and
  // decide on an absence. Under `Open` the bot ends the run at that step with the typed stop,
  // before any press, wherever the step is: as the plan's first action before the landing, and
  // past the landing, where a stop that names a quest would set it aside and go on to the
  // accept of 3480 (this stop ends the run, so that accept is never sent).
  let open = open_for(wait_ms: open_wait_ms, step_ms: 1)
  let stop = stops.TurretFlowNotOnARealClock(creature_id: 73_494)
  list.each(
    [
      #(
        "before the landing",
        turret_run_before_the_landing(watching: open, interval_ms: 3000),
      ),
      #(
        "past the landing",
        turret_run_past_the_landing(watching: open, after_the_interrupt: fn(_) {
          []
        }),
      ),
    ],
    fn(row) {
      let #(label, run) = row
      let assert Played(played) = run.ended
        as {
          label <> ": the typed stop ends the run in a stop, not in a failure"
        }
      assert played.stopped == Some(stop)
        as { label <> ": the run ends with the stop that names the turret" }
      assert played.aside == []
        as {
          label <> ": the stop sets no quest aside, so no later quest is played"
        }
      assert sent_of(run:, id: cast_ability.message_id) == []
        as { label <> ": no ability press was sent" }
      assert presses_at(sent: run.sent, unit: 0x3001) == []
        as { label <> ": no press was sent at the turret" }
      assert sent_of(run:, id: quest_accept.message_id) == []
        as { label <> ": no quest was accepted, 3480's included" }
    },
  )
  let words = stops.describe(stop:)
  assert string.contains(words, "turret flow not played on a real clock")
    as { "the words name the stop: " <> words }
  assert string.contains(words, "73494")
    as { "the words name the turret's creature: " <> words }
}

/// The presses (0x97) among the messages the client sent, in order.
fn activations_in(sent sent: List(Frame)) -> List(cast_activate.CastActivate) {
  list.filter_map(sent, fn(frame) {
    case frame.message_id {
      0x0097 -> result.replace_error(cast_activate.decode(frame.body), Nil)
      _ -> Error(Nil)
    }
  })
}

/// The unit ids the client pressed (0x97), in order.
pub fn pressed_units(sent sent: List(Frame)) -> List(Int) {
  list.map(activations_in(sent:), fn(press) { press.target_unit_id })
}

/// The units the scripted server counted so far, in the run's process.
fn counted_so_far(counted counted: process.Subject(Int)) -> List(Int) {
  tutorial_bot_support.recorded(in: counted)
}

/// The mask of a checklist: the bit of each of `units`, at its position, that is in `counted`.
fn mask_of(units units: List(Int), counted counted: List(Int)) -> Int {
  list.index_fold(units, 0, fn(mask, unit, bit) {
    case list.contains(counted, unit) {
      True -> int.bitwise_or(mask, int.bitwise_shift_left(1, bit))
      False -> mask
    }
  })
}

/// The answers of a scripted server that counts the presses of a checklist slot as the server
/// does, given the peer and the messages the client sent: each press (0x97) at one of `units` is
/// confirmed (0x7fd), and the unit's own bit, the bit of its position in `units`, joins the
/// slot's mask, which the 0x361 the bot waits for tells (`opcode.0x361`). A unit pressed twice
/// sets its bit once. A press at another unit is left to the run's own answer.
fn counting_presses(
  quest quest: Int,
  slot slot: Int,
  units units: List(Int),
) -> fn(tutorial_bot_support.Peer, List(Frame)) -> List(Frame) {
  let counted = process.new_subject()
  fn(peer, sent) {
    let presses =
      list.filter(activations_in(sent:), fn(press) {
        list.contains(units, press.target_unit_id)
      })
    list.each(presses, fn(press) { process.send(counted, press.target_unit_id) })
    case presses {
      [] -> []
      [_, ..] -> {
        tutorial_bot_support.write_frames(peer:, frames: [
          quest_plan_support.credited(
            quest:,
            slot:,
            progress: mask_of(units:, counted: counted_so_far(counted:)),
          ),
        ])
        list.map(presses, fn(press) {
          cast_frame.confirmed_frame(
            client_cast_id: press.client_cast_id,
            start: tutorial_bot_support.started(
              cast_id: 70,
              spell4_id: 1817,
              root: 1817,
              caster: press.target_unit_id,
            ),
          )
        })
      }
    }
  }
}

/// 3907 with its slot 1 done, whose open slot 0 is the checklist of QuestObjective 5205 (5 of
/// TargetGroup 1271: Creature2 13885 and 13960), over a peer that stands a unit of 13960 5
/// metres from the player and four of 13885 farther off, each 10 metres beyond the one before
/// (units 0x2000 to 0x2004), and counts each press of them (`counting_presses`).
fn two_creature_checklist_run() -> PeerRun {
  let peer = tutorial_bot_support.scripted_peer(limit: socket_read.Open)
  let units = [0x2000, 0x2001, 0x2002, 0x2003, 0x2004]
  tutorial_bot_support.write_frames(
    peer:,
    frames: list.flatten([
      tutorial_bot_support.standing_at(
        unit_id: 0x2000,
        creature_id: 13_960,
        x: 4600.65,
      ),
      tutorial_bot_support.standing_at(
        unit_id: 0x2001,
        creature_id: 13_885,
        x: 4590.65,
      ),
      tutorial_bot_support.standing_at(
        unit_id: 0x2002,
        creature_id: 13_885,
        x: 4580.65,
      ),
      tutorial_bot_support.standing_at(
        unit_id: 0x2003,
        creature_id: 13_885,
        x: 4570.65,
      ),
      tutorial_bot_support.standing_at(
        unit_id: 0x2004,
        creature_id: 13_885,
        x: 4560.65,
      ),
    ]),
  )
  let entry =
    list.append(
      tutorial_bot_support.entry_with(
        quest_id: 3907,
        bag: tutorial_bot_support.medic_bag,
      ),
      [
        quest_plan_support.credited(
          quest: 3907,
          slot: 1,
          progress: quest_plan_support.done_progress(quest: 3907, slot: 1),
        ),
      ],
    )
  let counting = counting_presses(quest: 3907, slot: 0, units:)
  run_over_peer(
    peer:,
    entry:,
    sources: quest_plan_support.sources(),
    route_start: 3907,
    answer: counting(peer, _),
  )
}

pub fn the_unit_to_press_is_the_nearest_unspent_one_of_any_listed_creature_with_its_own_cast_time_test() -> Nil {
  use <- owned_test.run(60_000)
  // QuestObjective 5205 lists Creature2 13885 (cast time 2000 ms) and 13960 (1000 ms). The
  // unit of 13960 stands nearest, so it is pressed first and its press waits 1000 ms; with
  // that unit spent, the nearest unspent unit is one of 13885 and its press waits 2000 ms,
  // and so on for the four. Each press waits the global cooldown first: both creatures press
  // Spell4 1817, whose cooldown (SpellCoolDown 100) is 1500 ms.
  let run = two_creature_checklist_run()
  assert pressed_units(sent: run.sent)
    == [0x2000, 0x2001, 0x2002, 0x2003, 0x2004]
    as "the nearest unspent unit of either creature each time"
  assert list.take(run.advances, 10)
    == [1500, 1000, 1500, 2000, 1500, 2000, 1500, 2000, 1500, 2000]
    as "each press waits the cooldown, then the cast time of its own creature"
  let assert Stuck(stuck) = run.ended
    as "all five bits are set: the quest has nothing left to press and waits for its state"
  assert string.contains(stuck.step, "await its next state")
    as { "the next step is no press: " <> stuck.step }
}

/// 6780 with its slot 0 done, whose open slot 1 is the checklist of QuestObjective 10601 (5
/// of TargetGroup 2766: Creature2 26016), over a peer that stands 12 flares beside the player
/// (units 0x2001 to 0x200C) and counts each press of them (`counting_presses`). Only the
/// flares' spawn rows are loaded.
fn flares_run() -> #(PeerRun, List(Int)) {
  let peer = tutorial_bot_support.scripted_peer(limit: socket_read.Open)
  let flares = int.range(from: 0x2001, to: 0x200D, with: [], run: list.prepend)
  let flares = list.reverse(flares)
  tutorial_bot_support.write_frames(
    peer:,
    frames: list.flat_map(flares, fn(unit_id) {
      tutorial_bot_support.standing_beside_the_player(
        unit_id:,
        creature_id: 26_016,
      )
    }),
  )
  let entry =
    list.append(
      tutorial_bot_support.entry_with(
        quest_id: 6780,
        bag: tutorial_bot_support.medic_bag,
      ),
      [
        quest_plan_support.credited(
          quest: 6780,
          slot: 0,
          progress: quest_plan_support.done_progress(quest: 6780, slot: 0),
        ),
      ],
    )
  let counting = counting_presses(quest: 6780, slot: 1, units: flares)
  let run =
    run_over_peer_knowing(
      spawns: Some(set.from_list([26_016])),
      peer:,
      entry:,
      sources: quest_plan_support.dominion_sources(),
      route_start: 6780,
      answer: counting(peer, _),
    )
  #(run, flares)
}

pub fn a_bot_presses_a_different_flare_each_time_until_the_checklist_reaches_its_count_test() -> Nil {
  use <- owned_test.run(60_000)
  // Quest 6780 slot 1 needs 5 set bits (QuestObjective 10601): the server sets the bit of a
  // flare's own index at each press, and the client never sets one, so the objective is done
  // after the presses of five different flares and not before.
  let #(run, flares) = flares_run()
  let pressed = pressed_units(sent: run.sent)
  assert list.length(pressed) == 5 as "five presses, no more"
  assert list.length(list.unique(pressed)) == 5
    as "five different flares: a flare is pressed once"
  assert list.all(pressed, list.contains(flares, _))
    as "each press is at a flare"
  let assert Played(played) = run.ended
    as "the objective is done: the next step is the turn-in, which ends at a stop"
  assert played.stopped == Some(stops.MissingSpawn(creature_id: 26_014))
    as "the next step is the turn-in at Creature2 26014, whose spawn rows this run loads none of, and no press"
}

pub fn a_checklist_with_fewer_units_than_its_count_stops_with_no_unit_after_pressing_each_once_test() -> Nil {
  use <- owned_test.run(60_000)
  // QuestObjective 4470 (the first slot of 3480, count 3) holds the row of a checklist of
  // TargetGroup 1460, which lists only Creature2 13623, the Skeech Hut: the real rows hold
  // no quest of this landing with a checklist that has fewer units than its count, and the
  // edit keeps the accept and the giver of the run of 3480. One hut stands beside the player
  // and the bot knows a spawn of the creature. The first press is counted (1 of 3 bits); the
  // next finds no unit that is not spent and no place of a spawn to walk to, so the quest is
  // set aside with the stop that names the creature, after one press.
  fixture_tables.changed(
    table: "QuestObjective",
    id: 4470,
    with: [#("type", Integer(14)), #("data", Integer(1460))],
    body: fn(tables) {
      let counting = counting_presses(quest: 3480, slot: 0, units: [0x2400])
      let run =
        run_past_the_landing_over(
          watching: unwatched(),
          tables:,
          more: tutorial_bot_support.standing_beside_the_player(
            unit_id: 0x2400,
            creature_id: 13_623,
          ),
          spawned: [13_623],
          first: fn(peer, sent) {
            case
              list.any(sent, fn(frame) {
                frame.message_id == quest_accept.message_id
              })
            {
              True -> [quest_plan_support.told(quest: 3480, state: 1)]
              False -> counting(peer, sent)
            }
          },
        )
      assert pressed_units(sent: run.sent) == [0x2002, 0x2400]
        as "the departure's terminal is pressed, then the one hut once, and no press is made at it again"
      let assert Played(played) = run.ended
        as "a quest with no unit left is set aside: the run goes on"
      assert played.stopped == None as "no stop ends the run"
      assert list.find(played.aside, fn(aside) { aside.quest_id == 3480 })
        == Ok(quest_plan.Aside(
          quest_id: 3480,
          slot: Some(0),
          kind: aside_kind.NoUnitStands,
          reason: stops.describe(
            stop: stops.NoUnitStands(creature_ids: [13_623]),
          ),
        ))
        as "3480 is set aside at slot 0 with the words of the stop that names the creature"
    },
  )
}

pub fn the_bots_tool_press_is_the_clients_0x9d_with_cast_id_spell_and_unit_test() -> Nil {
  use <- owned_test.run(10_000)
  // `opcode.0x9d`: the client's cast id (32 bits), the Spell4 id (18), the unit id (32) and a
  // position of three floats (32 bits each), packed by the widths of the client's reader
  // (`message_support.packed`), here 1.0, 2.0 and -1.5 (0x3F800000, 0x40000000, 0xBFC00000).
  let body =
    quest_bot.tool_press_body(
      client_cast_id: 7,
      spell4_id: 28_447,
      unit_id: 40,
      at: #(1.0, 2.0, -1.5),
    )
  assert body
    == message_support.packed([
      #(32, 7),
      #(18, 28_447),
      #(32, 40),
      #(32, 0x3F800000),
      #(32, 0x40000000),
      #(32, 0xBFC00000),
    ])
    as "opcode.0x9d {7, 28447, 40, 1.0, 2.0, -1.5} by the client's widths"
  let assert Ok(press) = cast_objective_ability.decode(body)
    as "the server's reader takes the bot's press"
  assert press.client_cast_id == 7
    && press.spell4_id == 28_447
    && press.target_unit_id == 40
    as "the cast id, the spell and the unit survive the codec"
}

/// The run over the peer that kills the bot once at the press of 3480 and answers its choice
/// as `aftermath` says, that ends where the press's credit of slot 0 is told: the quests after
/// it are another test's, and under `Open` each absence they hold is a wait.
fn killed_once_at_the_press(
  watching watching: Watching,
  aftermath aftermath: Aftermath,
) -> PeerRun {
  run_killed_at(
    watching: Watching(..watching, until: fn(log) {
      quest_plan.progress_of(log:, quest_id: 3480, slot: 0) > 0
    }),
    spots: [the_press_of_3480_kills(kills: 1)],
    aftermath:,
    more: [],
    spawned: [],
  )
}

pub fn under_open_silence_a_death_is_answered_a_late_come_back_is_awaited_and_none_raises_silent_test() -> Nil {
  use <- owned_test.run(60_000)
  // The first press of 3480's creature kills the bot's unit and the server offers (choices 3,
  // no countdown). Under `Open` the bot sends its 0x15a once and reads until the 0x88c marks
  // the unit alive again, whichever read holds it, while the clock (1 ms a read) is under the
  // wait of 10 ms; with none by then it raises `Silent`, not `ChoiceRefused`, which `Final`
  // gives for the same absence. A unit marked dead is the plan's, not a timeout: the death
  // is answered.
  let open = open_for(wait_ms: open_wait_ms, step_ms: 1)
  let answered_at_once =
    killed_once_at_the_press(watching: open, aftermath: Revives(dying_again: 0))
  let answered_late =
    killed_once_at_the_press(
      watching: open,
      aftermath: AnswersAfter(reads: 3, dying_again: False),
    )
  let never_answered =
    killed_once_at_the_press(watching: open, aftermath: Refuses)
  list.each(
    [
      #("answered at once", answered_at_once),
      #("answered after three quiet reads", answered_late),
    ],
    fn(row) {
      let #(name, run) = row
      let assert Played(played) = run.ended
        as {
          name
          <> ": a death that is answered raises nothing and the run does not fail"
        }
      assert played.stopped == None as { name <> ": no stop ends the run" }
      assert list.length(choices_sent(run:)) == 1
        as { name <> ": one 0x15a, not sent again while the bot waits" }
    },
  )
  raised_silent(
    run: never_answered,
    waiting_for: "the answer to resurrection choice 1",
    row: "no alive frame",
  )
  assert list.length(choices_sent(run: never_answered)) == 1
    as "the choice was sent once before the wait ran out"
  assert never_answered.reads > answered_late.reads
    as "the wait for an answer that never comes read until the clock ran out"
  // The unit's alive news that comes late in the same read as its new death is an answer too
  // (the wait's second branch: the news came, the unit is dead again): the bot answers the new
  // death with a second choice, which a wait for the unit alive alone would not send. The peer
  // answers the second choice never, so the run ends in that wait.
  let back_and_dead_again =
    killed_once_at_the_press(
      watching: open,
      aftermath: AnswersAfter(reads: 3, dying_again: True),
    )
  raised_silent(
    run: back_and_dead_again,
    waiting_for: "the answer to resurrection choice 1",
    row: "the unit back and dead again in one late read",
  )
  assert list.length(choices_sent(run: back_and_dead_again)) == 2
    as "the alive news with a new death is answered with a second choice"
  // A death in a wait for a stand-in's credit, where no step of the bot's own is at fault: the
  // dead unit is the plan's to answer, so the wait raises no `Silent` and the run goes on to the
  // credit that comes after the choice, with the quest resumed and not set aside.
  with_3480_a_stand_in(fn(tables) {
    let run =
      run_past_the_landing_over(
        watching: Watching(..open, until: fn(log) {
          quest_plan.progress_of(log:, quest_id: 3480, slot: 1) > 0
        }),
        tables:,
        more: [],
        spawned: [],
        first: dying_in_the_wait_for_3480(),
      )
    let assert Played(played) = run.ended
      as "a death in a wait for a credit raises no Silent, and the run goes on to the credit of both slots"
    assert played.stopped == None as "no stop ends the run"
    assert list.length(choices_sent(run:)) == 1
      as "the death in the wait is answered once"
    assert list.all(played.aside, fn(aside) { aside.quest_id != 3480 })
      as "the quest the bot died in is resumed, not set aside"
  })
}

pub fn a_dead_bot_whose_offer_comes_in_a_later_read_answers_it_and_one_whose_offer_never_comes_raises_silent_under_open_silence_test() -> Nil {
  use <- owned_test.run(60_000)
  // The press of 3480's creature kills the bot's unit, and the server writes the 0x88c in that
  // read with no 0x1b3: the offer is a frame of its own, which a later read can hold. Under
  // `Open` the bot reads again until the offer comes, whichever read holds it while the clock
  // (1 ms a read) is under the wait of 10 ms, and a read where the clock reaches the wait is
  // judged before time, so an offer on it is answered; the offer is answered once and the quest
  // goes on. With none by then the run raises `Silent`, not the halt that `Final` gives the
  // same absence.
  let open = open_for(wait_ms: open_wait_ms, step_ms: 1)
  let waiting_for = "the offer for the death of the bot's unit"
  let answered =
    list.map([1, 2, open_wait_ms - 1, open_wait_ms], fn(nth) {
      #(
        "the offer on read " <> int.to_string(nth),
        killed_once_at_the_press(
          watching: open,
          aftermath: OffersAfter(reads: Some(nth)),
        ),
      )
    })
  list.each(answered, fn(row) {
    let #(name, run) = row
    let assert Played(played) = run.ended
      as { name <> ": a late offer is answered and the run does not fail" }
    assert played.stopped == None as { name <> ": no stop ends the run" }
    assert list.length(choices_sent(run:)) == 1
      as { name <> ": one 0x15a for the one offer" }
    assert list.length(list.unique(presses_at(sent: run.sent, unit: 0x2400)))
      == 2
      as { name <> ": the quest is resumed: the press is made again" }
  })
  let too_late =
    killed_once_at_the_press(
      watching: open,
      aftermath: OffersAfter(reads: Some(open_wait_ms + 1)),
    )
  let never =
    killed_once_at_the_press(
      watching: open,
      aftermath: OffersAfter(reads: None),
    )
  raised_silent(
    run: too_late,
    waiting_for:,
    row: "the offer one read after the wait",
  )
  raised_silent(run: never, waiting_for:, row: "no offer")
  assert choices_sent(run: never) == []
    as "a dead unit with no offer is sent no choice"
  assert too_late.reads == never.reads
    as "the offer one read late was never read: the wait ended at the same read count"
  // Under `Final` a read gives all the server wrote, so a dead unit with no offer in it is the
  // halt, whether or not the peer would write the offer in a later read.
  list.each(
    [#("an offer on the first read", Some(1)), #("no offer", None)],
    fn(row) {
      let #(name, reads) = row
      let run =
        killed_once_at_the_press(
          watching: unwatched(),
          aftermath: OffersAfter(reads:),
        )
      let assert Played(played) = run.ended
        as { name <> " under Final: the halt is a stop, not a failure" }
      assert case played.stopped {
        Some(stops.PressRefusedDead(..)) -> True
        _ -> False
      }
        as { name <> " under Final: the run ends with the press's halt" }
      assert choices_sent(run:) == []
        as { name <> " under Final: no choice is sent" }
    },
  )
}

pub fn a_dead_bot_whose_window_closed_and_whose_unit_comes_back_in_a_later_read_goes_on_and_one_never_brought_back_raises_silent_under_open_silence_test() -> Nil {
  use <- owned_test.run(60_000)
  // The offer holds a countdown of 4000 ms, and the read the bot makes after waiting it out
  // holds the window closed with the unit still marked dead: the 0x88c alive is a frame of its
  // own, which a later read can hold. Under `Open` the bot reads again until it comes, as in
  // the test of the late offer, and the run goes on with no choice sent; with none by then the
  // run raises `Silent`, not the halt that `Final` gives the same absence.
  let open = open_for(wait_ms: open_wait_ms, step_ms: 1)
  let waiting_for = "the bot's unit alive after its offer closed"
  let back = fn(reads) {
    killed_once_at_the_press(
      watching: open,
      aftermath: BackAfter(cooldown_ms: 4000, reads:),
    )
  }
  let came_back =
    list.map([1, 2, open_wait_ms - 1, open_wait_ms], fn(nth) {
      #("the unit back on read " <> int.to_string(nth), back(Some(nth)))
    })
  list.each(came_back, fn(row) {
    let #(name, run) = row
    let assert Played(played) = run.ended
      as { name <> ": a unit that comes back late does not fail the run" }
    assert played.stopped == None as { name <> ": no stop ends the run" }
    assert list.contains(run.advances, 4000)
      as { name <> ": the bot waited the countdown" }
    assert choices_sent(run:) == []
      as { name <> ": the window closed, so no choice is sent" }
    assert list.length(list.unique(presses_at(sent: run.sent, unit: 0x2400)))
      == 2
      as { name <> ": the quest is resumed: the press is made again" }
  })
  let too_late = back(Some(open_wait_ms + 1))
  let never = back(None)
  raised_silent(
    run: too_late,
    waiting_for:,
    row: "the unit back one read after the wait",
  )
  raised_silent(run: never, waiting_for:, row: "the unit never back")
  assert choices_sent(run: never) == []
    as "the window closed, so no choice is sent"
  assert too_late.reads == never.reads
    as "the unit back one read late was never read: the wait ended at the same read count"
  // Under `Final` a closed window with the unit still marked dead is the halt.
  list.each(
    [
      #("the unit back on the first read", Some(1)),
      #("the unit never back", None),
    ],
    fn(row) {
      let #(name, reads) = row
      let run =
        killed_once_at_the_press(
          watching: unwatched(),
          aftermath: BackAfter(cooldown_ms: 4000, reads:),
        )
      let assert Played(played) = run.ended
        as { name <> " under Final: the halt is a stop, not a failure" }
      assert case played.stopped {
        Some(stops.PressRefusedDead(..)) -> True
        _ -> False
      }
        as { name <> " under Final: the run ends with the press's halt" }
      assert choices_sent(run:) == []
        as { name <> " under Final: no choice is sent" }
    },
  )
}

pub fn a_death_countdown_longer_than_the_wait_is_waited_out_and_chosen_once_under_open_silence_test() -> Nil {
  use <- owned_test.run(60_000)
  // The offer's countdown is a wait the offer's own rule ends (`death_answer.answer`), and no
  // wait of the silence setting is open while it runs: a countdown of 4000 ms under a wait of
  // 1 ms is waited out, and the one choice is sent after it.
  let run =
    killed_once_at_the_press(
      watching: open_for(wait_ms: 1, step_ms: 1),
      aftermath: WaitedOut(cooldown_ms: 4000),
    )
  let assert Played(played) = run.ended
    as "a countdown longer than the wait raises no Silent and the run does not fail"
  assert played.stopped == None as "no stop ends the run"
  assert list.filter(run.advances, fn(ms) { ms == 4000 }) == [4000]
    as "the clock is moved by the countdown once"
  assert list.length(choices_sent(run:)) == 1 as "one choice, after the wait"
}

pub fn every_frame_the_bot_takes_in_reaches_the_heard_hook_in_order_and_a_set_aside_reaches_the_next_one_test() -> Nil {
  use <- owned_test.run(60_000)
  // `took` is the one intake: the frames of each read, whether `settle`, `read_until` or a
  // `quest_bot` read through `Env.reading` made it, go to `Env.heard` in order with the quests
  // set aside so far.
  let heard = process.new_subject()
  let run =
    run_past_the_landing_answering(
      watching: Watching(..unwatched(), heard: recording(into: heard)),
      more: [],
      spawned: [],
      first: fn(_, _) { [] },
    )
  let assert Played(played) = run.ended as "the run goes on to its end"
  let calls = heard_so_far(heard:)
  assert list.flat_map(calls, fn(call) { call.0 }) == played.frames
    as "the frames the hook got, in order, are every frame the run holds"
  assert list.any(calls, fn(call) {
    call.0 == [quest_plan_support.told(quest: 10_528, state: 3)]
  })
    as "the answer of the bot's talk, read through the environment's reading, reached the hook alone"
  assert list.any(calls, fn(call) {
    list.any(call.0, fn(frame) { frame.message_id == 0x00AD })
  })
    as "the landing's frames, read until the chat channel's, reached the hook"
  // The quests set aside: each list the hook got is the head of the list the run ends with, and
  // the first quest set aside reaches a call. The list of a call is the bot's at that read, so
  // quests set aside after the last read reach no call; `Played.aside` is the final list.
  let quests = fn(asides: List(quest_plan.Aside)) {
    list.map(asides, fn(aside) { aside.quest_id })
  }
  let ended_with = quests(played.aside)
  assert ended_with != [] as "the run sets quests aside"
  let lists = list.map(calls, fn(call) { quests(call.1) })
  assert list.all(lists, fn(heard_aside) {
    list.take(ended_with, list.length(heard_aside)) == heard_aside
  })
    as "the aside list the hook got is never out of order or ahead of the run's"
  assert list.any(lists, fn(heard_aside) {
    list.take(ended_with, 1) == list.take(heard_aside, 1)
  })
    as "the first quest set aside reaches a call"
  // A quest set aside reaches the next call: 3480's wait for a stand-in's credit that never
  // comes ends in its set-aside, and nothing is sent while the bot waits, so the first message it
  // sends after the accept is the plan's next step, and the read it is sent in is the first
  // read after the set-aside.
  with_3480_a_stand_in(fn(tables) {
    let seen = process.new_subject()
    let accepting = answering_the_accept_of_3480(credit_on_read: None)
    let run =
      run_past_the_landing_over(
        watching: Watching(..unwatched(), heard: fn(_, aside) {
          process.send(seen, Called(aside: quests(aside)))
        }),
        tables:,
        more: [],
        spawned: [],
        first: fn(peer, sent) {
          process.send(
            seen,
            Asked(sent: list.map(sent, fn(f) { f.message_id })),
          )
          accepting(peer, sent)
        },
      )
    let assert Played(_) = run.ended as "the run goes on to its end"
    let #(until_the_accept, from_the_accept) =
      list.split_while(
        already_there.drained(
          from: seen,
          because: "the run asked and called the hook itself, in this process",
        ),
        fn(event) { event != Asked(sent: [quest_accept.message_id]) },
      )
    let #(waiting, moved_on) =
      list.split_while(list.drop(from_the_accept, 1), fn(event) {
        case event {
          Asked(sent: []) | Called(..) -> True
          Asked(..) -> False
        }
      })
    let has_3480 = fn(event) {
      case event {
        Called(aside:) -> list.contains(aside, 3480)
        Asked(..) -> False
      }
    }
    assert list.contains(waiting, Asked(sent: []))
      as "the bot waited for the credit, reading with nothing sent"
    assert !list.any(list.append(until_the_accept, waiting), has_3480)
      as "no call carries 3480 until the bot moves on from its wait"
    let assert [Asked(..), Called(aside:), ..] = moved_on
      as "the read that carries the bot's next message is called"
    assert list.contains(aside, 3480)
      as "the first call after the set-aside carries 3480"
  })
}

/// What a run over a scripted peer saw, in order: a read, with the ids of the messages the client
/// sent before it, and a call of `Env.heard`, with the quests it carried as set aside.
type Seen {
  Asked(sent: List(Int))
  Called(aside: List(Int))
}

pub fn under_open_silence_a_grant_that_comes_late_is_awaited_and_none_ends_the_wait_as_under_final_test() -> Nil {
  use <- owned_test.run(60_000)
  // Once 10528 is turned in at the landing's receiver the plan waits for the server's grant of
  // the next quest. Under `Open` a grant on the fifth read is brought, though the plan's
  // three reads are spent; with none by the wait of 10 ms the wait ends as it does under
  // `Final` (the end of a route has no grant): the plan goes on to take 3480, and no `Silent`
  // is raised. The run ends where the log holds 3480 or the plan's next action is its accept.
  let tables = fixture_tables.shared()
  let sources =
    quest_plan_support.zone_sources_over(
      tables:,
      spawned: quest_plan_support.everyone_spawned(tables:),
    )
  let at_3480 = fn(log) {
    list.contains(quest_plan.quest_ids(log:), 3480)
    || quest_plan.named(action: quest_plan.next(sources:, log:))
    == Some(#(3480, None))
  }
  let run_with = fn(silence: Watching, first) {
    run_past_the_landing_answering(
      watching: Watching(..silence, until: at_3480),
      more: [],
      spawned: [],
      first:,
    )
  }
  let open = open_for(wait_ms: open_wait_ms, step_ms: 1)
  let granting_on_read = fn(nth) {
    let turned_in = process.new_subject()
    let waited = process.new_subject()
    fn(_peer, sent: List(Frame)) {
      case
        talked_to(sent:, unit: 0x2200),
        tutorial_bot_support.count(of: turned_in)
      {
        True, _ -> {
          process.send(turned_in, Nil)
          []
        }
        False, 0 -> []
        False, _ -> {
          process.send(waited, Nil)
          case tutorial_bot_support.count(of: waited) == nth {
            True -> [quest_plan_support.told(quest: 3480, state: 1)]
            False -> []
          }
        }
      }
    }
  }
  let late = run_with(open, granting_on_read(5))
  let none = run_with(open, fn(_, _) { [] })
  let as_final = run_with(unwatched(), fn(_, _) { [] })
  // A wait that runs out inside the plan's three reads is no shorter than they are: the plan's
  // bound is the least a wait reads, so the run reads as many times as under `Final` and ends.
  let in_two =
    run_with(
      open_for(wait_ms: 2, step_ms: 1),
      read_at_most(ceiling: as_final.reads + 40, answer: fn(_, _) { [] }),
    )
  let assert Played(_) = in_two.ended
    as "a wait of two reads with no grant raises nothing and ends Ok"
  assert in_two.reads == as_final.reads
    as "a wait of two reads reads as often as the plan's three, no more"
  let assert Played(_) = late.ended
    as "a grant on the fifth read raises nothing: it is brought and the run ends Ok"
  let assert Played(_) = none.ended
    as "no grant by the wait is no Silent: the wait ends Ok as under Final"
  let assert Played(_) = as_final.ended as "the run under Final ends Ok"
  assert late.reads < none.reads
    as "the wait with no grant read on until the clock ran out"
  assert as_final.reads < none.reads
    as "Final's wait is the plan's three reads, shorter than the wait of 10 ms"
}

/// Whether the messages include the accept of a quest (0x35B).
fn accepts(sent sent: List(Frame)) -> Bool {
  list.any(sent, fn(frame) { frame.message_id == quest_accept.message_id })
}

/// The peer's `first` for an action the bot sends and the server answers in a later read: the
/// read in which the messages the bot sent satisfy `is_the_action` is the action's own, and
/// `answer`, given the peer and those messages, is what the `nth` read after it holds (the
/// action's own read for `Some(0)`, no read for `None`). Every other read holds nothing.
fn answering_late(
  to is_the_action: fn(List(Frame)) -> Bool,
  with answer: fn(tutorial_bot_support.Peer, List(Frame)) -> List(Frame),
  on_read nth: Option(Int),
) -> fn(tutorial_bot_support.Peer, List(Frame)) -> List(Frame) {
  let acted = process.new_subject()
  let waited = process.new_subject()
  fn(peer, sent) {
    case tutorial_bot_support.recorded(in: acted), is_the_action(sent) {
      [action, ..], _ -> {
        process.send(waited, Nil)
        case Some(tutorial_bot_support.count(of: waited)) == nth {
          True -> answer(peer, action)
          False -> []
        }
      }
      [], True -> {
        process.send(acted, sent)
        case nth {
          Some(0) -> answer(peer, sent)
          Some(_) | None -> []
        }
      }
      [], False -> []
    }
  }
}

/// `then`, except that the accept of 3480 is told at once (state 1).
fn after_the_accept_of_3480(
  then then: fn(tutorial_bot_support.Peer, List(Frame)) -> List(Frame),
) -> fn(tutorial_bot_support.Peer, List(Frame)) -> List(Frame) {
  fn(peer, sent) {
    case accepts(sent:) {
      True -> [quest_plan_support.told(quest: 3480, state: 1)]
      False -> then(peer, sent)
    }
  }
}

/// Asserts that the run went on past an answer that came `later` reads after the action's own:
/// it played to where its `until` held with no stop and no quest set aside, and read `later`
/// times more than the run `at_once`, which was answered in the action's own read.
fn went_on_with_a_late_answer(
  run run: PeerRun,
  at_once at_once: PeerRun,
  later later: Int,
  row row: String,
) -> Nil {
  let assert Played(played) = run.ended
    as { row <> ": the answer ends the wait, the run does not fail" }
  assert played.stopped == None as { row <> ": no stop ends the run" }
  assert played.aside == []
    as {
      row
      <> ": no quest is set aside, but "
      <> string.join(list.map(played.aside, fn(aside) { aside.reason }), "; ")
    }
  assert run.reads == at_once.reads + later
    as { row <> ": the wait read once for each read the answer was late" }
}

/// Asserts that the run raised `Silent` for the wait on `waiting_for` after the ten reads of
/// the wait that began at the action's own read, which the run `at_once` is answered in and
/// then makes `go_reads` more reads that the run that never hears the answer does not make
/// (the read of a press's go).
fn silent_for(
  run run: PeerRun,
  at_once at_once: PeerRun,
  go_reads go_reads: Int,
  waiting_for waiting_for: String,
  row row: String,
) -> Nil {
  raised_silent(run:, waiting_for:, row:)
  assert run.reads == at_once.reads - go_reads + open_wait_ms
    as { row <> ": the wait read ten times, the clock's wait, and no more" }
}

/// The run past the landing in which the accept of 3480 is answered with the quest's state in
/// the `told_on_read`-th read after the accept's own, and that ends once the log holds the
/// quest.
fn accept_run(
  watching watching: Watching,
  told_on_read told_on_read: Option(Int),
) -> PeerRun {
  run_past_the_landing_answering(
    watching: Watching(..watching, until: fn(log) {
      quest_plan.state_of(log:, quest_id: 3480) != None
    }),
    more: [],
    spawned: [],
    first: answering_late(
      to: accepts,
      with: fn(_, _) { [quest_plan_support.told(quest: 3480, state: 1)] },
      on_read: told_on_read,
    ),
  )
}

pub fn an_accept_whose_quest_state_comes_in_a_later_read_goes_on_and_one_that_never_comes_raises_silent_under_open_silence_test() -> Nil {
  use <- owned_test.run(60_000)
  // The accept of 3480 at its giver (Creature2 11061) is answered with the quest's state
  // (0x35C). Under `Open` the accept's own read holding none is no end: the state is brought
  // from any of the ten reads of the wait, the last one included (evidence is judged before
  // time), and with none by then the run raises `Silent`, not the quest set aside that the
  // same absence is under `Final`.
  let open = open_for(wait_ms: open_wait_ms, step_ms: 1)
  let at_once = accept_run(watching: open, told_on_read: Some(0))
  went_on_with_a_late_answer(
    run: at_once,
    at_once:,
    later: 0,
    row: "the state in the accept's own read",
  )
  list.each([1, 2, open_wait_ms], fn(later) {
    went_on_with_a_late_answer(
      run: accept_run(watching: open, told_on_read: Some(later)),
      at_once:,
      later:,
      row: "the state on read " <> int.to_string(later) <> " after the accept",
    )
  })
  list.each(
    [
      #(Some(open_wait_ms + 1), "the state one read after the wait"),
      #(None, "no state"),
    ],
    fn(row) {
      let run = accept_run(watching: open, told_on_read: row.0)
      silent_for(
        run:,
        at_once:,
        go_reads: 0,
        waiting_for: "the accept of quest 3480",
        row: row.1,
      )
      assert list.length(sent_of(run:, id: quest_accept.message_id)) == 1
        as { row.1 <> ": the accept was sent once, not again" }
    },
  )
  // Under `Final` the accept's own read is the only one: a state in a later read is too late,
  // and the quest is set aside with the reason it has today.
  let late_under_final =
    accept_run(watching: unwatched(), told_on_read: Some(1))
  let assert Played(played) = late_under_final.ended
    as "a blocked accept past the landing does not fail the run"
  let assert Ok(aside) =
    list.find(played.aside, fn(aside) { aside.quest_id == 3480 })
    as "an accept answered late is set aside under Final"
  assert string.contains(aside.reason, "gave no quest state")
    as { "with today's reason: " <> aside.reason }
  let at_once_under_final =
    accept_run(watching: unwatched(), told_on_read: Some(0))
  went_on_with_a_late_answer(
    run: at_once_under_final,
    at_once: at_once_under_final,
    later: 0,
    row: "under Final the state in the accept's own read",
  )
}

/// The run past the landing in which the bot talks to Creature2 10334 (unit 0x2500) for
/// quest 3170's slot 0 and the server's progress of that slot comes in the `progress_on_read`-th
/// read after the talk's own; it ends once the log holds the progress.
fn talk_run(
  watching watching: Watching,
  progress_on_read progress_on_read: Option(Int),
) -> PeerRun {
  run_past_the_landing_answering(
    watching: Watching(..watching, until: fn(log) {
      quest_plan.progress_of(log:, quest_id: 3170, slot: 0) >= 1
    }),
    more: [
      quest_plan_support.told(quest: 3170, state: 1),
      ..tutorial_bot_support.standing_beside_the_player(
        unit_id: 0x2500,
        creature_id: 10_334,
      )
    ],
    spawned: [10_334],
    first: answering_late(
      to: fn(sent) { talked_to(sent:, unit: 0x2500) },
      with: fn(_, _) {
        [quest_plan_support.credited(quest: 3170, slot: 0, progress: 1)]
      },
      on_read: progress_on_read,
    ),
  )
}

pub fn a_talk_whose_progress_comes_in_a_later_read_goes_on_and_one_that_never_comes_raises_silent_under_open_silence_test() -> Nil {
  use <- owned_test.run(60_000)
  // The talk to Creature2 10334 counts slot 0 of 3170 when the server's 0x361 says so. Under
  // `Open` the talk's own read holding none is no end, as for the accept.
  let open = open_for(wait_ms: open_wait_ms, step_ms: 1)
  let at_once = talk_run(watching: open, progress_on_read: Some(0))
  went_on_with_a_late_answer(
    run: at_once,
    at_once:,
    later: 0,
    row: "the progress in the talk's own read",
  )
  list.each([1, 2, open_wait_ms], fn(later) {
    let run = talk_run(watching: open, progress_on_read: Some(later))
    went_on_with_a_late_answer(
      run:,
      at_once:,
      later:,
      row: "the progress on read " <> int.to_string(later) <> " after the talk",
    )
    assert list.length(
        list.filter(run.sent, fn(frame) { frame.message_id == 0x07EA }),
      )
      == list.length(
        list.filter(at_once.sent, fn(frame) { frame.message_id == 0x07EA }),
      )
      as "the wait sent no talk of its own"
  })
  let waiting_for =
    "the progress of objective slot 0 of quest 3170 after the talk to unit "
    <> int.to_string(0x2500)
    <> " of Creature2 10334"
  list.each(
    [
      #(Some(open_wait_ms + 1), "the progress one read after the wait"),
      #(None, "no progress"),
    ],
    fn(row) {
      silent_for(
        run: talk_run(watching: open, progress_on_read: row.0),
        at_once:,
        go_reads: 0,
        waiting_for:,
        row: row.1,
      )
    },
  )
  // Under `Final` a progress in a later read is too late: the quest is set aside with the
  // reason it has today.
  let late_under_final =
    talk_run(watching: unwatched(), progress_on_read: Some(1))
  let assert Played(played) = late_under_final.ended
    as "a blocked talk past the landing does not fail the run"
  let assert Ok(aside) =
    list.find(played.aside, fn(aside) { aside.quest_id == 3170 })
    as "a talk answered late is set aside under Final"
  assert string.contains(
    aside.reason,
    "did not progress objective slot 0 of quest 3170",
  )
    as { "with today's reason: " <> aside.reason }
}

/// The run past the landing of the press on Creature2 11070 (unit 0x2400) for quest 3480's
/// slot 0, in which `answer`, given the peer and the press's client cast id, is what the
/// `answered_on_read`-th read after the press's own holds; it ends once the slot is credited.
fn creature_press_run(
  watching watching: Watching,
  answered_on_read answered_on_read: Option(Int),
  answer answer: fn(tutorial_bot_support.Peer, Int) -> List(Frame),
) -> PeerRun {
  run_past_the_landing_answering(
    watching: Watching(..watching, until: fn(log) {
      quest_plan.progress_of(log:, quest_id: 3480, slot: 0) >= 1
    }),
    more: tutorial_bot_support.standing_beside_the_player(
      unit_id: 0x2400,
      creature_id: 11_070,
    ),
    spawned: [11_070],
    first: after_the_accept_of_3480(then: answering_late(
      to: fn(sent) { presses_at(sent:, unit: 0x2400) != [] },
      with: fn(peer, sent) {
        let assert [client_cast_id, ..] = presses_at(sent:, unit: 0x2400)
          as "the read holds a press at the unit"
        answer(peer, client_cast_id)
      },
      on_read: answered_on_read,
    )),
  )
}

/// The client cast ids of the tool presses (0x9D) among these messages, in order.
fn tool_presses_in(sent sent: List(Frame)) -> List(Int) {
  list.map(tutorial_bot_support.tool_messages(sent:), fn(press) {
    press.client_cast_id
  })
}

/// The run before the landing of quest 5041, whose slot 0 is the press of a tool (Spell4 28447)
/// at one of the seven creatures of TargetGroup 2049, one of which (Creature2 19895, unit
/// 0x2001) stands beside the player. `answer`, given the peer and the press's client cast id,
/// is what the `answered_on_read`-th read after the press's own holds; the run ends once the
/// slot is credited.
fn tool_run(
  watching watching: Watching,
  answered_on_read answered_on_read: Option(Int),
  answer answer: fn(tutorial_bot_support.Peer, Int) -> List(Frame),
) -> PeerRun {
  let peer = tutorial_bot_support.scripted_peer(limit: socket_read.Open)
  tutorial_bot_support.write_frames(
    peer:,
    frames: tutorial_bot_support.standing_beside_the_player(
      unit_id: 0x2001,
      creature_id: 19_895,
    ),
  )
  let first =
    answering_late(
      to: fn(sent) { tool_presses_in(sent:) != [] },
      with: fn(peer, sent) {
        let assert [client_cast_id, ..] = tool_presses_in(sent:)
          as "the read holds a tool press"
        answer(peer, client_cast_id)
      },
      on_read: answered_on_read,
    )
  held_quest_run(
    peer:,
    quest: 5041,
    entry: tutorial_bot_support.entry_with(
      quest_id: 5041,
      bag: tutorial_bot_support.medic_bag,
    ),
    watching: Watching(..watching, until: fn(log) {
      quest_plan.progress_of(log:, quest_id: 5041, slot: 0) >= 1
    }),
    answer: fn(sent) { first(peer, sent) },
  )
}

/// The run before the landing of a character whose entry tells what `entry` holds, from the
/// quest it holds, which ends where `watching.until` says.
fn held_quest_run(
  peer peer: tutorial_bot_support.Peer,
  quest quest_id: Int,
  entry entry: List(Frame),
  watching watching: Watching,
  answer answer: fn(List(Frame)) -> List(Frame),
) -> PeerRun {
  run_over_peer_until(
    spawns: None,
    peer:,
    entry:,
    sources: quest_plan_support.sources(),
    route_start: quest_id,
    watching:,
    answer:,
  )
}

/// What the peer answers a press of the tool of 5041: its confirmation, once the peer has
/// written to the connection the credit that the bot's wait for the go reads.
fn confirming_the_tool_press(
  peer: tutorial_bot_support.Peer,
  client_cast_id: Int,
) -> List(Frame) {
  tutorial_bot_support.write_frames(peer:, frames: [
    quest_plan_support.credited(quest: 5041, slot: 0, progress: 1),
  ])
  [
    cast_frame.confirmed_frame(
      client_cast_id:,
      start: tutorial_bot_support.started(
        cast_id: 70,
        spell4_id: 28_447,
        root: 28_447,
        caster: 0x2001,
      ),
    ),
  ]
}

pub fn a_press_whose_confirmation_comes_in_a_later_read_goes_on_and_one_that_never_comes_raises_silent_under_open_silence_test() -> Nil {
  use <- owned_test.run(60_000)
  // A press is answered with the server's confirmation (0x7FD) or refusal (0x7FC) of its
  // client cast id. Under `Open` the press's own read holding neither is no end, for the
  // activate press on a creature's unit and for the press of a tool alike.
  let open = open_for(wait_ms: open_wait_ms, step_ms: 1)
  let confirming = fn(peer, client_cast_id) {
    the_press_of_3480_kills(kills: 0).through(peer, client_cast_id)
  }
  let at_once =
    creature_press_run(
      watching: open,
      answered_on_read: Some(0),
      answer: confirming,
    )
  went_on_with_a_late_answer(
    run: at_once,
    at_once:,
    later: 0,
    row: "the confirmation in the press's own read",
  )
  list.each([1, 2, open_wait_ms], fn(later) {
    let run =
      creature_press_run(
        watching: open,
        answered_on_read: Some(later),
        answer: confirming,
      )
    let row = "the confirmation on read " <> int.to_string(later) <> " after it"
    went_on_with_a_late_answer(run:, at_once:, later:, row:)
    assert list.length(presses_at(sent: run.sent, unit: 0x2400)) == 1
      as { row <> ": the wait pressed nothing again" }
  })
  let creature_words =
    "the confirmation or refusal of the press on Creature2 11070"
  list.each(
    [
      #(Some(open_wait_ms + 1), "the confirmation one read after the wait"),
      #(None, "no answer"),
    ],
    fn(row) {
      let run =
        creature_press_run(
          watching: open,
          answered_on_read: row.0,
          answer: confirming,
        )
      silent_for(
        run:,
        at_once:,
        go_reads: 1,
        waiting_for: creature_words,
        row: row.1,
      )
      assert list.length(presses_at(sent: run.sent, unit: 0x2400)) == 1
        as { row.1 <> ": the press was sent once, not again" }
    },
  )
  // A refusal in a later read ends the path with the refusal, as one in the press's own read.
  let refused =
    creature_press_run(
      watching: open,
      answered_on_read: Some(3),
      answer: fn(_, client_cast_id) { [refused_as_dead(client_cast_id:)] },
    )
  let assert [client_cast_id] = presses_at(sent: refused.sent, unit: 0x2400)
    as "the press was sent once"
  let assert Played(played) = refused.ended
    as "a refusal in a later read is a stop, not a failure"
  assert played.stopped
    == Some(stops.PressRefused(client_cast_id:, results: [57]))
    as "the stop is the server's refusal of the press"
  // Under `Final` a confirmation in a later read is too late.
  let late_under_final =
    creature_press_run(
      watching: unwatched(),
      answered_on_read: Some(1),
      answer: confirming,
    )
  let assert Played(played) = late_under_final.ended
    as "an unanswered press past the landing does not fail the run"
  let assert Ok(aside) =
    list.find(played.aside, fn(aside) { aside.quest_id == 3480 })
    as "a press answered late is set aside under Final"
  assert string.contains(aside.reason, "neither confirmed")
    as { "with today's reason: " <> aside.reason }
  // The press of a tool: the same rows, before the landing, where an unanswered press fails
  // the run under `Final`.
  let tool_at_once =
    tool_run(
      watching: open,
      answered_on_read: Some(0),
      answer: confirming_the_tool_press,
    )
  went_on_with_a_late_answer(
    run: tool_at_once,
    at_once: tool_at_once,
    later: 0,
    row: "the tool press confirmed in its own read",
  )
  list.each([1, 2, open_wait_ms], fn(later) {
    let run =
      tool_run(
        watching: open,
        answered_on_read: Some(later),
        answer: confirming_the_tool_press,
      )
    let row =
      "the tool press confirmed on read " <> int.to_string(later) <> " after it"
    went_on_with_a_late_answer(run:, at_once: tool_at_once, later:, row:)
    assert list.length(tool_presses_in(sent: run.sent)) == 1
      as { row <> ": the wait pressed nothing again" }
  })
  let tool_words =
    "the confirmation or refusal of the press of tool spell 28447"
  list.each(
    [
      #(
        Some(open_wait_ms + 1),
        "the tool press confirmed one read after the wait",
      ),
      #(None, "no answer to the tool press"),
    ],
    fn(row) {
      let run =
        tool_run(
          watching: open,
          answered_on_read: row.0,
          answer: confirming_the_tool_press,
        )
      silent_for(
        run:,
        at_once: tool_at_once,
        go_reads: 1,
        waiting_for: tool_words,
        row: row.1,
      )
      assert list.length(tool_presses_in(sent: run.sent)) == 1
        as { row.1 <> ": the tool press was sent once, not again" }
    },
  )
  let tool_refused =
    tool_run(
      watching: open,
      answered_on_read: Some(3),
      answer: fn(_, client_cast_id) { [refused_as_dead(client_cast_id:)] },
    )
  let assert [tool_cast_id] = tool_presses_in(sent: tool_refused.sent)
    as "the tool press was sent once"
  let assert Played(played) = tool_refused.ended
    as "a refusal of a tool press in a later read is a stop, not a failure"
  assert played.stopped
    == Some(stops.PressRefused(client_cast_id: tool_cast_id, results: [57]))
    as "the stop is the server's refusal of the tool press"
  let tool_late_under_final =
    tool_run(
      watching: unwatched(),
      answered_on_read: Some(1),
      answer: confirming_the_tool_press,
    )
  let assert Stuck(stuck) = tool_late_under_final.ended
    as "an unanswered tool press before the landing fails the run under Final"
  assert string.contains(stuck.reason, "neither confirmed")
    as { "with today's reason: " <> stuck.reason }
}

/// The x of the one spawn place of Creature2 11070 in the walk rows, 1600 metres from where
/// the player's vector stands, which is outside its sight.
const place_x = 3000.0

/// The x of each position the message moves to, none for a message that is no 0x637.
fn moved_xs(frame: Frame) -> List(Float) {
  list.map(tutorial_bot_support.moved_places(frame), fn(at) { at.0 })
}

/// Whether the messages include a move (0x637) to a position at `x`.
fn moved_to_x(sent sent: List(Frame), x x: Float) -> Bool {
  list.any(sent, fn(frame) {
    case player_movement.decode(frame.body) {
      Ok(report) if frame.message_id == 0x0637 ->
        list.any(report.commands, fn(command) {
          case command {
            movement_command.Position(UnitPositionCommand(x: bits, ..)) ->
              bits == float32.to_bits(x)
            _ -> False
          }
        })
      _ -> False
    }
  })
}

/// The run past the landing of the press on Creature2 11070 (for 3480's slot 0) with no unit
/// of it in sight and one spawn place, in which a unit of it is shown at that place in the
/// `shown_on_read`-th read after the bot's move to the place. The server refuses the press on
/// that unit, so a run that found it ends with the refusal.
fn walk_run(
  watching watching: Watching,
  shown_on_read shown_on_read: Option(Int),
) -> PeerRun {
  walk_run_over(watching:, places: [place_x], shown_at: place_x, shown_on_read:)
}

/// The x of the second spawn place of Creature2 11070 in the rows that have two: 2000 metres
/// from the first and farther from the player, who stands at x 4600.65, so the bot goes to the
/// first place first, and the second is outside the sight of the first.
const second_place_x = 1000.0

/// `walk_run` over spawn places at these `places` (x of each), where the unit is shown at the
/// one at `shown_at`: the bot goes to the nearest place first.
fn walk_run_over(
  watching watching: Watching,
  places places: List(Float),
  shown_at shown_at: Float,
  shown_on_read shown_on_read: Option(Int),
) -> PeerRun {
  let shown =
    answering_late(
      to: fn(sent) { moved_to_x(sent:, x: shown_at) },
      with: fn(_, _) {
        tutorial_bot_support.standing_at(
          unit_id: 0x2400,
          creature_id: 11_070,
          x: shown_at,
        )
      },
      on_read: shown_on_read,
    )
  run_past_the_landing_answering(
    watching: Watching(
      ..watching,
      places: dict.from_list([
        #(11_070, list.map(places, fn(x) { #(x, -7.571, 494.996) })),
      ]),
    ),
    more: [],
    spawned: [11_070],
    first: after_the_accept_of_3480(then: fn(peer, sent) {
      case presses_at(sent:, unit: 0x2400) {
        [client_cast_id, ..] -> [refused_as_dead(client_cast_id:)]
        [] -> shown(peer, sent)
      }
    }),
  )
}

/// Asserts that the run of `walk_run` found the unit: it pressed it once and ended with the
/// server's refusal of that press.
fn pressed_the_unit_found(run run: PeerRun, row row: String) -> Nil {
  let assert [client_cast_id] = presses_at(sent: run.sent, unit: 0x2400)
    as { row <> ": the unit shown is pressed once" }
  let assert Played(played) = run.ended
    as { row <> ": the refusal is a stop, not a failure" }
  assert played.stopped
    == Some(stops.PressRefused(client_cast_id:, results: [57]))
    as { row <> ": the run ends with the refusal of that press" }
}

pub fn a_unit_shown_in_a_later_read_after_a_walk_is_found_and_none_shown_raises_silent_under_open_silence_test() -> Nil {
  use <- owned_test.run(60_000)
  // Past the landing the bot walks to a creature's spawn place and reads what the connection
  // shows there. Under `Open` the read of the move holding no unit is no end: a unit shown in
  // any of the ten reads after it is found, and with none by then the run raises `Silent`,
  // not the stop that names the creature (which is what a place with no unit is under
  // `Final`).
  let open = open_for(wait_ms: open_wait_ms, step_ms: 1)
  pressed_the_unit_found(
    run: walk_run(watching: open, shown_on_read: Some(0)),
    row: "the unit shown in the move's own read",
  )
  list.each([1, 2, open_wait_ms], fn(later) {
    pressed_the_unit_found(
      run: walk_run(watching: open, shown_on_read: Some(later)),
      row: "the unit shown on read "
        <> int.to_string(later)
        <> " after the move",
    )
  })
  list.each(
    [
      #(Some(open_wait_ms + 1), "the unit shown one read after the wait"),
      #(None, "no unit shown"),
    ],
    fn(row) {
      let run = walk_run(watching: open, shown_on_read: row.0)
      raised_silent(
        run:,
        waiting_for: "a unit of Creature2 11070 shown at its spawn rows",
        row: row.1,
      )
      assert presses_at(sent: run.sent, unit: 0x2400) == []
        as { row.1 <> ": nothing was pressed" }
    },
  )
  // Under `Final` the move's own read is the only one: a unit shown in a later read is too
  // late, and with no place left the quest is set aside with the stop that names the creature.
  pressed_the_unit_found(
    run: walk_run(watching: unwatched(), shown_on_read: Some(0)),
    row: "under Final the unit shown in the move's own read",
  )
  let late_under_final = walk_run(watching: unwatched(), shown_on_read: Some(1))
  assert presses_at(sent: late_under_final.sent, unit: 0x2400) == []
    as "under Final a unit shown in a later read is not pressed"
  let assert Played(played) = late_under_final.ended
    as "a place with no unit past the landing does not fail the run"
  assert list.find(played.aside, fn(aside) { aside.quest_id == 3480 })
    == Ok(quest_plan.Aside(
      quest_id: 3480,
      slot: Some(0),
      kind: aside_kind.NoUnitStands,
      reason: stops.describe(stop: stops.NoUnitStands(creature_ids: [11_070])),
    ))
    as "3480 is set aside at slot 0 with the words of the stop that names the creature"
}

pub fn a_walk_waits_at_each_empty_place_and_tries_the_next_and_raises_silent_after_the_last_under_open_silence_test() -> Nil {
  use <- owned_test.run(60_000)
  // Under `Open` a place that shows no unit is waited at for the wait, and the walk then goes
  // on to the next place, as it does at once under `Final`: it raises `Silent` only after the
  // wait at the last place. A unit shown in the wait at a place keeps the bot there.
  let open = open_for(wait_ms: open_wait_ms, step_ms: 1)
  let both = [place_x, second_place_x]
  let shown_in = [
    #(0, "in the move's own read"),
    #(1, "on read 1 after the move"),
    #(
      open_wait_ms,
      "on read " <> int.to_string(open_wait_ms) <> " after the move",
    ),
  ]
  list.each(shown_in, fn(shown) {
    let row = "the unit shown at the second place " <> shown.1
    let run =
      walk_run_over(
        watching: open,
        places: both,
        shown_at: second_place_x,
        shown_on_read: Some(shown.0),
      )
    assert moved_to_x(sent: run.sent, x: place_x)
      as { row <> ": the first place was visited and found empty" }
    pressed_the_unit_found(run:, row:)
  })
  list.each(shown_in, fn(shown) {
    let row = "the unit shown at the first place " <> shown.1
    let run =
      walk_run_over(
        watching: open,
        places: both,
        shown_at: place_x,
        shown_on_read: Some(shown.0),
      )
    assert !moved_to_x(sent: run.sent, x: second_place_x)
      as {
        row <> ": the bot stands where the unit is shown, it does not walk on"
      }
    pressed_the_unit_found(run:, row:)
  })
  list.each(
    [
      #(None, "no unit shown at either place", place_x),
      #(
        Some(open_wait_ms + 1),
        "the unit shown at the last place one read after the wait",
        second_place_x,
      ),
    ],
    fn(row) {
      let run =
        walk_run_over(
          watching: open,
          places: both,
          shown_at: row.2,
          shown_on_read: row.0,
        )
      assert moved_to_x(sent: run.sent, x: second_place_x)
        as { row.1 <> ": the bot went on to the last place before it gave up" }
      raised_silent(
        run:,
        waiting_for: "a unit of Creature2 11070 shown at its spawn rows",
        row: row.1,
      )
      assert presses_at(sent: run.sent, unit: 0x2400) == []
        as { row.1 <> ": nothing was pressed" }
    },
  )
  // Under `Final` the next place is tried at once, with no wait at the first.
  let final =
    walk_run_over(
      watching: unwatched(),
      places: both,
      shown_at: second_place_x,
      shown_on_read: Some(0),
    )
  assert moved_to_x(sent: final.sent, x: place_x)
    as "under Final the first place was visited"
  pressed_the_unit_found(
    run: final,
    row: "under Final the unit shown at the second place",
  )
}

pub fn every_reader_of_a_created_unit_has_an_arm_for_a_pickup_unit_test() -> Nil {
  use <- owned_test.run(5000)
  // A pickup unit (type 18, the loot pinata) is neither a player nor a creature: each reader of
  // a 0x262 takes it without a crash and counts it as neither.
  let pickup = tutorial_bot_support.created_pickup(unit_id: 0x2001)
  let units = heard([pickup])
  assert units.creatures == dict.new()
    as "the tutorial bot books no creature for a pickup"
  assert finding.nearest(units:, from: beast_at, creatures: [battle_beast])
    == Error(Nil)
    as "and finds no creature to fight at it"
  let sight =
    load_sight.read(
      sight: load_sight.new(own_unit_id: 1),
      frame: pickup,
      at_us: 0,
    )
  assert load_sight.players_shown(sights: [sight]) == 0
    as "the load sight counts no player shown for a pickup"
  assert sight.shown == set.new() as "and holds no unit shown"
  let others = game_client.observe(others: dict.new(), frame: pickup)
  assert dict.keys(others) == [0x2001]
    as "observe holds the pickup at its place, as it holds a static object"
  assert game_client.creatures_created_in(frames: [pickup]) == []
    as "no creature is taken from it"
  assert case game_client.created_unit(body: pickup.body) {
    Ok(game_client.PickupCreated(unit:)) -> unit.unit_id == 0x2001
    _ -> False
  }
    as "the client's reader of 0x262 names it a pickup with its unit id"
}

/// The bot's own unit in the cast scenarios: the unit the exile's death frames name.
const casting_unit = 1

/// The progress frame the go of a cast writes: 0x361 of quest 5041's slot 0.
fn progress_frame() -> Frame {
  quest_plan_support.credited(quest: 5041, slot: 0, progress: 1)
}

pub fn went_with_a_read_holding_the_players_own_death_and_no_progress_frame_returns_the_death_halt_test() -> Nil {
  use <- owned_test.run(20_000)
  // The run2.log of the hang held three frames after the cast of the bot's own unit: its
  // 0x88c, the 0x1b3 offer and the ghost's 0x636 (`dying`), and no 0x361: the player died
  // in the cast, so the progress the go would write never comes.
  let died = dying(own: casting_unit, cooldown_ms: 5000)
  assert list.map(died, fn(frame) { frame.message_id })
    == [0x088C, 0x01B3, 0x0636]
    as "the frames are the three of run2.log"
  let game = tutorial_bot_support.peer_game(limit: socket_read.Open)
  // Under `Final` the one settled read holds them.
  let assert Error(quest_bot.Died(frames: final_frames, have: _)) =
    quest_bot.went(
      game:,
      have: <<>>,
      read: fn(_, have) { #(died, have) },
      silence: silence.Final,
      own: casting_unit,
    )
    as "a Final read of the own unit's death and no 0x361 returns the death halt"
  assert final_frames == died as "with every frame the read held"
  // Under `Open` they are on the connection: the wait for the 0x361 ends at the death, not at
  // the owned test's timeout.
  let assert Error(quest_bot.Died(frames: open_frames, have: _)) =
    quest_bot.went(
      game:,
      have: tutorial_bot_support.wrapped(frames: died),
      read: fn(_, have) { #([], have) },
      silence: silence.Open(wait_ms: 1000, now: fn() { 0 }),
      own: casting_unit,
    )
    as "an Open read of the own unit's death and no 0x361 returns the death halt"
  assert open_frames == died as "with every frame the connection held"
  // The progress frame with the death is no death halt: the cast went before the unit died.
  let assert Ok(#(went, _)) =
    quest_bot.went(
      game:,
      have: <<>>,
      read: fn(_, have) { #([progress_frame(), ..died], have) },
      silence: silence.Final,
      own: casting_unit,
    )
    as "a read holding the 0x361 is the cast's answer, dead or not"
  assert list.length(went.progress) == 1
  // Past the landing the death halt is the death flow's: the press is confirmed and the
  // player's death is written to the connection after the press's own read, so it is the
  // settled read after the clock's move that holds it, with no 0x361 (the bot's own death
  // halt, `unwent`). The bot answers the offer with its choice, which this server refuses,
  // where it hung in the wait for the 0x361 before.
  let own = exile_unit()
  let run =
    run_killed_at(
      watching: unwatched(),
      spots: [
        deadly(unit: 0x2400, kills: 0, through: fn(peer, client_cast_id) {
          tutorial_bot_support.write_frames(
            peer:,
            frames: dying(own:, cooldown_ms: 0),
          )
          [
            cast_frame.confirmed_frame(
              client_cast_id:,
              start: tutorial_bot_support.started(
                cast_id: 70,
                spell4_id: 1817,
                root: 1817,
                caster: 0x2001,
              ),
            ),
          ]
        }),
      ],
      aftermath: Refuses,
      more: [],
      spawned: [],
    )
  let assert Played(played) = run.ended
    as "a death in the cast's go is the death flow's: the run does not fail or hang"
  assert list.length(choices_sent(run:)) >= 1
    as "the bot answered the offer of the death the go held"
  assert played.stopped != None as "the refused choice ends the run with a stop"
}

pub fn went_and_use_tool_stop_under_final_when_no_progress_frame_can_arrive_test() -> Nil {
  use <- owned_test.run(20_000)
  // Under `Final` a read gives all the server has written, so a read with no 0x361 and no
  // death of the bot's own unit is the end of what the go writes: the cast wrote no progress.
  let game = tutorial_bot_support.peer_game(limit: socket_read.Open)
  let nothing = fn(_, have) { #([], have) }
  let assert Error(quest_bot.NothingMore(frames: [], have: _)) =
    quest_bot.went(
      game:,
      have: <<>>,
      read: nothing,
      silence: silence.Final,
      own: casting_unit,
    )
    as "an empty Final read is nothing more, not a wait on the socket"
  // Another unit's death is no end of the bot's own cast: it is not the death halt.
  let other_dies = [tutorial_bot_support.death(unit_id: 0x2400, dead: 1)]
  let assert Error(quest_bot.NothingMore(frames:, have: _)) =
    quest_bot.went(
      game:,
      have: <<>>,
      read: fn(_, have) { #(other_dies, have) },
      silence: silence.Final,
      own: casting_unit,
    )
    as "a Final read of another unit's death and no 0x361 is nothing more"
  assert frames == other_dies as "with the frames it held"
  // The press of a tool, before the landing: the confirmation is the press's own read, the go's
  // read is empty, and the run is stuck at the press with the reason, not waiting.
  let run =
    tool_run(
      watching: unwatched(),
      answered_on_read: Some(0),
      answer: fn(_, client_cast_id) {
        [
          cast_frame.confirmed_frame(
            client_cast_id:,
            start: tutorial_bot_support.started(
              cast_id: 70,
              spell4_id: 28_447,
              root: 28_447,
              caster: 0x2001,
            ),
          ),
        ]
      },
    )
  let assert Stuck(stuck) = run.ended
    as "a tool press whose go wrote no progress fails the run under Final"
  assert string.contains(stuck.reason, "no objective progress")
    as { "with the reason: " <> stuck.reason }
  assert list.length(tool_presses_in(sent: run.sent)) == 1
    as "the tool was pressed once"
}

/// The walker's run (`play_quest`) of quest 5866, the kill of one Creature2 25992 that
/// Creature2 50949 gives, for a player whose bag holds `bag`. Both creatures stand beside the
/// player, the peer grants the quest at its accept, and it answers an ability press with its go
/// on the creature, the creature's death and the quest's credit.
fn walked_kill(bag bag: List(#(Int, Int))) -> PeerRun {
  let peer = tutorial_bot_support.scripted_peer(limit: socket_read.Open)
  let sources = quest_plan_support.sources()
  let assert Ok(row) = quest2.get(tables: sources.tables, id: Quest2Id(5866))
    as "the fixture holds Quest2 5866"
  let entry =
    list.flatten([
      tutorial_bot_support.entry_with(quest_id: 5866, bag:)
        |> list.filter(fn(frame) { frame.message_id != 0x035C }),
      tutorial_bot_support.standing_beside_the_player(
        unit_id: 0x2001,
        creature_id: 50_949,
      ),
      tutorial_bot_support.standing_beside_the_player(
        unit_id: 0x2002,
        creature_id: 25_992,
      ),
    ])
  // The press is read to the server's pong 1, which is on the socket before the run: the
  // run reads the socket for nothing else.
  tutorial_bot_support.write_frames(peer:, frames: [
    Frame(message_id: 0x0001, body: <<1>>),
  ])
  let until = fn(log) {
    quest_plan.state_of(log:, quest_id: 5866) == Some(quest_plan.Achieved)
  }
  run_playing_over_peer(
    spawns: Some(set.from_list([50_949, 25_992])),
    peer:,
    sources:,
    watching: Watching(..unwatched(), socket_in_settled: False),
    answer: fn(sent) {
      let sent_ids = list.map(sent, fn(frame) { frame.message_id })
      case list.contains(sent_ids, 0x035B), list.contains(sent_ids, 0x009A) {
        True, _ -> [quest_plan_support.told(quest: 5866, state: 1)]
        False, True -> [
          go_of(cast_id: 90, units: [0x2002]),
          tutorial_bot_support.death(unit_id: 0x2002, dead: 1),
          quest_plan_support.credited(quest: 5866, slot: 0, progress: 1),
          quest_plan_support.told(quest: 5866, state: 2),
        ]
        False, False -> []
      }
    },
    playing: fn(env) {
      tutorial_bot.play_quest(
        game: peer.game,
        have: <<>>,
        entry:,
        env:,
        start_zone: tutorial_bot_support.start_zone(),
        row:,
        prepare: fn(_) { Nil },
        until:,
      )
    },
  )
}

/// Spell4Base 18359 is the Warrior's at level 4 (`SpellLevel`, class 1): the rows plan it, and
/// it is no killer.
const level_four_base = 18_359

pub fn a_walked_fight_past_level_three_presses_the_level_one_killer_test() -> Nil {
  use <- owned_test.run(20_000)
  let level_one = [#(1, 18_309), #(2, 37_968), #(3, 38_017)]
  let assert Ok(plan) =
    fight_plan.plan(bag: level_one, rows: tutorial_bot_support.fight_rows())
    as "the level-1 bag makes a plan"
  let run = walked_kill(bag: [#(0, level_four_base), ..level_one])
  let pressed =
    list.filter_map(run.sent, fn(frame) {
      case frame.message_id {
        0x009A ->
          result.map(cast_ability.decode(frame.body), fn(press) {
            press.bag_index
          })
          |> result.replace_error(Nil)
        _ -> Error(Nil)
      }
    })
  assert list.first(pressed) == Ok(plan.killer.bag_index)
    as "the fight presses the level-1 killer's slot"
}

pub fn a_walked_fight_with_no_plan_names_why_the_bag_gave_none_test() -> Nil {
  use <- owned_test.run(20_000)
  // Gamma Rays (Spell4Base 16322) is planned and no killer.
  let run = walked_kill(bag: [#(0, level_four_base), #(1, 16_322)])
  let assert Played(played) = run.ended
    as "a fight with no plan sets its quest aside and the run goes on"
  let words =
    fight_plan.describe(
      error: fight_plan.NoKiller(bag: [#(0, level_four_base), #(1, 16_322)]),
    )
  assert list.any(played.aside, fn(aside) {
    aside.quest_id == 5866 && string.contains(aside.reason, words)
  })
    as {
      "the quest is set aside for the bag: " <> string.inspect(played.aside)
    }
}

/// Plays the press on a unit of the creature beside the player, over a peer that answers the
/// press with the start of its cast and the bot's Succeeded (0x805) with `succeeded`.
fn walked_press(
  creature creature: Int,
  spell4_id spell4_id: Int,
  succeeded succeeded: List(Frame),
) -> PeerRun {
  let peer = tutorial_bot_support.scripted_peer(limit: socket_read.Open)
  let entry =
    list.append(
      tutorial_bot_support.entry_with(
        quest_id: 10_527,
        bag: tutorial_bot_support.medic_bag,
      ),
      tutorial_bot_support.standing_beside_the_player(
        unit_id: 0x2001,
        creature_id: creature,
      ),
    )
  run_playing_over_peer(
    spawns: None,
    peer:,
    sources: quest_plan_support.sources(),
    watching: unwatched(),
    answer: fn(sent) {
      let pressed = list.any(sent, fn(frame) { frame.message_id == 0x0097 })
      let done =
        list.any(interaction_answers(sent:), fn(answer) {
          result.map(answer, fn(answer) { answer.result })
          == Ok(interaction_result.Succeeded)
        })
      case pressed, done {
        True, _ -> [
          cast_frame.confirmed_frame(
            client_cast_id: 1,
            start: tutorial_bot_support.started(
              cast_id: 70,
              spell4_id:,
              root: spell4_id,
              caster: 1,
            ),
          ),
        ]
        False, True -> succeeded
        False, False -> []
      }
    },
    playing: fn(env) {
      tutorial_bot.play_press(
        game: peer.game,
        have: <<>>,
        entry:,
        env:,
        start_zone: tutorial_bot_support.start_zone(),
        creature:,
      )
    },
  )
}

/// Each 0x805 of the frames, decoded.
fn interaction_answers(sent sent: List(Frame)) {
  list.filter(sent, fn(frame) { frame.message_id == 0x0805 })
  |> list.map(fn(frame) { client_side_interaction_result.decode(frame.body) })
}

pub fn a_walked_press_answers_its_interaction_as_the_client_does_test() -> Nil {
  use <- owned_test.run(20_000)
  // Creature2 73605's activate spell 34681 is of Spell4Base 20651, castMethod 5, and Creature2
  // 73463's activate spell 85452 is of castMethod 0.
  let answer = fn(result) {
    ClientSideInteractionResult(
      cast_id: 70,
      result:,
      spell4_base_id_plus_one: 20_652,
    )
  }
  let rows = [
    #(73_605, 34_681, [
      Ok(answer(interaction_result.Started)),
      Ok(answer(interaction_result.Succeeded)),
    ]),
    #(73_463, 85_452, []),
  ]
  use #(creature, spell4_id, answers) <- list.each(rows)
  let run = walked_press(creature:, spell4_id:, succeeded: [])
  assert list.any(run.sent, fn(frame) { frame.message_id == 0x0097 })
    as { "the unit is pressed: " <> int.to_string(creature) }
  let sent_answers = interaction_answers(sent: run.sent)
  assert sent_answers == answers
    as {
      "the interaction answers of the press on "
      <> int.to_string(creature)
      <> ": "
      <> string.inspect(sent_answers)
    }
}

pub fn an_interaction_press_ends_by_what_the_server_wrote_to_its_last_answer_test() -> Nil {
  use <- owned_test.run(20_000)
  let press = fn(succeeded) {
    walked_press(creature: 73_605, spell4_id: 34_681, succeeded:).ended
  }
  let credit = quest_plan_support.credited(quest: 10_527, slot: 0, progress: 1)
  let own_death = tutorial_bot_support.death(unit_id: exile_unit(), dead: 1)
  let played = [
    #("the credit", [credit]),
    #("the credit, then the bot's death", [credit, own_death]),
  ]
  list.each(played, fn(row) {
    let ended = press(row.1)
    let assert Played(_) = ended
      as { row.0 <> " ends the press done: " <> string.inspect(ended) }
  })
  let stuck = [
    #("the bot's death", [own_death], "the bot's own unit died (0x88c)"),
    #("nothing", [], "the server has nothing more to write"),
  ]
  list.each(stuck, fn(row) {
    let assert Stuck(stuck) = press(row.1)
      as { row.0 <> " ends the press with no progress" }
    assert string.contains(stuck.reason, row.2)
      as { row.0 <> ": " <> stuck.reason }
  })
}

/// `env` on the clock of `time`, which an advance moves before it moves the peer's.
fn on_the_clock(
  env env: bot_state.Env,
  time time: driven_time.Time,
) -> bot_state.Env {
  bot_state.Env(
    ..env,
    advance: fn(ms) {
      driven_time.advance(time:, ms:)
      env.advance(ms)
    },
    now: fn() { driven_time.now(time:).monotonic_ms },
  )
}

/// Everything sent to the subject so far, left there for the next read.
fn sent_so_far(subject: process.Subject(Int)) -> List(Int) {
  let sent =
    already_there.drained(
      from: subject,
      because: "the answer put each of them there, in this process",
    )
  list.each(sent, process.send(subject, _))
  sent
}

/// The map time the entry's 0x262 of the player was made at, which is the time of the
/// server's clock the walker reads a path's time against.
fn entry_map_time(entry entry: List(Frame)) -> Int {
  let player = game_client.unit_create_player_in(frames: entry)
  player.tail.server_time_estimate_start
}

pub fn a_slay_after_a_death_waits_for_the_creature_to_walk_home_and_kills_it_test() -> Nil {
  use <- owned_test.run(20_000)
  let peer = tutorial_bot_support.scripted_peer(limit: socket_read.Open)
  let time = driven_time.new()
  let now = fn() { driven_time.now(time:).monotonic_ms }
  let entry =
    list.append(
      tutorial_bot_support.entry_with(
        quest_id: 10_513,
        bag: tutorial_bot_support.medic_bag,
      ),
      [
        tutorial_bot_support.death(unit_id: player, dead: 1),
        tutorial_bot_support.death(unit_id: player, dead: 0),
      ],
    )
  let began = entry_map_time(entry:)
  // The creature the bot's death sent home runs 30.65 metres at 2 metres a second: 15.3 s
  // from the bot's entry, in no fight.
  let entry =
    list.flatten([
      entry,
      tutorial_bot_support.standing_at(
        unit_id: 0x1001,
        creature_id: battle_beast,
        x: 4570.0,
      ),
      [
        tutorial_bot_support.ran(
          unit_id: 0x1001,
          time: began,
          from: 4570.0,
          to: 4600.65,
          speed: 2.0,
        ),
      ],
    ])
  let started_ms = now()
  let pressed_at = process.new_subject()
  tutorial_bot_support.write_frames(peer:, frames: [
    Frame(message_id: 0x0001, body: <<1>>),
  ])
  let run =
    run_playing_over_peer(
      spawns: None,
      peer:,
      sources: quest_plan_support.sources(),
      watching: Watching(..unwatched(), socket_in_settled: False),
      answer: fn(sent) {
        case list.any(sent, fn(frame) { frame.message_id == 0x009A }) {
          True -> {
            process.send(pressed_at, now() - started_ms)
            [
              go_of(cast_id: 90, units: [0x1001]),
              tutorial_bot_support.death(unit_id: 0x1001, dead: 1),
            ]
          }
          False -> []
        }
      },
      playing: fn(env) {
        tutorial_bot.play_slay(
          game: peer.game,
          have: <<>>,
          entry:,
          env: on_the_clock(env:, time:),
          route_start: tutorial_bot_support.route_start,
          start_zone: tutorial_bot_support.start_zone(),
          creatures: [battle_beast],
          kills: 1,
        )
      },
    )
  let assert Played(played) = run.ended as "the slay ends in a played run"
  assert played.stopped == None as "the creature was killed"
  let assert [first, ..] =
    already_there.drained(
      from: pressed_at,
      because: "the answer counted the press itself, in this process",
    )
    as "the creature was pressed"
  assert first >= 15_000
    as {
      "the press waited for the creature to stand, not "
      <> int.to_string(first)
      <> " ms"
    }
}

/// The slay of one Battle Beast whose unit 0x1001 runs `metres` home at 2 metres a second from
/// the entry on; `more` are the entry's other frames, and `answer` is given how long the slay
/// has run and the frames the bot sent. The run's 0x638 carries a map time `map_ahead_ms` past
/// the one in the player's creation.
fn slay_of_a_runner(
  metres metres: Float,
  map_ahead_ms map_ahead_ms: Int,
  more more: List(Frame),
  answer answer: fn(Int, List(Frame)) -> List(Frame),
) -> PeerRun {
  let entry = entry_after_a_death()
  let began = entry_map_time(entry:)
  slay_after(
    entry: list.flatten([
      entry,
      tutorial_bot_support.standing_at(
        unit_id: 0x1001,
        creature_id: battle_beast,
        x: 4600.65,
      ),
      [
        tutorial_bot_support.ran(
          unit_id: 0x1001,
          time: began + map_ahead_ms,
          from: 4600.65 -. metres,
          to: 4600.65,
          speed: 2.0,
        ),
      ],
      more,
    ]),
    presses: 1,
    creatures: [battle_beast],
    answer:,
  )
}

/// The entry of a Medic that died and came back.
fn entry_after_a_death() -> List(Frame) {
  list.append(
    tutorial_bot_support.entry_with(
      quest_id: 10_513,
      bag: tutorial_bot_support.medic_bag,
    ),
    [
      tutorial_bot_support.death(unit_id: player, dead: 1),
      tutorial_bot_support.death(unit_id: player, dead: 0),
    ],
  )
}

/// The slay of one unit of the creatures after the entry, in `presses` presses, whose pongs
/// the peer writes: number 1 for each press and number 3 between two. `answer` is given how
/// long the slay has run and the frames the bot sent.
fn slay_after(
  entry entry: List(Frame),
  presses presses: Int,
  creatures creatures: List(Int),
  answer answer: fn(Int, List(Frame)) -> List(Frame),
) -> PeerRun {
  let peer = tutorial_bot_support.scripted_peer(limit: socket_read.Open)
  let time = driven_time.new()
  let now = fn() { driven_time.now(time:).monotonic_ms }
  let started_ms = now()
  tutorial_bot_support.write_frames(
    peer:,
    frames: list.repeat(Frame(message_id: 0x0001, body: <<1>>), times: presses)
      |> list.intersperse(Frame(message_id: 0x0001, body: <<3>>)),
  )
  run_playing_over_peer(
    spawns: None,
    peer:,
    sources: quest_plan_support.sources(),
    watching: Watching(..unwatched(), socket_in_settled: False),
    answer: fn(sent) { answer(now() - started_ms, sent) },
    playing: fn(env) {
      tutorial_bot.play_slay(
        game: peer.game,
        have: <<>>,
        entry:,
        env: on_the_clock(env:, time:),
        route_start: tutorial_bot_support.route_start,
        start_zone: tutorial_bot_support.start_zone(),
        creatures:,
        kills: 1,
      )
    },
  )
}

/// A Creature2 made for five players (Creature2Difficulty 12).
const group_creature = 17_404

pub fn a_slay_takes_a_solo_creature_though_a_group_one_stands_nearer_test() -> Nil {
  use <- owned_test.run(20_000)
  let standing = fn(unit_id, creature_id, x) {
    tutorial_bot_support.standing_at(unit_id:, creature_id:, x:)
  }
  let run =
    slay_after(
      entry: list.flatten([
        entry_after_a_death(),
        standing(0x1001, battle_beast, 4590.0),
        standing(0x1002, group_creature, 4605.0),
      ]),
      presses: 1,
      creatures: [group_creature, battle_beast],
      answer: fn(_, sent) {
        case list.any(sent, fn(frame) { frame.message_id == 0x009A }) {
          True -> [
            go_of(cast_id: 90, units: [0x1001]),
            tutorial_bot_support.death(unit_id: 0x1001, dead: 1),
          ]
          False -> []
        }
      },
    )
  let assert Played(played) = run.ended as "the slay ends in a played run"
  assert played.stopped == None as "the solo creature was killed"
}

pub fn a_slay_leaves_a_corpse_in_sight_and_kills_the_living_creature_test() -> Nil {
  use <- owned_test.run(20_000)
  // The corpse lies nearer to the bot than the living creature.
  let run =
    slay_after(
      entry: list.flatten([
        entry_after_a_death(),
        [
          tutorial_bot_support.created_corpse(
            unit_id: 0x1001,
            creature_id: battle_beast,
          ),
          tutorial_bot_support.moved_to(unit_id: 0x1001, x: 4605.0),
        ],
        tutorial_bot_support.standing_at(
          unit_id: 0x1002,
          creature_id: battle_beast,
          x: 4590.0,
        ),
      ]),
      presses: 1,
      creatures: [battle_beast],
      answer: fn(_, sent) {
        case list.any(sent, fn(frame) { frame.message_id == 0x009A }) {
          True -> [
            go_of(cast_id: 90, units: [0x1002]),
            tutorial_bot_support.death(unit_id: 0x1002, dead: 1),
          ]
          False -> []
        }
      },
    )
  let assert Played(played) = run.ended as "the slay ends in a played run"
  assert played.stopped == None as "the living creature was killed"
}

pub fn a_fight_faces_a_unit_by_the_map_time_its_creation_shows_test() -> Nil {
  use <- owned_test.run(20_000)
  let entry = entry_after_a_death()
  let map_time = entry_map_time(entry:) + 1_000_000
  let presses = process.new_subject()
  // The unit stands until the first press, then runs 40 metres past the bot in 0.4 s. Only
  // its creation tells the map's time before that.
  let run =
    slay_after(
      entry: list.append(entry, [
        tutorial_bot_support.created_creature_at_time(
          unit_id: 0x1001,
          creature_id: battle_beast,
          map_time:,
        ),
        tutorial_bot_support.moved_to(unit_id: 0x1001, x: 4600.65),
      ]),
      presses: 3,
      creatures: [battle_beast],
      answer: fn(at_ms, sent) {
        let pressed = list.any(sent, fn(frame) { frame.message_id == 0x009A })
        use <- bool.guard(when: !pressed, return: [])
        let before = sent_so_far(presses)
        process.send(presses, at_ms)
        let went = go_of(cast_id: 90, units: [0x1001])
        case before {
          [] -> [
            went,
            tutorial_bot_support.ran(
              unit_id: 0x1001,
              time: map_time + at_ms,
              from: 4600.65,
              to: 4640.65,
              speed: 100.0,
            ),
          ]
          [_] -> [went]
          [_, _, ..] -> [
            went,
            tutorial_bot_support.death(unit_id: 0x1001, dead: 1),
          ]
        }
      },
    )
  let assert Played(_) = run.ended as "the slay ends in a played run"
  let yaws =
    list.filter(run.sent, fn(frame) { frame.message_id == 0x0637 })
    |> list.flat_map(fn(frame) {
      let assert Ok(moved) = player_movement.decode(frame.body)
        as "0x637 decodes"
      list.filter_map(moved.commands, fn(command) {
        case command {
          movement_command.Rotation(rotation) ->
            float32.bits(rotation.yaw) |> result.try(float32.value)
          _ -> Error(Nil)
        }
      })
    })
  let toward = fn(x) {
    game_client.yaw_toward(from: #(0.0, 0.0), target: #(x, 0.0))
  }
  let assert Ok(first) = list.first(yaws) as "the bot turned to the unit"
  let assert Ok(last) = list.last(yaws) as "the bot turned at the last press"
  assert first *. toward(-1.0) >. 0.0 as "the unit stood at the lower x"
  assert last *. toward(1.0) >. 0.0
    as "at the last press the unit had run past the bot to the higher x"
}

pub fn a_slay_whose_unit_leaves_before_the_press_goes_on_with_another_test() -> Nil {
  use <- owned_test.run(20_000)
  let presses = process.new_subject()
  let gone =
    message_support.encoded_frame(
      0x0355,
      unit_destroyed.encode(UnitDestroyed(
        unit_id: 0x1001,
        chest_world_object_delay: 0,
      )),
    )
  let run =
    slay_of_a_runner(
      metres: 60.0,
      map_ahead_ms: 0,
      more: tutorial_bot_support.standing_at(
        unit_id: 0x1002,
        creature_id: battle_beast,
        x: 4585.0,
      ),
      answer: fn(at_ms, sent) {
        let pressed = list.any(sent, fn(frame) { frame.message_id == 0x009A })
        case pressed {
          True -> {
            process.send(presses, at_ms)
            [
              go_of(cast_id: 90, units: [0x1002]),
              tutorial_bot_support.death(unit_id: 0x1002, dead: 1),
            ]
          }
          False if at_ms >= 5000 -> [gone]
          False -> []
        }
      },
    )
  let assert Played(played) = run.ended as "the slay ends in a played run"
  assert played.stopped == None as "the other creature was killed"
  let assert [pressed_at] =
    already_there.drained(
      from: presses,
      because: "the answer counted the presses itself, in this process",
    )
    as "one press was made"
  assert pressed_at >= 5000 && pressed_at < 30_000
    as {
      "the press came after the first unit left and before its walk ended, not at "
      <> int.to_string(pressed_at)
      <> " ms"
    }
}

pub fn a_slay_on_a_map_older_than_its_player_strikes_the_unit_where_it_has_walked_to_test() -> Nil {
  use <- owned_test.run(20_000)
  let presses = process.new_subject()
  // 30.65 metres at 2 metres a second is 15.3 s.
  let run =
    slay_of_a_runner(
      metres: 30.65,
      map_ahead_ms: 1_000_000,
      more: [],
      answer: fn(at_ms, sent) {
        case list.any(sent, fn(frame) { frame.message_id == 0x009A }) {
          True -> {
            process.send(presses, at_ms)
            [
              go_of(cast_id: 90, units: [0x1001]),
              tutorial_bot_support.death(unit_id: 0x1001, dead: 1),
            ]
          }
          False -> []
        }
      },
    )
  let assert Played(played) = run.ended as "the slay ends in a played run"
  assert played.stopped == None as "the creature was killed"
  let assert [pressed_at] =
    already_there.drained(
      from: presses,
      because: "the answer counted the presses itself, in this process",
    )
    as "one press was made"
  assert pressed_at >= 15_000 && pressed_at < 20_000
    as {
      "the press came when the walk ended, not at "
      <> int.to_string(pressed_at)
      <> " ms"
    }
}

pub fn a_slay_whose_unit_never_comes_in_reach_stops_with_the_reason_test() -> Nil {
  use <- owned_test.run(20_000)
  // 400 metres at 2 metres a second is 200 s, over the 200 waits of half a second.
  let run =
    slay_of_a_runner(
      metres: 400.0,
      map_ahead_ms: 0,
      more: [],
      answer: fn(_, sent) {
        assert !list.any(sent, fn(frame) { frame.message_id == 0x009A })
          as "the bot presses nothing out of reach"
        []
      },
    )
  let assert Stuck(stuck) = run.ended as "the slay cannot go on"
  assert stuck.reason
    == "the unit 4097 did not come in reach in 200 waits or stands"
}

/// How long the server takes to give the hurt player its health back in the slays below.
const heals_in_ms = 20_000

pub fn a_second_slay_begins_at_full_health_test() -> Nil {
  use <- owned_test.run(20_000)
  let peer = tutorial_bot_support.scripted_peer(limit: socket_read.Open)
  let time = driven_time.new()
  let now = fn() { driven_time.now(time:).monotonic_ms }
  let entry =
    list.flatten([
      tutorial_bot_support.entry_with(
        quest_id: 10_513,
        bag: tutorial_bot_support.medic_bag,
      ),
      tutorial_bot_support.standing_at(
        unit_id: 0x1001,
        creature_id: battle_beast,
        x: 4600.65,
      ),
      tutorial_bot_support.standing_at(
        unit_id: 0x1002,
        creature_id: battle_beast,
        x: 4599.0,
      ),
    ])
  let most = most_health(entry:)
  // The first press leaves the player at 10 health, which comes back over `heals_in_ms`.
  let hurt_at = process.new_subject()
  let presses = process.new_subject()
  let health = fn() {
    list.map(sent_so_far(hurt_at), fn(at) {
      health_after(most:, since_ms: now() - at)
    })
  }
  tutorial_bot_support.write_frames(peer:, frames: [
    Frame(message_id: 0x0001, body: <<1>>),
    Frame(message_id: 0x0001, body: <<1>>),
  ])
  let run =
    run_playing_over_peer(
      spawns: None,
      peer:,
      sources: quest_plan_support.sources(),
      watching: Watching(..unwatched(), socket_in_settled: False),
      answer: fn(sent) {
        case list.any(sent, fn(frame) { frame.message_id == 0x009A }) {
          True -> {
            let before = sent_so_far(presses)
            process.send(presses, now())
            case before {
              [] -> {
                process.send(hurt_at, now())
                [
                  tutorial_bot_support.own_health(10),
                  go_of(cast_id: 90, units: [0x1001]),
                  tutorial_bot_support.death(unit_id: 0x1001, dead: 1),
                ]
              }
              [_, ..] -> [
                go_of(cast_id: 91, units: [0x1002]),
                tutorial_bot_support.death(unit_id: 0x1002, dead: 1),
              ]
            }
          }
          False -> health()
        }
      },
      playing: fn(env) {
        tutorial_bot.play_slay(
          game: peer.game,
          have: <<>>,
          entry:,
          env: on_the_clock(env:, time:),
          route_start: tutorial_bot_support.route_start,
          start_zone: tutorial_bot_support.start_zone(),
          creatures: [battle_beast],
          kills: 2,
        )
      },
    )
  let assert Played(played) = run.ended as "the slay ends in a played run"
  assert played.stopped == None as "both creatures were killed"
  let assert [first, second] =
    already_there.drained(
      from: presses,
      because: "the answer counted the presses itself, in this process",
    )
    as "two presses were made"
  assert second - first >= heals_in_ms
    as {
      "the second press waited for full health, not "
      <> int.to_string(second - first)
      <> " ms"
    }
}

pub fn a_slay_of_a_hurt_bot_begins_at_full_health_test() -> Nil {
  use <- owned_test.run(20_000)
  let presses = process.new_subject()
  let most =
    most_health(entry: tutorial_bot_support.entry_with(
      quest_id: 10_513,
      bag: tutorial_bot_support.medic_bag,
    ))
  let run =
    slay_of_a_runner(
      metres: 1.0,
      map_ahead_ms: 0,
      more: [tutorial_bot_support.own_health(10)],
      answer: fn(at_ms, sent) {
        case list.any(sent, fn(frame) { frame.message_id == 0x009A }) {
          True -> {
            process.send(presses, at_ms)
            [
              go_of(cast_id: 90, units: [0x1001]),
              tutorial_bot_support.death(unit_id: 0x1001, dead: 1),
            ]
          }
          False -> [health_after(most:, since_ms: at_ms)]
        }
      },
    )
  let assert Played(played) = run.ended as "the slay ends in a played run"
  assert played.stopped == None as "the creature was killed"
  let assert [pressed_at] =
    already_there.drained(
      from: presses,
      because: "the answer counted the presses itself, in this process",
    )
    as "one press was made"
  assert pressed_at >= heals_in_ms
    as {
      "the first press waited for full health, not "
      <> int.to_string(pressed_at)
      <> " ms"
    }
}

fn most_health(entry entry: List(Frame)) -> Int {
  let created = game_client.unit_create_player_in(frames: entry)
  let assert Ok(most) = game_client.property_of(unit: created, property_id: 7)
    as "the player's creation holds its maximum health"
  float.truncate(most)
}

/// The health of a player who was at 10 `since_ms` ago and is full after `heals_in_ms`.
fn health_after(most most: Int, since_ms since_ms: Int) -> Frame {
  let healed = int.min(since_ms, heals_in_ms)
  tutorial_bot_support.own_health(10 + { most - 10 } * healed / heals_in_ms)
}

/// The entry of a Medic who holds the quest in `state` beside unit 0x2001 of the creature,
/// with `told` heard after the quest.
fn entry_beside(
  quest quest_id: Int,
  state state: Int,
  creature creature: Int,
  told told: List(Frame),
) -> List(Frame) {
  list.flatten([
    tutorial_bot_support.entry_with(
      quest_id:,
      bag: tutorial_bot_support.medic_bag,
    ),
    [quest_plan_support.told(quest: quest_id, state:)],
    told,
    tutorial_bot_support.standing_beside_the_player(
      unit_id: 0x2001,
      creature_id: creature,
    ),
  ])
}

/// The run that presses, once, a unit of the creature for the slot of the accepted quest:
/// the peer confirms the press (its message id is `press`), with `with_it` in the same read,
/// and writes `later` to the connection; it answers a Succeeded (0x805) with `succeeded`. The
/// run ends once the slot is told progress.
fn one_press_run(
  quest quest_id: Int,
  slot slot: Int,
  creature creature: Int,
  press press: Int,
  spell4_id spell4_id: Int,
  told told: List(Frame),
  with_it with_it: List(Frame),
  later later: List(Frame),
  succeeded succeeded: List(Frame),
) -> PeerRun {
  let peer = tutorial_bot_support.scripted_peer(limit: socket_read.Open)
  held_quest_run(
    peer:,
    quest: quest_id,
    entry: entry_beside(quest: quest_id, state: 1, creature:, told:),
    watching: Watching(..unwatched(), until: fn(log) {
      quest_plan.progress_of(log:, quest_id:, slot:) >= 1
    }),
    answer: fn(sent) {
      let pressed = list.any(sent, fn(frame) { frame.message_id == press })
      let done =
        list.any(interaction_answers(sent:), fn(answer) {
          result.map(answer, fn(answer) { answer.result })
          == Ok(interaction_result.Succeeded)
        })
      case pressed, done {
        True, _ -> {
          tutorial_bot_support.write_frames(peer:, frames: later)
          [
            tutorial_bot_support.confirmed_press(client_cast_id: 1, spell4_id:),
            ..with_it
          ]
        }
        False, True -> succeeded
        False, False -> []
      }
    },
  )
}

/// The messages of the run with one of these ids, in the order sent.
fn sent_among(run run: PeerRun, ids ids: List(Int)) -> List(Int) {
  list.filter_map(run.sent, fn(frame) {
    case list.contains(ids, frame.message_id) {
      True -> Ok(frame.message_id)
      False -> Error(Nil)
    }
  })
}

pub fn the_reward_the_walker_chooses_is_one_its_character_is_offered_test() -> Nil {
  use <- owned_test.run(60_000)
  // The choice rows the client offers each class (Quest2Reward of 4749 and of 5596), by
  // Class id: Warrior 1, Engineer 2, Esper 3, Medic 4, Stalker 5, Spellslinger 7.
  let quests = [
    #(4749, 17_434, [
      #(1, [4232, 7617]),
      #(2, [4232, 7617]),
      #(3, [2364, 7616]),
      #(4, [7613, 7614, 7615]),
      #(5, [7613, 7614, 7615]),
      #(7, [2364, 7616]),
    ]),
    #(5596, 24_187, [
      #(1, [4803]),
      #(2, [4803]),
      #(3, [2987]),
      #(4, [2986]),
      #(5, [2986]),
      #(7, [2987]),
    ]),
  ]
  use #(quest_id, receiver, classes) <- list.each(quests)
  use #(class_id, offered) <- list.each(classes)
  let peer = tutorial_bot_support.scripted_peer(limit: socket_read.Open)
  // The bot reads the socket until the quest's state 3 comes.
  tutorial_bot_support.write_frames(peer:, frames: [
    quest_plan_support.told(quest: quest_id, state: 3),
  ])
  let entry =
    entry_beside(quest: quest_id, state: 2, creature: receiver, told: [])
    |> list.map(of_class(_, class_id:))
  let run =
    held_quest_run(
      peer:,
      quest: quest_id,
      entry:,
      watching: Watching(..unwatched(), until: fn(log) {
        quest_plan.state_of(log:, quest_id:) == Some(quest_plan.Completed)
      }),
      answer: fn(_) { [] },
    )
  let assert [turned_in] = sent_of(run:, id: quest_turn_in.message_id)
    as { "one turn-in: " <> string.inspect(run.ended) }
  let assert Ok(turned_in) = quest_turn_in.decode(turned_in.body)
    as "0x35D decodes"
  assert list.contains(offered, turned_in.reward_id)
    as {
      "quest "
      <> int.to_string(quest_id)
      <> ", class "
      <> int.to_string(class_id)
      <> " chose reward "
      <> int.to_string(turned_in.reward_id)
    }
}

/// The frame, with the player's creation made of this class.
fn of_class(frame frame: Frame, class_id class_id: Int) -> Frame {
  case frame.message_id, unit_create_player.decode(frame.body) {
    0x0262, Ok(player) ->
      message_support.encoded_frame(
        0x0262,
        unit_create_player.encode(
          unit_create_player.UnitCreatePlayer(..player, class_id:),
        ),
      )
    _, _ -> frame
  }
}

pub fn a_press_whose_go_is_in_its_own_answer_counts_test() -> Nil {
  use <- owned_test.run(60_000)
  // Spell4 1817 (the activate spell of Creature2 13664 and 23976) and 32748 (the tool of
  // 6332) have castTime 0, so the go is at once and the server writes the slot's 0x361 with
  // the confirmation. The slot before it, where one is, is told done.
  let first_done = fn(quest) {
    [quest_plan_support.credited(quest:, slot: 0, progress: 100)]
  }
  let rows = [
    #("a press of 6147", 6147, 1, 13_664, 0x0097, 1817, first_done(6147)),
    #("a checklist press of 5510", 5510, 0, 23_976, 0x0097, 1817, []),
    #("a tool press of 6332", 6332, 1, 27_456, 0x009D, 32_748, first_done(6332)),
  ]
  use #(name, quest, slot, creature, press, spell4_id, told) <- list.each(rows)
  let run = fn(with_it) {
    one_press_run(
      quest:,
      slot:,
      creature:,
      press:,
      spell4_id:,
      told:,
      with_it:,
      later: [],
      succeeded: [],
    )
  }
  let counted = run([quest_plan_support.credited(quest:, slot:, progress: 1)])
  let assert Played(played) = counted.ended
    as { name <> " is counted: " <> string.inspect(counted.ended) }
  assert played.stopped == None as { name <> " does not stop the run" }
  assert list.length(sent_among(run: counted, ids: [press])) == 1
    as { name <> " is pressed once" }
  let assert Stuck(stuck) = run([]).ended
    as { name <> " with no 0x361 at all still stops" }
  assert string.contains(stuck.reason, "no objective progress")
    as { name <> ": " <> stuck.reason }
}

pub fn an_untaken_turn_in_that_needs_a_mention_mentions_first_test() -> Nil {
  use <- owned_test.run(60_000)
  // Quest2 8165's flags hold 0x1 (completes without being taken) and 0x400, without whose
  // mention the server refuses the turn-in (code 11); 3300's hold 0x1 and not 0x400.
  let rows = [
    #(8165, 41_605, [0x0360, 0x035D]),
    #(3300, 9881, [0x035D]),
  ]
  use #(quest_id, receiver, expected) <- list.each(rows)
  let peer = tutorial_bot_support.scripted_peer(limit: socket_read.Open)
  tutorial_bot_support.write_frames(peer:, frames: [
    quest_plan_support.told(quest: quest_id, state: 3),
  ])
  let sources = quest_plan_support.sources()
  let assert Ok(row) =
    quest2.get(tables: sources.tables, id: Quest2Id(quest_id))
    as "the fixture holds the quest"
  let entry =
    list.append(
      tutorial_bot_support.entry_with(
        quest_id:,
        bag: tutorial_bot_support.medic_bag,
      )
        |> list.filter(fn(frame) { frame.message_id != 0x035C }),
      tutorial_bot_support.standing_beside_the_player(
        unit_id: 0x2001,
        creature_id: receiver,
      ),
    )
  let run =
    run_playing_over_peer(
      spawns: None,
      peer:,
      sources:,
      watching: unwatched(),
      answer: fn(_) { [] },
      playing: fn(env) {
        tutorial_bot.play_quest(
          game: peer.game,
          have: <<>>,
          entry:,
          env:,
          start_zone: tutorial_bot_support.start_zone(),
          row:,
          prepare: fn(_) { Nil },
          until: fn(log) {
            quest_plan.state_of(log:, quest_id:) == Some(quest_plan.Completed)
          },
        )
      },
    )
  assert sent_among(run:, ids: [0x0360, 0x035D]) == expected
    as {
      "the messages of the turn-in of "
      <> int.to_string(quest_id)
      <> ": "
      <> string.inspect(run.ended)
    }
  list.each(sent_of(run:, id: quest_mention.message_id), fn(frame) {
    let assert Ok(mention) = quest_mention.decode(frame.body) as "0x360 decodes"
    assert mention.quest_id == quest_id as "the mention names the quest"
  })
}

pub fn the_walker_answers_the_column_the_server_casts_test() -> Nil {
  use <- owned_test.run(60_000)
  // Creature2 27991's first activate column (Spell4 47066) asks that an effect be held (type
  // 102), which the walker holds none of, so the server casts the second (47056, of castMethod
  // 5 Spell4Base 31010), whose window it waits for. 31288's first (39647) asks objective 3 of
  // quest 6778 done (type 68), which it is not, so the server casts 34958 (Spell4Base 20807).
  let done = fn(quest, slot) {
    quest_plan_support.credited(quest:, slot:, progress: 100)
  }
  let rows = [
    #(6268, 0, 27_991, 47_056, 31_010, []),
    #(6778, 2, 31_288, 34_958, 20_807, [done(6778, 0), done(6778, 1)]),
  ]
  use #(quest, slot, creature, spell4_id, base_id, told) <- list.each(rows)
  let run =
    one_press_run(
      quest:,
      slot:,
      creature:,
      press: 0x0097,
      spell4_id:,
      told:,
      with_it: [],
      later: [],
      succeeded: [quest_plan_support.credited(quest:, slot:, progress: 1)],
    )
  let answer = fn(result) {
    Ok(ClientSideInteractionResult(
      cast_id: 70,
      result:,
      spell4_base_id_plus_one: base_id + 1,
    ))
  }
  assert interaction_answers(sent: run.sent)
    == [
      answer(interaction_result.Started),
      answer(interaction_result.Succeeded),
    ]
    as {
      "the answers to the window of "
      <> int.to_string(quest)
      <> "'s press: "
      <> string.inspect(run.ended)
    }
}

pub fn the_walker_waits_the_cooldown_of_the_column_it_casts_test() -> Nil {
  use <- owned_test.run(60_000)
  // Creature2 36014's first activate column (Spell4 48558, no cooldown) asks that an effect be
  // held (type 102), so the server casts the second (39887, spellCoolDown 5000, castMethod 5
  // Spell4Base 24119): a press sooner than that after the last is refused (result 15). The
  // cast lasts 3000 ms, the second column's castTime, not the first's 10000.
  let run =
    one_press_run(
      quest: 7393,
      slot: 0,
      creature: 36_014,
      press: 0x0097,
      spell4_id: 39_887,
      told: [],
      with_it: [],
      later: [],
      succeeded: [
        quest_plan_support.credited(quest: 7393, slot: 0, progress: 1),
      ],
    )
  assert list.contains(run.advances, 5000)
    as {
      "the wait before the press of 7393: "
      <> string.inspect(run.advances)
      <> string.inspect(run.ended)
    }
  assert list.contains(run.advances, 3000)
    && !list.contains(run.advances, 10_000)
    as {
      "the cast time of the press of 7393: " <> string.inspect(run.advances)
    }
}

pub fn a_channel_press_waits_for_its_last_go_and_faces_the_unit_test() -> Nil {
  use <- owned_test.run(60_000)
  // Spell4 40541, the activate spell of Creature2 35910 (quest 7425), has castMethod 8: its
  // last phase goes 2000 ms after the start. Its persistence prerequisite 7295 (type 108, the
  // 90 degree arc of PositionalRequirement 1) ends the cast with a 0x7F9 while the caster does
  // not face the unit.
  let run =
    one_press_run(
      quest: 7425,
      slot: 0,
      creature: 35_910,
      press: 0x0097,
      spell4_id: 40_541,
      told: [],
      with_it: [],
      later: [
        quest_plan_support.credited(quest: 7425, slot: 0, progress: 1),
      ],
      succeeded: [],
    )
  let assert Played(_) = run.ended as string.inspect(run.ended)
  assert list.contains(run.advances, 2000) as "the bot waits for the last go"
  // The bot stands east of the unit, at the same z.
  let toward_the_unit =
    float32.to_bits(
      game_client.yaw_toward(from: #(1.0, 0.0), target: #(0.0, 0.0)),
    )
  assert list.last(turns_before_the_press(run:)) == Ok(toward_the_unit)
    as "the bot faces the unit before it presses"
}

pub fn a_tool_press_waits_for_its_last_go_and_cooldown_test() -> Nil {
  use <- owned_test.run(60_000)
  // The tool of 5395 (Spell4 29724) has castTime 3000, gos 0, 1 and 3000 ms after the start
  // and spellCoolDown 3000; 6616's (34275) has castTime 250 and spellCoolDown 5000. The bot
  // waits out the cooldown before each press and the last go after it. 5395's progress may
  // come with its first go, in the press's own answer: the bot still waits the last go, and
  // counts the press though that go writes nothing more.
  let credit = fn(quest) {
    [quest_plan_support.credited(quest:, slot: 0, progress: 1)]
  }
  let rows = [
    #(5395, 22_456, 29_724, [3000, 3000], [], credit(5395)),
    #(5395, 22_456, 29_724, [3000, 3000], credit(5395), []),
    #(6616, 30_146, 34_275, [5000, 250], [], credit(6616)),
  ]
  use #(quest, creature, spell4_id, waits, with_it, later) <- list.each(rows)
  let run =
    one_press_run(
      quest:,
      slot: 0,
      creature:,
      press: 0x009D,
      spell4_id:,
      told: [],
      with_it:,
      later:,
      succeeded: [],
    )
  let assert Played(_) = run.ended as string.inspect(run.ended)
  assert list.filter(run.advances, fn(ms) { ms >= 100 }) == waits
    as {
      "the waits of the press of "
      <> int.to_string(quest)
      <> ": "
      <> string.inspect(run.advances)
    }
}

pub fn a_tool_goes_to_where_its_unit_stands_after_the_cooldown_test() -> Nil {
  use <- owned_test.run(60_000)
  // The tool of 6616 has spellCoolDown 5000. A unit walks on in that time, so a bot that
  // went to it before the wait presses from out of range (105), or stands on its way and
  // wakes it (108), as the walk of 5881 did. It may be put at its new place (kind 2), or
  // run there along a path (kind 4), as a patrolling creature does.
  let moves = [
    #("put there", [tutorial_bot_support.moved_to(unit_id: 0x2001, x: 4590.0)]),
    #("run there", [
      tutorial_bot_support.ran(
        unit_id: 0x2001,
        time: 0,
        from: 4600.65,
        to: 4590.0,
        speed: 1000.0,
      ),
      // The map's time a minute later, by when the run has ended.
      tutorial_bot_support.moving_at(
        unit_id: 0x2001,
        server_time: 60_000,
        commands: [],
      ),
    ]),
  ]
  use #(how, move) <- list.each(moves)
  let peer = tutorial_bot_support.scripted_peer(limit: socket_read.Open)
  let run =
    held_quest_run(
      peer:,
      quest: 6616,
      entry: entry_beside(quest: 6616, state: 1, creature: 30_146, told: []),
      watching: Watching(
        ..unwatched(),
        until: fn(log) {
          quest_plan.progress_of(log:, quest_id: 6616, slot: 0) >= 1
        },
        passing: fn(ms) {
          case ms == 5000 {
            True -> tutorial_bot_support.write_frames(peer:, frames: move)
            False -> Nil
          }
        },
      ),
      answer: fn(sent) {
        case list.any(sent, fn(frame) { frame.message_id == 0x009D }) {
          True -> {
            tutorial_bot_support.write_frames(peer:, frames: [
              quest_plan_support.credited(quest: 6616, slot: 0, progress: 1),
            ])
            [
              tutorial_bot_support.confirmed_press(
                client_cast_id: 1,
                spell4_id: 34_275,
              ),
            ]
          }
          False -> []
        }
      },
    )
  let assert Played(_) = run.ended as string.inspect(run.ended)
  assert moved_to_x(sent: run.sent, x: 4591.0)
    as { "the bot goes to where the unit stands after the wait, " <> how }
}

pub fn a_tool_with_a_minimum_range_is_used_from_its_far_end_test() -> Nil {
  use <- owned_test.run(20_000)
  // Spell4 31721, the tool of 5881, reaches from 5 to 25 metres and refuses a target in
  // combat: midway, its unit sees the player and fights (result 108); at the far end it
  // does not.
  let tables = quest_plan_support.sources().tables
  let assert Ok(row) = spell4.get(tables:, id: Spell4Id(31_721))
    as "the fixture holds the tool's spell"
  let distance = moving.tool_distance(limits: spell_plan.limits_of(row:))
  assert distance >. 20.0 && distance <=. 25.0
    as { "the far end of 5 to 25: " <> float.to_string(distance) }
  assert moving.tool_distance(limits: Limits(
      min: 0.0,
      max: 10.0,
      vertical: -1.0,
    ))
    == 1.0
    as "a spell with no minimum is used from close by"
}

pub fn the_bot_reads_a_plug_test() -> Nil {
  use <- owned_test.run(5000)
  // A house plot's plug is a 0x262 of type 15 (`opcode.0x262.plug`), which the server sends
  // a character in a housing world.
  let plug =
    static_object.plug_create(
      plug: static_object.Plug(world_socket_id: 1159, world_id: 3281),
      unit_id: 0x0F000000,
      server_time_estimate_start: 0,
    )
  let units =
    heard([
      Frame(
        message_id: 0x0262,
        body: bit_stream.must(plug, unit_create_plug.encode),
      ),
    ])
  assert dict.get(units.others, 0x0F000000) == Ok(#(0.0, 0.0, 0.0))
    as "the plug is a unit at its place"
}

pub fn a_move_to_another_world_drops_its_units_and_turns_in_by_the_communicator_test() -> Nil {
  use <- owned_test.run(60_000)
  // Quest 9159's last slot is a use of the housing hologram (Creature2 26350), after which
  // the server moves the player home: a 0xAD, the player's own 0x262 and a 0x636. The
  // receiver that stood in the world left (Creature2 57062) is gone with it, and the quest,
  // whose flags 12 hold 8, is turned in by the communicator. The move may be read with the
  // use, or only once the bot talks to the receiver.
  use #(read, talks) <- list.each([
    #("with the use", 1),
    #("at the receiver", 2),
  ])
  let peer = tutorial_bot_support.scripted_peer(limit: socket_read.Open)
  // Whether the use was answered: a talk after it is the turn-in's.
  let used = process.new_subject()
  // The entry holds another quest, so that the run accepts 9159 from 57062 as the walk does.
  let entry =
    list.flatten([
      tutorial_bot_support.entry_with(
        quest_id: 3480,
        bag: tutorial_bot_support.medic_bag,
      ),
      tutorial_bot_support.standing_beside_the_player(
        unit_id: 0x2001,
        creature_id: 26_350,
      ),
      tutorial_bot_support.standing_beside_the_player(
        unit_id: 0x2002,
        creature_id: 57_062,
      ),
    ])
  let sources = quest_plan_support.sources()
  let assert Ok(row) = quest2.get(tables: sources.tables, id: Quest2Id(9159))
    as "the fixture holds quest 9159"
  let answer = fn(sent: List(Frame)) {
    let accepted = list.any(sent, fn(frame) { frame.message_id == 0x035B })
    let pressed =
      list.any(sent, fn(frame) {
        frame.message_id == 0x0097 || frame.message_id == 0x00B3
      })
    let turned_in =
      list.any(sent, fn(frame) { frame.message_id == quest_turn_in.message_id })
    let talked = list.any(sent, fn(frame) { frame.message_id == 0x07EA })
    case turned_in, pressed, accepted {
      True, _, _ -> [quest_plan_support.told(quest: 9159, state: 3)]
      False, True, _ -> {
        process.send(used, Nil)
        [
          tutorial_bot_support.confirmed_press(
            client_cast_id: 1,
            spell4_id: 116,
          ),
          quest_plan_support.credited(quest: 9159, slot: 3, progress: 1),
          quest_plan_support.told(quest: 9159, state: 2),
          ..case talks {
            1 -> moved_home()
            _ -> []
          }
        ]
      }
      False, False, True -> [
        quest_plan_support.told(quest: 9159, state: 1),
        quest_plan_support.credited(quest: 9159, slot: 2, progress: 15),
      ]
      False, False, False ->
        case talked && talks == 2 && tutorial_bot_support.count(of: used) > 0 {
          True -> moved_home()
          False -> []
        }
    }
  }
  let run =
    run_playing_over_peer(
      spawns: None,
      peer:,
      sources:,
      watching: unwatched(),
      answer:,
      playing: fn(env) {
        tutorial_bot.play_quest(
          game: peer.game,
          have: <<>>,
          entry:,
          env:,
          start_zone: tutorial_bot_support.start_zone(),
          row:,
          prepare: fn(_) { Nil },
          until: fn(log) {
            quest_plan.state_of(log:, quest_id: 9159)
            == Some(quest_plan.Completed)
          },
        )
      },
    )
  let assert Played(_) = run.ended as string.inspect(run.ended)
  assert echoes_of(run:) == [5, 9]
    as { "the new world's 0x636 is answered as the entry's is, read " <> read }
  assert list.length(sent_of(run:, id: 0x00F2)) == 2
    as "the new world's terrain is reported loaded"
  assert list.length(sent_of(run:, id: 0x07EA)) == talks
    as {
      "the talk of the accept, and none to a unit of the world left, read "
      <> read
    }
  let calls =
    list.map(sent_of(run:, id: quest_turn_in.message_id), fn(frame) {
      let assert Ok(turned) = quest_turn_in.decode(frame.body)
        as "0x35D decodes"
      #(turned.quest_id, turned.by_communicator)
    })
  assert calls == [#(9159, 1)]
    as { "one turn-in, by the communicator, read " <> read }
}

/// The frames of a move to another world: the 0xAD, the player's own 0x262 and
/// the control grant (0x636, echo 9).
fn moved_home() -> List(Frame) {
  let assert [player, ..] =
    tutorial_bot_support.entry_with(
      quest_id: 9159,
      bag: tutorial_bot_support.medic_bag,
    )
    as "the entry starts with the player's 0x262"
  [
    quest_plan_support.entered_world(),
    player,
    control(unit_id: 1, echo_value: 9),
  ]
}

pub fn the_bot_faces_where_a_unit_that_runs_has_got_to_test() -> Nil {
  use <- owned_test.run(60_000)
  // The unit of 7425's press runs east, past the player, after it was told 5 metres west of
  // them. A bot that turned to the place it was told would look away, and Spell4 40541 ends
  // for a caster that does not face its target.
  let peer = tutorial_bot_support.scripted_peer(limit: socket_read.Open)
  let run =
    held_quest_run(
      peer:,
      quest: 7425,
      entry: list.append(
        entry_beside(quest: 7425, state: 1, creature: 35_910, told: []),
        [
          tutorial_bot_support.ran(
            unit_id: 0x2001,
            time: 0,
            from: 4600.65,
            to: 4610.0,
            speed: 1000.0,
          ),
          // The map's time a minute later, by when the run has ended.
          tutorial_bot_support.moving_at(
            unit_id: 0x2001,
            server_time: 60_000,
            commands: [],
          ),
        ],
      ),
      watching: Watching(..unwatched(), until: fn(log) {
        quest_plan.progress_of(log:, quest_id: 7425, slot: 0) >= 1
      }),
      answer: fn(sent) {
        case list.any(sent, fn(frame) { frame.message_id == 0x0097 }) {
          True -> [
            tutorial_bot_support.confirmed_press(
              client_cast_id: 1,
              spell4_id: 40_541,
            ),
            quest_plan_support.credited(quest: 7425, slot: 0, progress: 1),
          ]
          False -> []
        }
      },
    )
  let assert Played(_) = run.ended as string.inspect(run.ended)
  assert list.last(turns_before_the_press(run:))
    == Ok(
      float32.to_bits(
        game_client.yaw_toward(from: #(0.0, 0.0), target: #(1.0, 0.0)),
      ),
    )
    as "the bot faces the unit where its path has it"
}

/// The yaws of the turns the bot sent before its first press (0x97), in order.
fn turns_before_the_press(run run: PeerRun) {
  commands_before(run:, press: 0x0097)
  |> list.filter_map(fn(command) {
    case command {
      movement_command.Rotation(rotation) -> Ok(rotation.yaw)
      _ -> Error(Nil)
    }
  })
}

/// The places of the movement commands among these messages, in order.
pub fn moves_in(sent sent: List(Frame)) -> List(#(Float, Float, Float)) {
  positions_in(commands_in(sent:))
}

/// The movement commands the bot sent before its first frame of the press, in order.
fn commands_before(
  run run: PeerRun,
  press press: Int,
) -> List(movement_command.MovementCommand) {
  let #(before_the_press, _) =
    list.split_while(run.sent, fn(frame) { frame.message_id != press })
  commands_in(sent: before_the_press)
}

/// The movement commands among these messages, in order.
fn commands_in(
  sent sent: List(Frame),
) -> List(movement_command.MovementCommand) {
  list.flat_map(sent, fn(frame) {
    case player_movement.decode(frame.body) {
      Ok(report) if frame.message_id == 0x0637 -> report.commands
      _ -> []
    }
  })
}

/// The frames of a move to this world, as `moved_home` writes them.
pub fn moved_to(world_id world_id: Int) -> List(Frame) {
  let assert [_, ..rest] = moved_home() as "a move starts with its 0xAD"
  [
    message_support.encoded_frame(
      enter_world.message_id,
      enter_world.encode(EnterWorld(
        world_id:,
        position_x: 0,
        position_y: 0,
        position_z: 0,
        unread_5: 0,
        unread_6: 0,
      )),
    ),
    ..rest
  ]
}

/// `moved_to` for a move to a WorldLocation2, with its position, which tells the rooms of a
/// capital from its open ground.
pub fn moved_onto(location_id location_id: Int) -> List(Frame) {
  [
    quest_plan_support.landed(location_id),
    ..list.drop(moved_to(world_id: 0), 1)
  ]
}

/// The units of the scripted runs at Illium's doors: its door on the open ground (Creature2
/// 62188), the reception's doors into the Enigma Chamber (62186) and out (62189), the
/// chamber's door back (62187) and Takigurian (61415), who stands in the chamber.
pub const ground_door = 0x2400

pub const chamber_door = 0x2401

pub const exit_door = 0x2402

pub const chamber_exit = 0x2403

pub const takigurian = 0x2404

/// What stands on Illium's open ground.
pub fn illium_ground() -> List(Frame) {
  tutorial_bot_support.standing_beside_the_player(
    unit_id: ground_door,
    creature_id: 62_188,
  )
}

/// What stands in the reception under Illium.
pub fn illium_reception() -> List(Frame) {
  list.append(
    tutorial_bot_support.standing_beside_the_player(
      unit_id: chamber_door,
      creature_id: 62_186,
    ),
    tutorial_bot_support.standing_beside_the_player(
      unit_id: exit_door,
      creature_id: 62_189,
    ),
  )
}

/// What stands in the Enigma Chamber under Illium.
fn illium_chamber() -> List(Frame) {
  list.append(
    tutorial_bot_support.standing_beside_the_player(
      unit_id: takigurian,
      creature_id: 61_415,
    ),
    tutorial_bot_support.standing_beside_the_player(
      unit_id: chamber_exit,
      creature_id: 62_187,
    ),
  )
}

/// Where each of Illium's doors takes the bot, as the stored exits have it (WorldLocation2
/// 45956, 46291, 46040 and 45976), with what stands there.
pub fn through_an_illium_door(unit unit: Int) -> List(Frame) {
  case unit {
    unit if unit == ground_door ->
      list.append(moved_onto(location_id: 45_956), illium_reception())
    unit if unit == chamber_door ->
      list.append(moved_onto(location_id: 46_291), illium_chamber())
    unit if unit == chamber_exit ->
      list.append(moved_onto(location_id: 46_040), illium_reception())
    unit if unit == exit_door ->
      list.append(moved_onto(location_id: 45_976), illium_ground())
    _ -> []
  }
}

/// A peer at Illium's doors. It confirms each press with the door's Spell4, which asks yes or
/// no (interaction type 4), and at the yes writes what `landing` gives for the door and the
/// count of the presses so far. It tells 8873 handed in at the turn-in (0x35D).
pub fn at_illiums_doors(
  peer peer: tutorial_bot_support.Peer,
  landing landing: fn(Int, Int) -> List(Frame),
) -> fn(List(Frame)) -> List(Frame) {
  let pressed = process.new_subject()
  fn(sent: List(Frame)) {
    let turned_in =
      list.any(sent, fn(frame) { frame.message_id == quest_turn_in.message_id })
    case activations_in(sent:), yeses_in(sent) {
      [press, ..], _ -> {
        process.send(pressed, press.target_unit_id)
        let spell4_id = case press.target_unit_id {
          unit if unit == ground_door -> 71_933
          unit if unit == chamber_door -> 71_937
          unit if unit == chamber_exit -> 71_938
          _ -> 71_936
        }
        [
          tutorial_bot_support.confirmed_press(
            client_cast_id: press.client_cast_id,
            spell4_id:,
          ),
        ]
      }
      [], 0 ->
        case turned_in {
          True -> [quest_plan_support.told(quest: 8873, state: 3)]
          False -> []
        }
      [], _ -> {
        let units = tutorial_bot_support.recorded(in: pressed)
        let assert Ok(unit) = list.last(units) as "a yes follows a press"
        tutorial_bot_support.write_frames(
          peer:,
          frames: landing(unit, list.length(units)),
        )
        []
      }
    }
  }
}

/// The Dominion's sources in Illium with 8873 alone, which Takigurian takes in the chamber.
pub fn takigurians_sources() -> quest_plan.Sources {
  quest_plan.Sources(
    ..quest_plan_support.capital_sources(
      faction: quest_plan_support.dominion,
      world_id: 22,
      zone: 1402,
    ),
    only: Some(set.from_list([8873])),
  )
}

/// The move of a route that stays on its leg, on either side of a door of the leg's world.
pub fn stays_on_the_leg(
  sources sources: quest_plan.Sources,
  zone zone: Int,
) -> fn(Int, #(Float, Float, Float)) -> Option(bot_state.Onward) {
  fn(_, _) {
    Some(bot_state.Onward(
      leg: bot_state.SameLeg,
      zone:,
      sources:,
      spawns: None,
      places: dict.new(),
    ))
  }
}

pub fn a_quest_given_by_a_call_is_accepted_where_the_bot_stands_test() -> Nil {
  // deadline: 20 s measured
  use <- owned_test.run(60_000)
  // 8873 comes by a call alone (CommunicatorMessages 4998, of Creature2 48664, which stands
  // nowhere): level 28, 8870 completed and 8873 never held. The bot says it was mentioned
  // (0x360) and accepts it (0x35B) where it stands; a level below, the call does not ring.
  use #(level, called) <- list.each([#(28, True), #(27, False)])
  let sources = takigurians_sources()
  let peer = tutorial_bot_support.scripted_peer(limit: socket_read.Open)
  let accepted = process.new_subject()
  let #(run, _) =
    route_run_at(
      level:,
      peer:,
      entry: ready_entry([quest_plan_support.told(quest: 8870, state: 3)]),
      sources:,
      turn: fn(standing) {
        case tutorial_bot_support.count(of: accepted) {
          0 -> quests_only(standing)
          _ -> bot_state.EndRoute
        }
      },
      moved: stays_on_the_leg(sources:, zone: 1402),
      watching: unwatched(),
      answer: fn(sent) {
        case accepts(sent:) {
          True -> {
            process.send(accepted, Nil)
            [quest_plan_support.told(quest: 8873, state: 1)]
          }
          False -> []
        }
      },
    )
  let assert Played(_) = run.ended as "the run goes on to its end"
  let said =
    list.filter_map(run.sent, fn(frame) {
      case
        frame.message_id == quest_mention.message_id,
        frame.message_id == quest_accept.message_id
      {
        True, _ | _, True -> Ok(frame.message_id)
        False, False -> Error(Nil)
      }
    })
  case called {
    True -> {
      assert said == [quest_mention.message_id, quest_accept.message_id]
        as "the mention, then the accept"
    }
    False -> {
      assert said == [] as "no quest before its call"
    }
  }
  assert pressed_units(sent: run.sent) == [] as "no door is taken to accept it"
}

pub fn a_death_in_a_room_keeps_the_room_test() -> Nil {
  // deadline: 20 s measured
  use <- owned_test.run(60_000)
  // The bot stands in the reception, where its 0xAD put it (WorldLocation2 45956), and dies at
  // the press of the door into the chamber. Wake Here brings it back with no 0xAD, so it
  // presses that door again, and never the door of the open ground.
  let own = exile_unit()
  let sources = takigurians_sources()
  let peer = tutorial_bot_support.scripted_peer(limit: socket_read.Open)
  let doors =
    at_illiums_doors(peer:, landing: fn(unit, _) {
      through_an_illium_door(unit:)
    })
  let died = process.new_subject()
  let #(run, _) =
    route_run_moved(
      peer:,
      entry: ready_entry(
        list.flatten([
          [
            quest_plan_support.landed(45_956),
            quest_plan_support.told(quest: 8873, state: 2),
          ],
          illium_ground(),
          illium_reception(),
        ]),
      ),
      sources:,
      turn: quests_only,
      moved: stays_on_the_leg(sources:, zone: 1402),
      watching: unwatched(),
      answer: fn(sent) {
        let chose =
          list.any(sent, fn(frame) {
            frame.message_id == choose_resurrection.message_id
          })
        case
          chose,
          activations_in(sent:),
          tutorial_bot_support.count(of: died)
        {
          True, _, _ -> coming_back(own:)
          False, [press, ..], 0 -> {
            process.send(died, Nil)
            list.append(dying(own:, cooldown_ms: 0), [
              refused_as_dead(client_cast_id: press.client_cast_id),
            ])
          }
          False, _, _ -> doors(sent)
        }
      },
    )
  let assert Played(_) = run.ended as "the run goes on to its end"
  let assert [first, second, ..] = pressed_units(sent: run.sent)
    as "the door is pressed again"
  assert [first, second] == [chamber_door, chamber_door]
  assert !list.contains(pressed_units(sent: run.sent), ground_door)
    as "the bot does not take itself for one on the open ground"
}

/// The entry of a Medic made ready in its zone: the player, the control grant, the zone
/// channel and the Medic's bag with no quest told, then `more`.
pub fn ready_entry(more: List(Frame)) -> List(Frame) {
  tutorial_bot_support.entry_with(
    quest_id: 3480,
    bag: tutorial_bot_support.medic_bag,
  )
  |> list.filter(fn(frame) { frame.message_id != 0x035C })
  |> list.append(more)
}

/// A run that reads nothing from the socket after a move of the clock: the pongs a slay
/// waits for stay for the fight to read.
pub fn raw_socket() -> Watching {
  Watching(..unwatched(), socket_in_settled: False)
}

/// `route_run_moved` for a route that no move of the server takes to another zone.
pub fn route_run(
  peer peer: tutorial_bot_support.Peer,
  entry entry: List(Frame),
  sources sources: quest_plan.Sources,
  turn turn: fn(bot_state.Standing) -> bot_state.Turn,
  watching watching: Watching,
  answer answer: fn(List(Frame)) -> List(Frame),
) -> #(PeerRun, List(bot_state.Standing)) {
  route_run_moved(
    peer:,
    entry:,
    sources:,
    turn:,
    moved: fn(_, _) { None },
    watching:,
    answer:,
  )
}

/// A run of a route over a scripted peer for a character made ready at level 3 in WorldZone
/// 648, whose turns `turn` takes and whose moves `moved` reads: what the run left, and where
/// the bot stood at each turn.
pub fn route_run_moved(
  peer peer: tutorial_bot_support.Peer,
  entry entry: List(Frame),
  sources sources: quest_plan.Sources,
  turn turn: fn(bot_state.Standing) -> bot_state.Turn,
  moved moved: fn(Int, #(Float, Float, Float)) -> Option(bot_state.Onward),
  watching watching: Watching,
  answer answer: fn(List(Frame)) -> List(Frame),
) -> #(PeerRun, List(bot_state.Standing)) {
  route_run_at(
    level: 3,
    peer:,
    entry:,
    sources:,
    turn:,
    moved:,
    watching:,
    answer:,
  )
}

/// `route_run_moved` for a character made ready at this level.
pub fn route_run_at(
  level level: Int,
  peer peer: tutorial_bot_support.Peer,
  entry entry: List(Frame),
  sources sources: quest_plan.Sources,
  turn turn: fn(bot_state.Standing) -> bot_state.Turn,
  moved moved: fn(Int, #(Float, Float, Float)) -> Option(bot_state.Onward),
  watching watching: Watching,
  answer answer: fn(List(Frame)) -> List(Frame),
) -> #(PeerRun, List(bot_state.Standing)) {
  let stood = process.new_subject()
  let route =
    bot_state.Route(
      turn: fn(standing) {
        process.send(stood, standing)
        turn(standing)
      },
      moved:,
      left: fn(_, _) { Nil },
    )
  let run =
    run_playing_over_peer(
      spawns: None,
      peer:,
      sources:,
      watching:,
      answer:,
      playing: fn(env) {
        tutorial_bot.play_route(
          game: peer.game,
          have: <<>>,
          entry:,
          env:,
          start_zone: 648,
          begin: tutorial_bot.Prepared(level:),
          route:,
        )
      },
    )
  #(
    run,
    already_there.drained(
      from: stood,
      because: "the route's turns were taken in this process",
    ),
  )
}

/// The Northern Wilds with a spawn of these creatures and no call of quest 4526.
fn wilds_sources(spawned spawned: List(Int)) -> quest_plan.Sources {
  tutorial_bot_support.wilds_sources(
    name: "wilds_uncalled",
    edits: [],
    spawned:,
  )
}

/// `wilds_sources` with no spawn and one Creature2Difficulty row for the creatures of the
/// deadly hunts, so that a hunt of units of equal health takes the nearest.
fn one_weight_sources() -> quest_plan.Sources {
  let one_weight = fn(creature_id) {
    #("Creature2", creature_id, [#("creature2DifficultyId", Integer(4))])
  }
  tutorial_bot_support.wilds_sources(
    name: "wilds_one_weight",
    edits: [one_weight(second_killer), one_weight(battle_beast)],
    spawned: [],
  )
}

/// The plan's next action while it has one, then the route's end.
pub fn quests_only(standing: bot_state.Standing) -> bot_state.Turn {
  case standing.has_quest {
    True -> bot_state.PlayQuest
    False -> bot_state.EndRoute
  }
}

/// One hunt of the Creature2 while the hunt is open, then the route's end.
fn hunting(creature: Int) -> fn(bot_state.Standing) -> bot_state.Turn {
  fn(standing: bot_state.Standing) {
    case standing.hunt_over {
      None -> bot_state.HuntOne([creature])
      Some(_) -> bot_state.EndRoute
    }
  }
}

/// The quest ids the client's messages of one id name.
fn abandoned(run run: PeerRun) -> List(Int) {
  list.filter_map(sent_of(run:, id: quest_abandon.message_id), fn(frame) {
    quest_abandon.decode(frame.body)
    |> result.map(fn(message) { message.quest_id })
    |> result.replace_error(Nil)
  })
}

/// Pongs for this many presses of a slay, as `slay_after` writes them.
pub fn pongs(
  peer peer: tutorial_bot_support.Peer,
  presses presses: Int,
) -> Nil {
  tutorial_bot_support.write_frames(
    peer:,
    frames: list.repeat(Frame(message_id: 0x0001, body: <<1>>), times: presses)
      |> list.intersperse(Frame(message_id: 0x0001, body: <<3>>)),
  )
}

fn pressed_killer(sent: List(Frame)) -> Bool {
  list.any(sent, fn(frame) { frame.message_id == 0x009A })
}

pub fn at_a_finished_plan_a_route_goes_on_with_the_callers_next_sources_test() -> Nil {
  use <- owned_test.run(60_000)
  // Nothing is spawned in the first zone's sources, so its plan is finished at once. The
  // caller moves on: one move to the place, the zone of the new sources reported (0xF2), and
  // the quest of the giver that stands there (3480, Creature2 11061) accepted.
  let played = process.new_subject()
  let left = #(4600.0, tutorial_bot_support.line_y, tutorial_bot_support.line_z)
  let onward = onward_to_zone_35()
  let #(run, stood) =
    route_run(
      peer: tutorial_bot_support.scripted_peer(limit: socket_read.Open),
      entry: ready_entry(tutorial_bot_support.standing_beside_the_player(
        unit_id: 0x2300,
        creature_id: 11_061,
      )),
      sources: wilds_sources([]),
      turn: fn(standing) {
        case
          standing.leg,
          standing.has_quest,
          tutorial_bot_support.count(of: played)
        {
          0, False, _ -> bot_state.WalkTo(place: left, onward:)
          1, True, 0 -> {
            process.send(played, Nil)
            bot_state.PlayQuest
          }
          _, _, _ -> bot_state.EndRoute
        }
      },
      watching: unwatched(),
      answer: fn(sent) {
        case accepts(sent:) {
          True -> [quest_plan_support.told(quest: 3480, state: 1)]
          False -> []
        }
      },
    )
  let assert Played(result) = run.ended as "the route ends in a played run"
  assert result.stopped == None
  assert list.map(stood, fn(standing) { #(standing.leg, standing.has_quest) })
    |> list.take(2)
    == [#(0, False), #(1, True)]
    as "finished before the move, a quest to play after it"
  let zones =
    list.filter_map(sent_of(run:, id: terrain_loaded.message_id), fn(frame) {
      terrain_loaded.decode(frame.body)
      |> result.map(fn(loaded) { loaded.world_zone_id })
      |> result.replace_error(Nil)
    })
  assert list.last(zones) == Ok(35) as "the new zone's terrain is reported"
  let assert [accept] = sent_of(run:, id: quest_accept.message_id)
    as "one quest is accepted"
  let assert Ok(accepted) = quest_accept.decode(accept.body) as "0x35B decodes"
  assert accepted.quest_id == 3480
}

pub fn a_third_death_on_a_route_sets_the_quest_aside_and_goes_on_test() -> Nil {
  use <- owned_test.run(60_000)
  // The creature of 3480 (11070) kills the bot at its first three presses. All three are
  // answered, the quest is set aside as repeated death and abandoned, and the route goes on.
  let answer =
    killing_at(
      own: exile_unit(),
      spots: [the_press_of_3480_kills(kills: 3)],
      aftermath: Revives(dying_again: 0),
    )
  let peer = tutorial_bot_support.scripted_peer(limit: socket_read.Open)
  let #(run, _) =
    route_run(
      peer:,
      entry: ready_entry(list.append(
        tutorial_bot_support.standing_beside_the_player(
          unit_id: 0x2300,
          creature_id: 11_061,
        ),
        tutorial_bot_support.standing_beside_the_player(
          unit_id: 0x2400,
          creature_id: 11_070,
        ),
      )),
      sources: wilds_sources([11_061, 11_063, 11_070]),
      turn: quests_only,
      watching: unwatched(),
      answer: fn(sent) { answer(peer, sent) },
    )
  let assert Played(played) = run.ended as "the route ends in a played run"
  assert played.stopped == None as "a third death does not end a route"
  assert list.length(choices_sent(run:)) == 3 as "each death is answered"
  assert list.map(played.aside, fn(aside) { #(aside.quest_id, aside.kind) })
    == [#(3480, aside_kind.RepeatedDeath)]
  assert abandoned(run:) == [3480]
}

pub fn a_route_takes_a_lost_quest_again_after_a_level_and_uses_its_objects_again_test() -> Nil {
  use <- owned_test.run(60_000)
  // 3480 is accepted and the creature at unit 0x2400 is pressed, which counts one of its three.
  // The next, unit 0x2401, kills the bot three times: the quest is set aside and abandoned
  // (0x35C state 6), and the level the server then tells (4) brings it back. The bot accepts
  // it again and presses unit 0x2400 once more, which the retaken quest counts afresh
  // (`quest_log.used`).
  let own = exile_unit()
  let pressed_through = fn(unit, kills, progress) {
    deadly(unit:, kills:, through: fn(peer, client_cast_id) {
      tutorial_bot_support.write_frames(peer:, frames: [
        quest_plan_support.credited(quest: 3480, slot: 0, progress:),
        ..case progress {
          3 -> [quest_plan_support.told(quest: 3480, state: 3)]
          _ -> []
        }
      ])
      [
        cast_frame.confirmed_frame(
          client_cast_id:,
          start: tutorial_bot_support.started(
            cast_id: 70,
            spell4_id: 1817,
            root: 1817,
            caster: 0x2001,
          ),
        ),
      ]
    })
  }
  let presses = process.new_subject()
  let first_press = pressed_through(0x2400, 0, 1)
  let again = pressed_through(0x2400, 0, 3)
  let deadly_press = pressed_through(0x2401, 3, 2)
  let killing = fn(spots) {
    killing_at(own:, spots:, aftermath: Revives(dying_again: 0))
  }
  let before = killing([first_press, deadly_press])
  let after = killing([again])
  let abandons = process.new_subject()
  let peer = tutorial_bot_support.scripted_peer(limit: socket_read.Open)
  let #(run, _) =
    route_run(
      peer:,
      entry: ready_entry(
        list.flatten([
          tutorial_bot_support.standing_beside_the_player(
            unit_id: 0x2300,
            creature_id: 11_061,
          ),
          tutorial_bot_support.standing_beside_the_player(
            unit_id: 0x2400,
            creature_id: 11_070,
          ),
          // 3 m from the first: the bot leaves a stand that counted alone, and this one
          // has to be another stand.
          tutorial_bot_support.standing_at(
            unit_id: 0x2401,
            creature_id: 11_070,
            x: 4597.65,
          ),
        ]),
      ),
      sources: wilds_sources([11_061, 11_063, 11_070]),
      turn: quests_only,
      watching: unwatched(),
      answer: fn(sent) {
        list.each(presses_at(sent:, unit: 0x2400), fn(_) {
          process.send(presses, tutorial_bot_support.count(of: abandons))
        })
        case
          list.any(sent, fn(frame) {
            frame.message_id == quest_abandon.message_id
          })
        {
          True -> {
            process.send(abandons, Nil)
            [
              quest_plan_support.told(quest: 3480, state: 6),
              quest_plan_support.level_told(unit: own, level: 4),
            ]
          }
          False ->
            case tutorial_bot_support.count(of: abandons) {
              0 -> before(peer, sent)
              _ -> after(peer, sent)
            }
        }
      },
    )
  let assert Played(played) = run.ended as string.inspect(run.ended)
  assert played.stopped == None as "the route goes on to its end"
  assert abandoned(run:) == [3480]
  assert list.length(sent_of(run:, id: quest_accept.message_id)) == 2
    as "the quest is accepted, and taken again at level 4"
  assert tutorial_bot_support.recorded(in: presses) == [0, 1]
    as "unit 0x2400 is pressed once before the abandon and once after it"
  // Level 4 also offers quest 3667, whose giver these sources do not spawn.
  assert list.filter(played.aside, fn(aside) { aside.quest_id == 3480 }) == []
    as "a quest that came back is not set aside"
}

pub fn hunt_deaths_are_counted_for_each_level_test() -> Nil {
  use <- owned_test.run(60_000)
  // The bot dies at its first two presses, kills at the third and gains level 4, and dies at
  // the next three: two deaths at level 3 and three at level 4, where the third ends the
  // hunt. All five are answered.
  let own = exile_unit()
  let presses = process.new_subject()
  let beast = fn(unit_id, x) {
    tutorial_bot_support.standing_at(unit_id:, creature_id: 11_070, x:)
  }
  let peer = tutorial_bot_support.scripted_peer(limit: socket_read.Open)
  pongs(peer:, presses: 6)
  let #(run, stood) =
    route_run(
      peer:,
      entry: ready_entry(list.append(
        beast(0x2400, 4600.65),
        beast(0x2401, 4590.0),
      )),
      sources: wilds_sources([]),
      turn: hunting(11_070),
      watching: raw_socket(),
      answer: fn(sent) {
        let chose =
          list.any(sent, fn(frame) {
            frame.message_id == choose_resurrection.message_id
          })
        case chose, pressed_killer(sent) {
          True, _ -> coming_back(own:)
          False, True -> {
            let before = tutorial_bot_support.count(of: presses)
            process.send(presses, Nil)
            case before {
              2 ->
                list.flatten([
                  [
                    go_of(cast_id: 90, units: [0x2400, 0x2401]),
                    tutorial_bot_support.death(unit_id: 0x2400, dead: 1),
                    tutorial_bot_support.death(unit_id: 0x2401, dead: 1),
                    quest_plan_support.level_told(unit: own, level: 4),
                  ],
                  beast(0x2402, 4600.65),
                ])
              // The press of a dead unit is refused, which ends the bot's presses.
              _ ->
                list.flatten([
                  the_killing_blow(own:),
                  dying(own:, cooldown_ms: 0),
                  list.map(
                    tutorial_bot_support.killer_cast_ids(sent),
                    refused_as_dead,
                  ),
                ])
            }
          }
          False, False -> []
        }
      },
    )
  let assert Played(played) = run.ended as "the route ends in a played run"
  assert played.stopped == None
  assert list.length(choices_sent(run:)) == 5 as "each death is answered"
  assert list.map(stood, fn(standing) { #(standing.level, standing.hunt_over) })
    == [
      #(3, None),
      #(3, None),
      #(3, None),
      #(4, None),
      #(4, None),
      #(4, None),
      #(4, Some(bot_state.DiedTooOften)),
    ]
}

/// The kills and deaths a hunt's bounds count are those of the leg the bot is in.
pub fn a_moved_on_routes_hunt_begins_with_no_kill_and_no_death_of_the_leg_before_test() -> Nil {
  use <- owned_test.run(60_000)
  // The bot dies at its first two presses, kills at the third, moves on at the same level and
  // dies at its fourth: one death in the new leg, where the hunt goes on.
  let own = exile_unit()
  let presses = process.new_subject()
  let left = #(4600.0, tutorial_bot_support.line_y, tutorial_bot_support.line_z)
  let beast = fn(unit_id, x) {
    tutorial_bot_support.standing_at(unit_id:, creature_id: 11_070, x:)
  }
  let onward =
    bot_state.Onward(
      leg: bot_state.NewLeg,
      zone: 35,
      sources: wilds_sources([]),
      spawns: None,
      places: dict.new(),
    )
  let peer = tutorial_bot_support.scripted_peer(limit: socket_read.Open)
  pongs(peer:, presses: 4)
  let #(run, stood) =
    route_run(
      peer:,
      entry: ready_entry(list.append(
        beast(0x2400, 4600.65),
        beast(0x2401, 4590.0),
      )),
      sources: wilds_sources([]),
      turn: fn(standing) {
        case
          standing.leg,
          standing.kills_in_leg,
          tutorial_bot_support.count(of: presses)
        {
          0, 0, _ | 1, _, 3 -> bot_state.HuntOne([11_070])
          0, _, _ -> bot_state.WalkTo(place: left, onward:)
          _, _, _ -> bot_state.EndRoute
        }
      },
      watching: raw_socket(),
      answer: fn(sent) {
        let chose =
          list.any(sent, fn(frame) {
            frame.message_id == choose_resurrection.message_id
          })
        case chose, pressed_killer(sent) {
          True, _ -> coming_back(own:)
          False, True -> {
            let before = tutorial_bot_support.count(of: presses)
            process.send(presses, Nil)
            case before {
              2 ->
                list.append(
                  [
                    go_of(cast_id: 90, units: [0x2400, 0x2401]),
                    tutorial_bot_support.death(unit_id: 0x2400, dead: 1),
                    tutorial_bot_support.death(unit_id: 0x2401, dead: 1),
                  ],
                  beast(0x2402, 4600.65),
                )
              // The press of a dead unit is refused, which ends the bot's presses.
              _ ->
                list.flatten([
                  the_killing_blow(own:),
                  dying(own:, cooldown_ms: 0),
                  list.map(
                    tutorial_bot_support.killer_cast_ids(sent),
                    refused_as_dead,
                  ),
                ])
            }
          }
          False, False -> []
        }
      },
    )
  let assert Played(played) = run.ended as "the route ends in a played run"
  assert played.stopped == None
  assert list.length(choices_sent(run:)) == 3 as "each death is answered"
  let kills =
    list.map(stood, fn(standing) { #(standing.leg, standing.kills_at_level) })
  assert list.unique(kills) == [#(0, 0), #(0, 2), #(1, 0)]
    as string.inspect(kills)
  assert list.all(stood, fn(standing) { standing.hunt_over == None })
    as "one death in the new leg ends no hunt"
}

pub fn a_hunt_waits_one_respawn_before_it_finds_no_prey_test() -> Nil {
  use <- owned_test.run(60_000)
  // No unit of the prey ever stands: the bot lets a corpse's respawn pass (60 s of the
  // server's time), looks once more and says so.
  let #(run, stood) =
    route_run(
      peer: tutorial_bot_support.scripted_peer(limit: socket_read.Open),
      entry: ready_entry([]),
      sources: wilds_sources([]),
      turn: hunting(11_070),
      watching: raw_socket(),
      answer: fn(_) { [] },
    )
  let assert Played(played) = run.ended as "the route ends in a played run"
  assert played.stopped == None
  assert list.count(run.advances, fn(ms) { ms == 60_000 }) == 1
    as "one respawn's wait"
  assert list.map(stood, fn(standing) { standing.hunt_over })
    == [None, Some(bot_state.NoPreyStands)]
}

pub fn a_route_stands_where_a_moving_unit_is_still_in_reach_when_the_press_lands_test() -> Nil {
  use <- owned_test.run(60_000)
  // A unit beside the player moves away at 5 m/s. The Medic's strike lands 1230 ms after its
  // press, when the unit is 6.15 m farther than at the press and past the reach from the
  // place first stood at.
  let assert Ok(plan) =
    fight_plan.plan(
      bag: tutorial_bot_support.medic_bag,
      rows: tutorial_bot_support.fight_rows(),
    )
    as "the Medic's bag plans"
  let from = 4600.65
  let speed = 5.0
  let landed_at = from -. speed *. int.to_float(plan.killer.lands_ms) /. 1000.0
  let peer = tutorial_bot_support.scripted_peer(limit: socket_read.Open)
  pongs(peer:, presses: 1)
  let #(run, _) =
    route_run(
      peer:,
      entry: ready_entry(
        list.append(
          tutorial_bot_support.standing_beside_the_player(
            unit_id: 0x2400,
            creature_id: 11_070,
          ),
          [
            // In a fight, so its run is not one home.
            combat(unit_id: 0x2400, in_combat: 1),
            tutorial_bot_support.ran(
              unit_id: 0x2400,
              time: 0,
              from:,
              to: 4550.0,
              speed:,
            ),
          ],
        ),
      ),
      sources: wilds_sources([]),
      turn: fn(standing) {
        case standing.kills_in_leg < 1 {
          True -> bot_state.HuntOne([11_070])
          False -> bot_state.EndRoute
        }
      },
      watching: raw_socket(),
      answer: fn(sent) {
        case pressed_killer(sent) {
          True -> [
            go_of(cast_id: 90, units: [0x2400]),
            tutorial_bot_support.death(unit_id: 0x2400, dead: 1),
          ]
          False -> []
        }
      },
    )
  let assert Ok(stood_at) =
    run.sent
    |> list.take_while(fn(frame) { frame.message_id != 0x009A })
    |> list.flat_map(moved_xs)
    |> list.last
    as "the bot moved before its press"
  assert float.absolute_value(
      stood_at -. { landed_at +. plan.killer.stand_metres },
    )
    <. 0.1
    as { "stood for the place at the landing: " <> float.to_string(stood_at) }
}

pub fn a_press_the_server_never_answers_still_stops_the_fight_test() -> Nil {
  use <- owned_test.run(60_000)
  // The server takes each press and writes nothing for it. The bot waits the queue window
  // past the press's strike, the 500 ms a press is held for (`0x1403b14c0`), and only then
  // says it had no answer. Three hunts that fail in a row end the hunt with the last words.
  let peer = tutorial_bot_support.scripted_peer(limit: socket_read.Open)
  pongs(peer:, presses: 3)
  let #(run, stood) =
    route_run(
      peer:,
      entry: ready_entry(tutorial_bot_support.standing_beside_the_player(
        unit_id: 0x2400,
        creature_id: 11_070,
      )),
      sources: wilds_sources([]),
      turn: fn(standing) {
        case standing.hunt_over {
          None -> bot_state.HuntOne([11_070])
          Some(_) -> bot_state.EndRoute
        }
      },
      watching: raw_socket(),
      answer: fn(_) { [] },
    )
  let assert Ok(ended) = list.last(stood) as "the route asked for turns"
  let assert Some(bot_state.CouldNotFight(words:)) = ended.hunt_over
    as "the hunt ended"
  assert string.ends_with(words, "had no answer") as words
  let presses = list.length(tutorial_bot_support.killer_cast_ids(run.sent))
  assert presses == 3 as "one press in each hunt"
  assert list.count(run.advances, fn(ms) { ms == 500 }) == presses
    as { "each press waited out the window: " <> string.inspect(run.advances) }
}

/// The words a hunt ends with when it has no creature left to pick.
const all_left_out = "the bot gave up a fight on every creature of the hunt"

/// The unit a hunt of these tests stands beside, and the one 100 m off.
const near_unit = 0x2400

const far_unit = 0x2401

/// A route over the near and the far unit of these creatures. The near one loses one point of
/// health and no more, so that by the rate its death takes too long (`fight_plan.progressed`):
/// each press on it is answered by a go and its health. A press on the far one kills it, and
/// so does a press on the near one once `dies` says so. A press names no unit, so the bot
/// aims at the one it stands by. Gives the run, the units pressed, where the bot stood and
/// what it told of creatures left out.
fn slow_hunt_run(
  near near: Int,
  far far: Option(Int),
  turn turn: fn(bot_state.Standing) -> bot_state.Turn,
  dies dies: fn() -> Bool,
) -> #(PeerRun, List(Int), List(bot_state.Standing), List(bot_state.Told)) {
  let peer = tutorial_bot_support.scripted_peer(limit: socket_read.Open)
  pongs(peer:, presses: 300)
  let told = process.new_subject()
  let pressed = process.new_subject()
  let stands = process.new_subject()
  let health = fn(unit_id, health) {
    let assert Ok(body) =
      unit_health.encode(UnitHealth(unit_id:, health:, dead: 0))
      as "0x937 encodes"
    Frame(message_id: 0x0937, body:)
  }
  // 60 000 health is under what the bot takes to be out of its reach.
  let standing = fn(unit_id, creature_id, x) {
    list.append(tutorial_bot_support.standing_at(unit_id:, creature_id:, x:), [
      health(unit_id, 60_000),
    ])
  }
  let far_one = case far {
    Some(creature_id) -> standing(far_unit, creature_id, 4500.0)
    None -> []
  }
  let #(run, stood) =
    route_run(
      peer:,
      entry: ready_entry([
        // The price of a fight with this much health is paid.
        tutorial_bot_support.max_health_told(health: 200_000),
        ..list.append(standing(near_unit, near, 4600.65), far_one)
      ]),
      sources: wilds_sources([]),
      turn:,
      watching: Watching(..raw_socket(), told: fn(one) {
        case one {
          bot_state.LeftAlone(..) -> process.send(told, one)
          _ -> Nil
        }
      }),
      answer: fn(sent) {
        use frame <- list.flat_map(sent)
        list.each(moved_xs(frame), process.send(stands, _))
        use <- bool.guard(when: frame.message_id != 0x009A, return: [])
        let unit = case list.last(tutorial_bot_support.recorded(in: stands)) {
          Ok(x) if x <. 4550.0 -> far_unit
          _ -> near_unit
        }
        process.send(pressed, unit)
        case unit == near_unit && !dies() {
          True -> [
            go_of(cast_id: 90, units: [unit]),
            health(
              unit,
              60_000 - list.length(tutorial_bot_support.recorded(in: pressed)),
            ),
          ]
          False -> [
            go_of(cast_id: 90, units: [unit]),
            tutorial_bot_support.death(unit_id: unit, dead: 1),
          ]
        }
      },
    )
  #(
    run,
    tutorial_bot_support.recorded(in: pressed),
    stood,
    tutorial_bot_support.recorded(in: told),
  )
}

pub fn a_hunt_leaves_a_creature_that_would_not_die_for_the_next_test() -> Nil {
  use <- owned_test.run(60_000)
  // The near unit's creature would not die. The next hunt leaves it and kills the other one.
  let #(run, pressed, stood, told) =
    slow_hunt_run(
      near: 11_070,
      far: Some(battle_beast),
      turn: fn(standing) {
        case standing.kills_in_leg, standing.hunt_over {
          0, None -> bot_state.HuntOne([11_070, battle_beast])
          _, _ -> bot_state.EndRoute
        }
      },
      dies: fn() { False },
    )
  let assert Played(played) = run.ended as string.inspect(run.ended)
  assert played.stopped == None
  assert list.unique(pressed) == [near_unit, far_unit]
    as string.inspect(pressed)
  assert list.map(stood, fn(standing) { standing.kills_in_leg }) == [0, 0, 1]
    as "one hunt fails and the next one kills"
  assert told
    == [bot_state.LeftAlone(creature_id: 11_070, why: fight_plan.FightGivenUp)]
  let words =
    report.render(
      tables: fixture_tables.shared(),
      gathered: report.noted(
        report.new(),
        report.LeftAlone(creature_id: 11_070, why: fight_plan.FightGivenUp),
      ),
      ending: report.Overdue(1000),
    )
  assert string.contains(
    words,
    "Creatures left out:\n  Creature2 11070: the bot gave up a fight on it",
  )
    as words
}

pub fn a_hunt_with_every_creature_left_out_ends_test() -> Nil {
  use <- owned_test.run(60_000)
  // Two units of one creature, which has the same health on each: the other is not tried.
  let #(run, pressed, stood, told) =
    slow_hunt_run(
      near: 11_070,
      far: Some(11_070),
      turn: hunting(11_070),
      dies: fn() { False },
    )
  let assert Played(played) = run.ended as string.inspect(run.ended)
  assert played.stopped == None
  assert list.unique(pressed) == [near_unit] as string.inspect(pressed)
  assert list.map(stood, fn(standing) { standing.hunt_over })
    == [None, None, Some(bot_state.CouldNotFight(words: all_left_out))]
  assert told
    == [bot_state.LeftAlone(creature_id: 11_070, why: fight_plan.FightGivenUp)]
}

pub fn a_creature_left_out_of_a_hunt_is_hunted_again_in_the_next_zone_test() -> Nil {
  use <- owned_test.run(60_000)
  // The creature is left out in the first zone. The bot moves on, hunts it again and kills it.
  let moved = process.new_subject()
  let left = #(4600.0, tutorial_bot_support.line_y, tutorial_bot_support.line_z)
  let onward =
    bot_state.Onward(
      leg: bot_state.NewLeg,
      zone: 35,
      sources: wilds_sources([]),
      spawns: None,
      places: dict.new(),
    )
  let #(run, _, stood, _) =
    slow_hunt_run(
      near: 11_070,
      far: None,
      turn: fn(standing) {
        case standing.leg, standing.kills_in_leg, standing.hunt_over {
          0, _, None | 1, 0, None -> bot_state.HuntOne([11_070])
          0, _, Some(_) -> {
            process.send(moved, Nil)
            bot_state.WalkTo(place: left, onward:)
          }
          _, _, _ -> bot_state.EndRoute
        }
      },
      dies: fn() { tutorial_bot_support.count(of: moved) > 0 },
    )
  let assert Played(played) = run.ended as string.inspect(run.ended)
  assert played.stopped == None
  assert list.map(stood, fn(standing) {
      #(standing.leg, standing.kills_in_leg, standing.hunt_over)
    })
    == [
      #(0, 0, None),
      #(0, 0, None),
      #(0, 0, Some(bot_state.CouldNotFight(words: all_left_out))),
      #(1, 0, None),
      #(1, 1, None),
    ]
}

/// How the scripted peer ends a press of a hunt: the bot's unit is killed by a unit, or a
/// unit dies to the press, or one dies to it and another kills the bot after the loot vacuum.
type PressEnd {
  FellTo(unit_id: Int)
  Slew(unit_id: Int)
  SlewThenFell(slain: Int, to: Int)
}

/// A route that hunts this prey until it made `kills` kills or the hunt is over, over units
/// (unit id, Creature2, x) whose presses end as `ends` say, in order. Gives the run, the x
/// the bot stood at for each press, where it stood at each turn and what it told of
/// creatures left out.
fn deadly_hunt_run(
  prey prey: List(Int),
  units units: List(#(Int, Int, Float)),
  ends ends: List(PressEnd),
  kills kills: Int,
) -> #(PeerRun, List(Float), List(bot_state.Standing), List(bot_state.Told)) {
  let own = exile_unit()
  let peer = tutorial_bot_support.scripted_peer(limit: socket_read.Open)
  pongs(peer:, presses: list.length(ends) * 2)
  let told = process.new_subject()
  let presses = process.new_subject()
  let stands = process.new_subject()
  let pressed_from = process.new_subject()
  let killed_by = fn(unit_id) {
    list.append(blow_from(caster: unit_id, own:), dying(own:, cooldown_ms: 0))
  }
  let #(run, stood) =
    route_run(
      peer:,
      entry: ready_entry(
        list.flat_map(units, fn(unit) {
          let #(unit_id, creature_id, x) = unit
          tutorial_bot_support.standing_at(unit_id:, creature_id:, x:)
        }),
      ),
      sources: one_weight_sources(),
      turn: fn(standing) {
        case standing.kills_in_leg < kills, standing.hunt_over {
          True, None -> bot_state.HuntOne(prey)
          _, _ -> bot_state.EndRoute
        }
      },
      watching: Watching(..raw_socket(), told: fn(one) {
        case one {
          bot_state.LeftAlone(..) -> process.send(told, one)
          _ -> Nil
        }
      }),
      answer: fn(sent) {
        use frame <- list.flat_map(sent)
        list.each(moved_xs(frame), process.send(stands, _))
        case frame.message_id {
          id if id == choose_resurrection.message_id -> coming_back(own:)
          id if id == loot_vacuum.message_id ->
            case list.drop(ends, tutorial_bot_support.count(of: presses) - 1) {
              [SlewThenFell(to:, ..), ..] -> killed_by(to)
              _ -> []
            }
          0x009A -> {
            let before = tutorial_bot_support.count(of: presses)
            process.send(presses, Nil)
            let assert Ok(x) =
              list.last(tutorial_bot_support.recorded(in: stands))
              as "the bot moved before its press"
            process.send(pressed_from, x)
            case list.drop(ends, before) {
              [FellTo(unit_id:), ..] ->
                list.append(
                  killed_by(unit_id),
                  list.map(
                    tutorial_bot_support.killer_cast_ids([frame]),
                    refused_as_dead,
                  ),
                )
              [Slew(unit_id:), ..] | [SlewThenFell(slain: unit_id, ..), ..] -> [
                go_of(cast_id: 90, units: [unit_id]),
                tutorial_bot_support.death(unit_id:, dead: 1),
              ]
              [] -> []
            }
          }
          _ -> []
        }
      },
    )
  #(
    run,
    tutorial_bot_support.recorded(in: pressed_from),
    stood,
    tutorial_bot_support.recorded(in: told),
  )
}

/// Creature2 33951 and 32689, which killed the bot of two hunts in a run of a new Mordesh
/// Warrior.
const first_killer = 33_951

const second_killer = 32_689

fn left_out_as_killer(creature_id: Int) -> bot_state.Told {
  bot_state.LeftAlone(creature_id:, why: fight_plan.KilledTheBot)
}

pub fn a_hunt_leaves_out_the_creature_that_killed_the_bot_test() -> Nil {
  use <- owned_test.run(60_000)
  // The near unit's creature kills the bot. The next hunt presses the far one.
  let #(run, pressed_from, stood, told) =
    deadly_hunt_run(
      prey: [first_killer, 11_070],
      units: [
        #(near_unit, first_killer, 4600.65),
        #(far_unit, 11_070, 4500.0),
      ],
      ends: [FellTo(near_unit), Slew(far_unit)],
      kills: 1,
    )
  let assert Played(played) = run.ended as string.inspect(run.ended)
  assert played.stopped == None
  assert list.map(pressed_from, fn(x) { x <. 4550.0 }) == [False, True]
    as string.inspect(pressed_from)
  assert told == [left_out_as_killer(first_killer)]
  assert list.length(choices_sent(run:)) == 1 as "the bot comes back"
  assert list.map(stood, fn(standing) {
      #(standing.kills_in_leg, standing.hunt_over)
    })
    == [#(0, None), #(0, None), #(1, None)]
}

pub fn a_death_that_leaves_out_a_creature_does_not_count_toward_the_limit_test() -> Nil {
  use <- owned_test.run(60_000)
  // Three deaths to three creatures, the second heard after the loot vacuum of a kill: the
  // hunt goes on and kills the fourth creature's other unit. The units stand 200 metres
  // apart, so the nearest the bot wakes beside is the one it fights next.
  let #(run, _, stood, told) =
    deadly_hunt_run(
      prey: [first_killer, second_killer, 11_070, battle_beast],
      units: [
        #(0x2400, first_killer, 4600.65),
        #(0x2401, second_killer, 3800.0),
        #(0x2402, 11_070, 4200.0),
        #(0x2403, battle_beast, 4400.0),
        #(0x2404, battle_beast, 4000.0),
      ],
      ends: [
        FellTo(0x2400),
        SlewThenFell(slain: 0x2403, to: 0x2401),
        FellTo(0x2402),
        Slew(0x2404),
      ],
      kills: 2,
    )
  let assert Played(played) = run.ended as string.inspect(run.ended)
  assert played.stopped == None
  assert told
    == list.map([first_killer, second_killer, 11_070], left_out_as_killer)
  assert list.length(choices_sent(run:)) == 3 as "each death is answered"
  assert list.map(stood, fn(standing) {
      #(standing.kills_in_leg, standing.hunt_over)
    })
    == [#(0, None), #(0, None), #(1, None), #(1, None), #(2, None)]
}

pub fn a_hunt_death_with_no_striker_among_the_prey_counts_test() -> Nil {
  use <- owned_test.run(60_000)
  // A creature that is no prey of the hunt kills the bot three times: the hunt ends.
  let #(run, _, stood, told) =
    deadly_hunt_run(
      prey: [11_070],
      units: [
        #(near_unit, 11_070, 4600.65),
        #(far_unit, battle_beast, 4500.0),
      ],
      ends: [
        FellTo(far_unit),
        FellTo(far_unit),
        FellTo(far_unit),
        Slew(near_unit),
      ],
      kills: 1,
    )
  let assert Played(played) = run.ended as string.inspect(run.ended)
  assert played.stopped == None
  assert told == []
  assert list.length(choices_sent(run:)) == 3 as "each death is answered"
  assert list.map(stood, fn(standing) { standing.hunt_over })
    == [None, None, None, Some(bot_state.DiedTooOften)]
}

pub fn a_hunt_vacuums_the_money_after_each_kill_test() -> Nil {
  use <- owned_test.run(60_000)
  // Each press kills; the client takes the dropped money with 0x1ad, which has no body.
  let presses = process.new_subject()
  let beast = fn(unit_id) {
    tutorial_bot_support.standing_beside_the_player(
      unit_id:,
      creature_id: 11_070,
    )
  }
  let peer = tutorial_bot_support.scripted_peer(limit: socket_read.Open)
  pongs(peer:, presses: 2)
  let #(run, stood) =
    route_run(
      peer:,
      entry: ready_entry(beast(0x2400)),
      sources: wilds_sources([]),
      turn: fn(standing) {
        case standing.kills_in_leg < 2 {
          True -> bot_state.HuntOne([11_070])
          False -> bot_state.EndRoute
        }
      },
      watching: raw_socket(),
      answer: fn(sent) {
        case pressed_killer(sent) {
          True -> {
            let unit = 0x2400 + tutorial_bot_support.count(of: presses)
            process.send(presses, Nil)
            list.append(
              [
                go_of(cast_id: 90, units: [unit]),
                tutorial_bot_support.death(unit_id: unit, dead: 1),
              ],
              beast(unit + 1),
            )
          }
          False -> []
        }
      },
    )
  let assert Played(_) = run.ended as "the route ends in a played run"
  assert list.map(stood, fn(standing) { standing.kills_in_leg }) == [0, 1, 2]
  let order =
    list.filter_map(run.sent, fn(frame) {
      case frame.message_id {
        0x009A -> Ok("press")
        0x01AD -> Ok("vacuum")
        _ -> Error(Nil)
      }
    })
  assert order == ["press", "vacuum", "press", "vacuum"]
}

pub fn after_old_frames_are_dropped_the_bot_knows_its_unit_loadout_health_and_next_world_test() -> Nil {
  use <- owned_test.run(60_000)
  // The first kill leaves the bot at 1 health and level 4; the bot drops the frames of that
  // step. At the second it still knows its health (it rests), its abilities (it plans them
  // again for the level and presses) and which worlds it entered: the 0xAD that follows the
  // second kill is one it has not entered, so it answers that world's control grant.
  let own = exile_unit()
  let presses = process.new_subject()
  let turns = process.new_subject()
  let waited = process.new_subject()
  let healed = process.new_subject()
  let beast = fn(unit_id) {
    tutorial_bot_support.standing_beside_the_player(
      unit_id:,
      creature_id: 11_070,
    )
  }
  let health = fn(health) {
    message_support.encoded_frame(
      player_health.message_id,
      player_health.encode(PlayerHealth(unit_id: own, health:, reason_mask: 0)),
    )
  }
  let entry = ready_entry(beast(0x2400))
  let most = most_health(entry:)
  let assert Ok(player) =
    list.find(entry, fn(frame) { frame.message_id == 0x0262 })
    as "the entry holds the player"
  let peer = tutorial_bot_support.scripted_peer(limit: socket_read.Open)
  pongs(peer:, presses: 2)
  let #(run, stood) =
    route_run(
      peer:,
      entry:,
      sources: wilds_sources([]),
      turn: fn(_) {
        let taken = tutorial_bot_support.count(of: turns)
        process.send(turns, Nil)
        case taken < 2 {
          True -> bot_state.HuntOne([11_070])
          False -> bot_state.EndRoute
        }
      },
      watching: Watching(..raw_socket(), passing: fn(ms) {
        case ms {
          1000 -> process.send(waited, Nil)
          _ -> Nil
        }
      }),
      answer: fn(sent) {
        case pressed_killer(sent), tutorial_bot_support.count(of: presses) {
          True, 0 -> {
            process.send(presses, Nil)
            list.append(
              [
                go_of(cast_id: 90, units: [0x2400]),
                tutorial_bot_support.death(unit_id: 0x2400, dead: 1),
                health(1),
                quest_plan_support.level_told(unit: own, level: 4),
              ],
              beast(0x2401),
            )
          }
          True, _ -> {
            process.send(presses, Nil)
            list.flatten([
              [
                go_of(cast_id: 91, units: [0x2401]),
                tutorial_bot_support.death(unit_id: 0x2401, dead: 1),
                quest_plan_support.entered_world(),
                player,
                control(unit_id: own, echo_value: 9),
              ],
              list.map(chat_channel.joined(), chat.joined_frame),
            ])
          }
          False, 1 ->
            case
              tutorial_bot_support.count(of: waited),
              tutorial_bot_support.count(of: healed)
            {
              0, _ -> []
              _, 0 -> {
                process.send(healed, Nil)
                [health(most)]
              }
              _, _ -> []
            }
          False, _ -> []
        }
      },
    )
  let assert Played(played) = run.ended as "the route ends in a played run"
  assert played.stopped == None
  assert list.contains(run.advances, 1000) as "it rested on the health it held"
  assert list.length(sent_of(run:, id: 0x009A)) == 2
    as "it pressed again with the loadout it held"
  assert list.contains(echoes_of(run:), 9)
    as "the new world's control grant is answered"
  let assert Ok(last) = list.last(stood) as "there were turns"
  assert last.world == 870 && last.level == 4
}

pub fn a_set_aside_quest_is_abandoned_test() -> Nil {
  use <- owned_test.run(60_000)
  // 3480 is accepted, and no unit of its creature stands: it is set aside, and abandoned so
  // that the client's log of 40 does not fill with it.
  let #(run, _) =
    route_run(
      peer: tutorial_bot_support.scripted_peer(limit: socket_read.Open),
      entry: ready_entry(tutorial_bot_support.standing_beside_the_player(
        unit_id: 0x2300,
        creature_id: 11_061,
      )),
      sources: wilds_sources([11_061, 11_063, 11_070]),
      turn: quests_only,
      watching: unwatched(),
      answer: fn(sent) {
        case accepts(sent:) {
          True -> [quest_plan_support.told(quest: 3480, state: 1)]
          False -> []
        }
      },
    )
  let assert Played(played) = run.ended as "the route ends in a played run"
  assert list.map(played.aside, fn(aside) { aside.quest_id }) == [3480]
  assert abandoned(run:) == [3480]
}

pub fn the_reward_items_of_a_turn_in_are_deleted_test() -> Nil {
  use <- owned_test.run(60_000)
  // 10528 stands achieved beside its receiver (53532). The turn-in's answer adds an item to
  // the bag (0x111, location 1), which the bot deletes so that its bags do not fill; the
  // abilities of the entry (location 4) stay. The item (Item2 30459, hands of power level 3)
  // is no better than the hands worn (13523, 15), so the bot has no reason to keep it.
  let #(run, _) =
    route_run(
      peer: tutorial_bot_support.scripted_peer(limit: socket_read.Open),
      entry: ready_entry([
        loadout_support.worn(index: 5, id: 13_523),
        quest_plan_support.told(quest: 10_528, state: 2),
        ..tutorial_bot_support.standing_beside_the_player(
          unit_id: 0x2200,
          creature_id: 53_532,
        )
      ]),
      sources: wilds_sources([]),
      turn: quests_only,
      watching: unwatched(),
      answer: fn(sent) {
        case
          list.any(sent, fn(frame) {
            frame.message_id == quest_turn_in.message_id
          })
        {
          True -> [
            loadout_support.added(item: loadout_support.item(
              location: 1,
              index: 3,
              id: 30_459,
            )),
            quest_plan_support.told(quest: 10_528, state: 3),
          ]
          False -> []
        }
      },
    )
  let assert Played(_) = run.ended as "the route ends in a played run"
  let deleted =
    list.filter_map(sent_of(run:, id: item_delete.message_id), fn(frame) {
      item_delete.decode(frame.body)
      |> result.map(fn(message) { message.place })
      |> result.replace_error(Nil)
    })
  assert deleted == [ItemPlace(location: 1, bag_index: 3)]
}

pub fn full_health_follows_the_servers_property_update_test() -> Nil {
  use <- owned_test.run(60_000)
  // The server doubles the unit's maximum health (0x93a, property 7) and then tells the old
  // maximum as its health: on a route the bot is at half and rests before the fight.
  let own = exile_unit()
  let turns = process.new_subject()
  let waited = process.new_subject()
  let healed = process.new_subject()
  let rests_before = process.new_subject()
  let most = most_health(entry: ready_entry([]))
  let doubled = float32.to_bits(int.to_float(most * 2))
  let health = fn(health) {
    message_support.encoded_frame(
      player_health.message_id,
      player_health.encode(PlayerHealth(unit_id: own, health:, reason_mask: 0)),
    )
  }
  let entry =
    ready_entry([
      message_support.encoded_frame(
        unit_properties_changed.message_id,
        unit_properties_changed.encode(
          UnitPropertiesChanged(unit_id: own, properties: [
            UnitProperty(property_id: 7, base: doubled, value: doubled),
          ]),
        ),
      ),
      health(most),
      ..tutorial_bot_support.standing_beside_the_player(
        unit_id: 0x2400,
        creature_id: 11_070,
      )
    ])
  let peer = tutorial_bot_support.scripted_peer(limit: socket_read.Open)
  pongs(peer:, presses: 1)
  let #(run, _) =
    route_run(
      peer:,
      entry:,
      sources: wilds_sources([]),
      turn: fn(_) {
        let taken = tutorial_bot_support.count(of: turns)
        process.send(turns, Nil)
        case taken < 1 {
          True -> bot_state.HuntOne([11_070])
          False -> bot_state.EndRoute
        }
      },
      watching: Watching(..raw_socket(), passing: fn(ms) {
        case ms {
          1000 -> process.send(waited, Nil)
          _ -> Nil
        }
      }),
      answer: fn(sent) {
        case
          pressed_killer(sent),
          tutorial_bot_support.count(of: waited),
          tutorial_bot_support.count(of: healed)
        {
          True, rests, _ -> {
            process.send(rests_before, rests)
            [
              go_of(cast_id: 90, units: [0x2400]),
              tutorial_bot_support.death(unit_id: 0x2400, dead: 1),
            ]
          }
          False, rests, 0 if rests > 0 -> {
            process.send(healed, Nil)
            [health(most * 2)]
          }
          False, _, _ -> []
        }
      },
    )
  let assert Played(played) = run.ended as "the route ends in a played run"
  assert played.stopped == None
  assert list.contains(run.advances, 1000)
    as "the bot rests: one wait of 1000 ms beside the press's own wait"
  let assert [first, ..] = tutorial_bot_support.recorded(in: rests_before)
    as "the creature was pressed"
  assert first >= 1 as "the rest came before the press"
}

pub fn after_an_objective_talk_the_same_person_still_takes_the_turn_in_test() -> Nil {
  use <- owned_test.run(60_000)
  // Quest2 9030: slot 0 is a talk to Creature2 32296, which also receives the quest. The unit
  // is used up for the objective, and is still the one the quest is turned in to.
  let credited = fn(slot) {
    quest_plan_support.credited(
      quest: 9030,
      slot:,
      progress: quest_plan_support.done_progress(quest: 9030, slot:),
    )
  }
  let #(run, _) =
    route_run(
      peer: tutorial_bot_support.scripted_peer(limit: socket_read.Open),
      entry: ready_entry([
        quest_plan_support.told(quest: 9030, state: 1),
        credited(1),
        credited(2),
        ..tutorial_bot_support.standing_beside_the_player(
          unit_id: 0x2500,
          creature_id: 32_296,
        )
      ]),
      sources: wilds_sources([32_296]),
      turn: quests_only,
      watching: unwatched(),
      answer: fn(sent) {
        let sent_ids = list.map(sent, fn(frame) { frame.message_id })
        case
          list.contains(sent_ids, quest_turn_in.message_id),
          list.contains(sent_ids, interaction_request.message_id)
        {
          True, _ -> [quest_plan_support.told(quest: 9030, state: 3)]
          False, True -> [
            credited(0),
            quest_plan_support.told(quest: 9030, state: 2),
          ]
          False, False -> []
        }
      },
    )
  let assert Played(played) = run.ended as "the route ends in a played run"
  assert played.stopped == None && played.aside == []
  assert list.length(sent_of(run:, id: quest_turn_in.message_id)) == 1
    as "the quest is turned in"
}

/// The credits a ride is paid from.
fn rich() -> Frame {
  message_support.encoded_frame(
    currency_changed.message_id,
    currency_changed.encode(CurrencyChanged(
      kind: 0,
      total: 1_000_000,
      field_3: 0,
      field_4: 0,
    )),
  )
}

/// A route that rides to TaxiNode 38 (Algoroc, World 51) and ends once there.
fn riding(standing: bot_state.Standing) -> bot_state.Turn {
  case standing.leg {
    0 ->
      bot_state.RideTo(
        node_id: 38,
        onward: bot_state.Onward(
          leg: bot_state.NewLeg,
          zone: 13,
          sources: wilds_sources([]),
          spawns: None,
          places: dict.new(),
        ),
      )
    _ -> bot_state.EndRoute
  }
}

/// The client cast ids of the rides the client asked for.
fn rides(sent: List(Frame)) -> List(Int) {
  list.filter_map(sent, fn(frame) {
    case rapid_transport_request.decode(frame.body) {
      Ok(request) if frame.message_id == 0x0141 -> Ok(request.client_cast_id)
      _ -> Error(Nil)
    }
  })
}

pub fn a_refused_ride_stops_the_route_without_waiting_test() -> Nil {
  use <- owned_test.run(60_000)
  let #(run, _) =
    route_run(
      peer: tutorial_bot_support.scripted_peer(limit: socket_read.Open),
      entry: ready_entry([rich()]),
      sources: wilds_sources([]),
      turn: riding,
      watching: raw_socket(),
      answer: fn(sent) {
        case rides(sent) {
          [client_cast_id, ..] -> [
            message_support.encoded_frame(
              0x07FC,
              spell_cast_refused.encode(SpellCastRefused(
                client_cast_id:,
                spell4_id: 82_922,
                result: cast_result.from_value(330),
              )),
            ),
          ]
          [] -> []
        }
      },
    )
  let assert Played(played) = run.ended as "a refusal is a stop"
  let assert Some(stops.RideRefused(node_id: 38, why:)) = played.stopped
    as string.inspect(played.stopped)
  assert string.contains(why, "330")
  assert list.length(rides(run.sent)) == 1 as "no second request"
  assert !list.contains(run.advances, 5000) as "no cast is waited for"
}

pub fn a_ride_is_asked_once_the_last_press_no_longer_holds_it_test() -> Nil {
  use <- owned_test.run(60_000)
  // The transport is a cast, which the global cooldown of the last press refuses (0x7fc,
  // result 14). A route rides straight after a kill, so the peer refuses with 14 until the
  // clock has moved the killer's wait, and with 330 from then on.
  let assert Ok(plan) =
    fight_plan.plan(
      bag: tutorial_bot_support.medic_bag,
      rows: tutorial_bot_support.fight_rows(),
    )
    as "the Medic's bag plans"
  let #(clock, move) = held(0)
  let #(run, _) =
    route_run(
      peer: tutorial_bot_support.scripted_peer(limit: socket_read.Open),
      entry: ready_entry([rich()]),
      sources: wilds_sources([]),
      turn: riding,
      watching: Watching(..raw_socket(), passing: fn(ms) {
        move(fn(at) { at + ms })
      }),
      answer: fn(sent) {
        case rides(sent) {
          [client_cast_id, ..] -> [
            message_support.encoded_frame(
              0x07FC,
              spell_cast_refused.encode(SpellCastRefused(
                client_cast_id:,
                spell4_id: 82_922,
                result: cast_result.from_value(
                  case clock() >= plan.killer.wait_ms {
                    True -> 330
                    False -> 14
                  },
                ),
              )),
            ),
          ]
          [] -> []
        }
      },
    )
  let assert Played(played) = run.ended as "a refusal is a stop"
  let assert Some(stops.RideRefused(node_id: 38, why:)) = played.stopped
    as string.inspect(played.stopped)
  assert string.contains(why, "330") as why
}

pub fn an_interrupted_ride_cast_is_tried_once_more_test() -> Nil {
  use <- owned_test.run(60_000)
  // The first cast is interrupted (0x7f9). The second goes off (0x7f4) and the server moves
  // the bot: the route is in the next zone, having asked twice.
  let own = exile_unit()
  let asked = process.new_subject()
  let entry = ready_entry([rich()])
  let assert Ok(player) =
    list.find(entry, fn(frame) { frame.message_id == 0x0262 })
    as "the entry holds the player"
  let peer = tutorial_bot_support.scripted_peer(limit: socket_read.Open)
  let confirmed = fn(client_cast_id, cast_id) {
    cast_frame.confirmed_frame(
      client_cast_id:,
      start: tutorial_bot_support.started(
        cast_id:,
        spell4_id: 82_922,
        root: 82_922,
        caster: own,
      ),
    )
  }
  let #(run, stood) =
    route_run(
      peer:,
      entry:,
      sources: wilds_sources([]),
      turn: riding,
      watching: raw_socket(),
      answer: fn(sent) {
        case rides(sent) {
          [client_cast_id, ..] -> {
            let before = tutorial_bot_support.count(of: asked)
            process.send(asked, Nil)
            case before {
              0 -> [
                confirmed(client_cast_id, 70),
                cast_frame.interrupted_frame(cast_id: 70, unit_id: own),
                cast_frame.finished_frame(cast_id: 70),
              ]
              _ -> {
                tutorial_bot_support.write_frames(
                  peer:,
                  frames: list.flatten([
                    [
                      go_of(cast_id: 71, units: [own]),
                      cast_frame.finished_frame(cast_id: 71),
                      quest_plan_support.entered_world(),
                      player,
                      control(unit_id: own, echo_value: 9),
                    ],
                    list.map(chat_channel.joined(), chat.joined_frame),
                  ]),
                )
                [confirmed(client_cast_id, 71)]
              }
            }
          }
          [] -> []
        }
      },
    )
  let assert Played(played) = run.ended as "the route ends in a played run"
  assert played.stopped == None
  assert list.length(list.unique(rides(run.sent))) == 2
    as "asked twice, each with its own cast id"
  assert list.map(stood, fn(standing) { standing.leg }) == [0, 1]
}

// Used units, walking units, and the presses of goals with no unit.

/// A route over quest `quest`, held as `held` tells it, with these units beside the player and
/// spawned, whose used-again objectives are `reused`: the plan's quests until it has none.
fn goal_route(
  quest quest: Int,
  held held: List(Frame),
  units units: List(#(Int, Int)),
  reused reused: List(Int),
  answer answer: fn(List(Frame)) -> List(Frame),
) -> PeerRun {
  let beside =
    list.flat_map(units, fn(unit) {
      tutorial_bot_support.standing_beside_the_player(
        unit_id: unit.0,
        creature_id: unit.1,
      )
    })
  let sources = wilds_sources(list.map(units, fn(unit) { unit.1 }))
  let #(run, _) =
    route_run(
      peer: tutorial_bot_support.scripted_peer(limit: socket_read.Open),
      entry: ready_entry(
        list.flatten([
          [quest_plan_support.told(quest:, state: 1)],
          beside,
          held,
        ]),
      ),
      sources: quest_plan.Sources(..sources, reused: set.from_list(reused)),
      turn: quests_only,
      watching: unwatched(),
      answer:,
    )
  run
}

pub fn a_unit_talked_to_for_one_goal_is_still_used_for_the_next_goal_test() -> Nil {
  use <- owned_test.run(60_000)
  // Quest2 4784: slot 1 (type 3) talks to Creature2 17215 and slot 2 (type 5) uses it, by
  // its activate spell 1817. Slot 0 is told done.
  let run =
    goal_route(
      quest: 4784,
      held: [quest_plan_support.credited(quest: 4784, slot: 0, progress: 1)],
      units: [#(0x2500, 17_215)],
      reused: [],
      answer: fn(sent) {
        let talked =
          list.any(sent, fn(frame) {
            frame.message_id == interaction_request.message_id
          })
        case presses_at(sent:, unit: 0x2500), talked {
          [client_cast_id, ..], _ -> [
            tutorial_bot_support.confirmed_press(
              client_cast_id:,
              spell4_id: 1817,
            ),
            quest_plan_support.credited(quest: 4784, slot: 2, progress: 1),
            quest_plan_support.told(quest: 4784, state: 3),
          ]
          [], True -> [
            quest_plan_support.credited(quest: 4784, slot: 1, progress: 1),
          ]
          [], False -> []
        }
      },
    )
  let assert Played(played) = run.ended as string.inspect(run.ended)
  assert played.aside == [] as string.inspect(played.aside)
  assert list.length(presses_at(sent: run.sent, unit: 0x2500)) == 1
    as "the unit talked to is pressed for the next slot"
}

/// A route over quest 8986's slot 0 (QuestObjective 16186: type 12, five uses of Creature2
/// 51673, activate spell 42386) with one unit, whose presses the peer credits one by one up
/// to two, then completes the quest.
fn one_unit_of_8986(reused reused: List(Int)) -> PeerRun {
  let pressed = process.new_subject()
  goal_route(
    quest: 8986,
    held: [],
    units: [#(0x2700, 51_673)],
    reused:,
    answer: fn(sent) {
      case presses_at(sent:, unit: 0x2700) {
        [client_cast_id, ..] -> {
          process.send(pressed, Nil)
          let presses = tutorial_bot_support.count(of: pressed)
          list.append(
            [
              tutorial_bot_support.confirmed_press(
                client_cast_id:,
                spell4_id: 42_386,
              ),
              quest_plan_support.credited(
                quest: 8986,
                slot: 0,
                progress: presses,
              ),
            ],
            case presses {
              2 -> [quest_plan_support.told(quest: 8986, state: 3)]
              _ -> []
            },
          )
        }
        [] -> []
      }
    },
  )
}

pub fn a_unit_the_server_counts_again_is_pressed_again_test() -> Nil {
  use <- owned_test.run(60_000)
  // The server counts a unit of 16186 again, since the world holds fewer units than its
  // count (`objective_units.reused`).
  let run = one_unit_of_8986(reused: [16_186])
  let assert Played(played) = run.ended as string.inspect(run.ended)
  assert played.aside == [] as string.inspect(played.aside)
  assert list.length(presses_at(sent: run.sent, unit: 0x2700)) == 2
    as "the one unit is pressed again"
}

pub fn a_unit_the_server_counts_once_is_not_pressed_twice_for_one_goal_test() -> Nil {
  use <- owned_test.run(60_000)
  // A unit counts once for an objective (`objective.advance`): a second use or press of it
  // would be counted for nothing. The press of 8986 with its objective not reused, then the
  // use (0xB3) of Creature2 19308 for quest 4982's slot 0 (type 5, three of them).
  let pressed = one_unit_of_8986(reused: [])
  let assert Played(played) = pressed.ended as string.inspect(pressed.ended)
  assert list.length(presses_at(sent: pressed.sent, unit: 0x2700)) == 1
    as "pressed once"
  assert list.map(played.aside, fn(aside) { #(aside.quest_id, aside.kind) })
    == [#(8986, aside_kind.NoUnitStands)]
  let run =
    goal_route(
      quest: 4982,
      held: [],
      units: [#(0x2600, 19_308)],
      reused: [],
      answer: fn(sent) {
        case sent_uses(sent:) {
          [] -> []
          _ -> [
            quest_plan_support.credited(quest: 4982, slot: 0, progress: 1),
          ]
        }
      },
    )
  assert sent_uses(sent: run.sent) == [0x2600] as "used once"
}

pub fn a_unit_the_bot_used_up_is_waited_for_one_respawn_test() -> Nil {
  use <- owned_test.run(60_000)
  // Quest2 4784: slot 1 talks to Creature2 17215 and slot 2 uses it. Here the server removes
  // the unit after the talk and brings it back a respawn later, as it does the Eldan Terminal
  // (Creature2 26135) that quests 5857 and 5868 both use: the bot, which used the unit
  // itself, waits one respawn (60 000 ms) and looks again, as it does for a hunted creature.
  let waited = process.new_subject()
  let gone = process.new_subject()
  let back = process.new_subject()
  let unit = tutorial_bot_support.standing_beside_the_player(0x2500, 17_215)
  let #(run, _) =
    route_run(
      peer: tutorial_bot_support.scripted_peer(limit: socket_read.Open),
      entry: ready_entry(
        list.flatten([
          [quest_plan_support.told(quest: 4784, state: 1)],
          unit,
          [quest_plan_support.credited(quest: 4784, slot: 0, progress: 1)],
        ]),
      ),
      sources: wilds_sources([17_215]),
      turn: quests_only,
      watching: Watching(
        ..unwatched(),
        places: dict.from_list([#(17_215, [#(4600.65, -7.571, 494.996)])]),
        passing: fn(ms) {
          case ms == 60_000 {
            True -> process.send(waited, Nil)
            False -> Nil
          }
        },
      ),
      answer: fn(sent) {
        let talked =
          list.any(sent, fn(frame) {
            frame.message_id == interaction_request.message_id
          })
        let removed = case talked {
          True -> {
            process.send(gone, Nil)
            [
              quest_plan_support.credited(quest: 4784, slot: 1, progress: 1),
              tutorial_bot_support.destroyed(unit_id: 0x2500),
            ]
          }
          False -> []
        }
        let returned = case
          tutorial_bot_support.count(of: waited) > 0
          && tutorial_bot_support.count(of: back) == 0
        {
          True -> {
            process.send(back, Nil)
            unit
          }
          False -> []
        }
        let used = case presses_at(sent:, unit: 0x2500) {
          [client_cast_id, ..] -> [
            tutorial_bot_support.confirmed_press(
              client_cast_id:,
              spell4_id: 1817,
            ),
            quest_plan_support.credited(quest: 4784, slot: 2, progress: 1),
            quest_plan_support.told(quest: 4784, state: 3),
          ]
          [] -> []
        }
        list.flatten([removed, returned, used])
      },
    )
  let assert Played(played) = run.ended as string.inspect(run.ended)
  assert played.aside == [] as string.inspect(played.aside)
  assert tutorial_bot_support.count(of: gone) == 1
    as "the unit was talked to and removed"
  assert list.filter(run.advances, fn(ms) { ms == 60_000 }) == [60_000]
    as "one respawn's wait"
  assert list.length(presses_at(sent: run.sent, unit: 0x2500)) == 1
    as "the unit that came back is used"
}

pub fn a_hunt_of_a_creature_the_bot_used_waits_one_respawn_test() -> Nil {
  use <- owned_test.run(60_000)
  // Quest2 4784 talks to Creature2 17215 and uses it. The server removes the unit after the
  // use and never brings it back, so the hunt of the same creature finds none: the bot waits
  // one respawn for it, not one in each of the hunt's looks.
  let #(run, _) =
    route_run(
      peer: tutorial_bot_support.scripted_peer(limit: socket_read.Open),
      entry: ready_entry(
        list.flatten([
          [quest_plan_support.told(quest: 4784, state: 1)],
          tutorial_bot_support.standing_beside_the_player(0x2500, 17_215),
          [quest_plan_support.credited(quest: 4784, slot: 0, progress: 1)],
        ]),
      ),
      sources: wilds_sources([17_215]),
      turn: fn(standing) {
        case standing.has_quest, standing.hunt_over {
          True, _ -> bot_state.PlayQuest
          False, None -> bot_state.HuntOne([17_215])
          False, Some(_) -> bot_state.EndRoute
        }
      },
      watching: unwatched(),
      answer: fn(sent) {
        let talked =
          list.any(sent, fn(frame) {
            frame.message_id == interaction_request.message_id
          })
        let talk = case talked {
          True -> [
            quest_plan_support.credited(quest: 4784, slot: 1, progress: 1),
          ]
          False -> []
        }
        let used = case presses_at(sent:, unit: 0x2500) {
          [client_cast_id, ..] -> [
            tutorial_bot_support.confirmed_press(
              client_cast_id:,
              spell4_id: 1817,
            ),
            quest_plan_support.credited(quest: 4784, slot: 2, progress: 1),
            quest_plan_support.told(quest: 4784, state: 3),
            tutorial_bot_support.destroyed(unit_id: 0x2500),
          ]
          [] -> []
        }
        list.append(talk, used)
      },
    )
  let assert Played(_) = run.ended as string.inspect(run.ended)
  assert list.filter(run.advances, fn(ms) { ms == 60_000 }) == [60_000]
    as "one respawn's wait"
}

pub fn a_unit_used_in_the_world_left_is_not_waited_for_in_the_new_one_test() -> Nil {
  use <- owned_test.run(60_000)
  // The bot presses Northern Wilds' exit (unit 0x2400) and is moved to another world, where
  // unit ids start again: 0x2400 is there a unit of Creature2 17215, which is removed. The
  // talk of 4784 to that creature finds none, and the bot used none of them in this world.
  let peer = tutorial_bot_support.scripted_peer(limit: socket_read.Open)
  let #(run, _) =
    route_run_moved(
      peer:,
      entry: ready_entry(
        list.append(
          tutorial_bot_support.standing_beside_the_player(
            unit_id: 0x2400,
            creature_id: wilds_exit,
          ),
          [quest_plan_support.told(quest: 3963, state: 1)],
        ),
      ),
      sources: wilds_sources([wilds_exit]),
      turn: quests_only,
      moved: fn(world_id, _) {
        case world_id == 870 {
          True ->
            Some(bot_state.Onward(
              leg: bot_state.NewLeg,
              zone: 35,
              sources: wilds_sources([]),
              spawns: None,
              places: dict.new(),
            ))
          False -> None
        }
      },
      watching: unwatched(),
      answer: fn(sent) {
        let pressed = list.any(sent, fn(frame) { frame.message_id == 0x0097 })
        case pressed, yeses_in(sent) {
          True, _ -> [
            tutorial_bot_support.confirmed_press(
              client_cast_id: 1,
              spell4_id: wilds_exit_spell4,
            ),
          ]
          False, 1 -> {
            tutorial_bot_support.write_frames(
              peer:,
              frames: list.flatten([
                moved_home(),
                tutorial_bot_support.standing_beside_the_player(0x2400, 17_215),
                [
                  tutorial_bot_support.destroyed(unit_id: 0x2400),
                  quest_plan_support.told(quest: 4784, state: 1),
                  quest_plan_support.credited(quest: 4784, slot: 0, progress: 1),
                ],
              ]),
            )
            [
              quest_plan_support.credited(quest: 3963, slot: 0, progress: 1),
              quest_plan_support.told(quest: 3963, state: 3),
            ]
          }
          False, _ -> []
        }
      },
    )
  let assert Played(played) = run.ended as string.inspect(run.ended)
  assert list.map(played.aside, fn(aside) { #(aside.quest_id, aside.kind) })
    == [#(4784, aside_kind.NoUnitStands)]
    as string.inspect(played.aside)
  assert list.filter(run.advances, fn(ms) { ms == 60_000 }) == []
    as "no respawn is waited for a unit the bot did not use here"
}

/// The units of the client's uses (0xB3) among these messages, in order.
fn sent_uses(sent sent: List(Frame)) -> List(Int) {
  list.map(
    bot_frames.decoded(
      sent,
      client_activate_unit.message_id,
      client_activate_unit.decode,
    ),
    fn(use_) { use_.unit_id },
  )
}

pub fn a_walking_unit_is_used_where_it_stands_now_test() -> Nil {
  use <- owned_test.run(60_000)
  // Creature2 19308 (quest 4982) walks: a bot that goes to where it was first seen uses it
  // out of the interaction range, which counts for nothing. The unit ran from x 4600.65 to
  // 4590, and the map's time is a minute past the start of its run.
  let run =
    goal_route(
      quest: 4982,
      held: [
        tutorial_bot_support.ran(
          unit_id: 0x2600,
          time: 0,
          from: 4600.65,
          to: 4590.0,
          speed: 1000.0,
        ),
        tutorial_bot_support.moving_at(
          unit_id: 0x2600,
          server_time: 60_000,
          commands: [],
        ),
      ],
      units: [#(0x2600, 19_308)],
      reused: [],
      answer: fn(sent) {
        case sent_uses(sent:) {
          [] -> []
          _ -> [quest_plan_support.told(quest: 4982, state: 3)]
        }
      },
    )
  assert sent_uses(sent: run.sent) == [0x2600]
  assert moved_to_x(sent: run.sent, x: 4591.0)
    as "the bot goes to where the unit stands now"
}

pub fn a_press_with_no_target_sends_target_0_and_the_bots_place_test() -> Nil {
  use <- owned_test.run(60_000)
  // Quest2 6805 slot 0 (type 11, Spell4 35424, no reward pane): the bot goes to the marker,
  // WorldLocation2 24672, and presses the button (0x9d) with target 0 from there.
  let peer = tutorial_bot_support.scripted_peer(limit: socket_read.Open)
  let run =
    held_quest_run(
      peer:,
      quest: 6805,
      entry: tutorial_bot_support.entry_with(
        quest_id: 6805,
        bag: tutorial_bot_support.medic_bag,
      ),
      watching: Watching(..unwatched(), until: fn(log) {
        quest_plan.progress_of(log:, quest_id: 6805, slot: 0) >= 1
      }),
      answer: fn(sent) {
        case tool_presses_in(sent:) {
          [client_cast_id, ..] -> {
            tutorial_bot_support.write_frames(peer:, frames: [
              quest_plan_support.credited(quest: 6805, slot: 0, progress: 1),
            ])
            [
              tutorial_bot_support.confirmed_press(
                client_cast_id:,
                spell4_id: 35_424,
              ),
            ]
          }
          [] -> []
        }
      },
    )
  let assert Played(played) = run.ended as string.inspect(run.ended)
  assert played.stopped == None
  let assert [press] = sent_of(run:, id: cast_objective_ability.message_id)
    as "one press"
  let assert Ok(press) = cast_objective_ability.decode(press.body)
  assert press.spell4_id == 35_424
  assert press.target_unit_id == 0 as "no target"
  let marker = quest_plan_support.place_of(location_id: 24_672)
  assert [press.position_x, press.position_y, press.position_z]
    == list.map(
      [
        start_place.x(marker),
        start_place.y(marker),
        start_place.z(marker),
      ],
      float32.to_bits,
    )
    as "from the bot's place"
  assert moved_to_x(sent: run.sent, x: start_place.x(marker))
    as "after the move to the marker"
}

pub fn a_zone_visit_reports_the_zone_after_the_move_test() -> Nil {
  use <- owned_test.run(60_000)
  // Quest2 5312 slot 0 (type 17, WorldZone 122): the marker, WorldLocation2 49373, lies in
  // WorldZone 2548. The client reports the zone it enters with 0x63A.
  let peer = tutorial_bot_support.scripted_peer(limit: socket_read.Open)
  let run =
    run_over_peer_until(
      spawns: None,
      peer:,
      entry: tutorial_bot_support.entry_with(
        quest_id: 5312,
        bag: tutorial_bot_support.medic_bag,
      ),
      // The marker's world, which the bot must stand in to walk to it.
      sources: quest_plan_support.in_world(
        sources: quest_plan_support.sources(),
        world_id: 51,
      ),
      route_start: 5312,
      watching: Watching(..unwatched(), until: fn(log) {
        quest_plan.progress_of(log:, quest_id: 5312, slot: 0) >= 1
      }),
      answer: fn(sent) {
        case
          list.any(sent, fn(frame) {
            frame.message_id == world_zone_changed.message_id
          })
        {
          True -> [
            quest_plan_support.credited(quest: 5312, slot: 0, progress: 1),
          ]
          False -> []
        }
      },
    )
  let assert Played(played) = run.ended as string.inspect(run.ended)
  assert played.stopped == None
  let marker = quest_plan_support.place_of(location_id: 49_373)
  let after_the_move =
    list.drop_while(run.sent, fn(frame) {
      !moved_to_x(sent: [frame], x: start_place.x(marker))
    })
  let assert [report] =
    list.filter(after_the_move, fn(frame) {
      frame.message_id == world_zone_changed.message_id
    })
    as "one report of a zone after the move to the marker"
  let assert Ok(report) = world_zone_changed.decode(report.body)
  assert report.new_world_zone_id == 2548
}

pub fn after_a_zone_visit_the_next_move_reports_the_legs_zone_again_test() -> Nil {
  use <- owned_test.run(60_000)
  // The server settles a zone goal by the last zone the client reported (0x63A), so a bot
  // that walks on from the zone it visited (2548) reports its leg's zone (648) again: else a
  // later quest of the visited zone is done at its accept. The next goal is quest 8986's,
  // whose unit stands where the player started, far from the marker.
  let peer = tutorial_bot_support.scripted_peer(limit: socket_read.Open)
  let #(run, _) =
    route_run(
      peer:,
      entry: ready_entry(
        list.flatten([
          [quest_plan_support.told(quest: 5312, state: 1)],
          tutorial_bot_support.standing_beside_the_player(
            unit_id: 0x2700,
            creature_id: 51_673,
          ),
          [quest_plan_support.told(quest: 8986, state: 1)],
        ]),
      ),
      sources: quest_plan_support.in_world(
        sources: wilds_sources([51_673]),
        world_id: 51,
      ),
      turn: quests_only,
      watching: Watching(
        ..unwatched(),
        places: dict.from_list([#(51_673, [#(4600.65, -7.571, 494.996)])]),
      ),
      answer: fn(sent) {
        let reported =
          list.any(sent, fn(frame) {
            frame.message_id == world_zone_changed.message_id
          })
        case reported, presses_at(sent:, unit: 0x2700) {
          True, _ -> [
            quest_plan_support.credited(quest: 5312, slot: 0, progress: 1),
            quest_plan_support.told(quest: 5312, state: 3),
          ]
          False, [client_cast_id, ..] -> [
            tutorial_bot_support.confirmed_press(
              client_cast_id:,
              spell4_id: 42_386,
            ),
            quest_plan_support.told(quest: 8986, state: 3),
          ]
          False, [] -> []
        }
      },
    )
  let assert Played(played) = run.ended as string.inspect(run.ended)
  assert played.stopped == None
  let reports =
    list.filter_map(sent_of(run:, id: world_zone_changed.message_id), fn(frame) {
      world_zone_changed.decode(frame.body)
      |> result.map(fn(report) {
        #(report.old_world_zone_id, report.new_world_zone_id)
      })
      |> result.replace_error(Nil)
    })
  assert reports == [#(648, 2548), #(2548, 648)]
    as string.inspect(#(reports, played.aside))
}

pub fn the_bot_is_heard_after_a_teleporter_moved_it_test() -> Nil {
  use <- owned_test.run(60_000)
  // The server answers a step onto a teleporter with a 0x636 and drops the player's moves
  // until the 0x635 of its echo value (`unit/movement/movement_step`, `opcode.0x635`).
  // Quest2 8804 slot 0 is a ride from WorldLocation2 21761 into zone 2569; the next goal's
  // unit (quest 8986's) stands where the player started, so the bot moves again.
  let hillside = quest_plan_support.place_of(location_id: 21_761)
  let door =
    cave_pads.PlacePad(
      pad: hillside,
      landing: quest_plan_support.place_of(location_id: 21_763),
      side: None,
    )
  let onto_the_door = moved_to_x(sent: _, x: start_place.x(hillside))
  let reported = fn(sent) {
    list.any(sent, fn(frame: Frame) {
      frame.message_id == world_zone_changed.message_id
      && result.map(world_zone_changed.decode(frame.body), fn(report) {
        report.new_world_zone_id
      })
      == Ok(2569)
    })
  }
  // #(when the 0x636 is read, what of the bot's frames the peer writes it after)
  let rows = [
    #("with the move's answer", onto_the_door),
    #("only after the zone's report", reported),
  ]
  list.each(rows, fn(row) {
    let #(name, granted_after) = row
    let peer = tutorial_bot_support.scripted_peer(limit: socket_read.Open)
    let #(run, _) =
      route_run(
        peer:,
        entry: ready_entry(
          list.flatten([
            [quest_plan_support.told(quest: 8804, state: 1)],
            tutorial_bot_support.standing_beside_the_player(
              unit_id: 0x2700,
              creature_id: 51_673,
            ),
            [quest_plan_support.told(quest: 8986, state: 1)],
          ]),
        ),
        sources: quest_plan.Sources(
          ..quest_plan_support.in_world(
            sources: wilds_sources([51_673]),
            world_id: 990,
          ),
          teleporters: [door],
        ),
        turn: quests_only,
        watching: Watching(
          ..unwatched(),
          places: dict.from_list([#(51_673, [#(4600.65, -7.571, 494.996)])]),
        ),
        answer: fn(sent) {
          list.flatten([
            case granted_after(sent) {
              True -> [control(unit_id: 1, echo_value: 31)]
              False -> []
            },
            case reported(sent), presses_at(sent:, unit: 0x2700) {
              True, _ -> [
                quest_plan_support.credited(quest: 8804, slot: 0, progress: 1),
                quest_plan_support.told(quest: 8804, state: 3),
              ]
              False, [client_cast_id, ..] -> [
                tutorial_bot_support.confirmed_press(
                  client_cast_id:,
                  spell4_id: 42_386,
                ),
                quest_plan_support.told(quest: 8986, state: 3),
              ]
              False, [] -> []
            },
          ])
        },
      )
    let assert Played(played) = run.ended as string.inspect(run.ended)
    assert played.stopped == None as name
    let after_the_ride =
      list.drop_while(run.sent, fn(frame) { !onto_the_door([frame]) })
      |> list.drop(1)
    let #(before_the_next_move, next_move) =
      list.split_while(after_the_ride, fn(frame) { frame.message_id != 0x0637 })
    assert next_move != [] as name
    assert list.any(before_the_next_move, fn(frame) {
      frame.message_id == client_control_echoed.message_id
      && client_control_echoed.decode(frame.body)
      |> result.map(fn(echoed) { echoed.echo_value })
      == Ok(31)
    })
      as name
  })
}

pub fn the_bot_answers_the_teleporter_it_walks_onto_in_any_step_test() -> Nil {
  use <- owned_test.run(60_000)
  // WorldLocation2 40998 is the marker of quest 8598's place goal and a teleporter's pad: the
  // server drops the player's moves until the 0x635 (`unit/movement/movement_step`), which the
  // client sends for every 0x636 (`opcode.0x635`).
  // #(the walk, the quest it is for, the other quest's frames)
  let beside =
    tutorial_bot_support.standing_beside_the_player(
      unit_id: 0x2700,
      creature_id: 51_673,
    )
  let press_goal =
    list.append(beside, [quest_plan_support.told(quest: 8986, state: 1)])
  let rows = [
    #("a visit of a place goal", [
      quest_plan_support.told(quest: 3163, state: 1),
      ..press_goal
    ]),
    #("a walk to a unit", press_goal),
  ]
  list.each(rows, fn(row) {
    let #(name, told) = row
    let peer = tutorial_bot_support.scripted_peer(limit: socket_read.Open)
    let moved = list.any(_, fn(frame: Frame) { frame.message_id == 0x0637 })
    let #(run, _) =
      route_run(
        peer:,
        entry: ready_entry(told),
        sources: wilds_sources([51_673]),
        turn: quests_only,
        watching: Watching(
          ..unwatched(),
          places: dict.from_list([#(51_673, [#(4600.65, -7.571, 494.996)])]),
        ),
        answer: fn(sent) {
          list.flatten([
            case moved(sent) {
              True -> [
                control(unit_id: 1, echo_value: 31),
                quest_plan_support.credited(quest: 3163, slot: 0, progress: 1),
                quest_plan_support.told(quest: 3163, state: 3),
              ]
              False -> []
            },
            case presses_at(sent:, unit: 0x2700) {
              [client_cast_id, ..] -> [
                tutorial_bot_support.confirmed_press(
                  client_cast_id:,
                  spell4_id: 42_386,
                ),
                quest_plan_support.told(quest: 8986, state: 3),
              ]
              [] -> []
            },
          ])
        },
      )
    let after_the_walk =
      list.drop_while(run.sent, fn(frame) { !moved([frame]) })
      |> list.drop(1)
    let before_the_next_act =
      list.take_while(after_the_walk, fn(frame) {
        !moved([frame]) && presses_at(sent: [frame], unit: 0x2700) == []
      })
    assert list.any(before_the_next_act, fn(frame) {
      frame.message_id == client_control_echoed.message_id
      && client_control_echoed.decode(frame.body)
      |> result.map(fn(echoed) { echoed.echo_value })
      == Ok(31)
    })
      as { name <> ": " <> string.inspect(run.ended) }
  })
}

pub fn a_refused_press_on_a_creature_sets_its_quest_aside_on_a_route_test() -> Nil {
  use <- owned_test.run(60_000)
  // Quest2 8986 slot 0 (five uses of Creature2 51673, activate spell 42386): a refused press
  // ends the goal, as a refused button does, and not the route.
  let run =
    goal_route(
      quest: 8986,
      held: [],
      units: [#(0x2700, 51_673)],
      reused: [],
      answer: fn(sent) {
        case presses_at(sent:, unit: 0x2700) {
          [client_cast_id, ..] -> [
            tutorial_bot_support.refused_with(
              client_cast_id:,
              spell4_id: 42_386,
              result: 91,
            ),
          ]
          [] -> []
        }
      },
    )
  let assert Played(played) = run.ended as string.inspect(run.ended)
  assert played.stopped == None as string.inspect(played.stopped)
  assert list.map(played.aside, fn(aside) { #(aside.quest_id, aside.slot) })
    == [#(8986, Some(0))]
    as string.inspect(played.aside)
}

pub fn a_routes_press_refused_with_result_100_is_pressed_again_test() -> Nil {
  use <- owned_test.run(60_000)
  // Quest2 8986 slot 0: the press on Creature2 51673 is refused with result 100
  // (TargetIsNotUseable) and then with 91, which ends the goal.
  let refused = process.new_subject()
  let run =
    goal_route(
      quest: 8986,
      held: [],
      units: [#(0x2700, 51_673)],
      reused: [],
      answer: fn(sent) {
        case presses_at(sent:, unit: 0x2700) {
          [client_cast_id, ..] -> {
            let result = case tutorial_bot_support.count(of: refused) {
              0 -> 100
              _ -> 91
            }
            process.send(refused, Nil)
            [
              tutorial_bot_support.refused_with(
                client_cast_id:,
                spell4_id: 42_386,
                result:,
              ),
            ]
          }
          [] -> []
        }
      },
    )
  let assert Played(played) = run.ended as string.inspect(run.ended)
  assert played.stopped == None as string.inspect(played.stopped)
  assert tutorial_bot_support.count(of: refused) == 2
    as "the press refused with 100 is made again"
  assert list.map(played.aside, fn(aside) { #(aside.quest_id, aside.slot) })
    == [#(8986, Some(0))]
    as string.inspect(played.aside)
}

pub fn a_refused_button_press_ends_a_play_that_is_no_route_test() -> Nil {
  use <- owned_test.run(60_000)
  // Only a route sets a quest aside for a refused press: past the landing of the tutorial's
  // play, the refusal of quest 6805's button (Spell4 35424) is the play's stop, as it was.
  let run =
    run_past_the_landing_answering(
      watching: unwatched(),
      more: [quest_plan_support.told(quest: 6805, state: 1)],
      spawned: [],
      first: fn(_, sent) {
        case tool_presses_in(sent:) {
          [client_cast_id, ..] -> [
            tutorial_bot_support.refused_with(
              client_cast_id:,
              spell4_id: 35_424,
              result: 91,
            ),
          ]
          [] -> []
        }
      },
    )
  let assert Played(played) = run.ended as string.inspect(run.ended)
  let assert [client_cast_id] = tool_presses_in(sent: run.sent) as "one press"
  assert played.stopped
    == Some(stops.PressRefused(client_cast_id:, results: [91]))
    as string.inspect(#(played.stopped, played.aside))
}

pub fn a_refused_press_with_no_target_sets_its_quest_aside_test() -> Nil {
  use <- owned_test.run(60_000)
  // Quest2 6805 slot 0 (type 11, Spell4 35424, no reward pane). A spell that needs a target is
  // refused with result 91 (NoTarget): the quest is set aside and the route goes on.
  let run =
    goal_route(quest: 6805, held: [], units: [], reused: [], answer: fn(sent) {
      case tool_presses_in(sent:) {
        [client_cast_id, ..] -> [
          tutorial_bot_support.refused_with(
            client_cast_id:,
            spell4_id: 35_424,
            result: 91,
          ),
        ]
        [] -> []
      }
    })
  let assert Played(played) = run.ended as string.inspect(run.ended)
  assert played.stopped == None as string.inspect(played.stopped)
  assert list.map(played.aside, fn(aside) { #(aside.quest_id, aside.slot) })
    == [#(6805, Some(0))]
    as string.inspect(played.aside)
  assert list.length(tool_presses_in(sent: run.sent)) == 1
}

pub fn a_ride_cast_a_fight_interrupts_is_tried_again_once_the_fight_ends_test() -> Nil {
  use <- owned_test.run(60_000)
  // The first cast is interrupted (0x7f9) by a fight the player is still in (0x89a). The
  // fight ends once the bot has waited, and the second cast goes off (0x7f4).
  let own = exile_unit()
  let asked = process.new_subject()
  let rested = process.new_subject()
  let entry = ready_entry([rich()])
  let assert Ok(player) =
    list.find(entry, fn(frame) { frame.message_id == 0x0262 })
    as "the entry holds the player"
  let peer = tutorial_bot_support.scripted_peer(limit: socket_read.Open)
  let confirmed = fn(client_cast_id, cast_id) {
    cast_frame.confirmed_frame(
      client_cast_id:,
      start: tutorial_bot_support.started(
        cast_id:,
        spell4_id: 82_922,
        root: 82_922,
        caster: own,
      ),
    )
  }
  let #(run, stood) =
    route_run(
      peer:,
      entry:,
      sources: wilds_sources([]),
      turn: riding,
      watching: Watching(..raw_socket(), passing: fn(ms) {
        case ms, tutorial_bot_support.count(of: asked) {
          1000, 1 -> process.send(rested, Nil)
          _, _ -> Nil
        }
      }),
      answer: fn(sent) {
        case rides(sent), tutorial_bot_support.count(of: asked) {
          [client_cast_id, ..], 0 -> {
            process.send(asked, Nil)
            [
              confirmed(client_cast_id, 70),
              combat(unit_id: own, in_combat: 1),
              cast_frame.interrupted_frame(cast_id: 70, unit_id: own),
              cast_frame.finished_frame(cast_id: 70),
            ]
          }
          [client_cast_id, ..], _ -> {
            process.send(asked, Nil)
            tutorial_bot_support.write_frames(
              peer:,
              frames: list.flatten([
                [
                  go_of(cast_id: 71, units: [own]),
                  cast_frame.finished_frame(cast_id: 71),
                  quest_plan_support.entered_world(),
                  player,
                  control(unit_id: own, echo_value: 9),
                ],
                list.map(chat_channel.joined(), chat.joined_frame),
              ]),
            )
            [confirmed(client_cast_id, 71)]
          }
          [], _ ->
            case tutorial_bot_support.count(of: rested) {
              0 -> []
              _ -> [combat(unit_id: own, in_combat: 0)]
            }
        }
      },
    )
  let assert Played(played) = run.ended as "the route ends in a played run"
  assert played.stopped == None
  assert list.length(list.unique(rides(run.sent))) == 2
    as "asked twice, each with its own cast id"
  assert list.map(stood, fn(standing) { standing.leg }) == [0, 1]
}

/// What a route goes on with in WorldZone 35, where every quest's giver is spawned.
fn onward_to_zone_35() -> bot_state.Onward {
  bot_state.Onward(
    leg: bot_state.NewLeg,
    zone: 35,
    sources: quest_plan_support.zone_sources_over(
      tables: fixture_tables.shared(),
      spawned: quest_plan_support.everyone_spawned(
        tables: fixture_tables.shared(),
      ),
    ),
    spawns: None,
    places: dict.new(),
  )
}

/// Northern Wilds' exit (Creature2 27196), whose use is quest 3963's objective 5201, and its
/// activate spell (Spell4Base 18613 opens the yes-or-no question).
const wilds_exit = 27_196

const wilds_exit_spell4 = 32_386

/// How many yeses (0x805 with result 1) the messages hold.
pub fn yeses_in(sent: List(Frame)) -> Int {
  list.count(sent, fn(frame) {
    case client_side_interaction_result.decode(frame.body) {
      Ok(answered) if frame.message_id == 0x0805 ->
        answered.result == interaction_result.Succeeded
      _ -> False
    }
  })
}

/// The WorldZone of each 0xF2 the client sent, in order.
pub fn zones_loaded(run: PeerRun) -> List(Int) {
  list.filter_map(sent_of(run:, id: terrain_loaded.message_id), fn(frame) {
    terrain_loaded.decode(frame.body)
    |> result.map(fn(loaded) { loaded.world_zone_id })
    |> result.replace_error(Nil)
  })
}

pub fn a_quest_press_at_an_exit_brings_the_route_to_the_landing_leg_test() -> Nil {
  use <- owned_test.run(60_000)
  // The yes counts the slot and starts the server's 0 ms timer, so the move (0xAD, the
  // player's own 0x262 and 0x636: opcode.0xad) is written to the socket behind the answer,
  // and a bot reads it only once its clock has moved.
  let peer = tutorial_bot_support.scripted_peer(limit: socket_read.Open)
  let #(run, stood) =
    route_run_moved(
      peer:,
      entry: ready_entry(
        list.append(
          tutorial_bot_support.standing_beside_the_player(
            unit_id: 0x2400,
            creature_id: wilds_exit,
          ),
          [quest_plan_support.told(quest: 3963, state: 1)],
        ),
      ),
      sources: wilds_sources([wilds_exit]),
      turn: fn(standing) {
        case standing.leg {
          0 -> quests_only(standing)
          _ -> bot_state.EndRoute
        }
      },
      moved: fn(world_id, _) {
        case world_id == 870 {
          True -> Some(onward_to_zone_35())
          False -> None
        }
      },
      watching: unwatched(),
      answer: fn(sent) {
        let pressed = list.any(sent, fn(frame) { frame.message_id == 0x0097 })
        case pressed, yeses_in(sent) {
          True, _ -> [
            tutorial_bot_support.confirmed_press(
              client_cast_id: 1,
              spell4_id: wilds_exit_spell4,
            ),
          ]
          False, 1 -> {
            tutorial_bot_support.write_frames(peer:, frames: moved_home())
            [
              quest_plan_support.credited(quest: 3963, slot: 0, progress: 1),
              quest_plan_support.told(quest: 3963, state: 2),
            ]
          }
          False, _ -> []
        }
      },
    )
  let assert Played(played) = run.ended as string.inspect(run.ended)
  assert played.stopped == None
  assert list.map(stood, fn(at) { #(at.leg, at.world) }) == [#(0, 0), #(1, 870)]
    as "the next turn is in the landing leg, in the world the yes moved the bot to"
  assert zones_loaded(run) == [648, 35]
    as "the landing zone's terrain is reported loaded"
  assert echoes_of(run:) == [5, 9] as "the new world's 0x636 is answered"
}

fn achievement_entry(id: Int, completed: Int) -> AchievementEntry {
  AchievementEntry(
    achievement_id: id,
    word_a: 1,
    word_b: 0,
    completed_filetime: completed,
  )
}

/// A route that presses the exit until the standing says it is tried, and ends; the turns
/// that pressed are bounded, so that a bot that never marks it tried ends too.
fn leaving_until_tried() -> fn(bot_state.Standing) -> bot_state.Turn {
  let pressed = process.new_subject()
  fn(standing: bot_state.Standing) {
    case standing.exit_tried, tutorial_bot_support.count(of: pressed) {
      False, turns if turns < 3 -> {
        process.send(pressed, Nil)
        bot_state.LeaveBy(creature: wilds_exit)
      }
      _, _ -> bot_state.EndRoute
    }
  }
}

pub fn an_exits_yes_that_moves_nobody_is_tried_once_test() -> Nil {
  use <- owned_test.run(60_000)
  // The server answers a yes with a step undone with no move (`zone_exit` `StepsUndone`), and
  // a press it refuses with a 0x7fc: the bot presses once and the fare's rows apply again. So
  // does an exit that does not stand, and a press the server never answers.
  let confirmed = [
    tutorial_bot_support.confirmed_press(
      client_cast_id: 1,
      spell4_id: wilds_exit_spell4,
    ),
  ]
  let refused = [
    message_support.encoded_frame(
      0x07FC,
      spell_cast_refused.encode(SpellCastRefused(
        client_cast_id: 1,
        spell4_id: wilds_exit_spell4,
        result: cast_result.from_value(5),
      )),
    ),
  ]
  // The play's list holds an achievement the character completed and one it has progress in
  // (a completion time of 0 is not complete, opcode.0xae); the update completes a third.
  let listed =
    message_support.encoded_frame(
      achievement_list.message_id,
      achievement_list.encode(
        AchievementList(entries: [
          achievement_entry(1296, 133_000_000_000_000_000),
          achievement_entry(1730, 0),
        ]),
      ),
    )
  let earned =
    message_support.encoded_frame(
      achievement_update.message_id,
      achievement_update.encode(
        AchievementUpdate(remove: 0, entries: [
          achievement_entry(1523, 133_000_000_000_000_001),
        ]),
      ),
    )
  let standing =
    tutorial_bot_support.standing_beside_the_player(
      unit_id: 0x2400,
      creature_id: wilds_exit,
    )
  use #(row, units, pressed, presses, yeses, after) <- list.each([
    #("a yes that moves nobody", standing, confirmed, 1, 1, [1296, 1523]),
    #("a refused press", standing, refused, 1, 0, [1296, 1523]),
    #("the exit does not stand", [], [], 0, 0, [1296]),
    #("a press nobody answers", standing, [], 1, 0, [1296, 1523]),
  ])
  let peer = tutorial_bot_support.scripted_peer(limit: socket_read.Open)
  let #(run, stood) =
    route_run(
      peer:,
      entry: ready_entry(list.append(units, [listed])),
      sources: wilds_sources([wilds_exit]),
      turn: leaving_until_tried(),
      watching: unwatched(),
      answer: fn(sent) {
        case list.any(sent, fn(frame) { frame.message_id == 0x0097 }) {
          True -> [earned, ..pressed]
          False -> []
        }
      },
    )
  let assert Played(played) = run.ended as string.inspect(run.ended)
  assert played.stopped == None as row
  assert list.length(sent_of(run:, id: 0x0097)) == presses
    as { row <> ": presses" }
  assert yeses_in(run.sent) == yeses as row
  assert list.map(stood, fn(at) {
      #(at.leg, at.exit_tried, set.to_list(at.achievements))
    })
    == [#(0, False, [1296]), #(0, True, after)]
    as { row <> ": the exit is tried, and the leg is the same" }
}

pub fn an_exit_a_quest_pressed_is_pressed_again_to_leave_test() -> Nil {
  use <- owned_test.run(60_000)
  // Quest 3963's press of the exit is answered with no move and no step, so the plan names it
  // again, finds its one unit used and sets the quest aside. The exit is still the way out:
  // the bot presses the same unit again to leave.
  let peer = tutorial_bot_support.scripted_peer(limit: socket_read.Open)
  let leaving = leaving_until_tried()
  let #(run, stood) =
    route_run(
      peer:,
      entry: ready_entry(
        list.append(
          tutorial_bot_support.standing_beside_the_player(
            unit_id: 0x2400,
            creature_id: wilds_exit,
          ),
          [quest_plan_support.told(quest: 3963, state: 1)],
        ),
      ),
      sources: wilds_sources([wilds_exit]),
      turn: fn(standing) {
        case standing.has_quest {
          True -> bot_state.PlayQuest
          False -> leaving(standing)
        }
      },
      watching: unwatched(),
      answer: fn(sent) {
        case presses_at(sent:, unit: 0x2400) {
          [client_cast_id, ..] -> [
            tutorial_bot_support.confirmed_press(
              client_cast_id:,
              spell4_id: wilds_exit_spell4,
            ),
          ]
          [] -> []
        }
      },
    )
  let assert Played(played) = run.ended as string.inspect(run.ended)
  assert played.stopped == None as string.inspect(played.stopped)
  assert list.length(presses_at(sent: run.sent, unit: 0x2400)) == 2
    as "the quest's press and the press to leave"
  assert list.map(played.aside, fn(aside) { aside.quest_id }) == [3963]
    as string.inspect(played.aside)
  assert list.last(list.map(stood, fn(at) { at.exit_tried })) == Ok(True)
}

pub fn a_death_at_an_exit_is_answered_and_the_third_leaves_it_tried_test() -> Nil {
  use <- owned_test.run(60_000)
  // The bot dies at each press of the exit. Each death is answered, as a hunt's is, and the
  // third leaves the exit tried, so that the fare's rows apply again.
  let own = exile_unit()
  let peer = tutorial_bot_support.scripted_peer(limit: socket_read.Open)
  let #(run, stood) =
    route_run(
      peer:,
      entry: ready_entry(tutorial_bot_support.standing_beside_the_player(
        unit_id: 0x2400,
        creature_id: wilds_exit,
      )),
      sources: wilds_sources([wilds_exit]),
      turn: leaving_until_tried(),
      watching: unwatched(),
      answer: fn(sent) {
        let chose =
          list.any(sent, fn(frame) {
            frame.message_id == choose_resurrection.message_id
          })
        case chose, presses_at(sent:, unit: 0x2400) {
          True, _ -> coming_back(own:)
          False, [client_cast_id, ..] ->
            list.flatten([
              the_killing_blow(own:),
              dying(own:, cooldown_ms: 0),
              [refused_as_dead(client_cast_id:)],
            ])
          False, [] -> []
        }
      },
    )
  let assert Played(played) = run.ended as string.inspect(run.ended)
  assert played.stopped == None as string.inspect(played.stopped)
  assert list.length(choices_sent(run:)) == 3 as "each death is answered"
  assert list.map(stood, fn(at) { at.exit_tried })
    == [False, False, False, True]
}

/// What a client's fight messages say in order: the bar of a Save (0x00B1) or the bag index of
/// a press of an ability (0x9a).
type Fought {
  Saved(bases: List(Int))
  Pressed(bag_index: Int)
}

fn fought(sent: List(Frame)) -> List(Fought) {
  list.filter_map(sent, fn(frame) {
    case frame.message_id {
      0x00B1 ->
        action_set_save.decode(frame.body)
        |> result.map(fn(save) {
          Saved(bases: list.filter(save.spell4_base_ids, fn(id) { id != 0 }))
        })
        |> result.replace_error(Nil)
      0x009A ->
        cast_ability.decode(frame.body)
        |> result.map(fn(press) { Pressed(bag_index: press.bag_index) })
        |> result.replace_error(Nil)
      _ -> Error(Nil)
    }
  })
}

/// The server answers every Save (0x00B1), so a Save among the sent frames that the test's
/// own answer holds no 0x019D for is answered with result 30: the fight goes on with no bar.
fn saves_refused(sent: List(Frame), answered: List(Frame)) -> List(Frame) {
  let answers =
    list.any(answered, fn(frame) { frame.message_id == action_set.message_id })
  case answers {
    True -> []
    False ->
      list.filter(sent, fn(frame) { frame.message_id == 0x00B1 })
      |> list.map(fn(_) { saved_with(result: 30) })
  }
}

/// The 0x019D that answers a Save with this result.
fn saved_with(result result: Int) -> Frame {
  message_support.encoded_frame(
    action_set.message_id,
    action_set.encode(
      ActionSet(action_set_index: 0, unlocked: 1, result:, shortcuts: []),
    ),
  )
}

/// The 0x935 that sets the player's stat: 1 is Focus, a slot n is stat n + 2.
fn stat_set(stat_id stat_id: Int, value value: Float) -> Frame {
  message_support.encoded_frame(
    unit_float_stat_changed.message_id,
    unit_float_stat_changed.encode(UnitFloatStatChanged(
      unit_id: player,
      stat_id:,
      value: float32.to_bits(value),
    )),
  )
}

/// The client cast id of the press a 0x9a holds.
fn cast_id_of(frame: Frame) -> Int {
  let assert Ok(press) = cast_ability.decode(frame.body) as "0x9a decodes"
  press.client_cast_id
}

/// The bag index of the press a 0x9a holds.
fn bag_index_of(frame: Frame) -> Int {
  let assert Ok(press) = cast_ability.decode(frame.body) as "0x9a decodes"
  press.bag_index
}

/// A route of `hunts` hunts of the battle beast for a Medic made ready at `level`, whose bag
/// is `bag` and which stands beside `beasts` beasts, units 0x2001 and up. `answer` is given each
/// Save's number (0, 1, ...) or each press.
fn hunting_run(
  level level: Int,
  bag bag: List(#(Int, Int)),
  beasts beasts: Int,
  hunts hunts: Int,
  presses presses: Int,
  answer answer: fn(Frame) -> List(Frame),
) -> #(PeerRun, List(bot_state.Standing)) {
  hunting_run_watching(
    level:,
    bag:,
    beasts:,
    hunts:,
    presses:,
    watching: raw_socket(),
    answer: fn(sent) { list.flat_map(sent, answer) },
  )
}

/// `hunting_run` with what is watched of the run, and with `answer` given all the bot sent
/// since the last read, at each read.
fn hunting_run_watching(
  level level: Int,
  bag bag: List(#(Int, Int)),
  beasts beasts: Int,
  hunts hunts: Int,
  presses presses: Int,
  watching watching: Watching,
  answer answer: fn(List(Frame)) -> List(Frame),
) -> #(PeerRun, List(bot_state.Standing)) {
  let peer = tutorial_bot_support.scripted_peer(limit: socket_read.Open)
  pongs(peer:, presses:)
  let turned = process.new_subject()
  let entry =
    tutorial_bot_support.entry_with(quest_id: 3480, bag:)
    |> list.filter(fn(frame) { frame.message_id != 0x035C })
    |> list.append(
      list.flat_map(
        list.index_map(list.repeat(Nil, beasts), fn(_, index) { index }),
        fn(index) {
          tutorial_bot_support.standing_beside_the_player(
            unit_id: 0x2001 + index,
            creature_id: battle_beast,
          )
        },
      ),
    )
  route_run_at(
    level:,
    peer:,
    entry:,
    sources: wilds_sources([battle_beast]),
    turn: fn(_) {
      case tutorial_bot_support.count(of: turned) < hunts {
        True -> {
          process.send(turned, Nil)
          bot_state.HuntOne([battle_beast])
        }
        False -> bot_state.EndRoute
      }
    },
    moved: fn(_, _) { None },
    watching:,
    answer:,
  )
}

/// A 0x908 of the unit's threat on the player.
fn targets_the_player(unit_id unit_id: Int) -> Frame {
  message_support.encoded_frame(
    unit_target.message_id,
    unit_target.encode(UnitTarget(unit_id:, target_unit_id: player, threat: 1)),
  )
}

/// Whether a move (0x637) among the messages is to a place further than 50 metres along x
/// from the one the beasts stand at.
fn walked_off(sent: List(Frame)) -> Bool {
  list.flat_map(sent, moved_xs)
  |> list.any(fn(x) { float.absolute_value(x -. 4600.65) >. 50.0 })
}

pub fn the_bot_ends_every_fight_and_rests_before_the_next_test() -> Nil {
  use <- owned_test.run(60_000)
  // One hunt of one Battle Beast (unit 0x2001). Its kill leaves the player in a fight (0x89a).
  let killed = fn(frame, unit) {
    list.append(killed_by(press: frame, unit:), [
      tutorial_bot_support.own_health(health: 1),
    ])
  }

  // A second unit of it strikes: it is struck too, and the health rests to full, which the
  // server tells after the rest's first wait.
  let pressed = process.new_subject()
  let waited = process.new_subject()
  let waits = fn(waited) {
    Watching(..raw_socket(), passing: fn(ms) {
      case ms {
        1000 -> process.send(waited, Nil)
        _ -> Nil
      }
    })
  }
  let #(run, _) =
    hunting_run_watching(
      level: 3,
      bag: tutorial_bot_support.medic_bag,
      beasts: 1,
      hunts: 1,
      presses: 2,
      watching: waits(waited),
      answer: fn(sent) {
        let answers =
          list.flat_map(sent, fn(frame) {
            case frame.message_id {
              0x009A -> {
                let nth = tutorial_bot_support.count(of: pressed)
                process.send(pressed, Nil)
                case nth {
                  0 ->
                    list.flatten([
                      tutorial_bot_support.standing_beside_the_player(
                        unit_id: 0x2002,
                        creature_id: battle_beast,
                      ),
                      [
                        combat(unit_id: player, in_combat: 1),
                        combat(unit_id: 0x2002, in_combat: 1),
                        targets_the_player(unit_id: 0x2002),
                      ],
                      killed(frame, 0x2001),
                    ])
                  _ ->
                    list.append(killed(frame, 0x2002), [
                      combat(unit_id: 0x2002, in_combat: 0),
                      combat(unit_id: player, in_combat: 0),
                    ])
                }
              }
              _ -> []
            }
          })
        case
          tutorial_bot_support.count(of: pressed) >= 2
          && tutorial_bot_support.count(of: waited) >= 1
        {
          True ->
            list.append(answers, [
              tutorial_bot_support.own_health(health: 1_000_000),
            ])
          False -> answers
        }
      },
    )
  let assert Played(played) = run.ended as string.inspect(run.ended)
  assert played.stopped == None as "a second attacker: the route goes on"
  assert list.length(tutorial_bot_support.killer_cast_ids(run.sent)) == 2
    as "a second attacker: it is struck too"
  assert list.contains(run.advances, 1000)
    as "a second attacker: the bot rests after the fights"

  // The player stays in a fight with no unit the bot can strike: it walks off. The fight
  // ends after `ends_after` waits of a second, or never.
  let rows = [
    #("an attacker out of reach: the bot walks off", Some(15), 1),
    #("the bound is reached: the try ends", None, 0),
  ]
  list.each(rows, fn(row) {
    let #(name, ends_after, kills) = row
    let waited = process.new_subject()
    let #(run, stood) =
      hunting_run_watching(
        level: 3,
        bag: tutorial_bot_support.medic_bag,
        beasts: 1,
        hunts: 1,
        presses: 1,
        watching: waits(waited),
        answer: fn(sent) {
          let answers =
            list.flat_map(sent, fn(frame) {
              case frame.message_id {
                0x009A -> [
                  combat(unit_id: player, in_combat: 1),
                  ..killed_by(press: frame, unit: 0x2001)
                ]
                _ -> []
              }
            })
          case ends_after {
            Some(after) ->
              case tutorial_bot_support.count(of: waited) >= after {
                True ->
                  list.append(answers, [
                    combat(unit_id: player, in_combat: 0),
                    tutorial_bot_support.own_health(health: 1_000_000),
                  ])
                False -> answers
              }
            None -> answers
          }
        },
      )
    let assert Played(played) = run.ended as string.inspect(run.ended)
    assert played.stopped == None as name
    assert walked_off(run.sent) as name
    let assert Ok(last) = list.last(stood) as name
    assert last.kills_in_leg == kills as name
    assert tutorial_bot_support.count(of: waited) <= 30 as name
  })
}

fn killed_by(press press: Frame, unit unit: Int) -> List(Frame) {
  [
    tutorial_bot_support.confirmed_press(
      client_cast_id: cast_id_of(press),
      spell4_id: 58_832,
    ),
    go_of(cast_id: 90, units: [unit]),
    tutorial_bot_support.death(unit_id: unit, dead: 1),
  ]
}

pub fn a_route_saves_its_bar_before_it_presses_an_ability_of_a_new_level_test() -> Nil {
  use <- owned_test.run(60_000)
  // The bag of a level 3 Medic, and at level 4 Fissure (Spell4Base 26038) added at index 3. The
  // server answers each Save (0x00B1) with its result (0x019D). The first hunt's kill raises
  // the level to 4; each press kills one beast.
  let three = [38_201, 16_322, 26_543]
  let four = [38_201, 16_322, 26_543, 26_038]
  let rows = [
    #("every save accepted", [1, 1], 2, [three, four]),
    #("a save refused in combat keeps the old bar", [1, 30, 1], 3, [
      three,
      four,
      four,
    ]),
    // 27 is PlayerIsDead: a death between the bot's check and its save.
    #("a save refused of a dead player keeps the old bar", [1, 27, 1], 3, [
      three,
      four,
      four,
    ]),
  ]
  list.each(rows, fn(row) {
    let #(name, results, hunts, saves) = row
    let saved = process.new_subject()
    let killed = process.new_subject()
    let answer = fn(frame: Frame) {
      case frame.message_id {
        0x00B1 -> {
          let assert Ok(result) =
            list.drop(results, tutorial_bot_support.count(of: saved))
            |> list.first
            as { name <> ": a result for each save" }
          process.send(saved, Nil)
          [saved_with(result:)]
        }
        0x009A -> {
          let nth = tutorial_bot_support.count(of: killed)
          process.send(killed, Nil)
          let grown = case nth {
            0 -> [
              quest_plan_support.level_told(unit: player, level: 4),
              loadout_support.added(item: loadout_support.item(
                location: 4,
                index: 3,
                id: 26_038,
              )),
            ]
            _ -> []
          }
          list.append(killed_by(press: frame, unit: 0x2001 + nth), grown)
        }
        _ -> []
      }
    }
    let #(run, _) =
      hunting_run(
        level: 3,
        bag: tutorial_bot_support.medic_bag,
        beasts: hunts,
        hunts:,
        presses: hunts,
        answer:,
      )
    let assert Played(played) = run.ended as string.inspect(run.ended)
    assert played.stopped == None as name
    let sent = fought(run.sent)
    assert list.filter_map(sent, fn(step) {
        case step {
          Saved(bases:) -> Ok(bases)
          Pressed(..) -> Error(Nil)
        }
      })
      == saves
      as { name <> ": " <> string.inspect(sent) }
    // Each hunt is a save before its press. Fissure (bag index 3) is pressed only by a bar the
    // server accepted with it.
    let in_turn = case results, sent {
      [1, 1], [Saved(..), Pressed(2), Saved(..), Pressed(3)] -> True
      [1, _, 1],
        [Saved(..), Pressed(2), Saved(..), Pressed(old), Saved(..), Pressed(3)]
      -> old != 3
      _, _ -> False
    }
    assert in_turn as { name <> ": " <> string.inspect(sent) }
  })
}

pub fn a_refused_press_does_not_end_the_route_test() -> Nil {
  use <- owned_test.run(60_000)
  // A level 6 Medic told below half health, with Actuators and Focus: its heal (Mending
  // Probes, bag index 4) is refused (0x7fc, result 14), and the stun (Paralytic Surge, bag
  // index 2) is pressed next and kills.
  let healed = process.new_subject()
  let answer = fn(frame: Frame) {
    case frame.message_id {
      0x00B1 -> [
        stat_set(stat_id: 3, value: 4.0),
        stat_set(stat_id: 1, value: 1000.0),
        message_support.encoded_frame(
          0x092F,
          player_health.encode(PlayerHealth(
            unit_id: player,
            health: 1,
            reason_mask: 0,
          )),
        ),
        saved_with(result: 1),
      ]
      0x009A ->
        case bag_index_of(frame) {
          4 -> {
            process.send(healed, Nil)
            [
              tutorial_bot_support.refused_with(
                client_cast_id: cast_id_of(frame),
                spell4_id: 1,
                result: 14,
              ),
            ]
          }
          _ -> killed_by(press: frame, unit: 0x2001)
        }
      _ -> []
    }
  }
  let #(run, _) =
    hunting_run(
      level: 6,
      bag: [
        #(0, 38_201),
        #(1, 16_322),
        #(2, 26_543),
        #(3, 26_038),
        #(4, 25_530),
      ],
      beasts: 1,
      hunts: 1,
      presses: 3,
      answer:,
    )
  let assert Played(played) = run.ended as string.inspect(run.ended)
  assert played.stopped == None as "a refused heal ends no route"
  assert list.filter(fought(run.sent), fn(step) {
      case step {
        Pressed(..) -> True
        Saved(..) -> False
      }
    })
    == [Pressed(4), Pressed(2)]
    as "the refused heal is not tried again, and the fight goes on"

  // A level 3 Medic with no Actuators: after the stun strikes without killing, the free strike
  // (Discharge, bag index 0) is refused, which ends the fight and not the route.
  let answer = fn(frame: Frame) {
    case frame.message_id {
      0x00B1 -> [saved_with(result: 1), stat_set(stat_id: 3, value: 0.0)]
      0x009A ->
        case bag_index_of(frame) {
          0 -> [
            tutorial_bot_support.refused_with(
              client_cast_id: cast_id_of(frame),
              spell4_id: 1,
              result: 14,
            ),
          ]
          _ -> [
            tutorial_bot_support.confirmed_press(
              client_cast_id: cast_id_of(frame),
              spell4_id: 42_352,
            ),
            go_of(cast_id: 90, units: [0x2001]),
          ]
        }
      _ -> []
    }
  }
  let #(run, stood) =
    hunting_run(
      level: 3,
      bag: tutorial_bot_support.medic_bag,
      beasts: 1,
      hunts: 1,
      presses: 3,
      answer:,
    )
  let assert Played(played) = run.ended as string.inspect(run.ended)
  assert played.stopped == None as "a refused free strike ends no route"
  assert list.length(stood) == 2 as "the route takes its next turn"
  assert list.filter(fought(run.sent), fn(step) {
      case step {
        Pressed(..) -> True
        Saved(..) -> False
      }
    })
    == [Pressed(2), Pressed(0)]
}

/// A route past the landing of a character that holds 9426 Achieved, with these creatures
/// spawned and these frames beside it: what the run left.
fn simple_samples_run(
  beside beside: List(Frame),
  spawned spawned: List(Int),
) -> PeerRun {
  let peer = tutorial_bot_support.scripted_peer(limit: socket_read.Open)
  let #(run, _) =
    route_run(
      peer:,
      entry: ready_entry([
        quest_plan_support.told(quest: 9426, state: 2),
        ..beside
      ]),
      sources: wilds_sources(spawned),
      turn: quests_only,
      watching: unwatched(),
      answer: fn(sent) {
        case
          list.any(sent, fn(frame) {
            frame.message_id == quest_turn_in.message_id
          })
        {
          True -> [quest_plan_support.told(quest: 9426, state: 3)]
          False -> []
        }
      },
    )
  run
}

/// The quest and the by-communicator bit of each 0x35D sent.
fn turn_ins(run run: PeerRun) -> List(#(Int, Int)) {
  list.map(sent_of(run:, id: quest_turn_in.message_id), fn(frame) {
    let assert Ok(turned) = quest_turn_in.decode(frame.body) as "0x35D decodes"
    #(turned.quest_id, turned.by_communicator)
  })
}

pub fn a_quest_with_no_receiver_in_the_world_is_handed_in_by_the_communicator_test() -> Nil {
  use <- owned_test.run(60_000)
  // Quest2 9426 holds flags 8 (`Quest2.flags.0x8`) and the one receiver Creature2 25811,
  // which stands nowhere: the turn-in goes by the communicator (0x35D with its
  // by-communicator bit, `opcode.0x35d`).
  let run = simple_samples_run(beside: [], spawned: [])
  let assert Played(_) = run.ended as string.inspect(run.ended)
  assert turn_ins(run:) == [#(9426, 1)]
  assert sent_of(run:, id: 0x07EA) == [] as "no unit is talked to"
}

pub fn a_quest_whose_receiver_stands_is_handed_in_at_the_receiver_test() -> Nil {
  use <- owned_test.run(60_000)
  // The same quest with a spawn of its receiver, a unit of which stands beside the player.
  let run =
    simple_samples_run(
      beside: tutorial_bot_support.standing_beside_the_player(
        unit_id: 0x2600,
        creature_id: 25_811,
      ),
      spawned: [25_811],
    )
  let assert Played(_) = run.ended as string.inspect(run.ended)
  assert turn_ins(run:) == [#(9426, 0)]
  assert talked_to(sent: run.sent, unit: 0x2600)
}

/// What an accepted quest 5881 holds with only its slot 2 open (QuestObjective 8966, a press
/// of Spell4 31721 at a unit of TargetGroup 3958, Creature2 26100, out of combat), and one
/// unit of it beside the player, in a fight.
fn a_fighting_unit_of_5881() -> List(Frame) {
  list.flatten([
    quest_plan_support.holding(quest: 5881, credits: [
      #(0, quest_plan_support.done_progress(quest: 5881, slot: 0)),
      #(1, quest_plan_support.done_progress(quest: 5881, slot: 1)),
    ]),
    tutorial_bot_support.standing_beside_the_player(
      unit_id: 0x2001,
      creature_id: 26_100,
    ),
    [combat(unit_id: 0x2001, in_combat: 1)],
  ])
}

pub fn a_tool_goal_whose_every_unit_stays_in_a_fight_is_set_aside_naming_the_fight_test() -> Nil {
  use <- owned_test.run(60_000)
  // The bot waits three times 10 000 ms for the fight to end, which is its own guess.
  let #(run, _) =
    route_run(
      peer: tutorial_bot_support.scripted_peer(limit: socket_read.Open),
      entry: ready_entry(a_fighting_unit_of_5881()),
      sources: wilds_sources([26_100]),
      turn: quests_only,
      watching: unwatched(),
      answer: fn(_) { [] },
    )
  let assert Played(played) = run.ended as string.inspect(run.ended)
  let assert [aside] = played.aside as string.inspect(played.aside)
  assert aside.quest_id == 5881 && string.contains(aside.reason, "in a fight")
    as string.inspect(aside)
  assert list.filter(run.advances, fn(ms) { ms == 10_000 })
    == [10_000, 10_000, 10_000]
    as "three waits, then the quest is set aside"
  assert tool_presses_in(sent: run.sent) == [] as "no fighting unit is pressed"
}

pub fn a_unit_in_a_fight_is_waited_for_and_pressed_once_the_fight_ends_test() -> Nil {
  use <- owned_test.run(60_000)
  // Before the landing, where the bot's search for a unit it cannot see waits for one to be
  // made: with the only unit fighting, the bot waits for the fight instead.
  let peer = tutorial_bot_support.scripted_peer(limit: socket_read.Open)
  let waited = process.new_subject()
  let over = process.new_subject()
  let run =
    held_quest_run(
      peer:,
      quest: 5881,
      entry: list.append(
        tutorial_bot_support.entry_with(
          quest_id: 5881,
          bag: tutorial_bot_support.medic_bag,
        ),
        a_fighting_unit_of_5881(),
      ),
      watching: Watching(
        ..unwatched(),
        until: fn(log) {
          quest_plan.progress_of(log:, quest_id: 5881, slot: 2) >= 1
        },
        passing: fn(ms) {
          case ms == 10_000 {
            True -> process.send(waited, Nil)
            False -> Nil
          }
        },
      ),
      answer: fn(sent) {
        let ended = case
          tutorial_bot_support.count(of: waited) > 0
          && tutorial_bot_support.count(of: over) == 0
        {
          True -> {
            process.send(over, Nil)
            [combat(unit_id: 0x2001, in_combat: 0)]
          }
          False -> []
        }
        let pressed = case tool_presses_in(sent:) {
          [client_cast_id, ..] -> {
            tutorial_bot_support.write_frames(peer:, frames: [
              quest_plan_support.credited(quest: 5881, slot: 2, progress: 1),
            ])
            [
              tutorial_bot_support.confirmed_press(
                client_cast_id:,
                spell4_id: 31_721,
              ),
            ]
          }
          [] -> []
        }
        list.append(ended, pressed)
      },
    )
  let assert Played(_) = run.ended as string.inspect(run.ended)
  assert list.length(tool_presses_in(sent: run.sent)) == 1
  assert list.filter(run.advances, fn(ms) { ms == 10_000 }) == [10_000]
    as "one wait, in which the fight ended"
}

/// What a route did with the press of quest 10518 slot 1 (QuestObjective 21287: Creature2
/// 73463, unit 0x2001, Spell4 85452 of castMethod 0) where `beside` is what else stands and
/// fights there. The peer answers a strike with `struck` and confirms the press with its credit.
fn pressing_run(
  tables tables: store.Tables,
  beside beside: List(Frame),
  struck struck: List(Frame),
) -> #(PeerRun, List(bot_state.Standing)) {
  let peer = tutorial_bot_support.scripted_peer(limit: socket_read.Open)
  pongs(peer:, presses: 1)
  let asked = process.new_subject()
  route_run(
    peer:,
    entry: ready_entry(
      list.flatten([
        quest_plan_support.holding(quest: 10_518, credits: [#(0, 5)]),
        tutorial_bot_support.standing_beside_the_player(
          unit_id: 0x2001,
          creature_id: 73_463,
        ),
        beside,
      ]),
    ),
    sources: quest_plan_support.zone_sources_over(tables:, spawned: set.new()),
    turn: fn(_) {
      let turns = tutorial_bot_support.count(of: asked)
      process.send(asked, Nil)
      case turns {
        0 -> bot_state.PlayQuest
        _ -> bot_state.EndRoute
      }
    },
    watching: raw_socket(),
    answer: fn(sent) {
      case pressed_killer(sent), activations_in(sent:) {
        True, _ -> struck
        False, [press, ..] -> [
          tutorial_bot_support.confirmed_press(
            client_cast_id: press.client_cast_id,
            spell4_id: 85_452,
          ),
          quest_plan_support.credited(quest: 10_518, slot: 1, progress: 1),
        ]
        False, [] -> []
      }
    },
  )
}

pub fn the_bot_ends_the_fight_beside_a_unit_before_it_presses_test() -> Nil {
  use <- owned_test.run(60_000)
  // The server refuses an activate cast whose caster conditions test bit 1 to a player in a
  // fight (0x7fc, result 59, Caster_CannotBeInCombat). Spell4Conditions 7 (mask 227, value 0)
  // tests it, as the cannons' Spell4 30697 does, and 1 (mask 225), the row of this unit's
  // Spell4 85452, does not. The enemy is a beast of the Dominion's faction, which the Exile's
  // bot is hostile to.
  let own = exile_unit()
  let enemy =
    list.flatten([
      [
        tutorial_bot_support.created_creature_of_faction(
          unit_id: 0x2400,
          creature_id: 11_070,
          faction_id: quest_plan_support.dominion,
        ),
        tutorial_bot_support.moved_beside_the_player(unit_id: 0x2400),
      ],
      [combat(unit_id: 0x2400, in_combat: 1)],
      [combat(unit_id: own, in_combat: 1)],
    ])
  let killed = [
    go_of(cast_id: 90, units: [0x2400]),
    tutorial_bot_support.death(unit_id: 0x2400, dead: 1),
    combat(unit_id: 0x2400, in_combat: 0),
    combat(unit_id: own, in_combat: 0),
  ]
  // Each row: the name, the spell's caster conditions, what stands beside the unit, the answer
  // to a strike, and the strikes and presses of the unit the client sent, in order.
  let rows = [
    #("one enemy", 7, enemy, killed, [0x009A, 0x0097]),
    #("no enemy", 7, [], [], [0x0097]),
    #("an enemy that does not die", 7, enemy, [], [0x009A]),
    #("a press a fight does not refuse", 1, enemy, killed, [0x0097]),
  ]
  use #(name, conditions, beside, struck, sent) <- list.each(rows)
  use tables <- fixture_tables.changed(table: "Spell4", id: 85_452, with: [
    #("spell4ConditionsIdCaster", Integer(conditions)),
  ])
  let #(run, _) = pressing_run(tables:, beside:, struck:)
  let assert Played(played) = run.ended
    as { name <> ": " <> string.inspect(run.ended) }
  assert list.filter_map(run.sent, fn(frame) {
      case frame.message_id {
        0x009A | 0x0097 -> Ok(frame.message_id)
        _ -> Error(Nil)
      }
    })
    == sent
    as { name <> ": " <> string.inspect(played.aside) }
  assert list.map(played.aside, fn(aside) { aside.quest_id })
    == case list.contains(sent, 0x0097) {
      True -> []
      False -> [10_518]
    }
    as { name <> ": the fight the bot cannot end sets the quest aside" }
}

pub fn a_press_that_destroys_its_unit_is_waited_to_its_death_test() -> Nil {
  use <- owned_test.run(60_000)
  // Quest 5583 kills two tanks of Creature2 24255 and 24452, which are Friendly, so the press
  // is the kill. Its Spell4 35719 casts for 1,000 ms, and its damage row (Spell4Effects
  // 104399) destroys the tank 3,000 ms after the go: the server counts the kill then.
  let peer = tutorial_bot_support.scripted_peer(limit: socket_read.Open)
  let tables = fixture_tables.shared()
  let sources =
    quest_plan_support.dominion_zone_sources_over(tables:, spawned: set.new())
    |> quest_plan_support.with_units(
      units: list.map([24_255, 24_452], fn(creature) {
        quest_plan_support.unit_of(tables:, creature:)
      }),
    )
  let asked = process.new_subject()
  let pressed = process.new_subject()
  let passed = process.new_subject()
  let #(run, _) =
    route_run(
      peer:,
      entry: ready_entry(
        list.flatten([
          quest_plan_support.holding(quest: 5583, credits: [#(0, 0)]),
          tutorial_bot_support.standing_beside_the_player(
            unit_id: 0x2001,
            creature_id: 24_255,
          ),
        ]),
      ),
      sources:,
      turn: fn(_) {
        let turns = tutorial_bot_support.count(of: asked)
        process.send(asked, Nil)
        case turns {
          0 -> bot_state.PlayQuest
          _ -> bot_state.EndRoute
        }
      },
      watching: Watching(
        ..raw_socket(),
        socket_in_settled: True,
        passing: fn(ms) { process.send(passed, ms) },
      ),
      answer: fn(sent) {
        case activations_in(sent:), tutorial_bot_support.count(of: pressed) {
          [press, ..], _ -> {
            let _before =
              already_there.drained(
                from: passed,
                because: "the run moved its clock in this process",
              )
            process.send(pressed, Nil)
            [
              tutorial_bot_support.confirmed_press(
                client_cast_id: press.client_cast_id,
                spell4_id: 35_719,
              ),
            ]
          }
          [], 0 -> []
          [], _ ->
            case int.sum(tutorial_bot_support.recorded(in: passed)) >= 4000 {
              True -> [
                quest_plan_support.credited(quest: 5583, slot: 0, progress: 1),
              ]
              False -> []
            }
        }
      },
    )
  let assert Played(played) = run.ended as string.inspect(run.ended)
  assert list.map(played.aside, fn(aside) { aside.quest_id }) == []
    as string.inspect(played.aside)
}

pub fn a_tool_that_needs_a_calm_target_is_not_used_on_a_fighting_unit_test() -> Nil {
  use <- owned_test.run(60_000)
  // Quest 5881 slot 2 (QuestObjective 8966, pane TargetGroup 3958: Creature2 26100) is a
  // press of Spell4 31721, whose target conditions (Spell4Conditions 17, mask 227, value 0)
  // ask for a target out of combat (108). Two units of the pane stand, the nearer one in a
  // fight, and a unit of a hostile faction stands where the bot would press the other from.
  let peer = tutorial_bot_support.scripted_peer(limit: socket_read.Open)
  let calm_x = 4610.65
  let hostile = [
    tutorial_bot_support.created_creature_of_faction(
      unit_id: 0x2003,
      creature_id: battle_beast,
      faction_id: quest_plan_support.dominion,
    ),
    tutorial_bot_support.moved_to(unit_id: 0x2003, x: calm_x +. 24.0),
  ]
  let entry =
    list.flatten([
      tutorial_bot_support.entry_with(
        quest_id: 5881,
        bag: tutorial_bot_support.medic_bag,
      ),
      quest_plan_support.holding(quest: 5881, credits: [
        #(0, quest_plan_support.done_progress(quest: 5881, slot: 0)),
        #(1, quest_plan_support.done_progress(quest: 5881, slot: 1)),
      ]),
      tutorial_bot_support.standing_beside_the_player(
        unit_id: 0x2001,
        creature_id: 26_100,
      ),
      [combat(unit_id: 0x2001, in_combat: 1)],
      tutorial_bot_support.standing_at(
        unit_id: 0x2002,
        creature_id: 26_100,
        x: calm_x,
      ),
      hostile,
    ])
  let run =
    held_quest_run(
      peer:,
      quest: 5881,
      entry:,
      watching: Watching(..unwatched(), until: fn(log) {
        quest_plan.progress_of(log:, quest_id: 5881, slot: 2) >= 1
      }),
      answer: fn(sent) {
        case tool_presses_in(sent:) {
          [client_cast_id, ..] -> {
            tutorial_bot_support.write_frames(peer:, frames: [
              quest_plan_support.credited(quest: 5881, slot: 2, progress: 1),
            ])
            [
              tutorial_bot_support.confirmed_press(
                client_cast_id:,
                spell4_id: 31_721,
              ),
            ]
          }
          [] -> []
        }
      },
    )
  let assert Played(_) = run.ended as string.inspect(run.ended)
  assert list.map(
      bot_frames.decoded(
        run.sent,
        cast_objective_ability.message_id,
        cast_objective_ability.decode,
      ),
      fn(press) { press.target_unit_id },
    )
    == [0x2002]
    as "the calm unit is pressed, the fighting one is not"
  let assert Ok(danger) = dict.get(heard(hostile).others, 0x2003)
    as "the hostile unit has a place"
  let assert Ok(stood) = list.last(positions_before_the_press(run:))
    as "the bot moved before it pressed"
  assert squared_metres(stood, danger) >. 100.0
    as {
      "the bot presses from outside the hostile unit's aggro range of 10: "
      <> string.inspect(stood)
    }
}

fn squared_metres(
  left: #(Float, Float, Float),
  right: #(Float, Float, Float),
) -> Float {
  let square = fn(number) { number *. number }
  square(left.0 -. right.0)
  +. square(left.1 -. right.1)
  +. square(left.2 -. right.2)
}

/// The places the bot moved to before its first tool press, in order.
fn positions_before_the_press(
  run run: PeerRun,
) -> List(#(Float, Float, Float)) {
  positions_in(commands_before(run:, press: cast_objective_ability.message_id))
}

/// The places these movement commands name, in order.
fn positions_in(
  commands: List(movement_command.MovementCommand),
) -> List(#(Float, Float, Float)) {
  let metres = fn(bits) {
    let assert Ok(value) = float32.bits(bits) |> result.try(float32.value)
      as "a position is a finite float"
    value
  }
  list.filter_map(commands, fn(command) {
    case command {
      movement_command.Position(UnitPositionCommand(x:, y:, z:, ..)) ->
        Ok(#(metres(x), metres(y), metres(z)))
      _ -> Error(Nil)
    }
  })
}

/// A creature's drop at this place of the bags (a 0x111 of reason 15, at location 1).
fn looted(index index: Int, id id: Int) -> Frame {
  loadout_support.added_for(
    item: loadout_support.item(location: 1, index:, id:),
    reason: 15,
  )
}

/// A route that makes one hunt and ends, of a character that wears `held`. The first press
/// kills the prey, with `killed` told beside the death, the bot's loot vacuum (0x1ad) is
/// answered with `vacuumed` and a move of an item (0x182) with `moved`.
fn hunt_then_vacuum(
  held held: List(Frame),
  killed killed: List(Frame),
  vacuumed vacuumed: List(Frame),
  moved moved: List(Frame),
) -> PeerRun {
  let hunts = process.new_subject()
  let peer = tutorial_bot_support.scripted_peer(limit: socket_read.Open)
  pongs(peer:, presses: 1)
  let #(run, _) =
    route_run(
      peer:,
      entry: ready_entry(list.append(
        held,
        tutorial_bot_support.standing_at(
          unit_id: 0x2400,
          creature_id: 11_070,
          x: 4600.65,
        ),
      )),
      sources: wilds_sources([]),
      turn: fn(_) {
        case tutorial_bot_support.count(of: hunts) {
          0 -> {
            process.send(hunts, Nil)
            bot_state.HuntOne([11_070])
          }
          _ -> bot_state.EndRoute
        }
      },
      watching: raw_socket(),
      answer: fn(sent) {
        let vacuum =
          list.any(sent, fn(frame) {
            frame.message_id == loot_vacuum.message_id
          })
        let move =
          list.any(sent, fn(frame) { frame.message_id == item_move.message_id })
        case move, vacuum, pressed_killer(sent) {
          True, _, _ -> moved
          False, True, _ -> vacuumed
          False, False, True -> [
            go_of(cast_id: 90, units: [0x2400]),
            tutorial_bot_support.death(unit_id: 0x2400, dead: 1),
            ..killed
          ]
          False, False, False -> []
        }
      },
    )
  run
}

/// The places the run's deletions (0x149) name, in the order sent.
fn deleted_places(run run: PeerRun) -> List(ItemPlace) {
  list.map(sent_of(run:, id: item_delete.message_id), fn(frame) {
    let assert Ok(deletion) = item_delete.decode(frame.body) as "0x149 decodes"
    deletion.place
  })
}

pub fn the_items_a_hunt_vacuums_are_deleted_test() -> Nil {
  use <- owned_test.run(60_000)
  // The ids are those a run in the play server's world read after its kills: Item2 50874,
  // 50830 and 8144 in the bags (location 1). At location 4 an item is an ability, its id the
  // Spell4Base id (opcode.0x111.ability_bag): 25530 was added at a level.
  let money =
    message_support.encoded_frame(
      currency_changed.message_id,
      currency_changed.encode(CurrencyChanged(
        kind: 1,
        total: 25,
        field_3: 0,
        field_4: 0,
      )),
    )
  let ability =
    loadout_support.added(item: loadout_support.item(
      location: 4,
      index: 3,
      id: 25_530,
    ))
  let rows = [
    #("one item", [looted(index: 2, id: 50_874)], [ItemPlace(1, 2)]),
    #(
      "two items from one vacuum",
      [looted(index: 2, id: 50_830), looted(index: 3, id: 8144)],
      [ItemPlace(1, 2), ItemPlace(1, 3)],
    ),
    #("money only", [money], []),
    #("an ability added at a level", [ability], []),
  ]
  // No item of a row is better than what is worn: chest 76816 and feet 76813, each of power
  // level 15, against 50874 (chest, 5) and 50830 (feet, 4); 8144 is no gear.
  let held = [
    loadout_support.worn(index: 0, id: 76_816),
    loadout_support.worn(index: 4, id: 76_813),
  ]
  list.each(rows, fn(row) {
    let #(label, vacuumed, deleted) = row
    let run = hunt_then_vacuum(held:, killed: [], vacuumed:, moved: [])
    let assert Played(_) = run.ended as { label <> ": the route ends" }
    assert list.length(sent_of(run:, id: loot_vacuum.message_id)) == 1
      as { label <> ": the hunt vacuumed its loot" }
    assert deleted_places(run:) == deleted as label
  })
}

pub fn a_quest_item_a_hunt_vacuums_is_kept_test() -> Nil {
  use <- owned_test.run(60_000)
  // Item2 6912 is of Item2Family 24, the client's quest items: an open quest may count it.
  // Item2 50874 of the same vacuum is not.
  let run =
    hunt_then_vacuum(
      held: [],
      killed: [],
      vacuumed: [
        looted(index: 2, id: 6912),
        looted(index: 3, id: 50_874),
      ],
      moved: [],
    )
  let assert Played(_) = run.ended as "the route ends"
  assert deleted_places(run:) == [ItemPlace(1, 3)]
    as "the quest item stays and the other item is deleted"
}

/// The 0x569 that moves the item to the worn slot at this bag index.
fn put_on(guid guid: Int, index index: Int) -> Frame {
  message_support.encoded_frame(
    item_moved.message_id,
    item_moved.encode(ItemMoved(item_guid: guid, place: index)),
  )
}

/// The moves (0x182) the run sent, in order.
fn moves(run run: PeerRun) -> List(ItemMove) {
  list.map(sent_of(run:, id: item_move.message_id), fn(frame) {
    let assert Ok(moved) = item_move.decode(frame.body) as "0x182 decodes"
    moved
  })
}

/// One turn-in that gives the bot an item: the item and its worn slot, what the turn-in's
/// answer and the move's tell, the turns the route plays and what the run then sends, deletes
/// and tells of the item.
type Equip {
  Equip(
    label: String,
    item: Int,
    slot: Int,
    with_the_hand_in: List(Frame),
    move_answer: List(Frame),
    turns: Int,
    sends: List(Int),
    deletes: List(ItemPlace),
    told: List(bot_state.Told),
  )
}

pub fn the_bot_puts_a_better_reward_on_before_its_next_step_test() -> Nil {
  use <- owned_test.run(60_000)
  // 10528 stands achieved beside its receiver (53532) and the giver of 3480 (11061), whose
  // receiver (11063) has a spawn, so that the plan accepts it next. The turn-in adds an item
  // at bag index 3 of a character that wears neither hands nor feet: the bot moves it to its
  // slot before it accepts 3480. The items are Item2 30459 (hands of power level 3, worn slot
  // 5) and 7382 (feet, 13, from level 11, slot 4). A 0x56A's code 42 says the level is too low.
  let refused =
    message_support.encoded_frame(
      item_action_failed.message_id,
      item_action_failed.encode(ItemActionFailed(unread_1: 30_459, code: 42)),
    )
  let worn =
    Equip(
      label: "put on before the next step",
      item: 30_459,
      slot: 5,
      with_the_hand_in: [],
      move_answer: [put_on(guid: 30_459, index: 5)],
      turns: 10,
      sends: [item_move.message_id, quest_accept.message_id],
      deletes: [],
      told: [bot_state.Equipped(item2_id: 30_459, refused: None)],
    )
  let none =
    Equip(..worn, move_answer: [], turns: 1, sends: [], deletes: [], told: [])
  let rows = [
    worn,
    Equip(
      ..worn,
      label: "the move's answer tells 3480 accepted",
      move_answer: [
        put_on(guid: 30_459, index: 5),
        quest_plan_support.told(quest: 3480, state: 1),
      ],
      sends: [item_move.message_id],
    ),
    Equip(
      ..worn,
      label: "a reward of the level the hand-in brings",
      item: 7382,
      slot: 4,
      with_the_hand_in: [
        quest_plan_support.level_told(unit: exile_unit(), level: 11),
      ],
      move_answer: [put_on(guid: 7382, index: 4)],
      told: [bot_state.Equipped(item2_id: 7382, refused: None)],
    ),
    Equip(
      ..worn,
      label: "a refused move",
      move_answer: [refused],
      turns: 1,
      sends: [item_move.message_id],
      deletes: [ItemPlace(1, 3)],
      told: [bot_state.Equipped(item2_id: 30_459, refused: Some(42))],
    ),
    Equip(..none, label: "a dead bot", with_the_hand_in: [
      tutorial_bot_support.death(unit_id: exile_unit(), dead: 1),
    ]),
    Equip(..none, label: "a fighting bot", with_the_hand_in: [
      combat(unit_id: exile_unit(), in_combat: 1),
    ]),
  ]
  list.each(rows, fn(row) {
    let taken = process.new_subject()
    let told = process.new_subject()
    let #(run, _) =
      route_run(
        peer: tutorial_bot_support.scripted_peer(limit: socket_read.Open),
        entry: ready_entry(
          list.flatten([
            [quest_plan_support.told(quest: 10_528, state: 2)],
            tutorial_bot_support.standing_beside_the_player(
              unit_id: 0x2200,
              creature_id: 53_532,
            ),
            tutorial_bot_support.standing_beside_the_player(
              unit_id: 0x2300,
              creature_id: 11_061,
            ),
          ]),
        ),
        sources: wilds_sources([11_061, 11_063]),
        turn: fn(standing) {
          let turn = tutorial_bot_support.count(of: taken)
          process.send(taken, Nil)
          case turn < row.turns {
            True -> quests_only(standing)
            False -> bot_state.EndRoute
          }
        },
        watching: Watching(..unwatched(), told: process.send(told, _)),
        answer: fn(sent) {
          let sent_id = fn(id) {
            list.any(sent, fn(frame) { frame.message_id == id })
          }
          case
            sent_id(item_move.message_id),
            sent_id(quest_turn_in.message_id),
            accepts(sent:)
          {
            True, _, _ -> row.move_answer
            False, True, _ -> [
              loadout_support.added(item: loadout_support.item(
                location: 1,
                index: 3,
                id: row.item,
              )),
              quest_plan_support.told(quest: 10_528, state: 3),
              ..row.with_the_hand_in
            ]
            False, False, True -> [
              quest_plan_support.told(quest: 3480, state: 1),
            ]
            False, False, False -> []
          }
        },
      )
    let assert Played(_) = run.ended as { row.label <> ": the route ends" }
    assert list.length(sent_of(run:, id: quest_turn_in.message_id)) == 1
      as row.label
    let equips =
      already_there.drained(
        from: told,
        because: "the run told them in this process",
      )
      |> list.filter(fn(told) {
        case told {
          bot_state.Equipped(..) -> True
          _ -> False
        }
      })
    assert equips == row.told as row.label
    assert moves(run:)
      == case list.contains(row.sends, item_move.message_id) {
        True -> [
          ItemMove(from: ItemPlace(1, 3), to: ItemPlace(0, row.slot)),
        ]
        False -> []
      }
      as row.label
    assert sent_among(run:, ids: [item_move.message_id, quest_accept.message_id])
      == row.sends
      as row.label
    assert deleted_places(run:) == row.deletes as row.label
  })
}

pub fn a_hunt_keeps_the_better_item_it_vacuums_test() -> Nil {
  use <- owned_test.run(60_000)
  // Item2 30459 (medium hands of power level 3) and 7382 (medium feet, 13, from level 11),
  // vacuumed by a character of level 3 that wears neither: what the kill told, the item, its
  // slot and the words of the stop.
  let rows = [
    #("an item of its level", [], 30_459, 5, None),
    #(
      "an item of the level the kill brings",
      [quest_plan_support.level_told(unit: exile_unit(), level: 11)],
      7382,
      4,
      None,
    ),
    #(
      "no answer to the move",
      [],
      30_459,
      5,
      Some(stops.StuckAfterTheLanding(
        step: "the gear the bot was given",
        reason: "the move of Item2 30459 had no answer",
      )),
    ),
  ]
  list.each(rows, fn(row) {
    let #(label, killed, item, slot, stopped) = row
    let moved = case stopped {
      None -> [put_on(guid: item, index: slot)]
      Some(_) -> []
    }
    let run =
      hunt_then_vacuum(
        held: [],
        killed:,
        vacuumed: [looted(index: 2, id: item)],
        moved:,
      )
    let assert Played(played) = run.ended as { label <> ": the route ends" }
    assert played.stopped == stopped as label
    assert moves(run:)
      == [ItemMove(from: ItemPlace(1, 2), to: ItemPlace(0, slot))]
      as label
    assert deleted_places(run:) == [] as label
  })
}

pub fn full_bags_are_cleared_once_and_the_hand_in_is_sent_again_test() -> Nil {
  use <- owned_test.run(60_000)
  // 3480 stands achieved beside its receiver (11063), with Item2 50874 and the quest item
  // 6912 in the bags. Quest2 9083 is accepted: its crate gives Item2 34057 (family 16), which
  // is salvaged into the 34058 its objective 16431 collects, and its row is edited to push
  // Item2 50830 (no Quest2 row of the fixture pushes an item outside family 24). The server
  // refuses the hand-in with code 27 (bags full) this many
  // times, then takes it.
  // With nothing in the bags to delete, the hand-in is not sent again.
  let loose = [
    loadout_support.added(item: loadout_support.item(
      location: 1,
      index: 0,
      id: 50_874,
    )),
  ]
  let full = [": refused with code 27: the bags are full"]
  let twice = [
    quest_turn_in.message_id,
    item_delete.message_id,
    quest_turn_in.message_id,
  ]
  let rows = [
    #("refused once", loose, 1, [], twice, [ItemPlace(1, 0)]),
    #("refused again", loose, 2, full, twice, [ItemPlace(1, 0)]),
    #("nothing to delete", [], 1, full, [quest_turn_in.message_id], []),
  ]
  use tables <- fixture_tables.changed(table: "Quest2", id: 9083, with: [
    #("pushed_itemId0", Integer(50_830)),
    #("pushed_itemCount0", Integer(1)),
  ])
  list.each(rows, fn(row) {
    let #(label, bagged, refusals, reasons, sends, deleted) = row
    let turned_in = process.new_subject()
    let #(run, _) =
      route_run(
        peer: tutorial_bot_support.scripted_peer(limit: socket_read.Open),
        entry: ready_entry(
          list.flatten([
            [
              quest_plan_support.told(quest: 3480, state: 2),
              quest_plan_support.told(quest: 9083, state: 1),
              loadout_support.added(item: loadout_support.item(
                location: 1,
                index: 2,
                id: 34_057,
              )),
              loadout_support.added(item: loadout_support.item(
                location: 1,
                index: 3,
                id: 50_830,
              )),
              loadout_support.added(item: loadout_support.item(
                location: 1,
                index: 1,
                id: 6912,
              )),
            ],
            bagged,
            tutorial_bot_support.standing_beside_the_player(
              unit_id: 0x2300,
              creature_id: 11_063,
            ),
          ]),
        ),
        sources: quest_plan_support.zone_sources_over(
          tables:,
          spawned: set.from_list([11_061, 11_063]),
        ),
        turn: quests_only,
        watching: unwatched(),
        answer: fn(sent) {
          case
            list.any(sent, fn(frame) {
              frame.message_id == quest_turn_in.message_id
            })
          {
            True -> {
              let before = tutorial_bot_support.count(of: turned_in)
              process.send(turned_in, Nil)
              case before < refusals {
                True -> [
                  message_support.encoded_frame(
                    generic_error.message_id,
                    generic_error.encode(GenericError(code: 27)),
                  ),
                ]
                False -> [quest_plan_support.told(quest: 3480, state: 3)]
              }
            }
            False -> []
          }
        },
      )
    let assert Played(played) = run.ended as { label <> ": the route ends" }
    assert sent_among(run:, ids: [
        quest_turn_in.message_id,
        item_delete.message_id,
      ])
      == sends
      as label
    assert deleted_places(run:) == deleted
      as { label <> ": the quests' items stay" }
    let aside =
      list.filter(played.aside, fn(aside) { aside.quest_id == 3480 })
      |> list.map(fn(aside) {
        assert string.ends_with(
          aside.reason,
          ": refused with code 27: the bags are full",
        )
          as label
        ": refused with code 27: the bags are full"
      })
    assert aside == reasons as label
  })
}

pub fn a_play_that_is_not_on_a_route_wears_nothing_new_test() -> Nil {
  use <- owned_test.run(60_000)
  // The same reward as a route puts on (Item2 30459 for empty hands), in the tutorial's play.
  let peer = tutorial_bot_support.scripted_peer(limit: socket_read.Open)
  tutorial_bot_support.write_frames(peer:, frames: [
    loadout_support.added(item: loadout_support.item(
      location: 1,
      index: 3,
      id: 30_459,
    )),
    quest_plan_support.told(quest: 4749, state: 3),
  ])
  let run =
    held_quest_run(
      peer:,
      quest: 4749,
      entry: entry_beside(quest: 4749, state: 2, creature: 17_434, told: []),
      watching: Watching(..unwatched(), until: fn(log) {
        quest_plan.state_of(log:, quest_id: 4749) == Some(quest_plan.Completed)
      }),
      answer: fn(_) { [] },
    )
  assert list.length(sent_of(run:, id: quest_turn_in.message_id)) == 1
    as "the quest is turned in"
  assert moves(run:) == []
  assert deleted_places(run:) == []
}

/// A route over Quest2 3480, which Creature2 11061 gives and 11063 receives. With the quest
/// held as achieved the bot hands it in, else it accepts it. A 0x106 of `on_talk` answers a
/// talk and one of `on_send` answers the accept (0x35B) or the hand-in (0x35D); nothing else
/// is answered.
fn refused_run(
  achieved achieved: Bool,
  on_talk on_talk: Option(Int),
  on_send on_send: Option(Int),
) -> PeerRun {
  let refusal = fn(code: Option(Int)) {
    case code {
      Some(code) -> [
        message_support.encoded_frame(
          generic_error.message_id,
          generic_error.encode(GenericError(code:)),
        ),
      ]
      None -> []
    }
  }
  let #(creature_id, told) = case achieved {
    True -> #(11_063, [quest_plan_support.told(quest: 3480, state: 2)])
    False -> #(11_061, [])
  }
  let #(run, _) =
    route_run(
      peer: tutorial_bot_support.scripted_peer(limit: socket_read.Open),
      entry: ready_entry(list.append(
        tutorial_bot_support.standing_beside_the_player(
          unit_id: 0x2300,
          creature_id:,
        ),
        told,
      )),
      sources: wilds_sources([11_061, 11_063]),
      turn: quests_only,
      watching: unwatched(),
      answer: fn(sent) {
        let sent_id = fn(id) {
          list.any(sent, fn(frame) { frame.message_id == id })
        }
        case
          sent_id(quest_accept.message_id) || sent_id(quest_turn_in.message_id),
          sent_id(0x07EA)
        {
          True, _ -> refusal(on_send)
          False, True -> refusal(on_talk)
          False, False -> []
        }
      },
    )
  run
}

pub fn a_refused_hand_in_is_set_aside_with_the_servers_code_test() -> Nil {
  use <- owned_test.run(60_000)
  // 0x106 is the server's generic error (opcode.0x106), and its code 27 is
  // Item_InventoryFull. Each row: whether the quest is achieved, the code answering the talk,
  // the code answering the accept or the hand-in, and how the reason the quest is set aside
  // with begins and ends.
  let rows = [
    #(
      "a hand-in refused for full bags",
      True,
      None,
      Some(27),
      "stuck at 3480: turn in at ",
      ": refused with code 27: the bags are full",
    ),
    #(
      "a hand-in refused with another code",
      True,
      None,
      Some(23),
      "stuck at 3480: turn in at ",
      ": refused with code 23",
    ),
    #(
      "a hand-in the server answers nothing to",
      True,
      None,
      None,
      "stuck at 3480: turn in at ",
      ": brought no relevant change",
    ),
    #(
      "an error read before the hand-in was sent is not the hand-in's",
      True,
      Some(27),
      None,
      "stuck at 3480: turn in at ",
      ": brought no relevant change",
    ),
    #(
      "an accept refused with a code",
      False,
      None,
      Some(23),
      "stuck at 3480: accept from 11061",
      ": refused with code 23",
    ),
  ]
  list.each(rows, fn(row) {
    let #(label, achieved, on_talk, on_send, begins, ends) = row
    let run = refused_run(achieved:, on_talk:, on_send:)
    let assert Played(played) = run.ended as { label <> ": the route goes on" }
    let assert Ok(aside) =
      list.find(played.aside, fn(aside) { aside.quest_id == 3480 })
      as { label <> ": the quest is set aside" }
    assert string.starts_with(aside.reason, begins)
      && string.ends_with(aside.reason, ends)
      as { label <> ": " <> aside.reason }
  })
}

// Soldier holdouts. The starter and the attackers of an event are the rows of the server's
// `soldier_event` tables (`priv/places/algoroc_events.sql`), its times those of its
// PathSoldierEvent row; 0x67b and 0x67c are `opcode.0x67b.fields` and `opcode.0x67c`.

/// Where the units beside the player of `ready_entry` stand (`moved_to`).
const holdout_starter_x = 4600.65

/// The starter's unit of the scripted holdouts.
const holdout_starter = 0x2001

/// The event of the id with one wave of one attacker of this Creature2.
fn holdout(
  event event: Int,
  starter starter: Int,
  attacker attacker: Int,
) -> soldier_event.Event {
  soldier_event_support.event(
    tables: fixture_tables.shared(),
    id: event,
    starter:,
    waves: [
      soldier_event_support.wave(0, [
        soldier_event_support.attacker(creature_id: attacker, x: 0.0),
      ]),
    ],
  )
}

/// The 0x67b of a running event.
fn holdout_running(event event: Int) -> Frame {
  message_support.encoded_frame(
    soldier_event_status.message_id,
    soldier_event_status.encode(SoldierEventStatus(
      event_id: event,
      units: [],
      event_unit_id: holdout_starter,
      boss: 0,
      mode: soldier_event_mode.Active,
      stage_ms: 0,
      wave_index: 0,
      defend_health_max: 0,
      auxiliary_health_max: 0,
      since_start_ms: 0,
    )),
  )
}

/// The 0x67c that ends an event with this result.
fn holdout_ended(event event: Int, result result: SoldierEventResult) -> Frame {
  message_support.encoded_frame(
    soldier_event_end.message_id,
    soldier_event_end.encode(SoldierEventEnd(event_id: event, result:)),
  )
}

/// A run that reads the scripted server's holdout of `event`: `turns` turns play the quest
/// told in `held`, beside a unit of the event's starter, and then the route ends. `pressed`
/// is what the server writes with its confirmation of the `nth` use of a unit, `succeeded`
/// what it writes to a window's yes, `struck` what it writes to the `strike`th strike after
/// the `nth` use, and `chosen` to a resurrection choice.
fn holdout_run(
  event event: soldier_event.Event,
  starter starter: Int,
  held held: List(Frame),
  turns turns: Int,
  pressed pressed: fn(Int) -> List(Frame),
  succeeded succeeded: List(Frame),
  struck struck: fn(Int, Int) -> List(Frame),
  chosen chosen: List(Frame),
) -> PeerRun {
  let peer = tutorial_bot_support.scripted_peer(limit: socket_read.Open)
  pongs(peer:, presses: 40)
  let asked = process.new_subject()
  let uses = process.new_subject()
  let strikes = process.new_subject()
  let sources =
    quest_plan.Sources(
      ..quest_plan_support.zone_sources_over(
        tables: fixture_tables.shared(),
        spawned: set.new(),
      ),
      holdouts: [event],
    )
  let #(run, _) =
    route_run(
      peer:,
      entry: ready_entry(list.append(
        held,
        tutorial_bot_support.standing_beside_the_player(
          unit_id: holdout_starter,
          creature_id: starter,
        ),
      )),
      sources:,
      turn: fn(_) {
        let turn = tutorial_bot_support.count(of: asked)
        process.send(asked, Nil)
        case turn < turns {
          True -> bot_state.PlayQuest
          False -> bot_state.EndRoute
        }
      },
      watching: raw_socket(),
      answer: fn(sent) {
        let used = case activations_in(sent:) {
          [press, ..] -> {
            process.send(uses, Nil)
            [
              tutorial_bot_support.confirmed_press(
                client_cast_id: press.client_cast_id,
                spell4_id: 85_452,
              ),
              ..pressed(tutorial_bot_support.count(of: uses))
            ]
          }
          [] -> []
        }
        let yes =
          bot_frames.decoded(
            sent,
            client_side_interaction_result.message_id,
            client_side_interaction_result.decode,
          )
          |> list.any(fn(answer) {
            answer.result == interaction_result.Succeeded
          })
        let after_the_strike = case pressed_killer(sent) {
          True -> {
            let use_number = tutorial_bot_support.count(of: uses)
            process.send(strikes, use_number)
            struck(
              use_number,
              list.count(tutorial_bot_support.recorded(in: strikes), fn(at) {
                at == use_number
              }),
            )
          }
          False -> []
        }
        let answered =
          list.any(sent, fn(frame) {
            frame.message_id == choose_resurrection.message_id
          })
        list.flatten([
          used,
          case yes {
            True -> succeeded
            False -> []
          },
          after_the_strike,
          case answered {
            True -> chosen
            False -> []
          },
        ])
      },
    )
  run
}

/// The kill of the unit that a strike of the bot makes.
fn holdout_kill(unit_id unit_id: Int) -> List(Frame) {
  [
    go_of(cast_id: 90, units: [unit_id]),
    tutorial_bot_support.death(unit_id:, dead: 1),
  ]
}

/// The wave of one attacker of event 99 (Creature2 20971) as unit `unit_id`, `metres` from
/// the starter on the far side of it from the player's line.
fn holdout_wave(unit_id unit_id: Int, metres metres: Float) -> List(Frame) {
  tutorial_bot_support.standing_at(
    unit_id:,
    creature_id: 20_971,
    x: holdout_starter_x +. metres,
  )
}

fn asides_of(
  run run: PeerRun,
) -> List(#(Int, Option(Int), aside_kind.Kind, String)) {
  let assert Played(played) = run.ended
    as { "the route goes on: " <> string.inspect(run.ended) }
  assert played.stopped == None as string.inspect(played.stopped)
  list.map(played.aside, fn(aside) {
    #(aside.quest_id, aside.slot, aside.kind, aside.reason)
  })
}

/// The places along the starter's line, farther than 40 m from it, that the bot moved to.
fn strayed(run run: PeerRun) -> List(Float) {
  let stood = list.flat_map(run.sent, moved_xs)
  assert stood != [] as "the bot moved"
  list.filter(stood, fn(x) {
    float.absolute_value(x -. holdout_starter_x) >. 40.01
  })
}

pub fn a_soldier_goal_presses_its_starter_and_fights_test() -> Nil {
  use <- owned_test.run(60_000)
  // Quest2 4978 slot 1 (type 25) is PathSoldierEvent 99, started by Creature2 20727. The
  // attacker stands 45 m from the starter: the bot stands within 40 m of the starter to
  // strike it.
  let run =
    holdout_run(
      event: holdout(event: 99, starter: 20_727, attacker: 20_971),
      starter: 20_727,
      held: quest_plan_support.holding(quest: 4978, credits: [#(0, 1)]),
      turns: 1,
      pressed: fn(_) {
        [holdout_running(event: 99), ..holdout_wave(0x2400, 45.0)]
      },
      succeeded: [],
      struck: fn(_, _) {
        list.append(holdout_kill(0x2400), [
          holdout_ended(event: 99, result: soldier_event_result.Success),
          quest_plan_support.credited(quest: 4978, slot: 1, progress: 1),
        ])
      },
      chosen: [],
    )
  assert asides_of(run:) == [] as "the goal counts"
  assert pressed_units(sent: run.sent) == [holdout_starter]
    as "the starter is used once"
  assert list.any(run.sent, fn(frame) { frame.message_id == 0x009A })
    as "the attacker is struck"
  assert strayed(run:) == [] as "within 40 m of the starter"
  // A unit that moves after the first strike: the bot stands again within 40 m.
  let moved =
    holdout_run(
      event: holdout(event: 99, starter: 20_727, attacker: 20_971),
      starter: 20_727,
      held: quest_plan_support.holding(quest: 4978, credits: [#(0, 1)]),
      turns: 1,
      pressed: fn(_) {
        [holdout_running(event: 99), ..holdout_wave(0x2400, -30.0)]
      },
      succeeded: [],
      struck: fn(_, strike) {
        case strike {
          1 -> [
            go_of(cast_id: 90, units: [0x2400]),
            tutorial_bot_support.moved_to(
              unit_id: 0x2400,
              x: holdout_starter_x +. 45.0,
            ),
          ]
          _ ->
            list.append(holdout_kill(0x2400), [
              holdout_ended(event: 99, result: soldier_event_result.Success),
              quest_plan_support.credited(quest: 4978, slot: 1, progress: 1),
            ])
        }
      },
      chosen: [],
    )
  assert asides_of(run: moved) == [] as "the moved unit is killed"
  assert strayed(run: moved) == [] as "within 40 m after the unit moved"
  // Quest2 4853 slot 1 uses console 18341, whose use starts PathSoldierEvent 97 (slot 2):
  // the event runs already, so the bot does not use the console again. The client's window of
  // the use is answered where its spell has one.
  let console =
    holdout_run(
      event: holdout(event: 97, starter: 18_341, attacker: 22_290),
      starter: 18_341,
      held: quest_plan_support.holding(quest: 4853, credits: [#(0, 1)]),
      turns: 2,
      pressed: fn(_) {
        [
          holdout_running(event: 97),
          quest_plan_support.credited(quest: 4853, slot: 1, progress: 1),
          ..tutorial_bot_support.standing_beside_the_player(
            unit_id: 0x2400,
            creature_id: 22_290,
          )
        ]
      },
      succeeded: [
        quest_plan_support.credited(quest: 4853, slot: 1, progress: 1),
      ],
      struck: fn(_, _) {
        list.append(holdout_kill(0x2400), [
          holdout_ended(event: 97, result: soldier_event_result.Success),
          quest_plan_support.credited(quest: 4853, slot: 2, progress: 1),
        ])
      },
      chosen: [],
    )
  assert asides_of(run: console) == [] as "both goals count"
  assert pressed_units(sent: console.sent) == [holdout_starter]
    as "the console is used once, for its own goal"
  assert list.any(console.sent, fn(frame) { frame.message_id == 0x009A })
    as "the attacker is struck"
}

pub fn a_failed_event_is_pressed_again_test() -> Nil {
  use <- owned_test.run(60_000)
  let own = game_client.unit_create_player_in(frames: ready_entry([])).unit_id
  // Each row: the name, what the server writes to the first strike of the first press, and
  // how many resurrection choices the bot sends.
  let rows = [
    #(
      "the event runs out of time",
      [
        go_of(cast_id: 90, units: [0x2401]),
        holdout_ended(event: 99, result: soldier_event_result.FailTimeOut),
        tutorial_bot_support.destroyed(unit_id: 0x2401),
      ],
      0,
    ),
    #(
      "the bot dies",
      list.flatten([
        [go_of(cast_id: 90, units: [0x2401])],
        dying(own:, cooldown_ms: 0),
        [
          holdout_ended(event: 99, result: soldier_event_result.FailDeath),
          tutorial_bot_support.destroyed(unit_id: 0x2401),
        ],
      ]),
      1,
    ),
  ]
  use #(name, lost, choices) <- list.each(rows)
  let run =
    holdout_run(
      event: holdout(event: 99, starter: 20_727, attacker: 20_971),
      starter: 20_727,
      held: quest_plan_support.holding(quest: 4978, credits: [#(0, 1)]),
      turns: 1,
      pressed: fn(press) {
        [holdout_running(event: 99), ..holdout_wave(0x2400 + press, 5.0)]
      },
      succeeded: [],
      struck: fn(press, _) {
        case press {
          1 -> lost
          _ ->
            list.append(holdout_kill(0x2400 + press), [
              holdout_ended(event: 99, result: soldier_event_result.Success),
              quest_plan_support.credited(quest: 4978, slot: 1, progress: 1),
            ])
        }
      },
      chosen: coming_back(own:),
    )
  assert asides_of(run:) == [] as { name <> ": the goal counts" }
  assert pressed_units(sent: run.sent) == [holdout_starter, holdout_starter]
    as { name <> ": the starter is used again after the loss" }
  assert list.length(choices_sent(run:)) == choices as name
}

pub fn a_bot_that_loses_three_times_reports_the_event_test() -> Nil {
  use <- owned_test.run(60_000)
  let event = holdout(event: 99, starter: 20_727, attacker: 20_971)
  let played = fn(struck) {
    holdout_run(
      event:,
      starter: 20_727,
      held: quest_plan_support.holding(quest: 4978, credits: [#(0, 1)]),
      turns: 1,
      pressed: fn(press) {
        [holdout_running(event: 99), ..holdout_wave(0x2400 + press, 5.0)]
      },
      succeeded: [],
      struck:,
      chosen: [],
    )
  }
  // The results 1, 5 and 8 of 0x67c: out of time, out of the area and cancelled.
  let lost =
    played(fn(press, _) {
      let result = case press {
        1 -> soldier_event_result.FailTimeOut
        2 -> soldier_event_result.FailLeaveArea
        _ -> soldier_event_result.ScriptCancel
      }
      [
        go_of(cast_id: 90, units: [0x2400 + press]),
        holdout_ended(event: 99, result:),
        tutorial_bot_support.destroyed(unit_id: 0x2400 + press),
      ]
    })
  assert list.length(pressed_units(sent: lost.sent)) == 3
    as "three presses, and no fourth"
  let assert [#(4978, Some(1), aside_kind.EventLost, reason)] =
    asides_of(run: lost)
    as "the goal is set aside as lost"
  assert string.contains(reason, "99") && string.ends_with(reason, "1 5 8")
    as reason
  // A win that the goal does not count went to a closed goal.
  let uncounted =
    played(fn(press, _) {
      list.append(holdout_kill(0x2400 + press), [
        holdout_ended(event: 99, result: soldier_event_result.Success),
      ])
    })
  assert list.length(pressed_units(sent: uncounted.sent)) == 1
    as "a won event is not pressed again"
  let assert [#(4978, Some(1), aside_kind.EventWonUncounted, _)] =
    asides_of(run: uncounted)
    as "the win the goal did not count is reported"
  Nil
}

pub fn a_press_that_starts_nothing_is_reported_test() -> Nil {
  use <- owned_test.run(60_000)
  let run =
    holdout_run(
      event: holdout(event: 99, starter: 20_727, attacker: 20_971),
      starter: 20_727,
      held: quest_plan_support.holding(quest: 4978, credits: [#(0, 1)]),
      turns: 1,
      pressed: fn(_) { [] },
      succeeded: [],
      struck: fn(_, _) { [] },
      chosen: [],
    )
  assert pressed_units(sent: run.sent) == [holdout_starter, holdout_starter]
    as "the starter is used once more, and no third time"
  assert int.sum(run.advances) >= 20_000
    as "each use is waited 10 s for its 0x67b"
  let assert [#(4978, Some(1), aside_kind.EventNotStarted, reason)] =
    asides_of(run:)
    as "the goal is set aside as not started"
  assert string.contains(reason, "20727") as reason
}

/// The bot's Extermination (Spell4 46006), a circle of 3.5 metres on the player that strikes
/// from 1000 to 3000 ms after its start.
const extermination = 46_006

/// What a fight under a warning gave: the run, and each place the bot moved to with the time
/// it did, those before the first press apart.
type Warned {
  Warned(
    run: PeerRun,
    stand: #(Float, Float),
    steps: List(#(Int, #(Float, Float))),
    warned_at: Int,
  )
}

/// A 0x7ff of the Battle Beast's Extermination on the player at `at`.
fn warning_of(at at: #(Float, Float)) -> Frame {
  let place =
    SpellPosition(
      x: float32.to_bits(at.0),
      y: float32.to_bits(0.0),
      z: float32.to_bits(at.1),
    )
  message_support.encoded_frame(
    spell_started.message_id,
    spell_started.encode(
      SpellStarted(
        ..tutorial_bot_support.started(
          cast_id: 91,
          spell4_id: extermination,
          root: extermination,
          caster: 0x2001,
        ),
        primary_target_unit_id: player,
        initial_positions: [
          SpellInitialPosition(
            unit_id: player,
            target_flags: 2,
            position: place,
            yaw: float32.to_bits(0.0),
            anchor_unit_id: 0,
          ),
        ],
      ),
    ),
  )
}

/// A fight with one Battle Beast, on a route or as a slay of the tutorial's play, whose first
/// press is answered with a warning when `warned` says so. The beast dies at the first press
/// made 3500 ms or more into the run's clock.
fn warned_fight(on_route on_route: Bool, warned warned: Bool) -> Warned {
  let clock = process.new_subject()
  process.send(clock, 0)
  let taken = fn() {
    let assert Ok(time) =
      already_there.look(clock, because: "the run left its clock here")
    time
  }
  let now = fn() {
    let time = taken()
    process.send(clock, time)
    time
  }
  let pressed = process.new_subject()
  let moves = process.new_subject()
  let told_at = process.new_subject()
  let watching =
    Watching(
      ..raw_socket(),
      passing: fn(ms) { process.send(clock, taken() + ms) },
      now:,
    )
  let moved = fn() {
    already_there.drained(
      from: moves,
      because: "the run told its moves in this process",
    )
  }
  let answer = fn(sent: List(Frame)) {
    list.flat_map(sent, fn(frame) {
      list.each(tutorial_bot_support.moved_places(frame), fn(at) {
        process.send(moves, #(now(), at))
      })
      case frame.message_id {
        0x009A -> {
          let nth = tutorial_bot_support.count(of: pressed)
          process.send(pressed, Nil)
          let answered = [
            tutorial_bot_support.confirmed_press(
              client_cast_id: cast_id_of(frame),
              spell4_id: 58_832,
            ),
            go_of(cast_id: 90, units: [0x2001]),
          ]
          let dead = case now() >= 3500 {
            True -> [tutorial_bot_support.death(unit_id: 0x2001, dead: 1)]
            False -> []
          }
          let warning = case nth, warned {
            0, True -> {
              let so_far = moved()
              list.each(so_far, process.send(moves, _))
              let assert Ok(#(_, stand)) = list.last(so_far)
                as "the bot stood before it pressed"
              process.send(told_at, #(now(), list.length(so_far), stand))
              [warning_of(at: stand)]
            }
            _, _ -> []
          }
          list.flatten([answered, warning, dead])
        }
        _ -> []
      }
    })
  }
  let run = case on_route {
    True ->
      hunting_run_watching(
        level: 3,
        bag: tutorial_bot_support.medic_bag,
        beasts: 1,
        hunts: 1,
        presses: 20,
        watching:,
        answer:,
      ).0
    False -> {
      let peer = tutorial_bot_support.scripted_peer(limit: socket_read.Open)
      pongs(peer:, presses: 20)
      let entry =
        list.append(
          tutorial_bot_support.entry_with(
            quest_id: 10_513,
            bag: tutorial_bot_support.medic_bag,
          ),
          tutorial_bot_support.standing_beside_the_player(
            unit_id: 0x2001,
            creature_id: battle_beast,
          ),
        )
      run_playing_over_peer(
        spawns: None,
        peer:,
        sources: wilds_sources([battle_beast]),
        watching:,
        answer:,
        playing: fn(env) {
          tutorial_bot.play_slay(
            game: peer.game,
            have: <<>>,
            entry:,
            env:,
            route_start: tutorial_bot_support.route_start,
            start_zone: tutorial_bot_support.start_zone(),
            creatures: [battle_beast],
            kills: 1,
          )
        },
      )
    }
  }
  let all = moved()
  case
    already_there.drained(
      from: told_at,
      because: "the warning was told in this process",
    )
  {
    [#(warned_at, before, stand)] ->
      Warned(run:, stand:, steps: list.drop(all, before), warned_at:)
    _ -> Warned(run:, stand: #(0.0, 0.0), steps: [], warned_at: 0)
  }
}

/// The metres between two places.
pub fn metres(from: #(Float, Float), to: #(Float, Float)) -> Float {
  let assert Ok(length) =
    float.square_root(
      { to.0 -. from.0 }
      *. { to.0 -. from.0 }
      +. { to.1 -. from.1 }
      *. { to.1 -. from.1 },
    )
  length
}

pub fn the_bot_never_walks_faster_than_a_player_runs_test() -> Nil {
  use <- owned_test.run(60_000)
  let fight = warned_fight(on_route: True, warned: True)
  assert list.length(fight.steps) >= 2
    as "the bot walks out of the circle in more than one step"
  let #(_, slow) =
    list.fold(
      fight.steps,
      #(#(fight.warned_at, fight.stand), []),
      fn(held, step) {
        let #(#(before_ms, before), slow) = held
        #(step, [#(step.0 - before_ms, metres(before, step.1)), ..slow])
      },
    )
  // The message holds a place in 32-bit floats, 0.5 mm apart this far from the origin, so a
  // length read back from it is out by up to a millimetre.
  assert list.all(slow, fn(step) { step.0 >= 250 && step.1 <=. 2.001 })
    as string.inspect(slow)
  let assert Ok(#(_, last)) = list.last(fight.steps)
  assert metres(fight.stand, last) >=. 5.2
    as "the bot ends outside the circle, with its hit radius and the margin"
}

pub fn a_bot_off_a_route_sends_what_it_sent_before_test() -> Nil {
  use <- owned_test.run(60_000)
  let quiet = warned_fight(on_route: False, warned: False)
  let warned = warned_fight(on_route: False, warned: True)
  assert warned.run.sent == quiet.run.sent as "the same bytes"
  assert warned.run.advances == quiet.run.advances as "the same waits"
  let on_route = warned_fight(on_route: True, warned: True)
  assert list.length(on_route.steps) >= 2
    as "the same warning moves a bot on a route"
}

// A tool whose target must be wounded, and the stands a press counted at.

/// A route over quest 8604, whose tool (Spell4 43164) takes a target at half health or less
/// (Prerequisite 17071), with a clock the watching reads.
pub fn protectors_run(
  presses presses: Int,
  units units: List(Frame),
  watching watching: Watching,
  answer answer: fn(List(Frame)) -> List(Frame),
) -> PeerRun {
  let peer = tutorial_bot_support.scripted_peer(limit: socket_read.Open)
  pongs(peer:, presses:)
  let #(run, _) =
    route_run(
      peer:,
      entry: ready_entry([
        quest_plan_support.told(quest: 8604, state: 1),
        ..units
      ]),
      // The server counts a stand of objective 15363 again: 2 stands for a count of 8.
      sources: quest_plan.Sources(
        ..wilds_sources([41_884]),
        reused: set.from_list([15_363]),
      ),
      turn: quests_only,
      watching:,
      answer:,
    )
  run
}

/// The strikes (0x9a) and tool presses (0x9d) the bot sent, in order.
fn strikes_and_tools(sent sent: List(Frame)) -> List(String) {
  list.filter_map(sent, fn(frame) {
    case frame.message_id {
      0x009A -> Ok("strike")
      0x009D -> Ok("tool")
      _ -> Error(Nil)
    }
  })
}

pub fn the_bot_wounds_a_unit_before_its_tool_test() -> Nil {
  use <- owned_test.run(60_000)
  // The first strike leaves the unit at 75 %, the second at 51 %, the third at 50 %: the tool
  // goes then, and not before, and the next strike kills the unit.
  let struck = process.new_subject()
  let run =
    protectors_run(
      presses: 60,
      units: tutorial_bot_support.protector(
        unit_id: 0x2500,
        health: 1000,
        x: 4600.65,
      ),
      watching: raw_socket(),
      answer: fn(sent) {
        list.flat_map(sent, fn(frame) {
          case frame.message_id {
            0x009A -> {
              let nth = tutorial_bot_support.count(of: struck)
              process.send(struck, Nil)
              let health = case nth {
                0 -> 750
                1 -> 510
                2 -> 500
                _ -> 0
              }
              tutorial_bot_support.strike_leaving(
                frame:,
                unit_id: 0x2500,
                health:,
              )
            }
            0x009D ->
              list.flat_map(tool_presses_in([frame]), fn(client_cast_id) {
                tutorial_bot_support.counted_tool(
                  client_cast_id:,
                  progress: 1,
                  of: 1,
                )
              })
            _ -> []
          }
        })
      },
    )
  let assert Played(played) = run.ended as string.inspect(run.ended)
  assert played.aside == [] as string.inspect(played.aside)
  assert strikes_and_tools(sent: run.sent)
    == ["strike", "strike", "strike", "tool", "strike"]
}

pub fn a_unit_that_dies_before_its_tool_is_replaced_and_then_set_aside_test() -> Nil {
  use <- owned_test.run(60_000)
  // Each strike kills. The bot takes the other unit, then waits one respawn for the first,
  // and after the third death sets the quest aside with the reason (the bound of 3 is the
  // bot's own, a guess).
  let struck = process.new_subject()
  let waited = process.new_subject()
  let back = process.new_subject()
  let run =
    protectors_run(
      presses: 60,
      units: list.append(
        tutorial_bot_support.protector(
          unit_id: 0x2500,
          health: 1000,
          x: 4600.65,
        ),
        tutorial_bot_support.protector(unit_id: 0x2501, health: 1000, x: 4590.0),
      ),
      watching: Watching(..raw_socket(), passing: fn(ms) {
        case ms == 60_000 {
          True -> process.send(waited, Nil)
          False -> Nil
        }
      }),
      answer: fn(sent) {
        let returned = case
          tutorial_bot_support.count(of: waited) > 0
          && tutorial_bot_support.count(of: back) == 0
        {
          True -> {
            process.send(back, Nil)
            [
              tutorial_bot_support.destroyed(unit_id: 0x2500),
              ..tutorial_bot_support.protector(
                unit_id: 0x2500,
                health: 1000,
                x: 4600.65,
              )
            ]
          }
          False -> []
        }
        let killed =
          list.flat_map(sent, fn(frame) {
            case frame.message_id {
              0x009A -> {
                let unit_id = case tutorial_bot_support.count(of: struck) {
                  1 -> 0x2501
                  _ -> 0x2500
                }
                process.send(struck, Nil)
                tutorial_bot_support.strike_leaving(frame:, unit_id:, health: 0)
              }
              _ -> []
            }
          })
        list.append(returned, killed)
      },
    )
  let assert Played(played) = run.ended as string.inspect(run.ended)
  let assert [aside] = played.aside as string.inspect(played.aside)
  assert aside.quest_id == 8604
  assert string.contains(aside.reason, "died before the tool")
    as string.inspect(aside)
  assert strikes_and_tools(sent: run.sent) == ["strike", "strike", "strike"]
  assert list.filter(run.advances, fn(ms) { ms == 60_000 }) == [60_000]
    as "one respawn's wait"
}

/// A run over the Defiled Protectors `units`, each a unit id and its place along x. Its
/// scripted server leaves the unit the bot last targeted at `struck` of the strike's number,
/// answers a tool press with `tool` of the press's number, client cast id and unit, and, with
/// `respawns`, brings every unit back after each wait of a respawn. Numbers start at 0.
fn protectors_scripted(
  units units: List(#(Int, Float)),
  respawns respawns: Bool,
  struck struck: fn(Int) -> Int,
  tool tool: fn(Int, Int, Int) -> List(Frame),
) -> PeerRun {
  let strikes = process.new_subject()
  let tools = process.new_subject()
  let moves = process.new_subject()
  let waited = process.new_subject()
  let back = process.new_subject()
  let told =
    list.flat_map(units, fn(unit) {
      tutorial_bot_support.protector(unit_id: unit.0, health: 1000, x: unit.1)
    })
  protectors_run(
    presses: 60,
    units: told,
    watching: Watching(..raw_socket(), passing: fn(ms) {
      case ms == 60_000 {
        True -> process.send(waited, Nil)
        False -> Nil
      }
    }),
    answer: fn(sent) {
      let returned = case
        respawns
        && tutorial_bot_support.count(of: waited)
        > tutorial_bot_support.count(of: back)
      {
        True -> {
          list.each(
            list.repeat(
              Nil,
              tutorial_bot_support.count(of: waited)
                - tutorial_bot_support.count(of: back),
            ),
            process.send(back, _),
          )
          list.append(
            list.map(units, fn(unit) {
              tutorial_bot_support.destroyed(unit_id: unit.0)
            }),
            told,
          )
        }
        False -> []
      }
      let answered =
        list.flat_map(sent, fn(frame) {
          case frame.message_id {
            0x009A -> {
              let nth = tutorial_bot_support.count(of: strikes)
              process.send(strikes, Nil)
              tutorial_bot_support.strike_leaving(
                frame:,
                unit_id: tutorial_bot_support.beside(
                  units:,
                  moves: tutorial_bot_support.recorded(in: moves),
                ),
                health: struck(nth),
              )
            }
            0x009D ->
              list.flat_map(
                tutorial_bot_support.tool_messages(sent: [frame]),
                fn(press) {
                  let nth = tutorial_bot_support.count(of: tools)
                  process.send(tools, Nil)
                  tool(nth, press.client_cast_id, press.target_unit_id)
                },
              )
            _ -> {
              list.each(moved_xs(frame), process.send(moves, _))
              []
            }
          }
        })
      list.append(returned, answered)
    },
  )
}

/// The units the tool presses (0x9d) were at, in order.
fn tool_targets(sent sent: List(Frame)) -> List(Int) {
  list.map(tutorial_bot_support.tool_messages(sent:), fn(press) {
    press.target_unit_id
  })
}

fn respawn_waits(run run: PeerRun) -> Int {
  list.count(run.advances, fn(ms) { ms == 60_000 })
}

pub fn a_count_clears_the_units_lost_before_it_test() -> Nil {
  use <- owned_test.run(60_000)
  // Of each pair of units the first struck dies and the second counts, eight times over:
  // eight units are lost, and never two in a row.
  let run =
    protectors_scripted(
      units: [#(0x2500, 4600.65), #(0x2501, 4570.0)],
      respawns: True,
      struck: fn(nth) {
        case nth % 3 {
          1 -> 500
          _ -> 0
        }
      },
      tool: fn(nth, client_cast_id, _) {
        tutorial_bot_support.counted_tool(
          client_cast_id:,
          progress: nth + 1,
          of: 8,
        )
      },
    )
  let assert Played(played) = run.ended as string.inspect(run.ended)
  assert played.aside == [] as string.inspect(played.aside)
  assert list.length(tool_targets(sent: run.sent)) == 8
  assert respawn_waits(run:) == 7 as "one wait for each pair after the first"
}

pub fn eight_counts_from_two_stands_are_waited_for_test() -> Nil {
  use <- owned_test.run(60_000)
  // 8604 asks 8 counts of Creature2 41884, which the world stands twice.
  let run =
    protectors_scripted(
      units: [#(0x2500, 4600.65), #(0x2501, 4570.0)],
      respawns: True,
      struck: fn(nth) {
        case nth % 2 {
          0 -> 500
          _ -> 0
        }
      },
      tool: fn(nth, client_cast_id, _) {
        tutorial_bot_support.counted_tool(
          client_cast_id:,
          progress: nth + 1,
          of: 8,
        )
      },
    )
  let assert Played(played) = run.ended as string.inspect(run.ended)
  assert played.aside == [] as string.inspect(played.aside)
  assert list.length(tool_targets(sent: run.sent)) == 8
  assert respawn_waits(run:) == 3 as "one wait for each pair after the first"
}

pub fn one_respawn_wait_that_brings_no_unit_sets_the_quest_aside_test() -> Nil {
  use <- owned_test.run(60_000)
  let run =
    protectors_scripted(
      units: [#(0x2500, 4600.65)],
      respawns: False,
      struck: fn(nth) {
        case nth {
          0 -> 500
          _ -> 0
        }
      },
      tool: fn(_, client_cast_id, _) {
        tutorial_bot_support.counted_tool(client_cast_id:, progress: 1, of: 8)
      },
    )
  let assert Played(played) = run.ended as string.inspect(run.ended)
  assert list.map(played.aside, fn(aside) { #(aside.quest_id, aside.kind) })
    == [#(8604, aside_kind.NoUnitStands)]
    as string.inspect(played.aside)
  assert respawn_waits(run:) == 1
}

pub fn a_unit_that_dies_in_the_tools_cast_costs_one_try_test() -> Nil {
  use <- owned_test.run(60_000)
  // The press is confirmed, the unit dies in the 2 s cast and the go counts nothing.
  let dies = fn(client_cast_id, unit_id) {
    [
      tutorial_bot_support.confirmed_press(client_cast_id:, spell4_id: 43_164),
      tutorial_bot_support.health_told(unit_id:, health: 0),
      tutorial_bot_support.death(unit_id:, dead: 1),
    ]
  }
  let one =
    protectors_scripted(
      units: [#(0x2500, 4600.65), #(0x2501, 4570.0)],
      respawns: False,
      struck: fn(nth) {
        case nth {
          0 | 1 -> 500
          _ -> 0
        }
      },
      tool: fn(nth, client_cast_id, unit_id) {
        case nth {
          0 -> dies(client_cast_id, unit_id)
          _ ->
            tutorial_bot_support.counted_tool(
              client_cast_id:,
              progress: 1,
              of: 1,
            )
        }
      },
    )
  let assert Played(played) = one.ended as string.inspect(one.ended)
  assert played.aside == [] as string.inspect(played.aside)
  assert list.length(list.unique(tool_targets(sent: one.sent))) == 2
    as "the other unit is pressed next"
  // The third such death in a row spends the tries.
  let every =
    protectors_scripted(
      units: [#(0x2500, 4600.65), #(0x2501, 4570.0), #(0x2502, 4540.0)],
      respawns: False,
      struck: fn(_) { 500 },
      tool: fn(_, client_cast_id, unit_id) { dies(client_cast_id, unit_id) },
    )
  let assert Played(played) = every.ended as string.inspect(every.ended)
  let assert [aside] = played.aside as string.inspect(played.aside)
  assert string.contains(aside.reason, "died before the tool")
    as string.inspect(aside)
  assert list.length(tool_targets(sent: every.sent)) == 3
}

pub fn a_tool_refused_as_too_healthy_is_pressed_again_lower_test() -> Nil {
  use <- owned_test.run(60_000)
  // The server answers the first press with 281: the bot strikes on, presses again and then
  // kills the unit.
  let run =
    protectors_scripted(
      units: [#(0x2500, 4600.65)],
      respawns: False,
      struck: fn(nth) {
        case nth {
          0 -> 500
          1 -> 400
          _ -> 0
        }
      },
      tool: fn(nth, client_cast_id, _) {
        case nth {
          0 -> [
            tutorial_bot_support.refused_with(
              client_cast_id:,
              spell4_id: 43_164,
              result: cast_result.to_value(cast_result.PrereqTargetCast),
            ),
          ]
          _ ->
            tutorial_bot_support.counted_tool(
              client_cast_id:,
              progress: 1,
              of: 1,
            )
        }
      },
    )
  let assert Played(played) = run.ended as string.inspect(run.ended)
  assert played.aside == [] as string.inspect(played.aside)
  assert strikes_and_tools(sent: run.sent)
    == ["strike", "tool", "strike", "tool", "strike"]
}

/// What the scripted server writes to a press on a body that counts: the confirmation and
/// the progress, and the quest done with the second count.
fn counted_press(
  client_cast_id client_cast_id: Int,
  progress progress: Int,
) -> List(Frame) {
  list.append(
    [
      tutorial_bot_support.confirmed_press(client_cast_id:, spell4_id: 41_294),
      quest_plan_support.credited(quest: 8050, slot: 0, progress:),
    ],
    case progress {
      2 -> [quest_plan_support.told(quest: 8050, state: 3)]
      _ -> []
    },
  )
}

/// The client cast id of the press (0x97) in the frame at the unit, if it is one.
fn press_of(frame frame: Frame, unit unit: Int) -> List(Int) {
  presses_at(sent: [frame], unit:)
}

pub fn a_stand_that_counted_is_not_pressed_again_after_its_respawn_test() -> Nil {
  use <- owned_test.run(60_000)
  // Quest2 8050 counts a stand once. The body at the first stand counts, is removed and
  // comes back there under a new unit id: the bot goes to the other stand.
  let #(run, _) =
    route_run(
      peer: tutorial_bot_support.scripted_peer(limit: socket_read.Open),
      entry: ready_entry(
        list.flatten([
          [quest_plan_support.told(quest: 8050, state: 1)],
          tutorial_bot_support.standing_at(
            unit_id: 0x2600,
            creature_id: 40_114,
            x: 4600.65,
          ),
          tutorial_bot_support.standing_at(
            unit_id: 0x2601,
            creature_id: 40_115,
            x: 4590.0,
          ),
        ]),
      ),
      sources: wilds_sources([40_114, 40_115]),
      turn: quests_only,
      watching: unwatched(),
      answer: fn(sent) {
        list.flat_map(sent, fn(frame) {
          case
            press_of(frame:, unit: 0x2600),
            list.append(
              press_of(frame:, unit: 0x2601),
              press_of(frame:, unit: 0x2602),
            )
          {
            [client_cast_id, ..], _ ->
              list.flatten([
                counted_press(client_cast_id:, progress: 1),
                [tutorial_bot_support.destroyed(unit_id: 0x2600)],
                tutorial_bot_support.standing_at(
                  unit_id: 0x2602,
                  creature_id: 40_114,
                  x: 4600.65,
                ),
              ])
            [], [client_cast_id, ..] ->
              counted_press(client_cast_id:, progress: 2)
            [], [] -> []
          }
        })
      },
    )
  let assert Played(played) = run.ended as string.inspect(run.ended)
  assert played.aside == [] as string.inspect(played.aside)
  assert pressed_units(sent: run.sent) == [0x2600, 0x2601]
}

pub fn a_press_that_did_not_count_leaves_its_stand_open_test() -> Nil {
  use <- owned_test.run(60_000)
  // The bot dies in its first cast, which counts nothing, so the body that comes back at
  // that stand is pressed. That one counts, and the next body there is left for the other
  // stand.
  let own = exile_unit()
  let #(run, _) =
    route_run(
      peer: tutorial_bot_support.scripted_peer(limit: socket_read.Open),
      entry: ready_entry(
        list.flatten([
          [quest_plan_support.told(quest: 8050, state: 1)],
          tutorial_bot_support.standing_at(
            unit_id: 0x2600,
            creature_id: 40_114,
            x: 4600.65,
          ),
        ]),
      ),
      sources: wilds_sources([40_114, 40_115]),
      turn: quests_only,
      watching: unwatched(),
      answer: fn(sent) {
        list.flat_map(sent, fn(frame) {
          case
            press_of(frame:, unit: 0x2600),
            press_of(frame:, unit: 0x2602),
            list.append(
              press_of(frame:, unit: 0x2601),
              press_of(frame:, unit: 0x2603),
            )
          {
            [client_cast_id, ..], _, _ -> [
              tutorial_bot_support.confirmed_press(
                client_cast_id:,
                spell4_id: 41_294,
              ),
              ..dying(own:, cooldown_ms: 0)
            ]
            [], [client_cast_id, ..], _ ->
              list.flatten([
                counted_press(client_cast_id:, progress: 1),
                [tutorial_bot_support.destroyed(unit_id: 0x2602)],
                tutorial_bot_support.standing_at(
                  unit_id: 0x2603,
                  creature_id: 40_114,
                  x: 4600.65,
                ),
                tutorial_bot_support.standing_at(
                  unit_id: 0x2601,
                  creature_id: 40_115,
                  x: 4590.0,
                ),
              ])
            [], [], [client_cast_id, ..] ->
              counted_press(client_cast_id:, progress: 2)
            [], [], [] ->
              case frame.message_id == choose_resurrection.message_id {
                True ->
                  list.flatten([
                    coming_back(own:),
                    [tutorial_bot_support.destroyed(unit_id: 0x2600)],
                    tutorial_bot_support.standing_at(
                      unit_id: 0x2602,
                      creature_id: 40_114,
                      x: 4600.65,
                    ),
                  ])
                False -> []
              }
          }
        })
      },
    )
  let assert Played(played) = run.ended as string.inspect(run.ended)
  assert played.aside == [] as string.inspect(played.aside)
  assert pressed_units(sent: run.sent) == [0x2600, 0x2602, 0x2601]
}

/// The sources of the bot on the ground in Malgrave, with the stored doors.
fn malgrave() -> quest_plan.Sources {
  quest_plan_support.malgrave_sources(
    faction: quest_plan_support.exile,
    spawned: quest_plan_support.ground_stands,
  )
}

/// The route's answer to a move: the same leg in the world the bot was moved to, the lab
/// (World 1833) or the ground (1061).
fn the_same_leg(
  world_id: Int,
  at: #(Float, Float, Float),
) -> Option(bot_state.Onward) {
  let zone = case world_id {
    1833 -> 4240
    _ -> 1928
  }
  stays_on_the_leg(sources: malgrave(), zone:)(world_id, at)
}

/// The accepted presses of the Unstable Ground (Spell4 64956) the peer confirms.
fn door_confirmed(nth: Int) -> List(Frame) {
  [tutorial_bot_support.confirmed_press(client_cast_id: nth, spell4_id: 64_956)]
}

/// Whether a movement command among these messages names the WorldLocation2 row's place on
/// the ground.
fn stepped_onto(sent sent: List(Frame), location location: Int) -> Bool {
  let place = quest_plan_support.place_of(location)
  list.any(moves_in(sent:), fn(at) {
    float.absolute_value(at.0 -. start_place.x(place)) <. 0.5
    && float.absolute_value(at.2 -. start_place.z(place)) <. 0.5
  })
}

pub fn a_door_that_moves_nobody_sets_one_quest_aside_by_name_test() -> Nil {
  // deadline: 20 s measured
  use <- owned_test.run(60_000)
  // Both presses of the Unstable Ground are confirmed and nobody is moved. The second comes
  // with the news that 7378, which Creature2 42670 receives on the ground, is achieved.
  let peer = tutorial_bot_support.scripted_peer(limit: socket_read.Open)
  let pressed = process.new_subject()
  let #(run, _) =
    route_run_moved(
      peer:,
      entry: ready_entry(
        list.flatten([
          tutorial_bot_support.standing_beside_the_player(
            unit_id: 0x2400,
            creature_id: 36_236,
          ),
          tutorial_bot_support.standing_beside_the_player(
            unit_id: 0x2500,
            creature_id: 42_670,
          ),
          [quest_plan_support.told(quest: 7375, state: 1)],
        ]),
      ),
      sources: malgrave(),
      turn: quests_only,
      moved: the_same_leg,
      watching: unwatched(),
      answer: fn(sent) {
        let turning =
          list.any(sent, fn(frame) {
            frame.message_id == quest_turn_in.message_id
          })
        case list.any(sent, fn(frame) { frame.message_id == 0x0097 }) {
          True -> {
            let nth = tutorial_bot_support.count(of: pressed) + 1
            process.send(pressed, Nil)
            case nth {
              1 -> door_confirmed(1)
              _ ->
                list.append(door_confirmed(2), [
                  quest_plan_support.told(quest: 7378, state: 2),
                ])
            }
          }
          False if turning -> [
            quest_plan_support.told(quest: 7378, state: 3),
          ]
          False -> []
        }
      },
    )
  let assert Played(played) = run.ended as string.inspect(run.ended)
  assert list.map(played.aside, fn(aside) { #(aside.quest_id, aside.kind) })
    == [#(7375, aside_kind.NeedsRide)]
    as string.inspect(played.aside)
  let assert [aside] = played.aside
  assert string.contains(aside.reason, "36236") as aside.reason
  assert turn_ins(run:) == [#(7378, 0)] as "the run goes on"
}

pub fn away_from_the_leg_a_quest_is_called_in_or_carried_back_test() -> Nil {
  // deadline: 20 s measured
  use <- owned_test.run(60_000)
  // The bot is moved to the lab with four quests achieved. Quest2 7375, 7376 and 7384 hold
  // flag 0x8, handed in over the communicator; 7378 does not, and Creature2 42670 receives
  // it on the ground: back by the pad at WorldLocation2 29589.
  let peer = tutorial_bot_support.scripted_peer(limit: socket_read.Open)
  let reads = process.new_subject()
  let back = process.new_subject()
  let #(run, _) =
    route_run_moved(
      peer:,
      entry: ready_entry(
        list.map([7375, 7376, 7384, 7378], quest_plan_support.told(
          quest: _,
          state: 2,
        )),
      ),
      sources: malgrave(),
      turn: quests_only,
      moved: the_same_leg,
      watching: unwatched(),
      answer: fn(sent) {
        process.send(reads, Nil)
        let turned =
          list.map(
            bot_frames.decoded(
              sent,
              quest_turn_in.message_id,
              quest_turn_in.decode,
            ),
            fn(turn) { quest_plan_support.told(quest: turn.quest_id, state: 3) },
          )
        case
          tutorial_bot_support.count(of: reads),
          stepped_onto(sent:, location: 29_589),
          tutorial_bot_support.count(of: back)
        {
          1, _, _ -> moved_to(world_id: 1833)
          _, True, 0 -> {
            process.send(back, Nil)
            list.append(
              moved_to(world_id: 1061),
              tutorial_bot_support.standing_beside_the_player(
                unit_id: 0x2500,
                creature_id: 42_670,
              ),
            )
          }
          _, _, _ -> turned
        }
      },
    )
  let assert Played(_) = run.ended as string.inspect(run.ended)
  assert turn_ins(run:) == [#(7375, 1), #(7376, 1), #(7384, 1), #(7378, 0)]
  let assert [_, _, _, on_the_ground] =
    positions_of(run:, which: fn(frame) {
      frame.message_id == quest_turn_in.message_id
    })
  let #(before, _) = list.split(run.sent, on_the_ground)
  assert stepped_onto(sent: before, location: 29_589)
    as "the bot is back before it hands in to the creature"
}

/// A run that is moved to the lab with what `told` gives, whose route asks for `order` there
/// and ends elsewhere, with the server's move back where `moves` is True.
fn asked_away(
  order order: bot_state.Turn,
  told told: List(Frame),
  moves moves: Bool,
) -> #(PeerRun, List(bot_state.Standing)) {
  let peer = tutorial_bot_support.scripted_peer(limit: socket_read.Open)
  let reads = process.new_subject()
  let back = process.new_subject()
  route_run_moved(
    peer:,
    entry: ready_entry(told),
    sources: malgrave(),
    turn: fn(standing) {
      case standing.world == 1833 {
        True -> order
        False -> bot_state.EndRoute
      }
    },
    moved: the_same_leg,
    watching: unwatched(),
    answer: fn(sent) {
      process.send(reads, Nil)
      case
        tutorial_bot_support.count(of: reads),
        moves && stepped_onto(sent:, location: 29_589),
        tutorial_bot_support.count(of: back)
      {
        1, _, _ -> moved_to(world_id: 1833)
        _, True, 0 -> {
          process.send(back, Nil)
          moved_to(world_id: 1061)
        }
        _, _, _ -> []
      }
    },
  )
}

pub fn the_bot_goes_back_before_a_hunt_or_a_ride_test() -> Nil {
  // deadline: 20 s measured
  use <- owned_test.run(60_000)
  let onward =
    bot_state.Onward(
      leg: bot_state.NewLeg,
      zone: 35,
      sources: malgrave(),
      spawns: None,
      places: dict.new(),
    )
  list.each(
    [
      bot_state.HuntOne(creatures: [73_464]),
      bot_state.RideTo(node_id: 195, onward:),
    ],
    fn(order) {
      let #(run, stood) = asked_away(order:, told: [], moves: True)
      let assert Played(played) = run.ended as string.inspect(run.ended)
      assert played.stopped == None
      assert stepped_onto(sent: run.sent, location: 29_589)
        as "onto the pad first"
      assert list.map(stood, fn(standing) { standing.world }) == [1833, 1061]
        as "the order is asked again on the ground"
    },
  )
  // A way back that fails stops the run, for a hunt and for a quest of the ground: 7378 is
  // handed in to Creature2 42670 there.
  list.each(
    [
      #(bot_state.HuntOne(creatures: [73_464]), []),
      #(bot_state.PlayQuest, [quest_plan_support.told(quest: 7378, state: 2)]),
    ],
    fn(row) {
      let #(run, _) = asked_away(order: row.0, told: row.1, moves: False)
      let assert Played(played) = run.ended as string.inspect(run.ended)
      let assert Some(stops.StuckAfterTheLanding(step: "the way back", ..)) =
        played.stopped
        as string.inspect(played.stopped)
      assert played.aside == [] as "no quest is set aside for the way"
    },
  )
}

pub fn a_third_death_on_the_way_back_stops_the_run_test() -> Nil {
  // deadline: 20 s measured
  use <- owned_test.run(60_000)
  // Each step onto the pad kills the bot, which wakes where it died. A fourth step would be
  // moved to the ground, so a run with no limit ends too.
  let own = exile_unit()
  let peer = tutorial_bot_support.scripted_peer(limit: socket_read.Open)
  let reads = process.new_subject()
  let killed = process.new_subject()
  let #(run, _) =
    route_run_moved(
      peer:,
      entry: ready_entry([]),
      sources: malgrave(),
      turn: fn(standing) {
        case standing.world == 1833 {
          True -> bot_state.HuntOne(creatures: [73_464])
          False -> bot_state.EndRoute
        }
      },
      moved: the_same_leg,
      watching: unwatched(),
      answer: fn(sent) {
        process.send(reads, Nil)
        let chose =
          list.any(sent, fn(frame) {
            frame.message_id == choose_resurrection.message_id
          })
        case
          tutorial_bot_support.count(of: reads),
          chose,
          stepped_onto(sent:, location: 29_589)
        {
          1, _, _ -> moved_to(world_id: 1833)
          _, True, _ -> coming_back(own:)
          _, _, True ->
            case tutorial_bot_support.count(of: killed) < 3 {
              True -> {
                process.send(killed, Nil)
                dying(own:, cooldown_ms: 0)
              }
              False -> moved_to(world_id: 1061)
            }
          _, _, False -> []
        }
      },
    )
  let assert Played(played) = run.ended as string.inspect(run.ended)
  let assert Some(stops.StuckAfterTheLanding(step: "the way back", ..)) =
    played.stopped
    as string.inspect(played.stopped)
  assert list.length(choices_sent(run:)) == 3
    as "each death is answered, the third too"
}

pub fn a_death_behind_a_door_keeps_the_place_test() -> Nil {
  // deadline: 20 s measured
  use <- owned_test.run(60_000)
  // The bot dies in the lab at a talk of 3170 to Creature2 10334 and takes the server's
  // offer. Wake Here brings it back with no 0xAD; a Holocrypt sends one of the same world,
  // 1833, and wakes it where it entered (`unit/life/life`, `leaving_for`).
  let own = exile_unit()
  // Creature2 10334 stands on the ground, or in the lab alone, as the bot's world has it. The
  // door into the lab is open to a character that completed 7375.
  let standing = fn(sources: quest_plan.Sources, spawned: List(Int)) {
    quest_plan.Sources(
      ..sources,
      zone_family: option.map(sources.zone_family, fn(family) {
        quest_plan.Family(..family, spawned: set.from_list(spawned))
      }),
    )
  }
  let sources_in = fn(world_id) {
    case world_id {
      1833 ->
        quest_plan.Sources(
          ..standing(malgrave(), []),
          doors: quest_plan_support.doors_standing(lab: [10_334]),
        )
      _ -> standing(malgrave(), [10_334])
    }
  }
  list.each([False, True], fn(holocrypt) {
    let peer = tutorial_bot_support.scripted_peer(limit: socket_read.Open)
    let reads = process.new_subject()
    let talks = process.new_subject()
    let #(run, stood) =
      route_run_moved(
        peer:,
        entry: ready_entry([
          quest_plan_support.told(quest: 7375, state: 3),
          quest_plan_support.told(quest: 3170, state: 1),
        ]),
        sources: standing(malgrave(), [10_334]),
        turn: quests_only,
        moved: fn(world_id, at) {
          option.map(the_same_leg(world_id, at), fn(onward) {
            bot_state.Onward(..onward, sources: sources_in(world_id))
          })
        },
        watching: unwatched(),
        answer: fn(sent) {
          process.send(reads, Nil)
          let talked = list.any(sent, fn(frame) { frame.message_id == 0x07EA })
          let chose =
            list.any(sent, fn(frame) {
              frame.message_id == choose_resurrection.message_id
            })
          case
            tutorial_bot_support.count(of: reads),
            talked,
            chose,
            tutorial_bot_support.count(of: talks)
          {
            1, _, _, _ ->
              list.append(
                moved_to(world_id: 1833),
                tutorial_bot_support.standing_beside_the_player(
                  unit_id: 0x2500,
                  creature_id: 10_334,
                ),
              )
            _, True, _, 0 -> {
              process.send(talks, Nil)
              dying(own:, cooldown_ms: 0)
            }
            _, _, True, _ ->
              case holocrypt {
                False -> coming_back(own:)
                True ->
                  list.flatten([
                    coming_back(own:),
                    moved_to(world_id: 1833),
                    tutorial_bot_support.standing_beside_the_player(
                      unit_id: 0x2500,
                      creature_id: 10_334,
                    ),
                  ])
              }
            _, True, _, _ -> [
              quest_plan_support.credited(quest: 3170, slot: 0, progress: 1),
              quest_plan_support.told(quest: 3170, state: 3),
            ]
            _, False, False, _ -> []
          }
        },
      )
    let assert Played(_) = run.ended as string.inspect(run.ended)
    assert list.length(choices_sent(run:)) == 1
    assert list.all(stood, fn(standing) { standing.leg == 0 })
      as "the leg stays"
    let assert Ok(last) = list.last(stood)
    assert last.world == 1833 as "the place is kept"
  })
}

pub fn a_quest_kill_is_followed_by_the_loot_request_test() -> Nil {
  use <- owned_test.run(20_000)
  // A kill may drop the quest's item, which stays on the ground until the client's loot
  // request (0x1ad) picks it up (`opcode.0x1ad`): the walker asks after its quest kill.
  let run = walked_kill(bag: tutorial_bot_support.medic_bag)
  let after_the_press =
    list.drop_while(run.sent, fn(frame) {
      frame.message_id != cast_ability.message_id
    })
  assert list.any(after_the_press, fn(frame) {
    frame.message_id == loot_vacuum.message_id
  })
    as "the loot is asked for after the kill's press"
}

/// How long the knockdown of Spell4 32620 lasts (Spell4Effects 65587).
const knockdown_ms = 2000

/// The 0x87f that puts the state on the player's unit, which is unit 1 (`opcode.0x87f`).
fn put_on_the_player(
  state state: crowd_control_state.CrowdControlState,
) -> Frame {
  message_support.encoded_frame(
    unit_cc_state_applied.message_id,
    unit_cc_state_applied.encode(UnitCcStateApplied(
      unit_id: 1,
      state:,
      instance_id: 1,
    )),
  )
}

/// The 0x880 that ends it (`opcode.0x880`).
fn ended_on_the_player(
  state state: crowd_control_state.CrowdControlState,
) -> Frame {
  message_support.encoded_frame(
    unit_cc_state_ended.message_id,
    unit_cc_state_ended.encode(UnitCcStateEnded(
      unit_id: 1,
      state:,
      cast_id: 1,
      instance_id: 1,
      keeps_flag_4_entries: 0,
    )),
  )
}

/// A play that makes one move, and the milliseconds of the run's clock that had passed at
/// each 0x637 it sent, in order.
type Moved {
  Moved(run: PeerRun, at_ms: List(Int))
}

/// What the server does to the player of a run that makes one move: the frames the entry
/// holds after its own, and the state it ends once the clock has moved `ends_after_ms`, if
/// it ends it.
type Holding {
  Holding(
    entry: List(Frame),
    ends: Option(crowd_control_state.CrowdControlState),
    ends_after_ms: Int,
    /// What the server writes in the answer to the entry's control grant.
    after_entry: List(Frame),
  )
}

/// A player the entry holds in `state` until the clock has moved `knockdown_ms`.
fn held_for_the_knockdown(
  state state: crowd_control_state.CrowdControlState,
) -> Holding {
  Holding(
    entry: [put_on_the_player(state:)],
    ends: Some(state),
    ends_after_ms: knockdown_ms,
    after_entry: [],
  )
}

/// Which move a run makes: the visit of the first marker of quest 10513, or the walk up to a
/// unit of Creature2 26016 for a press.
type Moving {
  Visiting
  Approaching
}

fn moved_once(moving moving: Moving, holding holding: Holding) -> Moved {
  let peer = tutorial_bot_support.scripted_peer(limit: socket_read.Open)
  let passed = process.new_subject()
  let moved = process.new_subject()
  let waited = fn() { int.sum(tutorial_bot_support.recorded(in: passed)) }
  let answer = fn(sent) {
    list.each(sent, fn(frame: Frame) {
      case frame.message_id {
        0x0637 -> process.send(moved, waited())
        _ -> Nil
      }
    })
    let granted =
      list.any(sent, fn(frame: Frame) { frame.message_id == 0x0635 })
    let after_entry = case granted {
      True -> holding.after_entry
      False -> []
    }
    case holding.ends {
      Some(state) ->
        case waited() >= holding.ends_after_ms {
          True -> [ended_on_the_player(state:), ..after_entry]
          False -> after_entry
        }
      None -> after_entry
    }
  }
  let watching =
    Watching(..unwatched(), socket_in_settled: False, passing: fn(ms) {
      process.send(passed, ms)
    })
  let entry =
    list.append(
      tutorial_bot_support.entry_with(
        quest_id: 10_513,
        bag: tutorial_bot_support.medic_bag,
      ),
      holding.entry,
    )
  let sources = quest_plan_support.sources()
  let run = case moving {
    Visiting ->
      run_over_peer_until(
        spawns: None,
        peer:,
        entry:,
        sources:,
        route_start: 10_513,
        watching:,
        answer:,
      )
    Approaching ->
      run_playing_over_peer(
        spawns: None,
        peer:,
        sources:,
        watching:,
        answer:,
        playing: fn(env) {
          tutorial_bot.play_press(
            game: peer.game,
            have: <<>>,
            entry: list.append(
              entry,
              tutorial_bot_support.standing_beside_the_player(
                unit_id: 0x2001,
                creature_id: 26_016,
              ),
            ),
            env:,
            start_zone: tutorial_bot_support.start_zone(),
            creature: 26_016,
          )
        },
      )
  }
  Moved(run:, at_ms: tutorial_bot_support.recorded(in: moved))
}

pub fn a_move_waits_until_the_server_ends_the_knockdown_test() -> Nil {
  use <- owned_test.run(20_000)
  let moved =
    moved_once(
      moving: Approaching,
      holding: held_for_the_knockdown(state: crowd_control_state.Knockdown),
    )
  assert list.first(moved.at_ms) == Ok(knockdown_ms)
    as "the walk to the unit is sent once the server ended the knockdown"
}

pub fn a_visit_waits_until_the_server_ends_the_hold_test() -> Nil {
  use <- owned_test.run(60_000)
  // The states under which the client drops its own movement input
  // (`UnitHasCCStateFlag02`, `0x14045e630`).
  list.each(
    [
      crowd_control_state.Stun,
      crowd_control_state.Sleep,
      crowd_control_state.Root,
      crowd_control_state.Hold,
      crowd_control_state.Knockdown,
    ],
    fn(state) {
      let moved =
        moved_once(moving: Visiting, holding: held_for_the_knockdown(state:))
      assert list.first(moved.at_ms) == Ok(knockdown_ms)
        as string.inspect(state)
    },
  )
}

pub fn a_move_with_no_hold_lets_no_time_pass_test() -> Nil {
  use <- owned_test.run(20_000)
  let moved =
    moved_once(
      moving: Visiting,
      holding: Holding(entry: [], ends: None, ends_after_ms: 0, after_entry: []),
    )
  assert moved.at_ms == [0]
}

pub fn a_blinded_bot_moves_at_once_test() -> Nil {
  use <- owned_test.run(20_000)
  // Blind is not among the states the client's `0x14045e630` stops.
  let moved =
    moved_once(
      moving: Visiting,
      holding: held_for_the_knockdown(state: crowd_control_state.Blind),
    )
  assert moved.at_ms == [0]
}

pub fn a_dead_bot_does_not_wait_for_a_hold_test() -> Nil {
  use <- owned_test.run(20_000)
  // The bot dies at its entry, which ends its states, and is then told of a hold.
  let moved =
    moved_once(
      moving: Visiting,
      holding: Holding(
        entry: [tutorial_bot_support.death(unit_id: 1, dead: 1)],
        ends: None,
        ends_after_ms: 0,
        after_entry: [put_on_the_player(state: crowd_control_state.Root)],
      ),
    )
  assert moved.at_ms == [0]
}

pub fn a_hold_that_never_ends_stops_the_bot_and_names_the_state_test() -> Nil {
  use <- owned_test.run(20_000)
  // The 30 s the bot waits are its own limit, a guess.
  let moved =
    moved_once(
      moving: Visiting,
      holding: Holding(
        entry: [put_on_the_player(state: crowd_control_state.Root)],
        ends: None,
        ends_after_ms: 0,
        after_entry: [],
      ),
    )
  let stop =
    stops.HeldTooLong(state: crowd_control_state.Root, waited_ms: 30_000)
  let assert Played(played) = moved.run.ended as "a hold that stays is a stop"
  assert played.stopped == Some(stop)
  assert string.contains(stops.describe(stop:), "Root")
    as "the stop names the state"
  assert moved.at_ms == [] as "no move is sent while the hold stays"
  assert int.sum(moved.run.advances) == 30_000
}
