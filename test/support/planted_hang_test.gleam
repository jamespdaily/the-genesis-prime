//// The fixture of `runner_timeout_test`: a test that never ends and a quick one, both
//// tagged `planted_hang`. The first run skips the tag (`genesis_prime_test.skipped_tags`),
//// so these run only in the child VM that test starts with `--tag planted_hang`.

import gleam/erlang/process
import tools/owned_test
import unitest

pub fn a_quick_planted_test() -> Nil {
  use <- owned_test.run(5000)
  use <- unitest.tag("planted_hang")
  Nil
}

pub fn a_hung_planted_test() -> Nil {
  use <- owned_test.run(5000)
  use <- unitest.tag("planted_hang")
  process.sleep_forever()
}
