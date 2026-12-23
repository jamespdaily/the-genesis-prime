//// What the guilds load tool's row reader makes of the samples of the service's mailbox: a
//// queue that stays at or under the bound is bounded, one that grows is not, a queue that
//// drains in time after a hold has recovered, and a run with no sample says nothing was
//// measured. The samples are planted here, one every 10 ms.

import gleam/int
import gleam/list
import gleam/string
import load/load_guilds
import tools/owned_test

/// `count` samples, one every 10 ms from 0, the queue of the `n`th given by `queue`.
fn samples(count count: Int, queue queue: fn(Int) -> Int) -> List(#(Int, Int)) {
  int.range(from: count - 1, to: -1, with: [], run: list.prepend)
  |> list.map(fn(n) { #(n * 10, queue(n)) })
}

pub fn load_guilds_reads_mailbox_samples_test() -> Nil {
  use <- owned_test.run(5000)
  let flat =
    load_guilds.judged_mailbox(
      series: samples(count: 300, queue: fn(n) { n % 101 }),
      bound: 100,
    )
  assert flat.held as "a queue that reaches the bound is within it"
  assert string.contains(flat.said, "longest 100")
  let growing =
    load_guilds.judged_mailbox(
      series: samples(count: 300, queue: fn(n) { n }),
      bound: 100,
    )
  assert !growing.held as "a queue that grows past the bound is not"
  assert string.contains(growing.said, "longest 299")
  assert !load_guilds.judged_mailbox(series: [], bound: 100).held
    as "a run with no sample shows nothing is bounded"

  // Released at 1000 ms with 5000 ms to recover: the samples from 6000 ms on are judged.
  let recovered = fn(series) {
    load_guilds.judged_recovery(
      series:,
      released_ms: 1000,
      within_ms: 5000,
      under: 10,
    ).held
  }
  let drained_at = fn(ms) {
    samples(count: 800, queue: fn(n) {
      case n * 10 < ms {
        True -> 80
        False -> 9
      }
    })
  }
  assert recovered(drained_at(6000)) as "drained at the limit"
  assert !recovered(drained_at(6010)) as "one sample past the limit still full"
  assert !recovered(samples(count: 500, queue: fn(_) { 0 }))
    as "a run that ended before the limit shows nothing"
}
