//// A stub: the type of `group_character_entry`, with a codec that fails every test of it until
//// the generated file takes its place.

/// The record's fields in wire order. A field named `field_N` is the Nth of the
/// record: its own doc names the fact that shows its value is safe, and one
/// with no such doc has no use the client's code shows.
pub type GroupCharacterEntry {
  GroupCharacterEntry(
    /// Open: What does the client keep this 15-bit value for? The reader keeps
    /// it and no use was traced.
    value_15: Int,
    /// Open: What does the client keep this 16-bit value for? The reader keeps
    /// it and no use was traced.
    value_16: Int,
  )
}
