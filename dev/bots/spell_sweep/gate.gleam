//// The committed baseline of the sweep and the comparison of a run with it.

/// One line of the baseline: the class, the tier-1 spell, the result word and whether the
/// real client checks the spell by sight.
pub type Line {
  Line(class_id: Int, spell4_id: Int, result: String, sample: Bool)
}

/// A run: the classes it seated and the line of each ability it listed.
pub type Run {
  Run(seated: List(Int), lines: List(Line))
}

/// What the comparison says: failures end the gate, notes are printed.
pub type Verdict {
  Verdict(failures: List(String), notes: List(String))
}

/// The classes the sweep seats, the client's Class ids.
pub const classes = [1, 2, 3, 4, 5, 7]

/// A line of a baseline file that is not a line of the table.
pub type BadLine {
  BadLine(line: String)
}

/// The lines of a baseline file, or the line that does not parse.
pub fn parse(text _text: String) -> Result(List(Line), BadLine) {
  panic as "built in a later commit"
}

/// The lines as a baseline file holds them.
pub fn render(lines _lines: List(Line)) -> String {
  panic as "built in a later commit"
}

/// A run held to the baseline.
pub fn compare(baseline _baseline: List(Line), run _run: Run) -> Verdict {
  panic as "built in a later commit"
}
