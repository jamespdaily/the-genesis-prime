//// Creatures on the whole server: the 0x0262 written for each planted spawn, the world's static
//// objects, a medic and an esper killing a planted beast, a Dagun that chases, fights, kills,
//// leashes and crashes, and the Sim-Turrets of the training simulation.
//// Every wait is for bytes the server writes, with a deadline a passing test never
//// reaches. The tree, the logins and the players come from `game_wire_support`.

import bots/game_client
import genesis_prime/connection/state as connection_state
import genesis_prime/data/message/cast_activate.{CastActivate}
import genesis_prime/data/message/combat_log
import genesis_prime/data/message/combat_log_entry
import genesis_prime/data/message/crowd_control_state
import genesis_prime/data/message/player_health
import genesis_prime/data/message/quest_objective_progress.{
  QuestObjectiveProgress,
}
import genesis_prime/data/message/spell_go
import genesis_prime/data/message/terrain_loaded.{TerrainLoaded}
import genesis_prime/data/message/transference_heal.{TransferenceHeal}
import genesis_prime/data/message/unit_cc_state_applied
import genesis_prime/data/message/unit_cc_state_ended
import genesis_prime/data/message/unit_create_creature
import genesis_prime/data/message/unit_destroyed
import genesis_prime/data/table/loader/store as table_store
import genesis_prime/data/world/spawn_id
import genesis_prime/platform/socket/frame.{type Frame}
import genesis_prime/root/server
import genesis_prime/shared/creature/creature_combat.{Combat}
import genesis_prime/shared/creature/creature_spawn
import genesis_prime/shared/unit/unit_fields
import gleam/int
import gleam/list
import pog
import shared/creature/spawn_support
import support/character_support
import support/character_tables
import support/driven_time
import support/fixture_tables
import support/game_connection_support
import support/game_wire_support.{
  beast_place, new_player, new_player_at_level, read_settled, send_play,
  start_with_creatures, world_with_spawns_respawning,
}
import support/login_support
import support/planted_table
import tools/owned_test
import unit/cast/cast_support

// Whole server: the 0x262 of each planted spawn and the unit ids a second bot sees need the map, the creatures and two connections under a listener
pub fn a_bot_entering_warfare_woods_is_written_one_0x262_for_each_planted_spawn_and_a_second_bot_sees_the_same_unit_ids_test() -> Nil {
  use <- owned_test.run(60_000)
  let time = driven_time.new()
  let started = start_with_creatures(time:)
  let pool = pog.named_connection(started.settings.pool.pool_name)
  let #(first, first_character) =
    new_player(started:, number: 1, character_name: "Zed Qu")
  character_support.move_to(
    pool:,
    character_id: first_character,
    world_id: 3460,
    world_zone_id: 5967,
    position: character_tables.exile_circle_centre(),
  )
  send_play(game: first, character_id: first_character)
  let #(_burst, have) = game_client.read_entry_kept(game: first, have: <<>>)
  let #(frames, _) =
    game_client.read_until(game: first, have:, found: fn(frames) {
      list.length(planted_creatures_in(frames:)) >= 54
    })
  let seen = planted_creatures_in(frames:)
  assert list.length(seen) == 54
    as "one 0x262 for each of the 54 spawns: the 27 Virtual Battle Beasts and the 27 Virtual Defense Daguns, all within 1024 units of the characters in Warfare Woods"
  let units = list.map(seen, fn(creature) { creature.unit_id })
  assert list.length(list.unique(units)) == 54
    && list.all(units, fn(unit_id) { unit_id > 0 && unit_id < 1_048_576 })
    as "each unit id is its own, never 0 and below 2^20"
  assert list.count(seen, fn(creature) { creature.creature_id == 73_464 }) == 27
    && list.count(seen, fn(creature) { creature.creature_id == 73_465 }) == 27
    as "opcode.0x262.creature: the Creature2 id of each spawn's creature"
  assert list.all(seen, fn(creature) {
    let values = #(
      creature.tail.display_info_id,
      creature.tail.outfit_info_id,
      creature.tail.faction_id,
      creature.tail.base_faction_id,
    )
    case creature.creature_id {
      73_464 -> values == #(26_565, 0, 1441, 1441)
      _ -> values == #(26_578, 0, 1442, 1442)
    }
  })
    as "each spawn's own values: the Battle Beast's display 26565, faction 1441 and base faction 1441, the Dagun's 26578, 1442 and 1442, and no outfit (the world database's rows and migration 0008's)"
  assert list.all(seen, fn(creature) {
    list.contains(
      creature.tail.stats,
      unit_fields.integer_stat(stat_id: 15, value: 1),
    )
  })
    as "unit.weapon_sheathed: each creature at rest is created sheathed, stat 15 in the integer form"
  let #(second, second_character) =
    new_player(started:, number: 2, character_name: "Ann Qu")
  character_support.move_to(
    pool:,
    character_id: second_character,
    world_id: 3460,
    world_zone_id: 5967,
    position: character_tables.exile_circle_centre(),
  )
  send_play(game: second, character_id: second_character)
  let #(_burst, have) = game_client.read_entry_kept(game: second, have: <<>>)
  let #(frames, _) =
    game_client.read_until(game: second, have:, found: fn(frames) {
      list.length(planted_creatures_in(frames:)) >= 54
    })
  assert list.sort(
      list.map(planted_creatures_in(frames:), fn(creature) { creature.unit_id }),
      int.compare,
    )
    == list.sort(units, int.compare)
    as "two players see one unit id for each creature"
  game_client.close(game: first)
  game_client.close(game: second)
  login_support.stop(started)
}

