//// A player in the world for tests of the moves into and out of a dungeon's copies: the
//// character's rule, the maps it stands in and the groups it is told of. The expected values are
//// each test's.

import character/world_entry_support
import genesis_prime/character/character
import genesis_prime/character/character_ask
import genesis_prime/character/character_out.{type Out, AskMap, Joins, ToUnit}
import genesis_prime/character/character_settings.{type Rules}
import genesis_prime/character/group/group
import genesis_prime/character/message as character_message
import genesis_prime/data/message/choose_resurrection.{ChooseResurrection}
import genesis_prime/data/world/spawn_id.{SpawnId}
import genesis_prime/data/world/start_place.{type Place}
import genesis_prime/map/message as map_message
import genesis_prime/platform/address/map_id.{type MapId, MapId}
import genesis_prime/platform/groups/finder_rule
import genesis_prime/platform/groups/groups_rule.{
  type Delivery, type Identity, Addressed,
}
import genesis_prime/platform/store/store
import genesis_prime/shared/quest/objective_event
import genesis_prime/shared/unit/unit_facts.{type Facts}
import genesis_prime/unit/input as unit_input
import genesis_prime/unit/life/life
import genesis_prime/unit/message as unit_message
import genesis_prime/unit/movement/movement
import genesis_prime/unit/out as unit_out
import genesis_prime/unit/player/objective
import genesis_prime/unit/state as unit_state
import genesis_prime/unit/unit_settings.{type UnitSettings}
import gleam/list
import gleam/option.{None, Some}
import root/unit_take_support
import support/character_rule_driver_support.{type Player} as driver
import support/facts_support
import support/friendship_support
import support/groups_rule_support as groups
import support/place_support
import support/public_event_support
import support/quest_plan_support
import unit/life/player_life_support

/// The player of these tests in the world, with its identity to the groups.
pub type Scene {
  Scene(player: Player, rules: Rules, me: Identity, state: character.State)
}

pub fn new_scene() -> Scene {
  let #(player, rules) = driver.a_medic_at(level: 22)
  let me =
    groups_rule.Identity(
      realm_id: friendship_support.realm(),
      character_id: store.character_id_number(
        player.character.loaded.character_id,
      ),
    )
  Scene(player:, rules:, me:, state: player.character)
}

pub fn steps(
  scene: Scene,
  messages: List(character_message.Message),
) -> #(Scene, List(Out)) {
  let #(state, outs) =
    driver.steps(state: scene.state, rules: scene.rules, messages:)
  #(Scene(..scene, state:), outs)
}

pub fn own_copy(scene: Scene) -> MapId {
  MapId(world_id: 1336, instance: scene.me.character_id)
}

pub fn group_copy(number: Int) -> MapId {
  MapId(world_id: 1336, instance: -number)
}

/// The player arrives in `map`.
pub fn arrives(scene: Scene, map: MapId) -> Scene {
  steps(scene, [
    character_message.GroupEntered(own_realm: scene.me.realm_id, map:),
  ]).0
}

pub fn delivery(scene: Scene, delivery: Delivery) -> character_message.Message {
  character_message.GroupDelivered(Addressed(to: scene.me, delivery:))
}

/// What the outs ask the groups service's finder, in order.
pub fn asked_of_the_finder(outs: List(Out)) -> List(finder_rule.Ask(Identity)) {
  list.filter_map(outs, fn(out) {
    case out {
      character_out.Grouped(effect: group.TellGroups(
        message: groups_rule.Message(command: groups_rule.Finds(ask:, ..), ..),
        ..,
      )) -> Ok(ask)
      _ -> Error(Nil)
    }
  })
}

/// The service's word that the player is in the group `number` that `leader` leads.
pub fn joined(scene: Scene, number: Int, leader: Identity) -> Delivery {
  let me =
    groups_rule.Member(
      ..groups.leader(1),
      card: groups_rule.Card(..groups.card(1), identity: scene.me),
    )
  groups.joined(number:, leader:, members: [me, groups.member(2)])
}

pub fn in_group(scene: Scene, number: Int, leader: Identity) -> Scene {
  steps(scene, [delivery(scene, joined(scene, number, leader))]).0
}

/// The player arrives in `map` in the group 9 it leads, which is matched for Kel Voreth.
pub fn matched(scene: Scene, map: MapId) -> Scene {
  let scene = arrives(scene, map) |> in_group(9, scene.me)
  let shown = groups_rule.Finder(notice: finder_rule.MatchShown(11))
  steps(scene, [delivery(scene, shown)]).0
}

pub fn facts(dead dead: Bool) -> Facts {
  let facts = facts_support.none()
  unit_facts.Facts(..facts, life: unit_facts.OwnLife(..facts.life, dead:))
}

