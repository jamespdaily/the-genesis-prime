//// What a connection's side of the group finder refuses of a queue before the groups service
//// is told. Expected values come from these places.
//// - `opcode.0x5ef`: the queue's body and what the client sends at all.
//// - `0x1405c4690`: the client's own check of a map before a queue, and the result of each
////   refusal (`MatchMakingLib.MatchQueueResult`: 2 level, 4 match type, 6 role, 9 game).
//// - `opcode.0x5b2`: the roles of each class. `0x140b51560`: the queue flags of a match type.
//// - MatchingGameMap 11 is the Ruins of Kel Voreth (MatchingGameType 68, Dungeon, levels 25 to
////   50); 9 is an Adventure's map (levels 45 to 50).
//// - `MatchingGameMap.dungeons`: the Dungeon rows are 8 (Skullcano, levels 35 to 50), 10
////   (Stormtalon's Lair, 20 to 50), 11, 12 (the Sanctuary of the Swordmaiden, 40 to 50) and 70,
////   of a world this server has not built.
//// - The MatchingGameMap rows of World 1232 (Infestation, an expedition) are 74 (match type 8,
////   levels 19 to 50), 81 (15, level 50) and 117 (11, level 50), so no Dungeon queue holds it.
//// - Those of World 3180 (Fragment Zero, an expedition) are 72 (match type 8), 79 (15) and
////   115 (11).
//// - `0x1405c3790`: the client offers a random queue of the maps the player's level may play.
////   `0x14076c380`: a queue whose 0x5df names no map opens no queue window. `0x14073bc90`:
////   queue flag 1 is a random queue.
//// - That a veteran queue, a prime level and an adventure are refused as an invalid game is
////   this project's guess.

import genesis_prime/character/group/finder
import genesis_prime/data/message/finder_asked
import genesis_prime/data/message/finder_queue.{type FinderQueue, FinderQueue}
import genesis_prime/data/message/match_type
import genesis_prime/data/world/dungeon
import genesis_prime/platform/address/map_id.{MapId}
import genesis_prime/platform/groups/finder_rule
import genesis_prime/platform/groups/groups_rule
import genesis_prime/platform/step/step
import gleam/list
import gleam/option.{type Option, None, Some}
import support/finder_scene_support as scenes
import support/fixture_tables
import tools/owned_test

fn player(level level: Int) -> finder.Player {
  finder.Player(
    tables: fixture_tables.shared(),
    level:,
    class_id: 1,
    dead: False,
    stands: Some(MapId(world_id: 870, instance: 0)),
  )
}

/// A Warrior's queue for Kel Voreth with the damage role.
fn queue() -> FinderQueue {
  scenes.kel_voreth_queue(4)
}

fn asks(
  level: Int,
  message: FinderQueue,
) -> #(finder.State, Option(finder_rule.Ask(groups_rule.Identity)), List(finder.Effect)) {
  finder.asked(
    state: finder.new(),
    player: player(level:),
    up: True,
    asked: finder_asked.FinderQueue(message:),
  )
}

pub fn a_queue_the_client_would_refuse_is_refused_with_its_result_test() -> Nil {
  use <- owned_test.run(60_000)
  assert asks(30, queue()).1
    == Some(finder_rule.Queue(maps: [11], roles: 4, random: False))
    as "a queue with nothing to refuse reaches the service"
  let maps = fn(ids) { FinderQueue(..queue(), matching_game_map_ids: ids) }
  list.each(
    [
      #("below the levels", 24, queue(), 2),
      #("above the levels", 51, queue(), 2),
      #("no role", 30, FinderQueue(..queue(), roles: 0), 6),
      #(
        "an adventure's type, a dungeon's map",
        30,
        FinderQueue(..queue(), match_type: match_type.Other(2)),
        4,
      ),
      #("a dungeon's type, an adventure's map", 50, maps([9]), 4),
      #("an unknown map", 30, maps([999]), 9),
      #("an unknown map beside Kel Voreth", 30, maps([11, 999]), 9),
      #("a map the finder does not queue for", 40, maps([70]), 9),
      #("that map beside Kel Voreth", 40, maps([11, 70]), 9),
      #("no map", 30, maps([]), 9),
      #("veteran", 30, FinderQueue(..queue(), queue_flags: 0x100), 9),
      #("a prime level", 30, FinderQueue(..queue(), prime_level: 1), 9),
      #(
        "another match type",
        45,
        FinderQueue(..maps([9]), match_type: match_type.Other(2)),
        9,
      ),
    ],
    fn(row) {
      let #(why, level, message, result) = row
      let #(state, ask, effects) = asks(level, message)
      assert #(why, state, ask, effects)
        == #(why, finder.new(), None, [
          finder.Send(scenes.result_frame(result:, status: 0)),
        ])
    },
  )
}

