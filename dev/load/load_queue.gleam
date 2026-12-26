//// The map's message queue as the load runs read it (`load_moves_ffi`
//// samples it in the server's node): which second of a run held the longest queue, and
//// what the messages waiting in one mailbox were. Pure: a test plants the samples.
////
//// ```
//// the probe's Probe ─▶ summary, lines ─▶ what a run prints of the map's queue
//// (ms, queue) every 10 ms ─▶ by_second ─▶ the longest queue of each second ─▶ peak
//// the names of a mailbox's messages ─▶ kinds ─▶ each name and its count, the most first
//// (ms, reductions) every 10 ms ─▶ reductions_between ─▶ what the map spent in a window
//// (ms, queue) every 10 ms ─▶ longest_between ─▶ the longest queue in a window
//// ```
////
//// - A second is the sample's millisecond divided by 1,000, the run's first sample at 0.
//// - The reductions of a window are the last sample at or before its end less the first at
////   or after its start.
//// - The kind of a message is the name of its variant, which the probe reads from the
////   first element of its tuple (`load_moves_ffi`).

import genesis_prime/platform/group_registry
import genesis_prime/unit/registry.{type UnitRegistry} as unit_registry
import gleam/dict
import gleam/erlang/process.{type Pid, type Subject}
import gleam/float
import gleam/int
import gleam/list
import gleam/option.{None, Some}
import gleam/order
import gleam/result
import gleam/string
import load/load_sample
import load/load_step