/// The creatures the frames create that are the planted Virtual Battle Beasts and
/// Virtual Defense Daguns; the creatures a kill objective's marker places in the same
/// world arrive in the same range and are not among them.
fn planted_creatures_in(
  frames frames: List(Frame),
) -> List(unit_create_creature.UnitCreateCreature) {
  list.filter(game_client.creatures_created_in(frames:), fn(creature) {
    creature.creature_id == 73_464 || creature.creature_id == 73_465
  })
}

// ------------------------------------------- a creature fights back, on the whole server
//
// Expected values come from the design of step F (the Design artifact of issue
// 367: its CI bot and its process tests 20, 21 and 22) and these places. The
// tests' characters are of the Dominion (faction 166), so the planted creature is
// a Virtual Defense Dagun, hostile to the Dominion (Faction2Relationship 1442-166
// level 0, `Creature2.73465`), with the Battle Beast's 52 health and attack: spell
// 5649's effect 184741 for 12 (`Spell4Effects.184741`) every attack interval of the
// creature kinds (a server choice: migration 0010; `spawn_support.kinds`), its own
// reach 5.0 + 2.0, run speed 10.0 (`0x1405b45e0`). The aggro range
// is 10 and the leash range 55 (migration 0010). A Medic of level 1 has 736 health
// and a shield of 450 (`player.level1_gear_properties`). The 0x908, 0x90a, 0x89a,
// 0x938, 0x92f and 0x638 are read as the client reads them (`opcode.0x908`,
// `opcode.0x90a`, `opcode.0x89a`, `opcode.0x938`, `opcode.0x92f`,
// `movement_command.kind_4`).

// ------------------------------------------- death and coming back, on the whole server
//
// Expected values come from the design of step G (test 12, the
// coming back's frames of tests 8 and 9) and these places: the client's Death
// addon sends 0x15a {its unit, 1 or 2, 0} for Wake Here and the Holocrypt
// (`lua.GameLib.RezType`); Wake Here writes 0x92f, 0x938, 0x88c, 0x1b3, 0x355,
// 0x636 and 0x247 in that order (`opcode.0x88c`, `opcode.0x1b3`,
// `opcode.0x247.death`), at full health and shield (`death.server_choices`), the
// values the player entered with in its 0x262 (stats 0 and 20); the Holocrypt
// writes the same, then the entry burst at the start of the race and faction in
// the world, else at the place the stay entered at (`death.server_choices`):
// World 1387 holds no Novice start, so the place a new test character stands at.

// ---- the Sim-Turrets of the Novice training simulation, on the whole server ----
//
// The world database stores the two Exile Sim-Turrets, Creature2 73494, as unit type 13
// rows 29178 and 29179 (`test/fixture/world_data_turrets`), 31.6 apart in World 3460 at
// (-105.661, -864.7596, 502.462) and (-112.69, -864.691, 470.817). Their stored factions
// are not read: migration 0029 stands them with faction 1441, Hostile to the Exile 167
// (Faction2Relationship 2943, level 0). Each charges Spell4 85469 (castTime 8000) every
// 3000 ms after its attack tick: the 0x7ff when the tick opens it, the 0x7f4 and the
// 0x7fe 8000 ms later. Objective 21288 (QuestObjective: type 2, count 2, data 73494,
// flags 0x203) is the fifth objective of quest 10518 (Quest2 objective04), so its
// progress is the 0x361 of index 4 (opcode.0x361), open once the four objectives
// before it are done (0x140553790, as `a_medic_at_the_marker_ring` holds). Paralytic
// Surge reaches 15 (Spell4 42352 targetMaxRange) and a creature's aggro range is 10
// (migration 0010).

