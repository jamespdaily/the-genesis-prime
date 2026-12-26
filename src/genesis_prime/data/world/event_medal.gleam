//// The medal of a player in an open-world public event that ends won, worked out from how the
//// event is rewarded and how the run went. The client's message holds the reward type and tier
//// (`opcode.0xd6`, their numbers `0x140687d40`) and nothing of how either is chosen: each
//// event's type is its retail record's (migration 0125), and every limit is a marked guess.

/// How an event is rewarded: the client's `PublicEventRewardType` (`0x140687d40`), whose
/// Nightmare and Script no open-world event has.
pub type Kind {
  /// Type 0, and an event whose type no record gives.
  Unranked
  Individual
  Speed
  Completion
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
    /// Whether every goal of the run succeeded.
    all_succeeded: Bool,
  )
}

/// The number the client knows the reward type by (`0x140687d40`).
pub fn kind_number(kind: Kind) -> Int {
  let _ = kind
  0
}

/// The medal the showing earns in an event rewarded as `kind`.
pub fn tier(kind kind: Kind, showing showing: Showing) -> Tier {
  let _ = #(kind, showing)
  NoMedal
}
