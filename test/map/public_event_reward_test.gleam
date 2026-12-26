//// What an open-world event's end tells each player of its standing: the points the kills
//// owed to it made and the medal, as the pure rule of the map counts them. A kill is one word
//// of the map's, with who had a part in it and whom it is owed to, so the kill that ends a run
//// is in the end it makes. The events are the client's rows of the fixture with records
//// written here, each rewarded by the individual's share.

import genesis_prime/data/table/id.{PublicEventId}
import genesis_prime/data/world/event_medal.{
  Bronze, Completion, Gold, Individual, NoMedal, Reward,
}
import genesis_prime/data/world/public_event.{Area, Record}
import genesis_prime/data/world/start_place.{type Place}
import genesis_prime/map/public_event.{
  type Input, type Key, type State, Camped, Due, Key, Killed, Loaded, Moved,
  Removed, UnitSlain,
} as _
import genesis_prime/shared/public_event/news.{
  type News, type Standing, Ended, Participant, Standing,
}
import genesis_prime/shared/unit/player_faction.{Exile}
import gleam/list
import gleam/option.{None, Some}
import map/map_support
import support/event_record_support as record_of
import support/place_support
import support/public_event_support as news_of
import tools/owned_test

fn at(east: Float) -> Place {
  place_support.at(world_id: 22, world_zone_id: 1, x: east, y: 0.0, z: 0.0)
}

/// A map that runs event 262, a cave of `count` brought units.
fn cave(count: Int) -> State {
  let record =
    Record(
      ..record_of.record(
        event_id: 262,
        start: Area(record_of.here()),
        goals: [record_of.goal(1020, step: 1)],
        units: record_of.brought(1020, creature: 12_740, from: 1, count:),
      ),
      reward: Individual,
    )
  record_of.map_of(event: record_of.event(262), record:)
}

fn loaded(number: Int) -> Input {
  Loaded(
    player: map_support.address(number),
    place: at(0.0),
    faction: Exile,
    who: news_of.who(number),
  )
}

fn key(unit: Int) -> Key {
  Key(event_id: PublicEventId(262), run: 1, unit:)
}

/// The kill of the event's unit that the players `by` share in and that the players `owed`
/// are owed in full, by their numbers.
fn killed(
  by by: List(Int),
  owed owed: List(Int),
  unit unit: Int,
  at_ms at_ms: Int,
) -> #(Int, Input) {
  #(
    at_ms,
    Killed(
      by: list.map(by, map_support.address),
      owed: list.map(owed, map_support.address),
      unit: news_of.bystander(),
      key: Some(key(unit)),
    ),
  )
}

/// The kill of the event's unit by player `number` alone.
fn slays(number: Int, unit: Int, at_ms: Int) -> List(#(Int, Input)) {
  [killed(by: [number], owed: [number], unit:, at_ms:)]
}

/// The standing the player `number` is told of as the run ends.
fn standing_of(
  state: State,
  inputs: List(#(Int, Input)),
  number: Int,
) -> Standing {
  let #(_, news) = news_of.run(state, inputs)
  let ends =
    list.filter_map(list.key_filter(news, map_support.address(number)), of_end)
  let assert [standing] = ends as "the player is told of one end"
  standing
}

fn of_end(news: News) -> Result(Standing, Nil) {
  case news {
    Ended(end:) -> option.to_result(end.standing, Nil)
    _ -> Error(Nil)
  }
}

fn participant(number: Int, points: Int) -> news.Participant {
  Participant(who: news_of.who(number), team_id: 1, points:)
}

pub fn the_last_kill_counts_for_its_striker_test() -> Nil {
  use <- owned_test.run(5000)
  // The one kill that wins the run is in the end it makes.
  assert standing_of(cave(1), [#(0, loaded(1)), ..slays(1, 1, 1000)], 1)
    == Standing(
      reward: Reward(kind: Individual, tier: Gold),
      own_points: 10,
      participants: [participant(1, 10)],
    )
  // A kill of the world's creature of a goal's group, which is no unit of a record (event
  // 401): 24 by one player and the winning one by another.
  let zombies =
    record_of.map_of(
      event: record_of.event(401),
      record: Record(..record_of.zombie_invasion(), reward: Individual),
    )
  let kill = fn(number: Int, at_ms: Int) {
    [
      #(
        at_ms,
        Killed(
          by: [map_support.address(number)],
          owed: [map_support.address(number)],
          unit: news_of.zombie(),
          key: None,
        ),
      ),
    ]
  }
  let inputs =
    list.flatten([
      [
        #(
          0,
          Loaded(map_support.address(1), at_world_51(), Exile, news_of.who(1)),
        ),
        #(
          0,
          Loaded(map_support.address(2), at_world_51(), Exile, news_of.who(2)),
        ),
      ],
      list.flatten(list.repeat(kill(1, 1000), 24)),
      kill(2, 2000),
    ])
  assert standing_of(zombies, inputs, 2)
    == Standing(
      reward: Reward(kind: Individual, tier: Bronze),
      own_points: 10,
      participants: [participant(1, 240), participant(2, 10)],
    )
  assert standing_of(zombies, inputs, 1).reward
    == Reward(kind: Individual, tier: Gold)
}

