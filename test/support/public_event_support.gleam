//// What a player is told of the client's PublicEvent 401 ("Zombie Invasion") and of its
//// PublicEvent 161 (Kel Voreth), for the tests of their rule and of the map that runs them,
//// and how those tests take the news from a map's step. Event 401: objective 1665, a kill,
//// and objective 1666, a timed win of one, both shown at WorldLocation2 18766, where the
//// event is shown too. Event 161 is shown at WorldLocation2 18557, and each of its
//// objectives at its own row's place.

import genesis_prime/data/message/public_event_leave_reason.{LeftArea}
import genesis_prime/data/message/public_event_objective_status.{
  type PublicEventObjectiveStatus, Active,
}
import genesis_prime/data/table/id.{
  Creature2Id, Faction2Id, PublicEventId, PublicEventObjectiveId,
  WorldLocation2Id,
}
import genesis_prime/map/map.{type State}
import genesis_prime/map/message as map_message
import genesis_prime/platform/step/step.{type QuietServiceStep, OwnEvent, Told}
import genesis_prime/shared/combat/kill_credit.{type Credit, Credit}
import genesis_prime/shared/public_event/news.{
  type News, type ObjectiveNews, Joined, Left, ObjectiveNews, Snapshot,
}
import gleam/list
import gleam/option.{None, Some}
import map/map_support
import support/map_spawn_support as spawns
import support/place_support

/// The kill objective as it stands, with `needed` kills to make.
pub fn kill_news(
  status status: PublicEventObjectiveStatus,
  count count: Int,
  needed needed: Int,
  elapsed_ms elapsed_ms: Int,
) -> ObjectiveNews {
  ObjectiveNews(
    id: PublicEventObjectiveId(1665),
    status:,
    count:,
    needed:,
    elapsed_ms:,
    place: Some(WorldLocation2Id(18_766)),
  )
}

/// The timed win as it stands.
pub fn timed_news(
  status status: PublicEventObjectiveStatus,
  count count: Int,
  elapsed_ms elapsed_ms: Int,
) -> ObjectiveNews {
  ObjectiveNews(
    id: PublicEventObjectiveId(1666),
    status:,
    count:,
    needed: 1,
    elapsed_ms:,
    place: Some(WorldLocation2Id(18_766)),
  )
}

pub fn leave() -> News {
  Left(event_id: PublicEventId(401), reason: LeftArea)
}

/// The leave and the join a player is sent, with the run's progress.
pub fn leave_then_join(
  elapsed_ms elapsed_ms: Int,
  objectives objectives: List(ObjectiveNews),
) -> List(News) {
  [
    leave(),
    Joined(
      Snapshot(event_id: PublicEventId(401), elapsed_ms:, objectives:, places: [
        WorldLocation2Id(18_766),
      ]),
    ),
  ]
}

/// The join of a run that has not counted anything, `elapsed_ms` after it started.
pub fn fresh_join(
  needed needed: Int,
  elapsed_ms elapsed_ms: Int,
) -> List(News) {
  leave_then_join(elapsed_ms:, objectives: [
    kill_news(status: Active, count: 0, needed:, elapsed_ms:),
    timed_news(status: Active, count: 0, elapsed_ms:),
  ])
}

/// An objective of Kel Voreth's event as it stands: the Blood Pit's (445) needs 3, every
/// other one 1.
pub fn kel_voreth_news(
  id id: Int,
  status status: PublicEventObjectiveStatus,
  count count: Int,
  elapsed_ms elapsed_ms: Int,
) -> ObjectiveNews {
  ObjectiveNews(
    id: PublicEventObjectiveId(id),
    status:,
    count:,
    needed: case id {
      445 -> 3
      _ -> 1
    },
    elapsed_ms:,
    place: case id {
      444 | 445 -> Some(WorldLocation2Id(25_145))
      446 -> Some(WorldLocation2Id(25_324))
      449 -> Some(WorldLocation2Id(25_325))
      _ -> None
    },
  )
}

pub fn kel_voreth_leave() -> News {
  Left(event_id: PublicEventId(161), reason: LeftArea)
}

/// The leave and the join a player of Kel Voreth's event is sent.
pub fn kel_voreth_join(
  elapsed_ms elapsed_ms: Int,
  objectives objectives: List(ObjectiveNews),
) -> List(News) {
  [
    kel_voreth_leave(),
    Joined(
      Snapshot(event_id: PublicEventId(161), elapsed_ms:, objectives:, places: [
        WorldLocation2Id(18_557),
      ]),
    ),
  ]
}

/// The join of a run of Kel Voreth's event with nothing killed: only the Blood Pit and the
/// timer bonus are open.
pub fn fresh_kel_voreth_join(elapsed_ms elapsed_ms: Int) -> List(News) {
  kel_voreth_join(elapsed_ms:, objectives: [
    kel_voreth_news(445, Active, 0, elapsed_ms),
    kel_voreth_news(3202, Active, 0, elapsed_ms),
  ])
}

/// The public event news a map's step sends, each with the address it is sent to, in order.
pub fn noticed(
  taken: QuietServiceStep(map_message.Outgoing),
) -> List(#(step.Address, News)) {
  list.filter_map(spawns.sends(taken), fn(sent) {
    case sent {
      #(to, map_message.Noticed(notice: map_message.PublicEvent(news:))) ->
        Ok(#(to, news))
      _ -> Error(Nil)
    }
  })
}

/// What one connection's unit is sent of the events in a step.
pub fn noticed_to(
  taken: QuietServiceStep(map_message.Outgoing),
  state: State,
  connection: Int,
) -> List(News) {
  list.key_filter(
    noticed(taken),
    step.Unit(map_support.unit(state:, connection:)),
  )
}

/// The credit a creature of this kind tells its killer.
pub fn credit(
  unit_id unit_id: Int,
  creature_id creature_id: Int,
  faction_id faction_id: Int,
) -> Credit {
  Credit(
    unit_id:,
    creature_id: Creature2Id(creature_id),
    faction_id: Faction2Id(faction_id),
    level: 1,
    place: place_support.live_character_place(),
    corpse_for_ms: 60_000,
  )
}

/// The creature of the spawn tells the unit of connection `connection` that it made the
/// kill, at `at_ms`.
pub fn relay_kill(
  state state: State,
  at_ms at_ms: Int,
  spawn spawn: Int,
  connection connection: Int,
  creature_id creature_id: Int,
  faction_id faction_id: Int,
) -> #(State, QuietServiceStep(map_message.Outgoing)) {
  let #(unit_id, life) = spawns.creature_of(state:, spawn:)
  spawns.feed(
    state:,
    at_ms:,
    event: OwnEvent(
      Told(
        message: map_message.Tells(map_message.Relay(
          unit_id:,
          life:,
          to: map_support.unit(state:, connection:),
          payload: map_message.KillCredit(credit: credit(
            unit_id:,
            creature_id:,
            faction_id:,
          )),
        )),
      ),
    ),
  )
}
