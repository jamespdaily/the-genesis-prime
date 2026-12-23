//// The quest walker: it takes each quest the client's tables let a player start, prepares a
//// character for it, talks, accepts, works the objectives and turns it in, and lists where
//// the server and the tables disagree, one line for each quest.
////
//// ```
//// Quest2 row ─ expect ─▶ Walkable(plan) ─ prepare ─▶ seat.play ─▶ frames ─▶ Line ─▶ gate ◀─ baseline
////                        Unwalkable(reason) ───────────────────────────────▶ Line
//// ```
////
//// The walk runs on a server the caller starts (a seat is the way to one character of it). Two
//// callers start one: the check part walks the fixture world's server and holds the lines to
//// the committed baseline (`test/root/quest_walk_part_test`), and `tools/quest_walk_world`
//// (in the test directory, where the in-process server and its driven clock are) walks a server
//// over a whole world database and prints a line as each quest ends. A line is one of: `completed`, `achieved` and `accepted` (how far the quest got),
//// `refused` (the server gave no quest state for an accept the client's checks pass, so the
//// disagreement is the line), `stopped` (the walk could not go on, with the stop's words) and
//// `unwalkable` (the tables give no player the walker can make, with the reason).
////
//// The arguments of the whole-world run are `--all`, or `--quest ID` once for each quest
//// (`parse`, `chosen`); the quests the walker leaves out are listed by `gaps`.

import bots/game_client.{type Game}
import bots/quest_plan
import bots/quest_walk/expect.{type Expectation, type Plan, Unwalkable, Walkable}
import bots/quest_walk/gate.{type Line, Line}
import bots/tutorial_bot
import exception.{type Exception}
import genesis_prime/data/gap
import gleam/dynamic/decode
import gleam/erlang/atom
import gleam/int
import gleam/io
import gleam/list
import gleam/option.{None, Some}
import gleam/result
import gleam/string

/// What the arguments ask for.
pub type Request {
  Request(quests: Quests)
}

/// The quests the walk covers.
pub type Quests {
  All
  Only(ids: List(Int))
}

/// Why the arguments are refused.
pub type Failure {
  /// Neither `--all` nor a `--quest` was given.
  NoQuests
  /// The value of `--quest` is not a Quest2 id (a whole number above 0).
  BadQuestId(text: String)
  /// `--all` and `--quest` together: a walk is of every quest or of the named ones.
  BothAllAndQuest
  /// An argument that is none of `--all` and `--quest`.
  UnknownArgument(text: String)
  /// `--quest` is the last argument, with no id after it.
  MissingValue(flag: String)
  /// A named quest has no Quest2 row.
  NotInTables(quest_id: Int)
}

/// The request the arguments make.
pub fn parse(arguments arguments: List(String)) -> Result(Request, Failure) {
  use found <- result.try(read(arguments:, all: False, ids: []))
  case found {
    #(True, [_, ..]) -> Error(BothAllAndQuest)
    #(True, []) -> Ok(Request(quests: All))
    #(False, []) -> Error(NoQuests)
    #(False, ids) -> Ok(Request(quests: Only(ids: list.reverse(ids))))
  }
}

