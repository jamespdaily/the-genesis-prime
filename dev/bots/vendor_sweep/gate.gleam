//// How a run of the sweep is held to the committed baseline: a line whose words fall in rank or
//// change to another word of the same rank fails, so does one whose credits differ; a word that
//// rises is a note to re-baseline; a run that is not whole (a missing line, a new one, a vendor
//// not seated) fails.
////
//// The baseline records this server's own answers at the commit that wrote it. Nothing traces
//// a line of it to the client: it holds the server to what it answered then, so a change of
//// answer is seen, and does not say that an answer is right.

/// One line of the baseline: one `vendor_item` row, the words of its buy and its sale, the
/// credits each moved, and whether the real client checks the item by sight.
pub type Line {
  Line(
    creature_id: Int,
    position: Int,
    item2_id: Int,
    buy: String,
    sell: String,
    spent: Int,
    gained: Int,
    sample: Bool,
  )
}

/// A run: the vendors it seated and the line of each stock row it listed.
pub type Run {
  Run(seated: List(Int), lines: List(Line))
}

/// What the comparison says: failures end the gate, notes are printed.
pub type Verdict {
  Verdict(failures: List(String), notes: List(String))
}

/// A line of a baseline file that is not a line of the table.
pub type BadLine {
  BadLine(line: String)
}

/// The text of a file that holds one line of the table on each of its lines, its eight columns
/// separated by tabs: the creature, the position, the Item2 id, the buy word, the sale word,
/// the credits spent, the credits gained, and `sample` or `-`.
pub fn render(lines _lines: List(Line)) -> String {
  panic as "the vendor sweep's gate is not built"
}

/// The lines of a baseline file, or the first line that does not parse.
pub fn parse(text _text: String) -> Result(List(Line), BadLine) {
  panic as "the vendor sweep's gate is not built"
}

/// A run held to the baseline.
pub fn compare(baseline _baseline: List(Line), run _run: Run) -> Verdict {
  panic as "the vendor sweep's gate is not built"
}
