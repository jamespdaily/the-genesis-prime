//// A death in a dungeon, by the unit's own rule (`genesis_prime/unit/life/life`). Expected
//// values come from these places.
//// - `opcode.0x1b3`: the window's choices are GameLib.RezType flags, 1 Wake Here, 2
////   Holocrypt and 32 Exit Instance. `opcode.0x15a`: the choice the player sends back is
////   one of those values, and the client does not check that it was offered.
//// - `opcode.0x1b3.exit_instance`: flag 32 alone shows the button, in any world.
////   The client's Lua documentation says the option leaves an instance
////   (`UI/LuaDocData/data.xml`, Id 14555).
//// - A built dungeon offers the Holocrypt, which goes to its start, and Exit Instance,
////   which goes to its return place; a dungeon not built has no return place. No Wake
////   Here in a dungeon: this project's marked guess.
//// - `World 1336`: the Ruins of Kel Voreth, and `World 1263`: Skullcano, built dungeons.
////   `World 3009`: a dungeon not built. Worlds 22, 1229 (housing) and 3460 are no dungeons.
//// - `WorldLocation2 40297`: the start of World 1336. `WorldLocation2 24997`: its return
////   place, in World 22.
//// - `World 1232`: Infestation, a built expedition with one entrance for each faction,
////   `Faction2` 167 (Exile) and 166 (Dominion). `WorldLocation2 16585` (World 51) and
////   `28998` (World 22): their return places, this project's guess. `Creature2.22806`: its
////   exit.

import character/world_entry_support
import genesis_prime/character/message as character_message
import genesis_prime/data/message/choose_resurrection.{ChooseResurrection}
import genesis_prime/data/message/resurrection_window
import genesis_prime/data/table/id.{Creature2Id, Faction2Id, UnitRaceId}
import genesis_prime/data/world/spawn_id.{SpawnId}
import genesis_prime/data/world/start_place.{type Place}
import genesis_prime/data/world/target_group
import genesis_prime/map/message as map_message
import genesis_prime/platform/socket/frame.{Frame}
import genesis_prime/platform/step/step.{LogWarning}
import genesis_prime/shared/quest/objective_event
import genesis_prime/unit/life/life
import genesis_prime/unit/life/life_effect
import genesis_prime/unit/life/player_life
import genesis_prime/unit/movement/movement
import genesis_prime/unit/out.{type Out}
import genesis_prime/unit/player/objective
import genesis_prime/unit/start as unit_start
import genesis_prime/unit/state as unit_state
import genesis_prime/unit/tell as unit_tell
import gleam/int
import gleam/list
import gleam/option.{None, Some}
import root/unit_take_support
import support/house_door_support
import support/place_support
import support/quest_plan_support
import tools/owned_test
import unit/life/player_life_support

/// 0x15a's choices.
const wake_here = 1

const holocrypt = 2

const exit_instance = 32

/// A place far inside the dungeon.
fn deep_inside() -> Place {
  place_support.at(
    world_id: 1336,
    world_zone_id: 1662,
    x: 400.0,
    y: -870.0,
    z: 300.0,
  )
}

/// A dead player of level 22 whose body lies at `place`, as it is after a relog there.
fn dead_at(place place: Place) -> unit_state.State {
  let unit = unit_take_support.entered_as(class_id: 4, level: 22)
  unit_state.State(
    ..unit,
    entered_at: place,
    movement: movement.entered(place:),
    life: player_life_support.dead(),
  )
}

/// A dead player whose body lies in the world.
fn dead_in(world_id world_id: Int) -> unit_state.State {
  dead_at(place: place_support.at(
    world_id:,
    world_zone_id: 0,
    x: 0.0,
    y: 0.0,
    z: 0.0,
  ))
}

/// Whether the out tells the map that the player's life changed.
fn tells_life(out out: Out) -> Bool {
  case out {
    out.TellMap(request:) ->
      case unit_tell.told_to_the_map(request:) {
        Ok(map_message.LifeChanged(..)) -> True
        _ -> False
      }
    _ -> False
  }
}

fn chose(
  unit unit: unit_state.State,
  choice choice: Int,
) -> #(unit_state.State, List(Out)) {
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

/// The choices of the window the unit writes for its dead player.
fn offered(unit: unit_state.State) -> Int {
  let assert [out.Write(Frame(body:, ..))] =
    life_effect.life_effects(
      entered: unit,
      unit_settings: world_entry_support.unit_settings(),
      now: world_entry_support.now(),
      effects: [
        player_life.ToClient(player_life.OwnResurrectionWindow(dead: True)),
      ],
    )
  let assert Ok(window) = resurrection_window.decode(body)
  window.choices
}

/// The place the unit asks its character to move to.
fn moved_to(outs: List(Out)) -> Place {
  let assert Ok(out.ToCharacter(character_message.MapChange(
    move: character_message.Move(place:, ..),
    ..,
  ))) = list.last(outs)
    as "the move is the last thing the unit does"
  place
}

