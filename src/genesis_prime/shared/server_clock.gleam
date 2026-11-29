//// The server's clock as a player's client reads it: 32 bits of milliseconds from the
//// origin a join carries.

/// The clock's 32 bits: the server time of 0x638 and the estimate start of
/// 0x262 are 32 bits wide (opcode.0x638).
const server_time_modulus = 4_294_967_296

/// The map's server time at monotonic time `monotonic_ms`, for a map started at
/// `origin_ms` on the same clock: milliseconds on the map's own clock, which
/// started at 0 when the map started (the monotonic time of `Started`), taken mod
/// 2^32 because the client's fields hold 32 bits (opcode.0x638). A player's
/// connection stamps its unit's 0x262 and 0x638s with it from the origin
/// `Joined` carries, in the order it takes its inputs, so they share one clock
/// and for a viewer only go forward. It only goes forward until the map is 49.7
/// days old, when it
/// counts from 0 again: the client takes a time sample only when its signed
/// 32-bit difference from the last is at least half the send interval, and
/// ignores one that is not (FitServerTime 0x14079ab90); its fit across the wrap
/// is not read.
pub fn server_time(
  origin_ms origin_ms: Int,
  monotonic_ms monotonic_ms: Int,
) -> Int {
  { monotonic_ms - origin_ms } % server_time_modulus
}
