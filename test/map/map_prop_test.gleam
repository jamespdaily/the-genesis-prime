//// The props of the decor a residence's owner has standing (`genesis_prime/map/map`,
//// `StandProp` and `RemoveProp`), run as the pure rule it is: inputs in, new state and effects
//// out. Expected values come from these places.
//// - `0x1404ca550`: the client links a unit and its decor in either order, by the unit id, so a
////   unit keeps its id while it stands.
//// - `0x1404550d0`: the client sends the all-zero 0x037E itself when a chair's unit is destroyed
////   under its sitter.
//// - The map's own rules: a plot has one unit for each decor id, every player on it is told the
////   unit, the units stay until its last player leaves, and an id its owner took away stays gone
////   until it is placed again.
//// - Creature2 65812 is the chair of decor 49.

import genesis_prime/data/table/id.{type Creature2Id, Creature2Id}
import genesis_prime/map/map.{type State}
import genesis_prime/map/message as map_message
import genesis_prime/platform/step/step.{type QuietServiceStep, OwnEvent, Told}
import genesis_prime/platform/store/store
import genesis_prime/shared/player/map_answer
import gleam/int
import gleam/list
import gleam/option.{None, Some}
import gleam/string
import map/map_support
import shared/creature/spawn_support
import support/decor_rule_support
import support/map_spawn_support as spawns
import support/place_support
import tools/owned_test

const decor_id = 1_099_511_627_776

/// HousingPlotInfo.worldSocketId of the house plot.
const house_socket = 1159

fn started() -> State {
  let state =
    map_support.with_objects(
      incarnation: 1,
      spawns: [],
      objects: [],
      kinds: spawns.default_kinds(),
    )
  let #(state, _) =
    spawns.feed(
      state:,
      at_ms: spawns.started_at_ms,
      event: OwnEvent(step.Started),
    )
  state
}

/// The connection's character asks the map this.
fn tells(
  state state: State,
  at_ms at_ms: Int,
  told told: map_message.CharacterTold,
) -> #(State, QuietServiceStep(map_message.Outgoing)) {
  spawns.feed(
    state:,
    at_ms:,
    event: OwnEvent(
      Told(message: map_message.Tells(map_message.FromCharacter(told))),
    ),
  )
}

fn stands(
  state state: State,
  at_ms at_ms: Int,
  connection connection: Int,
) -> #(State, QuietServiceStep(map_message.Outgoing)) {
  stands_as(
    state:,
    at_ms:,
    connection:,
    decor_id:,
    creature_id: Creature2Id(65_812),
  )
}

/// `stands` for a prop of this decor id and creature.
fn stands_as(
  state state: State,
  at_ms at_ms: Int,
  connection connection: Int,
  decor_id decor_id: Int,
  creature_id creature_id: Creature2Id,
) -> #(State, QuietServiceStep(map_message.Outgoing)) {
  stands_for_as(
    state:,
    at_ms:,
    connection:,
    decor_id:,
    creature_id:,
    for: at(0.0),
  )
}

/// A decor stored `x` along its plot.
fn at(x: Float) -> map_message.StandsFor {
  map_message.StoredAt(placement: decor_rule_support.placement(
    placed_type: store.FreeDecor,
    x:,
    y: 0.0,
  ))
}

/// The report of the decor `decor_id` standing `for`.
fn reports(
  state state: State,
  at_ms at_ms: Int,
  connection connection: Int,
  for stands_for: map_message.StandsFor,
) -> #(State, QuietServiceStep(map_message.Outgoing)) {
  stands_for_as(
    state:,
    at_ms:,
    connection:,
    decor_id:,
    creature_id: Creature2Id(65_812),
    for: stands_for,
  )
}