pub fn a_death_offers_the_choices_of_its_world_test() -> Nil {
  use <- owned_test.run(30_000)
  // Each row: the World the body lies in and the offered byte.
  let offers = [
    #(1336, holocrypt + exit_instance),
    #(1263, holocrypt + exit_instance),
    #(1232, holocrypt + exit_instance),
    #(3009, holocrypt),
    #(22, wake_here + holocrypt),
    #(1229, wake_here + holocrypt),
    #(3460, wake_here + holocrypt),
  ]
  list.each(offers, fn(row) {
    let #(world_id, expected) = row
    assert offered(dead_in(world_id:)) == expected
      as { "the choices of World " <> int.to_string(world_id) }
  })

  // Each row: the World and a choice its window did not offer.
  let refused = [#(1336, wake_here), #(22, exit_instance)]
  list.each(refused, fn(row) {
    let #(world_id, choice) = row
    let unit = dead_in(world_id:)
    let #(after, outs) = chose(unit:, choice:)
    assert after == unit
      as { "World " <> int.to_string(world_id) <> " changes nothing" }
    let assert [out.Log(level: LogWarning, ..)] = outs
  })

  let #(after, _) = chose(unit: dead_in(world_id: 3460), choice: wake_here)
  assert player_life.state(after.life) == player_life.Alive
}

pub fn the_holocrypt_of_a_dungeon_goes_to_its_start_test() -> Nil {
  use <- owned_test.run(30_000)
  let #(after, outs) =
    chose(unit: dead_at(place: deep_inside()), choice: holocrypt)
  assert player_life.state(after.life) == player_life.Alive
  assert moved_to(outs) == quest_plan_support.place_of(location_id: 40_297)
}

pub fn exit_instance_goes_to_the_dungeons_return_place_test() -> Nil {
  use <- owned_test.run(30_000)
  let #(_, woken) = chose(unit: dead_in(world_id: 3460), choice: wake_here)
  assert list.any(woken, tells_life) as "a Wake Here tells the map the life"

  let #(after, outs) =
    chose(unit: dead_at(place: deep_inside()), choice: exit_instance)
  assert player_life.state(after.life) == player_life.Alive
  let assert [move] =
    list.filter_map(outs, fn(written) {
      case written {
        out.ToCharacter(character_message.MapChange(move:, ..)) -> Ok(move)
        _ -> Error(Nil)
      }
    })
    as "one change of map"
  let assert character_message.Move(place:, health: None, ..) = move
    as "the join is at full health"
  assert place == quest_plan_support.place_of(location_id: 24_997)
  assert !list.any(outs, tells_life) as "the leave follows at once"

  // An expedition with an entrance for each faction returns each beside its own.
  list.each([#(167, 16_585), #(166, 28_998)], fn(row) {
    let #(faction_id, location_id) = row
    let why = "Faction2 " <> int.to_string(faction_id)
    let back = quest_plan_support.place_of(location_id:)
    let dead = of_faction(dead_in(world_id: 1232), faction_id:)
    let #(_, outs) = chose(unit: dead, choice: exit_instance)
    assert moved_to(outs) == back as why
    // By the exit creature, the living player leaves for the same place.
    let alive = of_faction(standing_in(world_id: 1232), faction_id:)
    let #(leaving, _) = used_exit(alive, creature_id: 22_806)
    assert leaving.departing == Some(back) as why
  })
}

fn of_faction(
  unit: unit_state.State,
  faction_id faction_id: Int,
) -> unit_state.State {
  unit_state.State(
    ..unit,
    identity: unit_start.Identity(..unit.identity, faction_id:),
  )
}

/// A living player of level 22 in the world.
fn standing_in(world_id world_id: Int) -> unit_state.State {
  let dead = dead_in(world_id:)
  unit_state.State(
    ..dead,
    life: unit_take_support.entered_as(class_id: 4, level: 22).life,
  )
}

/// The unit after its cast used the object of `creature_id`.
fn used_exit(
  unit unit: unit_state.State,
  creature_id creature_id: Int,
) -> #(unit_state.State, List(Out)) {
  let target =
    target_group.Unit(
      creature_id: Creature2Id(creature_id),
      faction_id: Faction2Id(219),
      unit_race_id: UnitRaceId(0),
      set_id: 0,
    )
  objective.used(
    entered: unit,
    unit_settings: world_entry_support.unit_settings(),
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

/// A dead player on its plot (World 1229) whose body lies at `body`, in a stay that began at
/// `began`.
fn dead_on_a_plot(body body: Place, began began: Place) -> unit_state.State {
  unit_state.State(..dead_at(place: body), entered_at: began)
}

/// HousingPropertyInfo 35's place is the arrival place of the plot. Inside places are far below
/// the plot's ground, -715, and a house replaced since the stay began is no longer there.
pub fn the_holocrypt_on_a_plot_goes_to_the_arrival_place_test() -> Nil {
  use <- owned_test.run(30_000)
  let arrival = world_entry_support.skyplot_place()
  let door = house_door_support.house_295().inside
  let at = fn(y) { start_place.moved(place: arrival, x: door.x, y:, z: door.z) }
  [
    #(at(-814.75), at(-814.75), "died inside"),
    #(at(-708.95), at(-867.7), "died after a replace"),
  ]
  |> list.each(fn(row) {
    let #(body, began, reason) = row
    let #(_, outs) =
      chose(unit: dead_on_a_plot(body:, began:), choice: holocrypt)
    assert moved_to(outs) == arrival as reason
  })
}