// ------------------------------------------- a creature's state on a player, on the whole server

/// The cells of Spell4Effects 123152, the damage row of Spell4 52150 (Suppressing Fire), that make it
/// a Stun row aimed at a foe, as the client reads one (`Spell4Effects.effectType.4`: dataBits00 is
/// the state, 0 the Stun; durationTime 4,500 ms as the Stun row of Spell4 57627 holds), in the first
/// go alone (phaseFlags 1). They stand for no client row: the fixture holds no loadable special
/// with a state row, and the spell 57627 has no telegraph area, which a special's load requires.
fn the_damage_row_made_a_stun() -> List(
  #(String, Int, List(#(String, planted_table.Cell))),
) {
  [
    #("Spell4Effects", 123_152, [
      #("effectType", planted_table.Integer(4)),
      #("targetFlags", planted_table.Integer(4)),
      #("dataBits00", planted_table.Integer(0)),
      #("durationTime", planted_table.Integer(4500)),
      #("delayTime", planted_table.Integer(0)),
      #("flags", planted_table.Integer(0)),
      #("dataBits02", planted_table.Integer(0)),
      #("dataBits03", planted_table.Integer(0)),
      #("phaseFlags", planted_table.Integer(1)),
    ]),
  ]
}

// Whole server: the creature's go, the map's relay of its strike, the player's own timer and the three frames the client reads in their order need the creature, the map and the connection under a listener and the driven clock
pub fn a_creature_special_stuns_a_player_and_the_player_sees_it_listed_held_and_ended_test() -> Nil {
  use <- owned_test.run(60_000)
  use tables <- fixture_tables.changes(edits: the_damage_row_made_a_stun())
  a_dagun_stuns_a_player(tables:, spell4_id: 52_150, listed: [[123_152]])
}

// Whole server: the creature's go, the map's relay of its strike, the player's own timer and the three frames the client reads in their order, for a cast with no area row that strikes its own target, need the creature, the map and the connection under a listener and the driven clock
pub fn a_creature_special_with_no_area_row_stuns_a_player_by_its_own_target_test() -> Nil {
  use <- owned_test.run(60_000)
  // Spell4 57627 (Stemdragon Stun) as the fixture's own rows hold it: no area row, its damage
  // row 137743 and Stun row 138106 at targetFlags 2, castTime 1000, a go at 400 ms that strikes.
  // The player's base deflect chance is CreatureLevel row 101's 0.05 (BaseAvoidChance, column
  // unitPropertyValue01), taken to 0.0: a deflected strike is left out of its go, so the special's
  // go would list nobody, and the next special comes after its 10,000 ms cooldown, past the
  // 20,000 ms `advance_to_the_stun` waits (it failed under seed 129689818 this way).
  use tables <- fixture_tables.changed(table: "CreatureLevel", id: 101, with: [
    #("unitPropertyValue01", planted_table.Float(0.0)),
  ])
  a_dagun_stuns_a_player(tables:, spell4_id: 57_627, listed: [
    [137_743, 138_106],
  ])
}

