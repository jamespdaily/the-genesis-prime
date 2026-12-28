//// The medal of a won event's player by the event's reward type (`data/world/event_medal`).
//// The types are the client's (`0x140687d40`) and each event's is its retail record's
//// (migration 0125); every limit is the project's guess, which these rows state on each side.

import genesis_prime/data/world/event_medal.{
  Bronze, Completion, Gold, Individual, NoMedal, Script, Showing, Silver, Speed,
  Unranked,
}
import gleam/int
import gleam/list
import tools/owned_test

/// A run of 10 minutes' limit, won alone with one kill and every goal done.
fn showing() -> event_medal.Showing {
  Showing(
    elapsed_ms: 1000,
    limit_ms: 600_000,
    points: 10,
    total_points: 10,
    players: 1,
    all_succeeded: True,
  )
}

pub fn a_medal_follows_the_reward_type_test() -> Nil {
  use <- owned_test.run(5000)
  let timed = fn(elapsed_ms, limit_ms) {
    Showing(..showing(), elapsed_ms:, limit_ms:)
  }
  // Three players and 120 points: an even share is 40, half of it 20.
  let shared = fn(points) {
    Showing(..showing(), points:, total_points: 120, players: 3)
  }
  let rows = [
    // Speed: gold within 30% of the limit, silver within 50%, bronze within 80%.
    #(Speed, timed(180_000, 600_000), Gold),
    #(Speed, timed(180_001, 600_000), Silver),
    #(Speed, timed(300_000, 600_000), Silver),
    #(Speed, timed(300_001, 600_000), Bronze),
    #(Speed, timed(480_000, 600_000), Bronze),
    #(Speed, timed(480_001, 600_000), NoMedal),
    // An event with no limit is measured against 10 minutes.
    #(Speed, timed(180_000, 0), Gold),
    #(Speed, timed(480_001, 0), NoMedal),
    #(Speed, timed(30_000, 100_000), Gold),
    #(Speed, timed(30_001, 100_000), Silver),
    // Individual: gold for an even share of the kills or more, silver for half of it,
    // bronze for one kill.
    #(Individual, shared(40), Gold),
    #(Individual, shared(30), Silver),
    #(Individual, shared(20), Silver),
    #(Individual, shared(10), Bronze),
    #(Individual, shared(0), NoMedal),
    #(Individual, showing(), Gold),
    #(Individual, Showing(..showing(), points: 0, total_points: 0), NoMedal),
    // Completion: gold when every goal the event needs succeeded, else bronze.
    #(Completion, showing(), Gold),
    #(Completion, Showing(..showing(), all_succeeded: False), Bronze),
    // No reward type, no medal.
    #(Unranked, showing(), NoMedal),
  ]
  use _, row, number <- list.index_fold(rows, Nil)
  let #(kind, showing, medal) = row
  assert event_medal.tier(kind:, showing:) == medal
    as { "row " <> int.to_string(number) }
}

/// A dungeon's medal is its points against the event's three limits, Kel Voreth's here
/// (2000, 4000 and 4500, the server's choice).
pub fn a_dungeons_medal_follows_its_points_test() -> Nil {
  use <- owned_test.run(5000)
  list.each(
    [
      #("every point", True, 4500, Gold),
      #("one below gold", True, 4499, Silver),
      #("at silver", True, 4000, Silver),
      #("one below silver", True, 3999, Bronze),
      #("at bronze", True, 2000, Bronze),
      #("one below bronze", True, 1999, NoMedal),
      #("no point", True, 0, NoMedal),
      #("a lost run with every point", False, 4500, NoMedal),
    ],
    fn(row) {
      let #(why, won, points, medal) = row
      assert event_medal.points_tier(
          won:,
          points:,
          bronze: 2000,
          silver: 4000,
          gold: 4500,
        )
        == medal
        as why
    },
  )
  // The open-world rule knows no dungeon's points.
  assert event_medal.tier(kind: Script, showing: showing()) == NoMedal
}
