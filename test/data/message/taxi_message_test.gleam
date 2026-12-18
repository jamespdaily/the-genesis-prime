//// The codec of the taxi unlock messages the server writes: one node (0x0186) and the whole set
//// (0x0188). Expected bytes are laid out by `message_support.packed` from the widths the client's
//// own readers give, not from the codec under test.
//// - `0x14007a530`: the reader of 0x0186, one 14-bit TaxiNode id.
//// - `0x14008eaa0`: the reader of 0x0188, a 32-bit count, then that many 32-bit ids.

import genesis_prime/data/message/bit_stream
import genesis_prime/data/message/taxi_node_unlocked.{TaxiNodeUnlocked}
import genesis_prime/data/message/taxi_nodes_unlocked.{TaxiNodesUnlocked}
import gleam/list
import support/message_support
import tools/owned_test

pub fn message_0x186_codec_matches_client_reader_test() -> Nil {
  use <- owned_test.run(5000)
  list.each([1, 5, 106, 261, 0x2000, 0x3FFF], fn(node_id) {
    message_support.assert_codec(
      name: "the node",
      body: message_support.packed([#(14, node_id)]),
      value: TaxiNodeUnlocked(taxi_node_id: node_id),
      encode: taxi_node_unlocked.encode,
      decode: taxi_node_unlocked.decode,
    )
  })
  assert taxi_node_unlocked.encode(TaxiNodeUnlocked(taxi_node_id: 0x4000))
    == Error(bit_stream.ValueDoesNotFit(
      field: "taxi_node_id",
      bits: 14,
      value: 0x4000,
    ))
    as "a node id of 15 bits does not fit the 14 bits of the client's reader"
}

/// Outside the list: the whole-set message the server writes at entry.
pub fn message_0x188_codec_matches_client_reader_test() -> Nil {
  use <- owned_test.run(5000)
  list.each(
    [
      #("no node", []),
      #("one node", [106]),
      #("three nodes", [1, 9, 0x0102_0304]),
    ],
    fn(case_) {
      let #(name, node_ids) = case_
      message_support.assert_codec(
        name:,
        body: message_support.counted(
          count_bits: 32,
          entries: list.map(node_ids, fn(id) { [#(32, id)] }),
        ),
        value: TaxiNodesUnlocked(taxi_node_ids: node_ids),
        encode: taxi_nodes_unlocked.encode,
        decode: taxi_nodes_unlocked.decode,
      )
    },
  )
}
