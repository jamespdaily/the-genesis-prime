//// The game connection's rule (`genesis_prime/connection/connection`), run as the
//// pure function it is: inputs in, new state and effects out, with the
//// client's messages built by `game_client`. These tests cover a player's death
//// and coming back.

import bots/game_client
import genesis_prime/connection/connection as game_connection
import genesis_prime/connection/state.{Settings}
import genesis_prime/data/message/cast_result
import genesis_prime/data/message/client_control_granted.{ClientControlGranted}
import genesis_prime/data/message/combat_log.{CombatLog}
import genesis_prime/data/message/combat_log_death.{CombatLogDeath}
import genesis_prime/data/message/combat_log_entry
import genesis_prime/data/message/combat_log_resurrect.{CombatLogResurrect}
import genesis_prime/data/message/disconnect_reason.{LostUserServer}
import genesis_prime/data/message/enter_world
import genesis_prime/data/message/float32
import genesis_prime/data/message/player_health.{PlayerHealth}
import genesis_prime/data/message/resurrection_window.{ResurrectionWindow}
import genesis_prime/data/message/spell_cast_refused
import genesis_prime/data/message/spell_finished
import genesis_prime/data/message/start_movement
import genesis_prime/data/message/unit_combat_state.{UnitCombatState}
import genesis_prime/data/message/unit_create_ghost
import genesis_prime/data/message/unit_death_state.{UnitDeathState}
import genesis_prime/data/message/unit_destroyed.{UnitDestroyed}
import genesis_prime/data/message/unit_health.{UnitHealth}
import genesis_prime/data/message/unit_stat_change
import genesis_prime/data/message/unit_stat_changed.{UnitStatChanged}
import genesis_prime/data/message/unit_stat_shield.{UnitStatShield}
import genesis_prime/data/world/start_place
import genesis_prime/map/message.{Join, Left, SeenBy} as map_message
import genesis_prime/platform/address/map_id.{MapId}
import genesis_prime/platform/socket/exchange.{AskGame, AskStore, FromGame} as connection_exchange
import genesis_prime/platform/socket/frame.{Frame}
import genesis_prime/platform/step/step.{
  type ConnectionStep, ConnectionId, LogError, LogWarning, Map, NoAnswerInTime,
  OwnEffect, Unwatch, Watch, WatchEnded, WatchId,
}
import genesis_prime/platform/store/store.{AccountId, ListCharacters, Select}
import genesis_prime/shared/combat/strike_tell
import genesis_prime/shared/unit/unit_fields
import genesis_prime/shared/unit/unit_news.{type News, Appeared, PeerNews}
import genesis_prime/unit/exchange.{type Request, AskMap, FromMap, TellMap}
import gleam/int
import gleam/list
import gleam/option.{None, Some}
import gleam/set
import map/map_support
import support/character_tables
import support/connection_rule_support as support
import support/fixture_tables
import support/game_connection_support.{Appears}
import support/join_support
import support/planted_table
import support/unit_driver
import tools/owned_test
import unit/cast/cast_support

// ------------------------------------------- a player's death and coming back
//
// Expected values come from the design of step G (the Design artifact of issue
// 368, its test list and failure table, and its shape review) and these places:
// 0x88c (unit, dead, 0, 0) (`opcode.0x88c`); death leaves the combat flag, so 0x89a
// (P, 0) follows (`death.combat_flag`); 0x247 of type 22 or 23 with the unit
// (`opcode.0x247.death`); the ghost's 0x262 of type 23 with the character's id,
// realm, name, race, class and gender, at the body's place, carrying the sheathed stat
// alone (`unit.weapon_sheathed`, `0x140096970`, `opcode.0x262.ghost`); 0x1b3's fields in wire order: the ghost,
// cost, penalty, dead, the choices, the caster bit, the cooldown and the forced
// release (`opcode.0x1b3`), with the server's choices 0 and Wake Here and Holocrypt
// (`death.server_choices`, `death.window`, `lua.GameLib.RezType`); 0x636 (0, reset
// 1, unit) (`opcode.0x636`); 0x15a (unit, choice, value) (`opcode.0x15a`); 57
// Caster_CannotBeDead for a press of a spell whose caster row has the dead bit,
// Paralytic Surge's row 43 among them (`cast.dead_player`,
// `Spell4.spell4ConditionsIdCaster`); the ghost's 0x637 needs no answer
// (`ghost.movement`); a player created with health 0 is created dead
// (`0x140457bc5`); 0xAD starts a move to another place and the entry burst follows
// (`0x1403b6de0`). The ghost's id is the map's unit id limit, 2^20, plus the
// player's unit id, and the Holocrypt place is the start of the character's race
// and faction in its world (the server's choices). A level-1 Engineer has 736
// health and a shield of 450 (`player.level1_base_health`,
// `player.level1_gear_properties`).

/// The tests' player's ghost: 2^20 + 5.
const ghost_unit_id = 1_048_581

pub fn a_player_struck_to_0_dies_with_0x88c_0x89a_off_and_0x247_type_22_then_sees_its_ghost_the_window_and_control_of_the_ghost_test() -> Nil {
  use <- owned_test.run(10_000)
  let #(_, taken) = game_connection_support.dead_in_world()
  let frames =
    game_connection_support.without_the_wear(game_connection_support.heard(
      taken,
      game_connection_support.keyed(),
    ))
  assert cast_support.ids(frames:)
    == [0x0938, 0x092F, 0x088C, 0x089A, 0x0247, 0x0262, 0x01B3, 0x0636]
    as "the shield and the health at 0, then 0x88c, 0x89a, 0x247, the ghost's 0x262, 0x1b3 and 0x636, in that order"
  assert game_connection_support.decoded(
      frames,
      0x088C,
      unit_death_state.decode,
    )
    == [
      UnitDeathState(
        unit_id: game_connection_support.own_unit_id,
        dead: 1,
        unread_3: 0,
        health: 0,
      ),
    ]
    as "0x88c: the player's unit is dead; the 5-bit and the 32-bit values 0"
  assert game_connection_support.decoded(
      frames,
      0x089A,
      unit_combat_state.decode,
    )
    == [
      UnitCombatState(
        unit_id: game_connection_support.own_unit_id,
        in_combat: 0,
      ),
    ]
    as "0x89a (P, 0): death does not take a unit out of combat in the client"
  assert game_connection_support.decoded(frames, 0x0247, combat_log.decode)
    == [
      CombatLog(
        entry: combat_log_entry.Death(CombatLogDeath(
          game_connection_support.own_unit_id,
        )),
      ),
    ]
    as "0x247 of type 22 for the player"
  let assert [ghost] =
    game_connection_support.decoded(frames, 0x0262, unit_create_ghost.decode)
    as "the ghost's 0x262 is of type 23"
  assert ghost.unit_id == ghost_unit_id
    && ghost.character_id == 42
    && ghost.realm_id == 5
    && ghost.name == "Ab Cd"
    && ghost.race_id == 1
    && ghost.class_id == 2
    && ghost.gender == 0
    && ghost.title_id == 0
    as "the character's id, the realm's id 5, its name, race, class, gender, and title 0: the tests' character has none (opcode.0x262.ghost, its last value; 0 is no CharacterTitle row)"
  let player =
    game_connection_support.player_in(game_connection_support.entered().1)
  assert ghost.bone_values == player.bone_values && ghost.bone_values != []
    as "the ghost wears the bone values of the player's own 0x262, which the character has (0x140096970, 0x140096970.ghost_fields)"
  assert ghost.tail.stats == [unit_fields.integer_stat(stat_id: 15, value: 1)]
    as "the ghost's list is the sheathed stat alone: the client's create reader is shared by every unit type (unit.weapon_sheathed)"
  assert ghost.tail.casts == [] && ghost.tail.cast_id == 0
    as "the ghost lists no cast: the casts a unit create lists are the ones a viewer's copy of a living player holds (opcode.0x262.casts)"
  let assert [start_movement.Position(at), start_movement.Rotation(_)] =
    ghost.tail.movement_commands
    as "a position and a rotation, as the player's own 0x262 starts"
  let body = game_connection_support.entry_place()
  assert at.x == float32.to_bits(start_place.x(body))
    && at.y == float32.to_bits(start_place.y(body))
    && at.z == float32.to_bits(start_place.z(body))
    as "at the body's place: where the player stood when it fell"
  assert game_connection_support.decoded(
      frames,
      0x01B3,
      resurrection_window.decode,
    )
    == [
      ResurrectionWindow(
        ghost_unit_id:,
        wake_here_cost: 0,
        death_penalty_ms: 0,
        dead: 1,
        choices: 3,
        caster_asked: 0,
        wake_here_cooldown_ms: 0,
        forced_release_ms: 0,
      ),
    ]
    as "the window: the ghost, no cost, penalty, cooldown or forced release, dead, Wake Here and Holocrypt"
  assert game_connection_support.decoded(
      frames,
      0x0636,
      client_control_granted.decode,
    )
    == [
      ClientControlGranted(
        echo_value: 0,
        reset_movement: 1,
        unit_id: ghost_unit_id,
      ),
    ]
    as "the ghost's movement to the client"
  let assert [
    unit_news.Shield(..),
    unit_news.Health(health: 0, dead: True),
    unit_news.Died,
    unit_news.CombatState(in_combat: False),
    unit_news.DeathLogged,
  ] = game_connection_support.news_broadcast(taken)
    as "the viewer is told the body's death, 0x89a off and the log line, and no ghost"
  Nil
}

