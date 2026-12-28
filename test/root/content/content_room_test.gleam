//// The room the server's loaded data takes of the region a VM keeps its
//// persistent terms in (literal_alloc: 1,024 MiB unless `+MIscs` says
//// otherwise, and the release says nothing). The server holds its tables and
//// one content load there for as long as it runs, and a full region ends it.

import gleam/int
import gleam/io
import support/client_tables
import support/world_content_support
import tools/owned_test
import unitest

/// The bytes of a mebibyte.
const mebibyte = 1_048_576

/// The most of the VM's default region, in MiB, the server's tables and content
/// may take: 65% of 1,024, a server choice that leaves room for more worlds.
/// The limit is on persistent terms: tables read from the saved cache take about 44 MiB more, and a VM of 1,024 MiB dies near 993 MiB.
const most_mebibytes = 665

pub fn the_servers_tables_and_content_leave_room_in_its_memory_region_test() -> Nil {
  // deadline: the world-data part makes both loads before its first test. Run
  // by name, this test makes them itself, which on a busy machine takes a
  // `--timeout` over the runner's 60 s.
  use <- owned_test.run(60_000)
  use <- unitest.tag("world_data")
  use <- unitest.guard(world_content_support.present())
  let #(_tables, tables_room) = client_tables.shared_with_its_room()
  let content = world_content_support.world_content()
  let taken =
    "the server's tables take "
    <> int.to_string(tables_room / mebibyte)
    <> " MiB and its content "
    <> int.to_string(content.room / mebibyte)
    <> " MiB of the region"
  io.println(taken)
  assert tables_room + content.room <= most_mebibytes * mebibyte as taken
}