/// What the probe read of the map in the server's node (`load_moves_ffi`): the longest
/// queue, the sum of each sample's queue, the samples, how many of them found the map
/// running, each sample's time (ms since the probe started) and queue, the mailboxes
/// taken, the map's memory in bytes when its queue was longest and each sample's time and
/// the reductions the maps had spent by then.
pub type Probe {
  Probe(
    longest: Int,
    sum: Int,
    samples: Int,
    running: Int,
    series: List(#(Int, Int)),
    taken: List(Taken),
    peak_memory_bytes: Int,
    reductions_series: List(#(Int, Int)),
  )
}

/// The names of the messages waiting in the map at `at_ms`, when its queue was `queue`.
pub type Taken {
  Taken(at_ms: Int, queue: Int, names: List(String))
}

/// The longest queue found in one second of a run.
pub type Second {
  Second(second: Int, longest: Int)
}

/// The longest queue of each second that holds a sample, the first second first.
pub fn by_second(series series: List(#(Int, Int))) -> List(Second) {
  list.fold(series, dict.new(), fn(seconds, sample) {
    dict.upsert(seconds, sample.0 / 1000, fn(found) {
      int.max(option.unwrap(found, 0), sample.1)
    })
  })
  |> dict.to_list
  |> list.sort(fn(one, other) { int.compare(one.0, other.0) })
  |> list.map(fn(second) { Second(second: second.0, longest: second.1) })
}

/// The second with the longest queue, the earlier of two with the same, or `Error(Nil)`
/// for a run that took no sample.
pub fn peak(series series: List(#(Int, Int))) -> Result(Second, Nil) {
  list.fold(by_second(series:), Error(Nil), fn(peak, second) {
    case peak {
      Ok(Second(longest:, ..)) if longest >= second.longest -> peak
      Ok(_) | Error(Nil) -> Ok(second)
    }
  })
}

/// How many messages of each name, the most first, those with the same count in
/// alphabetical order.
pub fn kinds(names names: List(String)) -> List(#(String, Int)) {
  list.fold(names, dict.new(), fn(counts, name) {
    dict.upsert(counts, name, fn(found) { option.unwrap(found, 0) + 1 })
  })
  |> dict.to_list
  |> list.sort(fn(one, other) {
    case int.compare(other.1, one.1) {
      order.Eq -> string.compare(one.0, other.0)
      by_count -> by_count
    }
  })
}

/// A mean of `total` over `count`, to one decimal, or a dash for none.
pub fn per(total total: Int, count count: Int) -> String {
  case count {
    0 -> "-"
    _ ->
      float.to_string(float.to_precision(
        int.to_float(total) /. int.to_float(count),
        1,
      ))
  }
}

/// `part` of `whole` as a percentage to one decimal, or a dash for no whole.
pub fn percent(part part: Int, whole whole: Int) -> String {
  case whole {
    0 -> "-"
    _ ->
      float.to_string(float.to_precision(
        100.0 *. int.to_float(part) /. int.to_float(whole),
        1,
      ))
      <> "%"
  }
}

/// The map's queue over a step in one line: the longest, the mean over the samples and the
/// share of the samples that found the map running.
pub fn summary(probe probe: Probe) -> String {
  "the map's message queue: longest "
  <> int.to_string(probe.longest)
  <> ", mean "
  <> per(total: probe.sum, count: probe.samples)
  <> " over "
  <> int.to_string(probe.samples)
  <> " samples, one every 10 ms; its process was found running in "
  <> percent(part: probe.running, whole: probe.samples)
  <> " of them"
}

/// The reductions the maps spent from `from_ms` to `to_ms` (ms since the probe started): the
/// last sample at or before `to_ms` less the first at or after `from_ms`, or `Error(Nil)`
/// when the window holds no two samples.
pub fn reductions_between(
  probe probe: Probe,
  from_ms from_ms: Int,
  to_ms to_ms: Int,
) -> Result(Int, Nil) {
  let first =
    list.find(probe.reductions_series, fn(sample) { sample.0 >= from_ms })
  let last =
    list.find(list.reverse(probe.reductions_series), fn(sample) {
      sample.0 <= to_ms
    })
  case first, last {
    Ok(first), Ok(last) if last.0 > first.0 -> Ok(last.1 - first.1)
    _, _ -> Error(Nil)
  }
}

/// The longest queue any sample showed from `from_ms` to `to_ms` (ms since the probe
/// started), or `Error(Nil)` when no sample falls in the window.
pub fn longest_between(
  probe probe: Probe,
  from_ms from_ms: Int,
  to_ms to_ms: Int,
) -> Result(Int, Nil) {
  list.filter(probe.series, fn(sample) {
    sample.0 >= from_ms && sample.0 <= to_ms
  })
  |> list.map(fn(sample) { sample.1 })
  |> list.reduce(int.max)
}

/// What a run prints of the map's queue: the longest queue of each second, the step's
/// `marks` (a name and its millisecond since the probe started), the peak, what the
/// mailboxes taken held, and the map's memory when its queue was longest.
pub fn lines(
  probe probe: Probe,
  marks marks: List(#(String, Int)),
) -> List(String) {
  list.flatten([
    [
      "the map's longest queue in each second (second: queue): "
        <> string.join(
        list.map(by_second(series: probe.series), fn(second) {
          int.to_string(second.second) <> ": " <> int.to_string(second.longest)
        }),
        ", ",
      ),
      "marks of the step, in seconds from the probe's start: "
        <> string.join(
        list.map(marks, fn(mark) {
          mark.0 <> " " <> int.to_string(mark.1 / 1000)
        }),
        ", ",
      ),
      case peak(series: probe.series) {
        Ok(Second(second:, longest:)) ->
          "the map's queue peaked in second "
          <> int.to_string(second)
          <> " at "
          <> int.to_string(longest)
        Error(Nil) -> "the map's queue was never sampled"
      },
    ],
    case probe.taken {
      [] -> [
        "no mailbox was taken: the queue never passed 1,000 (at most 6 are taken in a run, 500 ms apart)",
      ]
      taken ->
        list.prepend(
          list.map(taken, fn(one) {
            "the map's mailbox at "
            <> int.to_string(one.at_ms)
            <> " ms, "
            <> int.to_string(one.queue)
            <> " messages: "
            <> string.join(
              list.map(kinds(names: one.names), fn(kind) {
                kind.0 <> " " <> int.to_string(kind.1)
              }),
              ", ",
            )
          }),
          int.to_string(list.length(taken))
            <> " mailboxes were taken (at most 6 in a run, 500 ms apart, each when the queue passed 1,000):",
        )
    },
    [
      "the map's memory when its queue was longest: "
      <> int.to_string(probe.peak_memory_bytes)
      <> " bytes",
    ],
  ])
}

/// The most messages of a mailbox the sampler copies out to read their ages
/// (`load_wait_ffi`): a longer queue is counted as unread, since copying it would cost the
/// process that owns it more than the instrument may.
pub const read_cap = 5000

/// The processes a mailbox sampler reads, found each sample, and what they are called in
/// the run's lines (a connection, a unit).
pub type Finder {
  Finder(kind: String, find: fn() -> List(Pid))
}

/// The finder of the process registered as `name`, none while it is not running.
pub fn registered(
  kind kind: String,
  name name: process.Name(message),
) -> Finder {
  Finder(kind:, find: fn() {
    case process.named(name) {
      Ok(pid) -> [pid]
      Error(Nil) -> []
    }
  })
}

/// What the sampler read of one mailbox: the hash of each message in the order it waits, or
/// that the queue was over `read_cap` and was not read.
pub type Read {
  Hashes(List(Int))
  Unread
}

/// A process with a queue at one sample: how many messages wait and what was read of them.
/// A process with an empty queue is not listed.
pub type Mailbox {
  Mailbox(pid: Pid, queued: Int, read: Read)
}

/// Every process with a queue at `at_ms` (ms since the sampler started), and how many
/// processes the finder found then, with a queue or none.
pub type MailboxSample {
  MailboxSample(at_ms: Int, found: Int, mailboxes: List(Mailbox))
}

/// The samples one sampler took, and the kind of process it read.
pub type Mailboxes {
  Mailboxes(kind: String, samples: List(MailboxSample))
}

/// What the samples show: the age in ms of the message at the head of each mailbox with a
/// queue, the mailboxes that were over the cap and so unread, and for each sample the
/// longest queue of any mailbox (the sum of them and how many samples there are, for the mean),
/// and the fewest processes the finder found in a sample (0 for no sample).
pub type Ages {
  Ages(
    ages_ms: List(Int),
    unread: Int,
    longest_queue: Int,
    queue_sum: Int,
    samples: Int,
    fewest_found: Int,
  )
}

/// Everything that waits on `subject` now, before `found`, the newest first.
pub fn drain(subject: Subject(a), found: List(a)) -> List(a) {
  case process.receive(subject, within: 0) {
    Ok(item) -> drain(subject, [item, ..found])
    Error(Nil) -> found
  }
}

/// The finder of the connections of a Ranch listener; a listener that is not running raises,
/// and the sampler's stop raises it again (`stop_mailboxes`).
pub fn connections(listener listener: process.Name(Nil)) -> Finder {
  Finder(kind: "connection", find: fn() {
    load_sample.connection_processes(listener:)
  })
}

/// The finder of the units' processes: every member of the unit registry, each sample.
pub fn units(registry registry: UnitRegistry) -> Finder {
  Finder(kind: "unit", find: fn() {
    group_registry.all_members(unit_registry.scope(registry))
  })
}

/// A message of a mailbox as an earlier sample saw it: its hash and the sample it was first
/// seen in.
type Aged {
  Aged(hash: Int, first_ms: Int)
}

/// The age of the head of each mailbox at each sample, and the queue. A mailbox is first in,
/// first out, so the messages waiting at a sample are, in order, some of those of the sample
/// before it (the front ones taken) and then the new ones: each keeps the sample it was first
/// seen in (`align`). The age of the head is the sample's time less its first sample, so it
/// is low by less than one sample period. A process that is not in a sample has left it, and
/// the ages it had stay.
pub fn ages(mailboxes mailboxes: Mailboxes) -> Ages {
  let #(_, ages_ms, unread, longest, sum) =
    list.fold(mailboxes.samples, #(dict.new(), [], 0, 0, 0), fn(state, sample) {
      let #(seen, ages_ms, unread, longest, sum) = state
      let #(seen_now, ages_ms, unread, tick_longest) =
        list.fold(
          sample.mailboxes,
          #(dict.new(), ages_ms, unread, 0),
          fn(inner, mailbox) {
            let #(seen_now, ages_ms, unread, tick_longest) = inner
            let tick_longest = int.max(tick_longest, mailbox.queued)
            case mailbox.read {
              Unread -> #(seen_now, ages_ms, unread + 1, tick_longest)
              Hashes(hashes) -> {
                let before = result.unwrap(dict.get(seen, mailbox.pid), [])
                let aged = align(before:, now: hashes, at_ms: sample.at_ms)
                #(
                  dict.insert(seen_now, mailbox.pid, aged),
                  with_head_age(ages_ms:, aged:, at_ms: sample.at_ms),
                  unread,
                  tick_longest,
                )
              }
            }
          },
        )
      #(
        seen_now,
        ages_ms,
        unread,
        int.max(longest, tick_longest),
        sum + tick_longest,
      )
    })
  Ages(
    ages_ms: list.reverse(ages_ms),
    unread:,
    longest_queue: longest,
    queue_sum: sum,
    samples: list.length(mailboxes.samples),
    fewest_found: list.fold(mailboxes.samples, None, fn(fewest, sample) {
      case fewest {
        None -> Some(sample.found)
        Some(fewest) -> Some(int.min(fewest, sample.found))
      }
    })
      |> option.unwrap(0),
  )
}

/// The ages with the age at `at_ms` of the head of the messages `aged` put first, none for no
/// message.
fn with_head_age(
  ages_ms ages_ms: List(Int),
  aged aged: List(Aged),
  at_ms at_ms: Int,
) -> List(Int) {
  case aged {
    [Aged(first_ms:, ..), ..] -> [at_ms - first_ms, ..ages_ms]
    [] -> ages_ms
  }
}

/// The messages `now` with the sample each was first seen in: the messages `before` from the
/// first suffix of them that `now` begins with (the front taken, a first-in first-out queue), or,
/// when none is, each of `now` that is among them in the same order, so a message taken from the
/// middle by a selective receive leaves the rest their first sample. The rest are new.
fn align(
  before before: List(Aged),
  now now: List(Int),
  at_ms at_ms: Int,
) -> List(Aged) {
  case front_taken(before:, now:, at_ms:) {
    Ok(aligned) -> aligned
    Error(Nil) -> in_order(before:, now:, at_ms:, kept: [])
  }
}

fn front_taken(
  before before: List(Aged),
  now now: List(Int),
  at_ms at_ms: Int,
) -> Result(List(Aged), Nil) {
  case before {
    [] -> Error(Nil)
    [_, ..rest] ->
      case begins_with(before:, now:) {
        True ->
          Ok(list.append(
            before,
            list.map(list.drop(now, list.length(before)), fn(hash) {
              Aged(hash:, first_ms: at_ms)
            }),
          ))
        False -> front_taken(before: rest, now:, at_ms:)
      }
  }
}

fn begins_with(before before: List(Aged), now now: List(Int)) -> Bool {
  case before, now {
    [], _ -> True
    [Aged(hash:, ..), ..rest], [first, ..others] if hash == first ->
      begins_with(before: rest, now: others)
    _, _ -> False
  }
}

fn in_order(
  before before: List(Aged),
  now now: List(Int),
  at_ms at_ms: Int,
  kept kept: List(Aged),
) -> List(Aged) {
  case now {
    [] -> list.reverse(kept)
    [hash, ..rest] ->
      case list.drop_while(before, fn(aged) { aged.hash != hash }) {
        [found, ..later] ->
          in_order(before: later, now: rest, at_ms:, kept: [found, ..kept])
        [] ->
          in_order(before:, now: rest, at_ms:, kept: [
            Aged(hash:, first_ms: at_ms),
            ..kept
          ])
      }
  }
}

/// The 99th percentile of the ages (nearest rank, `load_step.percentile`), or `Error(Nil)`
/// when no sample held a queue.
pub fn age_p99_ms(ages ages: Ages) -> Result(Int, Nil) {
  case ages.ages_ms {
    [] -> Error(Nil)
    values -> Ok(load_step.percentile(values:, percent: 99))
  }
}

/// The two lines a run prints of the mailboxes: the longest queue and the mean of each sample's
/// longest, and the age of the head, its 99th percentile and longest, with the samples over
/// the cap that were not read.
pub fn mailbox_lines(mailboxes mailboxes: Mailboxes) -> List(String) {
  let ages = ages(mailboxes:)
  let the = "the " <> mailboxes.kind <> "s' message "
  [
    the
      <> "queue: longest "
      <> int.to_string(ages.longest_queue)
      <> ", mean "
      <> per(total: ages.queue_sum, count: ages.samples)
      <> " over "
      <> int.to_string(ages.samples)
      <> " samples",
    the
      <> "age: "
      <> case age_p99_ms(ages:) {
      Ok(p99) ->
        "p99 "
        <> int.to_string(p99)
        <> " ms, longest "
        <> int.to_string(list.fold(ages.ages_ms, 0, int.max))
        <> " ms over "
        <> int.to_string(list.length(ages.ages_ms))
        <> " samples with a queue"
      Error(Nil) ->
        "no sample held a queue, so there is no p99 and no longest age"
    }
      <> "; "
      <> int.to_string(ages.unread)
      <> " samples over "
      <> int.to_string(read_cap / 1000)
      <> ","
      <> string.pad_start(int.to_string(read_cap % 1000), 3, "0")
      <> " queued, not read",
  ]
}

/// A running sampler of one `start_mailboxes`, the process that takes the samples.
pub type Sampler

/// (ms, messages waiting) of each sample, the queues of its mailboxes summed.
pub fn queued_series(mailboxes mailboxes: Mailboxes) -> List(#(Int, Int)) {
  list.map(mailboxes.samples, fn(sample) {
    #(
      sample.at_ms,
      list.fold(sample.mailboxes, 0, fn(queued, mailbox) {
        queued + mailbox.queued
      }),
    )
  })
}

/// How often the sampler reads the mailboxes, in milliseconds.
const sample_every_ms = 10

/// Starts sampling the processes `finder` finds, copying out the messages of a queue up to
/// `read_cap`. The sampler is a process of the node it is started in, which must be the node of
/// the processes, and takes its first sample at once.
pub fn start_mailboxes(
  finder finder: Finder,
  read_cap read_cap: Int,
) -> Sampler {
  start_sampler(finder.find, sample_every_ms, read_cap)
}

/// Stops the sampler and gives its samples, named for the kind of process `finder` found. A
/// sampler whose finder failed raises that failure here, and one that is gone raises at once.
pub fn stop_mailboxes(
  finder finder: Finder,
  sampler sampler: Sampler,
) -> Mailboxes {
  Mailboxes(kind: finder.kind, samples: stop_sampler(sampler))
}

@external(erlang, "load_wait_ffi", "start_mailboxes")
fn start_sampler(
  find: fn() -> List(Pid),
  every_ms: Int,
  read_cap: Int,
) -> Sampler

@external(erlang, "load_wait_ffi", "stop_mailboxes")
fn stop_sampler(sampler: Sampler) -> List(MailboxSample)
