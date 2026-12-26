//// What no client row gives of a dungeon's public event: the order of its steps, which
//// creature completes a script step, the time of its timer bonus, the points of its
//// medals and which step opens each door. The map's event rule
//// (genesis_prime/map/public_event) runs a record with the event's own rows.
////
//// - **One record: Kel Voreth's, PublicEvent 161.** Whether its shape fits a second
////   dungeon is not known.
//// - **The order** 445 (the Blood Pit), 444 (Grond), 446 (Drokk), 449 (Trogun) is retail
////   guides' and bezgelor's. No row gives it: none has a parent or a display order. The
////   text of 445 says the Blood Pit is fought through first.
//// - **445**'s row names TargetGroup 3972, a group of races (184 and 278) that holds the
////   three bosses too. The server counts bezgelor's four pit creatures instead (a guess,
////   bezgelor's), since the row's own text says "You must fight your way through the Blood
////   Pit before you can progress": counted by the group, the bosses' deaths would finish it.
//// - **449** is a script objective with no count. Creature2 32531 and 32533 are described
////   "e449 - Forgemaster Trogun - Normal / Veteran", so the death of either completes it.
//// - **3202** reads "within 40 minutes". That the limit itself is too late is a guess;
////   bezgelor still gives the bonus at exactly 40 minutes.
//// - **A row with a count of -1** (1695) never completes, so it is in no list.
//// - **The rows not run** stay out of the tracker, so it shows no goal that cannot be
////   finished: a guess of what a player should see.
//// - **The doors** are stored units (migration 0107), each claiming a prop of the dungeon's
////   area files. Which creature stands at which prop and which step opens it are
////   bezgelor's. 34155, the ring of walls around Drokk and Trogun, stands open.
//// - **The medals' points** are bezgelor's guess. With none, the client shows each medal
////   as reached (DungeonMedals.lua, `nPoints >= nBronze`).

import genesis_prime/data/gap
import genesis_prime/data/table/id.{
  type Creature2Id, type PublicEventId, type PublicEventObjectiveId, Creature2Id,
  PublicEventId, PublicEventObjectiveId,
}
import genesis_prime/data/table/loader/store as table_store
import genesis_prime/data/table/public_event_objective
import gleam/int
import gleam/list
import gleam/result