pub fn a_queue_the_client_never_sends_is_refused_and_logged_test() -> Nil {
  use <- owned_test.run(60_000)
  list.each(
    [
      #(
        "a match type above 15",
        FinderQueue(..queue(), match_type: match_type.NoMatchType),
      ),
      #("a role bit above 4", FinderQueue(..queue(), roles: 8)),
      #("a role a Warrior cannot play", FinderQueue(..queue(), roles: 2)),
      #("a flag no dungeon may have", FinderQueue(..queue(), queue_flags: 0x80)),
      #(
        "more maps than the table has rows",
        FinderQueue(
          ..queue(),
          matching_game_map_ids: list.repeat(scenes.kel_voreth_map, 100),
        ),
      ),
      #(
        "a game type on a dungeon's queue",
        FinderQueue(..queue(), matching_game_type_id: 68),
      ),
    ],
    fn(row) {
      let #(why, message) = row
      let #(state, ask, effects) = asks(30, message)
      let levels =
        list.filter_map(effects, fn(effect) {
          case effect {
            finder.Log(level:, ..) -> Ok(level)
            _ -> Error(Nil)
          }
        })
      assert #(why, state, ask, levels, list.length(effects))
        == #(why, finder.new(), None, [step.LogWarning], 1)
    },
  )
}

pub fn every_built_dungeon_can_be_queued_for_at_its_levels_test() -> Nil {
  use <- owned_test.run(60_000)
  let maps = fn(ids) { FinderQueue(..queue(), matching_game_map_ids: ids) }
  let taken = fn(ids) {
    Some(finder_rule.Queue(maps: ids, roles: 4, random: False))
  }
  let refused = fn(result) {
    [finder.Send(scenes.result_frame(result:, status: 0))]
  }
  list.each(
    [
      #("Stormtalon's Lair", 10, 20),
      #("Kel Voreth", 11, 25),
      #("Skullcano", 8, 35),
      #("the Sanctuary of the Swordmaiden", 12, 40),
    ],
    fn(row) {
      let #(why, map, level) = row
      let #(_, ask, effects) = asks(level, maps([map]))
      assert #(why, ask, effects) == #(why, taken([map]), [])
      let #(_, ask, effects) = asks(level - 1, maps([map]))
      assert #(why, ask, effects) == #(why, None, refused(2))
    },
  )
  let #(_, ask, effects) = asks(40, maps([70]))
  assert #(ask, effects) == #(None, refused(9)) as "a dungeon not built"
  list.each([#(74, 8), #(81, 15), #(117, 11)], fn(row) {
    let #(map, kind) = row
    let #(_, ask, effects) = asks(50, maps([map]))
    assert #(map, ask, effects) == #(map, None, refused(4))
      as "the expedition Infestation, asked for as a dungeon"
    let #(_, ask, effects) = asks(50, maps([12, map]))
    assert #(map, ask, effects) == #(map, None, refused(4))
      as "the expedition beside a dungeon"
    let #(_, ask, effects) =
      asks(50, FinderQueue(..maps([map]), match_type: match_type.Other(kind)))
    assert #(map, ask, effects) == #(map, None, refused(9))
      as "the expedition, asked for by its own match type"
  })
  let #(_, ask, effects) = asks(40, maps([12, 8, 10, 11]))
  assert #(ask, effects) == #(taken([12, 8, 10, 11]), [])
    as "several maps at once"
  let #(_, ask, effects) = asks(30, maps([10, 8]))
  assert #(ask, effects) == #(None, refused(2)) as "one of them out of reach"
}

pub fn fragment_zeros_finder_maps_are_refused_as_a_dungeon_queue_test() -> Nil {
  use <- owned_test.run(60_000)
  let assert Ok(built) =
    dungeon.by_world(tables: fixture_tables.shared(), world_id: 3180)
    as "Fragment Zero is built"
  assert built.finder_map_id == None
  list.each([72, 79, 115], fn(map) {
    assert #(
        map,
        dungeon.by_finder_map(tables: fixture_tables.shared(), map_id: map),
      )
      == #(map, Error(Nil))
    let #(_, ask, effects) =
      asks(50, FinderQueue(..queue(), matching_game_map_ids: [map]))
    assert #(map, ask, effects)
      == #(map, None, [finder.Send(scenes.result_frame(result: 4, status: 0))])
  })
}

pub fn a_random_queue_holds_the_built_dungeons_of_the_players_level_test() -> Nil {
  use <- owned_test.run(60_000)
  list.each(
    [
      #(20, [10]),
      #(25, [10, 11]),
      #(35, [8, 10, 11]),
      #(40, [8, 10, 11, 12]),
      #(50, [8, 10, 11, 12]),
    ],
    fn(row) {
      let #(level, maps) = row
      let queued =
        scenes.new(1)
        |> scenes.levelled(1, level)
        |> scenes.press(1, scenes.random_queue(4))
      assert #(level, scenes.finds(queued, 1))
        == #(level, [
          scenes.joined_queue_frame(
            maps:,
            roles: 4,
            random: 1,
            as_group: 0,
            average: 45_000,
          ),
          scenes.waiting_state(),
        ])
    },
  )
  let none =
    scenes.new(1)
    |> scenes.levelled(1, 19)
    |> scenes.press(1, scenes.random_queue(4))
  assert scenes.finds(none, 1) == [scenes.result_frame(result: 14, status: 0)]
    as "no built dungeon fits level 19"
}