/// The Dagun (hostile to the tests' Dominion characters, `spawn_support.dagun`) casts the special
/// of Spell4 `spell4_id` as the load of a creature of the client's rows builds it, standing 4
/// units in front of the player's start, inside its aggro range 10 and reach 7: the player's
/// client reads the go listing `listed` for its target, one 0x87f for a Stun and, 4,500 ms
/// after it was told, the 0x880 that ends it.
fn a_dagun_stuns_a_player(
  tables tables: table_store.Tables,
  spell4_id spell4_id: Int,
  listed listed: List(List(Int)),
) -> Nil {
  let assert Ok(special) =
    spawn_support.special_creature_over(
      tables: character_tables.content_over(tables),
      number: 1,
      creature_id: 17_079,
      spell4_id:,
    )
    as "the creature takes the Stun special"
  let dagun = spawn_support.dagun(number: 1, x: 0.0)
  let spawn =
    creature_spawn.Spawn(
      ..dagun,
      place: beast_place(x: -44.5, z: -96.5),
      combat: Combat(..dagun.combat, specials: special.combat.specials),
    )
  let time = driven_time.new()
  let started =
    login_support.start_with(time:, change: fn(settings) {
      server.Settings(
        ..settings,
        game: server.Served(..settings.game, settings: fn() {
          connection_state.Settings(..settings.game.settings(), tables:)
        }),
        world: server.World(
          ..settings.world,
          spawns: spawn_support.key_in(
            world_id: 1387,
            spawns: [spawn],
            respawn_ms: 1000,
          ),
        ),
      )
    })
  let #(player, character) =
    new_player_at_level(
      started:,
      number: 1,
      character_name: "Zed Qu",
      class_id: 4,
      level: 1,
    )
  send_play(game: player, character_id: character)
  let #(_, have) = game_client.read_entry_kept(game: player, have: <<>>)
  let assert Ok(loaded) =
    terrain_loaded.encode(TerrainLoaded(world_zone_id: 1100))
  game_client.send_world(
    game: player,
    message_id: terrain_loaded.message_id,
    body: loaded,
  )
  let #(_, have) = read_settled(time:, game: player, have:)
  // The player steps to 4 units behind the Dagun: the map's ring notices it, and the Dagun
  // starts its attack at its interval.
  game_client.move_to(game: player, clock: 100, x: -48.5, y: 2.5, z: -96.5)
  let #(frames, have) = read_settled(time:, game: player, have:)
  let #(told, have) =
    advance_to_the_stun(
      time:,
      game: player,
      have:,
      seen: frames,
      steps_left: 80,
    )
  // A cast of several gos tells each of them; the one that strikes lists the unit it struck. The
  // Dagun's own attack is told too, and its go lists other rows, so the go taken is the one that
  // lists the special's rows.
  let assert [go] =
    game_connection_support.decoded(told, 0x07F4, spell_go.decode)
    |> list.filter(fn(go) {
      list.map(go.targets, fn(target) {
        list.map(target.effects, fn(effect) { effect.spell4_effects_id })
      })
      == listed
    })
    as "the special's go reaches the player's client once and lists the state row: the client shows a state its go lists (opcode.0x87f.effect_delay)"
  // The client counts the state once the go's apply and the 0x87f have both arrived, whichever comes
  // second (`opcode.0x87f.effect_delay`), so the order of the two is not asserted.
  let applied =
    game_connection_support.decoded(told, 0x087F, unit_cc_state_applied.decode)
  let assert [
    unit_cc_state_applied.UnitCcStateApplied(
      state: crowd_control_state.Stun,
      ..,
    ) as applied,
  ] = applied
    as "the player's client takes one Stun"
  assert game_connection_support.decoded(
      told,
      0x0880,
      unit_cc_state_ended.decode,
    )
    == []
    as "the state is not ended with the go"
  driven_time.advance(time:, ms: 4500)
  let #(ended, _have) = read_settled(time:, game: player, have:)
  assert game_connection_support.decoded(
      ended,
      0x0880,
      unit_cc_state_ended.decode,
    )
    == [
      unit_cc_state_ended.UnitCcStateEnded(
        unit_id: applied.unit_id,
        state: crowd_control_state.Stun,
        cast_id: go.cast_id,
        instance_id: applied.instance_id,
        keeps_flag_4_entries: 0,
      ),
    ]
    as "the player's own timer ends it, 4,500 ms after it was told, with a 0x880 naming the instance the go listed"
  game_client.close(game: player)
  login_support.stop(started)
}

/// Moves the driven clock on in steps of 250 ms, up to 20 s, until the player's client has been
/// sent the state a creature's strike put on it (a 0x87f), and gives the frames read, which end
/// at that step, and the bytes beyond.
fn advance_to_the_stun(
  time time: driven_time.Time,
  game game: game_client.Game,
  have have: BitArray,
  seen seen: List(Frame),
  steps_left steps_left: Int,
) -> #(List(Frame), BitArray) {
  case list.any(seen, fn(frame) { frame.message_id == 0x087F }), steps_left {
    True, _ -> #(seen, have)
    False, 0 ->
      panic as "the creature's strike put no state on the player's client within 20 s of the clock"
    False, _ -> {
      driven_time.advance(time:, ms: 250)
      let #(frames, have) = read_settled(time:, game:, have:)
      advance_to_the_stun(
        time:,
        game:,
        have:,
        seen: list.append(seen, frames),
        steps_left: steps_left - 1,
      )
    }
  }
}

