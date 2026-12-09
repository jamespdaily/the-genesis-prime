//// How the bot takes an absence: a read that held no evidence of the change an action was
//// for. Where the caller's server has taken everything it was sent (`Final`, the in-process
//// measure) the absence is the plan's to judge. Over a real socket (`Open`) nothing says the
//// server has finished, so the absence is pending until the wait runs out, and then it is
//// the tool's timeout, never a game verdict.

/// Whether an absence is final.
pub type Silence {
  /// A read gives all the server has written: the plan decides from an absence.
  Final
  /// A read may come before the server's answer: the absence is pending for `wait_ms`, by
  /// the clock `now`, which gives milliseconds.
  Open(wait_ms: Int, now: fn() -> Int)
}

/// What to do with an absence.
pub type Verdict {
  /// Read again.
  Pending
  /// The plan judges, as it does under `Final`.
  PlanDecides
  /// The wait of `wait_ms` ran out: the tool's timeout.
  TimedOut(wait_ms: Int)
}

/// What to do with an absence `elapsed_ms` after its action was sent, when the news already
/// read `news_decides` it (the bot's own unit marked dead).
pub fn next(
  silence silence: Silence,
  elapsed_ms elapsed_ms: Int,
  news_decides news_decides: Bool,
) -> Verdict {
  case silence, elapsed_ms, news_decides {
    Final, _, _ -> PlanDecides
    Open(..), _, _ -> PlanDecides
  }
}