pub fn a_viewer_writes_a_players_death_and_coming_back_for_a_unit_it_shows_and_nothing_for_one_it_does_not_test() -> Nil {
  use <- owned_test.run(10_000)
  let #(shown, _) =
    game_connection_support.feed(
      game_connection_support.in_world(),
      game_connection_support.event_of(Appears),
    )
  let written = fn(news) {
    game_connection_support.heard(
      game_connection_support.feed(
        shown,
        game_connection_support.sent_by_a_peer(game_connection_support.news_of(
          unit_id: 9,
          news:,
        )),
      ).1,
      game_connection_support.keyed(),
    )
  }
  assert game_connection_support.decoded(
      written(unit_news.Died),
      0x088C,
      unit_death_state.decode,
    )
    == [UnitDeathState(unit_id: 9, dead: 1, unread_3: 0, health: 0)]
  assert game_connection_support.decoded(
      written(unit_news.CameBack),
      0x088C,
      unit_death_state.decode,
    )
    == [UnitDeathState(unit_id: 9, dead: 0, unread_3: 0, health: 0)]
    as "0x88c dead 0: the unit stands again"
  assert game_connection_support.decoded(
      written(unit_news.DeathLogged),
      0x0247,
      combat_log.decode,
    )
    == [CombatLog(entry: combat_log_entry.Death(CombatLogDeath(9)))]
  assert game_connection_support.decoded(
      written(unit_news.CameBackLogged),
      0x0247,
      combat_log.decode,
    )
    == [CombatLog(entry: combat_log_entry.Resurrect(CombatLogResurrect(9)))]
  list.each(
    [
      unit_news.Died,
      unit_news.CameBack,
      unit_news.DeathLogged,
      unit_news.CameBackLogged,
    ],
    fn(news) {
      let #(_, taken) =
        game_connection_support.feed(
          game_connection_support.in_world(),
          game_connection_support.sent_by_a_peer(
            game_connection_support.news_of(unit_id: 9, news:),
          ),
        )
      assert support.writes(taken) == []
        as "a unit the client does not show is written nothing"
    },
  )
}

pub fn a_viewer_writes_a_players_death_and_coming_back_as_the_clients_frames_test() -> Nil {
  use <- owned_test.run(10_000)
  // The news a dying player's connection tells its viewer, and then its coming
  // back's, reach a viewer that shows the player as unit 9.
  let #(state, died) = game_connection_support.dead_in_world()
  let #(_, woke) =
    game_connection_support.read(state, game_connection_support.wake_here())
  let #(shown, _) =
    game_connection_support.feed(
      game_connection_support.in_world(),
      game_connection_support.event_of(Appears),
    )
  let written = fn(news: List(News)) {
    let #(_, frames) =
      list.fold(news, #(shown, []), fn(held, news) {
        let #(viewer, frames) = held
        let #(viewer, taken) =
          game_connection_support.feed(
            viewer,
            game_connection_support.sent_by_a_peer(
              game_connection_support.news_of(unit_id: 9, news:),
            ),
          )
        #(
          viewer,
          list.append(
            frames,
            game_connection_support.heard(
              taken,
              game_connection_support.keyed(),
            ),
          ),
        )
      })
    frames
  }
  let death = written(game_connection_support.news_broadcast(died))
  assert cast_support.ids(frames: death)
    == [0x0938, 0x0937, 0x088C, 0x089A, 0x0247]
    as "the shield and the health, then 0x88c, 0x89a and 0x247, in the order told"
  assert game_connection_support.decoded(death, 0x088C, unit_death_state.decode)
    == [UnitDeathState(unit_id: 9, dead: 1, unread_3: 0, health: 0)]
    as "opcode.0x88c: the unit dead"
  assert game_connection_support.decoded(
      death,
      0x089A,
      unit_combat_state.decode,
    )
    == [UnitCombatState(unit_id: 9, in_combat: 0)]
    as "opcode.0x89a: out of combat (death.combat_flag)"
  assert game_connection_support.decoded(death, 0x0247, combat_log.decode)
    == [CombatLog(entry: combat_log_entry.Death(CombatLogDeath(9)))]
    as "opcode.0x247.death: type 22"
  let back = written(game_connection_support.news_broadcast(woke))
  assert cast_support.ids(frames: back)
    == [0x0937, 0x0938, 0x088C, 0x0247, 0x07FF, 0x07F4, 0x093A]
  assert game_connection_support.decoded(back, 0x0937, unit_health.decode)
    == [UnitHealth(unit_id: 9, health: 736, dead: 0)]
    as "full health, 736 (player.level1_base_health)"
  assert game_connection_support.decoded(back, 0x0938, unit_stat_changed.decode)
    == [
      UnitStatChanged(
        unit_id: 9,
        change: unit_stat_change.Shield(UnitStatShield(value: 450)),
      ),
    ]
    as "the full shield, 450 (player.level1_gear_properties)"
  assert game_connection_support.decoded(back, 0x088C, unit_death_state.decode)
    == [UnitDeathState(unit_id: 9, dead: 0, unread_3: 0, health: 0)]
  assert game_connection_support.decoded(back, 0x0247, combat_log.decode)
    == [CombatLog(entry: combat_log_entry.Resurrect(CombatLogResurrect(9)))]
    as "opcode.0x247.death: type 23"
}

