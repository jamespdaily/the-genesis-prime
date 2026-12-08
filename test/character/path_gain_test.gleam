//// The experience a development command adds to a character's active path
//// (`genesis_prime/character/path_gain`, and its rule `character_rule` `path_gain_chosen`).
//// Expected values come from these places.
//// - `opcode.0x1aa` (handler `0x14056e610`): the message carries the new total of the current
////   path in one 32-bit value, not a gain; the client derives the level from it, so the server
////   sends none.
//// - `opcode.0x6bc` and `PlayerPathLib.PlayerPathType`: the four totals are in path order,
////   0 Soldier, 1 Settler, 2 Scientist, 3 Explorer.
//// - `PathLevel.pathXP`: the level of a total is the last PathLevel row of the path whose
////   pathXP is at most the total, never above 30. The table has 4 paths x 30 rows on one
////   curve: level 1 at 0, 2 at 30, 3 at 120, 4 at 270, 30 at 49,470; the level 30 rows are
////   ids 35, 65, 95 and 125.
//// - Migration 0076's named checks hold a total between 0 and 2^31-1, and the handler does its
////   arithmetic on ints, so the rule caps the total at 2,147,483,647.
//// - Two rules are the server's own marked guesses, as the retail rule is not in the client:
////   a gain at path level 30 adds nothing, and a gain that starts below level 30 and ends
////   above it is added whole.
//// - The lines the player reads are the design's choice (a System line, ChatChannel row 2), as
////   the other development commands' are.

import genesis_prime/character/character.{type State, State}
import genesis_prime/character/character_rule.{type Out, type Rules, ToLink}
import genesis_prime/character/message as character_message
import genesis_prime/character/path_gain.{
  AddedNothing, AmountIsNotPositive, PathIsAtItsHighestLevel,
  PathIsNotOneOfTheFour,
}
import genesis_prime/data/message/path_experience as path_experience_message
import genesis_prime/data/table/loader/store as table_store
import genesis_prime/data/table/path_level
import genesis_prime/link/message as link_message
import genesis_prime/platform/socket/frame.{type Frame}
import genesis_prime/platform/store/store.{type PathExperience, PathExperience}
import gleam/int
import gleam/list
import gleam/string
import support/character_rule_driver_support as driver
import support/character_tables
import support/fixture_tables
import tools/owned_test

/// 0x1aa, the new total of the current path.
const frame_0x1aa = 0x01AA

/// 0x1c8, the player's System line.
const frame_0x1c8 = 0x01C8

/// The most the column holds, a 32-bit signed integer's largest value.
const largest = 2_147_483_647

/// Four totals that differ from each other, each below the 49,470 of level 30, so a gain that
/// swaps two of them or gives one to each is seen and each path takes a gain.
const partway =
  PathExperience(
    soldier: 1111,
    settler: 2222,
    scientist: 33_333,
    explorer: 44_444,
  )

pub fn a_gain_is_added_to_the_active_path_alone_test() -> Nil {
  use <- owned_test.run(60_000)
  let tables = character_tables.shared()
  list.each(
    [
      #(0, PathExperience(..partway, soldier: 1381), 1381, "Soldier"),
      #(1, PathExperience(..partway, settler: 2492), 2492, "Settler"),
      #(2, PathExperience(..partway, scientist: 33_603), 33_603, "Scientist"),
      #(3, PathExperience(..partway, explorer: 44_714), 44_714, "Explorer"),
    ],
    fn(row) {
      let #(path, expected, total, name) = row
      assert path_gain.add(tables:, path:, held: partway, amount: 270)
        == path_gain.Added(path_experience: expected, total:)
        as {
          name
          <> ": a gain of 270 raises that path's total alone, and the new total is the raised one"
        }
    },
  )
}

