//// What a connection's side of the group finder refuses of a queue before the groups service
//// is told. Expected values come from these places.
//// - `opcode.0x5ef`: the queue's body and what the client sends at all.
//// - `0x1405c4690`: the client's own check of a map before a queue, and the result of each
////   refusal (`MatchMakingLib.MatchQueueResult`: 2 level, 4 match type, 6 role, 9 game).
//// - `opcode.0x5b2`: the roles of each class. `0x140b51560`: the queue flags of a match type.
//// - MatchingGameMap 11 is the Ruins of Kel Voreth (MatchingGameType 68, Dungeon, levels 25 to
////   50); 9 is an Adventure's map (levels 45 to 50) and 8 a dungeon's the finder does not queue
////   for.
//// - That a veteran queue, a prime level and an adventure are refused as an invalid game is
////   this project's guess.

import genesis_prime/character/group/finder
import genesis_prime/data/message/finder_asked.{type FinderAsked}
import genesis_prime/data/message/finder_queue.{type FinderQueue, FinderQueue}
import genesis_prime/platform/address/map_id.{MapId}
import genesis_prime/platform/groups/finder_rule
import genesis_prime/platform/step/step
import gleam/list
import gleam/option.{Some}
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
  FinderQueue(
    match_type: 1,
    matching_game_map_ids: [scenes.kel_voreth_map],
    matching_game_type_id: 0,
    queue_flags: 0,
    roles: 4,
    prime_level: 0,
  )
}

fn asks(
  level: Int,
  message: FinderQueue,
) -> #(finder.State, List(finder.Effect)) {
  finder.asked(
    state: finder.new(),
    player: player(level:),
    up: True,
    asked: asked(message),
  )
}

fn asked(message: FinderQueue) -> FinderAsked {
  finder_asked.FinderQueue(message:)
}

fn told(effects: List(finder.Effect)) -> List(finder_rule.Ask) {
  list.filter_map(effects, fn(effect) {
    case effect {
      finder.ToService(ask:) -> Ok(ask)
      _ -> Error(Nil)
    }
  })
}

pub fn a_queue_the_client_would_refuse_is_refused_with_its_result_test() -> Nil {
  use <- owned_test.run(60_000)
  assert told(asks(30, queue()).1)
    == [finder_rule.Queue(matching_game_map_id: 11, roles: 4)]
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
        FinderQueue(..queue(), match_type: 2),
        4,
      ),
      #("a dungeon's type, an adventure's map", 50, maps([9]), 4),
      #("an unknown map", 30, maps([999]), 9),
      #("an unknown map beside Kel Voreth", 30, maps([11, 999]), 9),
      #("a map the finder does not queue for", 40, maps([8]), 9),
      #("that map beside Kel Voreth", 40, maps([11, 8]), 9),
      #("no map", 30, maps([]), 9),
      #("veteran", 30, FinderQueue(..queue(), queue_flags: 0x100), 9),
      #("a prime level", 30, FinderQueue(..queue(), prime_level: 1), 9),
      #("another match type", 45, FinderQueue(..maps([9]), match_type: 2), 9),
    ],
    fn(row) {
      let #(why, level, message, result) = row
      let #(state, effects) = asks(level, message)
      assert #(why, state, effects)
        == #(why, finder.new(), [
          finder.Send(scenes.result_frame(result:, status: 0)),
        ])
    },
  )
}

pub fn a_queue_the_client_never_sends_is_refused_and_logged_test() -> Nil {
  use <- owned_test.run(60_000)
  list.each(
    [
      #("a match type above 15", FinderQueue(..queue(), match_type: 16)),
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
      let #(state, effects) = asks(30, message)
      let levels =
        list.filter_map(effects, fn(effect) {
          case effect {
            finder.Log(level:, ..) -> Ok(level)
            _ -> Error(Nil)
          }
        })
      assert #(why, state, levels, list.length(effects))
        == #(why, finder.new(), [step.LogWarning], 1)
    },
  )
}