pub fn a_creatures_killing_strike_on_a_player_mid_cast_ends_the_cast_with_0x7fe_to_it_and_every_viewer_told_its_start_test() -> Nil {
  use <- owned_test.run(10_000)
  let state =
    game_connection_support.watched_by(
      game_connection_support.medic_in_world(),
      [2],
    )
  let #(state, _) =
    game_connection_support.feed(
      state,
      game_connection_support.beast_appears(unit_id: 40),
    )
  let #(state, pressed) =
    game_connection_support.press_paralytic_surge(state:, client_cast_id: 1)
  let assert [unit_news.CastStarted(start:)] =
    game_connection_support.news_broadcast(pressed)
    as "the viewer is told the cast's start; its round waits on the Beast's answer"
  let assert [#(40, key)] = game_connection_support.strikes_told(pressed)
  let #(state, taken) = game_connection_support.killed(state)
  assert list.contains(
    game_connection_support.decoded(
      game_connection_support.heard(taken, game_connection_support.keyed()),
      0x07FE,
      spell_finished.decode,
    ),
    spell_finished.SpellFinished(cast_id: start.cast_id),
  )
    as "the client does not end its own casts when it dies: the server's 0x7fe ends the live cast"
  assert list.contains(
    game_connection_support.news_broadcast(taken),
    unit_news.CastFinished(cast_id: start.cast_id),
  )
    as "and the viewer told its start is told its finish"
  let #(_, late) =
    game_connection_support.feed(state, game_connection_support.landed(key:))
  assert !list.contains(game_connection_support.written_ids(late), 0x07F4)
    as "the round that closes after the death has no go: the cast is over"
}

pub fn a_dead_players_press_of_an_ability_with_the_dead_bit_is_refused_57_and_strikes_nothing_test() -> Nil {
  use <- owned_test.run(10_000)
  let #(state, _) =
    game_connection_support.feed(
      game_connection_support.medic_in_world(),
      game_connection_support.beast_appears(unit_id: 40),
    )
  let #(state, _) = game_connection_support.killed(state)
  let #(_, taken) =
    game_connection_support.press_paralytic_surge(state:, client_cast_id: 2)
  let assert [Frame(message_id: 0x07FC, body:)] =
    game_connection_support.heard(taken, game_connection_support.keyed())
    as "one 0x7fc"
  let assert Ok(refused) = spell_cast_refused.decode(body)
  assert refused.result == cast_result.CasterCannotBeDead
    as "57 Caster_CannotBeDead: Paralytic Surge's caster row 43 has the dead bit"
  assert game_connection_support.strikes_told(taken) == []
    && !support.stops(taken)
}

pub fn a_dead_players_press_of_an_ability_without_the_dead_bit_is_taken_as_the_livings_test() -> Nil {
  use <- owned_test.run(60_000)
  // The client checks only bit 0 of the caster row: without it, it sends the
  // press of a dead caster (cast.dead_player). Kept edit: row 43 (mask 1249, the caster
  // row of Paralytic Surge) with bit 0 cleared, since the only caster row of the fixture's
  // spells without bit 0 (Spell4Conditions 4, mask 0) is on none of the Medic's abilities.
  use tables <- fixture_tables.changed(table: "Spell4Conditions", id: 43, with: [
    #("conditionMask", planted_table.Integer(1248)),
  ])
  let living = game_connection_support.medic_with_beast_in_world(tables)
  let #(dead, _) = game_connection_support.killed(living)
  let #(_, alive_press) =
    game_connection_support.press_paralytic_surge(
      state: living,
      client_cast_id: 2,
    )
  let #(_, dead_press) =
    game_connection_support.press_paralytic_surge(
      state: dead,
      client_cast_id: 2,
    )
  assert game_connection_support.written_ids(alive_press) != [0x07FC]
    && list.length(game_connection_support.strikes_told(alive_press)) == 1
    as "the living Medic's press starts the cast and strikes the Beast"
  assert game_connection_support.written_ids(dead_press)
    == game_connection_support.written_ids(alive_press)
    && game_connection_support.strikes_told(dead_press)
    == game_connection_support.strikes_told(alive_press)
    as "the dead Medic's press is taken as the living's: the same frames, the same strike"
}

pub fn while_dead_every_0x637_is_dropped_and_after_coming_back_a_move_moves_the_body_test() -> Nil {
  use <- owned_test.run(10_000)
  let #(state, _) = game_connection_support.dead_in_world()
  // The ghost runs far from the body.
  let #(state, taken) =
    game_connection_support.read(
      state,
      game_connection_support.moves_message([
        game_client.position_command(x: 500.0, y: 300.0, z: 500.0),
      ]),
    )
  assert support.effects_of(taken) == []
    as "nothing to the map, the viewers or the fighters, nothing written, nothing refused: the client expects no answer to the ghost's moves"
  let #(_, malformed) =
    game_connection_support.read(
      state,
      game_connection_support.world_message(0x0637, <<>>),
    )
  let assert [line] = support.logs_of(step: malformed, level: LogError)
    as "a body the client's reader would refuse ends the connection, as for the living"
  assert support.says(line:, words: "does not decode")
    && game_connection_support.ask_request(malformed)
    == game_connection_support.save_asked_after_a_death(
      sequence: 1,
      place: game_connection_support.entry_place(),
    )
    as "a dead player's save keeps 0 (death.enter_dead); the body's place is saved before the end: where it fell"
  let #(state, _) =
    game_connection_support.read(state, game_connection_support.wake_here())
  let #(_, moved) =
    game_connection_support.read(state, game_connection_support.a_move(1.5))
  assert game_connection_support.moves_told(moved) == [1]
    && game_connection_support.told_the_map(moved)
    == [
      OwnEffect(step.Tell(
        to: Map(
          game_connection_support.camp_map(),
          game_connection_support.incarnation,
        ),
        request: AskGame(
          TellMap(told: map_message.Moved(
            unit: game_connection_support.own_address(),
            place: game_connection_support.standing_at(x: 1.5, y: 2.5, z: 3.5),
            seq: 1,
          )),
        ),
      )),
    ]
    as "the body moves again, and the dropped moves took no sequence number"
}

pub fn a_ghosts_0x637_the_clients_code_never_sends_ends_the_connection_after_saving_where_the_body_lies_test() -> Nil {
  use <- owned_test.run(10_000)
  // The client writes the ghost's moves as it writes the body's
  // (`ghost.movement`, `opcode.0x637`), so it never sends one the body's
  // movement refuses.
  let #(dead, _) = game_connection_support.dead_in_world()
  list.each(game_connection_support.refused_moves(), fn(refused) {
    let #(bytes, what) = refused
    let #(_, taken) = game_connection_support.read(dead, bytes)
    let assert [_] = support.logs_of(step: taken, level: LogError)
      as { what <> ": one error line says what the client sent" }
    assert game_connection_support.ask_request(taken)
      == game_connection_support.save_asked_after_a_death(
        sequence: 1,
        place: game_connection_support.entry_place(),
      )
      && support.writes(taken) == []
      as {
        what
        <> ": the place the body lies at is saved with health 0 (death.enter_dead), nothing written"
      }
  })
}

pub fn a_0x15a_the_rule_refuses_writes_nothing_and_logs_a_warning_and_one_the_clients_reader_refuses_ends_the_connection_test() -> Nil {
  use <- owned_test.run(10_000)
  // The living player's state equals the dead one's (the host holds no death: the unit does), so
  // each case makes its own state and reads it alone, in whatever order the cases stand.
  let dead_choice = fn(unit_id: Int, choice: Int, value: Int) {
    fn() {
      #(
        game_connection_support.dead_in_world().0,
        game_connection_support.choice_message(unit_id:, choice:, value:),
      )
    }
  }
  let refused = fn(make: fn() -> #(game_connection.State, BitArray)) {
    unit_driver.alone(fn() {
      let case_ = make()
      let #(_, taken) = game_connection_support.read(case_.0, case_.1)
      assert support.effects_of(taken)
        |> list.filter(fn(effect) {
          case effect {
            step.Log(..) -> False
            OwnEffect(_) | Watch(..) | Unwatch(..) | step.Stop -> True
          }
        })
        == []
        as "another unit, the ghost, a choice not offered, a nonzero value, the living: nothing changes"
      assert list.length(support.logs_of(step: taken, level: LogWarning)) == 1
        as "a warning names the refusal"
    })
  }
  list.each(
    [
      dead_choice(9, 1, 0),
      dead_choice(ghost_unit_id, 1, 0),
      dead_choice(game_connection_support.own_unit_id, 4, 0),
      dead_choice(game_connection_support.own_unit_id, 32, 0),
      dead_choice(game_connection_support.own_unit_id, 1, 5),
      fn() {
        #(
          game_connection_support.in_world(),
          game_connection_support.wake_here(),
        )
      },
    ],
    refused,
  )
  unit_driver.alone(fn() {
    let #(dead, _) = game_connection_support.dead_in_world()
    let #(_, malformed) =
      game_connection_support.read(
        dead,
        game_connection_support.world_message(0x015A, <<>>),
      )
    let assert [line] = support.logs_of(step: malformed, level: LogError)
      as "a body the client's reader would refuse ends the connection"
    assert support.says(line:, words: "does not decode")
      && game_connection_support.ask_request(malformed)
      == game_connection_support.save_asked_after_a_death(
        sequence: 1,
        place: game_connection_support.entry_place(),
      )
      as "a dead player's save keeps 0 (death.enter_dead); after the save of the place, as any end in the world"
  })
}