/// The move the unit asks its character for, to `place`.
pub fn map_change(scene: Scene, place: Place) -> character_message.Message {
  character_message.MapChange(
    from: scene.state.unit,
    move: character_message.Move(
      place:,
      health: Some(100),
      told: None,
      kind: character_message.Ordered,
    ),
  )
}

pub fn leaves(outs: List(Out)) -> Int {
  list.count(outs, fn(out) {
    case out {
      AskMap(message: map_message.Leave(..), ..) -> True
      _ -> False
    }
  })
}

/// The leave's answer and the old unit's end: the places the outs join.
pub fn ended(scene: Scene) -> #(Scene, List(Place)) {
  let unit = scene.state.unit
  let #(scene, outs) =
    steps(scene, [
      character_message.Answered(outcome: character_ask.Mapped(
        answer: map_message.Left,
      )),
      driver.unit_ended(unit),
    ])
  #(
    scene,
    list.filter_map(outs, fn(out) {
      case out {
        Joins(place:, ..) -> Ok(place)
        _ -> Error(Nil)
      }
    }),
  )
}

/// The order to the unit to move its player outside.
pub fn orders_move_out(scene: Scene, outs: List(Out)) -> Bool {
  list.contains(outs, ToUnit(unit_message.MovedOut(from: scene.state.address)))
}

/// Kel Voreth's start, `WorldLocation2 40297` (a marked guess).
pub fn start_place() -> Place {
  quest_plan_support.place_of(location_id: 40_297)
}

/// Kel Voreth's return place, `WorldLocation2 24997`.
pub fn return_place() -> Place {
  quest_plan_support.place_of(location_id: 24_997)
}

/// A place far inside Kel Voreth.
pub fn deep_inside() -> Place {
  place_support.at(
    world_id: 1336,
    world_zone_id: 1662,
    x: 400.0,
    y: -870.0,
    z: 300.0,
  )
}

/// The unit of a player of level 22 that stands at `place`, as it is after a relog there,
/// alive or dead.
pub fn unit_at(place place: Place, dead dead: Bool) -> unit_state.State {
  let unit = unit_take_support.entered_as(class_id: 4, level: 22)
  unit_state.State(
    ..unit,
    entered_at: place,
    movement: movement.entered(place:),
    life: case dead {
      True -> player_life_support.dead()
      False -> unit.life
    },
  )
}

/// The Holocrypt's choice of the resurrection window (`opcode.0x15a`).
pub const holocrypt = 2

/// What the unit does with its player's choice of the resurrection window (`opcode.0x15a`).
pub fn chose(
  unit unit: unit_state.State,
  choice choice: Int,
) -> #(unit_state.State, List(unit_out.Out)) {
  life.life_message(
    entered: unit,
    unit_settings: world_entry_support.unit_settings(),
    now: world_entry_support.now(),
    chosen: ChooseResurrection(
      unit_id: unit.unit_id,
      choice:,
      caster_unit_id: 0,
    ),
  )
}

/// What the unit does with its character's word to move it out.
pub fn moved_out(
  unit unit: unit_state.State,
) -> #(unit_state.State, List(unit_out.Out)) {
  unit_take_support.take(
    state: unit,
    input: unit_input.FromCharacter(unit_message.MovedOut(from: unit.character)),
  )
}

/// The unit after its cast used the object of `creature_id`.
pub fn used_object(
  unit unit: unit_state.State,
  creature_id creature_id: Int,
) -> #(unit_state.State, List(unit_out.Out)) {
  used_object_over(
    unit:,
    unit_settings: world_entry_support.unit_settings(),
    creature_id:,
  )
}

/// `used_object` over the unit settings of the test's own.
pub fn used_object_over(
  unit unit: unit_state.State,
  unit_settings unit_settings: UnitSettings,
  creature_id creature_id: Int,
) -> #(unit_state.State, List(unit_out.Out)) {
  let target = public_event_support.creature(creature_id, 219)
  objective.used(
    entered: unit,
    unit_settings:,
    now: world_entry_support.now(),
    target:,
    event: objective_event.Used(
      target:,
      checklist_index: 0,
      unit: objective_event.SpawnedUnit(unit_id: 5, spawn_id: SpawnId(5)),
      by_item: False,
    ),
  )
}

/// The moves the unit asks its character for among `outs`.
pub fn moves_asked(
  outs outs: List(unit_out.Out),
) -> List(character_message.Move) {
  list.filter_map(outs, fn(out) {
    case out {
      unit_out.ToCharacter(character_message.MapChange(move:, ..)) -> Ok(move)
      _ -> Error(Nil)
    }
  })
}

/// Where the unit's last word to its character asks it to move.
pub fn moved_to(outs outs: List(unit_out.Out)) -> Place {
  let assert Ok(unit_out.ToCharacter(character_message.MapChange(
    move: character_message.Move(place:, ..),
    ..,
  ))) = list.last(outs)
    as "the move is the last thing the unit does"
  place
}