/// The centre of event 401's circle.
fn at_world_51() -> Place {
  place_support.at(
    world_id: 51,
    world_zone_id: 1242,
    x: 3733.8,
    y: 0.0,
    z: 225.8,
  )
}

pub fn a_players_part_ends_when_they_leave_test() -> Nil {
  use <- owned_test.run(5000)
  let started = [#(0, loaded(1)), #(0, loaded(2))]
  let away = [
    #("walks out", Moved(map_support.address(1), at(900.0))),
    #("goes to a camp", Removed(map_support.address(1), why: Camped)),
  ]
  use row <- list.each(away)
  let #(why, leaves) = row
  let back = case why {
    "walks out" -> Moved(map_support.address(1), at(0.0))
    _ -> loaded(1)
  }
  let before = list.flatten([started, slays(1, 1, 1000), [#(2000, leaves)]])
  // Gone for good: no entry, and the share is among those left.
  let gone = list.flatten([before, slays(2, 2, 3000), slays(2, 3, 4000)])
  assert standing_of(cave(3), gone, 2)
    == Standing(
      reward: Reward(kind: Individual, tier: Gold),
      own_points: 20,
      participants: [participant(2, 20)],
    )
    as why
  // Back again: the kill made before leaving is not counted.
  let returned =
    list.flatten([
      before,
      [#(2500, back)],
      slays(2, 2, 3000),
      slays(2, 3, 4000),
    ])
  assert standing_of(cave(3), returned, 1)
    == Standing(
      reward: Reward(kind: Individual, tier: NoMedal),
      own_points: 0,
      participants: [participant(2, 20), participant(1, 0)],
    )
    as why
}

pub fn a_kills_points_go_to_the_participants_it_is_owed_to_test() -> Nil {
  use <- owned_test.run(5000)
  // Players 1 and 2 take part and player 9 does not. Each row's kills of the first brought
  // unit come before player 1's kill of the second, which wins the run.
  let rows = [
    #(
      "each player owed the kill earns its points",
      [killed(by: [1, 2], owed: [1, 2], unit: 1, at_ms: 1000)],
      [participant(1, 20), participant(2, 10)],
    ),
    #(
      "a player that shares in the kill and is not owed it earns nothing",
      [killed(by: [1, 2], owed: [1], unit: 1, at_ms: 1000)],
      [participant(1, 20), participant(2, 0)],
    ),
    #(
      "a player owed the kill that takes no part earns nothing and gets no entry",
      [killed(by: [1, 9], owed: [1, 9], unit: 1, at_ms: 1000)],
      [participant(1, 20), participant(2, 0)],
    ),
    #(
      "the same unit told twice scores once",
      [
        killed(by: [1], owed: [1], unit: 1, at_ms: 1000),
        killed(by: [1], owed: [1, 2], unit: 1, at_ms: 1100),
      ],
      [participant(1, 20), participant(2, 0)],
    ),
  ]
  use row <- list.each(rows)
  let #(why, kills, participants) = row
  let inputs =
    list.flatten([
      [#(0, loaded(1)), #(0, loaded(2))],
      kills,
      slays(1, 2, 2000),
    ])
  assert standing_of(cave(2), inputs, 1).participants == participants as why
}

pub fn a_brought_unit_counts_whoever_struck_it_test() -> Nil {
  use <- owned_test.run(5000)
  // It does not come back, so a kill no participant had a part in still wins the run, and
  // scores nothing.
  let rows = [
    #("only a player that takes no part", [9]),
    #("no player that is still in the map", []),
  ]
  use row <- list.each(rows)
  let #(why, by) = row
  let inputs = [#(0, loaded(1)), killed(by:, owed: by, unit: 1, at_ms: 1000)]
  assert standing_of(cave(1), inputs, 1)
    == Standing(
      reward: Reward(kind: Individual, tier: NoMedal),
      own_points: 0,
      participants: [participant(1, 0)],
    )
    as why
}

pub fn a_completion_event_gives_gold_for_every_goal_it_waits_for_test() -> Nil {
  use <- owned_test.run(5000)
  // Event 100: its timed win (255), which it does not wait for, and its last wave (360) each
  // end it as won, so the two never both succeed.
  let arena =
    record_of.map_of(
      event: record_of.event(100),
      record: Record(
        ..record_of.record(
          event_id: 100,
          start: Area(record_of.here()),
          goals: [
            record_of.bonus(255, step: 1),
            record_of.goal(341, step: 1),
            record_of.goal(360, step: 2),
          ],
          units: list.append(
            record_of.brought(341, creature: 11_791, from: 1, count: 1),
            record_of.brought(360, creature: 11_791, from: 2, count: 1),
          ),
        ),
        reward: Completion,
      ),
    )
  let slain = fn(unit: Int, at_ms: Int) {
    #(at_ms, UnitSlain(Key(event_id: PublicEventId(100), run: 1, unit:)))
  }
  let rows = [
    #(
      "every wave is slain before the time",
      [slain(1, 1000), slain(2, 2000)],
      Gold,
    ),
    #(
      "the time is up with a wave left",
      [slain(1, 1000), #(600_000, Due([]))],
      Bronze,
    ),
  ]
  use row <- list.each(rows)
  let #(why, inputs, tier) = row
  assert standing_of(arena, [#(0, loaded(1)), ..inputs], 1).reward
    == Reward(kind: Completion, tier:)
    as why
}
