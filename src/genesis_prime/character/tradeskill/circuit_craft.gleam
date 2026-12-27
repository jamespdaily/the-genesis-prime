//// A circuit craft at a station: the craft that makes a weapon or armor with a power core.

import genesis_prime/data/message/tradeskill_circuit_finish.{
  type TradeskillCircuitFinish,
}
import genesis_prime/data/table/loader/store as table_store
import gleam/dict.{type Dict}

/// The Item2Category of a power core.
pub const core_category = 143

/// Why a circuit craft's start or finish changes nothing.
pub type Refusal {
  NotBuilt
}

/// What the window shows for a finish's inputs.
pub type Figures {
  Figures(chance: Float, highest: Float, cost: Int)
}

/// Whether each of the five ItemStat entries of the item is a crafting socket. A stub.
pub fn sockets(
  tables tables: table_store.Tables,
  item2_id item2_id: Int,
) -> List(Bool) {
  let _ = #(tables, item2_id)
  []
}

/// A 32-bit word of the client's read as the signed number it is. A stub.
pub fn signed(word word: Int) -> Int {
  word
}

/// The bytes of entropy the elements of `sockets` take. A stub.
pub fn draw_bytes(sockets sockets: List(Bool)) -> Int {
  let _ = sockets
  0
}

/// The elements drawn for the sockets. A stub.
pub fn elements(sockets sockets: List(Bool), entropy entropy: BitArray) -> Int {
  let _ = #(sockets, entropy)
  0
}

/// The chance, the highest chance allowed and the cost the client's window shows. A stub.
pub fn figures(
  tables tables: table_store.Tables,
  output_item2_id output_item2_id: Int,
  press press: TradeskillCircuitFinish,
  socket_groups socket_groups: Int,
  entitlements entitlements: Dict(Int, Int),
) -> Result(Figures, Refusal) {
  let _ = #(tables, output_item2_id, press, socket_groups, entitlements)
  Error(NotBuilt)
}
