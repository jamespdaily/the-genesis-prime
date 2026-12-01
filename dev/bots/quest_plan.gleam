//// The tutorial bot's next action, decided from the client's tables and a log of what
//// the server told. (Stub: the planner is not written yet.)

import genesis_prime/data/table/loader/store as table_store
import genesis_prime/data/world/start_place.{type Place}
import genesis_prime/platform/socket/frame.{type Frame}
import genesis_prime/shared/creature/creature_kind
import genesis_prime/unit/movement/projector
import gleam/option.{type Option, None}

/// What the planner reads besides the log: the client's tables, the projectors' landings
/// and the creature kinds the server chose.
pub type Sources {
  Sources(
    tables: table_store.Tables,
    landings: projector.Landings,
    kinds: creature_kind.Kinds,
  )
}

/// The state of a quest in the log (0x35C).
pub type QuestState {
  Accepted
  Achieved
  Completed
  OtherState(state: Int)
}

/// What the bot has heard of its quests.
pub opaque type Log {
  Log
}

/// What the bot waits for.
pub type Awaiting {
  Grant
  StateOf(quest_id: Int)
}

/// Why the plan ends in a stop.
pub type Reason {
  NoGiver(quest_id: Int)
  UnhandledObjective(quest_id: Int, slot: Int, type_number: Int)
  UnknownQuest(quest_id: Int)
  NoTerminal(quest_id: Int)
  NoNextQuest
}

/// One unit of work.
pub type Action {
  Accept(quest_id: Int, givers: List(Int), mention: Bool)
  Visit(quest_id: Int, slot: Int, place: Place)
  Talk(quest_id: Int, slot: Int, creatures: List(Int))
  UseUnit(quest_id: Int, slot: Int, creature: Int)
  Press(quest_id: Int, slot: Int, creature: Int, cast_ms: Int)
  Project(quest_id: Int, slot: Int, creature: Int, place: Place, cast_ms: Int)
  Slay(quest_id: Int, slot: Int, creatures: List(Int))
  DestroyTurret(
    quest_id: Int,
    slot: Int,
    creature: Int,
    kind: creature_kind.Kind,
  )
  Depart(quest_id: Int, slot: Int, terminal: Int, window_base: Int)
  TurnIn(quest_id: Int, receivers: List(Int))
  AwaitUpdate(awaiting: Awaiting)
  Finished
  Stop(reason: Reason)
}

/// How an action went.
pub type Judgement {
  Brought
  ReadAgain
  Exhausted
}

/// The further reads an action that brought no relevant change is given.
pub const awaiting_reads = 3

/// The log of a bot that has heard nothing.
pub fn new() -> Log {
  Log
}

/// The log after these frames.
pub fn hear(log log: Log, frames _frames: List(Frame)) -> Log {
  log
}

/// The log after the bot sent the action.
pub fn sent(log log: Log, action _action: Action) -> Log {
  log
}

/// The quests of the log in the order they were told.
pub fn quest_ids(log _log: Log) -> List(Int) {
  []
}

/// The state of the quest in the log.
pub fn state_of(log _log: Log, quest_id _quest_id: Int) -> Option(QuestState) {
  None
}

/// The stored progress of a quest's slot, 0 when none was told.
pub fn progress_of(
  log _log: Log,
  quest_id _quest_id: Int,
  slot _slot: Int,
) -> Int {
  0
}

/// Whether the arrival of the departure was heard.
pub fn departed(log _log: Log) -> Bool {
  False
}

/// The next action.
pub fn next(sources _sources: Sources, log _log: Log) -> Action {
  Stop(NoNextQuest)
}

/// Whether the action brought the change it was for.
pub fn judge(
  action _action: Action,
  before _before: Log,
  after _after: Log,
) -> Judgement {
  ReadAgain
}
