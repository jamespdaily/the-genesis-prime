//// What no client row gives of a dungeon's public event.

import genesis_prime/data/table/id.{
  type Creature2Id, type PublicEventId, type PublicEventObjectiveId,
}

/// One step of the event.
pub type Step {
  /// Its row counts the kills of its TargetGroup.
  Counted(objective: PublicEventObjectiveId)
  /// The death of one of these creatures completes it.
  Named(objective: PublicEventObjectiveId, creatures: List(Creature2Id))
}

/// An objective that succeeds when the event ends in less than `within_ms`.
pub type TimerBonus {
  TimerBonus(objective: PublicEventObjectiveId, within_ms: Int)
}

/// The points at which the client's window shows each medal.
pub type Medals {
  Medals(bronze: Int, silver: Int, gold: Int)
}

/// One dungeon's event.
pub type DungeonEvent {
  DungeonEvent(
    event_id: PublicEventId,
    /// In order: each opens when every one before it has succeeded.
    steps: List(Step),
    timer: TimerBonus,
    medals: Medals,
    /// The rows that are not run.
    unrun: List(PublicEventObjectiveId),
  )
}

/// The events of the dungeons the server runs.
pub fn all() -> List(DungeonEvent) {
  []
}

/// The record of the event.
pub fn of_event(event_id: PublicEventId) -> Result(DungeonEvent, Nil) {
  case all() {
    [] -> Error(Nil)
    [record, ..] ->
      case record.event_id == event_id {
        True -> Ok(record)
        False -> Error(Nil)
      }
  }
}
