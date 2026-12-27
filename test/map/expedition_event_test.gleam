//// An expedition's run of the map's event rule (`genesis_prime/map/public_event`): inputs and
//// a time in, what each player is told out. The event is the client's PublicEvent 95
//// (Infestation, World 1232) as its rows give it. Expected values come from these places.
////
//// - Its main objectives, in this server's order of steps: 1005 (type 6, arrive, count 1,
////   WorldLocation2 33174), 228 (type 4, the three vents of TargetGroup 2324, Creature2
////   22493), 1007 (type 4, six of the breaches of TargetGroup 4516, Creature2 36844), 1438
////   (type 6, count 0, WorldLocation2 32902, radius 16), 230 (type 3, the supplies of
////   TargetGroup 2323, Creature2 22489), then 229 and 1500 (type 20, no count). 4703 is the
////   timer bonus.
//// - `0x14007b2d0`: the count of a type 4 objective is a mask of the units' checklist
////   indexes. `0x1405f7a10`: the required count is the one the server sends when it is not
////   0, else the row's.
//// - The order of the steps is another server's (bezgelor), made simpler; a circle of at
////   least 5 and a row's count of 0 meaning every participant are its rules too.

import genesis_prime/data/message/public_event_objective_status.{
  type PublicEventObjectiveStatus, Active, Succeeded,
}
import genesis_prime/data/table/id.{Creature2Id, Faction2Id, UnitRaceId}
import genesis_prime/data/world/public_event
import genesis_prime/data/world/spawn_id.{SpawnId}
import genesis_prime/data/world/start_place.{type Place}
import genesis_prime/data/world/target_group
import genesis_prime/map/public_event.{
  type Input, type State, Dead, Loaded, Moved, Removed, Reset, UsedUnit,
} as events
import genesis_prime/platform/address/unit_address.{type UnitAddress}
import genesis_prime/shared/public_event/news.{
  type News, type ObjectiveNews, Joined, ObjectiveChanged,
}
import genesis_prime/shared/unit/player_faction.{Exile}
import gleam/int
import gleam/list
import gleam/set
import map/map_support
import support/fixture_tables
import support/place_support
import support/public_event_support as news_of
import tools/owned_test

/// The timer bonus, open from the start, which no test here reads.
const timer = 4703

/// The centre of objective 1005's circle, WorldLocation2 33174.
const arrival = #(-0.2, 87.6)

/// The centre of objective 1438's circle, WorldLocation2 32902.
const medical_bay = #(-34.5, 69.1)

/// Far from both circles.
const outside = #(0.0, 11.5)

fn place(at: #(Float, Float)) -> Place {
  place_support.at(
    world_id: 1232,
    world_zone_id: 1157,
    x: at.0,
    y: -500.0,
    z: at.1,
  )
}

fn unit(creature_id: Int, faction_id: Int) -> target_group.Unit {
  target_group.Unit(
    creature_id: Creature2Id(creature_id),
    faction_id: Faction2Id(faction_id),
    unit_race_id: UnitRaceId(0),
    set_id: 0,
  )
}

fn vent() -> target_group.Unit {
  unit(22_493, 219)
}

fn breach() -> target_group.Unit {
  unit(36_844, 219)
}

fn supplies() -> target_group.Unit {
  unit(22_489, 219)
}

fn parasite() -> target_group.Unit {
  unit(22_669, 218)
}

fn boss() -> target_group.Unit {
  unit(26_833, 845)
}

/// The event of World 1232 with its stored objects and creatures, nobody in it.
fn infestation() -> State {
  events.new(
    tables: fixture_tables.shared(),
    events: public_event.of_world(
      tables: fixture_tables.shared(),
      world_id: 1232,
    ),
    records: [],
    stored: news_of.stored(
      list.flatten([
        list.repeat(vent(), 3),
        list.repeat(breach(), 6),
        [supplies(), unit(22_662, 219), boss()],
        list.repeat(parasite(), 6),
      ]),
    ),
    found: set.new(),
  )
}

fn loaded(number: Int, at: #(Float, Float)) -> Input {
  Loaded(
    player: map_support.address(number),
    place: place(at),
    faction: Exile,
    who: news_of.who(number),
  )
}

fn moved(number: Int, at: #(Float, Float)) -> Input {
  Moved(player: map_support.address(number), place: place(at))
}

fn left(number: Int) -> Input {
  Removed(player: map_support.address(number), why: events.Camped)
}

fn used(spawn: Int, target: target_group.Unit, index: Int) -> Input {
  UsedUnit(spawn: SpawnId(spawn), unit: target, index:)
}

/// The three vents, each with its own checklist index.
fn vents_closed() -> List(Input) {
  [used(1, vent(), 0), used(2, vent(), 1), used(3, vent(), 2)]
}

