//// The goals a player's unit holds of its public events
//// (`genesis_prime/shared/public_event/goals`), against what the client does with the same
//// news: a join resets the event and takes its goals (`0x1405f2ae0`), an update 0x132 sets one
//// goal of a joined event (the goal's event is the one its PublicEventObjective row names), a
//// leave and an end reset the event (`0x1405f2e90`, `opcode.0xd6`), and a map change resets
//// every event (`0x1405f4df0`), which the server does by starting a new unit.

import genesis_prime/data/message/public_event_leave_reason.{LeftArea}
import genesis_prime/data/message/public_event_objective_status.{
  Active, Inactive, Succeeded,
}
import genesis_prime/data/table/id.{
  type PublicEventId, type PublicEventObjectiveId, PublicEventId,
  PublicEventObjectiveId,
}
import genesis_prime/shared/public_event/goals
import genesis_prime/shared/public_event/news.{
  End, Ended, Left, Marked, ObjectiveChanged, PointsChanged,
}
import gleam/list
import gleam/option.{None}
import shared/quest/prerequisite_support
import tools/owned_test

/// Goals 228 and 230 are Infestation's (95) and 1665 is Zombie Invasion's (401), as their
/// rows name them.
fn event_of(id: PublicEventObjectiveId) -> Result(PublicEventId, Nil) {
  case id.value {
    228 | 230 -> Ok(PublicEventId(95))
    1665 -> Ok(PublicEventId(401))
    _ -> Error(Nil)
  }
}

pub fn the_goals_held_follow_the_news_test() -> Nil {
  use <- owned_test.run(5000)
  let infestation =
    prerequisite_support.joined(event_id: 95, objectives: [
      prerequisite_support.goal(id: 228, status: Active, count: 1),
      prerequisite_support.goal(id: 230, status: Inactive, count: 0),
    ])
  let invasion =
    prerequisite_support.joined(event_id: 401, objectives: [
      prerequisite_support.goal(id: 1665, status: Active, count: 1),
    ])
  let left = Left(event_id: PublicEventId(95), reason: LeftArea, done: [])
  let ended =
    Ended(End(
      event_id: PublicEventId(95),
      won: True,
      elapsed_ms: 5000,
      objectives: [#(PublicEventObjectiveId(228), Succeeded)],
      standing: None,
    ))
  let changed = fn(id, status, count) {
    ObjectiveChanged(prerequisite_support.goal(id:, status:, count:))
  }
  let none = #(Inactive, False)
  // Each row: the news in order, then the status and bit 0 of goals 228, 230 and 1665.
  [
    #("joined", [infestation], [#(Active, True), none, none]),
    #(
      "joined again while held, which the client refuses",
      [
        infestation,
        prerequisite_support.joined(event_id: 95, objectives: [
          prerequisite_support.goal(id: 230, status: Active, count: 0),
        ]),
      ],
      [#(Active, True), none, none],
    ),
    #(
      "left and joined again",
      [
        infestation,
        left,
        prerequisite_support.joined(event_id: 95, objectives: [
          prerequisite_support.goal(id: 230, status: Active, count: 0),
        ]),
      ],
      [none, #(Active, False), none],
    ),
    #("a goal that changes", [infestation, changed(228, Succeeded, 0)], [
      #(Succeeded, False),
      none,
      none,
    ]),
    #(
      "a goal that opens after the join",
      [
        prerequisite_support.joined(event_id: 95, objectives: []),
        changed(230, Active, 1),
      ],
      [none, #(Active, True), none],
    ),
    #("left", [infestation, left], [none, none, none]),
    #(
      "ended with a goal done",
      [infestation, changed(228, Succeeded, 1), ended],
      [none, none, none],
    ),
    #("two events, one ends", [infestation, invasion, ended], [
      none,
      none,
      #(Active, True),
    ]),
    #("a goal of an event never joined", [changed(228, Active, 1)], [
      none,
      none,
      none,
    ]),
    #("a goal of an event left", [infestation, left, changed(228, Active, 1)], [
      none,
      none,
      none,
    ]),
    #(
      "the player's points, which change no goal",
      [infestation, PointsChanged(event_id: PublicEventId(95), points: 500)],
      [#(Active, True), none, none],
    ),
    #(
      "a unit's mark, which tells nothing of a goal",
      [
        infestation,
        Marked(unit_id: 7, event_id: PublicEventId(95), objectives: []),
      ],
      [#(Active, True), none, none],
    ),
  ]
  |> list.each(fn(row) {
    let #(name, told, expected) = row
    let held =
      list.fold(told, goals.none(), fn(held, news) {
        goals.told(goals: held, news:, event_of:)
      })
    assert list.map([228, 230, 1665], fn(objective) {
        #(
          goals.status(goals: held, objective:),
          goals.counted(goals: held, objective:, index: 0),
        )
      })
      == expected
      as name
  })
}
