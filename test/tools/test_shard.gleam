//// Which shard of a split run owns a test module. `./check part gleam-test K/N` runs the
//// tests of shard K of N: it sets `GENESIS_TEST_SHARD=K/N`, and every `owned_test.run`
//// reports a test of another shard skipped before its body starts.

import gleam/list
import gleam/option.{type Option, None}

/// The module's shard of `count`, from 1.
pub fn owner(module _module: String, count _count: Int) -> Int {
  1
}

/// Whether the module belongs to shard `shard` of `count`.
pub fn owns(module module: String, shard shard: Int, count count: Int) -> Bool {
  owner(module:, count:) == shard
}

/// The shard `K/N` names, with 1 <= K <= N.
pub fn parse(text _text: String) -> Option(#(Int, Int)) {
  None
}

/// The modules the greedy placement puts first, each with its measured seconds.
pub fn heavy_modules() -> List(#(String, Float)) {
  list.new()
}

/// The seconds of heavy modules each shard of `count` holds, from shard 1.
pub fn heavy_loads(count _count: Int) -> List(Float) {
  [0.0]
}
