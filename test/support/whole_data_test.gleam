//// The switch of the whole-data sweeps (`support/whole_data`): a value of `1` asks for them, any other value or
//// none does not, so a pull request's run, which sets nothing, skips them.

import support/whole_data
import tools/owned_test

pub fn a_value_of_one_asks_for_the_whole_data_sweeps_and_nothing_else_does_test() -> Nil {
  use <- owned_test.run(5000)
  assert whole_data.wanted(variable: Ok("1")) as "1 asks for them"
  assert !whole_data.wanted(variable: Error(Nil)) as "no variable does not"
  assert !whole_data.wanted(variable: Ok("")) as "an empty value does not"
  assert !whole_data.wanted(variable: Ok("0")) as "0 does not"
  assert !whole_data.wanted(variable: Ok("true")) as "any other word does not"
}
