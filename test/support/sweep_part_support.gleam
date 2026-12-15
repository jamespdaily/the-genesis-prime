//// What the check parts of the three sweeps (`spell_sweep_gate_part_test`,
//// `vendor_sweep_gate_part_test`, `item_sweep_gate_part_test`) share: the line the check's summary
//// shows.

import gleam/io

/// One line the check's summary shows: the sweep's name and KIND, a tab and the text.
pub fn print_line(
  sweep sweep: String,
  kind kind: String,
  text text: String,
) -> Nil {
  io.println(sweep <> " " <> kind <> "\t" <> text)
}