fn stands_for_as(
  state state: State,
  at_ms at_ms: Int,
  connection connection: Int,
  decor_id decor_id: Int,
  creature_id creature_id: Creature2Id,
  for stands_for: map_message.StandsFor,
) -> #(State, QuietServiceStep(map_message.Outgoing)) {
  tells(
    state:,
    at_ms:,
    told: map_message.StandProp(
      unit: map_support.unit(state:, connection:),
      prop: map_message.Prop(
        decor_id:,
        creature_id:,
        place: place_support.at(
          world_id: 3460,
          world_zone_id: spawn_support.warfare_woods,
          x: 0.0,
          y: 0.0,
          z: 0.0,
        ),
        link: Some(map_message.WorldLink(
          world_object_id: decor_id,
          world_socket_id: house_socket,
        )),
        stands_for:,
      ),
    ),
  )
}

/// The sends of the step that name a unit of a prop, by connection.
fn prop_sends(
  taken: QuietServiceStep(map_message.Outgoing),
) -> List(#(Int, String)) {
  list.filter(spawns.player_sends(taken), fn(sent) {
    string.starts_with(sent.1, "Objects ")
    || string.starts_with(sent.1, "Prop ")
    || string.starts_with(sent.1, "Plot ")
  })
}

/// The unit id the step's `PropStood` names, to whoever is told.
fn stood_as(taken: QuietServiceStep(map_message.Outgoing)) -> Int {
  let assert [unit_id] =
    list.filter_map(spawns.player_sends(taken), fn(sent) {
      case string.split(sent.1, " ") {
        ["Prop", _, "stood", unit_id] -> int.parse(unit_id)
        _ -> Error(Nil)
      }
    })
    |> list.unique
    as "the map answers with the prop's unit"
  unit_id
}

fn seen(unit_id: Int) -> String {
  "Objects seen " <> int.to_string(unit_id)
}

fn unseen(unit_id: Int) -> String {
  "Objects unseen " <> int.to_string(unit_id)
}

fn stood(unit_id: Int) -> String {
  stood_for(decor_id, unit_id)
}

fn stood_for(id: Int, unit_id: Int) -> String {
  "Prop " <> int.to_string(id) <> " stood " <> int.to_string(unit_id)
}

