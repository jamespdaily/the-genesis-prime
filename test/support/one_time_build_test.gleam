//// The runner's limit counts a one-time build. `owned_test.run` stops its deadline
//// while a body is inside `database_support.once`, but the runner's limit (`unitest`'s
//// timeout, `owned_test.runner_limit_ms`) runs the whole time: the test that asks first
//// pays for the build. Each family of builds below is the first argument of a call of
//// `database_support.once` as the call writes it, with the longest the build took
//// when measured alone on a machine under load 6, in milliseconds (a build under 1000 ms
//// prints no time, so a row of 999 stands for "under 1 s"). A build must take under half
//// the limit when measured so: on CI the builds share the processors with the tests of
//// the run, and the same fixture build, 3.4 s alone, took 28.7 s there.

import code_rule/repository
import code_rule/syntax
import glance
import gleam/bit_array
import gleam/int
import gleam/list
import gleam/option.{Some}
import gleam/result
import gleam/string
import tools/owned_test

/// One family of builds and its measured milliseconds.
type Build {
  Build(family: String, milliseconds: Int)
}

/// The rows are not measured yet.
fn builds() -> List(Build) {
  [Build(family: "\"not_measured\"", milliseconds: 0)]
}

/// The first argument of every call of `database_support.once` under `test/`, as
/// written, outside the module that tests `once` itself.
fn families_called() -> List(String) {
  repository.sources(["test"])
  |> list.filter(fn(file) {
    file.path != "test/platform/step/database_support_test.gleam"
  })
  |> list.flat_map(fn(file) {
    let module = syntax.parse(file)
    list.filter_map(syntax.calls(module), fn(call) {
      case call.called {
        syntax.CalledThroughVariable(
          variable: "database_support",
          label: "once",
        ) ->
          case
            syntax.argument(
              arguments: call.arguments,
              label: "key",
              position: syntax.FirstArgument,
            )
          {
            Some(expression) -> {
              let glance.Span(start:, end:) = syntax.span_of(expression)
              bit_array.slice(<<file.text:utf8>>, start, end - start)
              |> result.try(bit_array.to_string)
              |> result.map(string.trim)
            }
            _ -> Error(Nil)
          }
        _ -> Error(Nil)
      }
    })
  })
  |> list.unique
  |> list.sort(string.compare)
}

pub fn the_runner_limit_counts_a_one_time_build_so_each_build_is_under_the_limit_test() -> Nil {
  // Deadline: the test folder is read and parsed once for the whole run, which the
  // other rules share; under 3 s alone.
  use <- owned_test.run(20_000)
  let rows = builds()
  let families = list.map(rows, fn(row) { row.family })
  let called = families_called()
  assert list.filter(called, fn(family) { !list.contains(families, family) })
    == []
    as "every family of one-time builds under test/ has a row, with its measured time"
  assert list.filter(families, fn(family) { !list.contains(called, family) })
    == []
    as "every row is a family some call builds"
  list.each(rows, fn(row) {
    assert row.milliseconds * 2 < owned_test.runner_limit_ms
      as {
        row.family
        <> " took "
        <> int.to_string(row.milliseconds)
        <> " ms alone, which is not under half the runner's "
        <> int.to_string(owned_test.runner_limit_ms)
        <> " ms limit"
      }
  })
}
