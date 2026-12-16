//// A stub: the type of `group_mark`, with a codec that fails every test of it until
//// the generated file takes its place.

/// The record's fields in wire order. A field named `field_N` is the Nth of the
/// record: its own doc names the fact that shows its value is safe, and one
/// with no such doc has no use the client's code shows.
pub type GroupMark {
  GroupMark(marker_id: Int, unit_id: Int)
}
