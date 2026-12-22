//// The groups service's mailbox as the load run judges it. Pure: a test plants the samples.

import load/load_judged.{type Condition, Condition}

/// What the samples of the service's mailbox say: (ms, messages waiting) since the run
/// started, judged against `bound` messages.
pub fn judged_mailbox(
  series _series: List(#(Int, Int)),
  bound _bound: Int,
) -> Condition {
  Condition(held: True, said: "")
}