pub fn wake_here_writes_the_coming_back_in_the_clients_order_where_the_body_lies_and_a_later_strike_lands_test() -> Nil {
  use <- owned_test.run(10_000)
  let #(state, _) = game_connection_support.dead_in_world()
  let #(state, taken) =
    game_connection_support.read(state, game_connection_support.wake_here())
  let frames =
    game_connection_support.heard(taken, game_connection_support.keyed())
  assert list.map(frames, fn(frame) { frame.message_id })
    == [
      0x092F, 0x0938, 0x088C, 0x01B3, 0x0355, 0x0636, 0x0247, 0x07FF, 0x07F4,
      0x093A,
    ]
    as "0x92f full, the shield, 0x88c (P, 0), 0x1b3 dead 0, the ghost's 0x355, 0x636 for the body, 0x247 type 23, in that order"
  assert game_connection_support.decoded(frames, 0x092F, player_health.decode)
    == [
      PlayerHealth(
        unit_id: game_connection_support.own_unit_id,
        health: 736,
        reason_mask: 0,
      ),
    ]
    as "full health"
  assert game_connection_support.decoded(
      frames,
      0x0938,
      unit_stat_changed.decode,
    )
    == [
      UnitStatChanged(
        unit_id: game_connection_support.own_unit_id,
        change: unit_stat_change.Shield(UnitStatShield(value: 450)),
      ),
    ]
    as "the full shield"
  assert game_connection_support.decoded(
      frames,
      0x088C,
      unit_death_state.decode,
    )
    == [
      UnitDeathState(
        unit_id: game_connection_support.own_unit_id,
        dead: 0,
        unread_3: 0,
        health: 0,
      ),
    ]
  assert game_connection_support.decoded(
      frames,
      0x01B3,
      resurrection_window.decode,
    )
    == [
      ResurrectionWindow(
        ghost_unit_id:,
        wake_here_cost: 0,
        death_penalty_ms: 0,
        dead: 0,
        choices: 3,
        caster_asked: 0,
        wake_here_cooldown_ms: 0,
        forced_release_ms: 0,
      ),
    ]
  assert game_connection_support.decoded(frames, 0x0355, unit_destroyed.decode)
    == [UnitDestroyed(unit_id: ghost_unit_id, chest_world_object_delay: 0)]
  assert game_connection_support.decoded(
      frames,
      0x0636,
      client_control_granted.decode,
    )
    == [
      ClientControlGranted(
        echo_value: 0,
        reset_movement: 1,
        unit_id: game_connection_support.own_unit_id,
      ),
    ]
  assert game_connection_support.decoded(frames, 0x0247, combat_log.decode)
    == [
      CombatLog(
        entry: combat_log_entry.Resurrect(CombatLogResurrect(
          game_connection_support.own_unit_id,
        )),
      ),
    ]
  assert game_connection_support.news_broadcast_but_the_sprint(taken)
    == [
      unit_news.Health(health: 736, dead: False),
      unit_news.Shield(shield: 450),
      unit_news.CameBack,
      unit_news.CameBackLogged,
    ]
    as "the viewer is told the body's full health and shield, its coming back and the log line"
  let #(_, struck) =
    game_connection_support.feed(
      state,
      game_connection_support.a_beast_strike(
        game_connection_support.own_unit_id,
      ),
    )
  assert game_connection_support.decoded(
      game_connection_support.heard(struck, game_connection_support.keyed()),
      0x092F,
      player_health.decode,
    )
    == [
      PlayerHealth(
        unit_id: game_connection_support.own_unit_id,
        health: 735,
        reason_mask: 0,
      ),
    ]
    as "a later strike lands: the Beast's 12 mitigated to 3, 1 of it to health"
}

pub fn the_holocrypt_comes_back_as_wake_here_then_leaves_the_map_and_joins_at_the_start_of_the_race_and_faction_in_its_world_test() -> Nil {
  use <- owned_test.run(10_000)
  let #(_, chosen) = game_connection_support.holocrypt_chosen()
  assert game_connection_support.written_ids(chosen)
    == [
      0x092F, 0x0938, 0x088C, 0x01B3, 0x0355, 0x0636, 0x0247, 0x07FF, 0x07F4,
      0x093A,
    ]
    as "the coming back as Wake Here writes it, where the body lies"
  assert game_connection_support.news_broadcast_but_the_sprint(chosen)
    == [
      unit_news.Health(health: 736, dead: False),
      unit_news.Shield(shield: 450),
      unit_news.CameBack,
      unit_news.CameBackLogged,
    ]
    as "the old viewers are told the coming back; the unit's 0x355 is the map's PlayerUnseen when it takes the leave"
  assert game_connection_support.ask_request(chosen)
    == game_connection_support.leave_asked()
    as "the run of the map is asked to take the player out"
  let #(_, joining) = game_connection_support.holocrypt_joining()
  assert list.contains(support.effects_of(joining), Unwatch(watch: WatchId(2)))
    as "the old map's watch is dropped"
  let start = character_tables.novice_start_place()
  assert game_connection_support.without_start(
      game_connection_support.ask_request(joining),
    )
    == AskGame(AskMap(
      map: MapId(world_id: 3460, instance: 0),
      message: Join(
        joiner: ConnectionId(1),
        character: game_connection_support.world_character(),
        place: start,
        alive: True,
        hidden: set.new(),
        start: join_support.start(),
        ordinal: 1,
        stamp: step.Now(monotonic_ms: 0, filetime: 0),
        writer: None,
        plugs: [],
      ),
    ))
    as "a Dominion Cassian in World 3460: the Novice start's row 51596 is that world's start of its race and faction"
  let #(state, taken) = game_connection_support.at_the_holocrypt()
  assert game_client.without_passive_cast(
      ids: game_connection_support.written_ids(taken),
    )
    == list.append(
      game_client.holocrypt_entry_ids(),
      game_client.world_entry_character_ids,
    )
    as "the entry burst, 0xAD first: the client removes every unit and loads again (0x1403b6de0); no 0x25E, which the client's same game object already holds (opcode.0x25e.entry_order)"
  let assert [entered] =
    game_connection_support.decoded(
      game_connection_support.heard(taken, game_connection_support.keyed()),
      0x00AD,
      enter_world.decode,
    )
  assert entered.world_id == 3460
    && entered.position_x == float32.to_bits(start_place.x(start))
    && entered.position_y == float32.to_bits(start_place.y(start))
    && entered.position_z == float32.to_bits(start_place.z(start))
    as "0xAD at the Holocrypt place"
  assert game_connection_support.player_in(taken).unit_id == 6
    as "a new unit of the map's"
  assert support.watches(taken)
    == [
      #(
        WatchId(2),
        step.Unit(map_support.address_for(
          incarnation: game_connection_support.incarnation,
          number: 6,
          rank: 1,
        )),
      ),
    ]
    as "the unit the map started for the join is watched (the unit watches its map)"
  let #(_, watched) =
    game_connection_support.feed(
      state,
      game_connection_support.in_second_unit(
        game_connection_support.sent_by_the_map(SeenBy(
          by: map_support.address(number: 3),
          unit_id: game_connection_support.viewer_unit_id(3),
          generation: game_connection_support.viewer_sight(3),
        )),
      ),
    )
  let assert [PeerNews(news: Appeared(unit:, ..), unit_id: 6)] =
    game_connection_support.snapshot_items(watched)
  let assert [start_movement.Position(at), _] = unit.tail.movement_commands
  assert at.x == float32.to_bits(start_place.x(start))
    && at.z == float32.to_bits(start_place.z(start))
    as "a viewer at the start place is sent the player's 0x262 there"
}