pub fn the_path_level_of_a_total_is_the_last_row_it_reaches_test() -> Nil {
  use <- owned_test.run(60_000)
  let tables = character_tables.shared()
  assert list.length(path_level.all(tables)) == 120
    as "PathLevel.pathXP: 4 paths x 30 rows"
  list.each([0, 1, 2, 3], fn(path) {
    list.each(
      [
        #(0, 1, "level 1 starts at 0"),
        #(29, 1, "one short of level 2"),
        #(30, 2, "level 2 starts at 30"),
        #(119, 2, "one short of level 3"),
        #(120, 3, "level 3 starts at 120"),
        #(49_469, 29, "one short of level 30"),
        #(49_470, 30, "level 30 starts at 49,470"),
        #(1_000_000, 30, "no level above 30"),
      ],
      fn(row) {
        let #(total, level, why) = row
        assert path_gain.level_of(tables:, path:, total:) == level
          as { "path " <> int.to_string(path) <> ": " <> why }
      },
    )
  })
}

/// A medic in the world holding `held` on `path`, and its rules.
fn holding(held held: PathExperience, path path: Int) -> #(State, Rules) {
  let #(player, rules) = driver.a_medic_at(level: 3)
  let state = player.character
  #(
    State(
      ..state,
      loaded: store.Character(..state.loaded, path:),
      path_experience: held,
    ),
    rules,
  )
}

/// The totals the 0x1aa frames among the outs hold, in order.
fn totals_sent(outs outs: List(Out)) -> List(Int) {
  list.filter_map(frames_of(outs:), fn(frame) {
    case frame.message_id == frame_0x1aa {
      False -> Error(Nil)
      True -> {
        let assert Ok(message) = path_experience_message.decode(frame.body)
          as "the 0x1aa the rule writes is one the codec reads"
        Ok(message.total)
      }
    }
  })
}

fn frames_of(outs outs: List(Out)) -> List(Frame) {
  list.flat_map(outs, fn(out) {
    case out {
      ToLink(link_message.Frames(frames:)) -> frames
      _ -> []
    }
  })
}

pub fn a_gain_that_adds_nothing_sends_no_0x1aa_and_says_so_test() -> Nil {
  use <- owned_test.run(60_000)
  let tables = character_tables.shared()
  list.each(
    [
      #(
        0,
        PathExperience(..partway, soldier: 49_470),
        270,
        PathIsAtItsHighestLevel,
        "!pathxp adds nothing: the path is at its highest level, 30",
        "held 49,470 is level 30 (PathLevel row 35): the client's cap on the level, and the surplus rule is a marked server guess",
      ),
      #(
        1,
        PathExperience(..partway, settler: 60_000),
        270,
        PathIsAtItsHighestLevel,
        "!pathxp adds nothing: the path is at its highest level, 30",
        "held 60,000 is above level 30",
      ),
      #(
        2,
        PathExperience(..partway, scientist: largest),
        1,
        PathIsAtItsHighestLevel,
        "!pathxp adds nothing: the path is at its highest level, 30",
        "a total at the cap is above level 30",
      ),
      #(
        3,
        PathExperience(..partway, explorer: 500),
        0,
        AmountIsNotPositive,
        "!pathxp adds nothing: the amount is 0",
        "a gain of 0 at level 5: the client's FloatText add-on has no zero guard on a path gain, so a 0x1aa would show +0",
      ),
      #(
        4,
        partway,
        270,
        PathIsNotOneOfTheFour,
        "!pathxp adds nothing: the character's path, 4, is none of the client's four",
        "a path number the client does not know has no total to add to",
      ),
    ],
    fn(row) {
      let #(path, held, amount, reason, line, why) = row
      assert path_gain.add(tables:, path:, held:, amount:)
        == AddedNothing(reason:)
        as why
      let #(state, rules) = holding(held:, path:)
      let #(after, outs) =
        driver.steps(state:, rules:, messages: [
          character_message.PathExperienceAdd(amount:),
        ])
      assert after == state as { "the state is unchanged: " <> why }
      assert totals_sent(outs:) == [] as { "no 0x1aa: " <> why }
      assert driver.written_ids(outs) == [frame_0x1c8]
        as { "one System line and nothing else: " <> why }
      assert driver.system_lines(outs) == [line] as why
    },
  )
}