/// One goal of a step of the event.
pub type Goal {
  /// Its row counts the kills of its TargetGroup.
  Counted(objective: PublicEventObjectiveId)
  /// The deaths of these creatures count for it: it needs as many as its row's count, and
  /// one where the row has none.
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

/// A door of the dungeon that its event opens and shuts: every stored unit of the
/// creature, each of which claims a prop of the dungeon's area files.
pub type Door {
  Door(
    creature: Creature2Id,
    /// The goals of the step whose success opens it, every one of them; none for a door
    /// that stands open from the start.
    opened_by: List(PublicEventObjectiveId),
  )
}

/// One dungeon's event.
pub type DungeonEvent {
  DungeonEvent(
    /// The dungeon, as the gaps name it.
    name: String,
    event_id: PublicEventId,
    /// In order: each step opens when every one before it has succeeded, and all of its
    /// goals open at once.
    steps: List(List(Goal)),
    timer: TimerBonus,
    medals: Medals,
    /// The rows that are not run.
    unrun: List(PublicEventObjectiveId),
    /// A door with no record here is never sent a stand state.
    doors: List(Door),
    /// What this dungeon's event does not do, beside what every record lacks (`gaps`).
    gaps: List(String),
  )
}

const kel_voreth =
  DungeonEvent(
    name: "Kel Voreth",
    event_id: PublicEventId(161),
    steps: [
      [
        Named(
          PublicEventObjectiveId(445),
          creatures: [
            Creature2Id(51_068),
            Creature2Id(51_069),
            Creature2Id(50_991),
            Creature2Id(50_992),
          ],
        ),
      ],
      [Counted(PublicEventObjectiveId(444))],
      [Counted(PublicEventObjectiveId(446))],
      [
        Named(
          PublicEventObjectiveId(449),
          creatures: [Creature2Id(32_531), Creature2Id(32_533)],
        ),
      ],
    ],
    timer: TimerBonus(PublicEventObjectiveId(3202), within_ms: 2_400_000),
    medals: Medals(bronze: 4250, silver: 6750, gold: 8350),
    doors: [
      Door(Creature2Id(32_778), opened_by: [PublicEventObjectiveId(445)]),
      Door(Creature2Id(32_779), opened_by: [PublicEventObjectiveId(444)]),
      Door(Creature2Id(54_221), opened_by: [PublicEventObjectiveId(446)]),
      Door(Creature2Id(34_155), opened_by: []),
    ],
    unrun: [
      PublicEventObjectiveId(447),
      PublicEventObjectiveId(448),
      PublicEventObjectiveId(450),
      PublicEventObjectiveId(451),
      PublicEventObjectiveId(453),
      PublicEventObjectiveId(456),
      PublicEventObjectiveId(457),
      PublicEventObjectiveId(459),
      PublicEventObjectiveId(461),
      PublicEventObjectiveId(845),
      PublicEventObjectiveId(846),
      PublicEventObjectiveId(847),
      PublicEventObjectiveId(869),
      PublicEventObjectiveId(975),
      PublicEventObjectiveId(976),
      PublicEventObjectiveId(977),
      PublicEventObjectiveId(5178),
      PublicEventObjectiveId(5344),
    ],
    gaps: [
      "nothing holds Kel Voreth's Grond until the Blood Pit is done, so he can be killed first, and his kill then counts when his step opens",
      "the walls around Drokk and Trogun (Creature2 34155) stand open in their fights, since a boss fight casts spells and shuts no door",
      "which of Kel Voreth's two further Osun doors its second gate is, and which step opens each of its doors, are another server's",
      "that a closed door stops the player's own movement is not seen on a live client",
      "Kel Voreth's Blood Pit Gate (Creature2 32777) is not placed, since no prop of it is known",
    ],
  )

/// Why the records' doors cannot be run.
pub type DoorRefusal {
  /// The creature has two rules: its units would stand by one of them and not the other.
  TwoDoorRules(creature: Creature2Id)
}

/// Whether each door creature of the records has one rule.
pub fn door_refusal(records: List(DungeonEvent)) -> Result(Nil, DoorRefusal) {
  let _ = records
  Ok(Nil)
}

/// The events of the dungeons the server runs.
pub fn all() -> List(DungeonEvent) {
  [kel_voreth]
}

/// The record of the event, `Error(Nil)` for an event that has none.
pub fn of_event(event_id: PublicEventId) -> Result(DungeonEvent, Nil) {
  list.find(all(), fn(record) { record.event_id == event_id })
}

/// The points of the event's medals, each 0 for an event with no record.
pub fn medals(event_id: PublicEventId) -> Medals {
  of_event(event_id)
  |> result.map(fn(record) { record.medals })
  |> result.unwrap(Medals(bronze: 0, silver: 0, gold: 0))
}

/// Each row a record names must be an objective of its event.
pub fn requirements() -> List(table_store.Requirement) {
  [
    table_store.Requirement(
      from_table: "dungeon events",
      column: "PublicEventObjective id of the event",
      to_table: "PublicEventObjective",
      missing: fn(tables) {
        use record <- list.flat_map(all())
        named(record)
        |> list.filter(fn(id) {
          case public_event_objective.get(tables:, id:) {
            Ok(row) -> row.public_event_id != record.event_id.value
            Error(Nil) -> True
          }
        })
        |> list.map(fn(id) { id.value })
      },
    ),
  ]
}

/// The goals of the record's steps, in the steps' order.
pub fn goals(record: DungeonEvent) -> List(Goal) {
  list.flatten(record.steps)
}

/// Every row the record names: its steps', its timer bonus's and those that are not run.
fn named(record: DungeonEvent) -> List(PublicEventObjectiveId) {
  list.flatten([
    list.map(goals(record), fn(goal) { goal.objective }),
    [record.timer.objective],
    record.unrun,
  ])
}

/// What the dungeons' events do not do.
pub fn gaps() -> List(gap.Entry) {
  list.flat_map(all(), fn(record) {
    [
      int.to_string(list.length(record.unrun))
        <> " goals of "
        <> record.name
        <> "'s event are not run, so its tracker shows none of them, which is a guess of what a player should see",
      "the points of " <> record.name <> "'s medals are another server's guess",
      // Read from the client's Lua (PublicEventStats.lua, `BuildDungeonMedalScreen`), not
      // seen in the client.
      "the medals button of the end window of "
        <> record.name
        <> "'s event opens a list with no goals, because the goals it lists are among those not run",
      ..record.gaps
    ]
  })
  |> list.map(fn(missing) { gap.Entry(area: "Dungeons", missing:) })
}
