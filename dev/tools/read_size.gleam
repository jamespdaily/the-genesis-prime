//// The size check every retail importer makes before it writes: a read that gives fewer
//// rows than half of the active ones is a changed input or an unread record, not a
//// changed record.

/// A read that gives fewer rows than this share of the active rows, in percent, is
/// refused.
pub const smallest_read_percent = 50

/// Refuses a read that writes fewer rows than `smallest_read_percent` of the active
/// rows, as the pair of rows it would write and the active rows; none active passes.
pub fn check(
  active active: Int,
  writing writing: Int,
) -> Result(Nil, #(Int, Int)) {
  case active > 0 && writing * 100 < active * smallest_read_percent {
    True -> Error(#(writing, active))
    False -> Ok(Nil)
  }
}