/// The rest of a read belongs to the stay it was sent in (the Design, 4.2): the client
/// is a ghost until the join's 0xAD and sends its move and a second choice in the read that holds
/// the first, and the host tells the old stay's unit all three. A real unit takes them before its
/// `Leave` (the unit's message to the character is taken after the read's step): the first choice
/// brings the body back, so the second is refused `NotDead` with a warning in the old unit's step.
/// A unit that answered each tell at once would have ended before the rest arrived, and its
/// address then finds no process: the host's tell is dropped with the unit's debug line.
pub fn what_the_dead_client_sends_during_the_holocrypts_leave_and_join_is_taken_as_from_the_dead_test() -> Nil {
  use <- owned_test.run(10_000)
  // The client is in the world as a ghost until the join's 0xAD: it moves its ghost and may
  // choose again. The ghost has run far from the body and from the Holocrypt.
  let ghost_move =
    game_connection_support.moves_message([
      game_client.position_command(x: 500.0, y: 2.5, z: 500.0),
    ])
  let debug_lines = fn(taken) {
    support.logs_of(step: taken, level: step.LogDebug)
  }
  list.each(
    [
      #(
        "the unit takes the rest of the read before its Leave",
        True,
        fn(chosen) {
          assert list.length(support.logs_of(step: chosen, level: LogWarning))
            == 1
            as "the second choice is refused NotDead with a warning: the first brought the body back"
          assert game_connection_support.moves_told(chosen) == [1]
            as "the ghost's move reaches the unit while it is alive: it moves the body, the map is told, and the Leave follows"
        },
      ),
      #(
        "the unit has ended when the rest of the read reaches it",
        False,
        fn(chosen) {
          assert list.length(debug_lines(chosen)) == 2
            && support.logs_of(step: chosen, level: LogWarning) == []
            as "the move and the second choice are told to the ended unit's address, which no process holds: a debug line each"
          assert game_connection_support.moves_told(chosen) == []
            as "nothing of the ghost's reaches the map"
        },
      ),
    ],
    fn(row) {
      let #(order, after_the_tells, in_the_read) = row
      let #(state, _) = game_connection_support.dead_in_world()
      let read = fn() {
        game_connection_support.read(state, <<
          game_connection_support.holocrypt():bits,
          ghost_move:bits,
          game_connection_support.holocrypt():bits,
        >>)
      }
      let #(state, chosen) = case after_the_tells {
        True -> unit_driver.replying_after_the_tells(read)
        False -> read()
      }
      in_the_read(chosen)
      assert game_connection_support.ask_request(chosen)
        == game_connection_support.leave_asked()
        as order
      let #(state, joining) =
        game_connection_support.answer(
          state:,
          taken: chosen,
          outcome: step.Answer(FromGame(FromMap(Left))),
        )
      let #(_, joined) =
        game_connection_support.mapped(
          map_state: game_connection_support.map_after_a_stay(),
          taken: joining,
        )
      let #(_, burst) =
        game_connection_support.answer(
          state:,
          taken: joining,
          outcome: step.Answer(FromGame(FromMap(joined))),
        )
      assert !support.stops(burst)
        && support.asked(burst) == None
        && support.logs_of(step: burst, level: LogError) == []
        as {
          order
          <> ": nothing the client may send while dead ends the connection"
        }
      assert game_client.without_passive_cast(
          ids: game_connection_support.written_ids(burst),
        )
        == list.append(
          game_client.holocrypt_entry_ids(),
          game_client.world_entry_character_ids,
        )
        && game_connection_support.moves_told(burst) == []
        as {
          order
          <> ": the join's frames are the Holocrypt's, and the new stay is told no move of the ghost"
        }
      assert support.logs_of(step: burst, level: LogWarning) == []
        as { order <> ": the new stay's unit took nothing of the old read" }
      Nil
    },
  )
}

/// The client moved its ghost until the join's 0xAD reached it: a ghost's 0x637 that reaches the
/// server after the join's burst is dropped as the ghost's until the stay's first 0xF2 (the
/// stay's readiness `InWorldLoading`, `opcode.0x637`), and the body's next move after it is
/// taken.
pub fn a_ghosts_move_after_the_holocrypts_burst_is_dropped_until_the_first_0xf2_test() -> Nil {
  use <- owned_test.run(10_000)
  let ghost_move =
    game_connection_support.moves_message([
      game_client.position_command(x: 500.0, y: 2.5, z: 500.0),
    ])
  let #(state, _) = game_connection_support.dead_in_world()
  let #(state, chosen) =
    game_connection_support.read(state, game_connection_support.holocrypt())
  let #(state, joining) =
    game_connection_support.answer(
      state:,
      taken: chosen,
      outcome: step.Answer(FromGame(FromMap(Left))),
    )
  let #(_, joined) =
    game_connection_support.mapped(
      map_state: game_connection_support.map_after_a_stay(),
      taken: joining,
    )
  let #(state, _) =
    game_connection_support.answer(
      state:,
      taken: joining,
      outcome: step.Answer(FromGame(FromMap(joined))),
    )
  let #(state, late) = game_connection_support.read(state, ghost_move)
  assert game_connection_support.moves_told(late) == []
    && support.logs(late) == []
    as "a ghost's move that reaches the server after the burst is dropped too, until the client has loaded the world"
  let #(state, _) =
    game_connection_support.read(
      state,
      game_connection_support.terrain_loaded_message(6009),
    )
  let #(_, moved) =
    game_connection_support.read(state, game_connection_support.a_move(1.5))
  assert game_connection_support.moves_told(moved) == [1]
    as "after the stay's first 0xF2 a move moves the body, the first numbered since the dead dropped none"
}

pub fn the_holocrypt_of_a_world_with_no_start_of_the_race_and_faction_is_the_place_the_stay_entered_at_test() -> Nil {
  use <- owned_test.run(60_000)
  // The client's Novice start row (WorldLocation2 51596) is edited into World 0,
  // so World 3460 holds no start of the tests' race and faction: the server's
  // choice is the place the stay entered at (death.server_choices). A World 0
  // place is refused (opcode.0xad: it is no World row).
  use tables <- fixture_tables.changed(
    table: "WorldLocation2",
    id: 51_596,
    with: [#("worldId", planted_table.Integer(0))],
  )
  let fresh =
    game_connection_support.accepted(
      Settings(..game_connection_support.settings(), tables:),
    ).0
  assert game_connection_support.entry_place()
    != character_tables.novice_start_place()
    as "the place the stay entered at is not the Novice start"
  let #(state, _) =
    game_connection_support.entered_from(
      game_connection_support.in_select_from(fresh),
      game_connection_support.world_character(),
    )
  let #(state, _) =
    game_connection_support.killed(
      game_connection_support.watched_by(state, [2]),
    )
  let #(state, chosen) =
    game_connection_support.read(state, game_connection_support.holocrypt())
  let #(_, joining) =
    game_connection_support.answer(
      state:,
      taken: chosen,
      outcome: step.Answer(FromGame(FromMap(Left))),
    )
  assert game_connection_support.without_start(
      game_connection_support.ask_request(joining),
    )
    == AskGame(AskMap(
      map: game_connection_support.camp_map(),
      message: Join(
        joiner: ConnectionId(1),
        character: game_connection_support.world_character(),
        place: game_connection_support.entry_place(),
        alive: True,
        hidden: set.new(),
        start: join_support.start(),
        ordinal: 1,
        stamp: step.Now(monotonic_ms: 0, filetime: 0),
        writer: None,
        plugs: [],
      ),
    ))
}

pub fn the_map_ending_while_the_player_is_dead_saves_where_the_body_lies_and_ends_the_connection_test() -> Nil {
  use <- owned_test.run(10_000)
  let #(state, _) = game_connection_support.dead_in_world()
  let #(state, taken) =
    game_connection_support.feed(state, WatchEnded(WatchId(2), step.Crashed))
  assert game_connection_support.ask_request(taken)
    == game_connection_support.save_asked_after_a_death(
      sequence: 1,
      place: game_connection_support.entry_place(),
    )
    as "a dead player's save keeps 0 (death.enter_dead); the body's place: where it fell"
  assert support.writes(taken) == [] && !support.stops(taken)
  let #(_, ended) =
    game_connection_support.answer(
      state:,
      taken:,
      outcome: game_connection_support.place_saved(),
    )
  assert game_connection_support.disconnect(
      ended,
      game_connection_support.keyed(),
    )
    == LostUserServer
    as "the player is gone from the world with its map, dead or not: 0x036A reason 8"
}

pub fn a_holocrypt_leave_with_no_answer_ends_the_connection_test() -> Nil {
  use <- owned_test.run(10_000)
  let #(state, taken) = game_connection_support.holocrypt_chosen()
  let #(_, ended) =
    game_connection_support.answer(state:, taken:, outcome: NoAnswerInTime)
  assert game_connection_support.disconnect(
      ended,
      game_connection_support.keyed(),
    )
    == LostUserServer
    as "as the camp's leave: 0x036A reason 8 and the end"
}

pub fn a_refused_holocrypt_join_returns_to_character_select_test() -> Nil {
  use <- owned_test.run(10_000)
  let #(state, taken) = game_connection_support.holocrypt_joining()
  let #(state, refused) =
    game_connection_support.answer(
      state:,
      taken:,
      outcome: step.Answer(
        FromGame(
          FromMap(
            map_message.NotJoined(reason: map_message.NoLoadout(
              class_id: 1,
              faction_id: 166,
            )),
          ),
        ),
      ),
    )
  assert game_connection_support.written_ids(refused) == []
    as "the character is saved first, as a camp's is"
  assert list.length(support.logs_of(step: refused, level: LogWarning)) == 1
  let #(state, selected) =
    game_connection_support.answer(
      state:,
      taken: refused,
      outcome: game_connection_support.place_saved(),
    )
  assert game_connection_support.written_ids(selected) == [0x0594]
    as "the player is in no map: 0x0594 puts the client in character select, as the camp's leave does"
  let #(_, listing) =
    game_connection_support.read(state, game_connection_support.select_start())
  assert game_connection_support.ask_request(listing)
    == AskStore(Select(ListCharacters(AccountId(7))))
    as "a new character select takes the client's 0x07E0"
}

pub fn a_holocrypt_join_with_no_answer_ends_the_connection_test() -> Nil {
  use <- owned_test.run(10_000)
  let #(state, taken) = game_connection_support.holocrypt_joining()
  let #(_, ended) =
    game_connection_support.answer(state:, taken:, outcome: NoAnswerInTime)
  assert game_connection_support.disconnect(
      ended,
      game_connection_support.keyed(),
    )
    == LostUserServer
    as "as a play's join: 0x036A reason 8 and the end"
}

pub fn a_viewer_that_arrives_while_the_player_is_dead_gets_its_0x262_with_health_0_and_no_ghost_test() -> Nil {
  use <- owned_test.run(10_000)
  let #(state, _) = game_connection_support.dead_in_world()
  let #(_, taken) =
    game_connection_support.feed(
      state,
      game_connection_support.sent_by_the_map(SeenBy(
        by: map_support.address(number: 3),
        unit_id: game_connection_support.viewer_unit_id(3),
        generation: game_connection_support.viewer_sight(3),
      )),
    )
  let assert [PeerNews(news: Appeared(unit:, ..), unit_id:)] =
    game_connection_support.snapshot_items(taken)
  assert unit_id == game_connection_support.own_unit_id
    as "the body, not the ghost"
  assert list.contains(
    unit.tail.stats,
    unit_fields.integer_stat(stat_id: 0, value: 0),
  )
    as "stat 0, the health, is 0: the client creates the body dead"
}

pub fn a_viewer_that_arrives_after_a_hit_gets_the_players_shield_and_health_now_test() -> Nil {
  use <- owned_test.run(10_000)
  // The Beast's 12 is mitigated to 3: 2 from the shield of 450 and 1 from the
  // health of 736, as the strike tests above work them out.
  let #(state, _) =
    game_connection_support.feed(
      game_connection_support.in_world(),
      game_connection_support.a_beast_strike(
        game_connection_support.own_unit_id,
      ),
    )
  let #(_, taken) =
    game_connection_support.feed(
      state,
      game_connection_support.sent_by_the_map(SeenBy(
        by: map_support.address(number: 3),
        unit_id: game_connection_support.viewer_unit_id(3),
        generation: game_connection_support.viewer_sight(3),
      )),
    )
  let assert [PeerNews(news: Appeared(unit:, ..), ..)] =
    game_connection_support.snapshot_items(taken)
  assert list.contains(
    unit.tail.stats,
    unit_fields.integer_stat(stat_id: 20, value: 448),
  )
    as "stat 20, the shield, as the hit left it (opcode.0x938)"
  assert list.contains(
    unit.tail.stats,
    unit_fields.integer_stat(stat_id: 0, value: 735),
  )
    as "stat 0, the health, as the hit left it"
}

/// The tests' character entering with a saved health of 0, as the store
/// answers for a player that saved dead: the connection and the entry's step.
fn entered_dead() -> #(game_connection.State, ConnectionStep(Request)) {
  game_connection_support.entered_saved(
    in_character_select: game_connection_support.in_select(),
    character: game_connection_support.world_character(),
    saved_health: Some(0),
  )
}