pub fn a_prop_that_leaves_sight_comes_back_as_the_same_unit_test() {
  use <- owned_test.run(5000)
  let state = started()
  let #(state, _) = spawns.join(state:, at_ms: 6000, connection: 1, x: 0.0)
  let #(state, first) = stands(state:, at_ms: 7000, connection: 1)
  let unit_id = stood_as(first)
  let #(state, away) =
    spawns.move(state:, at_ms: 8000, connection: 1, x: spawns.far)
  assert prop_sends(away) == [#(1, unseen(unit_id))] as "out of sight"
  let #(_, back) = spawns.move(state:, at_ms: 9000, connection: 1, x: 0.0)
  assert prop_sends(back) == [#(1, seen(unit_id))] as "the same unit again"
}

pub fn a_prop_that_stands_again_takes_its_old_unit_down_test() {
  use <- owned_test.run(5000)
  let state = started()
  let #(state, _) = spawns.join(state:, at_ms: 6000, connection: 1, x: 0.0)
  let owner = map_support.unit(state:, connection: 1)
  let #(state, first) = stands(state:, at_ms: 7000, connection: 1)
  let old = stood_as(first)
  // The same decor, moved: a second report of the same placement keeps the unit.
  let #(state, second) =
    reports(state:, at_ms: 8000, connection: 1, for: at(1.0))
  let new = stood_as(second)
  assert prop_sends(second)
    == [#(1, unseen(old)), #(1, seen(new)), #(1, stood(new))]
    as "the old unit goes before the new one is shown"
  let gone = map_message.RemoveProp(unit: owner, decor_id:)
  let #(state, removed) = tells(state:, at_ms: 9000, told: gone)
  assert prop_sends(removed) == [#(1, unseen(new))]
    as "the unit that stands now goes"
  let #(state, again) = tells(state:, at_ms: 10_000, told: gone)
  assert prop_sends(again) == [] as "nothing is left to take down"
  let #(_, third) = stands(state:, at_ms: 11_000, connection: 1)
  assert prop_sends(third)
    == [#(1, seen(stood_as(third))), #(1, stood(stood_as(third)))]
    as "a prop that went may stand again"
}

pub fn a_chair_prop_that_goes_frees_its_claim_test() {
  use <- owned_test.run(5000)
  let state = started()
  let #(state, _) = spawns.join(state:, at_ms: 6000, connection: 1, x: 0.0)
  let #(state, first) = stands(state:, at_ms: 7000, connection: 1)
  let unit_id = stood_as(first)
  let #(state, _) =
    spawns.claim_chair(
      state:,
      at_ms: 8000,
      connection: 1,
      chair_unit_id: unit_id,
    )
  let sitter = map_support.unit(state:, connection: 1)
  assert map.chair_holder(state:, chair_unit_id: unit_id) == Ok(sitter)
    as "a prop chair is claimed as any chair"
  let #(state, removed) =
    tells(
      state:,
      at_ms: 9000,
      told: map_message.RemoveProp(unit: sitter, decor_id:),
    )
  assert list.contains(prop_sends(removed), #(1, unseen(unit_id)))
    as "the unit goes"
  assert map.chair_holder(state:, chair_unit_id: unit_id) == Error(Nil)
    as "and its claim with it"
}

/// The sends of the step to `connection` alone.
fn sent_to(
  taken: QuietServiceStep(map_message.Outgoing),
  connection: Int,
) -> List(String) {
  list.filter_map(prop_sends(taken), fn(sent) {
    case sent.0 == connection {
      True -> Ok(sent.1)
      False -> Error(Nil)
    }
  })
}

/// A join of each of the connections, in order, `at_ms` on.
fn joined(state: State, at_ms: Int, connections: List(Int)) -> State {
  list.index_fold(connections, state, fn(state, connection, index) {
    spawns.join(state:, at_ms: at_ms + index, connection:, x: 0.0).0
  })
}

/// The owner's character saved a change of the plot.
fn changed(
  state state: State,
  at_ms at_ms: Int,
  connection connection: Int,
  placed placed: List(Int),
  gone gone: List(Int),
) -> #(State, QuietServiceStep(map_message.Outgoing)) {
  saved_change(
    state:,
    at_ms:,
    connection:,
    change: map_answer.PlotChange(placed:, gone:, house: map_answer.SameHouse),
  )
}

fn saved_change(
  state state: State,
  at_ms at_ms: Int,
  connection connection: Int,
  change change: map_answer.PlotChange,
) -> #(State, QuietServiceStep(map_message.Outgoing)) {
  tells(
    state:,
    at_ms:,
    told: map_message.PlotChanged(
      unit: map_support.unit(state:, connection:),
      change:,
    ),
  )
}

fn removed(
  state state: State,
  at_ms at_ms: Int,
  connection connection: Int,
) -> #(State, QuietServiceStep(map_message.Outgoing)) {
  tells(
    state:,
    at_ms:,
    told: map_message.RemoveProp(
      unit: map_support.unit(state:, connection:),
      decor_id:,
    ),
  )
}

/// The unit ids a join is shown.
fn shown(
  taken: QuietServiceStep(map_message.Outgoing),
  connection: Int,
) -> List(Int) {
  sent_to(taken, connection)
  |> list.flat_map(fn(said) { string.split(said, " ") |> list.drop(2) })
  |> list.filter_map(int.parse)
  |> list.sort(int.compare)
}

/// Connection 1 is the owner and 2 the visitor. `replaced` is what each is sent when the unit
/// `old` gives way to `new`.
fn replaced(old: Int, new: Int) -> List(#(Int, String)) {
  list.flat_map([1, 2], fn(connection) {
    [
      #(connection, unseen(old)),
      #(connection, seen(new)),
      #(connection, stood(new)),
    ]
  })
}

pub fn a_prop_of_a_plot_is_one_unit_that_every_player_is_told_test() {
  use <- owned_test.run(5000)
  let state = joined(started(), 6000, [1, 2])
  let #(state, first) =
    reports(state:, at_ms: 7000, connection: 1, for: at(0.0))
  let one = stood_as(first)
  assert prop_sends(first)
    == [
      #(1, seen(one)),
      #(1, stood(one)),
      #(2, seen(one)),
      #(2, stood(one)),
    ]
    as "every player on the plot is told the unit"
  let #(state, again) =
    reports(state:, at_ms: 8000, connection: 2, for: at(0.0))
  assert prop_sends(again) == [#(2, stood(one))]
    as "a second report of the same placement keeps the unit, for the teller alone"

  let #(state, gone) = removed(state:, at_ms: 9000, connection: 1)
  assert prop_sends(gone) == [#(1, unseen(one)), #(2, unseen(one))]
  let #(state, owner) =
    reports(state:, at_ms: 10_000, connection: 1, for: at(1.0))
  let two = stood_as(owner)
  let #(state, visitor) =
    reports(state:, at_ms: 11_000, connection: 2, for: at(1.0))
  assert prop_sends(visitor) == [#(2, stood(two))]
    as "the owner's removal and new report, then the visitor's, leave one unit"

  let #(state, moved) =
    reports(state:, at_ms: 12_000, connection: 1, for: at(2.0))
  let three = stood_as(moved)
  assert prop_sends(moved) == replaced(two, three)
    as "another placement is another unit"
  let #(state, _) = spawns.leave(state:, at_ms: 13_000, connection: 1)
  let #(state, late) =
    reports(state:, at_ms: 14_000, connection: 2, for: at(3.0))
  let four = stood_as(late)
  assert prop_sends(late)
    == [#(2, unseen(three)), #(2, seen(four)), #(2, stood(four))]
    as "a visitor's report of another placement moves it with the owner gone"

  let #(state, house) =
    reports(
      state:,
      at_ms: 15_000,
      connection: 2,
      for: map_message.DoorOf(plug_item_id: 296),
    )
  let door = stood_as(house)
  let #(_, other) =
    reports(
      state:,
      at_ms: 16_000,
      connection: 2,
      for: map_message.DoorOf(plug_item_id: 298),
    )
  let next = stood_as(other)
  assert prop_sends(other)
    == [#(2, unseen(door)), #(2, seen(next)), #(2, stood(next))]
    as "another house's door is another unit"
}

pub fn the_props_of_a_plot_stay_until_its_last_player_leaves_test() {
  use <- owned_test.run(5000)
  // A decor and the two doors of residence 9's house.
  let ids = [decor_id, 9, 0x8000000000000009]
  let state = joined(started(), 6000, [1, 2])
  let #(state, units) =
    list.map_fold(ids, state, fn(state, id) {
      let #(state, taken) =
        stands_as(
          state:,
          at_ms: 7000,
          connection: 1,
          decor_id: id,
          creature_id: Creature2Id(65_812),
        )
      let assert [unit_id, ..] = shown(taken, 2)
        as "the visitor is shown each unit"
      #(state, unit_id)
    })
  let #(state, owner_left) = spawns.leave(state:, at_ms: 8000, connection: 1)
  assert sent_to(owner_left, 2) == [] as "the owner's leave takes nothing"
  // The owner's new login comes before the old one's late leave.
  let #(state, _) = spawns.join(state:, at_ms: 9000, connection: 3, x: 0.0)
  let #(state, _) = spawns.join(state:, at_ms: 10_000, connection: 4, x: 0.0)
  let #(state, old_left) = spawns.leave(state:, at_ms: 11_000, connection: 3)
  assert sent_to(old_left, 2) == [] as "an old login takes nothing"
  let #(state, visitor_left) =
    spawns.leave(state:, at_ms: 12_000, connection: 2)
  assert sent_to(visitor_left, 4) == [] as "a visitor takes nothing"
  let #(state, _) = spawns.leave(state:, at_ms: 13_000, connection: 4)
  let #(_, after) = spawns.join(state:, at_ms: 14_000, connection: 5, x: 0.0)
  assert shown(after, 5) == [] as "the last player's leave takes them all"
  assert list.length(units) == 3
}

pub fn an_old_view_neither_takes_down_nor_brings_back_a_prop_test() {
  use <- owned_test.run(5000)
  let state = joined(started(), 6000, [1, 2])
  let #(state, first) =
    reports(state:, at_ms: 7000, connection: 1, for: at(0.0))
  let one = stood_as(first)
  let #(crated, crate) =
    changed(state:, at_ms: 8000, connection: 1, placed: [], gone: [decor_id])
  assert sent_to(crate, 1) == [unseen(one)]
  assert list.filter(sent_to(crate, 2), string.starts_with(_, "Objects "))
    == [unseen(one)]

  // The visitor's client has not read the change and reports the decor where it was.
  let #(_, late) =
    reports(state: crated, at_ms: 9000, connection: 2, for: at(0.0))
  assert prop_sends(late) == [] as "a crated decor is not brought back"

  let #(placed, _) =
    changed(
      state: crated,
      at_ms: 9000,
      connection: 1,
      placed: [decor_id],
      gone: [],
    )
  let #(placed, again) =
    reports(state: placed, at_ms: 10_000, connection: 1, for: at(1.0))
  let two = stood_as(again)
  let #(_, visitor) =
    reports(state: placed, at_ms: 11_000, connection: 2, for: at(1.0))
  assert prop_sends(visitor) == [#(2, stood(two))]
    as "placed again it stands, and the visitor's late read keeps it"

  let #(empty, _) = spawns.leave(state: crated, at_ms: 9000, connection: 1)
  let #(empty, _) = spawns.leave(state: empty, at_ms: 10_000, connection: 2)
  let #(entered, _) =
    spawns.join(state: empty, at_ms: 11_000, connection: 3, x: 0.0)
  let #(_, fresh) =
    reports(state: entered, at_ms: 12_000, connection: 3, for: at(0.0))
  let three = stood_as(fresh)
  assert prop_sends(fresh) == [#(3, seen(three)), #(3, stood(three))]
    as "the plot emptied between: the map holds no id gone"
}

pub fn a_player_who_enters_sees_the_props_that_stand_test() {
  use <- owned_test.run(5000)
  let state = joined(started(), 6000, [1, 2])
  let #(state, first) = stands(state:, at_ms: 7000, connection: 1)
  let unit_id = stood_as(first)
  let #(state, _) = spawns.leave(state:, at_ms: 8000, connection: 1)
  let #(_, entered) = spawns.join(state:, at_ms: 9000, connection: 3, x: 0.0)
  assert sent_to(entered, 3) == [seen(unit_id)]
    as "the unit the owner stood is there with the owner gone"
}

pub fn many_props_go_in_one_notice_for_each_player_test() {
  use <- owned_test.run(5000)
  let ids = list.map([1, 2, 3, 4, 5, 6, 7, 8], int.add(decor_id, _))
  let state = joined(started(), 6000, [1, 2])
  let #(state, units) =
    list.map_fold(ids, state, fn(state, id) {
      let #(state, taken) =
        stands_as(
          state:,
          at_ms: 7000,
          connection: 1,
          decor_id: id,
          creature_id: Creature2Id(65_812),
        )
      let assert [unit_id, ..] = shown(taken, 1) as "each prop is a unit"
      #(state, unit_id)
    })
  let #(_, crated) =
    changed(state:, at_ms: 8000, connection: 1, placed: [], gone: ids)
  list.each([1, 2], fn(connection) {
    let assert [notice] =
      list.filter(sent_to(crated, connection), string.starts_with(_, "Objects "))
      as "one notice for each player"
    assert string.starts_with(notice, "Objects unseen ")
    assert string.split(notice, " ")
      |> list.filter_map(int.parse)
      |> list.sort(int.compare)
      == list.sort(units, int.compare)
      as "with every unit"
  })
}

pub fn a_change_of_the_plot_reaches_every_player_on_it_but_the_owner_test() {
  use <- owned_test.run(5000)
  let state = joined(started(), 6000, [1, 2, 3])
  let #(state, told) =
    changed(state:, at_ms: 7000, connection: 1, placed: [5, 6], gone: [7])
  assert prop_sends(told)
    == [
      #(2, "Plot changed placed 5,6 gone 7"),
      #(3, "Plot changed placed 5,6 gone 7"),
    ]
  let #(state, _) = spawns.leave(state:, at_ms: 8000, connection: 1)
  let #(_, late) =
    changed(state:, at_ms: 9000, connection: 1, placed: [5], gone: [])
  assert prop_sends(late) == [] as "a unit that left changes nothing"
}

pub fn a_replaced_house_takes_its_doors_down_and_none_of_it_stands_again_test() {
  use <- owned_test.run(5000)
  // A decor and the two doors of residence 9's house, plug 295, then plug 296 in its place.
  let outside = 9
  let inside = 0x8000000000000009
  let old = map_message.DoorOf(plug_item_id: 295)
  let new = map_message.DoorOf(plug_item_id: 296)
  let door = fn(state, at_ms, connection, id, of) {
    stands_for_as(
      state:,
      at_ms:,
      connection:,
      decor_id: id,
      creature_id: Creature2Id(65_812),
      for: of,
    )
  }
  let house = fn(state, at_ms, plug_item_id, gone) {
    saved_change(
      state:,
      at_ms:,
      connection: 1,
      change: map_answer.PlotChange(
        placed: [],
        gone:,
        house: map_answer.HouseNow(plug_item_id:),
      ),
    )
  }
  let objects = fn(taken, connection) {
    list.filter(sent_to(taken, connection), string.starts_with(_, "Objects "))
  }
  let state = joined(started(), 6000, [1, 2])
  let #(state, first) =
    reports(state:, at_ms: 7000, connection: 1, for: at(0.0))
  let #(state, one) = door(state, 7100, 1, outside, old)
  let #(state, two) = door(state, 7200, 1, inside, old)
  let units = list.map([first, one, two], stood_as)
  let #(replaced_state, told) = house(state, 8000, Some(296), [decor_id])
  list.each([1, 2], fn(connection) {
    let assert [notice] = objects(told, connection)
      as "one notice for each player"
    assert string.starts_with(notice, "Objects unseen ")
    assert string.split(notice, " ")
      |> list.filter_map(int.parse)
      |> list.sort(int.compare)
      == list.sort(units, int.compare)
      as "with the crated decor and both doors"
  })
  // The visitor's client has not read the change and reports the old door late.
  let #(after, late) = door(replaced_state, 9000, 2, outside, old)
  assert prop_sends(late) == [] as "a door of the house that is gone"
  // A change of the decor alone says nothing of the house.
  let #(after, _) =
    changed(state: after, at_ms: 9100, connection: 1, placed: [5], gone: [])
  let #(after, late) = door(after, 9200, 2, inside, old)
  assert prop_sends(late) == [] as "the map still holds the standing house"
  let #(after, fresh) = door(after, 9300, 2, outside, new)
  let unit_id = stood_as(fresh)
  assert sent_to(fresh, 1) == [seen(unit_id), stood_for(outside, unit_id)]
    as "the new house's door stands"
  // With no house at all, no door stands.
  let #(none, _) = house(after, 9400, None, [])
  let #(_, late) = door(none, 9500, 2, inside, new)
  assert prop_sends(late) == [] as "no house stands"
  // The plot emptied: the map holds no house, so the old plug's door stands again.
  let #(empty, _) = spawns.leave(state: after, at_ms: 10_000, connection: 1)
  let #(empty, _) = spawns.leave(state: empty, at_ms: 10_100, connection: 2)
  let #(entered, _) =
    spawns.join(state: empty, at_ms: 11_000, connection: 3, x: 0.0)
  let #(_, again) = door(entered, 12_000, 3, outside, old)
  let unit_id = stood_as(again)
  assert prop_sends(again)
    == [#(3, seen(unit_id)), #(3, stood_for(outside, unit_id))]
}
