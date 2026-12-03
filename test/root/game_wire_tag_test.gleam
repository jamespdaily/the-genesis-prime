//// A creature a player strikes first is tagged for the other players, on the whole server: a second player's
//// client is told which player tagged it (the 0x93e), a player who comes later is sent the tag in the creature's
//// create tail, and the tag is cleared when the creature leashes. Expected values come from these places.
//// - The message and its two readers: 0x93e names the tagger's unit and a group of 0 (reader 0x140097f70, handler
////   0x1403ed98f), and the 0x262 tail's tagged_by_unit_id and tagged_by_group_id are read with the same
////   `SetUnitTagger` (0x14045bcd0); both 0 clear the tag. The client greys the creature only when its Creature2
////   row is hard and its flags lack 0x40000000: Creature2 36754's flags are 16384, so the row qualifies.
//// - The fight, the strike and the leash are as in `game_wire_route_test` and `game_wire_loot_test`: the first player
////   has not told the map its terrain is loaded, so the creature does not notice it and the player's strike is
////   the first thing that threatens the creature; the first player's unit is the one its create tail names.
//// Every wait is for bytes the server writes, with a deadline a passing test never reaches.

import bots/fight_bot
import bots/game_client
import genesis_prime/data/message/unit_tag
import genesis_prime/data/table/id
import genesis_prime/platform/socket/frame.{type Frame}
import genesis_prime/shared/creature/creature_spawn
import gleam/list
import shared/creature/spawn_support
import support/driven_time
import support/fixture_tables
import support/game_wire_support.{
  await_settled, beast_place, new_player_at_level, press_and_fire, read_settled,
  send_play, without_paralytic_surges_recharge, world_with_spawns,
}
import support/login_support
import tools/owned_test

/// The 0x93e frames among the frames, as the unit and the tagger and group each names, in order.
fn tags_in(frames frames: List(Frame)) -> List(#(Int, Int, Int)) {
  list.filter_map(frames, fn(frame) {
    case frame.message_id == unit_tag.message_id {
      False -> Error(Nil)
      True -> {
        let assert Ok(tag) = unit_tag.decode(frame.body)
          as "a 0x93e the server wrote decodes"
        Ok(#(tag.unit_id, tag.tagger_unit_id, tag.group_id))
      }
    }
  })
}

pub fn a_player_strikes_a_hard_creature_first_and_a_second_player_is_told_it_is_tagged_test() -> Nil {
  use <- owned_test.run(180_000)
  use tables <- fixture_tables.changes(edits: [
    without_paralytic_surges_recharge,
  ])
  let place = beast_place(x: 1.5, z: 0.5)
  let beast = spawn_support.beast_without_deflect_at(number: 1, place:)
  // Creature2 36754, a row whose flags lack 0x40000000, with the life the Beast's strike leaves standing.
  let hard =
    creature_spawn.Spawn(
      ..beast,
      creature_id: id.Creature2Id(36_754),
      health: 100_000,
    )
  let time = driven_time.new()
  let started = world_with_spawns(spawns: [hard], tables:, time:)
  let #(first, first_character) =
    new_player_at_level(
      started:,
      number: 1,
      character_name: "Zed Qu",
      class_id: 4,
      level: 1,
    )
  send_play(game: first, character_id: first_character)
  let #(first_entry, have_first) =
    game_client.read_entry_kept(game: first, have: <<>>)
  let first_unit =
    game_client.unit_create_player_in(frames: first_entry).unit_id
  let #(second, second_character) =
    new_player_at_level(
      started:,
      number: 2,
      character_name: "Ann Qu",
      class_id: 4,
      level: 1,
    )
  send_play(game: second, character_id: second_character)
  let #(_, have_second) = game_client.read_entry_kept(game: second, have: <<>>)
  let #(seen, have_second) =
    await_settled(
      time:,
      game: second,
      have: have_second,
      what: "the creature's picture",
      found: fn(frames) { game_client.creatures_created_in(frames:) != [] },
    )
  let assert [created] = game_client.creatures_created_in(frames: seen)
    as "the second player sees the one creature"
  assert created.tail.tagged_by_unit_id == 0
    as "an untouched creature is created with no tag"
  assert tags_in(frames: seen) == [] as "and no 0x93e is written for it"
  let unit = created.unit_id
  // The first player strikes it once: the second is told who tagged it, with no group.
  game_client.face(
    game: first,
    yaw: game_client.yaw_toward(from: #(1.5, 3.5), target: #(1.5, 0.5)),
    clock: 100,
  )
  let #(struck, _have_first) =
    press_and_fire(
      time:,
      game: first,
      have: have_first,
      bag_index: 2,
      cast_ms: fight_bot.paralytic_surge_cast_ms,
      cast_id: 1,
    )
  assert game_client.health_in(frames: struck) != []
    as "the strike landed and the creature stands"
  let #(told, have_second) =
    read_settled(time:, game: second, have: have_second)
  assert tags_in(frames: told) == [#(unit, first_unit, 0)]
    as "the second player's client is told the first player tagged the creature, group 0"
  // A third player who comes after is created the creature with the tag in its tail and is sent no 0x93e.
  let #(third, third_character) =
    new_player_at_level(
      started:,
      number: 3,
      character_name: "Cy Qu",
      class_id: 4,
      level: 1,
    )
  send_play(game: third, character_id: third_character)
  let #(_, have_third) = game_client.read_entry_kept(game: third, have: <<>>)
  let #(late, _) =
    await_settled(
      time:,
      game: third,
      have: have_third,
      what: "the creature's picture for the third player",
      found: fn(frames) { game_client.creatures_created_in(frames:) != [] },
    )
  let assert [late_created] = game_client.creatures_created_in(frames: late)
    as "the third player sees the one creature"
  assert #(late_created.unit_id, late_created.tail.tagged_by_unit_id)
    == #(unit, first_unit)
    as "the create tail names the player who tagged it"
  assert late_created.tail.tagged_by_group_id == 0 as "with no group"
  assert tags_in(frames: late) == []
    as "and the arrival is sent no 0x93e: the tail carries the tag"
  // The first player runs 100 units away: the creature chases to its leash circle, leashes, and the second player is
  // told the tag is cleared.
  game_client.move_to(game: first, clock: 200, x: -98.5, y: 2.5, z: 3.5)
  let #(fled, have_second) =
    read_settled(time:, game: second, have: have_second)
  driven_time.advance(time:, ms: 40_000)
  let #(later, _have_second) =
    read_settled(time:, game: second, have: have_second)
  assert tags_in(frames: list.append(fled, later)) == [#(unit, 0, 0)]
    as "after the leash the second player's client is told the creature has no tagger"
  game_client.close(game: first)
  game_client.close(game: second)
  game_client.close(game: third)
  login_support.stop(started)
}
