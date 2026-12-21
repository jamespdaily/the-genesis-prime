//// How a run of the quest walker is held to the committed baseline: a quest whose word falls
//// in rank, changes to another word of its rank, or keeps its word with another detail fails;
//// a word that rises is a note to re-baseline; a run that is not whole (a missing line, a new
//// one) fails. The words and their ranks: `completed` 4, `achieved` 3, `accepted` 2,
//// `stopped` 1 (the walker's plan has no step for a slot or the server's step did not go on),
//// and `refused` 0 (the server declined an accept the client's checks pass).
////
//// The baseline records this server's own answers at the commit that wrote it. Nothing traces
//// a line of it to the client: it holds the server to what it answered then, so a change of
//// answer is seen, and does not say that an answer is right.

import bots/sweep_gate.{type BadLine, type Verdict}

/// One line of the baseline: a Quest2 id, the word for how far the walk got, and a detail
/// (`-` where there is none).
pub type Line {
  Line(quest_id: Int, word: String, detail: String)
}

/// How far a word is: the higher the further. A word that is none of the five is 0.
pub fn rank(word _word: String) -> Int {
  panic as "the walker is not built yet"
}

/// The text of a baseline file, one line of three tab-separated columns for each quest: the
/// Quest2 id, the word and the detail.
pub fn render(lines _lines: List(Line)) -> String {
  panic as "the walker is not built yet"
}

/// The lines of a baseline file, or the first line that does not parse.
pub fn parse(text _text: String) -> Result(List(Line), BadLine) {
  panic as "the walker is not built yet"
}

/// A run held to the baseline.
pub fn compare(
  baseline _baseline: List(Line),
  run _run: List(Line),
) -> Verdict {
  panic as "the walker is not built yet"
}