// ------------------------------------------- a creature that removes itself, on the whole server

/// The tables with the activate spell of the Seaspine Mollusk (Creature2 26462, Spell4 1817)
/// holding a DespawnUnit row beside its Activate row 2821: aimed at the primary target
/// (targetFlags 2) with delayTime 900 and no dataBits, the shape of Spell4Effects of Spell4
/// 49908; and the creature's prerequisite of its activate spell (9358) removed, which asks
/// for a quest's state the test does not hold. The edits stand for no client row.
fn with_a_despawning_activate_spell(
  body body: fn(table_store.Tables) -> Nil,
) -> Nil {
  let assert Ok(edited) =
    fixture_tables.change(
      rows: fixture_tables.rows(),
      table: "Creature2",
      id: 26_462,
      with: [#("prerequisiteIdActivateSpell00", planted_table.Integer(0))],
    )
  let assert Ok(rows) =
    fixture_tables.add(
      rows: edited,
      table: "Spell4Effects",
      copy_of: 2821,
      id: 99_097,
      with: [
        #("effectType", planted_table.Integer(97)),
        #("delayTime", planted_table.Integer(900)),
      ],
    )
  fixture_tables.on_rows(rows:, reaching: [], body:)
}

/// The player of this number enters the world and moves beside the spawn the test plants: its
/// connection, what it was sent and the bytes read so far. `holding` runs for the character
/// before it enters the world.
fn player_beside_the_spawn(
  started started: login_support.Started,
  time time: driven_time.Time,
  number number: Int,
  character_name character_name: String,
  holding holding: fn(Int) -> Nil,
) -> #(game_client.Game, List(Frame), BitArray) {
  let #(player, character) =
    new_player_at_level(
      started:,
      number:,
      character_name:,
      class_id: 4,
      level: 1,
    )
  holding(character)
  send_play(game: player, character_id: character)
  let #(entry, have) = game_client.read_entry_kept(game: player, have: <<>>)
  let assert Ok(loaded) =
    terrain_loaded.encode(TerrainLoaded(world_zone_id: 1100))
  game_client.send_world(
    game: player,
    message_id: terrain_loaded.message_id,
    body: loaded,
  )
  let #(entered, have) = read_settled(time:, game: player, have:)
  game_client.move_to(game: player, clock: 100, x: -46.5, y: 2.5, z: -96.5)
  let #(moved, have) = read_settled(time:, game: player, have:)
  #(player, list.flatten([entry, entered, moved]), have)
}

// Whole server: the press at the unit, the cast's go, the map's relay to the creature, the creature's own timer and the 0x355 the viewer's client reads need the connection, the map, the creature and the driven clock under a listener
pub fn a_player_who_uses_a_quest_creature_whose_spell_despawns_it_sees_it_removed_after_the_delay_test() -> Nil {
  use <- owned_test.run(60_000)
  use tables <- with_a_despawning_activate_spell
  // The Mollusk stands 4 units from the player's start; its activate cast takes 2000 ms
  // (Creature2 26462: activateSpellCastTime 2000), and the despawn row removes it 900 ms
  // after the go (the delay counted from the go is this server's guess).
  let mollusk =
    creature_spawn.Spawn(
      ..spawn_support.loaded(creature_id: 26_462, level: 1),
      id: spawn_id.SpawnId(1),
      place: beast_place(x: -44.5, z: -96.5),
    )
  let time = driven_time.new()
  let started =
    world_with_spawns_respawning(
      spawns: [mollusk],
      respawn_ms: 60_000,
      tables:,
      time:,
    )
  let #(player, shown, have) =
    player_beside_the_spawn(
      started:,
      time:,
      number: 1,
      character_name: "Zed Qu",
      holding: fn(_) { Nil },
    )
  let assert [seen] =
    list.filter(game_client.creatures_created_in(frames: shown), fn(creature) {
      creature.creature_id == 26_462
    })
    as "the player's client is shown the Mollusk once"
  let assert Ok(press) =
    cast_activate.encode(CastActivate(
      client_cast_id: 1,
      target_unit_id: seen.unit_id,
    ))
  game_client.send_world(
    game: player,
    message_id: cast_activate.message_id,
    body: press,
  )
  let #(started_frames, have) = read_settled(time:, game: player, have:)
  assert game_connection_support.decoded(
      started_frames,
      0x0355,
      unit_destroyed.decode,
    )
    == []
    as "the press removes nothing"
  driven_time.advance(time:, ms: 2000)
  let #(went, have) = read_settled(time:, game: player, have:)
  assert game_connection_support.decoded(went, 0x0355, unit_destroyed.decode)
    == []
    as "the go removes nothing before the row's delay"
  driven_time.advance(time:, ms: 900)
  let #(left, _have) = read_settled(time:, game: player, have:)
  let assert [removed] =
    game_connection_support.decoded(left, 0x0355, unit_destroyed.decode)
    as "the Mollusk is removed from the player's client 900 ms after the go"
  assert removed.unit_id == seen.unit_id
  game_client.close(game: player)
  login_support.stop(started)
}

