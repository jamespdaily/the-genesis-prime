//// What a load tool's walkers join the map with. A walker is a process of the tool's node that
//// is a connection in the server's registry and is its own unit: the map starts no unit process
//// for its join, and the walker takes what the map sends its unit's address as the unit's process
//// would (`walkers_are_their_units`), so a tool measures the map and the creatures with no
//// player's rules in between. The server's own units are what `load_moves` and `load_wait`
//// measure, through the real protocol.

import genesis_prime/character/ability/limited_action_set
import genesis_prime/character/quest/quest_log
import genesis_prime/data/table/id.{ClassId, RaceId}
import genesis_prime/data/table/loader/store as table_store
import genesis_prime/data/world/start_place.{type Place}
import genesis_prime/map/message as map_message
import genesis_prime/platform/group_registry
import genesis_prime/platform/service/service
import genesis_prime/platform/socket/registry
import genesis_prime/platform/step/step
import genesis_prime/root/server
import genesis_prime/shared/combat/ability_charges
import genesis_prime/shared/item/gear
import genesis_prime/shared/player/character_address.{CharacterAddress}
import genesis_prime/shared/spell/sprint as sprint_rule
import genesis_prime/shared/unit/copy.{Bars, Quests, Revisions}
import genesis_prime/unit/registry as unit_registry
import genesis_prime/unit/start.{
  type UnitStart, ArrivesFromPlay, Identity, UnitStart,
}
import gleam/dict
import gleam/option.{None}
import gleam/result
import gleam/set

/// The start a walker's join carries: nobody starts a unit from it, so it names the character
/// and the place and holds nothing else.
pub fn start(
  place place: Place,
  tables tables: table_store.Tables,
) -> UnitStart {
  let quest_view = quest_log.view(log: quest_log.empty())
  UnitStart(
    character: CharacterAddress(play: 1),
    identity: Identity(
      race_id: RaceId(value: 0),
      class_id: ClassId(value: 0),
      faction_id: 166,
      gender: 0,
    ),
    arrival: ArrivesFromPlay,
    place:,
    return_place: None,
    saved_health: None,
    moving: False,
    hidden: set.new(),
    bind_held: False,
    bars: Bars(
      held_tiers: [],
      held_amps: [],
      bar: [],
      open_sets: limited_action_set.open_sets_of(opened: []),
    ),
    quests: Quests(view: quest_view, held_buttons: set.new()),
    items: [],
    schematics: set.new(),
    tradeskill_tiers: dict.new(),
    achievements: dict.new(),
    generic_unlocks: set.new(),
    looks: set.new(),
    gear: gear.of_items(tables:, items: [], level: 1),
    path: 0,
    revisions: Revisions(
      bars: 0,
      level: 0,
      quests: 0,
      items: 0,
      gear: 0,
      path: 0,
      title: 0,
      body: 0,
      guild: 0,
      tradeskills: 0,
      achievements: 0,
      group: 0,
      pvp_flag: 0,
    ),
    move_seq: 0,
    report_seq: 0,
    unrelayed_logged: set.new(),
    sprint_setting: sprint_rule.sprint_setting,
    charges: ability_charges.new(),
    collected: [],
    camping: False,
    seed: <<0>>,
    group_id: 0,
    stay: 1,
  )
}

/// The settings with the map's start of a unit replaced: a launch makes the walker that holds the
/// launch's connection a member of the unit's group at the launch's address, so what the map
/// sends the unit reaches the walker, and no unit process starts.
pub fn walkers_are_their_units(
  settings settings: server.Settings,
) -> server.Settings {
  server.Settings(
    ..settings,
    world: server.World(..settings.world, maps_reach: fn(reach) {
      service.Reach(..reach, start_unit: fn(outgoing) {
        walker_started(settings:, outgoing:)
      })
    }),
  )
}

/// The walker that holds the launch's connection joined to the unit group at the launch's
/// address, or the reason no unit started.
fn walker_started(
  settings settings: server.Settings,
  outgoing outgoing: map_message.Outgoing,
) -> Result(Nil, service.StartChildError) {
  use launch <- result.try(
    server.unit_launch(outgoing:)
    |> result.replace_error(service.SupervisorNotRunning),
  )
  use walker <- result.map(
    registry.find(settings.registry, launch.link)
    |> result.replace_error(service.SupervisorNotRunning),
  )
  group_registry.join(
    unit_registry.scope(settings.world.units),
    step.Unit(address: launch.placement.address),
    walker,
  )
}
