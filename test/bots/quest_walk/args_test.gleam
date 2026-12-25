//// The arguments of the whole-world quest walk: `--all`, or `--quest ID` once for each quest to
//// walk; an argument the walk cannot act on is refused with its reason before any server starts.

import bots/quest_walk.{
  All, BadQuestId, BothAllAndQuest, MissingValue, NoQuests, NotInTables, Only,
  Request, UnknownArgument,
}
import bots/quest_walk/expect.{type Expectation, Unwalkable}
import gleam/string
import tools/owned_test

fn left_out(quest_id quest_id: Int) -> Expectation {
  Unwalkable(quest_id:, reason: expect.Contract)
}

/// No argument, a quest id that is no whole number above 0, `--all` beside `--quest`, an
/// argument that is neither, a `--quest` with no id after it, and a quest the tables lack are
/// each refused with their own failure and words; `--all` and repeated `--quest` are read.
pub fn walk_tool_arguments_refused_test() -> Nil {
  use <- owned_test.run(10_000)
  assert quest_walk.parse(arguments: []) == Error(NoQuests)
    as "no argument names no quest"
  assert quest_walk.parse(arguments: ["--quest", "abc"])
    == Error(BadQuestId(text: "abc"))
    as "an id that is not a number is refused"
  assert quest_walk.parse(arguments: ["--quest", "0"])
    == Error(BadQuestId(text: "0"))
    as "0 is no Quest2 id"
  assert quest_walk.parse(arguments: ["--quest", "-5"])
    == Error(BadQuestId(text: "-5"))
    as "a negative id is refused"
  assert quest_walk.parse(arguments: ["--all", "--quest", "3486"])
    == Error(BothAllAndQuest)
    as "--all and --quest together are refused"
  assert quest_walk.parse(arguments: ["--quest", "3486", "--all"])
    == Error(BothAllAndQuest)
    as "the order does not matter"
  assert quest_walk.parse(arguments: ["--everything"])
    == Error(UnknownArgument(text: "--everything"))
    as "an unknown argument is refused"
  assert quest_walk.parse(arguments: ["--quest"])
    == Error(MissingValue(flag: "--quest"))
    as "--quest needs an id"
  assert quest_walk.parse(arguments: ["--all"]) == Ok(Request(quests: All))
  assert quest_walk.parse(arguments: ["--quest", "3797", "--quest", "3486"])
    == Ok(Request(quests: Only(ids: [3797, 3486])))
    as "each --quest adds a quest, in the order given"
  let held = [left_out(quest_id: 3486), left_out(quest_id: 3797)]
  assert quest_walk.chosen(
      request: Request(quests: Only(ids: [3797, 9999])),
      from: held,
    )
    == Error(NotInTables(quest_id: 9999))
    as "a quest with no row is refused, naming it"
  assert quest_walk.chosen(
      request: Request(quests: Only(ids: [3797])),
      from: held,
    )
    == Ok([left_out(quest_id: 3797)])
    as "a named quest is the only one walked"
  assert quest_walk.chosen(request: Request(quests: All), from: held)
    == Ok(held)
    as "--all walks every quest"
  assert string.contains(
    quest_walk.describe_failure(failure: NotInTables(quest_id: 9999)),
    "9999",
  )
    as "the words name the quest"
  assert string.contains(
    quest_walk.describe_failure(failure: BadQuestId(text: "abc")),
    "abc",
  )
    as "the words name the argument"
}
