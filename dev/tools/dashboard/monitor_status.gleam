//// The monitor page's status word and the problems in plain words, one pure
//// judgement of a reading.

import tools/dashboard/host_reading.{type Reading}

/// The one word the page opens with.
pub type Word {
  Up
  NeedsALook
  Down
}

/// The word and every problem behind it, the Down problems first.
pub type Verdict {
  Verdict(word: Word, problems: List(String))
}

/// The word as the page shows it.
pub fn word_text(word word: Word) -> String {
  case word {
    Up -> "Up"
    NeedsALook -> "Needs a look"
    Down -> "Down"
  }
}

/// Judges a reading as of its own `composed_ms`.
pub fn judge(reading reading: Reading) -> Verdict {
  let _ = reading
  panic as "monitor_status.judge is not built yet"
}
