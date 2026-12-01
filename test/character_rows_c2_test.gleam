//// Rows of the decisions that tests of the combined connection rule in
//// `game_connection_objective_test`, `game_connection_inventory_test` and
//// `game_connection_departures_test` made, each at the rule that decides it.

import owned_test

pub fn objective_rows_1_test() -> Nil {
  use <- owned_test.run(10_000)
  assert False as "the rows are not written"
}

pub fn inventory_rows_1_test() -> Nil {
  use <- owned_test.run(10_000)
  assert False as "the rows are not written"
}

pub fn inventory_rows_2_test() -> Nil {
  use <- owned_test.run(10_000)
  assert False as "the rows are not written"
}

pub fn departures_rows_1_test() -> Nil {
  use <- owned_test.run(10_000)
  assert False as "the rows are not written"
}
