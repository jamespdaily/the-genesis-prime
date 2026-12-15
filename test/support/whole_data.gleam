//// Whether a whole-data sweep runs: a test that reads every row of the world database to count or compare them
//// (tagged `world_data`) runs where `GENESIS_WHOLE_DATA` is `1` (the nightly job) and is skipped where it is
//// unset (a pull request's world-data part).

import envoy

/// Whether the variable's value asks for the whole-data sweeps: `1` does, anything else, or no variable, does not.
pub fn wanted(variable variable: Result(String, Nil)) -> Bool {
  variable == Ok("1")
}

/// Whether this run asks for the whole-data sweeps (`GENESIS_WHOLE_DATA`); the argument of `unitest.guard` that skips a
/// sweep where it is not wanted.
pub fn requested() -> Bool {
  wanted(variable: envoy.get("GENESIS_WHOLE_DATA"))
}