/// The step after the client camped: its request, then its finish.
fn camp_finished(state: game_connection.State) -> ConnectionStep(Request) {
  let #(state, _) =
    game_connection_support.read(
      state:,
      bytes: game_connection_support.camp_request_message(True),
    )
  game_connection_support.read(
    state:,
    bytes: game_connection_support.camp_finished_message(),
  ).1
}

/// The ids of the burst of an entry that enters the player dead: 0xAD, the
/// player's 0x262, 0x19B, the reward properties 0x92C, the ability points 0x169, the flight path list 0x188, the contract tracks 0x7D3 and 0x252 after the quest log, the loadout with the innate and its 0x19F, 0x6BC, 0x6B4, the ghost's 0x262, 0x1B3, 0x636
/// for the ghost, 0xF1 and 0x61, then the zone channel (`death.enter_dead`,
/// `opcode.0x1b3.before_player`: 0x1B3 after 0x19B), then the daily login window's state.
const dead_entry_ids = [
  0x00AD,
  0x0262,
  0x019B,
  0x092C,
  0x0169,
  0x0188,
  0x025E,
  0x00AE,
  0x03BE,
  0x03A6,
  0x0507,
  0x035F,
  0x07D3,
  0x0252,
  0x0111,
  0x0111,
  0x0111,
  0x0111,
  0x0111,
  0x0111,
  0x0111,
  0x0111,
  0x0111,
  0x0111,
  0x0111,
  0x0111,
  0x0111,
  0x0111,
  0x01A0,
  0x019D,
  0x019F,
  0x06BC,
  0x06B4,
  0x0262,
  0x01B3,
  0x0636,
  0x00F1,
  0x0061,
  0x01DA,
  0x01BC,
  0x01BC,
  0x01BC,
  0x01BC,
  0x096E,
]

pub fn an_entry_at_a_saved_health_of_0_creates_the_player_dead_and_its_ghost_and_opens_the_window_in_the_clients_order_test() -> Nil {
  use <- owned_test.run(10_000)
  let #(_, taken) = entered_dead()
  let frames =
    game_connection_support.heard(taken, game_connection_support.keyed())
  assert game_client.without_passive_cast(ids: cast_support.ids(frames:))
    == dead_entry_ids
    as "the entry burst with the ghost's 0x262 and 0x1b3 after 0x19b and before 0x636, and no 0x88c, 0x89a or 0x247 (death.enter_dead)"
  let player = game_client.unit_create_player_in(frames:)
  assert player.unit_id == game_connection_support.own_unit_id
    && unit_fields.stat(tail: player.tail, stat_id: 0) == Ok(0)
    as "the player's own 0x262 carries stat 0 = 0: the client creates the unit dead (0x140457bc5)"
  assert unit_fields.stat(tail: player.tail, stat_id: 20) == Ok(0)
    as "and stat 20, the shield, 0: a player that enters dead holds none (the server's choice, player_life.entering)"
  let assert [ghost] =
    game_connection_support.decoded(frames, 0x0262, unit_create_ghost.decode)
    as "one 0x262 of type 23, the ghost's"
  assert ghost.unit_id == ghost_unit_id
    && ghost.character_id == 42
    && ghost.name == "Ab Cd"
    && ghost.tail.stats == [unit_fields.integer_stat(stat_id: 15, value: 1)]
    as "the character's ghost, with the sheathed stat alone"
  let assert [start_movement.Position(at), start_movement.Rotation(_)] =
    ghost.tail.movement_commands
  let body = game_connection_support.entry_place()
  assert at.x == float32.to_bits(start_place.x(body))
    && at.y == float32.to_bits(start_place.y(body))
    && at.z == float32.to_bits(start_place.z(body))
    as "at the body's place: the place the character is saved at (death.ghost_place)"
  assert game_connection_support.decoded(
      frames,
      0x01B3,
      resurrection_window.decode,
    )
    == [
      ResurrectionWindow(
        ghost_unit_id:,
        wake_here_cost: 0,
        death_penalty_ms: 0,
        dead: 1,
        choices: 3,
        caster_asked: 0,
        wake_here_cooldown_ms: 0,
        forced_release_ms: 0,
      ),
    ]
    as "0x1b3 with dead 1 and the choices, costs and timers a death in the world sends"
  assert game_connection_support.decoded(
      frames,
      0x0636,
      client_control_granted.decode,
    )
    == [
      ClientControlGranted(
        echo_value: 0,
        reset_movement: 1,
        unit_id: ghost_unit_id,
      ),
    ]
    as "the entry's 0x636 names the ghost: one for the player after 0x1b3 would hand control back to the body"
}

pub fn a_viewer_that_arrives_while_the_player_entered_dead_gets_health_0_and_shield_0_and_no_ghost_test() -> Nil {
  use <- owned_test.run(10_000)
  let #(state, _) = entered_dead()
  let #(_, taken) =
    game_connection_support.feed(
      state,
      game_connection_support.sent_by_the_map(SeenBy(
        by: map_support.address(number: 3),
        unit_id: game_connection_support.viewer_unit_id(3),
        generation: game_connection_support.viewer_sight(3),
      )),
    )
  let assert [PeerNews(news: Appeared(unit:, ..), unit_id:)] =
    game_connection_support.snapshot_items(taken)
  assert unit_id == game_connection_support.own_unit_id
    as "the body, not the ghost"
  assert list.contains(
      unit.tail.stats,
      unit_fields.integer_stat(stat_id: 0, value: 0),
    )
    && list.contains(
      unit.tail.stats,
      unit_fields.integer_stat(stat_id: 20, value: 0),
    )
    as "stat 0, the health, and stat 20, the shield, are 0"
}

