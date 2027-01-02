//// Why the server's own check refuses a quest to the bot, as a closed value: one kind for each
//// client code of `CanAcceptQuest` (`0x140552550`) the server returns (codes 2 to 17), and one
//// for each check the server cannot decide. Code 1 (no player) cannot reach a bot. The bot
//// measure ranks the kinds by the rows each blocks.
////
//// ```
//// quest_rule.can_accept ─▶ Declined(code) ─ of_code ─▶ kind ─▶ bot_measure.refused_by
//// ```
////
//// - A kind names the client's own refusal, never a cause the evidence has not settled; where the
////   server reads a check more narrowly than the client, the kind's doc says so.
//// - A kind has one name, which a ranking line prints (`name`).
//// - Code 2, a quest the log already holds, is a kind of its own: the bot counts it as held,
////   not as a refusal.

/// What kept a quest from being offered to the bot.
pub type Kind {
  /// Code 2: the log holds the quest, or completed it with no repeat.
  AlreadyHeld
  /// Code 3: the bot's level is below the quest's `preq_level`.
  LevelLow
  /// Code 4: the quest names a race, and it is not the bot's.
  WrongRace
  /// Code 5: the quest names a class, and it is not the bot's.
  WrongClass
  /// Code 6: the bot's faction level toward a faction the quest names does not fit the quest's.
  ReputationWrong
  /// Code 7: the quest names an item the bot does not hold.
  ItemMissing
  /// Code 8: the quests the quest names as prerequisites are not completed (all, or any one with
  /// the any flag).
  PrerequisiteQuestsMissing
  /// Code 9: the log holds or completed a quest this one names as an exclusion (with the flag
  /// 0x20 the client refuses only when every named exclusion is taken).
  Excluded
  /// Code 10: the quest's first episode does not let the quest through.
  EpisodeHoldsBack
  /// Code 11: the quest's flags hold 0x400, the log holds no Botched, Mentioned, Abandoned or
  /// Ignored state for it, and it is not a completed repeatable quest.
  NotMentioned
  /// Code 12: the quest's Prerequisite row does not hold for the bot. The server also gives this
  /// code to a quest whose row is missing; that is the server's choice, and the client's own
  /// Prerequisite evaluator is not read.
  PrerequisiteUnmet
  /// Code 13: the quest is of a path, and it is not the bot's.
  WrongPath
  /// Code 14: the quest's player faction is not the bot's (the client also refuses every faction
  /// value of 3 or more for both factions).
  WrongFaction
  /// Code 15: the bot's log has no room for the quest.
  LogFull
  /// Code 16: a periodic quest the client refuses: one not in its group's offered set, or whose
  /// group is at its maximum. The server's only trigger is a weight of 0, which joins no group.
  PeriodicRefused
  /// Code 17: a contract the client's contracts manager does not accept: one with no periodic
  /// group, one its group's roll does not offer, a Good one that is not the day's, or one of a
  /// type the bot already holds the slots of.
  ContractRefused
  /// The server does not read a check the quest needs: not decided.
  CheckNotRead
  /// No creature that gives the quest has a spawn in the landing world.
  NoGiverSpawn
  /// No door the bot may go through leads to where the quest is given, done or handed in.
  NoWayThere
}

/// Every kind, once.
pub fn all() -> List(Kind) {
  [
    AlreadyHeld,
    LevelLow,
    WrongRace,
    WrongClass,
    ReputationWrong,
    ItemMissing,
    PrerequisiteQuestsMissing,
    Excluded,
    EpisodeHoldsBack,
    NotMentioned,
    PrerequisiteUnmet,
    WrongPath,
    WrongFaction,
    LogFull,
    PeriodicRefused,
    ContractRefused,
    CheckNotRead,
    NoGiverSpawn,
    NoWayThere,
  ]
}

/// The kind's name, as a ranking line prints it.
pub fn name(kind kind: Kind) -> String {
  case kind {
    AlreadyHeld -> "already_held"
    LevelLow -> "level_low"
    WrongRace -> "wrong_race"
    WrongClass -> "wrong_class"
    ReputationWrong -> "reputation_wrong"
    ItemMissing -> "item_missing"
    PrerequisiteQuestsMissing -> "prerequisite_quests_missing"
    Excluded -> "excluded"
    EpisodeHoldsBack -> "episode_holds_back"
    NotMentioned -> "not_mentioned"
    PrerequisiteUnmet -> "prerequisite_unmet"
    WrongPath -> "wrong_path"
    WrongFaction -> "wrong_faction"
    LogFull -> "log_full"
    PeriodicRefused -> "periodic_refused"
    ContractRefused -> "contract_refused"
    CheckNotRead -> "check_not_read"
    NoGiverSpawn -> "no_giver_spawn"
    NoWayThere -> "no_way_there"
  }
}

/// The kind of a client code of `CanAcceptQuest` the server returns, or none for another number:
/// 1 (no player) is the client's, and the server does not return it to a bot.
pub fn of_code(code code: Int) -> Result(Kind, Nil) {
  case code {
    2 -> Ok(AlreadyHeld)
    3 -> Ok(LevelLow)
    4 -> Ok(WrongRace)
    5 -> Ok(WrongClass)
    6 -> Ok(ReputationWrong)
    7 -> Ok(ItemMissing)
    8 -> Ok(PrerequisiteQuestsMissing)
    9 -> Ok(Excluded)
    10 -> Ok(EpisodeHoldsBack)
    11 -> Ok(NotMentioned)
    12 -> Ok(PrerequisiteUnmet)
    13 -> Ok(WrongPath)
    14 -> Ok(WrongFaction)
    15 -> Ok(LogFull)
    16 -> Ok(PeriodicRefused)
    17 -> Ok(ContractRefused)
    _ -> Error(Nil)
  }
}
