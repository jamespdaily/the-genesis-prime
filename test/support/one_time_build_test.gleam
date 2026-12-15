//// The runner's limit counts a one-time build. `owned_test.run` stops its deadline
//// while a body is inside `database_support.once`, but the runner's limit (`unitest`'s
//// timeout, `owned_test.runner_limit_ms`) runs the whole time: the test that asks first
//// pays for the build. Each family of builds below is the first argument of a call of
//// `database_support.once` as the call writes it, with the longest the build took
//// when measured alone on a machine under load 6, in milliseconds (a build under 1000 ms
//// prints no time, so a row of 999 stands for "under 1 s"). A build must take under half
//// the limit when measured so: on CI the builds share the processors with the tests of
//// the run, and the same fixture build, 3.4 s alone, took 28.7 s there.
////
//// A family whose tests run in a part with a limit of its own (a row of `part_limits` in
//// `check`) is compared with that part's limit, not the shards' 60 s.

import code_rule/real_time_rule
import code_rule/repository
import code_rule/source
import code_rule/syntax
import glance
import gleam/bit_array
import gleam/int
import gleam/list
import gleam/option.{Some}
import gleam/result
import gleam/string
import tools/owned_test

/// One family of builds, its measured milliseconds, and the part whose tests call it when
/// that part has a limit of its own in `check` ("" for the shards, which keep the runner's).
type Build {
  Build(family: String, milliseconds: Int, part: String)
}

/// Each family with the longest its build took, measured alone on this machine at load
/// under 6 (`gleam test -- FILE` of a file that builds it prints a build over 1000 ms; a
/// family that printed none is 999).
fn builds() -> List(Build) {
  [
    Build(family: "\"character_content_tables\"", milliseconds: 999, part: ""),
    Build(family: "\"client_other_tables\"", milliseconds: 2554, part: ""),
    Build(family: "\"client_tables\"", milliseconds: 6184, part: ""),
    Build(family: "\"coverage_left_out\"", milliseconds: 1700, part: ""),
    Build(
      family: "\"coverage_measured_\" <> engine_name",
      milliseconds: 999,
      part: "",
    ),
    Build(family: "\"creature_ground_path_real\"", milliseconds: 999, part: ""),
    Build(family: "\"equip_sweep_records\"", milliseconds: 999, part: ""),
    Build(family: "\"equip_sweep_requirement\"", milliseconds: 999, part: ""),
    Build(family: "\"equip_sweep_slot\"", milliseconds: 999, part: ""),
    Build(family: "\"fixture_table_\" <> table", milliseconds: 999, part: ""),
    Build(family: "\"fixture_tables\"", milliseconds: 4276, part: ""),
    Build(family: "\"fixture_tables_reach\"", milliseconds: 999, part: ""),
    Build(
      family: "\"item_sweep_run\"",
      milliseconds: 56_309,
      part: "item-sweep",
    ),
    Build(family: "\"join_support_start\"", milliseconds: 999, part: ""),
    Build(family: "\"parsed:\" <> file.path", milliseconds: 999, part: ""),
    Build(family: "\"prerequisite_refusals\"", milliseconds: 999, part: ""),
    Build(family: "\"quest_plan_scripts\"", milliseconds: 9376, part: ""),
    Build(family: "\"retail_giver_real\"", milliseconds: 999, part: ""),
    Build(family: "\"shipment\"", milliseconds: 999, part: ""),
    Build(family: "\"source_tree\"", milliseconds: 1135, part: ""),
    Build(
      family: "\"spawn_support_key_without_spawns\"",
      milliseconds: 999,
      part: "",
    ),
    Build(family: "\"spawn_support_loaded_beast\"", milliseconds: 999, part: ""),
    Build(
      family: "\"spell_sweep_run_\" <> int.to_string(faction_id)",
      milliseconds: 999,
      part: "",
    ),
    Build(family: "\"spell_tables_fixture_areas\"", milliseconds: 999, part: ""),
    Build(
      family: "\"spell_tables_fixture_plans\"",
      milliseconds: 4289,
      part: "",
    ),
    Build(
      family: "\"spell_tables_plans_with_server_proxies\"",
      milliseconds: 999,
      part: "",
    ),
    Build(
      family: "\"spell_tables_server_proxies\"",
      milliseconds: 999,
      part: "",
    ),
    Build(family: "\"vendor_sweep_expectations\"", milliseconds: 999, part: ""),
    Build(family: "\"vendor_sweep_stored_rows\"", milliseconds: 999, part: ""),
    Build(family: "\"world_content\"", milliseconds: 999, part: ""),
    Build(family: "\"world_content_selection\"", milliseconds: 999, part: ""),
    Build(family: "\"world_content_stored_rows\"", milliseconds: 999, part: ""),
    Build(family: "key", milliseconds: 999, part: ""),
  ]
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
  let part_limits = real_time_rule.part_limits(check_text: source.read("check"))
  list.each(rows, fn(row) {
    let limit = case row.part {
      "" -> owned_test.runner_limit_ms
      part -> {
        let assert Ok(#(_, limit)) =
          list.find(part_limits, fn(entry) { entry.0 == part })
          as {
            row.family
            <> " names the part "
            <> part
            <> ", which has no row in check's part_limits"
          }
        limit
      }
    }
    assert row.milliseconds * 2 < limit
      as {
        row.family
        <> " took "
        <> int.to_string(row.milliseconds)
        <> " ms alone, which is not under half the "
        <> int.to_string(limit)
        <> " ms limit of "
        <> case row.part {
          "" -> "the runner"
          part -> "the part " <> part
        }
      }
  })
}