fn read(
  arguments arguments: List(String),
  all all: Bool,
  ids ids: List(Int),
) -> Result(#(Bool, List(Int)), Failure) {
  case arguments {
    [] -> Ok(#(all, ids))
    ["--all", ..rest] -> read(arguments: rest, all: True, ids:)
    ["--quest"] -> Error(MissingValue(flag: "--quest"))
    ["--quest", text, ..rest] ->
      case int.parse(text) {
        Ok(id) if id > 0 -> read(arguments: rest, all:, ids: [id, ..ids])
        _ -> Error(BadQuestId(text:))
      }
    [other, ..] -> Error(UnknownArgument(text: other))
  }
}

/// The words for a refusal of the arguments.
pub fn describe_failure(failure failure: Failure) -> String {
  case failure {
    NoQuests -> "give --all or one --quest ID for each quest to walk"
    BadQuestId(text:) ->
      "--quest takes a Quest2 id, a whole number above 0, not " <> text
    BothAllAndQuest -> "give --all or --quest, not both"
    UnknownArgument(text:) ->
      "the argument " <> text <> " is neither --all nor --quest"
    MissingValue(flag:) -> flag <> " takes a Quest2 id after it"
    NotInTables(quest_id:) ->
      "quest " <> int.to_string(quest_id) <> " has no Quest2 row"
  }
}

/// The expectations the request covers, in the table's order, or the first named quest with
/// no row.
pub fn chosen(
  request request: Request,
  from expectations: List(Expectation),
) -> Result(List(Expectation), Failure) {
  case request.quests {
    All -> Ok(expectations)
    Only(ids:) ->
      case
        list.find(ids, fn(id) {
          !list.any(expectations, fn(held) { quest_of(held) == id })
        })
      {
        Ok(missing) -> Error(NotInTables(quest_id: missing))
        Error(Nil) ->
          Ok(
            list.filter(expectations, fn(held) {
              list.contains(ids, quest_of(held))
            }),
          )
      }
  }
}

fn quest_of(expectation expectation: Expectation) -> Int {
  case expectation {
    Walkable(plan:) -> plan.quest_id
    Unwalkable(quest_id:, ..) -> quest_id
  }
}

/// The way to one character of a server: the walk of a plan on it. `play` makes the
/// character the plan asks of the player, lets the caller's `prepare` act on its connection
/// once it has entered, and plays the quest to the end or the stop (`tutorial_bot.play_quest`).
pub type Seat {
  Seat(
    play: fn(Plan, fn(Game) -> Nil) ->
      Result(tutorial_bot.Played, tutorial_bot.Stuck),
  )
}

/// What the player is made of for a plan, by what the connection sends: the chat commands the
/// plan needs, in order.
pub type Prepare =
  fn(Game, Plan) -> Nil

/// The chat commands that make a player the plan's client checks pass beyond what the
/// character is made with (its level, class, path, race and faction): each quest it asks
/// completed (`!quest ID done`) and the item it asks held (`!item ID`).
pub fn commands(plan plan: Plan) -> List(String) {
  list.append(
    list.map(plan.completed, fn(quest_id) {
      "!quest " <> int.to_string(quest_id) <> " done"
    }),
    case plan.item {
      0 -> []
      item -> ["!item " <> int.to_string(item)]
    },
  )
}

/// The preparation by the development chat commands of `commands`, each a line of its own.
pub fn by_chat(game game: Game, plan plan: Plan) -> Nil {
  list.index_map(commands(plan:), fn(text, at) {
    game_client.say(game:, text:, chat_message_id: at + 1)
  })
  Nil
}

/// The line of one expectation: the walk of a walkable quest, or the reason a quest is left
/// unwalked.
pub fn line_of(
  seat seat: Seat,
  expectation expectation: Expectation,
  prepare prepare: Prepare,
) -> Line {
  case expectation {
    Walkable(plan:) -> walk(seat:, plan:, prepare:)
    Unwalkable(quest_id:, reason:) ->
      Line(quest_id:, word: "unwalkable", detail: expect.describe(reason:))
  }
}

/// The walk of one quest: its line.
pub fn walk(
  seat seat: Seat,
  plan plan: Plan,
  prepare prepare: Prepare,
) -> Line {
  let quest_id = plan.quest_id
  let stopped = fn(detail) { Line(quest_id:, word: "stopped", detail:) }
  case
    exception.rescue(fn() { seat.play(plan, fn(game) { prepare(game, plan) }) })
  {
    Error(raised) -> {
      let said = raised_message(raised:)
      io.println_error(
        "the failed check of quest "
        <> int.to_string(quest_id)
        <> ": "
        <> one_line(said),
      )
      stopped("the bot's own check failed: " <> check_named(said:))
    }
    Ok(Error(stuck)) ->
      stopped("stuck at " <> stuck.step <> ": " <> one_line(stuck.reason))
    Ok(Ok(played)) -> {
      let log = quest_plan.hear(log: quest_plan.new(), frames: played.frames)
      let aside =
        list.find(played.aside, fn(aside) { aside.quest_id == quest_id })
      let why = case aside {
        Ok(aside) ->
          "set aside"
          <> case aside.slot {
            Some(slot) -> " at slot " <> int.to_string(slot)
            None -> ""
          }
          <> ": "
          <> one_line(aside.reason)
        Error(Nil) ->
          case played.stopped {
            Some(stop) -> one_line(tutorial_bot.describe(stop:))
            None -> "the plan ended"
          }
      }
      case quest_plan.state_of(log:, quest_id:), plan.start {
        Some(quest_plan.Completed), _ ->
          Line(quest_id:, word: "completed", detail: "-")
        Some(quest_plan.Achieved), _ ->
          Line(quest_id:, word: "achieved", detail: why)
        Some(quest_plan.Accepted), _ ->
          Line(quest_id:, word: "accepted", detail: why)
        Some(quest_plan.OtherState(state:)), _ ->
          stopped(
            "the quest stands in state " <> int.to_string(state) <> "; " <> why,
          )
        None, expect.Accepts ->
          case
            string.contains(why, tutorial_bot.gave_no_quest_state(quest_id:))
          {
            True ->
              Line(
                quest_id:,
                word: "refused",
                detail: "the server gave no quest state for an accept the client's checks pass ("
                  <> checks(plan:)
                  <> ")",
              )
            False -> stopped(why)
          }
        None, expect.TurnsInUntaken -> stopped(why)
      }
    }
  }
}

/// What a bot's failed check says; a raise with no message says so.
fn raised_message(raised raised: Exception) -> String {
  case raised {
    exception.Errored(term) ->
      decode.run(
        term,
        decode.field(atom.create("message"), decode.string, decode.success),
      )
      |> result.unwrap(or: "it raised with no message")
    exception.Thrown(_) | exception.Exited(_) -> "it raised with no message"
  }
}

/// The failed check's words up to its first colon, for the line: what follows names the units
/// and casts of that one run, and the line is the same on every run.
fn check_named(said said: String) -> String {
  one_line(case string.split_once(said, ": ") {
    Ok(#(head, _)) -> head
    Error(Nil) -> said
  })
}

/// The client's checks the plan answers, each as its `CanAcceptQuest` code and what it asks.
fn checks(plan plan: Plan) -> String {
  expect.rules(plan:)
  |> list.map(fn(rule) { "check " <> int.to_string(rule.0) <> ": " <> rule.1 })
  |> string.join("; ")
}

fn one_line(text text: String) -> String {
  text
  |> string.replace("\t", " ")
  |> string.replace("\n", " ")
}

/// The lines of the expectations, each walked on the seat in order.
pub fn walk_all(
  seat seat: Seat,
  expectations expectations: List(Expectation),
  prepare prepare: Prepare,
) -> List(Line) {
  list.map(expectations, line_of(seat:, expectation: _, prepare:))
}

/// What the walker leaves out or stops at, for the coverage measure. The counts are the
/// walker's lines of one whole-world run over the world database (5,194 Quest2 rows), but
/// for the fights: those are from a run of 43 of the 423 quests that run had stopped for the
/// walker's own reasons, and quest 10541 from the committed walk
/// (`test/fixture/quest_walk/baseline.tsv`).
pub fn gaps() -> List(gap.Entry) {
  [
    gap.Entry(
      area: "Quest walk",
      missing: "a quest whose row names a Prerequisite row is not walked, because the walker does not read the prerequisite tree: of the 5,194 Quest2 rows, 1,236 name one, and 1,233 of them (the other 3 stop at an earlier reason: a contract, a periodic group or a faction) are left out as unwalkable with the words \"names Prerequisite row N\"; the bot never accepts them",
    ),
    gap.Entry(
      area: "Quest walk",
      missing: "the quest rows the tables give no player a way to start are left out with their reason: no creature gives it 1,245, no giver spawn 851, a periodic group 180, a contract 55, no receiver spawn 49, no creature receives it 26, giver and receiver in different worlds 21, and a standing toward a faction 5 (quest 1866 toward faction 438, quest 3243 toward faction 648, quests 3721, 3724 and 3725 toward faction 609), because the bot holds no standing with a faction",
    ),
    gap.Entry(
      area: "Quest walk",
      missing: "an objective the bot has no action for stops its quest: 239 of the 365 quests that stop stop at an objective of type 17 (66 quests), 25 (63), 11 (33), 5 (24), 22 (13), 24 (8), 15 (7), 8 (5), 10 (5), 35 (4), 36 (3), 28 (2), 18 (2), 33 (2), 16 (1) or 9 (1), the type 33 objective being the one of quests 9097 and 9101, so the walk states nothing for them past the accept",
    ),
    gap.Entry(
      area: "Quest walk",
      missing: "the fight bot learns that a unit is dead from 0x88c alone, so it presses a creature whose 0x262 creates it dead (health 0) as if it lived: the press hits nothing and the quest stops at the bot's own check, as quest 4714 does when quest 4713 has just killed a creature 20905 in the same world; quest 10541 of the committed walk stops at a press on a unit of creature 73465 that hits nothing, though it completes when walked alone, and that cause is open",
    ),
    gap.Entry(
      area: "Quest walk",
      missing: "the fight bot loses fights: its unit dies 3 times on the quest, so the walk states nothing for it past the accept; 2 of the 43 fight quests walked with the followed target, the level's gear and the rests end so (quests 3889 and 3913), and the other 380 of those 423 quests are not walked with them; it fights with its level-1 abilities at every level, and why it loses the two is not measured",
    ),
    gap.Entry(
      area: "Quest walk",
      missing: "a walkable quest is set aside, with its reason, and not played to its turn-in when no unit of its creature stands within sight of the creature's spawn rows (41 quests), when the departure of the quest has no terminal that lands where its receiver is (27), when its objective is held open for an instance run or a match (14), when its turn-in brings no relevant change (2), or when a checklist, a collect or a virtual-item objective has no creature or item source the server gives (36)",
    ),
  ]
}
