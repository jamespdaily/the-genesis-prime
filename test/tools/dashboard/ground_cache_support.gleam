//// What the tests of the ground cache and of what asks it share: a cache
//// running under a supervisor that ends with the test, and makers whose
//// renders a test counts.

import gleam/bit_array
import gleam/erlang/process.{type Name, type Subject}
import gleam/otp/static_supervisor
import root/ask_support
import tools/dashboard/ground_cache.{type Figures, type Maker, Figures, Made}
import tools/open_wait

/// The figures every counting maker gives.
pub fn figures() -> Figures {
  Figures(lowest: -1122.1, highest: 897.2, width: 64, height: 64)
}

/// A maker that tells `renders` the asset it renders and makes a picture whose
/// file is the asset's name, so a test reads which asset an answer is of.
pub fn counting(renders renders: Subject(String)) -> Maker {
  fn(asset) {
    process.send(renders, asset)
    Ok(Made(png: bit_array.from_string(asset), figures: figures()))
  }
}

/// A cache of the assets `zones` that makes pictures as `make` says, running
/// under a supervisor of its own that ends with the test. Gives its name.
pub fn started(
  zones zones: List(String),
  make make: Maker,
) -> Name(ground_cache.Message) {
  let name = process.new_name("ground_cache_of_a_test")
  let assert Ok(tree) =
    static_supervisor.new(static_supervisor.OneForOne)
    |> static_supervisor.add(ground_cache.supervised(
      settings: ground_cache.Settings(zones:, make:),
      name:,
    ))
    |> static_supervisor.start
    as "the cache started"
  process.unlink(tree.pid)
  ask_support.guard(tree.pid)
  name
}

/// The asset's figures, asked of the cache and waited for.
pub fn figures_of(
  cache cache: Name(ground_cache.Message),
  asset asset: String,
) -> Result(Figures, ground_cache.Failure) {
  let reply = process.new_subject()
  ground_cache.about(cache:, asset:, reply:)
  open_wait.received(from: reply, what: "the figures of " <> asset)
}

/// The asset's PNG, asked of the cache with a deadline no test reaches.
pub fn picture_of(
  cache cache: Name(ground_cache.Message),
  asset asset: String,
) -> Result(BitArray, ground_cache.Failure) {
  ground_cache.picture_of(
    cache:,
    asset:,
    deadline_ms: ask_support.beyond_the_test_ms,
  )
}