/// The place the body lies at in the tests that move it: not the entry place.
fn body_place() -> start_place.Place {
  game_connection_support.standing_at(x: 11.5, y: 12.5, z: 13.5)
}

pub fn a_save_while_dead_carries_the_place_the_body_lies_at_not_the_ghosts_nor_the_entry_place_test() -> Nil {
  use <- owned_test.run(10_000)
  let #(dead, _) =
    game_connection_support.killed(game_connection_support.moved_to(
      state: game_connection_support.in_world(),
      x: 11.5,
      y: 12.5,
      z: 13.5,
    ))
  let #(dead, _) =
    game_connection_support.read(
      dead,
      game_connection_support.moves_message([
        game_client.position_command(x: 500.0, y: 300.0, z: 500.0),
      ]),
    )
  let at_the_body =
    game_connection_support.save_asked_after_a_death(
      sequence: 1,
      place: body_place(),
    )
  assert game_connection_support.ask_request(camp_finished(dead)) == at_the_body
    as "the camp's save: where the body fell, health 0; the ghost's run to 500, 300, 500 moved nothing, and the entry place is not saved"
  assert game_connection_support.ask_request(
      game_connection_support.feed(
        dead,
        step.OwnEvent(step.TimerFired(step.TimerId(2))),
      ).1,
    )
    == at_the_body
    as "and the 60 s save's"
}

pub fn an_entry_at_a_saved_health_of_0_starts_no_regeneration_and_saves_0_and_the_body_again_test() -> Nil {
  use <- owned_test.run(10_000)
  let #(state, taken) = entered_dead()
  assert !list.contains(support.timers_started(taken), step.TimerId(8))
    && !list.contains(support.timers_started(taken), step.TimerId(9))
    as "no health or shield timer: a dead player does not regenerate"
  let #(_, ticked) =
    game_connection_support.feed(
      state,
      step.OwnEvent(step.TimerFired(step.TimerId(8))),
    )
  assert support.writes(ticked) == []
    && game_connection_support.tells_to_players_but_moves(ticked) == []
    && game_connection_support.news_broadcast(ticked) == []
    as "a health tick that fires anyway writes nothing"
  assert game_connection_support.ask_request(camp_finished(state))
    == game_connection_support.save_asked_keeping(
      sequence: 1,
      place: game_connection_support.entry_place(),
      health: Some(0),
    )
    as "a camp before coming back saves 0 and the body's place again"
}

pub fn a_player_that_entered_dead_fights_no_one_a_strike_is_refused_dead_and_a_threat_sets_no_combat_flag_test() -> Nil {
  use <- owned_test.run(10_000)
  let #(state, _) = entered_dead()
  let #(state, threatened) =
    game_connection_support.feed(
      state,
      game_connection_support.foe(strike_tell.Threatened(unit_id: 7, life: 3)),
    )
  assert support.writes(threatened) == []
    && game_connection_support.told_creatures(threatened) == []
    as "no 0x89a and no stream to the creature"
  let #(_, taken) =
    game_connection_support.feed(
      state,
      game_connection_support.a_beast_strike(
        game_connection_support.own_unit_id,
      ),
    )
  assert support.writes(taken) == []
    && game_connection_support.tells_to_players_but_moves(taken) == []
    && game_connection_support.news_broadcast(taken) == []
  let assert [
    #(
      7,
      map_message.StrikeAnswered(
        answered: strike_tell.Answered(
          outcome: strike_tell.Refused(why: strike_tell.Dead),
          ..,
        ),
        ..,
      ),
    ),
  ] = game_connection_support.told_creatures(taken)
    as "the strike is refused Dead"
  Nil
}

pub fn a_player_that_entered_dead_wakes_here_as_after_a_death_in_the_world_test() -> Nil {
  use <- owned_test.run(10_000)
  let #(state, _) = entered_dead()
  let #(state, taken) =
    game_connection_support.read(state, game_connection_support.wake_here())
  let frames =
    game_connection_support.heard(taken, game_connection_support.keyed())
  assert cast_support.ids(frames:)
    == [
      0x092F, 0x0938, 0x088C, 0x01B3, 0x0355, 0x0636, 0x0247, 0x07FF, 0x07F4,
      0x093A,
    ]
    as "the coming back a death in the world writes (the wake here test above): full health, 0x88c (P, 0), 0x1b3 dead 0, the ghost removed, the body's control, the log"
  assert game_connection_support.decoded(frames, 0x092F, player_health.decode)
    == [
      PlayerHealth(
        unit_id: game_connection_support.own_unit_id,
        health: 736,
        reason_mask: 0,
      ),
    ]
    as "full health"
  assert game_connection_support.decoded(
      frames,
      0x0938,
      unit_stat_changed.decode,
    )
    == [
      UnitStatChanged(
        unit_id: game_connection_support.own_unit_id,
        change: unit_stat_change.Shield(UnitStatShield(value: 450)),
      ),
    ]
    as "and the maximum shield, from the 0 it entered with"
  // The save is taken before the strike: the unit that stands beside the state is the one the
  // strike changes, so the save of the state before it must come first (`unit_driver`).
  let #(_, saved) =
    game_connection_support.feed(
      state,
      step.OwnEvent(step.TimerFired(step.TimerId(2))),
    )
  assert game_connection_support.ask_request(saved)
    == game_connection_support.save_asked_keeping(
      sequence: 1,
      place: game_connection_support.entry_place(),
      health: Some(game_connection_support.full_health),
    )
    as "and the next save keeps the full health, not 0"
  let #(_, struck) =
    game_connection_support.feed(
      state,
      game_connection_support.a_beast_strike(
        game_connection_support.own_unit_id,
      ),
    )
  assert game_connection_support.decoded(
      game_connection_support.heard(struck, game_connection_support.keyed()),
      0x092F,
      player_health.decode,
    )
    == [
      PlayerHealth(
        unit_id: game_connection_support.own_unit_id,
        health: 735,
        reason_mask: 0,
      ),
    ]
    as "alive again: a strike lands, the Beast's 12 mitigated to 3, 1 of it to health"
}

pub fn a_player_that_entered_dead_chooses_the_holocrypt_and_joins_there_alive_and_full_test() -> Nil {
  use <- owned_test.run(10_000)
  let #(dead, _) = entered_dead()
  let #(_, chosen) =
    game_connection_support.read(dead, game_connection_support.holocrypt())
  assert game_connection_support.written_ids(chosen)
    == [
      0x092F, 0x0938, 0x088C, 0x01B3, 0x0355, 0x0636, 0x0247, 0x07FF, 0x07F4,
      0x093A,
    ]
    as "the coming back as Wake Here writes it"
  assert game_connection_support.ask_request(chosen)
    == game_connection_support.leave_asked()
    as "then the run of the map is asked to take the player out"
  let #(_, taken) = game_connection_support.at_the_holocrypt_from(dead:)
  assert game_client.without_passive_cast(
      ids: game_connection_support.written_ids(taken),
    )
    == list.append(
      game_client.holocrypt_entry_ids(),
      game_client.world_entry_character_ids,
    )
    as "the join at the Holocrypt place is a living entry: no ghost, no 0x1b3, and no second 0x25E"
  assert unit_fields.stat(
      tail: game_connection_support.player_in(taken).tail,
      stat_id: 0,
    )
    == Ok(game_connection_support.full_health)
    as "at full health"
}