/// The six breaches.
fn breaches_sealed() -> List(Input) {
  list.map([0, 1, 2, 3, 4, 5], fn(index) { used(11 + index, breach(), index) })
}

/// The state after the inputs, and what the last one told.
fn run(
  state: State,
  inputs: List(Input),
) -> #(State, List(#(UnitAddress, News))) {
  news_of.run(state, list.map(inputs, fn(input) { #(1000, input) }))
}

/// A goal as a player is told it: its id, status, count, the units counted, how many it
/// needs and the required count sent.
type Told {
  Told(
    id: Int,
    status: PublicEventObjectiveStatus,
    count: Int,
    counted: Int,
    needed: Int,
    dynamic_required: Int,
  )
}

fn goal(objective: ObjectiveNews) -> Told {
  Told(
    id: objective.id.value,
    status: objective.status,
    count: objective.count,
    counted: objective.counted,
    needed: objective.needed,
    dynamic_required: objective.dynamic_required,
  )
}

/// The goals the player `number` is told of, by a join or by a change, without the timer
/// bonus, in the order of their ids.
fn told(news: List(#(UnitAddress, News)), number: Int) -> List(Told) {
  list.key_filter(news, map_support.address(number))
  |> list.flat_map(fn(one) {
    case one {
      Joined(snapshot:) -> list.map(snapshot.objectives, goal)
      ObjectiveChanged(objective:) -> [goal(objective)]
      _ -> []
    }
  })
  |> list.filter(fn(one) { one.id != timer })
  |> list.sort(fn(first, second) { int.compare(first.id, second.id) })
}

/// The goal `id` as the player `number` is told it.
fn told_of(
  news: List(#(UnitAddress, News)),
  number: Int,
  id: Int,
) -> List(Told) {
  list.filter(told(news, number), fn(one) { one.id == id })
}

/// Player 1 in the run with the vents' goal open.
fn at_the_vents() -> State {
  run(infestation(), [loaded(1, outside), moved(1, arrival)]).0
}

/// Player 1 in the run with every goal up to the breaches' done, so the Medical Bay's is
/// open, and player 1 outside its circle.
fn at_the_medical_bay(players: List(Input)) -> State {
  run(
    at_the_vents(),
    list.flatten([players, vents_closed(), breaches_sealed()]),
  ).0
}

pub fn a_use_counts_once_for_its_goal_while_the_goal_is_open_test() -> Nil {
  use <- owned_test.run(30_000)
  // Each row: the uses before the one read, the use, and what player 1 is told.
  [
    #("a use", [], used(1, vent(), 0), [Told(228, Active, 1, 1, 3, 0)]),
    #("the same unit again", [used(1, vent(), 0)], used(1, vent(), 0), []),
    #("a second unit", [used(1, vent(), 0)], used(3, vent(), 2), [
      Told(228, Active, 5, 2, 3, 0),
    ]),
    #("a unit whose goal is not open yet", [], used(11, breach(), 0), []),
    #("a unit of no goal", [], used(99, news_of.bystander(), 0), []),
  ]
  |> list.each(fn(row) {
    let #(why, before, last, expected) = row
    let state = run(at_the_vents(), before).0
    let #(_, news) = run(state, [last])
    assert #(why, told(news, 1)) == #(why, expected)
  })

  // Two players finish a use of one vent at once: each is told once, of one unit.
  let state = run(at_the_vents(), [loaded(2, outside)]).0
  let #(state, first) = run(state, [used(1, vent(), 0)])
  let #(_, second) = run(state, [used(1, vent(), 0)])
  assert told(first, 1) == [Told(228, Active, 1, 1, 3, 0)]
  assert told(first, 2) == [Told(228, Active, 1, 1, 3, 0)]
  assert second == []

  // A use before its goal opened is not kept for it.
  let state = run(at_the_vents(), [used(11, breach(), 0)]).0
  let #(_, news) = run(state, vents_closed())
  assert told_of(news, 1, 1007) == [Told(1007, Active, 0, 0, 6, 0)]
}

pub fn a_goal_sends_its_units_as_its_type_shows_them_test() -> Nil {
  use <- owned_test.run(30_000)
  // Type 6 sends the number it needs as the required count.
  let #(state, news) = run(infestation(), [loaded(1, outside)])
  assert told(news, 1) == [Told(1005, Active, 0, 0, 1, 1)]
  // Type 4 sends a mask: none, one, all, also to a player who joins midway.
  let state = run(state, [moved(1, arrival)]).0
  let #(state, news) = run(state, [loaded(2, outside)])
  assert told_of(news, 2, 228) == [Told(228, Active, 0, 0, 3, 0)]
  let #(state, news) = run(state, [used(2, vent(), 1)])
  assert told(news, 1) == [Told(228, Active, 2, 1, 3, 0)]
  let #(state, news) = run(state, [loaded(3, outside)])
  assert told_of(news, 3, 228) == [Told(228, Active, 2, 1, 3, 0)]
  let #(state, news) = run(state, [used(1, vent(), 0), used(3, vent(), 2)])
  assert told_of(news, 1, 228) == [Told(228, Succeeded, 7, 3, 3, 0)]

  // Type 6 with no count in its row needs every participant.
  let #(state, _) = run(state, [left(3)])
  let #(state, news) = run(state, breaches_sealed())
  assert told_of(news, 1, 1438) == [Told(1438, Active, 0, 0, 2, 2)]
  let #(state, news) = run(state, [moved(1, medical_bay)])
  assert told(news, 1) == [Told(1438, Active, 1, 1, 2, 2)]

  // Type 20 sends the number left.
  let #(state, _) = run(state, [moved(2, medical_bay)])
  let #(state, news) = run(state, [used(21, supplies(), 0)])
  assert told_of(news, 1, 229) == [Told(229, Active, 6, 0, 6, 0)]
  assert told_of(news, 1, 1500) == [Told(1500, Active, 1, 0, 1, 0)]
  let #(_, news) = run(state, [Dead([parasite()])])
  assert told(news, 1) == [Told(229, Active, 5, 1, 6, 0)]
}

pub fn an_arrival_goal_counts_who_stands_in_its_circle_test() -> Nil {
  use <- owned_test.run(30_000)
  // Walking in finishes it.
  let #(state, _) = run(infestation(), [loaded(1, outside)])
  let #(_, news) = run(state, [moved(1, arrival)])
  assert told_of(news, 1, 1005) == [Told(1005, Succeeded, 1, 1, 1, 1)]

  // A row count of 1 with a group of two needs one of them.
  let #(state, _) = run(infestation(), [loaded(1, outside), loaded(2, outside)])
  let #(_, news) = run(state, [moved(2, arrival)])
  assert told_of(news, 1, 1005) == [Told(1005, Succeeded, 1, 1, 1, 1)]

  // A player already inside when the goal opens counts at once.
  let state = run(at_the_vents(), [moved(1, medical_bay)]).0
  let state = run(state, vents_closed()).0
  let #(_, news) = run(state, breaches_sealed())
  assert told_of(news, 1, 1438) == [Told(1438, Succeeded, 1, 1, 1, 1)]

  // A count of 0: one inside of two, then none, then both.
  let state = at_the_medical_bay([loaded(2, outside)])
  let #(state, news) = run(state, [moved(1, medical_bay)])
  assert told(news, 1) == [Told(1438, Active, 1, 1, 2, 2)]
  // Nobody crosses the edge: the same state and nothing told.
  let #(same, news) = run(state, [moved(1, #(-30.0, 70.0))])
  assert same == state && news == []
  let #(same, news) = run(state, [moved(2, #(5.0, 20.0))])
  assert same == state && news == []
  let #(walked_out, news) = run(state, [moved(1, outside)])
  assert told(news, 1) == [Told(1438, Active, 0, 0, 2, 2)]
  let #(_, news) =
    run(walked_out, [moved(1, medical_bay), moved(2, medical_bay)])
  assert told_of(news, 1, 1438) == [Told(1438, Succeeded, 2, 2, 2, 2)]

  // The one missing leaves the map: it is judged again.
  let #(_, news) = run(state, [left(2)])
  assert told_of(news, 1, 1438) == [Told(1438, Succeeded, 1, 1, 1, 1)]

  // The last player leaves: it stays open.
  let state = at_the_medical_bay([loaded(2, outside)])
  let #(_, news) = run(state, [left(1), left(2), loaded(3, outside)])
  assert told_of(news, 3, 1438) == [Told(1438, Active, 0, 0, 1, 1)]
}

pub fn a_run_keeps_its_uses_and_done_goals_until_the_reset_test() -> Nil {
  use <- owned_test.run(30_000)
  // A goal that was reached stays done after the players walk out.
  let state = run(at_the_vents(), [moved(1, outside)]).0
  let #(state, news) = run(state, [left(1), loaded(1, outside)])
  assert told_of(news, 1, 1005) == [Told(1005, Succeeded, 1, 1, 1, 1)]

  // A player that leaves and returns finds the uses as they were.
  let state = run(state, [used(1, vent(), 0), used(2, vent(), 1)]).0
  let #(state, news) = run(state, [left(1), loaded(1, outside)])
  assert told_of(news, 1, 228) == [Told(228, Active, 3, 2, 3, 0)]

  // A reset forgets them.
  let #(state, _) = run(state, [left(1), Reset])
  let #(state, news) = run(state, [loaded(1, outside)])
  assert told(news, 1) == [Told(1005, Active, 0, 0, 1, 1)]
  let #(_, news) = run(state, [moved(1, arrival)])
  assert told_of(news, 1, 228) == [Told(228, Active, 0, 0, 3, 0)]
}
