//// The soak run as the Overview's Bots card shows it: what the state script
//// printed of the soak launcher's files (`scripts/workflow/play_service/state.sh`'s
//// header lists each `soak` key), judged by one pure rule.

import gleam/option.{type Option}

/// How a run ended, from the first end event of its `events.log`.
pub type End {
  RanItsHours
  StoppedForLiveSession
  StoppedBySignal
  Failed(event: String)
  WithoutRecord
}

/// What one ended run came to.
pub type Outcome {
  Outcome(
    run: Option(String),
    end: End,
    length_s: Option(Int),
    alarms: List(String),
    early_ends: Int,
    first_mib: Option(Int),
    last_mib: Option(Int),
  )
}

/// How the soak run stands now.
pub type Standing {
  Starting
  Running(run: String, mib: Int, age_s: Int)
  Silent(run: String, mib: Int, age_s: Int)
  Ended(outcome: Outcome)
}

/// What the Bots card shows.
pub type Bots {
  NoSoak
  Soak(
    standing: Standing,
    last: Option(Outcome),
    cooldown_left_s: Option(Int),
    last_line: String,
  )
}

/// What an event text of `events.log` is to the card.
pub type Class {
  Ends(End)
  Progress
  Unknown
}

/// The class of an event text.
pub fn class(text _text: String) -> Class {
  Unknown
}

/// Why the soak facts of a report cannot be judged.
pub type SoakUnreadable {
  SoakUnreadable(reason: String)
}

/// The soak facts of a state script's report, in the order printed, judged.
pub fn read(
  lines _lines: List(#(String, String)),
) -> Result(Bots, SoakUnreadable) {
  Error(SoakUnreadable("the soak facts are not read yet"))
}
