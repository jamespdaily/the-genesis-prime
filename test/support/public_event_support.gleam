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
  Creature2Id, Faction2Id, PublicEventId, PublicEventObjectiveId, UnitRaceId,
  WorldLocation2Id,
}
import genesis_prime/data/world/public_event.{type Event}
import genesis_prime/data/world/start_place.{type Place}
import genesis_prime/data/world/target_group
import genesis_prime/map/map.{type State}
import genesis_prime/map/message as map_message
import genesis_prime/map/public_event as events
import genesis_prime/platform/address/unit_address.{type UnitAddress}
import genesis_prime/platform/step/step.{type QuietServiceStep}
import genesis_prime/shared/combat/kill_credit.{type Credit, Credit}
import genesis_prime/shared/combat/kill_share
import genesis_prime/shared/public_event/news.{
  type News, type ObjectiveNews, Joined, Left, ObjectiveChanged, ObjectiveNews,
  Snapshot,
}
import genesis_prime/shared/unit/player_faction.{Exile}
import gleam/int
import gleam/list
import gleam/option.{None, Some}
import map/map_support
import support/fixture_tables
import support/kill_credit_support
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
    counted: count,
    dynamic_required: 0,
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
    counted: count,
    dynamic_required: 0,
    elapsed_ms:,
    place: Some(WorldLocation2Id(18_766)),
  )
}

/// Who the player `number` is, as a map would name it.
pub fn who(number: Int) -> news.Who {
  news.Who(
    unit_id: number,
    realm_id: 1,
    character_id: 100 + number,
    class_id: 1,
    path_id: 0,
  )
}

pub fn leave() -> News {
  Left(event_id: PublicEventId(401), reason: LeftArea, done: [])
}

/// The leave and the join a player is sent, with the run's progress.
pub fn leave_then_join(
  elapsed_ms elapsed_ms: Int,
  objectives objectives: List(ObjectiveNews),
) -> List(News) {
  join_of(leave(), 401, 18_766, elapsed_ms, objectives)
}

/// The leave of the event and the join that follows it, the event shown at `place`.
fn join_of(
  leave: News,
  event_id: Int,
  place: Int,
  elapsed_ms: Int,
  objectives: List(ObjectiveNews),
) -> List(News) {
  [
    leave,
    Joined(
      Snapshot(
        event_id: PublicEventId(event_id),
        team_id: 1,
        elapsed_ms:,
        objectives:,
        places: [WorldLocation2Id(place)],
      ),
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
    counted: count,
    dynamic_required: 0,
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
  Left(event_id: PublicEventId(161), reason: LeftArea, done: [])
}

/// The leave and the join a player of Kel Voreth's event is sent.
pub fn kel_voreth_join(
  elapsed_ms elapsed_ms: Int,
  objectives objectives: List(ObjectiveNews),
) -> List(News) {
  join_of(kel_voreth_leave(), 161, 18_557, elapsed_ms, objectives)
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
    share: kill_credit_support.paid_in_full(),
    checklist_index: 0,
  )
}

/// The creature of the spawn tells its map it died to the strikes of the unit of connection
/// `connection` alone, at `at_ms`.
pub fn relay_kill(
  state state: State,
  at_ms at_ms: Int,
  spawn spawn: Int,
  connection connection: Int,
  creature_id creature_id: Int,
  faction_id faction_id: Int,
) -> #(State, QuietServiceStep(map_message.Outgoing)) {
  let #(unit_id, life) = spawns.creature_of(state:, spawn:)
  let hitter =
    kill_share.Hit(
      address: map_support.unit(state:, connection:),
      unit_id: connection,
      group_id: 0,
      away: False,
    )
  spawns.share_kill(
    state:,
    at_ms:,
    life:,
    credit: credit(unit_id:, creature_id:, faction_id:),
    hits: [hitter],
    fights: True,
  )
}

/// Event 161 as the fixture's rows give it, the one event of World 1336.
pub fn kel_voreth() -> Event {
  let assert [event] =
    public_event.of_world(tables: fixture_tables.shared(), world_id: 1336)
    as "World 1336 holds event 161 alone"
  event
}

/// A creature of this id and faction, with no race and no set.
pub fn creature(creature_id: Int, faction_id: Int) -> target_group.Unit {
  target_group.Unit(
    creature_id: Creature2Id(creature_id),
    faction_id: Faction2Id(faction_id),
    unit_race_id: UnitRaceId(0),
    set_id: 0,
  )
}

/// The objectives the news tells, by a join or by a change, in its order.
pub fn objectives_in(told: List(News)) -> List(ObjectiveNews) {
  list.flat_map(told, fn(one) {
    case one {
      Joined(snapshot:) -> snapshot.objectives
      ObjectiveChanged(objective:) -> [objective]
      _ -> []
    }
  })
}

