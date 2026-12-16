//// A stub: the type of `group_place`, with a codec that fails every test of it until
//// the generated file takes its place.

/// The record's fields in wire order. A field named `field_N` is the Nth of the
/// record: its own doc names the fact that shows its value is safe, and one
/// with no such doc has no use the client's code shows.
pub type GroupPlace {
  GroupPlace(
    /// Open: Is this 14-bit value the realm id of the member's place? The
    /// reader keeps it and no use was traced.
    realm_id: Int,
    /// Open: Is this 15-bit value the zone id of the member's place? The reader
    /// keeps it and no use was traced.
    zone_id: Int,
    /// Open: Is this 32-bit value the map id of the member's place? The reader
    /// keeps it and no use was traced.
    map_id: Int,
    /// Open: Is this 32-bit value the phase of the member's place? The reader
    /// keeps it and no use was traced.
    phase_id: Int,
  )
}
