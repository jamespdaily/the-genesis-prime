//// Creatures on the whole server: the 0x0262 written for each planted spawn, the world's static
//// objects, a medic and an esper killing a planted beast, a Dagun that chases, fights, kills,
//// leashes and crashes, and the Sim-Turrets of the training simulation.
//// Every wait is for bytes the server writes, with a deadline a passing test never
//// reaches. The tree, the logins and the players come from `game_wire_support`.

import bots/game_client
import genesis_prime/data/message/unit_create_creature
import genesis_prime/platform/socket/frame.{type Frame}
import genesis_prime/shared/unit/unit_fields
import gleam/int
import gleam/list
import pog
import support/character_support
import support/character_tables
import support/driven_time
import support/game_wire_support.{new_player, send_play, start_with_creatures}
import support/login_support
import tools/owned_test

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