pub fn a_gain_that_crosses_level_30_is_added_whole_test() -> Nil {
  use <- owned_test.run(60_000)
  let tables = character_tables.shared()
  let held = PathExperience(..partway, soldier: 49_460)
  assert path_gain.add(tables:, path: 0, held:, amount: 100)
    == path_gain.Added(
      path_experience: PathExperience(..partway, soldier: 49_560),
      total: 49_560,
    )
    as "49,460 is level 29 and 100 more is added whole, not stopped at 49,470: a marked server guess, as the client shows the same level at any total from 49,470 up and a stop there would make the cap unreachable"
  assert path_gain.level_of(tables:, path: 0, total: 49_560) == 30
    as "the level the client works out for 49,560 is 30"
  let #(state, rules) = holding(held:, path: 0)
  let #(after, outs) =
    driver.steps(state:, rules:, messages: [
      character_message.PathExperienceAdd(amount: 100),
    ])
  assert after.path_experience == PathExperience(..partway, soldier: 49_560)
    as "the rule holds the whole total"
  assert totals_sent(outs:) == [49_560] as "the client is sent it in 0x1aa"
}

pub fn a_total_is_capped_at_the_largest_signed_32_bit_integer_test() -> Nil {
  use <- owned_test.run(60_000)
  let tables = character_tables.shared()
  let assert Ok(huge) = int.parse("1" <> string.repeat("0", times: 30))
  let held = PathExperience(..partway, scientist: 49_000)
  assert path_gain.add(tables:, path: 2, held:, amount: huge)
    == path_gain.Added(
      path_experience: PathExperience(..partway, scientist: largest),
      total: largest,
    )
    as "49,000 plus 10^30 is the column's largest value: the cap is the rule's, as the driver wraps a value past 2^63 on a bigint column"
  let #(state, rules) = holding(held:, path: 2)
  let #(after, outs) =
    driver.steps(state:, rules:, messages: [
      character_message.PathExperienceAdd(amount: huge),
    ])
  assert after.path_experience == PathExperience(..partway, scientist: largest)
    as "the state holds the capped total"
  assert totals_sent(outs:) == [largest]
    as "the 0x1aa body decodes to the capped total: it fits the message's 32 bits"
}

/// The client's rows without the PathLevel rows with these ids, loaded with the path gain's
/// requirements.
fn load_without(
  ids ids: List(Int),
) -> Result(table_store.Tables, table_store.LoadError) {
  let assert Ok(rows) =
    list.try_fold(ids, fixture_tables.rows(), fn(rows, id) {
      fixture_tables.remove(rows:, table: "PathLevel", id:)
    })
    as "the client's table holds each of these rows"
  fixture_tables.edited(
    rows:,
    entries: [path_level.entry()],
    requirements: path_gain.requirements(),
    derivations: [],
  )
}

pub fn the_path_level_table_load_fails_without_a_level_30_row_of_a_path_test() -> Nil {
  use <- owned_test.run(60_000)
  let assert Ok(_) = load_without(ids: [])
    as "the client's table holds the level 30 row of each path"
  list.each([#(0, 35), #(1, 65), #(2, 95), #(3, 125)], fn(row) {
    let #(path, id) = row
    assert load_without(ids: [id])
      == Error(table_store.RowMissing(
        from_table: "the server's path gain",
        column: "PathLevel id of a path's level 30",
        to_table: "PathLevel",
        id:,
      ))
      as {
        "the level 30 row of path "
        <> int.to_string(path)
        <> " is PathLevel row "
        <> int.to_string(id)
        <> ", which the gain's cap reads, so a load without it fails"
      }
  })
}
