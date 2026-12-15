//// The switch of the whole-data sweeps (`support/whole_data`): a value of `1` asks for them, any other value or
//// none does not, so a pull request's run, which sets nothing, skips them; where they are asked for and a need is
//// missing the sweep fails naming it, so a nightly never goes green with a sweep skipped.

import support/whole_data.{Missing, Need, Run, Skip}
import tools/owned_test

pub fn a_value_of_one_asks_for_the_whole_data_sweeps_and_nothing_else_does_test() -> Nil {
  use <- owned_test.run(5000)
  assert whole_data.wanted(variable: Ok("1")) as "1 asks for them"
  assert !whole_data.wanted(variable: Error(Nil)) as "no variable does not"
  assert !whole_data.wanted(variable: Ok("")) as "an empty value does not"
  assert !whole_data.wanted(variable: Ok("0")) as "0 does not"
  assert !whole_data.wanted(variable: Ok("true")) as "any other word does not"
}

pub fn a_sweep_is_skipped_where_the_variable_is_unset_and_asks_for_no_need_test() -> Nil {
  use <- owned_test.run(5000)
  let never_asked =
    Need("a need that must not be asked", fn() { panic as "this need is asked" })
  assert whole_data.decide(variable: Error(Nil), needs: [never_asked]) == Skip
    as "no variable skips the sweep without asking a need"
  assert whole_data.decide(variable: Ok("0"), needs: [never_asked]) == Skip
    as "0 skips it"
}

pub fn a_sweep_fails_naming_the_first_missing_need_where_the_variable_is_one_test() -> Nil {
  use <- owned_test.run(5000)
  let there = Need("the first", fn() { True })
  let ground = Need("the ground folder", fn() { False })
  let never_asked =
    Need("after the missing one", fn() { panic as "this need is asked" })
  assert whole_data.decide(variable: Ok("1"), needs: [
      there,
      ground,
      never_asked,
    ])
    == Missing(need: "the ground folder")
    as "the first need that is not there is named, and none after it is asked"
}

pub fn a_sweep_runs_where_the_variable_is_one_and_every_need_is_there_test() -> Nil {
  use <- owned_test.run(5000)
  let there = Need("the first", fn() { True })
  let also = Need("the second", fn() { True })
  assert whole_data.decide(variable: Ok("1"), needs: [there, also]) == Run
    as "every need there: the sweep runs"
  assert whole_data.decide(variable: Ok("1"), needs: []) == Run
    as "no need: the sweep runs"
}
