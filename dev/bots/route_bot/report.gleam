//// What a route run prints, gathered from the frames the bot heard and the notes the route
//// made.

import bots/quest_plan
import bots/route_bot
import bots/tutorial_bot
import genesis_prime/data/table/loader/store as table_store
import genesis_prime/platform/socket/frame.{type Frame}
import gleam/option.{type Option, None}

pub type Tag {
  Bot
  Server
  NotSettled
}

/// Something the bot did that a player could not.
pub type StandIn {
  Walked(from_zone: Int, to_zone: Int, metres: Float)
  Granted(credits: Int)
  TypedLevel(level: Int)
  MarkedDone(quests: List(Int))
  Geared(items: Int)
  Placed(zone: Int)
}

/// What stopped the run.
pub type Ending {
  RuleStopped(reason: route_bot.Reason)
  BotStopped(stop: tutorial_bot.Stop)
  Stuck(words: String)
  Overdue(limit_ms: Int)
  ServerFailed(words: String)
  BotCrashed(words: String)
}

/// What the run tells the collector, in order.
pub type Note {
  Heard(frames: List(Frame), aside: List(quest_plan.Aside))
  Stood(stand_in: StandIn)
  LegEnded(
    zone: Int,
    moved_on: Bool,
    refusals: Result(quest_plan.Refusals, quest_plan.Reason),
    aside: List(quest_plan.Aside),
  )
}

pub type Gathered {
  Gathered(notes: List(Note))
}

/// Experience of one source kind (0x1ac) gained at one level.
pub type Earned {
  Earned(level: Int, kind: Int, experience: Int)
}

/// A quest set aside, with its own experience and that of the quests behind it.
pub type SetAside {
  SetAside(quest_id: Int, tag: Tag, words: String, own: Int, behind: Int)
}

/// The quests never offered for one reason, with their experience.
pub type NeverOffered {
  NeverOffered(reason: String, quests: List(Int), experience: Int)
}

pub fn new() -> Gathered {
  Gathered(notes: [])
}

pub fn noted(gathered gathered: Gathered, note _note: Note) -> Gathered {
  gathered
}

/// The level held when the first stand-in was used (the level reached when none was), none
/// for a run that began with a typed level.
pub fn headline(gathered _gathered: Gathered) -> Option(Int) {
  None
}

pub fn reached(gathered _gathered: Gathered) -> Int {
  0
}

pub fn experience(gathered _gathered: Gathered) -> List(Earned) {
  []
}

/// The share of the level's experience that came from kills, in whole percent.
pub fn kill_share(gathered _gathered: Gathered, level _level: Int) -> Int {
  0
}

pub fn set_aside(
  tables _tables: table_store.Tables,
  aside _aside: List(quest_plan.Aside),
) -> List(SetAside) {
  []
}

pub fn never_offered(
  tables _tables: table_store.Tables,
  refusals _refusals: quest_plan.Refusals,
  aside _aside: List(quest_plan.Aside),
  moved_on _moved_on: Bool,
) -> List(NeverOffered) {
  []
}

/// Whose fault a stop is, none for a stop that is the route's end.
pub fn tag(ending _ending: Ending) -> Option(Tag) {
  None
}

/// Runs `work` in a worker of its own, which tells what it does, and gives what was told and
/// how the run ended: the work's own ending, or that of a crash or of the wall limit.
pub fn collected(
  limit_ms limit_ms: Int,
  work _work: fn(fn(Note) -> Nil) -> Ending,
) -> #(Gathered, Ending) {
  #(new(), Overdue(limit_ms:))
}

/// The report in words.
pub fn render(
  tables _tables: table_store.Tables,
  gathered _gathered: Gathered,
  ending _ending: Ending,
) -> String {
  ""
}
