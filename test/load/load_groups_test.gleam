//// What the groups load tool's row reader makes of the samples of the service's mailbox: a
//// queue that stays under the bound is bounded, one that grows is reported as unbounded, and a
//// run with no sample says nothing was measured. The samples are planted here, one every 10 ms.

import gleam/int
import gleam/list
import gleam/string
import load/load_groups
import tools/owned_test

/// `count` samples, one every 10 ms from 0, the queue of the `n`th given by `queue`.
fn samples(count count: Int, queue queue: fn(Int) -> Int) -> List(#(Int, Int)) {
  int.range(from: count - 1, to: -1, with: [], run: list.prepend)
  |> list.map(fn(n) { #(n * 10, queue(n)) })
}

pub fn load_groups_reads_mailbox_samples_test() -> Nil {
  use <- owned_test.run(5000)
  let flat =
    load_groups.judged_mailbox(
      series: samples(count: 300, queue: fn(n) { n % 3 }),
      bound: 50,
    )
  assert flat.held as "a queue of at most two messages is bounded"
  assert string.contains(flat.said, "longest 2")
    as "the line names the longest queue"
  let growing =
    load_groups.judged_mailbox(
      series: samples(count: 300, queue: fn(n) { n }),
      bound: 50,
    )
  assert !growing.held as "a queue that grows by one every 10 ms is not bounded"
  assert string.contains(growing.said, "unbounded")
  assert string.contains(growing.said, "longest 299")
  let none = load_groups.judged_mailbox(series: [], bound: 50)
  assert !none.held as "a run with no sample shows nothing is bounded"
}
