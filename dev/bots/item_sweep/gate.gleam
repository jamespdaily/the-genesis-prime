//// How a run of the item sweep is held to the committed baseline: an item whose answer falls in
//// rank, changes to another word of its rank or changes what became of the item fails, so does
//// a changed Spell4 id or sample flag; an answer that rises is a note to re-baseline; a run that
//// is not whole (a missing line, a new one, no seat) fails.

import bots/spell_sweep/gate.{type BadLine, type Verdict} as spell_gate

/// One line of the baseline: one Item2 row, the spell its use starts, the answer's word, what
/// became of the item, and whether the real client checks the item by sight.
pub type Line {
  Line(
    item2_id: Int,
    spell4_id: Int,
    word: String,
    detail: String,
    sample: Bool,
  )
}

/// A run: whether the bot was seated in the world, and the line of each item it listed.
pub type Run {
  Run(seated: Bool, lines: List(Line))
}

/// The text of a file that holds one line of the table on each of its lines.
pub fn render(lines lines: List(Line)) -> String {
  let _ = lines
  todo as "the baseline text"
}

/// The lines of a baseline file, or the first line that does not parse.
pub fn parse(text text: String) -> Result(List(Line), BadLine) {
  let _ = text
  todo as "the baseline parse"
}

/// A run held to the baseline.
pub fn compare(baseline baseline: List(Line), run run: Run) -> Verdict {
  let _ = #(baseline, run, spell_gate.classes)
  todo as "the comparison"
}
