//// The size check every retail importer makes before it writes: a read that gives fewer
//// rows than half of the active ones is a changed input or an unread record, not a
//// changed record.

import gleam/bool

/// A read that gives fewer rows than this share of the active rows, in percent, is
/// refused.
pub const smallest_read_percent = 50

/// Refuses a read that writes fewer rows than `smallest_read_percent` of the active
/// rows, as the pair of rows it would write and the active rows; none active passes.
pub fn check(
  active active: Int,
  writing writing: Int,
) -> Result(Nil, #(Int, Int)) {
  use <- bool.guard(
    active <= 0 || writing * 100 >= active * smallest_read_percent,
    Ok(Nil),
  )
  Error(#(writing, active))
}

/// `check` over what a comparison of the active rows with the incoming ones counted: the active
/// rows are those that changed, went or stayed, and the rows to write are those that are new,
/// changed or stayed.
pub fn check_comparison(
  inserted inserted: Int,
  changed changed: Int,
  retired retired: Int,
  unchanged unchanged: Int,
) -> Result(Nil, #(Int, Int)) {
  check(
    active: changed + retired + unchanged,
    writing: inserted + changed + unchanged,
  )
}