// Whole server: the press, the cast's go, the map's relay to a second viewer, the release of the used object and the quest's progress need two connections, the map and the driven clock under a listener
pub fn a_quest_object_with_a_fluff_row_is_used_and_a_second_player_sees_it_end_test() -> Nil {
  use <- owned_test.run(60_000)
  // Creature2 26259 is the object of objective 8862 of quest 5891: activateSpellCastTime
  // 2000, activate spell 31873, whose Fluff row 59759 on the used unit lasts 5,000 ms.
  // A use that counts the object releases it (objective `ReleaseUnit`), and only a player
  // whose objective is open may use it, so the node ends with the object, at the go.
  let object =
    creature_spawn.Spawn(
      ..spawn_support.loaded(creature_id: 26_259, level: 1),
      id: spawn_id.SpawnId(1),
      place: beast_place(x: -44.5, z: -96.5),
    )
  let time = driven_time.new()
  let started =
    world_with_spawns_respawning(
      spawns: [object],
      respawn_ms: 60_000,
      tables: fixture_tables.shared(),
      time:,
    )
  let pool = pog.named_connection(started.settings.pool.pool_name)
  let #(watcher, _, watched_have) =
    player_beside_the_spawn(
      started:,
      time:,
      number: 2,
      character_name: "Ada Vy",
      holding: fn(_) { Nil },
    )
  let #(player, shown, have) =
    player_beside_the_spawn(
      started:,
      time:,
      number: 1,
      character_name: "Zed Qu",
      holding: fn(character) {
        let assert Ok(_) =
          pog.query(
            "insert into character_quest (character_id, quest_id, state, placeholder_objective_id, tracked, done_mask, progress, quest_ms_left, objective_ms_left, kill_mask, used_objective, used_spawn) values ($1, 5891, 1, 0, true, 0, '{0}', 0, '{0}', '{0,0,0,0,0,0}', '{}', '{}')",
          )
          |> pog.parameter(pog.int(character))
          |> pog.execute(pool)
          as "the character holds quest 5891"
        Nil
      },
    )
  let #(_, watched_have) =
    read_settled(time:, game: watcher, have: watched_have)
  let assert [seen] =
    list.filter(game_client.creatures_created_in(frames: shown), fn(creature) {
      creature.creature_id == 26_259
    })
    as "the player's client is shown the object once"

  let assert Ok(press) =
    cast_activate.encode(CastActivate(
      client_cast_id: 1,
      target_unit_id: seen.unit_id,
    ))
  game_client.send_world(
    game: player,
    message_id: cast_activate.message_id,
    body: press,
  )
  let #(_, have) = read_settled(time:, game: player, have:)
  let #(_, watched_have) =
    read_settled(time:, game: watcher, have: watched_have)
  driven_time.advance(time:, ms: 2000)
  let #(went, have) = read_settled(time:, game: player, have:)
  let #(watched, watched_have) =
    read_settled(time:, game: watcher, have: watched_have)
  assert game_connection_support.decoded(
      went,
      quest_objective_progress.message_id,
      quest_objective_progress.decode,
    )
    == [QuestObjectiveProgress(quest_id: 5891, objective_index: 0, progress: 1)]
    as "objective 8862 of quest 5891 advances at the go"
  let assert [go] =
    game_connection_support.decoded(
      watched,
      spell_go.message_id,
      spell_go.decode,
    )
    as "opcode.0x7f4: the second player gets the go"
  assert list.map(go.targets, fn(target) {
      #(
        target.unit_id,
        list.map(target.effects, fn(info) { info.spell4_effects_id })
          |> list.sort(by: int.compare),
      )
    })
    == [#(seen.unit_id, [59_759, 66_200])]
    as "the go lists the used unit with its Fluff row (Spell4Effects.effectType.17)"
  // The client destroys the nodes of a unit it removes (0x1404550d0).
  assert removed_units(went) == [seen.unit_id]
    && removed_units(watched) == [seen.unit_id]
    as "both players are sent the released object's 0x355"
  assert cast_support.finished_ids(went) == [go.cast_id]
    && cast_support.finished_ids(watched) == [go.cast_id]
    as "cast.target_node_end: the released object's node ends with it"

  driven_time.advance(time:, ms: 5000)
  let #(later, _) = read_settled(time:, game: player, have:)
  let #(others_later, _) =
    read_settled(time:, game: watcher, have: watched_have)
  assert cast_support.finished_ids(later) == []
    && cast_support.finished_ids(others_later) == []
    as "the cast ended once"
  game_client.close(game: player)
  game_client.close(game: watcher)
  login_support.stop(started)
}

