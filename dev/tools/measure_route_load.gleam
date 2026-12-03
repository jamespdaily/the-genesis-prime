//// What the route tables cost the server's start: the time to read them and the size of what is held. Run as
//// `gleam run -m tools/measure_route_load -- with` (every table the server reads) and `-- without` (every
//// table but Spline2 and Spline2Node), each in a fresh VM, with GENESIS_TABLE_DIR set; the difference is the cost
//// of the 13,304 Spline2 rows and 380,576 Spline2Node rows. It prints the read time in milliseconds, the words
//// the tables hold (`erts_debug:flat_size`, 8 bytes a word) and the VM's memory after a collection.
////
//// A round is read three times and each reading is printed, so the machine's own spread shows.

import argv
import envoy
import genesis_prime/data/table/loader/store
import genesis_prime/root/table_loader/server_table
import gleam/erlang/atom.{type Atom}
import gleam/int
import gleam/io
import gleam/list
import gleam/string

@external(erlang, "erts_debug", "flat_size")
fn flat_size(term: a) -> Int

@external(erlang, "erlang", "monotonic_time")
fn monotonic_ms(unit: Unit) -> Int

type Unit {
  Millisecond
}

@external(erlang, "erlang", "garbage_collect")
fn collect() -> Bool

@external(erlang, "erlang", "memory")
fn memory(kind: Atom) -> Int

fn total_memory() -> Int {
  memory(atom.create("total"))
}

/// Whether an entry is one of the two route tables.
fn is_route_table(entry: store.Entry) -> Bool {
  list.contains(["Spline2", "Spline2Node"], store.file(entry))
}

pub fn main() -> Nil {
  case envoy.get("GENESIS_TABLE_DIR") {
    Ok(folder) -> measure(folder:)
    Error(Nil) ->
      io.println_error("GENESIS_TABLE_DIR names the client's extracted tables")
  }
}

fn measure(folder folder: String) -> Nil {
  let entries = case argv.load().arguments {
    ["with"] -> server_table.entries()
    ["without"] ->
      list.filter(server_table.entries(), fn(entry) { !is_route_table(entry) })
    _ -> {
      io.println_error(
        "usage: gleam run -m tools/measure_route_load -- with|without",
      )
      []
    }
  }
  list.each([1, 2, 3], fn(round) {
    let _collected = collect()
    let before = total_memory()
    let started = monotonic_ms(Millisecond)
    let read =
      store.read(from: folder, entries:, requirements: [], derivations: [])
    let read_ms = monotonic_ms(Millisecond) - started
    let _collected = collect()
    io.println(string.join(
      [
        "round " <> int.to_string(round),
        "read " <> int.to_string(read_ms) <> " ms",
        "held " <> int.to_string(flat_size(read) * 8 / 1_048_576) <> " MiB",
        "vm memory +"
          <> int.to_string({ total_memory() - before } / 1_048_576)
          <> " MiB",
      ],
      ", ",
    ))
  })
}
