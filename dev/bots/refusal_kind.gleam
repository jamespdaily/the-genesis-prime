//// Why the server's own check refuses a quest to the bot, as a closed value: one kind for each
//// client code of `CanAcceptQuest` (`0x140552550`), and one for each check the server cannot
//// decide. The bot measure ranks the kinds by the rows each blocks.
////
//// ```
//// quest_rule.can_accept ─▶ Declined(code) ─ of_code ─▶ kind ─▶ bot_measure.refused_by
//// ```
////
//// - A kind names the client's own refusal, never a cause the evidence has not settled.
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
  /// Code 9: the log holds or completed a quest this one names as an exclusion.
  Excluded
  /// Code 10: the quest's episode does not let it through yet.
  EpisodeHoldsBack
  /// Code 11: the quest needs a mention the log does not hold.
  NotMentioned
  /// Code 12: the quest's Prerequisite row does not hold for the bot, or has no row.
  PrerequisiteUnmet
  /// Code 13: the quest is of a path, and it is not the bot's.
  WrongPath
  /// Code 14: the quest is for the other faction.
  WrongFaction
  /// Code 15: the bot's log has no room for the quest.
  LogFull
  /// Code 16: a periodic quest of weight 0, which joins no group.
  PeriodicRefused
  /// The server does not read a check the quest needs: not decided.
  CheckNotRead
  /// No creature that gives the quest has a spawn in the landing world.
  NoGiverSpawn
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
    CheckNotRead,
    NoGiverSpawn,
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
    CheckNotRead -> "check_not_read"
    NoGiverSpawn -> "no_giver_spawn"
  }
}

/// The kind of a client code of `CanAcceptQuest`, or none for a number the client does not
/// give.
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
    _ -> Error(Nil)
  }
}
