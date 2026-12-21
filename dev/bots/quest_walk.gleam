//// The quest walker: it takes each quest the client's tables let a player start, prepares a
//// character for it, talks, accepts, works the objectives and turns it in, and lists where
//// the server and the tables disagree, one line for each quest.
////
//// ```
//// Quest2 row ─ expect ─▶ Walkable(plan) ─ prepare ─▶ seat.play ─▶ frames ─▶ Line ─▶ gate ◀─ baseline
////                        Unwalkable(reason) ───────────────────────────────▶ Line
//// ```
////
//// The walk runs on a server the caller starts (a seat is the way to one character of it), so
//// the same walker serves the fixture world's committed baseline and a run on the whole world
//// database. A line is one of: `completed`, `achieved` and `accepted` (how far the quest got),
//// `refused` (the server gave no quest state for an accept the client's checks pass, so the
//// disagreement is the line), `stopped` (the walk could not go on, with the stop's words) and
//// `unwalkable` (the tables give no player the walker can make, with the reason).
////
//// The arguments of the whole-world run are `--all`, or `--quest ID` once for each quest.

import bots/game_client.{type Game}
import bots/quest_walk/expect.{type Expectation, type Plan}
import bots/quest_walk/gate.{type Line}
import bots/tutorial_bot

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
pub fn parse(arguments _arguments: List(String)) -> Result(Request, Failure) {
  panic as "the walker is not built yet"
}

/// The words for a refusal of the arguments.
pub fn describe_failure(failure _failure: Failure) -> String {
  panic as "the walker is not built yet"
}

/// The expectations the request covers, in the table's order, or the first named quest with
/// no row.
pub fn chosen(
  request _request: Request,
  from _expectations: List(Expectation),
) -> Result(List(Expectation), Failure) {
  panic as "the walker is not built yet"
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
pub fn commands(plan _plan: Plan) -> List(String) {
  panic as "the walker is not built yet"
}

/// The preparation by the development chat commands of `commands`, each a line of its own.
pub fn by_chat(game _game: Game, plan _plan: Plan) -> Nil {
  panic as "the walker is not built yet"
}

/// The line of one expectation: the walk of a walkable quest, or the reason a quest is left
/// unwalked.
pub fn line_of(
  seat _seat: Seat,
  expectation _expectation: Expectation,
  prepare _prepare: Prepare,
) -> Line {
  panic as "the walker is not built yet"
}

/// The walk of one quest: its line.
pub fn walk(
  seat _seat: Seat,
  plan _plan: Plan,
  prepare _prepare: Prepare,
) -> Line {
  panic as "the walker is not built yet"
}

/// The lines of the expectations, each walked on the seat in order.
pub fn walk_all(
  seat _seat: Seat,
  expectations _expectations: List(Expectation),
  prepare _prepare: Prepare,
) -> List(Line) {
  panic as "the walker is not built yet"
}

/// The plans of the walkable expectations.
pub fn walkable(expectations _expectations: List(Expectation)) -> List(Plan) {
  panic as "the walker is not built yet"
}
