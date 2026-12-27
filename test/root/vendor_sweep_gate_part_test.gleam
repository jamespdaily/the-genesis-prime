//// The check part of the vendor sweep: the part runs the sweep for the 20 vendors, each on a
//// fresh database, holds every row to the client's words and prices, then the run to the
//// committed baseline, and prints the table of the server's answers, the notes and the wall time
//// it took, each line after `vendor_sweep ` for the check's summary to show. The part is skipped
//// when GENESIS_NO_CLIENT=1, as `real-tables` is (the `check` header).

import bots/spell_sweep
import bots/vendor_sweep
import bots/vendor_sweep/answer.{Sold}
import bots/vendor_sweep/gate
import genesis_prime/data/message/buyback_entry
import gleam/int
import gleam/list
import gleam/string
import simplifile
import support/client_tables
import support/sweep_part_support
import support/vendor_sweep_support
import tools/owned_test
import unitest

/// The committed baseline the run is held to. It records this server's own answers at the
/// commit that wrote it: nothing traces it to the client, so it holds the server to what it
/// answered then and does not say an answer is right.
const baseline_file = "test/fixture/vendor_sweep/baseline.tsv"

// Whole server: the gate part holds the 315 stock rows to the baseline with a bot on a real connection beside each vendor, which no layer below holds
/// The part: the sweep of the 20 vendors held to the client and then to the baseline. Each
/// of the 315 rows is held to the client's words and prices (`vendor_sweep.off_client`): the
/// buy, the refund inside the window and the plain sale after it, which the driven clock's
/// advance past the window's end reaches. A Dominion character stands at each Dominion vendor
/// and an Exile one at each Exile vendor and each vendor friendly to both sides; each vendor's Buyback list holds the last sale for the
/// credits it gave. It prints the table of each stock row's answer and each note (the line to
/// put in the baseline); a failure prints each line the gate names. The run holds one line for
/// each of the 315 `vendor_item` rows, and its wall time is printed as `vendor_sweep time` and
/// `N ms`, N a measured number, so a run over the part's 60 s allowance shows.
pub fn gate_part_runs_on_fresh_databases_test() -> Nil {
  use <- owned_test.run(600_000)
  use <- unitest.tag("vendor_sweep")
  use <- unitest.guard(client_tables.present())
  let assert Ok(text) = simplifile.read(baseline_file)
    as "the baseline file is committed"
  let assert Ok(baseline) = gate.parse(text:) as "the baseline file parses"
  let #(runs, took_ms) =
    spell_sweep.timed(fn() { vendor_sweep_support.run_of_all() })
  assert took_ms > 0 as "the clock moved while the vendors ran"
  let run = vendor_sweep_support.gate_run(runs:)
  assert list.length(run.lines) == 315 as "one line for each of the 315 rows"
  assert list.length(run.seated) == 20 as "20 vendors were seated"
  let rows = list.flat_map(runs, fn(vendor_run) { vendor_run.rows })
  let off_client = vendor_sweep.off_client(rows:)
  assert off_client == []
    as {
      "rows that are not what the client's tables and prices say:\n"
      <> string.join(off_client, "\n")
    }
  assert count(rows:, word: fn(row) { row.refund }) == 312
    as "312 refund sales: every offered row"
  assert count(rows:, word: fn(row) { row.sell }) == 312
    as "312 plain sales: every offered row"
  list.each(runs, fn(vendor_run) { holds_last_sale(run: vendor_run) })
  assert list.map(runs, fn(each) {
      #(each.creature_id, each.vendor_faction, each.player_faction)
    })
    == [
      #(11_705, 171, 167),
      #(24_491, 170, 166),
      #(27_039, 170, 166),
      #(27_230, 170, 166),
      #(28_739, 171, 167),
      #(33_905, 171, 167),
      #(35_997, 219, 167),
      #(36_130, 219, 167),
      #(36_131, 219, 167),
      #(36_133, 219, 167),
      #(36_411, 171, 167),
      #(36_428, 171, 167),
      #(36_430, 171, 167),
      #(36_432, 171, 167),
      #(36_452, 170, 166),
      #(36_454, 170, 166),
      #(36_466, 166, 166),
      #(36_467, 170, 166),
      #(36_469, 170, 166),
      #(50_889, 170, 166),
    ]
    as "a Dominion character (166) stands at each Dominion vendor (170 or 166), an Exile one (167) at each Exile vendor (171) and at each vendor friendly to both (219)"
  let verdict = gate.compare(baseline:, run:)
  list.each(runs, fn(vendor_run) {
    string.split(vendor_sweep.table(rows: vendor_run.rows), "\n")
    |> list.each(fn(line) {
      sweep_part_support.print_line(
        sweep: "vendor_sweep",
        kind: "table",
        text: line,
      )
    })
  })
  list.each(verdict.notes, fn(note) {
    sweep_part_support.print_line(
      sweep: "vendor_sweep",
      kind: "note",
      text: note,
    )
  })
  sweep_part_support.print_line(
    sweep: "vendor_sweep",
    kind: "time",
    text: int.to_string(took_ms) <> " ms",
  )
  assert verdict.failures == []
    as {
      "the sweep did worse than the baseline:\n"
      <> string.join(verdict.failures, "\n")
    }
}

/// How many rows have the word `sold` in the answer `of` picks.
fn count(
  rows rows: List(vendor_sweep.Row),
  word of: fn(vendor_sweep.Row) -> answer.Answer,
) -> Int {
  list.count(rows, fn(row) { answer.word(answer: of(row)) == "sold" })
}

/// The Buyback list the vendor's window sent after the sweep holds the last sale, for the
/// credits it gave, and every entry is paid in credits.
fn holds_last_sale(run run: vendor_sweep_support.VendorRun) -> Nil {
  let sold =
    list.filter_map(run.rows, fn(row) {
      case row.sell {
        Sold(gained:) -> Ok(#(row.expected.item2_id, gained))
        _ -> Error(Nil)
      }
    })
  let assert Ok(#(item, gained)) = list.last(sold)
    as "the sweep sold items at the vendor"
  assert list.any(run.buyback, fn(entry) {
    entry.item_id == item && entry.amount_1 == gained
  })
    as {
      "the Buyback list of vendor "
      <> int.to_string(run.creature_id)
      <> " holds the last sale, for the credits it gave"
    }
  assert list.all(run.buyback, fn(entry: buyback_entry.BuybackEntry) {
    entry.currency_type_1 == 1
  })
    as "every entry is paid in credits"
}