/// A creature of Kel Voreth, of faction 691 and this UnitRace.
pub fn kel_voreth_unit(
  creature_id creature_id: Int,
  race race: Int,
) -> target_group.Unit {
  target_group.Unit(
    creature_id: Creature2Id(creature_id),
    faction_id: Faction2Id(691),
    unit_race_id: UnitRaceId(race),
    set_id: 0,
  )
}

/// Each of these units once, with how many of them are of it: what a map that stores one
/// spawn for each holds.
pub fn stored(units: List(target_group.Unit)) -> List(events.Stored) {
  list.map(list.unique(units), fn(unit) {
    events.Stored(unit:, spawns: list.count(units, fn(other) { other == unit }))
  })
}

/// The rule's state after the inputs, each at its time, and what the last one told.
pub fn run(
  state: events.State,
  inputs: List(#(Int, events.Input)),
) -> #(events.State, List(#(UnitAddress, News))) {
  let #(state, effects) = effects_of(state, inputs)
  #(state, told(effects))
}

/// The rule's state after the inputs, each at its time, and everything the last one asked of
/// the map.
pub fn effects_of(
  state: events.State,
  inputs: List(#(Int, events.Input)),
) -> #(events.State, List(events.Effect)) {
  list.fold(inputs, #(state, []), fn(taken, input) {
    events.step(state: taken.0, input: input.1, now_ms: input.0)
  })
}

/// The rule's state after the inputs, all at one time, and what the last one told.
pub fn run_at_once(
  state: events.State,
  inputs: List(events.Input),
) -> #(events.State, List(#(UnitAddress, News))) {
  run(state, list.map(inputs, fn(input) { #(1000, input) }))
}

/// The player `number`, an Exile, loads at `place`.
pub fn loaded(number: Int, place: Place) -> events.Input {
  events.Loaded(
    player: map_support.address(number),
    place:,
    faction: Exile,
    who: who(number),
  )
}

/// The player `number` moves to `place`.
pub fn moved(number: Int, place: Place) -> events.Input {
  events.Moved(player: map_support.address(number), place:)
}

/// The player `number` leaves the map by camping.
pub fn camped(number: Int) -> events.Input {
  events.Removed(player: map_support.address(number), why: events.Camped)
}

/// The news among the effects, each with the address it is for.
pub fn told(effects: List(events.Effect)) -> List(#(UnitAddress, News)) {
  list.filter_map(effects, fn(effect) {
    case effect {
      events.Tell(to:, news:) -> Ok(#(to, news))
      events.SpawnUnit(..)
      | events.UseStored(..)
      | events.RemoveUnit(..)
      | events.RunDropped(..) -> Error(Nil)
    }
  })
}

/// A goal as a player is told it: its id, status, count, the units counted, how many it
/// needs and the required count sent.
pub type Told {
  Told(
    id: Int,
    status: PublicEventObjectiveStatus,
    count: Int,
    counted: Int,
    needed: Int,
    dynamic_required: Int,
  )
}

/// The goals the player `number` is told of, by a join or by a change, without the goal
/// `timer`, in the order of their ids.
pub fn goals_told(
  news: List(#(UnitAddress, News)),
  number number: Int,
  without timer: Int,
) -> List(Told) {
  list.key_filter(news, map_support.address(number))
  |> objectives_in
  |> list.map(fn(objective) {
    Told(
      id: objective.id.value,
      status: objective.status,
      count: objective.count,
      counted: objective.counted,
      needed: objective.needed,
      dynamic_required: objective.dynamic_required,
    )
  })
  |> list.filter(fn(one) { one.id != timer })
  |> list.sort(fn(first, second) { int.compare(first.id, second.id) })
}

/// The goal `id` as the player `number` is told it.
pub fn told_of(
  news: List(#(UnitAddress, News)),
  number number: Int,
  id id: Int,
) -> List(Told) {
  // 0 is the id of no objective, so nothing is left out.
  goals_told(news, number:, without: 0)
  |> list.filter(fn(one) { one.id == id })
}

/// A creature no objective's group holds.
pub fn bystander() -> target_group.Unit {
  target_group.Unit(
    creature_id: Creature2Id(1),
    faction_id: Faction2Id(1),
    unit_race_id: UnitRaceId(0),
    set_id: 0,
  )
}

/// A zombie of faction 874, which event 401's TargetGroup holds.
pub fn zombie() -> target_group.Unit {
  target_group.Unit(
    creature_id: Creature2Id(24_039),
    faction_id: Faction2Id(874),
    unit_race_id: UnitRaceId(0),
    set_id: 0,
  )
}
