//// The runner's limit counts a one-time build. `owned_test.run` stops its deadline
//// while a body is inside `database_support.once`, but the runner's limit (`unitest`'s
//// timeout, `owned_test.runner_limit_ms`) runs the whole time: the test that asks first
//// pays for the build, and a test the runner ends leaves no value, so the next test
//// builds again. Each family of builds below is the first argument of a call of
//// `database_support.once` as the call writes it, with what is known of its time:
//// `Measured` is the longest the build took when measured alone on a machine under load
//// 6, in milliseconds (a build under 1000 ms prints no time, so it has no row of its
//// own); `Ahead` is a build that `genesis_prime_test` makes before the runner starts,
//// so it is under no test's limit; `Open` is a build no run has measured, and nothing
//// here holds it to a limit. A measured build must take under half the limit: on CI the
//// builds share the processors with the tests of the run, and the same fixture build,
//// 3.4 s alone, took 28.7 s there.

import code_rule/repository
import code_rule/syntax
import genesis_prime_test
import glance
import gleam/bit_array
import gleam/int
import gleam/list
import gleam/option.{Some}
import gleam/result
import gleam/string
import tools/owned_test

/// What is known of a family's build time.
type Measure {
  Measured(milliseconds: Int)
  Ahead(tag: String)
  Open
}

/// One family of builds and what is known of its time.
type Build {
  Build(family: String, measure: Measure)
}

/// Each family with its measure (`gleam test -- FILE` of a file that builds it prints a
/// build over 1000 ms).
fn builds() -> List(Build) {
  [
    Build(family: "\"built_dungeons_key\"", measure: Open),
    Build(family: "\"character_content_tables\"", measure: Open),
    Build(family: "\"client_other_tables\"", measure: Measured(2554)),
    Build(family: "\"client_tables\"", measure: Measured(6184)),
    Build(family: "\"committed_schema\"", measure: Open),
    Build(family: "\"coverage_left_out\"", measure: Measured(1700)),
    Build(family: "\"coverage_measured_\" <> engine_name", measure: Open),
    Build(family: "\"creature_ground_path_real\"", measure: Open),
    Build(family: "\"equip_sweep_records\"", measure: Open),
    Build(family: "\"equip_sweep_requirement\"", measure: Open),
    Build(family: "\"equip_sweep_slot\"", measure: Open),
    Build(family: "\"fixture_roots\"", measure: Open),
    Build(family: "\"fixture_table_\" <> table", measure: Open),
    Build(family: "\"fixture_tables\"", measure: Measured(4276)),
    Build(family: "\"fixture_tables_changed_\" <> name", measure: Open),
    Build(family: "\"fixture_tables_reach\"", measure: Open),
    Build(family: "\"fixture_topics\"", measure: Open),
    Build(family: "\"flank_points_stored\"", measure: Open),
    Build(family: "flight_paths_key(without:)", measure: Open),
    Build(family: "\"item_sweep_run\"", measure: Ahead(tag: "item_sweep")),
    Build(family: "\"join_support_start\"", measure: Open),
    // The whole world database imported with no place's rows deleted, and the two selections
    // over its rows (the second's time holds its wait for the client tables).
    Build(family: "\"low_level_pads_database\"", measure: Measured(14_813)),
    Build(family: "\"low_level_pads_measured\"", measure: Measured(28_294)),
    Build(family: "\"message_codec_test.committed\"", measure: Open),
    Build(family: "\"message_codec_test.generated\"", measure: Open),
    // `spell_tables.selected_proxies`: the server's Proxies of the seed row (35 ms), and
    // with Ricochet's row (13 ms).
    Build(family: "name", measure: Measured(35)),
    Build(family: "\"planted_codec_test.run\"", measure: Measured(1037)),
    Build(family: "\"prerequisite_refusals\"", measure: Open),
    // On a busy machine; its time holds the waits for the shared database and the fixture
    // tables.
    Build(family: "\"quest_plan_exits\"", measure: Measured(11_413)),
    Build(family: "\"quest_plan_goal_places\"", measure: Open),
    Build(family: "\"quest_plan_pads\"", measure: Measured(1148)),
    Build(family: "\"quest_plan_scripts\"", measure: Measured(9376)),
    Build(
      family: "\"quest_walk_fixture_run\"",
      measure: Ahead(tag: "quest_walk"),
    ),
    Build(family: "\"retail_giver_real\"", measure: Open),
    Build(family: "\"retail_giver_real_written\"", measure: Open),
    Build(family: "\"shipment\"", measure: Open),
    Build(family: "\"soldier_event_content\"", measure: Open),
    Build(family: "\"source_tree\"", measure: Measured(1135)),
    Build(family: "\"spawn_support_key_without_spawns\"", measure: Open),
    Build(family: "\"spawn_support_loaded_beast\"", measure: Open),
    Build(
      family: "\"spell_sweep_run_\" <> int.to_string(faction_id)",
      measure: Open,
    ),
    Build(
      family: "\"spell_sweep_tiered_run_\" <> int.to_string(faction_id)",
      measure: Ahead(tag: "spell_sweep"),
    ),
    Build(family: "\"spell_tables_fixture_areas\"", measure: Open),
    Build(family: "\"spell_tables_fixture_plans\"", measure: Measured(4289)),
    Build(family: "\"spell_tables_plans_with_server_proxies\"", measure: Open),
    Build(family: "\"strike_tables\"", measure: Open),
    Build(
      family: "\"test_shard_heavy_placement_\" <> int.to_string(count)",
      measure: Open,
    ),
    Build(family: "\"vendor_sweep_expectations\"", measure: Open),
    Build(family: "\"vendor_sweep_stored_rows\"", measure: Open),
    Build(family: "\"world_content\"", measure: Ahead(tag: "world_data")),
    Build(
      family: "\"world_content_selection\"",
      measure: Ahead(tag: "world_data"),
    ),
    Build(
      family: "\"world_content_stored_rows\"",
      measure: Ahead(tag: "world_data"),
    ),
    Build(
      family: "\"world_content_vendor_creatures\"",
      measure: Ahead(tag: "world_data"),
    ),
    // Its time holds the waits for the shared database and the client tables.
    Build(family: "\"zone_places_test.read\"", measure: Measured(14_371)),
    Build(family: "key", measure: Open),
    Build(family: "kind <> \":\" <> file.path", measure: Open),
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
  list.each(rows, fn(row) {
    case row.measure {
      Measured(milliseconds: milliseconds) -> {
        assert milliseconds * 2 < owned_test.runner_limit_ms
          as {
            row.family
            <> " took "
            <> int.to_string(milliseconds)
            <> " ms alone, which is not under half the "
            <> int.to_string(owned_test.runner_limit_ms)
            <> " ms limit of the runner"
          }
        Nil
      }
      Ahead(tag: tag) -> {
        assert genesis_prime_test.ahead_phases(["--tag", tag]) == [tag]
          as {
            row.family
            <> " is built ahead of a run of the tag "
            <> tag
            <> ", which genesis_prime_test does not do"
          }
        Nil
      }
      Open -> Nil
    }
  })
}
