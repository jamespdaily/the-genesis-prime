//// A stub: the type of `group_stat`, with a codec that fails every test of it until
//// the generated file takes its place.

/// The record's fields in wire order. A field named `field_N` is the Nth of the
/// record: its own doc names the fact that shows its value is safe, and one
/// with no such doc has no use the client's code shows.
pub type GroupStat {
  GroupStat(
    /// Open: What does the client keep this 16-bit value for? The reader keeps
    /// it in the member and no use was traced.
    value_16: Int,
    /// Open: What does the client keep this 8-bit value for? The reader keeps
    /// it in the member and no use was traced.
    value_8: Int,
  )
}