pub fn a_player_dead_at_camp_enters_again_dead_at_the_body_and_a_character_never_saved_enters_alive_and_full_test() -> Nil {
  use <- owned_test.run(10_000)
  let #(state, _) =
    game_connection_support.killed(game_connection_support.moved_to(
      state: game_connection_support.in_world(),
      x: 11.5,
      y: 12.5,
      z: 13.5,
    ))
  let body =
    store.Character(
      ..game_connection_support.world_character(),
      place: Some(body_place()),
    )
  let #(_, entry) =
    game_connection_support.entered_saved(
      in_character_select: game_connection_support.camp_from(state),
      character: body,
      saved_health: Some(0),
    )
  assert game_client.without_passive_cast(
      ids: game_connection_support.written_ids(entry),
    )
    == dead_entry_ids
    as "the store's 0 from the dead save of the camp enters dead again"
  let frames =
    game_connection_support.heard(entry, game_connection_support.keyed())
  let assert [ghost] =
    game_connection_support.decoded(frames, 0x0262, unit_create_ghost.decode)
    as "one 0x262 of type 23"
  let assert [start_movement.Position(at), _] = ghost.tail.movement_commands
  assert at.x == float32.to_bits(start_place.x(body_place()))
    && at.y == float32.to_bits(start_place.y(body_place()))
    && at.z == float32.to_bits(start_place.z(body_place()))
    as "the ghost stands at the saved place, where the body fell, not at the first entry's place"
  let #(_, never_saved) =
    game_connection_support.entered_saved(
      in_character_select: game_connection_support.in_select(),
      character: game_connection_support.world_character(),
      saved_health: None,
    )
  assert game_client.without_passive_cast(
      ids: game_connection_support.written_ids(never_saved),
    )
    == game_connection_support.entry_ids_with_no_tradeskill()
    as "NULL is nothing saved: alive, no ghost, no 0x1b3"
  assert unit_fields.stat(
      tail: game_connection_support.player_in(never_saved).tail,
      stat_id: 0,
    )
    == Ok(game_connection_support.full_health)
    as "at full health"
}

// ------------------------------------------- the map is told the life
//
// What the connection tells its map when its player dies or wakes: a tell to the run of
// the player's map, for the player's connection (`map/map` `LifeChanged`), so the map
// keeps a dead player out of every creature's ring. A server choice (the Design of issue
// 496, section 2): the client holds no creature rule. The order is one sender's: the death's
// tell goes before the `StealthChanged(False)` that a death ends a stealthed player's casts
// with (`cast.died` tells the stealth last), and a waking's goes after its frames and news.

pub fn a_player_struck_to_0_tells_its_map_life_changed_false_before_its_stealths_end_and_once_test() -> Nil {
  use <- owned_test.run(10_000)
  let #(state, _) = game_connection_support.stealthed_stalker_kept_on_damage()
  let #(state, killed) = game_connection_support.killed(state)
  assert game_connection_support.told_the_map_decisions(killed)
    == [
      game_connection_support.map_tell(
        request: connection_exchange.AskGame(
          exchange.TellMap(told: map_message.LifeChanged(
            unit: game_connection_support.own_address(),
            alive: False,
          )),
        ),
      ),
      game_connection_support.map_tell(
        request: connection_exchange.AskGame(
          exchange.TellMap(told: map_message.StealthChanged(
            unit: game_connection_support.own_address(),
            stealthed: False,
          )),
        ),
      ),
    ]
    as "the death tells the map False before the stealth's end that the casts' end tells last (cast.died)"
  let #(_, refused) =
    game_connection_support.feed(
      state,
      game_connection_support.a_beast_strike(
        game_connection_support.own_unit_id,
      ),
    )
  assert game_connection_support.told_the_map_but_creatures(refused) == []
    as "a second strike is refused Dead: the player died once, so the map is told once"
}

pub fn wake_here_tells_the_map_life_changed_true_after_the_coming_backs_frames_and_the_holocrypt_tells_only_its_leave_test() -> Nil {
  use <- owned_test.run(10_000)
  let #(state, _) = game_connection_support.dead_in_world()
  let #(_, woke) =
    game_connection_support.read(state, game_connection_support.wake_here())
  assert game_connection_support.told_the_map_decisions(woke)
    == [
      game_connection_support.map_tell(
        request: connection_exchange.AskGame(
          exchange.TellMap(told: map_message.LifeChanged(
            unit: game_connection_support.own_address(),
            alive: True,
          )),
        ),
      ),
    ]
    as "Wake Here tells the map True once"
  let #(_, after_the_tell) =
    game_connection_support.written_around_the_map_tell(taken: woke)
  assert list.map(after_the_tell, fn(frame) { frame.message_id })
    == [0x07FF, 0x07F4, 0x093A]
    as "after the coming back's frames and the viewers' news the tell is followed by the sprint's start alone: its 0x7ff, 0x7f4 and the 0x93a of property 100"
  assert case
    game_connection_support.news_told_after_the_map_tell(taken: woke)
  {
    [
      unit_news.CastStarted(start:),
      unit_news.CastWent(..),
      unit_news.PropertiesChanged(..),
    ] -> start.spell4_id == game_connection_support.sprint_spell
    _ -> False
  }
    as "and each of the three is told to the viewers as the cast of Spell4 80529 starts, goes and changes property 100"
  let #(_, chosen) = game_connection_support.holocrypt_chosen()
  assert game_connection_support.told_the_map_decisions(chosen) == []
    as "the Holocrypt tells the map no life: the Leave follows at once"
  assert game_connection_support.ask_request(chosen)
    == game_connection_support.leave_asked()
    as "it asks the map for the Leave, which removes the player with its life copy"
}

pub fn an_entry_at_a_saved_health_of_0_joins_its_map_dead_and_any_other_entry_and_the_holocrypts_join_alive_test() -> Nil {
  use <- owned_test.run(10_000)
  let join_of = fn(saved_health) {
    let #(_, joining) =
      game_connection_support.joining_saved(
        in_character_select: game_connection_support.in_select(),
        character: game_connection_support.world_character(),
        saved_health:,
      )
    let assert AskGame(AskMap(message: Join(alive:, ..), ..)) =
      game_connection_support.ask_request(joining)
      as "the entry asks the map to take the player"
    alive
  }
  assert join_of(Some(0)) == False
    as "death.enter_dead: a player saved at health 0 enters dead"
  assert join_of(Some(500)) == True && join_of(None) == True
    as "a player saved above 0, or never saved, enters alive"
  let #(_, joining) = game_connection_support.holocrypt_joining()
  let assert AskGame(AskMap(message: Join(alive:, ..), ..)) =
    game_connection_support.ask_request(joining)
    as "the Holocrypt joins the map again"
  assert alive == True
    as "the Holocrypt comes back as Wake Here first: it joins alive"
}

pub fn a_killing_blow_tells_the_map_the_answer_before_the_death_test() -> Nil {
  use <- owned_test.run(10_000)
  // The answer to the creature's killing strike and the death are two tells of one
  // connection to one map, so the map takes them in this order and sends the creature the
  // answer before `PlayerDied` (`player_life`: the blow's answer is listed before the death).
  let #(_, killed) =
    game_connection_support.killed(game_connection_support.in_world())
  let names =
    list.map(game_connection_support.told_the_map(killed), fn(effect) {
      case effect {
        OwnEffect(step.Tell(
          request: connection_exchange.AskGame(exchange.TellMap(told: map_message.TellCreature(
            unit_id:,
            life:,
            payload: map_message.StrikeAnswered(..),
            ..,
          ))),
          ..,
        )) ->
          "the answer to creature "
          <> int.to_string(unit_id)
          <> " of life "
          <> int.to_string(life)
        OwnEffect(step.Tell(
          request: connection_exchange.AskGame(exchange.TellMap(told: map_message.LifeChanged(
            alive: False,
            ..,
          ))),
          ..,
        )) -> "the death"
        OwnEffect(step.Tell(
          request: connection_exchange.AskGame(exchange.TellMap(
            told: map_message.PlayerBroadcast(..),
          )),
          ..,
        )) -> "news for the viewers"
        _ -> "another tell"
      }
    })
  assert list.filter(names, fn(name) { name != "news for the viewers" })
    == ["the answer to creature 7 of life 3", "the death"]
    as "the killing blow's answer to the creature, then the death, both told to the map, with the news for the viewers among them"
}

pub fn the_ghosts_create_carries_only_stat_15_test() -> Nil {
  use <- owned_test.run(10_000)
  let #(_, taken) = game_connection_support.dead_in_world()
  let frames =
    game_connection_support.heard(taken, game_connection_support.keyed())
  let assert [ghost] =
    game_connection_support.decoded(frames, 0x0262, unit_create_ghost.decode)
    as "the ghost's 0x262 is of type 23"
  assert list.map(ghost.tail.stats, fn(stat) { stat.stat_id }) == [15]
    as "unit.weapon_sheathed: SetUnitStatsFromCreate is shared by every unit type, so the ghost's one stat is the sheathed one"
  assert ghost.tail.stats == [unit_fields.integer_stat(stat_id: 15, value: 1)]
    as "in the integer form, value 1"
}
