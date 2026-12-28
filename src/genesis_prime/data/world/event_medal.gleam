//// The medal of a player in a public event that ends won: in the open world from how the event
//// is rewarded and how the run went, in a dungeon from the points of its run against the
//// event's limits. The client's message holds the reward type and tier (`opcode.0xd6`, their
//// numbers `0x140687d40`) and nothing of how either is chosen: an open-world event's type is
//// its retail record's (migration 0125) and every limit of one is a marked guess; a dungeon's
//// limits are stored with its event.

import gleam/bool

/// How an event is rewarded: the client's `PublicEventRewardType` (`0x140687d40`), whose
/// Nightmare no event here has. Script is a dungeon's: its medal comes from its points.
pub type Kind {
  /// Type 0, and an event whose type no record gives.
  Unranked
  Individual
  Speed
  Completion
  Script
}

/// The medal: the client's `PublicEventRewardTier` (`0x140687d40`).
pub type Tier {
  NoMedal
  Bronze
  Silver
  Gold
}

/// What an event's end rewards one player with.
pub type Reward {
  Reward(kind: Kind, tier: Tier)
}

/// What a won run held for one player's medal.
pub type Showing {
  Showing(
    elapsed_ms: Int,
    /// The event's time limit, 0 for one with none.
    limit_ms: Int,
    /// The player's points and the points of every player in the run, its own included.
    points: Int,
    total_points: Int,
    players: Int,
    /// Whether every goal the event needs succeeded.
    all_succeeded: Bool,
  )
}

/// How long an event with no time limit is measured against (a guess).
const unlimited_ms = 600_000

/// The points one kill makes for each player it is owed to, whoever's unit it was (a guess):
/// a player with this many has been owed at least one kill.
pub const points_a_kill = 10

/// The shares of the limit, in hundredths, within which a speed event earns each medal
/// (guesses).
const gold_within = 30

const silver_within = 50

const bronze_within = 80

/// The number the client knows the reward type by (`0x140687d40`).
pub fn kind_number(kind: Kind) -> Int {
  case kind {
    Unranked -> 0
    Individual -> 1
    Speed -> 2
    Completion -> 3
    Script -> 5
  }
}

/// The number the client knows the medal by (`0x140687d40`).
pub fn tier_number(tier: Tier) -> Int {
  case tier {
    NoMedal -> 0
    Bronze -> 1
    Silver -> 2
    Gold -> 3
  }
}

/// The medal the showing earns in an event rewarded as `kind`.
pub fn tier(kind kind: Kind, showing showing: Showing) -> Tier {
  case kind {
    Unranked | Script -> NoMedal
    Speed -> speed_tier(showing)
    Individual -> individual_tier(showing)
    // Gold for a run with every goal the event needs done, else bronze (a guess).
    Completion ->
      case showing.all_succeeded {
        True -> Gold
        False -> Bronze
      }
  }
}

/// The medal of a dungeon's run that made `points`, each limit the points at which its medal
/// is reached. A lost run has none.
pub fn points_tier(
  won won: Bool,
  points points: Int,
  bronze bronze: Int,
  silver silver: Int,
  gold gold: Int,
) -> Tier {
  use <- bool.guard(when: !won, return: NoMedal)
  use <- bool.guard(when: points >= gold, return: Gold)
  use <- bool.guard(when: points >= silver, return: Silver)
  use <- bool.guard(when: points >= bronze, return: Bronze)
  NoMedal
}

fn speed_tier(showing: Showing) -> Tier {
  let limit_ms = case showing.limit_ms {
    0 -> unlimited_ms
    limit_ms -> limit_ms
  }
  let within = fn(hundredths) {
    showing.elapsed_ms * 100 <= limit_ms * hundredths
  }
  use <- bool.guard(when: within(gold_within), return: Gold)
  use <- bool.guard(when: within(silver_within), return: Silver)
  use <- bool.guard(when: within(bronze_within), return: Bronze)
  NoMedal
}

/// Gold for an even share of the run's points or more, silver for half of one, bronze for
/// one kill (guesses).
fn individual_tier(showing: Showing) -> Tier {
  let shares = showing.points * showing.players
  use <- bool.guard(when: showing.points < points_a_kill, return: NoMedal)
  use <- bool.guard(when: shares >= showing.total_points, return: Gold)
  use <- bool.guard(when: shares * 2 >= showing.total_points, return: Silver)
  Bronze
}