// Whole server: the press at the tank, the cast's go, the map's relay, the creature's own timer, the kill the map shares and the quest's progress need the connection, the unit, the map and the creature under a listener and the driven clock
pub fn a_pressed_tank_counts_for_its_quest_on_the_wire_test() -> Nil {
  use <- owned_test.run(60_000)
  // Creature2 24255, the Hellfire Tank, one of the two of TargetGroup 3737, which objective
  // 8231 of quest 5583 asks to kill two of. Its activate cast takes 1000 ms (Creature2
  // activateSpellCastTime) and Spell4Effects 104399 takes all its health 3,000 ms after it.
  let tank =
    creature_spawn.Spawn(
      ..spawn_support.loaded(creature_id: 24_255, level: 6),
      id: spawn_id.SpawnId(1),
      place: beast_place(x: -44.5, z: -96.5),
    )
  let time = driven_time.new()
  let started =
    world_with_spawns_respawning(
      spawns: [tank],
      respawn_ms: 60_000,
      tables: fixture_tables.shared(),
      time:,
    )
  let pool = pog.named_connection(started.settings.pool.pool_name)
  let #(player, shown, have) =
    player_beside_the_spawn(
      started:,
      time:,
      number: 1,
      character_name: "Zed Qu",
      holding: fn(character) {
        let assert Ok(_) =
          pog.query(
            "insert into character_quest (character_id, quest_id, state, placeholder_objective_id, tracked, done_mask, progress, quest_ms_left, objective_ms_left, kill_mask, used_objective, used_spawn) values ($1, 5583, 1, 0, true, 0, '{0,0}', 0, '{0,0}', '{0,0,0,0,0,0}', '{}', '{}')",
          )
          |> pog.parameter(pog.int(character))
          |> pog.execute(pool)
          as "the character holds quest 5583"
        Nil
      },
    )
  let assert [seen] =
    list.filter(game_client.creatures_created_in(frames: shown), fn(creature) {
      creature.creature_id == 24_255
    })
    as "the player's client is shown the tank once"
  let assert Ok(press) =
    cast_activate.encode(CastActivate(
      client_cast_id: 1,
      target_unit_id: seen.unit_id,
    ))
  game_client.send_world(
    game: player,
    message_id: cast_activate.message_id,
    body: press,
  )
  let #(pressed, have) = read_settled(time:, game: player, have:)
  driven_time.advance(time:, ms: 1000)
  let #(went, have) = read_settled(time:, game: player, have:)
  driven_time.advance(time:, ms: 2999)
  let #(before, have) = read_settled(time:, game: player, have:)
  let early = list.flatten([pressed, went, before])
  assert game_client.deaths_in(frames: early) == []
    as "no 0x88c before 3,000 ms after the go"
  assert quest_progress(early) == []
    as "quest 5583 counts nothing at the press or the go"

  driven_time.advance(time:, ms: 1)
  let #(fell, _have) = read_settled(time:, game: player, have:)
  assert game_client.deaths_in(frames: fell) == [#(seen.unit_id, True)]
    as "0x88c for the tank at 3,000 ms"
  assert removed_units(fell) == [] as "no 0x355 beside it: the corpse lies"
  assert quest_progress(fell)
    == [QuestObjectiveProgress(quest_id: 5583, objective_index: 0, progress: 1)]
    as "objective 8231 of quest 5583 goes from 0 to 1 at the death"
  game_client.close(game: player)
  login_support.stop(started)
}

/// The quest objectives the frames advance.
fn quest_progress(
  frames: List(Frame),
) -> List(quest_objective_progress.QuestObjectiveProgress) {
  game_connection_support.decoded(
    frames,
    quest_objective_progress.message_id,
    quest_objective_progress.decode,
  )
}

/// The units the frames' 0x355s remove.
fn removed_units(frames: List(Frame)) -> List(Int) {
  game_connection_support.decoded(
    frames,
    unit_destroyed.message_id,
    unit_destroyed.decode,
  )
  |> list.map(fn(removed) { removed.unit_id })
}

// Whole server: the press, the cast's go, the creature's answer through the map, the row's timer in the player's unit, and the 0x247 of type 15 with the health it raises need the connection, the unit, the map and the creature under a listener and the driven clock
pub fn a_stalkers_nano_virus_hurts_a_creature_and_heals_the_stalker_test() -> Nil {
  use <- owned_test.run(60_000)
  let dagun =
    spawn_support.without_deflect(spawn: spawn_support.dagun(number: 1, x: 0.0))
  let time = driven_time.new()
  let started =
    world_with_spawns_respawning(
      spawns: [
        creature_spawn.Spawn(..dagun, place: beast_place(x: -44.5, z: -96.5)),
      ],
      respawn_ms: 60_000,
      tables: fixture_tables.shared(),
      time:,
    )
  let pool = pog.named_connection(started.settings.pool.pool_name)
  let #(player, character) =
    new_player_at_level(
      started:,
      number: 1,
      character_name: "Zed Qu",
      class_id: 5,
      level: 10,
    )
  // A hurt Stalker: one at full health is healed nothing.
  let assert Ok(_) =
    pog.query("update character set health = 100 where character_id = $1")
    |> pog.parameter(pog.int(character))
    |> pog.execute(pool)
    as "the character is saved with 100 health"
  send_play(game: player, character_id: character)
  let #(entry, have) = game_client.read_entry_kept(game: player, have: <<>>)
  let assert Ok(loaded) =
    terrain_loaded.encode(TerrainLoaded(world_zone_id: 1100))
  game_client.send_world(
    game: player,
    message_id: terrain_loaded.message_id,
    body: loaded,
  )
  let #(entered, have) = read_settled(time:, game: player, have:)
  // 4 units from the Dagun, facing it.
  game_client.move_to(game: player, clock: 100, x: -48.5, y: 2.5, z: -96.5)
  game_client.face(
    game: player,
    yaw: game_client.yaw_toward(from: #(-48.5, -96.5), target: #(-44.5, -96.5)),
    clock: 110,
  )
  let #(moved, have) = read_settled(time:, game: player, have:)
  let assert [creature] =
    planted_creatures_in(frames: list.flatten([entry, entered, moved]))
    as "the player's client is shown the Dagun"
  game_client.press_ability(
    game: player,
    client_cast_id: 1,
    // Spell4Base 23694, Nano Virus, which SpellLevel 1165 gives a Stalker at level 10.
    bag_index: game_connection_support.bag_index_of(
      tables: fixture_tables.shared(),
      class_id: 5,
      level: 10,
      ability: 23_694,
    ),
    target: creature.unit_id,
  )
  let #(pressed, have) = read_settled(time:, game: player, have:)
  assert list.any(
    game_connection_support.decoded(pressed, 0x07F4, spell_go.decode),
    fn(go) {
      list.any(go.targets, fn(target) { target.unit_id == creature.unit_id })
    },
  )
    as "the go names the Dagun"
  // Row 86082's delayTime.
  driven_time.advance(time:, ms: 300)
  let #(landed, _) = read_settled(time:, game: player, have:)
  let assert [drained] =
    game_connection_support.decoded(landed, 0x0247, combat_log.decode)
    |> list.filter_map(fn(log) {
      case log.entry {
        combat_log_entry.Transference(drain) -> Ok(drain)
        _ -> Error(Nil)
      }
    })
    as "one type 15 entry 300 ms after the go"
  assert drained.target_unit_id == creature.unit_id && drained.damage_amount > 0
    as "the Dagun is hurt"
  assert drained.heals
    == [
      TransferenceHeal(
        unit_healed: drained.caster_unit_id,
        heal_amount: drained.damage_amount,
        vital_type: 1,
        overheal: 0,
        absorption: 0,
      ),
    ]
    as "row 86082 gives back all of the health part as health"
  assert list.contains(
    list.map(
      game_connection_support.decoded(
        landed,
        player_health.message_id,
        player_health.decode,
      ),
      fn(told) { told.health },
    ),
    100 + drained.damage_amount,
  )
    as "and the Stalker's health rises by it"
  game_client.close(game: player)
  login_support.stop(started)
}
