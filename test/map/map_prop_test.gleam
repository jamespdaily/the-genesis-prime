//// The props of the decor a residence's owner has standing (`genesis_prime/map/map`,
//// `StandProp` and `RemoveProp`), run as the pure rule it is: inputs in, new state and effects
//// out. Expected values come from these places.
//// - `0x1404ca550`: the client links a unit and its decor in either order, by the unit id, so a
////   unit keeps its id while it stands.
//// - `0x1404550d0`: the client sends the all-zero 0x037E itself when a chair's unit is destroyed
////   under its sitter.
//// - The map's own rules: a prop is kept under its owner's unit address, so an old login's late
////   leave takes only its own props.
//// - Creature2 65812 is the chair of decor 49.

import genesis_prime/data/table/id.{Creature2Id}
import genesis_prime/map/map.{type State}
import genesis_prime/map/message as map_message
import genesis_prime/platform/step/step.{type QuietServiceStep, OwnEvent, Told}
import gleam/int
import gleam/list
import gleam/option
import gleam/order
import gleam/string
import map/map_support
import shared/creature/spawn_support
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
  tells(
    state:,
    at_ms:,
    told: map_message.StandProp(
      unit: map_support.unit(state:, connection:),
      prop: map_message.Prop(
        decor_id:,
        creature_id: Creature2Id(65_812),
        place: place_support.at(
          world_id: 3460,
          world_zone_id: spawn_support.warfare_woods,
          x: 0.0,
          y: 0.0,
          z: 0.0,
        ),
        link: option.Some(map_message.WorldLink(
          world_object_id: decor_id,
          world_socket_id: house_socket,
        )),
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
  })
}

/// The unit id the step's `PropStood` names.
fn stood_as(taken: QuietServiceStep(map_message.Outgoing)) -> Int {
  let assert [unit_id] =
    list.filter_map(spawns.player_sends(taken), fn(sent) {
      case string.split(sent.1, " ") {
        ["Prop", _, "stood", unit_id] -> int.parse(unit_id)
        _ -> Error(Nil)
      }
    })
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
  "Prop " <> int.to_string(decor_id) <> " stood " <> int.to_string(unit_id)
}

pub fn an_owner_who_leaves_takes_their_props_and_an_old_logins_leave_keeps_the_new_ones_test() {
  use <- owned_test.run(5000)
  let state = started()
  let #(state, _) = spawns.join(state:, at_ms: 6000, connection: 1, x: 0.0)
  let #(state, first) = stands(state:, at_ms: 7000, connection: 1)
  let old = stood_as(first)
  assert list.sort(prop_sends(first), by_text)
    == list.sort([#(1, seen(old)), #(1, stood(old))], by_text)
    as "the owner sees the unit and is told which it is"
  let #(state, _) = spawns.join(state:, at_ms: 8000, connection: 2, x: 0.0)
  let #(state, second) = stands(state:, at_ms: 9000, connection: 2)
  let new = stood_as(second)
  assert new != old as "each login's prop is its own unit"
  let #(state, left) = spawns.leave(state:, at_ms: 10_000, connection: 1)
  assert prop_sends(left) == [#(2, unseen(old))]
    as "the old login's leave takes its prop and no other"
  // A player who joins now sees the new one alone.
  let #(state, joined) =
    spawns.join(state:, at_ms: 11_000, connection: 3, x: 0.0)
  assert list.filter(prop_sends(joined), fn(sent) { sent.0 == 3 })
    == [#(3, seen(new))]
  // A tell of the player that left is of nobody.
  let #(_, late) = stands(state:, at_ms: 12_000, connection: 1)
  assert prop_sends(late) == [] as "a unit that left stands nothing"
}

fn by_text(first: #(Int, String), second: #(Int, String)) {
  int.compare(first.0, second.0)
  |> order.break_tie(string.compare(first.1, second.1))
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
  let #(state, second) = stands(state:, at_ms: 8000, connection: 1)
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

/// A house door's unit, as the character asks for it: the door's id as the decor id, Creature2
/// 72338, claiming the pair of that id and the house plot's WorldSocket.
fn stands_door(
  state state: State,
  at_ms at_ms: Int,
  connection connection: Int,
  door_id door_id: Int,
) -> #(State, QuietServiceStep(map_message.Outgoing)) {
  tells(
    state:,
    at_ms:,
    told: map_message.StandProp(
      unit: map_support.unit(state:, connection:),
      prop: map_message.Prop(
        decor_id: door_id,
        creature_id: Creature2Id(72_338),
        place: place_support.at(
          world_id: 3460,
          world_zone_id: spawn_support.warfare_woods,
          x: 0.0,
          y: 0.0,
          z: 0.0,
        ),
        link: option.Some(map_message.WorldLink(
          world_object_id: door_id,
          world_socket_id: house_socket,
        )),
      ),
    ),
  )
}

pub fn an_old_logins_late_leave_keeps_the_new_logins_doors_test() {
  use <- owned_test.run(5000)
  // The two ids of residence 9's doors.
  let doors = [9, 0x8000000000000009]
  let stand_both = fn(state, at_ms, connection) {
    list.map_fold(doors, state, fn(state, door_id) {
      let #(state, taken) = stands_door(state:, at_ms:, connection:, door_id:)
      #(state, stood_as(taken))
    })
  }
  let state = started()
  let #(state, _) = spawns.join(state:, at_ms: 6000, connection: 1, x: 0.0)
  let #(state, old) = stand_both(state, 7000, 1)
  let #(state, _) = spawns.join(state:, at_ms: 8000, connection: 2, x: 0.0)
  let #(state, new) = stand_both(state, 9000, 2)
  let #(state, left) = spawns.leave(state:, at_ms: 10_000, connection: 1)
  assert list.sort(prop_sends(left), by_text)
    == list.sort(list.map(old, fn(unit) { #(2, unseen(unit)) }), by_text)
    as "the old login's leave takes its two doors and no other"
  let #(_, joined) = spawns.join(state:, at_ms: 11_000, connection: 3, x: 0.0)
  let seen_by_third =
    list.filter(prop_sends(joined), fn(sent) { sent.0 == 3 })
    |> list.flat_map(fn(sent) { string.split(sent.1, " ") |> list.drop(2) })
    |> list.filter_map(int.parse)
  assert list.sort(seen_by_third, int.compare) == list.sort(new, int.compare)
    as "the new login's doors stand"
}
