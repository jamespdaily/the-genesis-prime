//// The spawns a map stands creatures at: one spawn is one place a creature of the
//// client's Creature2 table stands at, with the values its 0x262 carries. The rows
//// come from the server's `spawn` table (genesis_prime/root/content/spawn), which holds
//// every place the world database records; this module is the pure part: the
//// client's checks of a row, the selection of the rows that start as fight
//// creatures, and the shape a world's spawns are kept in.
////
//// ```
//// the spawn table (one query, at start) ─▶ Row ─▶ load checks (the client's validity rules)
////                                                 ─▶ selection (who a player can attack or talk to)
////                                                 ─▶ Spawn, one WorldSpawns term for each world
//// a map's start    ─▶ reads its world's WorldSpawns: no copy, no query
//// a player's move  ─▶ spawn_cell.near ─▶ exact sight ─▶ the spawns it sees
//// ```
////
//// - **What starts.** A row of entity type 0 (NonPlayer, the unit type of message
////   0x262: `world_data.entity_type`, `0x140649e20`), faction 0 included (Neutral to
////   both player factions, `0x14045a950.faction_zero`), whose health
////   is not 0 (a captured 0 is not the health, by the rule below), and either
////   whose Creature2 row gives or receives a quest, or
////   that is not Friendly to both player factions and whose Creature2 row has no
////   portal link, or whose row names a taxi node or a ResourceConversionGroup (a converter, a
////   server choice: its window is where its conversions are made,
////   `Creature2.resourceConversionGroupId`) or that sells (a stored vendor row) and has no
////   portal link; a row with no stats is kept. The client marks a creature's quest kinds from
////   its own Creature2 row (`0x140479560.quest_kinds`, `0x1405a8d40`), so a quest creature stands
////   whatever else it links to. The client lets a player attack a Hostile or a
////   Neutral unit and not a Friendly one (`0x1403ad540`), and a faction's level to
////   a player faction walks the faction's parents (`0x140787760`, `0x140717560`,
////   Faction2Relationship). A creature that fights on sight (`combatant.fights_on_sight`: a
////   targetable creature a kill objective names, of Friendly To All, with no chosen faction
////   and no activate spell) is attackable and Hostile to both player factions in the shared
////   combat (`reach_of`), so it starts and its 0x262 keeps its faction. Every other row is
////   counted for the coverage measure.
//// - **Turrets that fight.** A row of entity type 13 (Turret) whose creature has a
////   creature_kind row of its own starts as a creature as a NonPlayer row does, with
////   its 0x262 of type 13 and no movement (`Spawn.unit_type`); one without such a
////   row stays a static object.
//// - **Destructibles.** A row of entity type 2 starts as a NonPlayer row does, with its
////   0x262 of type 2, no movement and no fight: it picks none, strikes nobody and is
////   struck and dies with a creature's health.
//// - **Plants.** A row of entity type 5 whose creature is a plant (`harvest_node.is_plant`)
////   starts as a `Plant`: sent as type 5, fought as a destructible is, and in an area's reach.
////   It needs no recorded health. Any other type 5 row is a harvest node.
//// - **Creatures placed with a map object.** A NonPlayer row whose `active_prop_id`
////   is not 0 starts as any NonPlayer row does, with run speed 0 and its link in
////   `Spawn.world_object_id`, and never moves (`creature_unit_type.can_move`).
//// - **Static objects.** A row of entity type 4, 8, 10, 11, 12, 13, 14, 19 or 32 is a
////   static object (genesis_prime/shared/creature/static_object), checked as a
////   NonPlayer row is and kept whatever its faction. Types 4, 8, 10, 11, 12, 14 and
////   19 carry the stats the row records and no other, since the client never
////   creates them dead (`0x140457bc5`); types 13 and 32 take a creature's level
////   and health by the rule below, and one whose health is then 0 is left out and counted,
////   since the client would create it dead (`0x140457bc5`, opcode.0x262.simple).
//// - **What fails the load.** A NonPlayer or static object row whose creature has no Creature2 row,
////   or fails the client's validity rules (`0x140485790`, `0x140483d20`), or whose
////   display is not in its creature's display group or has no Creature2DisplayInfo
////   row, or whose outfit has no Creature2OutfitInfo row: the client would drop the
////   0x262 or show no model.
//// - **The creature's values.** Level is the row's stat 10, or the creature's
////   `minLevel` for a row with none. Faction, base faction, display and outfit are
////   the row's own (`opcode.0x262.creature`): the client's weighted display pick
////   runs only for the spawns it makes itself (`0x1404846c0`).
//// - **Health.** The formula is property 7 + 14 x property 40 (Stamina), truncated, at the
////   level (`0x1404585c0`, `0x1404852b0`; the factor is no client table's: it is the one
////   the captured healths fit), Stamina counting up to 1,000,000 (`most_stamina`). A
////   difficulty of 0 takes Creature2Difficulty row 1 for these two properties alone. The maximum is the greater of the formula and the row's
////   captured stat 0 truncated (a retail record, `world_data.spawn_health`), and 0x262
////   sends it as property 7 (`opcode.0x262.creature`). A creature stands, and comes back,
////   at its maximum, but for one whose every captured health at its level is above 0 and
////   below 99.9% of the formula: it stands as captured, a marked guess that it is wounded. A
////   harvest node's health and maximum are its captured health, and so are a plant's; a plant
////   with none has the formula's.
//// - **A level outside its row's range** is kept and listed in an info line.
//// - **Who takes part in combat** (`Combat.fights`, `Combat.area_pickable`): a creature the
////   client draws as a lying body (`Creature2.uiFlags.bit8`), or one a player cannot target
////   (`Creature2.flags.bit0`) or that gives or receives a quest
////   (`creature_quest.gives_or_receives_quest`) with no attack row of its own, and that no
////   kill objective counts, does not fight; only the lying body is out of a player's area
////   (genesis_prime/data/world/combatant). Its faction's `hostile_to` and `attackable` are kept.
//// - **What a creature brings to a fight** (`Combat`) is worked out here with the rest of
////   its values: the hit radius of its display (Creature2DisplayInfo.hitRadius), whom it
////   may be attacked by (a faction level toward each player faction of 7 or less,
////   `0x1403ad540`) and its defence: deflect, critical deflect, glance and mitigation
////   from its CreatureLevel rows and its archetype, difficulty and tier multipliers
////   (`0x1404585c0`, `Creature2.73464.crit_deflect_glance`,
////   `Creature2.73464.mitigation`) through the rating formulas
////   (genesis_prime/shared/combat/rating). It also holds whom the creature fights on sight (a
////   faction level of 0 to 2 toward each player faction), its own attack, from its
////   kind's spell, the alternates it strikes with after it in turn, from the kind's other
////   auto-attacks, and its specials, each a spell of its kind's list with its gos and hold
////   from the plan (genesis_prime/shared/creature/creature_kind,
////   genesis_prime/unit/creature/creature_life `Attack`, `Special`). Each spell is checked for the
////   creature's difficulty by the one rule the kind load takes too
////   (genesis_prime/shared/creature/creature_attack `formulas`).

import genesis_prime/data/content/refusal.{type Refusal}
import genesis_prime/data/kind/creation_type
import genesis_prime/data/kind/objective_kind
import genesis_prime/data/message/damage_type
import genesis_prime/data/message/float32
import genesis_prime/data/table/creature2.{type Creature2}
import genesis_prime/data/table/creature2_arche_type
import genesis_prime/data/table/creature2_difficulty
import genesis_prime/data/table/creature2_display_group_entry
import genesis_prime/data/table/creature2_display_info
import genesis_prime/data/table/creature2_outfit_group_entry
import genesis_prime/data/table/creature2_outfit_info
import genesis_prime/data/table/creature2_override_properties
import genesis_prime/data/table/creature2_resist
import genesis_prime/data/table/creature2_tier
import genesis_prime/data/table/creature_level
import genesis_prime/data/table/game_formula
import genesis_prime/data/table/id.{
  type Creature2Id, type PrerequisiteId, type Spell4Id, type UnitProperty2Id,
  Creature2ArcheTypeId, Creature2DifficultyId, Creature2DisplayInfoId,
  Creature2Id, Creature2ResistId, Creature2TierId, CreatureLevelId, Faction2Id,
  InstancePortalId, PathMissionId, TradeskillId, UnitProperty2Id,
}
import genesis_prime/data/table/instance_portal
import genesis_prime/data/table/loader/store as table_store
import genesis_prime/data/table/path_mission
import genesis_prime/data/table/quest_objective
import genesis_prime/data/table/spell4
import genesis_prime/data/table/spell4_base
import genesis_prime/data/table/spell4_effects
import genesis_prime/data/table/tradeskill
import genesis_prime/data/table/unit_property2
import genesis_prime/data/table/world
import genesis_prime/data/world/checklist_index
import genesis_prime/data/world/combatant
import genesis_prime/data/world/dungeon_event
import genesis_prime/data/world/spawn_id.{
  type LoadedSpawns, type SpawnId, LoadedSpawns, SpawnId,
}
import genesis_prime/data/world/start_place.{type Place}
import genesis_prime/data/world/target_group
import genesis_prime/data/world/terrain.{type Ground}
import genesis_prime/platform/address/spawn_source.{
  type Duty, type Summoned, Summoned,
}
import genesis_prime/shared/combat/area
import genesis_prime/shared/combat/damage
import genesis_prime/shared/combat/forced_move
import genesis_prime/shared/combat/hit
import genesis_prime/shared/combat/hit_radius
import genesis_prime/shared/combat/rating.{type Formulas}
import genesis_prime/shared/combat/shield.{Regeneration}
import genesis_prime/shared/creature/boss_ability
import genesis_prime/shared/creature/creature_attack
import genesis_prime/shared/creature/creature_columns
import genesis_prime/shared/creature/creature_combat.{
  type Attack, type Attackable, type Combat, type Hostile, Attackable, Combat,
  Hostile,
}
import genesis_prime/shared/creature/creature_faction.{type Factions}
import genesis_prime/shared/creature/creature_kind.{type Kind, type Kinds}
import genesis_prime/shared/creature/creature_path
import genesis_prime/shared/creature/creature_quest
import genesis_prime/shared/creature/creature_set.{type Sets}
import genesis_prime/shared/creature/creature_spawn.{
  type AttackEffect, type CombatContext, type CreatureValues, type HealthSource,
  type Spawn, AttackEffect, ClientDefault, CombatContext, CreatureValues,
  Recorded, Spawn,
}
import genesis_prime/shared/creature/creature_unit_type.{
  type CreatureUnitType, Destructible, Harvest, NonPlayer, Plant, Turret,
}
import genesis_prime/shared/creature/field_unit
import genesis_prime/shared/creature/harvest_node
import genesis_prime/shared/creature/killed_unit
import genesis_prime/shared/creature/quest_stand
import genesis_prime/shared/creature/spawn_cell.{type Cells}
import genesis_prime/shared/creature/spawn_ground
import genesis_prime/shared/creature/static_object.{type StaticObject}
import genesis_prime/shared/player/path_target
import genesis_prime/shared/quest/objective_link
import genesis_prime/shared/quest/place_count
import genesis_prime/shared/quest/prerequisite.{type Prerequisite}
import genesis_prime/shared/quest/visibility.{type Gate, type SightKey}
import genesis_prime/shared/spell/crowd_control
import genesis_prime/shared/spell/spell_area
import genesis_prime/shared/spell/spell_effect
import genesis_prime/shared/spell/spell_plan.{type PlanError, type Spell}
import genesis_prime/shared/spell/telegraph_entries
import genesis_prime/shared/unit/faction_level
import genesis_prime/shared/unit/unit_properties.{type Properties}
import gleam/bool
import gleam/dict.{type Dict}
import gleam/float
import gleam/int
import gleam/list
import gleam/option.{type Option, None, Some}
import gleam/order
import gleam/result
import gleam/set.{type Set}
import gleam/string

/// One row of the spawn table as the load reads it: the values of the row, and
/// its health and level stats when it has them. Positions and rotations are
/// 32-bit floats.
pub type Row {
  Row(
    id: SpawnId,
    entity_type: Int,
    creature_id: Int,
    world_id: Int,
    area_id: Int,
    x: Float,
    y: Float,
    z: Float,
    rotation_x: Float,
    rotation_y: Float,
    rotation_z: Float,
    display_info_id: Int,
    outfit_info_id: Int,
    faction_id: Int,
    base_faction_id: Int,
    world_object_id: Int,
    world_socket_id: Int,
    health: Option(Float),
    level: Option(Float),
  )
}

/// The spawns of these rows, whether or not a row starts: the stored rows and the rows the
/// server places for the objectives no stored row serves
/// (genesis_prime/map/objective_spawn).
pub fn loaded_spawns(
  tables tables: table_store.Tables,
  rows rows: List(Row),
) -> LoadedSpawns {
  LoadedSpawns(
    ids: set.from_list(list.map(rows, fn(row) { row.id })),
    beaconed: path_target.beaconed(
      tables:,
      creature_ids: list.map(rows, fn(row) { row.creature_id }),
    ),
  )
}

/// The creature's combat values and maximum health from its current `properties`, by
/// the formulas `combat_of` and `attack_of` use at the load: defence, offence, run
/// speed, Interrupt Armor's maximum and maximum health. The values no property sets
/// (hit radius, whom it fights, its attack's spell and reach) are the spawn's own. A harvest
/// node keeps health alone, with no shield and no defence, whatever its properties.
pub fn values_of(
  spawn spawn: Spawn,
  properties properties: Properties,
) -> CreatureValues {
  let value = fn(number) {
    unit_properties.value(properties:, property: UnitProperty2Id(number))
  }
  let CombatContext(
    formulas:,
    scaling:,
    attack: effects,
    alternates: alternate_effects,
    specials: special_effects,
    children: child_effects,
    run_land:,
    ..,
  ) = spawn.context
  let combat = spawn.combat
  let worked = fn(attack: Attack, effects: List(AttackEffect)) {
    creature_combat.Attack(
      ..attack,
      offence: offence_of(
        formulas:,
        level: spawn.level,
        blows: list.map(effects, fn(effect) {
          hit.Blow(
            ..effect.blow,
            damage: blow_damage(
              formula: effect.formula,
              damage_type: effect.blow.damage_type,
              level: spawn.level,
              scaling:,
              value:,
            ),
          )
        }),
        value:,
      ),
      run_speed: run_speed_of(run_land:, value:),
    )
  }
  // Each child below the attack is worked from the effects kept under its Spell4.
  let with_children = fn(attack: Attack, effects: List(AttackEffect)) {
    let attack = worked(attack, effects)
    use <- bool.guard(when: dict.is_empty(child_effects), return: attack)
    use child <- creature_combat.map_children(attack)
    case dict.get(child_effects, child.spell4_id.value) {
      Ok(effects_of_child) -> worked(child, effects_of_child)
      Error(Nil) -> child
    }
  }
  let values =
    CreatureValues(
      combat: Combat(
        ..combat,
        defence: hit.defence_of(
          formulas:,
          level: spawn.level,
          value:,
          shield_mitigation_max: value(
            unit_properties.shield_mitigation_max.value,
          ),
        ),
        attack: worked(combat.attack, effects),
        alternates: list.map2(combat.alternates, alternate_effects, worked),
        specials: list.map2(
          combat.specials,
          special_effects,
          fn(special, effects) {
            creature_combat.Special(
              ..special,
              attack: with_children(special.attack, effects),
            )
          },
        ),
        interrupt_armor: interrupt_armor_in(value:),
      ),
      max_health: int.max(
        1,
        float.truncate(value(unit_properties.base_health.value)),
      ),
      max_shield: shield.maximum_of(property: value(
        unit_properties.shield_capacity_max.value,
      )),
      regeneration: Regeneration(
        percent: value(unit_properties.shield_regen_percent.value),
        reboot_ms: float.round(value(unit_properties.shield_reboot_time.value)),
        tick_ms: float.round(value(unit_properties.shield_tick_time.value)),
      ),
    )
  case spawn.unit_type {
    Harvest ->
      CreatureValues(
        ..values,
        combat: harvest_node.combat(values.combat),
        max_shield: 0,
      )
    Plant ->
      CreatureValues(
        ..values,
        combat: creature_combat.without_fight(values.combat),
        max_shield: 0,
      )
    NonPlayer | Turret | Destructible -> values
  }
}

/// The spawns that start in one world, as the persistent term of the world holds
/// them (genesis_prime/root/content/spawn): the creatures by id, for a creature's
/// start, the static objects by id, and both by cell, for a player's move, so one
/// `spawn_cell.near` finds the two. A map and a creature read it and keep no copy.
pub type WorldSpawns {
  WorldSpawns(
    by_id: Dict(SpawnId, Spawn),
    objects: Dict(SpawnId, StaticObject),
    cells: Cells,
    bounds: Dict(SpawnId, RouteBound),
    /// The way each creature that a dungeon's event has walk goes, by its Creature2 row.
    walks: Dict(Creature2Id, Way),
  )
}

/// The whole way a dungeon's event has a creature go, and the creature's own run speed on it in
/// units a second (`run_speed_of`).
pub type Way {
  Way(run_speed: Float, legs: List(WalkLeg))
}

/// One part of the way a dungeon's event has a creature go.
pub type WalkLeg {
  /// Straight from each point to the next.
  Along(points: List(Place))
  Pause(ms: Int)
  /// A stop until the stored spawns of `creatures` are all dead, at most `at_most_ms`.
  Ambush(creatures: List(Creature2Id), at_most_ms: Int)
}

/// The spawns with these walks: each walker is found by a sphere that holds its spawn's place
/// and every point of its way, as a routed creature is found by its route's.
pub fn with_walks(
  world world: WorldSpawns,
  walks walks: Dict(Creature2Id, Way),
) -> WorldSpawns {
  use <- bool.guard(when: dict.is_empty(walks), return: world)
  let bound_of = fn(id, place) {
    let walked =
      dict.get(world.by_id, id)
      |> result.try(fn(spawn) { dict.get(walks, spawn.creature_id) })
    case walked {
      Ok(way) -> Some(walk_bound(place, way.legs))
      Error(Nil) -> dict.get(world.bounds, id) |> option.from_result
    }
  }
  let spread =
    routed_world_spawns(
      spawns: dict.values(world.by_id)
        |> list.sort(fn(a, b) { spawn_id.compare(a.id, b.id) }),
      objects: dict.values(world.objects)
        |> list.sort(fn(a, b) { spawn_id.compare(a.id, b.id) }),
      bound_of:,
    )
  WorldSpawns(..spread, walks:)
}

/// The sphere around `from` and the points of the legs: the middle of their box, out to the
/// farthest of them. A way runs straight from point to point, so it stays inside.
fn walk_bound(from: Place, legs: List(WalkLeg)) -> RouteBound {
  let points =
    list.flat_map(legs, fn(leg) {
      case leg {
        Along(points:) -> points
        Pause(..) | Ambush(..) -> []
      }
    })
    |> list.prepend(from)
  let middle = fn(of: fn(Place) -> Float) {
    let values = list.map(points, of)
    let low = list.fold(values, of(from), float.min)
    let high = list.fold(values, of(from), float.max)
    { low +. high } /. 2.0
  }
  let centre =
    start_place.moved(
      place: from,
      x: middle(start_place.x),
      y: middle(start_place.y),
      z: middle(start_place.z),
    )
  RouteBound(
    centre:,
    radius: list.fold(points, 0.0, fn(radius, point) {
      float.max(radius, creature_path.distance(from: centre, to: point))
    }),
  )
}

/// The sphere that holds every place a creature that walks a route can be at (`creature_route.bound`): a player
/// sees the creature whenever the player is within sight of the sphere, with no tracking of where in it the
/// creature is. The centre carries the world of the spawn.
pub type RouteBound {
  RouteBound(centre: Place, radius: Float)
}

/// The spawns as a world's term holds them: the creatures and the static objects
/// by id, and both by cell.
pub fn world_spawns(
  spawns spawns: List(Spawn),
  objects objects: List(StaticObject),
) -> WorldSpawns {
  routed_world_spawns(spawns:, objects:, bound_of: no_bound)
}

/// What finds a creature's sphere when it walks no route.
pub fn no_bound(_id: SpawnId, _place: Place) -> Option(RouteBound) {
  None
}

/// The spawns as a world's term holds them, with each creature that walks a route (`bound_of` gives its sphere) found
/// by the sphere of its route, as it must be in sight: it is in every cell its sphere touches, and `bounds` names it.
/// The cell index is built once.
pub fn routed_world_spawns(
  spawns spawns: List(Spawn),
  objects objects: List(StaticObject),
  bound_of bound_of: fn(SpawnId, Place) -> Option(RouteBound),
) -> WorldSpawns {
  let bounds =
    list.filter_map(spawns, fn(spawn) {
      bound_of(spawn.id, spawn.place)
      |> option.to_result(Nil)
      |> result.map(fn(bound) { #(spawn.id, bound) })
    })
    |> dict.from_list
  WorldSpawns(
    by_id: dict.from_list(list.map(spawns, fn(spawn) { #(spawn.id, spawn) })),
    objects: dict.from_list(
      list.map(objects, fn(object) { #(object.id, object) }),
    ),
    walks: dict.new(),
    cells: spawn_cell.index_spread(list.append(
      list.map(spawns, fn(spawn) {
        let #(centre, radius) = case dict.get(bounds, spawn.id) {
          Ok(bound) -> #(bound.centre, bound.radius)
          Error(Nil) -> #(spawn.place, 0.0)
        }
        #(spawn.id, start_place.x(centre), start_place.z(centre), radius)
      }),
      list.map(objects, fn(object) {
        #(
          object.id,
          start_place.x(object.place),
          start_place.z(object.place),
          0.0,
        )
      }),
    )),
    bounds:,
  )
}

/// The spawns that go with a used object, for each spawn of the world, creature or
/// static object, whose creature a type 12 objective of the tables names (`objective_kind.UseCreature`,
/// the objective's data): the spawns of the same world at the same x and z, within
/// 0.01 m, whose own creature no type 12 objective names and gives or receives no
/// quest (`creature_quest.gives_or_receives_quest`: a quest is turned in to a
/// creature that stands), in spawn id order. y is not compared, since a captive
/// stands up to 1.3 m off its trap. A spawn with no
/// such neighbour has no entry. The world's spawns hold creatures and static
/// objects both, so a captive may be either.
pub fn captives(
  world world: WorldSpawns,
  tables tables: table_store.Tables,
) -> Dict(SpawnId, List(SpawnId)) {
  let named =
    quest_objective.all(tables)
    |> list.filter_map(fn(row) {
      objective_kind.used_creature(objective_kind.of_row(row))
      |> result.map(fn(creature2_id) { creature2_id.value })
    })
    |> set.from_list
  let is_named = fn(creature_id: Creature2Id) {
    set.contains(named, creature_id.value)
  }
  let is_quest_person = fn(creature_id) {
    creature_quest.gives_or_receives_quest(row_of_spawned(tables:, creature_id:))
  }
  let keys = list.append(dict.keys(world.by_id), dict.keys(world.objects))
  list.fold(keys, dict.new(), fn(found, id) {
    let assert Ok(#(trap_x, trap_z, creature_id)) =
      standing_of(world:, spawn: id)
      as "every key is a spawn or object of the world"
    use <- bool.guard(when: !is_named(creature_id), return: found)
    let neighbours =
      spawn_cell.near(
        cells: world.cells,
        x: trap_x,
        z: trap_z,
        range: captive_range,
      )
      |> list.filter(fn(other) {
        case other == id, standing_of(world:, spawn: other) {
          False, Ok(#(other_x, other_z, creature_id)) ->
            float.absolute_value(other_x -. trap_x) <=. captive_range
            && float.absolute_value(other_z -. trap_z) <=. captive_range
            && !is_named(creature_id)
            && !is_quest_person(creature_id)
          _, _ -> False
        }
      })
      |> list.sort(spawn_id.compare)
    case neighbours {
      [_, ..] -> dict.insert(found, id, neighbours)
      [] -> found
    }
  })
}

/// How far apart two spawns' x and z may be, in metres, for one to stand at the
/// other's x and z.
const captive_range = 0.01

/// The x, z and creature of the creature spawn or static object `spawn`.
fn standing_of(
  world world: WorldSpawns,
  spawn spawn: SpawnId,
) -> Result(#(Float, Float, Creature2Id), Nil) {
  case dict.get(world.by_id, spawn), dict.get(world.objects, spawn) {
    Ok(found), _ ->
      Ok(#(
        start_place.x(found.place),
        start_place.z(found.place),
        found.creature_id,
      ))
    Error(Nil), Ok(object) ->
      Ok(#(
        start_place.x(object.place),
        start_place.z(object.place),
        object.creature_id,
      ))
    Error(Nil), Error(Nil) -> Error(Nil)
  }
}

/// A world with no spawn.
pub fn no_spawns() -> WorldSpawns {
  WorldSpawns(
    by_id: dict.new(),
    objects: dict.new(),
    cells: spawn_cell.empty(),
    bounds: dict.new(),
    walks: dict.new(),
  )
}

/// What the selection found: the spawns that start, in a `WorldSpawns` for each
/// world that has any, the rows the load refuses, the spawns whose level lies
/// outside their row's range, and the coverage of each world.
pub type Selection {
  Selection(
    worlds: Dict(Int, WorldSpawns),
    refusals: List(Refusal),
    out_of_range_levels: List(SpawnId),
    coverage: List(WorldCoverage),
    /// The gates of each world's started spawns and sent objects that have a
    /// visibility prerequisite, each distinct sight key once, in id order, for each
    /// world that has any (`visibility_index`).
    visibility: Dict(Int, List(Gate)),
  )
}

/// Why a NonPlayer row does not start.
pub type LeftOut {
  /// Friendly to both player factions, and the creature gives and receives no quest,
  /// has no link to an objective, no creature set, no taxi node, no ResourceConversionGroup
  /// and sells nothing.
  FriendlyToBoth
  /// The creature's row has an instance portal link and no quest.
  ServiceLink
  /// Health stat 0: the client creates the unit dead (`opcode.0x262.creature`).
  Dead
  /// A harvest node the server does not serve (genesis_prime/shared/creature/harvest_node).
  UnservedNode(why: harvest_node.Unserved)
}

/// The gap the coverage run states for the creatures `ServiceLink` leaves out: the services
/// whose own systems the server lacks. A station is no service link: its click holds a window
/// (`interaction`). A flight master is none either: its click unlocks its node (`interaction`).
pub const service_link_gap =
  "a creature with an instance portal link and no quest does not start: the portal waits for its own system"

/// The gap the coverage run states for the station creatures `left_out_for` drops as
/// Friendly to both. The run counts them (`station_rows`): the client's Creature2 rows each by
/// its own faction, and the stored spawn rows of station creatures by entity type.
pub const station_gap =
  "a station creature that no player faction may attack and that sells nothing and gives or receives no quest is left out as Friendly to both when its row is spawned as a NonPlayer, as any creature is; a static object of a station creature stands whatever its faction"

/// What one world has of the client's tables' spawns, the coverage measure: how
/// many start, how many NonPlayer rows are left out and why, how many static
/// objects are sent, by type, and how many are left out because the client
/// would create them dead, and how many rows there are of every other entity
/// type, by type.
pub type WorldCoverage {
  WorldCoverage(
    world_id: Int,
    started: Int,
    left_out: List(#(LeftOut, Int)),
    objects_sent: List(#(static_object.UnitType, Int)),
    objects_dead: Int,
    other_types: List(#(Int, Int)),
  )
}

/// Why a row fails the load.
pub type SpawnError {
  /// The creature has no Creature2 row.
  NoCreatureRow(creature_id: Creature2Id)
  /// The client would not load the creature's row (`0x140485790`).
  NotLoadedByTheClient(creature_id: Creature2Id, rule: ValidityRule)
  /// A row a creature's properties read is missing: the table and the id.
  NoPropertyRow(creature_id: Creature2Id, table: String, id: Int)
  /// The row's display is not in its creature's display group.
  DisplayNotInGroup(creature_id: Creature2Id, display_info_id: Int)
  /// The row's display has no Creature2DisplayInfo row, so the creature has no
  /// model.
  NoDisplayRow(display_info_id: Int)
  /// The row's outfit is not 0 and has no Creature2OutfitInfo row.
  NoOutfitRow(outfit_info_id: Int)
  /// The row's world has no row in the client's World table (world 0 has none).
  InNoWorld(world_id: Int)
  /// The creature of a decor's prop or a duel's flag stands as a unit type that is no static
  /// object.
  NoStaticUnitType(creature_id: Creature2Id, unit_type: Int)
  /// A started spawn or a sent object names a visibility prerequisite the
  /// Prerequisite table has no row for, or one that does not load
  /// (genesis_prime/shared/quest/prerequisite `load`).
  NoVisibilityRow(
    creature_id: Creature2Id,
    prerequisite_id: PrerequisiteId,
    reason: prerequisite.LoadError,
  )
  /// A damage effect of the creature's attack spell has a caster prerequisite the
  /// server does not evaluate (genesis_prime/shared/creature/creature_attack).
  AttackNotEvaluated(
    creature_id: Creature2Id,
    unevaluated: creature_attack.Unevaluated,
  )
  /// The creature's attack spell has a cast time and its area cannot be read from the
  /// tables (genesis_prime/shared/spell/spell_area `area_of_spell`).
  AttackAreaNotRead(creature_id: Creature2Id, error: spell_area.AreaError)
  /// The creature's auto-attack has a cast time and no area row, so a charge would have
  /// nothing to strike (a special with none strikes its cast's own target, `TargetAlone`).
  ChargeHasNoArea(creature_id: Creature2Id, spell4_id: Int)
  /// The unit of the creature's field (`Spell4Base.creature2IdPositionalAoe`) needs a row
  /// that is missing: its Creature2 row, of CreationTypeEnum 10, its display group's entry
  /// or its display.
  FieldUnitNotRead(
    creature_id: Creature2Id,
    spell4_id: Int,
    table: String,
    id: Int,
  )
  /// A special of the creature's kind could not be planned for its gos and hold
  /// (genesis_prime/shared/spell/spell_plan `spell_alone`); the special's own check refuses such a
  /// row at the load, so this is the plan failing for a spell it read before.
  SpecialNotPlanned(creature_id: Creature2Id, spell4_id: Int, error: PlanError)
  /// A special of the creature's kind, or a child of one, has no plan.
  SpecialWithNoPlan(creature_id: Creature2Id, spell4_id: Int)
}

/// The client's rule a creature's row fails (`0x140485790`).
pub type ValidityRule {
  ModelScaleNotAbove0
  CreationTypeNotBelow26
  NoArcheTypeRow
  NoDifficultyRow
  NoResistRow
  NoDisplayGroup
  NoSoldierMissionRow
  NoInstancePortalRow
  NoOutfitEntries
}

/// A row that passed the load checks, with the creature's values.
type Checked {
  Checked(row: Row, spawn: Spawn, creature: Creature2)
}

/// What the checks and the selection read of the client's tables by something
/// other than a row's id, built once for a load so no check scans a table for
/// each of the 77,794 rows: each creature's override of Base Health, the display
/// ids of each display group, the first display and the first outfit of each
/// group, the ids of the outfits that have a Creature2OutfitInfo row, the
/// factions' levels (genesis_prime/shared/unit/faction_level), each
/// UnitProperty2 row's default and flags, the states that stop a creature's run and the
/// plan of each spell the kinds list as a special.
/// Creature2OutfitInfo is a table only the content load reads, so the checks of a
/// summon read the ids and not the table.
type Catalog {
  Catalog(
    tables: table_store.Tables,
    overrides: Dict(#(Int, Int), Float),
    display_groups: Dict(Int, Set(Int)),
    looks: Looks,
    outfits: Set(Int),
    factions: faction_level.Levels,
    worlds: Set(Int),
    property_rows: Dict(Int, #(Float, Int)),
    run_stopped_by: Int,
    special_plans: Dict(SpecialKey, Result(SpecialPlan, PlanError)),
    kill_named: Set(Int),
    /// The Creature2 rows an objective needs to stand, whatever their faction: those the
    /// dungeons' events name (`dungeon_event.standing_creatures`), those the creature_set
    /// table gives a set, which a goal tests, those of the standing_creature table
    /// (genesis_prime/character/quest/standing_creature) and those that throw a player who
    /// steps on them (the step_on_spell table).
    objective_named: Set(Int),
    /// The captured healths of the rows the load was given (`captures_of`).
    captures: Dict(#(Int, Int), #(Int, Int)),
    /// The formula's health of each creature and level of those rows (`healths_of`).
    healths: Dict(#(Int, Int), Result(Int, SpawnError)),
  )
}

/// The rows of the spawn table in, the selection out: every NonPlayer row and
/// every static object row is checked (a row that fails is a refusal, and fails
/// the load), then the NonPlayer rows that start are chosen by the rule above and
/// the rest counted, and the static objects are kept but for a type 32 one the
/// client would create dead, for each world; every other entity type is counted.
/// Pure: the client's tables are the only other input, and `tables` holds the
/// faction tables as well as the creature ones.
pub fn select(
  rows rows: List(Row),
  tables tables: table_store.Tables,
  kills kills: Set(Int),
  formulas formulas: Formulas,
  kinds kinds: Kinds,
  factions factions: Factions,
  vendor_creatures vendor_creatures: Set(Creature2Id),
) -> Selection {
  select_routed(
    rows:,
    tables:,
    kills:,
    formulas:,
    kinds:,
    factions:,
    sets: creature_set.none(),
    standing_creatures: set.new(),
    vendor_creatures:,
    bound_of: no_bound,
    grounds: dict.new(),
  )
}

/// `select` with the creatures that walk a route found by the sphere of their route (`routed_world_spawns`),
/// and each world's creatures put on the ground it has in `grounds` (`spawn_ground`).
pub fn select_routed(
  rows rows: List(Row),
  tables tables: table_store.Tables,
  kills kills: Set(Int),
  formulas formulas: Formulas,
  kinds kinds: Kinds,
  factions factions: Factions,
  sets sets: Sets,
  standing_creatures standing_creatures: Set(Int),
  vendor_creatures vendor_creatures: Set(Creature2Id),
  bound_of bound_of: fn(SpawnId, Place) -> Option(RouteBound),
  grounds grounds: Dict(Int, Ground),
) -> Selection {
  let catalog =
    catalog(tables:, kinds:, kills:, rows:, sets:, standing_creatures:)
  let #(_shared, judged_by_checks) =
    list.map_fold(rows, nothing_shared(), fn(shared, row) {
      judge_row(
        catalog:,
        formulas:,
        kinds:,
        factions:,
        vendor_creatures:,
        shared:,
        row:,
      )
    })
  let #(judged, loaded) = visibility_judged(tables:, judged: judged_by_checks)
  let indexes = checklist_indexes(tables:, judged:, sets:)
  let started = started_in(judged:, indexes:, sets:, loaded:)
  let objects = sent_in(judged:, indexes:, loaded:)
  Selection(
    worlds: worlds_of(
      started:,
      objects:,
      worlds: catalog.worlds,
      bound_of:,
      grounds:,
    ),
    refusals: refusals_in(judged),
    out_of_range_levels: out_of_range_in(started),
    coverage: coverage_of(judged),
    visibility: visibility_index(
      loaded:,
      started: list.map(started, fn(checked) { checked.spawn }),
      objects:,
    ),
  )
}

/// The judgement of one row by the client's checks, with the combat values worked out
/// so far (`shared`) and those this row's creature adds: a NonPlayer row (or a Turret
/// row with a kind) through `load_checks` and the rule of the rows left out, a static
/// object row through `object_checks`, any other row counted.
fn judge_row(
  catalog catalog: Catalog,
  formulas formulas: Formulas,
  kinds kinds: Kinds,
  factions factions: Factions,
  vendor_creatures vendor_creatures: Set(Creature2Id),
  shared shared: Shared,
  row row: Row,
) -> #(Shared, Judged) {
  case
    creature_unit_type_of(kinds:, row:),
    static_object.unit_type_of(entity_type: row.entity_type)
  {
    Ok(creature_type), _ ->
      case
        load_checks(
          catalog:,
          formulas:,
          kinds:,
          vendor_creatures:,
          shared:,
          row: with_chosen_faction(factions:, row:),
          has_override: has_chosen_faction(
            factions:,
            creature2_id: row.creature_id,
          ),
          unit_type: creature_type,
        )
      {
        Error(error) -> #(shared, Refused(refusal_of(row:, error:)))
        Ok(#(checked, shared)) -> #(
          shared,
          case left_out_of(catalog:, checked:) {
            Ok(reason) -> Excluded(row:, reason:)
            Error(Nil) -> Started(checked:)
          },
        )
      }
    Error(Nil), Ok(unit_type) -> #(
      shared,
      case object_checks(catalog:, row:, unit_type:) {
        Error(error) -> Refused(refusal_of(row:, error:))
        Ok(#(object, visibility)) ->
          case created_dead(object) {
            True -> ObjectDead(row:)
            False -> ObjectSent(row:, object:, visibility:)
          }
      },
    )
    Error(Nil), Error(Nil) -> #(shared, Other(row:))
  }
}

/// The load's refusal of a row for an error.
fn refusal_of(row row: Row, error error: SpawnError) -> Refusal {
  let SpawnId(number) = row.id
  refusal.Refusal(
    table: "spawn",
    row: refusal.RowId(number),
    rule: describe(error:),
  )
}

/// The rows that start, each with its checklist index and the sight key that its place on
/// the lists gives.
fn started_in(
  judged judged: List(Judged),
  indexes indexes: Dict(SpawnId, Int),
  sets sets: Sets,
  loaded loaded: Dict(Int, Prerequisite),
) -> List(Checked) {
  list.filter_map(judged, fn(one) {
    case one {
      Started(checked:) -> {
        let place = list_place(indexes, checked.spawn.id)
        Ok(
          Checked(
            ..checked,
            spawn: Spawn(
              ..checked.spawn,
              checklist_index: option.unwrap(place, 0),
              visibility: keyed(
                loaded:,
                prerequisite_id: visibility_of(creature: checked.creature),
                list_place: place,
              ),
              set_id: creature_set.value_of(
                sets:,
                creature2_id: checked.spawn.creature_id.value,
              ),
            ),
          ),
        )
      }
      _ -> Error(Nil)
    }
  })
}

/// The static objects that are sent, each with its checklist index and the sight key that
/// its place on the lists gives.
fn sent_in(
  judged judged: List(Judged),
  indexes indexes: Dict(SpawnId, Int),
  loaded loaded: Dict(Int, Prerequisite),
) -> List(StaticObject) {
  list.filter_map(judged, fn(one) {
    case one {
      ObjectSent(object:, visibility:, ..) -> {
        let place = list_place(indexes, object.id)
        Ok(
          static_object.StaticObject(
            ..object,
            checklist_index: option.unwrap(place, 0),
            visibility: keyed(
              loaded:,
              prerequisite_id: visibility,
              list_place: place,
            ),
          ),
        )
      }
      _ -> Error(Nil)
    }
  })
}

/// The sight key of a unit behind the prerequisite. A unit no checklist counts
/// (`list_place` `None`) has no place a condition could ask about, so it has the key of
/// every unit; so has one whose prerequisite did not load, whose row is refused
/// (`visibility_judged`).
fn keyed(
  loaded loaded: Dict(Int, Prerequisite),
  prerequisite_id prerequisite_id: Option(PrerequisiteId),
  list_place list_place: Option(Int),
) -> Option(SightKey) {
  use prerequisite_id <- option.map(prerequisite_id)
  case list_place, dict.get(loaded, prerequisite_id.value) {
    Some(checklist_index), Ok(prerequisite) ->
      visibility.key(prerequisite:, checklist_index:)
    None, _ | _, Error(Nil) -> visibility.EveryUnit(prerequisite_id:)
  }
}

fn refusals_in(judged: List(Judged)) -> List(Refusal) {
  list.filter_map(judged, fn(one) {
    case one {
      Refused(refusal) -> Ok(refusal)
      _ -> Error(Nil)
    }
  })
}

/// The spawns whose level lies outside their row's range.
fn out_of_range_in(started: List(Checked)) -> List(SpawnId) {
  list.filter_map(started, fn(checked) {
    case
      checked.spawn.level < checked.creature.min_level
      || checked.spawn.level > checked.creature.max_level
    {
      True -> Ok(checked.spawn.id)
      False -> Error(Nil)
    }
  })
}

/// What `plan_routed` knows of every row before any world is judged: the checklist index of each
/// spawn and object (they are assigned over the spawns of every world, in the order the rows came),
/// the refusals the cheap checks find, the rows by world and the loaded visibility prerequisites,
/// and what the judging of a world is done with.
pub opaque type Plan {
  Plan(
    catalog: Catalog,
    formulas: Formulas,
    kinds: Kinds,
    factions: Factions,
    sets: Sets,
    vendor_creatures: Set(Creature2Id),
    bound_of: fn(SpawnId, Place) -> Option(RouteBound),
    grounds: Dict(Int, Ground),
    rows_by_world: Dict(Int, List(Row)),
    world_ids: List(Int),
    indexes: Dict(SpawnId, Int),
    refusals: List(Refusal),
    /// The rows that are refused already: no world judges them again.
    refused: Set(SpawnId),
    /// The refusals of the started spawns whose visibility prerequisite does not load: a
    /// world's judging gives one to such a spawn only once its combat values are worked out,
    /// as `select_routed` does, so a row that fails both is refused for its combat.
    unseen: Dict(SpawnId, Refusal),
    loaded: Dict(Int, Prerequisite),
  )
}

/// What the selection finds of one world (`judge_world`): the parts of a `Selection` that belong to it.
pub type WorldJudged {
  WorldJudged(
    world_id: Int,
    /// The world's term, `None` for a world that is not a row of the client's World table.
    spawns: Option(WorldSpawns),
    refusals: List(Refusal),
    out_of_range_levels: List(SpawnId),
    /// `None` for a world none of whose rows is counted.
    coverage: Option(WorldCoverage),
    /// The gates the world's started spawns and sent objects hide behind, in id order.
    visibility: List(Gate),
  )
}

/// What the first pass finds of one row.
type Light {
  /// The row needs nothing more from the first pass: it is counted, left out or an object sent dead.
  Left
  /// The row is refused by a check that needs no combat values.
  Barred(Refusal)
  /// The row would start (`by_combat`: it is a NonPlayer row, whose combat values may still refuse it) or be
  /// sent, whatever its visibility prerequisite does.
  Held(
    creature: Creature2,
    faction_id: Int,
    visibility: Option(PrerequisiteId),
    by_combat: Bool,
  )
}

/// `select_routed` in two passes, the first of them here: every row goes through the checks that
/// need no combat values (the client's, the level and health, whom the creature may be attacked by,
/// which decides whether it starts, the object checks and the visibility prerequisite), and the
/// checklist indexes are assigned over all of them. `judge_world` then works the combat values
/// out, one world at a time. A row whose combat values are refused is found only there, so a
/// refusal of a world may come after the first worlds are judged.
pub fn plan_routed(
  rows rows: List(Row),
  tables tables: table_store.Tables,
  kills kills: Set(Int),
  formulas formulas: Formulas,
  kinds kinds: Kinds,
  factions factions: Factions,
  sets sets: Sets,
  standing_creatures standing_creatures: Set(Int),
  vendor_creatures vendor_creatures: Set(Creature2Id),
  bound_of bound_of: fn(SpawnId, Place) -> Option(RouteBound),
  grounds grounds: Dict(Int, Ground),
) -> Plan {
  let catalog =
    catalog(tables:, kinds:, kills:, rows:, sets:, standing_creatures:)
  let #(cache, candidates, refusals, unseen) =
    list.fold(rows, #(dict.new(), [], [], dict.new()), fn(so_far, row) {
      let #(cache, candidates, refusals, unseen) = so_far
      case light_row(catalog:, kinds:, factions:, vendor_creatures:, row:) {
        Left -> so_far
        Barred(refusal) -> #(
          cache,
          candidates,
          [#(row.id, refusal), ..refusals],
          unseen,
        )
        Held(creature:, faction_id:, visibility:, by_combat:) -> {
          let #(cache, found) =
            visible_or_refused(
              tables:,
              cache:,
              row:,
              creature_id: Creature2Id(row.creature_id),
              visibility:,
            )
          case found, by_combat {
            Ok(Nil), _ -> #(
              cache,
              [
                checklist_candidate(
                  spawn_id: row.id,
                  world_id: row.world_id,
                  creature:,
                  faction_id:,
                  sets:,
                ),
                ..candidates
              ],
              refusals,
              unseen,
            )
            Error(refusal), True -> #(
              cache,
              candidates,
              refusals,
              dict.insert(unseen, row.id, refusal),
            )
            Error(refusal), False -> #(
              cache,
              candidates,
              [#(row.id, refusal), ..refusals],
              unseen,
            )
          }
        }
      }
    })
  let worlds_of_rows =
    list.fold(list.reverse(rows), dict.new(), fn(by_world, row) {
      dict.upsert(by_world, row.world_id, fn(held) {
        [row, ..option.unwrap(held, [])]
      })
    })
  Plan(
    catalog:,
    formulas:,
    kinds:,
    factions:,
    sets:,
    vendor_creatures:,
    bound_of:,
    grounds:,
    rows_by_world: worlds_of_rows,
    world_ids: set.union(
      catalog.worlds,
      set.from_list(dict.keys(worlds_of_rows)),
    )
      |> set.delete(0)
      |> set.to_list
      |> list.sort(int.compare),
    indexes: checklist_index.listed(
      tables:,
      candidates: list.reverse(candidates),
      counted: place_count.counted_groups(tables:),
    ),
    refusals: list.reverse(list.map(refusals, fn(one) { one.1 })),
    refused: set.from_list(list.map(refusals, fn(one) { one.0 })),
    unseen:,
    loaded: loaded_in(cache),
  )
}

/// The first pass's judgement of one row (`judge_row` is the whole of it).
fn light_row(
  catalog catalog: Catalog,
  kinds kinds: Kinds,
  factions factions: Factions,
  vendor_creatures vendor_creatures: Set(Creature2Id),
  row row: Row,
) -> Light {
  case
    creature_unit_type_of(kinds:, row:),
    static_object.unit_type_of(entity_type: row.entity_type)
  {
    Ok(unit_type), _ -> {
      let chosen = with_chosen_faction(factions:, row:)
      case vitals_of(catalog:, row: chosen, unit_type:) {
        Error(error) -> Barred(refusal_of(row:, error:))
        Ok(#(
          Drawn(creature:, ..),
          unit_type,
          Vitals(health:, health_source:, ..),
        )) -> {
          let #(attackable, _hostile) =
            reach_of(
              levels: catalog.factions,
              kill_named: catalog.kill_named,
              has_override: has_chosen_faction(
                factions:,
                creature2_id: row.creature_id,
              ),
              creature:,
              faction_id: chosen.faction_id,
            )
          let left = case unit_type {
            Harvest ->
              node_left_out(
                tables: catalog.tables,
                creature:,
                health:,
                health_source:,
              )
            Plant -> plant_left_out(health:)
            NonPlayer | Turret | Destructible ->
              left_out_for(
                attackable:,
                creature:,
                vendor: set.contains(
                  vendor_creatures,
                  Creature2Id(row.creature_id),
                ),
                named: set.contains(catalog.objective_named, row.creature_id),
                health:,
              )
          }
          case left {
            Ok(_) -> Left
            Error(Nil) ->
              Held(
                creature:,
                faction_id: chosen.faction_id,
                visibility: visibility_of(creature:),
                by_combat: True,
              )
          }
        }
      }
    }
    Error(Nil), Ok(unit_type) ->
      case object_checks(catalog:, row:, unit_type:) {
        Error(error) -> Barred(refusal_of(row:, error:))
        Ok(#(object, visibility)) ->
          case created_dead(object) {
            True -> Left
            False ->
              case creature2.get(catalog.tables, object.creature_id) {
                Ok(creature) ->
                  Held(
                    creature:,
                    faction_id: object.faction_id,
                    visibility:,
                    by_combat: False,
                  )
                Error(Nil) ->
                  Barred(refusal_of(
                    row:,
                    error: NoCreatureRow(creature_id: object.creature_id),
                  ))
              }
          }
      }
    Error(Nil), Error(Nil) -> Left
  }
}

/// The refusals of the rows the plan's own checks refuse.
pub fn planned_refusals(plan plan: Plan) -> List(Refusal) {
  plan.refusals
}

/// The worlds to judge, in id order: the rows of the client's World table, and any other world a
/// row that is only counted names.
pub fn world_ids(plan plan: Plan) -> List(Int) {
  plan.world_ids
}

/// The second pass for one world: the rows of the world are judged as `select_routed` judges them.
/// What the spawns share (`Shared`) lives for this world only: every collection of the loading
/// process copies it, and one carried across worlds would grow with each world. The same creature
/// in two worlds is worked out in each, with the same values.
pub fn judge_world(plan plan: Plan, world_id world_id: Int) -> WorldJudged {
  let #(_shared, judged) =
    dict.get(plan.rows_by_world, world_id)
    |> result.unwrap([])
    |> list.filter(fn(row) { !set.contains(plan.refused, row.id) })
    |> list.map_fold(nothing_shared(), fn(shared, row) {
      let #(shared, one) =
        judge_row(
          catalog: plan.catalog,
          formulas: plan.formulas,
          kinds: plan.kinds,
          factions: plan.factions,
          vendor_creatures: plan.vendor_creatures,
          shared:,
          row:,
        )
      #(shared, case one {
        Started(checked:) ->
          case dict.get(plan.unseen, checked.spawn.id) {
            Ok(refusal) -> Refused(refusal)
            Error(Nil) -> one
          }
        Other(..)
        | Refused(..)
        | Excluded(..)
        | ObjectSent(..)
        | ObjectDead(..) -> one
      })
    })
  let started =
    started_in(
      judged:,
      indexes: plan.indexes,
      sets: plan.sets,
      loaded: plan.loaded,
    )
  let objects = sent_in(judged:, indexes: plan.indexes, loaded: plan.loaded)
  let spawns = case set.contains(plan.catalog.worlds, world_id) {
    False -> None
    True ->
      Some(case started, objects {
        [], [] -> no_spawns()
        _, _ -> {
          // `worlds_of` hands each world's rows over as `list.group` leaves them, the
          // last row first, and the cells keep that order.
          let spawns = list.reverse(list.map(started, fn(one) { one.spawn }))
          let objects = list.reverse(objects)
          routed_world_spawns(
            spawns: grounded_in(
              grounds: plan.grounds,
              world_id:,
              spawns:,
              objects:,
            ),
            objects:,
            bound_of: plan.bound_of,
          )
        }
      })
  }
  WorldJudged(
    world_id:,
    spawns:,
    refusals: refusals_in(judged),
    out_of_range_levels: out_of_range_in(started),
    coverage: list.first(coverage_of(judged)) |> option.from_result,
    visibility: visibility_index(
      loaded: plan.loaded,
      started: list.map(started, fn(checked) { checked.spawn }),
      objects:,
    )
      |> dict.get(world_id)
      |> result.unwrap([]),
  )
}

/// The checklist index of each spawn and object the load keeps and a checklist counts, in
/// the order the rows came (`checklist_index.listed`).
fn checklist_indexes(
  tables tables: table_store.Tables,
  judged judged: List(Judged),
  sets sets: Sets,
) -> Dict(SpawnId, Int) {
  let candidate = fn(spawn_id, place, creature_id: Creature2Id, faction_id) {
    creature2.get(tables, creature_id)
    |> result.map(fn(creature) {
      checklist_candidate(
        spawn_id:,
        world_id: start_place.world_id(place),
        creature:,
        faction_id:,
        sets:,
      )
    })
  }
  list.filter_map(judged, fn(one) {
    case one {
      Started(checked:) ->
        candidate(
          checked.spawn.id,
          checked.spawn.place,
          checked.spawn.creature_id,
          checked.spawn.faction_id,
        )
      ObjectSent(object:, ..) ->
        candidate(
          object.id,
          object.place,
          object.creature_id,
          object.faction_id,
        )
      Other(..) | Excluded(..) | Refused(..) | ObjectDead(..) -> Error(Nil)
    }
  })
  |> fn(candidates) {
    checklist_index.listed(
      tables:,
      candidates:,
      counted: place_count.counted_groups(tables:),
    )
  }
}

/// The unit a spawn of the creature at the faction is, for the checklist objectives that count it.
pub fn checklist_candidate(
  spawn_id spawn_id: SpawnId,
  world_id world_id: Int,
  creature creature: Creature2,
  faction_id faction_id: Int,
  sets sets: Sets,
) -> checklist_index.Candidate {
  checklist_index.Candidate(
    spawn: spawn_id,
    world_id:,
    // With the creature's set, so a checklist over a type 9 group gives its members indexes.
    unit: killed_unit.of(
      sets:,
      creature_id: Creature2Id(creature.id),
      faction_id: Faction2Id(faction_id),
      row: creature,
    ),
  )
}

/// The unit's place on the checklists, `None` for a unit none counts.
fn list_place(indexes: Dict(SpawnId, Int), spawn_id: SpawnId) -> Option(Int) {
  dict.get(indexes, spawn_id) |> option.from_result
}

/// Whether `select` starts or sends a row of the entity type, as a creature or as
/// a static object, whatever the creature: every other type is counted as `Other`.
/// A Turret row (13) with no creature_kind row is a static object, so the answer
/// does not depend on the kinds.
pub fn starts_entity_type(entity_type entity_type: Int) -> Bool {
  result.is_ok(creature_unit_type.of_entity_type(entity_type:))
  || result.is_ok(static_object.unit_type_of(entity_type:))
}

/// The unit type a row starts as a creature with: a NonPlayer, a destructible and a
/// harvest node row as its own, and a Turret row (type 13) as a Turret when its creature
/// has a creature_kind row of its own, which says the server fights it. `Error` for any
/// other row, among them a Turret row without one, which is a static object
/// (genesis_prime/shared/creature/static_object).
pub fn creature_unit_type_of(
  kinds kinds: Kinds,
  row row: Row,
) -> Result(CreatureUnitType, Nil) {
  use unit_type <- result.try(creature_unit_type.of_entity_type(
    entity_type: row.entity_type,
  ))
  case unit_type, dict.has_key(kinds.by_creature, row.creature_id) {
    NonPlayer, True
    | NonPlayer, False
    | Destructible, True
    | Destructible, False
    | Harvest, True
    | Harvest, False
    | Plant, True
    | Plant, False
    | Turret, True
    -> Ok(unit_type)
    Turret, False -> Error(Nil)
  }
}

/// What a summon of a creature is checked with, built once at the content load
/// from the same tables, formulas, kinds and chosen factions the stored spawns are checked with,
/// and put in a term beside them (genesis_prime/root/content/spawn `put_summon_checks`):
/// the map reads it to answer a summon and the creature's start to build the
/// spawn again.
pub opaque type SummonChecks {
  SummonChecks(
    catalog: Catalog,
    formulas: Formulas,
    kinds: Kinds,
    factions: Factions,
    vendor_creatures: Set(Creature2Id),
  )
}

/// The checks without the tables of these entries that they hold on their own heap
/// (`table_store.without`). The checks are kept for the life of the VM in a persistent term, which
/// holds every table they hold, so the tables only the content load reads
/// (`server_table.content_entries`) are dropped from them: a summon reads none of them, and a
/// read of one stops the caller.
pub fn without_tables(
  checks checks: SummonChecks,
  of entries: List(table_store.Entry),
) -> SummonChecks {
  SummonChecks(
    ..checks,
    catalog: Catalog(
      ..checks.catalog,
      tables: table_store.without(tables: checks.catalog.tables, entries:),
    ),
  )
}

/// The checks a summon is made with.
pub fn summon_checks(
  tables tables: table_store.Tables,
  kills kills: Set(Int),
  formulas formulas: Formulas,
  kinds kinds: Kinds,
  factions factions: Factions,
  vendor_creatures vendor_creatures: Set(Creature2Id),
) -> SummonChecks {
  SummonChecks(
    // A summon records no health, so it needs no captures.
    catalog: catalog(
      tables:,
      kinds:,
      kills:,
      rows: [],
      sets: creature_set.none(),
      standing_creatures: set.new(),
    ),
    formulas:,
    kinds:,
    factions:,
    vendor_creatures:,
  )
}

/// Whether the load planned the special, or the child, `spell4_id` by this reading, as the
/// load of a creature's special asks it: `SpecialWithNoPlan` where it did not. Only a test asks
/// it here, for a spell no load leaves without a plan.
pub fn planned_special(
  checks checks: SummonChecks,
  creature_id creature_id: Creature2Id,
  spell4_id spell4_id: Int,
  reading reading: creature_attack.Reading,
) -> Result(Nil, SpawnError) {
  plan_of(catalog: checks.catalog, creature_id:, spell4_id:, reading:)
  |> result.replace(Nil)
}

/// Why a summon makes no spawn.
pub type SummonRefusal {
  /// The summon names a level the CreatureLevel table has no row for, so no
  /// level, health or defence follows from it.
  NoCreatureLevelRow(level: Int)
  /// The summon names the last CreatureLevel row, which holds the values of the
  /// properties 100 and above for every level (`CreatureLevel.101`) and is no
  /// level of a creature.
  NotACreatureLevel(level: Int)
  /// The row the summon would make fails the client's checks of a spawn
  /// (`client_checks`) or the load's (`load_checks`).
  FailsTheChecks(error: SpawnError)
  /// The row passes them, but a stored spawn of it would not start
  /// (`left_out_of`): a creature friendly to both player factions, one with
  /// only a portal link, or one with no health (a creature with a quest is
  /// neither of the first two, one with an objective link is not the first). A summon is refused
  /// for the same reason, a server choice, so it starts only what a spawn
  /// starts.
  WouldNotStart(creature_id: Creature2Id, reason: LeftOut)
}

/// The run-only spawn of a summon, checked as a spawn is: a row of the creature's
/// unit type (`creature_row`) for the creature at the summoned place and facing, with the
/// display, outfit and factions the creature's Creature2 row gives, through
/// `load_checks` and `left_out_of`. The row's own health is none, and its level
/// is the summon's when it names one (stat 10, so the health and the defence
/// follow the CreatureLevel row of that level) and else none, so the creature
/// stands at its `minLevel` with the formula's health (`creature_vitals`). The
/// display and the outfit are the first entry of the creature's groups, a server choice: the client's weighted pick runs only for
/// spawns it makes itself (`0x1404846c0`, `opcode.0x262.creature`), and both
/// factions are `Creature2.factionId`, as the world database sends them
/// (`opcode.0x262.creature`).
pub fn summoned(
  checks checks: SummonChecks,
  summoned summoned: Summoned,
) -> Result(Spawn, SummonRefusal) {
  use #(spawn, left_out) <- result.try(summon_checked(checks:, summoned:))
  case left_out {
    Ok(reason) ->
      Error(WouldNotStart(creature_id: summoned.creature_id, reason:))
    Error(Nil) -> Ok(spawn)
  }
}

/// The run-only spawn of a creature that a Soldier event brings. An event's attacker is checked as
/// `summoned` checks, and takes part in combat by `combatant.attacker_fights`; a destructible
/// or a harvest node fights no one by its unit type (`load_checks`), which no event changes. A
/// unit an event's players defend is checked as `called` checks, so one Friendly to both
/// sides stands, and is made by `defended_unit`. The map, the creature's start and the load's
/// check all build it here, so the three hold the same spawn.
pub fn brought(
  checks checks: SummonChecks,
  summoned wanted: Summoned,
  duty duty: Duty,
) -> Result(Spawn, SummonRefusal) {
  case duty {
    spawn_source.Attacker -> {
      use spawn <- result.map(summoned(checks:, summoned: wanted))
      case spawn.unit_type {
        NonPlayer | Turret ->
          Spawn(
            ..spawn,
            combat: Combat(
              ..spawn.combat,
              fights: brought_fights(checks:, spawn:),
            ),
          )
        Destructible | Harvest | Plant -> spawn
      }
    }
    spawn_source.Defended(health_share:) ->
      called(checks:, summoned: wanted)
      |> result.map(defended_unit(_, health_share))
  }
}

/// A unit an event's players defend: it fights no one, no player can attack it or catch it in
/// an area, and it stands with its share of its health, one point at the least.
fn defended_unit(spawn: Spawn, health_share: Float) -> Spawn {
  let health =
    int.max(1, float.round(int.to_float(spawn.max_health) *. health_share))
  Spawn(
    ..spawn,
    health:,
    combat: Combat(
      ..creature_combat.without_fight(spawn.combat),
      attackable: Attackable(exile: False, dominion: False),
      area_pickable: False,
    ),
  )
}

/// `combatant.attacker_fights` of the spawn's creature, with what the checks' kinds hold of it.
fn brought_fights(checks checks: SummonChecks, spawn spawn: Spawn) -> Bool {
  let SummonChecks(catalog:, kinds:, ..) = checks
  let creature =
    row_of_spawned(tables: catalog.tables, creature_id: spawn.creature_id)
  combatant.attacker_fights(
    kill_named: catalog.kill_named,
    has_attack_row: creature_kind.has_row(kinds:, creature2_id: creature.id),
    no_strike: creature_kind.never_strikes(kinds:, creature2_id: creature.id),
    gives_or_receives_quest: creature_quest.gives_or_receives_quest(creature),
    creature:,
  )
}

/// The run-only spawn of a player's call for a creature (a guild perk's summon): checked as
/// `summoned` checks, but a creature friendly to both player factions stands, since it is
/// there for its caller to click and never fights (the Mobile Guild Bank, `Creature2.51698`).
pub fn called(
  checks checks: SummonChecks,
  summoned summoned: Summoned,
) -> Result(Spawn, SummonRefusal) {
  use #(spawn, left_out) <- result.try(summon_checked(checks:, summoned:))
  case left_out {
    Ok(FriendlyToBoth) | Error(Nil) -> Ok(spawn)
    Ok(ServiceLink as reason)
    | Ok(Dead as reason)
    | Ok(UnservedNode(..) as reason) ->
      Error(WouldNotStart(creature_id: summoned.creature_id, reason:))
  }
}

/// The spawn of a summon through the load's checks, and why a stored spawn of it would not
/// start, if it would not.
fn summon_checked(
  checks checks: SummonChecks,
  summoned summoned: Summoned,
) -> Result(#(Spawn, Result(LeftOut, Nil)), SummonRefusal) {
  let SummonChecks(catalog:, formulas:, kinds:, factions:, vendor_creatures:) =
    checks
  let Summoned(id:, creature_id:, level:, place:) = summoned
  use creature <- result.try(
    valid_creature(catalog:, creature_id:)
    |> result.map_error(FailsTheChecks),
  )
  use row_level <- result.try(case level {
    None -> Ok(None)
    Some(number) if number == unit_properties.high_property_creature_level ->
      Error(NotACreatureLevel(level: number))
    Some(number) ->
      case creature_level.get(catalog.tables, CreatureLevelId(number)) {
        Ok(_) -> Ok(Some(int.to_float(number)))
        Error(Nil) -> Error(NoCreatureLevelRow(level: number))
      }
  })
  let row =
    creature_row(
      looks: catalog.looks,
      factions:,
      id:,
      creature:,
      place:,
      level: row_level,
    )
  use #(checked, _shared) <- result.try(
    load_checks(
      catalog:,
      formulas:,
      kinds:,
      vendor_creatures:,
      shared: nothing_shared(),
      row:,
      has_override: has_chosen_faction(factions:, creature2_id: creature.id),
      unit_type: creature_unit_type.of_creation_type(
        creation_type: creature.creation_type_enum,
      ),
    )
    |> result.map_error(FailsTheChecks),
  )
  // A summon is outside the load's index of visibility prerequisites, so it is shown to
  // every player.
  Ok(#(
    Spawn(..checked.spawn, visibility: None),
    left_out_of(catalog:, checked:),
  ))
}

/// The object of a decor's active prop or a duel's flag, under the run-only id `id`, or why the creature makes
/// none: the creature's row at the place (`creature_row`) through the checks of a static
/// object, of the unit type of its creation type (`creation_type.unit_type`), with its level
/// and Base Health for every type, since a creature the client creates with no health is dead
/// (`0x140457bc5`). A prop is shown to every player: a residence's world holds no index of
/// visibility prerequisites.
pub fn prop_object(
  checks checks: SummonChecks,
  id id: SpawnId,
  creature_id creature_id: Creature2Id,
  place place: Place,
) -> Result(StaticObject, SpawnError) {
  let catalog = checks.catalog
  use creature <- result.try(valid_creature(catalog:, creature_id:))
  let number = paired_unit_type(creature:)
  use unit_type <- result.try(case number {
    0 -> Ok(static_object.Creature)
    _ ->
      static_object.unit_type_of(number)
      |> result.replace_error(NoStaticUnitType(creature_id:, unit_type: number))
  })
  let row =
    creature_row(
      looks: catalog.looks,
      factions: checks.factions,
      id:,
      creature:,
      place:,
      level: None,
    )
  use #(object, _) <- result.try(object_checks(catalog:, row:, unit_type:))
  use vitals <- result.map(creature_vitals(catalog:, creature:, row:))
  static_object.StaticObject(
    ..object,
    level: Some(vitals.level),
    health: Some(static_object.Health(
      value: vitals.health,
      max: vitals.max_health,
    )),
  )
}

/// The unit type a creature the server places by the client's data stands as: its
/// CreationTypeEnum, but 18 (BindPoint) is unit type 19 and 20 (SimpleCollidable) is unit
/// type 32, which the world database stores as it does (`creation_type.unit_type`).
pub fn paired_unit_type(creature creature: Creature2) -> Int {
  creation_type.unit_type(creation_type.kind_of(creature.creation_type_enum))
}

/// The creature ids of the spawns that start in a selection, its static objects apart.
pub fn started_creatures(selection selection: Selection) -> Set(Int) {
  dict.values(selection.worlds)
  |> list.flat_map(fn(world) { dict.values(world.by_id) })
  |> list.map(fn(started) { started.creature_id.value })
  |> set.from_list
}

/// The row of a creature standing at a place, of the unit type its
/// `CreationTypeEnum` gives (`creature_unit_type.of_creation_type`): the world,
/// zone, position and facing of the place, the display and the outfit that
/// `Looks` gives the creature's groups, and for both factions the creature's chosen
/// faction when the table has one (`creature_faction`), else `Creature2.factionId`,
/// as the world database sends them (`opcode.0x262.creature`). The
/// row's health is none; its level is `level`, none for the creature's `minLevel`.
pub fn creature_row(
  looks looks: Looks,
  factions factions: Factions,
  id id: SpawnId,
  creature creature: Creature2,
  place place: Place,
  level level: Option(Float),
) -> Row {
  let facing = start_place.facing(place)
  let chosen =
    creature_faction.faction_for(
      factions:,
      creature2_id: creature.id,
      own: creature.faction_id,
    )
  Row(
    id:,
    entity_type: creature_unit_type.entity_type(
      unit_type: creature_unit_type.of_creation_type(
        creation_type: creature.creation_type_enum,
      ),
    ),
    creature_id: creature.id,
    world_id: start_place.world_id(place),
    area_id: start_place.world_zone_id(place),
    x: start_place.x(place),
    y: start_place.y(place),
    z: start_place.z(place),
    rotation_x: facing.yaw,
    rotation_y: facing.pitch,
    rotation_z: facing.roll,
    display_info_id: first_display(
      looks:,
      group: creature.creature2_display_group_id,
    )
      |> result.unwrap(0),
    outfit_info_id: first_outfit(
      looks:,
      group: creature.creature2_outfit_group_id,
    )
      |> result.unwrap(0),
    faction_id: chosen,
    base_faction_id: chosen,
    world_object_id: 0,
    world_socket_id: 0,
    health: None,
    level:,
  )
}

/// The NonPlayer row with the creature's chosen faction as both its faction and its
/// base faction, when the creature_faction table has a row for the creature, whatever
/// its row held; a row of a creature without one is unchanged. It runs before `left_out_of`, so a creature
/// whose own faction is Friendly to both player factions starts when its chosen one
/// is not.
fn with_chosen_faction(factions factions: Factions, row row: Row) -> Row {
  case creature_faction.chosen_of(factions:, creature2_id: row.creature_id) {
    Ok(chosen) -> Row(..row, faction_id: chosen, base_faction_id: chosen)
    Error(Nil) -> row
  }
}

/// Whether the creature_faction table has a row for the creature.
fn has_chosen_faction(
  factions factions: Factions,
  creature2_id creature2_id: Int,
) -> Bool {
  result.is_ok(creature_faction.chosen_of(factions:, creature2_id:))
}

/// A sentence that says why a summon makes no spawn, which the player's system
/// chat line carries.
pub fn describe_refusal(refusal refusal: SummonRefusal) -> String {
  case refusal {
    NoCreatureLevelRow(level:) ->
      "CreatureLevel " <> int.to_string(level) <> " has no row"
    NotACreatureLevel(level:) ->
      "CreatureLevel "
      <> int.to_string(level)
      <> " holds the values of the properties from 100 up, and is no level"
    FailsTheChecks(error:) -> describe(error:)
    WouldNotStart(creature_id: Creature2Id(creature_id), reason:) ->
      "Creature2 "
      <> int.to_string(creature_id)
      <> " would not start as a spawn: "
      <> describe_left_out(reason)
  }
}

/// What the selection found of one row.
type Judged {
  /// A row of another entity type, counted and nothing else.
  Other(row: Row)
  /// A NonPlayer row the load refuses.
  Refused(Refusal)
  /// A NonPlayer row left out, for a reason.
  Excluded(row: Row, reason: LeftOut)
  /// A NonPlayer row that starts.
  Started(checked: Checked)
  /// A static object row that passed the client's checks: the object is sent.
  ObjectSent(row: Row, object: StaticObject, visibility: Option(PrerequisiteId))
  /// A static object row the client would create dead, left out.
  ObjectDead(row: Row)
}

/// Whether the client would create the object dead: a type 13 or 32 object with
/// health 0 (`0x140457bc5`: types 4, 8, 10, 11, 12, 14 and 19 are in the set never
/// created dead, 13 and 32 are not, opcode.0x262.simple).
fn created_dead(object: StaticObject) -> Bool {
  case object.unit_type {
    static_object.Creature
    | static_object.Turret
    | static_object.SimpleCollidable ->
      option.map(object.health, fn(health) { health.value })
      |> option.unwrap(0)
      == 0
    static_object.Door
    | static_object.Collectible
    | static_object.Simple
    | static_object.Platform
    | static_object.Mailbox
    | static_object.InstancePortal
    | static_object.BindPoint -> False
  }
}

/// The display and the outfit a creature of each group stands with: the first
/// entry of each group, a server choice, since the client's weighted pick runs
/// only for spawns it makes itself (`0x1404846c0`, `opcode.0x262.creature`).
pub opaque type Looks {
  Looks(first_displays: Dict(Int, Int), first_outfits: Dict(Int, Int))
}

/// The looks of the groups of the tables.
pub fn looks(tables tables: table_store.Tables) -> Looks {
  Looks(
    first_displays: list.fold(
      creature2_display_group_entry.all(tables),
      dict.new(),
      fn(found, entry) {
        first_kept(
          found:,
          group: entry.creature2_display_group_id,
          entry: entry.creature2_display_info_id,
        )
      },
    ),
    first_outfits: list.fold(
      creature2_outfit_group_entry.all(tables),
      dict.new(),
      fn(found, entry) {
        first_kept(
          found:,
          group: entry.creature2_outfit_group_id,
          entry: entry.creature2_outfit_info_id,
        )
      },
    ),
  )
}

/// The display a creature of the display group stands with, when the group has an entry.
pub fn first_display(looks looks: Looks, group group: Int) -> Result(Int, Nil) {
  dict.get(looks.first_displays, group)
}

/// The outfit a creature of the outfit group stands with, when the group has an entry.
pub fn first_outfit(looks looks: Looks, group group: Int) -> Result(Int, Nil) {
  dict.get(looks.first_outfits, group)
}

/// The tables' lookups by something other than an id, built once.
fn catalog(
  tables tables: table_store.Tables,
  kinds kinds: Kinds,
  kills kills: Set(Int),
  rows rows: List(Row),
  sets sets: Sets,
  standing_creatures standing_creatures: Set(Int),
) -> Catalog {
  let lookups =
    Catalog(
      healths: dict.new(),
      objective_named: dict.keys(sets.by_creature)
        |> set.from_list
        |> set.union(dungeon_event.standing_creatures(tables:))
        |> set.union(standing_creatures),
      tables:,
      captures: captures_of(tables:, rows:),
      overrides: overrides(rows: creature2_override_properties.all(tables)),
      display_groups: list.fold(
        creature2_display_group_entry.all(tables),
        dict.new(),
        fn(found, entry) {
          dict.upsert(found, entry.creature2_display_group_id, fn(held) {
            set.insert(
              option.unwrap(held, set.new()),
              entry.creature2_display_info_id,
            )
          })
        },
      ),
      looks: looks(tables:),
      outfits: set.from_list(
        list.map(creature2_outfit_info.all(tables), fn(row) { row.id }),
      ),
      factions: faction_level.build(tables:),
      worlds: set.from_list(list.map(world.all(tables), fn(row) { row.id })),
      property_rows: property_rows(tables:),
      run_stopped_by: crowd_control.stopping_mask(tables:),
      special_plans: special_plans(tables:, kinds:),
      kill_named: combatant.kill_named(tables:, kills:),
    )
  Catalog(..lookups, healths: healths_of(catalog: lookups, rows:))
}

/// A special's Spell4 id and the reading its cast is made by: a boss's cast goes without some
/// rows an ordinary creature's is refused for (`creature_attack.cast_rows`).
type SpecialKey =
  #(Int, creature_attack.Reading)

/// A special's plan with what each of its gos carries: the states it puts on a struck unit
/// (genesis_prime/shared/creature/creature_attack `states_named`) and its move of the creature
/// itself (`move_named`), one pair per go in order, read once for the spell. `carried` is the
/// first state or move row the load does not carry when there is one. `effects` are the spell's
/// rows, from which a spell with no area row is checked to aim at its target alone.
type SpecialPlan {
  SpecialPlan(
    spell: Spell,
    /// The children a kit's spell starts (`creature_attack.proxies`).
    proxies: List(creature_attack.Proxy),
    /// The spells a unit must not be under to be struck, and how long a selected one stays
    /// under this spell (`creature_attack.leaves_out`, `holds_ms`).
    leaves_out: List(Spell4Id),
    holds_ms: Int,
    effects: List(spell4_effects.Spell4Effects),
    carried: Result(List(Carried), creature_attack.Unevaluated),
  )
}

/// What a go of a special carries besides its damage.
type Carried {
  Carried(
    states: List(creature_combat.GoState),
    move: Option(forced_move.Move),
    turn: Option(creature_combat.Turn),
  )
}

/// The plan of each spell a kind lists as a special (`creature_attack.creature_spell`), by Spell4
/// id and reading: the gos and the hold of a special come from it, and the states of each go.
/// The plan's rows are grouped once, and only when a kind lists a special.
fn special_plans(
  tables tables: table_store.Tables,
  kinds kinds: Kinds,
) -> Dict(SpecialKey, Result(SpecialPlan, PlanError)) {
  let keys =
    list.flat_map([kinds.default, ..dict.values(kinds.by_creature)], fn(kind) {
      list.map(kind.specials, fn(special) {
        #(special.spell4_id, special.reading)
      })
    })
    |> list.unique
  case keys {
    [] -> dict.new()
    _ -> {
      let sources = spell_plan.sources_of(tables:)
      let planned = fn(keys: List(SpecialKey)) {
        list.map(keys, fn(key) {
          let #(spell4_id, reading) = key
          #(key, special_plan(tables:, sources:, spell4_id:, reading:))
        })
        |> dict.from_list
      }
      with_child_plans(plans: planned(keys), planned:)
    }
  }
}

/// `plans` with a plan for each child its spells start, and each child of those, by the same
/// reading.
fn with_child_plans(
  plans plans: Dict(SpecialKey, Result(SpecialPlan, PlanError)),
  planned planned: fn(List(SpecialKey)) ->
    Dict(SpecialKey, Result(SpecialPlan, PlanError)),
) -> Dict(SpecialKey, Result(SpecialPlan, PlanError)) {
  let children =
    dict.to_list(plans)
    |> list.flat_map(fn(entry) {
      let #(#(_, reading), plan) = entry
      result.map(plan, fn(plan) {
        list.map(plan.proxies, fn(proxy) { #(proxy.spell4_id, reading) })
      })
      |> result.unwrap([])
    })
    |> list.unique
    |> list.filter(fn(key) { !dict.has_key(plans, key) })
  case children {
    [] -> plans
    [_, ..] ->
      with_child_plans(plans: dict.merge(plans, planned(children)), planned:)
  }
}

/// The plan of the special, or the child, `spell4_id` by this reading: `SpecialWithNoPlan`
/// where the load made none.
fn plan_of(
  catalog catalog: Catalog,
  creature_id creature_id: Creature2Id,
  spell4_id spell4_id: Int,
  reading reading: creature_attack.Reading,
) -> Result(Result(SpecialPlan, PlanError), SpawnError) {
  dict.get(catalog.special_plans, #(spell4_id, reading))
  |> result.replace_error(SpecialWithNoPlan(creature_id:, spell4_id:))
}

fn special_plan(
  tables tables: table_store.Tables,
  sources sources: spell_plan.Sources,
  spell4_id spell4_id: Int,
  reading reading: creature_attack.Reading,
) -> Result(SpecialPlan, PlanError) {
  let all = creature_attack.with_children(tables:, sources:, reading:)
  use spell <- result.map(creature_attack.creature_spell(
    tables:,
    sources: creature_attack.planned_sources(
      tables:,
      sources:,
      spell4_id:,
      reading: all,
    ),
    spell4_id:,
  ))
  let children =
    creature_attack.proxies(tables:, sources:, spell4_id:, reading:)
  let leaves_out = creature_attack.leaves_out(tables:, spell4_id:, reading: all)
  let carried =
    spell_plan.go_numbers(go_count: list.length(spell_plan.go_times_ms(spell:)))
    |> list.try_map(fn(go) {
      use states <- result.try(creature_attack.states_named(
        tables:,
        spell4_id:,
        go:,
        reading: all,
      ))
      use move <- result.map(creature_attack.move_named(
        tables:,
        spell4_id:,
        go:,
      ))
      case creature_attack.turn_named(tables:, spell4_id:, go:, reading: all) {
        Some(turn) -> Carried(states:, move: None, turn: Some(turn))
        None -> Carried(states:, move:, turn: None)
      }
    })
  // The kind's check refuses a spell whose children or area prerequisite are not taken
  // (`creature_attack.special_checked`); here the first such refusal fails the spawn load.
  SpecialPlan(
    spell:,
    proxies: result.map(children, fn(found) { found.0 }) |> result.unwrap([]),
    leaves_out: result.unwrap(leaves_out, []),
    holds_ms: creature_attack.holds_ms(sources:, spell4_id:, reading: all),
    effects: creature_attack.cast_rows(
      tables:,
      effects: spell_plan.effects_of(sources:, spell4_id:),
      reading: all,
    ),
    carried: {
      use _ <- result.try(children)
      use _ <- result.try(leaves_out)
      carried
    },
  )
}

/// The display `first_display` gives for the group, read from the entries alone: for a
/// caller that wants one creature's and would build `looks` for it each time.
pub fn group_display(
  tables tables: table_store.Tables,
  group group: Int,
) -> Result(Int, Nil) {
  creature2_display_group_entry.all(tables)
  |> list.find(fn(entry) { entry.creature2_display_group_id == group })
  |> result.map(fn(entry) { entry.creature2_display_info_id })
}

/// The entries of a group by group, with the first one met kept: the tables'
/// rows come in id order, so it is the entry of the lowest id.
fn first_kept(
  found found: Dict(Int, Int),
  group group: Int,
  entry entry: Int,
) -> Dict(Int, Int) {
  dict.upsert(found, group, option.unwrap(_, entry))
}

/// A faction's level toward the Exile player faction and toward the Dominion one,
/// as the client gives them (`faction_level.level`): 0 to 2 Hostile, 3 to 7 Neutral, 8 to
/// 10 Friendly. The levels a row's selection and the planted-rows guard assert.
pub fn faction_levels(
  tables tables: table_store.Tables,
  faction faction: Int,
) -> #(Int, Int) {
  let levels = faction_level.build(tables:)
  #(
    faction_level.level(levels:, from: faction_level.exile_faction, to: faction),
    faction_level.level(
      levels:,
      from: faction_level.dominion_faction,
      to: faction,
    ),
  )
}

/// The Creature2 rows whose `tradeSkillIdStation` is not 0, counted by the measure
/// of the station gap (`station_rows`).
pub type StationRows {
  StationRows(
    /// Rows whose column names a Tradeskill id (not -1).
    named: Int,
    /// The creature ids among them whose Tradeskill id has no Tradeskill row.
    named_without_tradeskill: List(Int),
    /// Rows whose column is -1, which the client reads as any station.
    any: Int,
    /// Rows of either kind that no player faction may attack by the faction's own
    /// levels and that give or receive no quest and have no objective link: the rows
    /// `left_out_for` leaves out as `FriendlyToBoth` if one of them is spawned as a NonPlayer.
    friendly_to_both: Int,
  )
}

/// The measure of the station gap over the client's Creature2 rows: the rows with a station,
/// those that name a Tradeskill id and whether its row exists, those of -1, and those a
/// spawned NonPlayer row of would be left out as Friendly to both (`left_out_for`, with the
/// faction's own levels and health above 0).
pub fn station_rows(tables tables: table_store.Tables) -> StationRows {
  let stations =
    list.filter(creature2.all(tables), fn(row) {
      row.trade_skill_id_station != 0
    })
  let #(any, named) =
    list.partition(stations, fn(row) { row.trade_skill_id_station == -1 })
  let levels = faction_level.build(tables:)
  let friendly_to_both = fn(row: Creature2) {
    let attackable =
      Attackable(
        exile: faction_level.attackable_by(
          levels:,
          player: faction_level.exile_faction,
          unit: row.faction_id,
        ),
        dominion: faction_level.attackable_by(
          levels:,
          player: faction_level.dominion_faction,
          unit: row.faction_id,
        ),
      )
    left_out_for(
      attackable:,
      creature: row,
      vendor: False,
      // A dungeon's event names no station.
      named: False,
      health: 1,
    )
    == Ok(FriendlyToBoth)
  }
  StationRows(
    named: list.length(named),
    named_without_tradeskill: list.filter_map(named, fn(row) {
      case
        tradeskill.get(tables:, id: TradeskillId(row.trade_skill_id_station))
      {
        Ok(_) -> Error(Nil)
        Error(Nil) -> Ok(row.id)
      }
    }),
    any: list.length(any),
    friendly_to_both: list.count(stations, friendly_to_both),
  )
}

/// What the judging of rows carries from row to row, so the spawns that share a
/// value hold one term and the load's term is small (a persistent term keeps the
/// sharing).
type Shared {
  Shared(
    /// The combat values and their context, with the creature's bases, by
    /// creature, level, display, faction and whether the creature moves.
    worked: Dict(#(Int, Int, Int, Int, Bool), #(Combat, CombatContext, Bases)),
    /// Each distinct property list, by itself: the displays and factions of a
    /// creature, and creatures whose numbers are equal, hold one list.
    bases: Dict(Bases, Bases),
  )
}

/// Nothing shared yet.
fn nothing_shared() -> Shared {
  Shared(worked: dict.new(), bases: dict.new())
}

/// A creature's base of each UnitProperty2 id, 0 to 199 in id order.
type Bases =
  List(#(UnitProperty2Id, Float))

/// What the creature brings to a fight: its display's hit radius, whom it may be
/// attacked by, and its defence. With it, the context that works its defence, offence
/// and run speed out again from changed properties (`values_of`).
fn combat_of(
  catalog catalog: Catalog,
  formulas formulas: Formulas,
  kind kind: Kind,
  has_attack_row has_attack_row: Bool,
  no_strike no_strike: Bool,
  creature creature: Creature2,
  level level: Int,
  bases bases: Bases,
  display_info_id display_info_id: Int,
  faction_id faction_id: Int,
  has_override has_override: Bool,
  can_move can_move: Bool,
) -> Result(#(Combat, CombatContext), SpawnError) {
  let creature_id = Creature2Id(creature.id)
  use display <- result.try(
    creature2_display_info.get(
      catalog.tables,
      Creature2DisplayInfoId(display_info_id),
    )
    |> result.replace_error(NoPropertyRow(
      creature_id:,
      table: "Creature2DisplayInfo",
      id: display_info_id,
    )),
  )
  let value = value_in(bases:)
  use own <- result.try(attack_of(
    catalog:,
    formulas:,
    role: AutoAttack,
    spell4_id: kind.attack_spell4_id,
    creature:,
    level:,
    display:,
    value:,
    can_move:,
  ))
  use alternates <- result.try(
    list.try_map(kind.alternate_spell4_ids, fn(spell4_id) {
      attack_of(
        catalog:,
        formulas:,
        role: AutoAttack,
        spell4_id:,
        creature:,
        level:,
        display:,
        value:,
        can_move:,
      )
      |> result.map(fn(built) { #(built.attack, built.effects) })
    }),
  )
  use specials <- result.try(
    list.try_map(kind.specials, fn(ref) {
      attack_of(
        catalog:,
        formulas:,
        role: Special(reading: ref.reading),
        spell4_id: id.Spell4Id(ref.spell4_id),
        creature:,
        level:,
        display:,
        value:,
        can_move:,
      )
      |> result.map(fn(built) {
        #(
          creature_combat.Special(
            attack: built.attack,
            cooldown_ms: ref.cooldown_ms,
            first_ms: ref.first_ms,
            health_above: ref.health_above,
            health_at_most: ref.health_at_most,
          ),
          built,
        )
      })
    }),
  )
  let context =
    CombatContext(
      formulas:,
      scaling: own.scaling,
      attack: own.effects,
      alternates: list.map(alternates, fn(alternate) { alternate.1 }),
      specials: list.map(specials, fn(special) { { special.1 }.effects }),
      children: list.flat_map(specials, fn(special) { { special.1 }.children })
        |> dict.from_list,
      run_land: run_land_of(display:, can_move:),
      difficulty_id: creature.creature2_difficulty_id,
    )
  let #(attackable, hostile_to) =
    reach_of(
      levels: catalog.factions,
      kill_named: catalog.kill_named,
      has_override:,
      creature:,
      faction_id:,
    )
  let combat =
    Combat(
      hit_radius: hit_radius.of_creature(display:),
      attackable:,
      hostile_to:,
      fights: combatant.fights(
        kill_named: catalog.kill_named,
        has_attack_row:,
        no_strike:,
        gives_or_receives_quest: creature_quest.gives_or_receives_quest(
          creature,
        ),
        creature:,
      ),
      area_pickable: combatant.area_pickable(
        kill_named: catalog.kill_named,
        creature:,
      ),
      defence: hit.defence_of(
        formulas:,
        level:,
        value:,
        shield_mitigation_max: value(
          unit_properties.shield_mitigation_max.value,
        ),
      ),
      attack: own.attack,
      alternates: list.map(alternates, fn(alternate) { alternate.0 }),
      specials: list.map(specials, fn(special) { special.0 }),
      interrupt_armor: interrupt_armor_in(value:),
    )
  Ok(#(combat, context))
}

/// A creature's number for a UnitProperty2 id, from its bases or from its properties.
type Value =
  fn(Int) -> Float

/// The number of each id in `bases`, which hold every id 0 to 199.
fn value_in(bases bases: Bases) -> Value {
  let numbers =
    list.map(bases, fn(entry) { #({ entry.0 }.value, entry.1) })
    |> dict.from_list
  fn(number) {
    let assert Ok(found) = dict.get(numbers, number)
      as "bases_of builds every UnitProperty2 id 0 to 199"
    found
  }
}

/// The creature's Interrupt Armor: its property 44 is the maximum
/// (`UnitProperty2.InterruptArmor_Threshold`).
fn interrupt_armor_in(value value: Value) -> creature_combat.InterruptArmor {
  creature_combat.interrupt_armor_of(maximum: value(
    unit_properties.interrupt_armor_threshold.value,
  ))
}

/// What a kind lists a spell as: its auto-attack (the attack and its alternates) or one of its
/// specials. The kind's list decides how a spell with a cast time of 0 is cast (`attack_of`),
/// as the same spell may be listed as either.
type Role {
  AutoAttack
  Special(reading: creature_attack.Reading)
}

/// The attack of the spell `spell4_id` (genesis_prime/unit/creature/creature_life `Attack`),
/// for the creature's own attack, each of its alternates and each of its specials: the spell, the damage effect its difficulty chooses by the effect's caster
/// prerequisite (type 179, `0x14049eeb0`), its blow by the creature formula
/// (`0x140565600`, GameFormula 712), its critical hit chance, severity and
/// strikethrough from its properties, its run speed (Creature2DisplayInfo.runLand
/// times property 100, `0x1405b45e0`) and its reach (the spell's `targetMaxRange`
/// plus `hit_radius`). A special, and an auto-attack with a cast time (`Spell4.castTime` above
/// 0), is a charge, an auto-attack with a cast time of 0 strikes at once (`Instant`): a charge
/// carries that time and its area and anchor (`spell_area.area_of_spell`), the telegraph rows
/// the client makes of it (`telegraph_entries.draws_of`), whether its aim follows the target
/// (`Spell4.propertyFlags` bit 0x2), its gos and its hold
/// (`timeline_of`), and an area it lacks or cannot read fails the load, except a special that
/// has no area row and is aimed at its cast's own target alone (`creature_attack.aimed_alone`
/// checks it again here): it is a `TargetAlone` cast with its gos and hold. A charge on its
/// caster reaches the smaller of the area row's `maxRange` and the farthest point of its hit
/// shapes (`area.farthest_of`: 85469 and 86978 have a `targetMaxRange` of 0 and a 30 m
/// rectangle, 55317 a cone to 5.5 under a `maxRange` of 10). A charge on its target is cast
/// within the spell's own range: the client holds the distance between the two units' edges to
/// `targetMaxRange` (`0x1403b2240`), so its reach is `targetMaxRange` plus the creature's
/// `hit_radius`, with the target's radius added by the fight (`adds_target_radius`). A
/// `targetMaxRange` of 0 is a case the client's check was not read for: the server takes the
/// area row's `maxRange` alone, a server choice. With it, the creature scaling and
/// each damage effect with its formula, which work the blows out again from changed
/// properties.
fn attack_of(
  catalog catalog: Catalog,
  formulas formulas: Formulas,
  role role: Role,
  spell4_id spell4_id: Spell4Id,
  creature creature: Creature2,
  level level: Int,
  display display: creature2_display_info.Creature2DisplayInfo,
  value value: Value,
  can_move can_move: Bool,
) -> Result(Built, SpawnError) {
  let creature_id = Creature2Id(creature.id)
  use spell <- result.try(
    spell4.get(catalog.tables, spell4_id)
    |> result.replace_error(NoPropertyRow(
      creature_id:,
      table: "Spell4",
      id: spell4_id.value,
    )),
  )
  use caster_cc_mask <- result.try(
    crowd_control.mask_of(
      tables: catalog.tables,
      id: spell.spell4_cc_conditions_id_caster,
    )
    |> result.replace_error(NoPropertyRow(
      creature_id:,
      table: "Spell4CCConditions",
      id: spell.spell4_cc_conditions_id_caster,
    )),
  )
  use scaling <- result.try(
    game_formula.get(catalog.tables, id.GameFormulaId(creature_scaling_formula))
    |> result.replace_error(NoPropertyRow(
      creature_id:,
      table: "GameFormula",
      id: creature_scaling_formula,
    )),
  )
  use effects <- result.try(
    creature_attack.formulas(
      tables: catalog.tables,
      spell4_id: spell4_id.value,
      difficulty: creature.creature2_difficulty_id,
    )
    |> result.map_error(fn(unevaluated) {
      AttackNotEvaluated(creature_id:, unevaluated:)
    }),
  )
  let creature_scaling =
    damage.CreatureScaling(
      per_level: scaling.datafloat0,
      base: scaling.datafloat01,
      overflow: scaling.datafloat02,
      divisor: scaling.datafloat03,
    )
  let attack_effects =
    list.map(effects, fn(applied) {
      let #(effect, formula) = applied
      AttackEffect(
        blow: hit.Blow(
          spell4_effects_id: effect.id,
          damage_type: effect.damage_type,
          damage: blow_damage(
            formula:,
            damage_type: effect.damage_type,
            level:,
            scaling: creature_scaling,
            value:,
          ),
          delay_ms: effect.delay_time,
          threat_multiplier: effect.threat_multiplier,
        ),
        formula:,
      )
    })
  let instant = case role {
    AutoAttack -> spell.cast_time <= 0
    Special(..) -> False
  }
  use planned <- result.try(case role {
    AutoAttack -> Ok(Error(Nil))
    Special(reading:) ->
      plan_of(catalog:, creature_id:, spell4_id: spell4_id.value, reading:)
      |> result.map(Ok)
  })
  let plan = case planned {
    Ok(Ok(plan)) -> Some(plan)
    Ok(Error(_)) | Error(Nil) -> None
  }
  use children <- result.try(case plan {
    Some(SpecialPlan(proxies:, ..)) ->
      list.try_map(proxies, fn(proxy) {
        attack_of(
          catalog:,
          formulas:,
          role:,
          spell4_id: id.Spell4Id(proxy.spell4_id),
          creature:,
          level:,
          display:,
          value:,
          can_move:,
        )
        |> result.map(fn(built) { #(proxy, built) })
      })
    None -> Ok([])
  })
  let read_area = fn() {
    spell_area.area_of_spell(tables: catalog.tables, spell4_id: spell4_id)
    |> result.map_error(fn(error) { AttackAreaNotRead(creature_id:, error:) })
  }
  use cast <- result.try(case instant {
    True ->
      case boss_ability.strikes_its_cone(spell4_id: spell4_id.value) {
        False -> Ok(creature_combat.Instant)
        True -> {
          use found <- result.try(read_area())
          case found {
            Some(spell_area.CreatureArea(row:, inside:, ..)) ->
              Ok(creature_combat.InCone(area: row, inside:))
            None ->
              Error(ChargeHasNoArea(creature_id:, spell4_id: spell4_id.value))
          }
        }
      }
    False -> {
      use found <- result.try(read_area())
      use area_read <- result.try(case found, role {
        None, AutoAttack ->
          Error(ChargeHasNoArea(creature_id:, spell4_id: spell4_id.value))
        // A special with no area row strikes its cast's own target alone, when the rows say so
        // (`creature_attack.aimed_alone`, which `creature_attack.special_checked` also runs):
        // its gos strike that target. A special whose plan the load could not make is refused
        // by `timeline_of`.
        None, Special(..) ->
          case plan {
            Some(SpecialPlan(effects:, ..)) ->
              creature_attack.aimed_alone(
                tables: catalog.tables,
                spell:,
                effects:,
              )
              |> result.map_error(fn(unevaluated) {
                AttackNotEvaluated(creature_id:, unevaluated:)
              })
              |> result.replace(None)
            None -> Ok(None)
          }
        Some(_), Special(..) | Some(_), AutoAttack -> Ok(found)
      })
      let inside = case area_read {
        Some(spell_area.CreatureArea(inside:, ..)) -> inside
        None -> area.InsideRow
      }
      use #(gos, hold_ms) <- result.try(timeline_of(
        catalog:,
        role:,
        creature_id:,
        spell4_id:,
        cast_ms: spell.cast_time,
        applied: list.map(effects, fn(applied) { applied.0 }),
        inside:,
        children:,
        planned:,
      ))
      use field <- result.map(case area_read {
        Some(_) -> field_of(catalog:, creature_id:, plan:)
        None -> Ok(None)
      })
      case area_read {
        Some(spell_area.CreatureArea(row: area_row, inside:, anchor:)) ->
          creature_combat.Charged(
            cast_ms: spell.cast_time,
            area: area_row,
            inside:,
            anchor:,
            draws: telegraph_entries.draws_of(
              tables: catalog.tables,
              spell4_id:,
            ),
            aims_at_target: spell_effect.has_flag(
              flags: spell.property_flags,
              bit: 0x2,
            ),
            gos:,
            hold_ms:,
            field:,
          )
        None ->
          creature_combat.TargetAlone(cast_ms: spell.cast_time, gos:, hold_ms:)
      }
    }
  })
  let #(reach, adds_target_radius) = case cast {
    creature_combat.Charged(area: row, inside:, anchor:, ..) ->
      case anchor {
        area.FollowsCaster | area.FixedAtCaster -> #(
          case area.farthest_of(inside:) {
            Some(farthest) -> float.min(row.max_range, farthest)
            None -> row.max_range
          },
          False,
        )
        area.FollowsTarget | area.FixedAtTarget ->
          case spell.target_max_range == 0.0 {
            True -> #(row.max_range, False)
            False -> #(
              spell.target_max_range +. hit_radius.of_creature(display:),
              True,
            )
          }
      }
    creature_combat.Instant | creature_combat.InCone(..) -> #(
      spell.target_max_range +. hit_radius.of_creature(display:),
      False,
    )
    creature_combat.TargetAlone(..) -> #(
      spell.target_max_range +. hit_radius.of_creature(display:),
      True,
    )
  }
  let attack =
    creature_combat.Attack(
      spell4_id: spell4_id,
      offence: offence_of(
        formulas:,
        level:,
        blows: list.map(attack_effects, fn(effect) { effect.blow }),
        value:,
      ),
      run_speed: run_speed_of(
        run_land: run_land_of(display:, can_move:),
        value:,
      ),
      reach:,
      adds_target_radius:,
      cast:,
      caster_cc_mask:,
      run_stopped_by: catalog.run_stopped_by,
      cast_bar: case plan {
        Some(SpecialPlan(spell:, ..)) ->
          spell.cast_bar == spell_plan.ShowsCastBar
        None -> False
      },
      leaves_out: case plan {
        Some(plan) -> plan.leaves_out
        None -> []
      },
      holds_ms: case plan {
        Some(plan) -> plan.holds_ms
        None -> 0
      },
      area_effects: creature_attack.area_effects(
        tables: catalog.tables,
        spell4_id: spell4_id.value,
      ),
      gates: creature_attack.movement_gates(
        tables: catalog.tables,
        effects: list.map(effects, fn(applied) { applied.0 }),
      ),
    )
  Ok(Built(
    attack:,
    scaling: creature_scaling,
    effects: attack_effects,
    children: list.flat_map(children, fn(child) {
      let #(_, built) = child
      [#(built.attack.spell4_id.value, built.effects), ..built.children]
    }),
  ))
}

/// The field a special's cast leaves: a ChanneledField's, with the finish its channel has
/// and the unit its Spell4Base names. A named creature the tables lack, or lack a display
/// of, fails the load.
fn field_of(
  catalog catalog: Catalog,
  creature_id creature_id: Creature2Id,
  plan plan: Option(SpecialPlan),
) -> Result(Option(creature_combat.Field), SpawnError) {
  case plan {
    Some(SpecialPlan(spell:, ..)) if spell.method == spell_plan.ChanneledField -> {
      use unit <- result.map(field_unit_of(catalog:, creature_id:, spell:))
      Some(creature_combat.Field(
        finish_after_ms: spell_plan.finish_after_ms(spell:),
        unit:,
      ))
    }
    Some(_) | None -> Ok(None)
  }
}

/// The unit of the creature the spell's Spell4Base names
/// (`Spell4Base.creature2IdPositionalAoe`), none for a base that names none.
fn field_unit_of(
  catalog catalog: Catalog,
  creature_id creature_id: Creature2Id,
  spell spell: spell_plan.Spell,
) -> Result(Option(field_unit.FieldUnit), SpawnError) {
  use base <- result.try(
    spell4_base.get(catalog.tables, spell.spell4_base_id)
    |> result.replace_error(NoPropertyRow(
      creature_id:,
      table: "Spell4Base",
      id: spell.spell4_base_id.value,
    )),
  )
  let Creature2Id(named) = spell4_base.creature2_id_positional_aoe(base)
  use <- bool.guard(when: named == 0, return: Ok(None))
  let missing = fn(table, id) {
    FieldUnitNotRead(
      creature_id:,
      spell4_id: spell.spell4_id.value,
      table:,
      id:,
    )
  }
  use row <- result.try(
    creature2.get(catalog.tables, Creature2Id(named))
    |> result.replace_error(missing("Creature2", named)),
  )
  // The unit is sent as type 10, which another creature's row would not be.
  use <- bool.guard(
    when: row.creation_type_enum != field_unit.creation_type,
    return: Error(missing("Creature2 (CreationTypeEnum 10)", named)),
  )
  use display_info_id <- result.try(
    first_display(looks: catalog.looks, group: row.creature2_display_group_id)
    |> result.replace_error(missing(
      "Creature2DisplayGroupEntry of group",
      row.creature2_display_group_id,
    )),
  )
  use _display <- result.map(
    creature2_display_info.get(
      catalog.tables,
      Creature2DisplayInfoId(display_info_id),
    )
    |> result.replace_error(missing("Creature2DisplayInfo", display_info_id)),
  )
  Some(field_unit.FieldUnit(
    creature_id: Creature2Id(named),
    display_info_id:,
    faction_id: row.faction_id,
  ))
}

/// An attack as `attack_of` builds it: the creature's damage scaling and the attack's damage
/// effects, from which a property change works its blows out again, and the damage effects of
/// each child below it, by the child's Spell4 id.
type Built {
  Built(
    attack: Attack,
    scaling: damage.CreatureScaling,
    effects: List(AttackEffect),
    children: List(#(Int, List(AttackEffect))),
  )
}

/// The gos of a charge and the hold after it. A special has the gos of
/// its plan (`spell_plan.go_times_ms`): each go the `applied` damage rows name strikes with those
/// rows' blows inside the hit shapes its phase names that the client is drawing then
/// (`spell_area.hit_shapes_by_go`), a go with no such rows or no such shape strikes nobody, and
/// the hold is the summed `delay_ms` and `duration_ms` of its NpcExecutionDelay rows at the
/// cast's last go. An auto-attack with a cast time has one go at its cast time that strikes with
/// every applied row inside `inside`, no state and no hold, whether or not another kind lists
/// its spell as a special: states are a special's. A special the plan could not read, one with
/// no go time, one whose shapes cannot be read or one with a state row the load does not carry
/// (`creature_attack.special_checked` refuses it first) fails the load. A special with no area row
/// passes `InsideRow`: its gos strike one unit, the cast's target, so no shape is read.
fn timeline_of(
  catalog catalog: Catalog,
  role role: Role,
  creature_id creature_id: Creature2Id,
  spell4_id spell4_id: Spell4Id,
  cast_ms cast_ms: Int,
  applied applied: List(spell4_effects.Spell4Effects),
  inside inside: area.Inside,
  children children: List(#(creature_attack.Proxy, Built)),
  planned planned: Result(Result(SpecialPlan, PlanError), Nil),
) -> Result(#(List(creature_combat.Go), Int), SpawnError) {
  case planned {
    Error(Nil) ->
      Ok(#(
        [
          creature_combat.Go(
            at_ms: cast_ms,
            phase: 0,
            strike: Some(creature_combat.GoStrike(
              spell4_effects_ids: list.map(applied, fn(row) { row.id }),
              inside:,
              states: [],
              faced: None,
            )),
            move: None,
            turn: None,
            starts: [],
          ),
        ],
        0,
      ))
    Ok(Error(error)) ->
      Error(SpecialNotPlanned(creature_id:, spell4_id: spell4_id.value, error:))
    Ok(Ok(SpecialPlan(spell:, carried:, ..))) -> {
      let times_ms = spell_plan.go_times_ms(spell:)
      use carried <- result.try(
        result.map_error(carried, fn(unevaluated) {
          AttackNotEvaluated(creature_id:, unevaluated:)
        }),
      )
      use shapes <- result.map(
        spell_area.hit_shapes_by_go(
          tables: catalog.tables,
          spell4_id:,
          go_times_ms: times_ms,
        )
        |> result.map_error(fn(error) {
          AttackAreaNotRead(creature_id:, error:)
        }),
      )
      let last = list.length(times_ms) - 1
      let hold_ms =
        spell_plan.in_phase(
          spell:,
          phase: last,
          spent: None,
          as_kind: spell_plan.as_delay,
        )
        |> list.fold(0, fn(held, delay) {
          held + delay.delay_ms + delay.duration_ms
        })
      let faces = case role {
        Special(reading: creature_attack.Kit(..)) -> True
        Special(reading: creature_attack.Ordinary) | AutoAttack -> False
      }
      let #(gos, later) =
        list.zip(list.zip(times_ms, shapes), carried)
        |> list.index_map(fn(go, index) {
          let #(#(at_ms, inside), Carried(states:, move:, turn:)) = go
          let starts = starts_of(children:, go: index)
          let #(delayed, now) =
            list.partition(states, fn(state) { state.row.delay_ms > 0 })
          let selects =
            delayed != []
            || list.any(starts, fn(child) {
              case child.on {
                creature_combat.OnEachStruck(..) -> True
                creature_combat.OnBoss | creature_combat.OnTarget -> False
              }
            })
          let strike =
            strike_of_go(
              tables: catalog.tables,
              applied:,
              states: now,
              selects:,
              faces:,
              go: index,
              inside:,
            )
          #(
            creature_combat.Go(
              at_ms:,
              phase: index,
              strike:,
              move:,
              turn:,
              starts:,
            ),
            later_gos(at_ms:, phase: index, delayed:, inside:),
          )
        })
        |> list.unzip
      // The later gos come after a plan go of the same time: the sort keeps the first first.
      let gos =
        list.append(gos, list.flatten(later))
        |> list.sort(fn(a, b) { int.compare(a.at_ms, b.at_ms) })
      #(gos, hold_ms)
    }
  }
}

/// The children go `go` starts, in their Proxy rows' order, each row's by rising delay.
fn starts_of(
  children children: List(#(creature_attack.Proxy, Built)),
  go go: Int,
) -> List(creature_combat.Child) {
  list.flat_map(children, fn(child) {
    let #(proxy, built) = child
    use <- bool.guard(
      when: !spell_effect.names_phase(phase_flags: proxy.phase_flags, phase: go),
      return: [],
    )
    list.map(proxy.delays_ms, fn(after_ms) {
      creature_combat.Child(after_ms:, on: proxy.on, attack: built.attack)
    })
  })
}

/// The later gos of a go's delayed state rows, one for each delay: the states alone, on the
/// units the go at `at_ms` selected, with its phase.
fn later_gos(
  at_ms at_ms: Int,
  phase phase: Int,
  delayed delayed: List(creature_combat.GoState),
  inside inside: Option(area.Inside),
) -> List(creature_combat.Go) {
  case inside {
    None -> []
    Some(inside) ->
      list.map(delayed, fn(state) { state.row.delay_ms })
      |> list.unique
      |> list.map(fn(delay_ms) {
        let states =
          list.filter(delayed, fn(state) { state.row.delay_ms == delay_ms })
          |> list.map(fn(state) {
            creature_combat.GoState(
              ..state,
              row: crowd_control.Row(..state.row, delay_ms: 0),
            )
          })
        creature_combat.Go(
          at_ms: at_ms + delay_ms,
          phase:,
          strike: Some(creature_combat.GoStrike(
            spell4_effects_ids: [],
            states:,
            inside:,
            faced: None,
          )),
          move: None,
          turn: None,
          starts: [],
        )
      })
  }
}

/// What go `go` of a special strikes with: the applied damage rows whose phase flags name it
/// and the states it puts on the struck unit (`states`), inside the hit shapes the go's phase
/// names that the client draws then (`inside`, `None` when the spell has hit rows and none is
/// drawn). A go with states and no damage row still strikes: its strike has no blow and
/// carries the states; so does a go that only chooses whom its delayed states and children fall
/// on (`selects`). Nothing when no row, no state and no choice or no shape is left. For a
/// boss's cast (`faces`), a damage row's facing gate is judged for each unit at the go.
fn strike_of_go(
  tables tables: table_store.Tables,
  applied applied: List(spell4_effects.Spell4Effects),
  states states: List(creature_combat.GoState),
  selects selects: Bool,
  faces faces: Bool,
  go go: Int,
  inside inside: Option(area.Inside),
) -> Option(creature_combat.GoStrike) {
  let named =
    list.filter(applied, fn(row) {
      spell_effect.names_phase(phase_flags: row.phase_flags, phase: go)
    })
  case inside, named == [] && states == [] && !selects {
    None, _ | _, True -> None
    Some(inside), False ->
      Some(
        creature_combat.GoStrike(
          spell4_effects_ids: list.map(named, fn(row) { row.id }),
          inside:,
          states:,
          faced: case faces {
            False -> None
            True ->
              list.find_map(named, fn(row) {
                creature_attack.facing_gate(
                  tables:,
                  prerequisite_id: row.prerequisite_id_target_apply,
                )
              })
              |> option.from_result
          },
        ),
      )
  }
}

/// One effect's damage, worked out here, from the creature's properties: the creature formula
/// (`0x140565600`) from its six attributes (0 to 4, 40) and its Assault Rating (35) and
/// Support Rating (36), times its DamageDealtMultiplier of the effect's damage type
/// (140 + type) for the types physical, tech and magic. Any other type has no multiplier,
/// which is a choice: the client's tooltip takes the larger of the property and a floor of 1
/// or 0 (`UnitProperty2.damage_heal_multipliers`). A formula that reads the struck unit's
/// maximum health or shield is left to that unit's owner to finish with its vitals when the
/// blow lands (`ByTarget`).
fn blow_damage(
  formula formula: damage.Formula,
  damage_type damage_type: Int,
  level level: Int,
  scaling scaling: damage.CreatureScaling,
  value value: Value,
) -> hit.Amount {
  let multiplier = case damage_type.from_value(damage_type) {
    damage_type.Physical | damage_type.Tech | damage_type.Magic ->
      value(unit_properties.damage_dealt_multiplier_spell.value + damage_type)
    damage_type.Heal
    | damage_type.HealShields
    | damage_type.Fall
    | damage_type.Suffocate
    | damage_type.Other(..) -> 1.0
  }
  let creature =
    damage.Creature(
      level:,
      attributes: damage.Attributes(
        strength: value(unit_properties.strength.value),
        dexterity: value(unit_properties.dexterity.value),
        technology: value(unit_properties.technology.value),
        magic: value(unit_properties.magic.value),
        wisdom: value(unit_properties.wisdom.value),
        stamina: value(unit_properties.stamina.value),
      ),
      assault_power: damage.power_of(rating: value(
        unit_properties.assault_rating.value,
      )),
      support_power: damage.power_of(rating: value(
        unit_properties.support_rating.value,
      )),
    )
  case damage.names_target_kind(formula:) {
    True ->
      hit.ByTarget(damage.creature_partial(
        formula:,
        creature:,
        scaling:,
        multiplier:,
      ))
    False ->
      hit.Worked(
        float.round(damage.creature_value(
          formula:,
          creature:,
          scaling:,
          multiplier:,
        )),
      )
  }
}

/// The creature's offence: `blows`, and its critical hit chance, severity and
/// strikethrough from the base properties 102, 127 and 104 with no rating. It lands no
/// multi-hit: the row of the creature's base values, CreatureLevel 101, has 0 in
/// `unitPropertyValue54` (the chance, 154) and `unitPropertyValue12` (the size, 112).
fn offence_of(
  formulas formulas: Formulas,
  level level: Int,
  blows blows: List(hit.Blow),
  value value: Value,
) -> hit.Offence {
  hit.Offence(
    blows:,
    crit_chance: rating.to_fraction(
      formula: formulas.crit_chance,
      level:,
      base: value(unit_properties.base_crit_chance.value),
      rating: 0.0,
    ),
    crit_severity: rating.to_fraction(
      formula: formulas.crit_severity,
      level:,
      base: value(unit_properties.critical_hit_severity_multiplier.value),
      rating: 0.0,
    ),
    strikethrough: rating.to_fraction(
      formula: formulas.strikethrough,
      level:,
      base: value(unit_properties.base_avoid_reduce_chance.value),
      rating: 0.0,
    ),
    multi_chance: 0.0,
    multi_size: 0.0,
  )
}

/// The run speed of the creature's display on land: its runLand, or 0 for a creature
/// that cannot move (`creature_unit_type.can_move`), which the server never moves (a
/// server choice: some turret displays carry a run speed, Creature2DisplayInfo 39655,
/// which a turret never uses).
fn run_land_of(
  display display: creature2_display_info.Creature2DisplayInfo,
  can_move can_move: Bool,
) -> Float {
  use <- bool.guard(when: !can_move, return: 0.0)
  display.run_land
}

/// The creature's run speed: its display's runLand times property 100
/// (`0x1405b45e0`).
fn run_speed_of(run_land run_land: Float, value value: Value) -> Float {
  run_land *. value(unit_properties.move_speed_multiplier.value)
}

/// The GameFormula row whose values scale a creature caster's damage
/// (`0x140565600`).
const creature_scaling_formula = 712

/// A creature's base of every UnitProperty2 id 0 to 199 at `level` (the client's
/// `GetCreatureProperty`, `0x1404585c0`): the creature's own override of the id when
/// it has one (Creature2OverrideProperties); else the id's default when the row's
/// flags bit 0 is set; else the CreatureLevel value times the archetype, difficulty
/// and tier multipliers of the id, each product held as a 32-bit float. An id below 100
/// reads the CreatureLevel row of `level`, the others the last row
/// (`CreatureLevel.101`) at the column of the id minus 100. A difficulty with no row
/// multiplies by 1.0, but for difficulty 0's health (`difficulty_of`). Base Health
/// (property 7) then adds Stamina's (`with_stamina`). A creature whose level, tier or
/// archetype has no row, or an id with no UnitProperty2 row, fails the load.
fn bases_of(
  tables tables: table_store.Tables,
  overrides overrides: Dict(#(Int, Int), Float),
  property_rows property_rows: Dict(Int, #(Float, Int)),
  row row: Creature2,
  level level: Int,
) -> Result(Bases, SpawnError) {
  let creature_id = Creature2Id(row.id)
  let missing = fn(table, id) { NoPropertyRow(creature_id:, table:, id:) }
  use own <- result.try(
    creature_level.get(tables, CreatureLevelId(level))
    |> result.replace_error(missing("CreatureLevel", level)),
  )
  use last <- result.try(
    creature_level.get(
      tables,
      CreatureLevelId(unit_properties.high_property_creature_level),
    )
    |> result.replace_error(missing(
      "CreatureLevel",
      unit_properties.high_property_creature_level,
    )),
  )
  use tier <- result.try(
    creature2_tier.get(tables, Creature2TierId(row.creature2_tier_id))
    |> result.replace_error(missing("Creature2Tier", row.creature2_tier_id)),
  )
  use arche <- result.try(
    creature2_arche_type.get(
      tables,
      Creature2ArcheTypeId(row.creature2_arche_type_id),
    )
    |> result.replace_error(missing(
      "Creature2ArcheType",
      row.creature2_arche_type_id,
    )),
  )
  use difficulty <- result.try(
    difficulty_of(tables:, row:)
    |> result.replace_error(missing("Creature2Difficulty", health_difficulty)),
  )
  list.zip(
    list.append(
      creature_columns.level_values(row: own),
      creature_columns.level_values(row: last),
    ),
    list.zip(
      creature_columns.archetype_multipliers(row: arche),
      list.zip(difficulty, creature_columns.tier_multipliers(row: tier)),
    ),
  )
  |> list.index_map(fn(columns, index) { #(index, columns) })
  |> list.try_map(fn(entry) {
    let #(index, #(value, #(archetype, #(difficulty, tier)))) = entry
    use #(default, flags) <- result.map(
      dict.get(property_rows, index)
      |> result.replace_error(missing("UnitProperty2", index)),
    )
    let base = case dict.get(overrides, #(row.id, index)) {
      Ok(override) -> override
      Error(Nil) ->
        case int.bitwise_and(flags, 1) {
          0 ->
            value
            |> float32.product(right: archetype)
            |> float32.product(right: difficulty)
            |> float32.product(right: tier)
          _ -> default
        }
    }
    #(UnitProperty2Id(index), base)
  })
  |> result.try(fn(bases) {
    with_stamina(bases:)
    |> result.map_error(fn(property) {
      missing("UnitProperty2", property.value)
    })
  })
}

/// The Creature2Difficulty row whose multipliers retail gave the health of a creature of
/// difficulty 0.
const health_difficulty = 1

/// The difficulty multiplier of each property. The client applies none for a creature of
/// difficulty 0 (`0x1404585c0`, `Creature2.creature2DifficultyId`); its captured healths
/// fit row 1's, so properties 7 and 40 take those. `Error` when row 1 is missing.
fn difficulty_of(
  tables tables: table_store.Tables,
  row row: Creature2,
) -> Result(List(Float), Nil) {
  let multipliers = fn(id) {
    creature2_difficulty.get(tables, Creature2DifficultyId(id))
    |> result.map(creature_columns.difficulty_multipliers)
  }
  let none = list.repeat(1.0, 200)
  case row.creature2_difficulty_id {
    0 ->
      result.map(multipliers(health_difficulty), fn(first) {
        list.index_map(first, fn(multiplier, index) {
          case
            index == unit_properties.base_health.value
            || index == unit_properties.stamina.value
          {
            True -> multiplier
            False -> 1.0
          }
        })
      })
    id -> Ok(result.unwrap(multipliers(id), none))
  }
}

/// The health each point of Stamina adds: the factor the captured healths fit (bezgelor's
/// too), in no client table.
const health_per_stamina = 14.0

/// The most Stamina that adds health, a retail record and in no client table read: the 88
/// captured spawn rows of the world database with more Stamina all stand at property 7 + 14 x
/// this, and so do the 167 Jabbithole pages of such creatures, none at an uncapped value.
const most_stamina = 1_000_000.0

/// `bases` with Base Health (property 7) raised by 14 times Stamina (property 40), which
/// counts up to `most_stamina`, each step a 32-bit float.
fn with_stamina(bases bases: Bases) -> Result(Bases, UnitProperty2Id) {
  let read = fn(property) {
    list.key_find(bases, property) |> result.replace_error(property)
  }
  use health <- result.try(read(unit_properties.base_health))
  use stamina <- result.map(read(unit_properties.stamina))
  list.key_set(
    bases,
    unit_properties.base_health,
    float32.sum(
      health,
      right: float.min(stamina, most_stamina)
        |> float32.product(right: health_per_stamina),
    ),
  )
}

/// Whom the creature of the Creature2 row may be attacked by and whom it fights on sight, at the
/// faction it stands with: what the faction's levels say, but for a creature that fights on
/// sight (`combatant.fights_on_sight`), which is both for both player factions.
pub fn reach_of(
  levels levels: faction_level.Levels,
  kill_named kill_named: Set(Int),
  has_override has_override: Bool,
  creature creature: Creature2,
  faction_id faction_id: Int,
) -> #(Attackable, Hostile) {
  use <- bool.guard(
    when: combatant.fights_on_sight(kill_named:, has_override:, creature:),
    return: #(
      Attackable(exile: True, dominion: True),
      Hostile(exile: True, dominion: True),
    ),
  )
  #(
    Attackable(
      exile: faction_level.attackable_by(
        levels:,
        player: faction_level.exile_faction,
        unit: faction_id,
      ),
      dominion: faction_level.attackable_by(
        levels:,
        player: faction_level.dominion_faction,
        unit: faction_id,
      ),
    ),
    faction_level.hostile_to_players(levels:, faction_id:),
  )
}

/// The reason a row that passed the load checks does not start, or `Error(Nil)`
/// for a row that does, in the order of the decode: Friendly to both
/// player factions (no player may attack it, which a creature that fights on sight is not,
/// `combatant.fights_on_sight`) and no quest, no objective link, no creature set, no taxi
/// node, no ResourceConversionGroup, no stored vendor row and no dungeon's event that needs
/// it (a server choice, as for a flight master: a player clicks one that sells or converts
/// and never fights it), a portal link and no quest,
/// health 0. A creature that gives or receives a quest passes the first and second, and
/// one with an objective link passes the first: the client marks
/// its quest kinds from its own Creature2 row (`0x1405a8d40`), and a Friendly
/// giver is no target (`0x1403ad540`). A creature with no faction (0) is Neutral
/// to both player factions and starts like any other (`0x14045a950.faction_zero`).
fn left_out_of(
  catalog catalog: Catalog,
  checked checked: Checked,
) -> Result(LeftOut, Nil) {
  let tables = catalog.tables
  case checked.spawn.unit_type {
    Harvest ->
      node_left_out(
        tables:,
        creature: checked.creature,
        health: checked.spawn.health,
        health_source: checked.spawn.health_source,
      )
    Plant -> plant_left_out(health: checked.spawn.health)
    NonPlayer | Turret | Destructible ->
      left_out_for(
        attackable: checked.spawn.combat.attackable,
        creature: checked.creature,
        vendor: checked.spawn.vendor,
        named: set.contains(catalog.objective_named, checked.creature.id),
        health: checked.spawn.health,
      )
  }
}

/// Why a harvest node does not start: a node the server does not serve, or one whose spawn
/// records no health above 0. The rules of a NonPlayer do not apply to it.
fn node_left_out(
  tables tables: table_store.Tables,
  creature creature: Creature2,
  health health: Int,
  health_source health_source: HealthSource,
) -> Result(LeftOut, Nil) {
  case harvest_node.of_creature(tables:, creature:) {
    Error(why) -> Ok(UnservedNode(why:))
    Ok(_) ->
      case health_source, health > 0 {
        Recorded, True -> Error(Nil)
        Recorded, False | ClientDefault, _ ->
          Ok(UnservedNode(why: harvest_node.NoHealth))
      }
  }
}

/// A plant starts with any health above 0, recorded or not; one recorded at 0 does not, since
/// the client would create it dead.
fn plant_left_out(health health: Int) -> Result(LeftOut, Nil) {
  case health > 0 {
    True -> Error(Nil)
    False -> Ok(UnservedNode(why: harvest_node.NoHealth))
  }
}

/// `left_out_of` for the values it reads: whom the creature may be attacked by, its row, whether it
/// sells (a stored vendor row names it), whether an objective needs it to stand
/// (`Catalog.objective_named`) and its health.
fn left_out_for(
  attackable attackable: Attackable,
  creature creature: Creature2,
  vendor vendor: Bool,
  named named: Bool,
  health health: Int,
) -> Result(LeftOut, Nil) {
  let row_without_service =
    creature.taxi_node_id == 0
    && creature.resource_conversion_group_id == 0
    && !vendor
    && !named
  case
    attackable.exile || attackable.dominion,
    creature_quest.gives_or_receives_quest(creature),
    has_service_link(creature),
    health == 0,
    objective_link.has_link(row: creature)
  {
    False, False, _, _, False if row_without_service -> Ok(FriendlyToBoth)
    _, False, True, _, _ -> Ok(ServiceLink)
    _, _, _, True, _ -> Ok(Dead)
    _, _, _, False, _ -> Error(Nil)
  }
}

/// Whether the creature links to an instance portal, the column the client reads for a unit's
/// service that waits for its own system. A taxi node is no service link: a flight master
/// starts, a server choice, so a player can click it, and it is not left out as Friendly to both
/// (a flight master is no target; `left_out_for`). A tradeskill station
/// (`tradeSkillIdStation`) is no service link: it starts, and a click on it holds the
/// station window (`interaction`).
/// A creature that trains a class or a tradeskill (`trainerClassIdMask`,
/// `tradeSkillIdTrainer`) is no service link: it starts, a server choice (approved 2026-12-06).
/// A click on a tradeskill trainer opens its window (`interaction`); a click on a class trainer
/// is answered by no step yet (`interaction.gaps`). A bind point is no
/// service link either: a Transmat Terminal is a unit of type 19 with its own cast
/// (`bind_creature`).
fn has_service_link(row: Creature2) -> Bool {
  row.instance_portal_id != 0
}

/// The started spawns and the static objects by world, each world's with its
/// cell index, and an empty `WorldSpawns` for every other world of the client's
/// World table.
fn worlds_of(
  started started: List(Checked),
  objects objects: List(StaticObject),
  worlds worlds: Set(Int),
  bound_of bound_of: fn(SpawnId, Place) -> Option(RouteBound),
  grounds grounds: Dict(Int, Ground),
) -> Dict(Int, WorldSpawns) {
  let started_by_world =
    list.group(started, fn(checked) {
      start_place.world_id(checked.spawn.place)
    })
  let objects_by_world =
    list.group(objects, fn(object) { start_place.world_id(object.place) })
  set.union(
    set.from_list(dict.keys(started_by_world)),
    set.from_list(dict.keys(objects_by_world)),
  )
  |> set.fold(
    set.fold(worlds, dict.new(), fn(found, world_id) {
      dict.insert(found, world_id, no_spawns())
    }),
    fn(found, world_id) {
      let spawns =
        dict.get(started_by_world, world_id)
        |> result.unwrap([])
        |> list.map(fn(one) { one.spawn })
      let objects = dict.get(objects_by_world, world_id) |> result.unwrap([])
      dict.insert(
        found,
        world_id,
        routed_world_spawns(
          spawns: grounded_in(grounds:, world_id:, spawns:, objects:),
          objects:,
          bound_of:,
        ),
      )
    },
  )
}

/// The world's spawns with each creature's place put on the ground (`spawn_ground.grounded`); as they
/// are for a world that has no ground in `grounds`.
fn grounded_in(
  grounds grounds: Dict(Int, Ground),
  world_id world_id: Int,
  spawns spawns: List(Spawn),
  objects objects: List(StaticObject),
) -> List(Spawn) {
  case dict.get(grounds, world_id) {
    Ok(ground) ->
      spawn_ground.grounded(
        height: fn(x, z) { terrain.height_at(ground:, x:, z:) },
        spawns:,
        objects:,
      )
    Error(Nil) -> spawns
  }
}

/// Creature2 37865, the pad at a hidden cave (genesis_prime/unit/movement/pad).
pub const cave_pad_creature = 37_865

/// The static object types a spawn row can be, in the coverage's order, by the type's number.
pub const object_types = [
  static_object.Door,
  static_object.Collectible,
  static_object.Simple,
  static_object.Platform,
  static_object.Mailbox,
  static_object.Turret,
  static_object.InstancePortal,
  static_object.BindPoint,
  static_object.SimpleCollidable,
]

/// The coverage of each world that has a row, in world order: how many rows
/// start, how many NonPlayer rows are left out and why, how many static objects
/// are sent, by type, and left out dead, and how many rows each other entity type
/// has. A refused row fails the load and is counted in no world.
fn coverage_of(judged: List(Judged)) -> List(WorldCoverage) {
  let by_world =
    list.group(judged, fn(one) {
      case one {
        Other(row:)
        | Excluded(row:, ..)
        | ObjectSent(row:, ..)
        | ObjectDead(row:) -> row.world_id
        Started(checked:) -> checked.row.world_id
        Refused(..) -> 0
      }
    })
  dict.to_list(by_world)
  |> list.filter(fn(entry) { entry.0 != 0 })
  |> list.sort(fn(first, second) { int.compare(first.0, second.0) })
  |> list.map(fn(entry) {
    let #(world_id, ones) = entry
    WorldCoverage(
      world_id:,
      started: list.count(ones, fn(one) {
        case one {
          Started(..) -> True
          Other(..)
          | Excluded(..)
          | Refused(..)
          | ObjectSent(..)
          | ObjectDead(..) -> False
        }
      }),
      left_out: left_out_counts(ones:),
      objects_sent: list.map(object_types, fn(unit_type) {
        #(
          unit_type,
          list.count(ones, fn(one) {
            case one {
              ObjectSent(object:, ..) -> object.unit_type == unit_type
              Other(..)
              | Started(..)
              | Refused(..)
              | Excluded(..)
              | ObjectDead(..) -> False
            }
          }),
        )
      }),
      objects_dead: list.count(ones, fn(one) {
        case one {
          ObjectDead(..) -> True
          Other(..)
          | Started(..)
          | Refused(..)
          | Excluded(..)
          | ObjectSent(..) -> False
        }
      }),
      other_types: list.filter_map(ones, fn(one) {
        case one {
          Other(row:) -> Ok(row.entity_type)
          _ -> Error(Nil)
        }
      })
        |> list.group(fn(entity_type) { entity_type })
        |> dict.map_values(fn(_type, found) { list.length(found) })
        |> dict.to_list
        |> list.sort(fn(first, second) { int.compare(first.0, second.0) }),
    )
  })
}

/// The place a row stands at: its world, area, position and facing (the row's three
/// rotations as yaw, pitch and roll), or `Error(Nil)` for a world the client has no place in.
pub fn row_place(row row: Row) -> Result(Place, Nil) {
  start_place.place(
    world_id: row.world_id,
    world_zone_id: row.area_id,
    x: row.x,
    y: row.y,
    z: row.z,
    facing: start_place.Facing(
      yaw: row.rotation_x,
      pitch: row.rotation_y,
      roll: row.rotation_z,
    ),
  )
}

/// What the client's checks of a row find, a NonPlayer row's or a static object
/// row's: the creature's row and the place.
type Drawn {
  Drawn(creature: Creature2, place: Place)
}

/// The checks the client makes of one row, of any type it draws from a Creature2
/// row: its creature loads, its world is one, and its display is one of the
/// creature's and has a row and its outfit has one.
fn client_checks(
  catalog catalog: Catalog,
  row row: Row,
) -> Result(Drawn, SpawnError) {
  let creature_id = Creature2Id(row.creature_id)
  use creature <- result.try(valid_creature(catalog:, creature_id:))
  use <- bool.guard(
    when: !set.contains(catalog.worlds, row.world_id),
    return: Error(InNoWorld(world_id: row.world_id)),
  )
  use place <- result.try(
    row_place(row:)
    |> result.replace_error(InNoWorld(world_id: row.world_id)),
  )
  use _in_group <- result.try(display_in_group(
    catalog:,
    creature:,
    display_info_id: row.display_info_id,
  ))
  use _outfit <- result.try(outfit_exists(
    catalog:,
    outfit_info_id: row.outfit_info_id,
  ))
  Ok(Drawn(creature:, place:))
}

/// A creature's level and health: its current health (stat 0), its maximum and
/// whether the row records a health.
type Vitals {
  Vitals(level: Int, health: Int, max_health: Int, health_source: HealthSource)
}

/// The level a row stands at: its stat 10 truncated, or the creature's `minLevel`.
fn level_of(row row: Row, creature creature: Creature2) -> Int {
  case row.level {
    Some(stat) -> float.truncate(stat)
    None -> creature.min_level
  }
}

/// The share of the formula's health, in thousandths, from which a captured health counts
/// as full: this project's own choice, since a capture is a 32-bit float a little off the
/// formula's.
const full_per_mille = 999

/// A creature's vitals (the module's health rule). A captured health of 0, a creature
/// that had just been killed, stands at full.
fn creature_vitals(
  catalog catalog: Catalog,
  creature creature: Creature2,
  row row: Row,
) -> Result(Vitals, SpawnError) {
  let level = level_of(row:, creature:)
  use formula <- result.map(
    case dict.get(catalog.healths, #(creature.id, level)) {
      Ok(worked) -> worked
      // A summon, whose checks hold no rows.
      Error(Nil) -> base_health(catalog:, row: creature, level:)
    },
  )
  case row.health {
    None -> Vitals(level, formula, formula, ClientDefault)
    Some(stat) -> {
      let captured = float.truncate(stat)
      let max_health = int.max(formula, captured)
      let wounded = case dict.get(catalog.captures, #(creature.id, level)) {
        Ok(#(lowest, highest)) ->
          lowest > 0 && highest * 1000 < formula * full_per_mille
        Error(Nil) -> False
      }
      case wounded {
        True -> Vitals(level, captured, max_health, Recorded)
        False -> Vitals(level, max_health, max_health, Recorded)
      }
    }
  }
}

/// A harvest node's vitals: its captured health is its health and its maximum, which its
/// yield follows; a node with none has the formula's, and does not start (`node_left_out`).
fn node_vitals(
  catalog catalog: Catalog,
  creature creature: Creature2,
  row row: Row,
) -> Result(Vitals, SpawnError) {
  case row.health {
    Some(stat) -> {
      let captured = float.truncate(stat)
      Ok(Vitals(level_of(row:, creature:), captured, captured, Recorded))
    }
    None -> creature_vitals(catalog:, creature:, row:)
  }
}

/// The lowest and highest captured health of each creature and level over the rows that
/// record one, which `creature_vitals` reads.
fn captures_of(
  tables tables: table_store.Tables,
  rows rows: List(Row),
) -> Dict(#(Int, Int), #(Int, Int)) {
  list.fold(rows, dict.new(), fn(found, row) {
    case row.health, creature2.get(tables, Creature2Id(row.creature_id)) {
      Some(stat), Ok(creature) -> {
        let captured = float.truncate(stat)
        dict.upsert(
          found,
          #(row.creature_id, level_of(row:, creature:)),
          fn(held) {
            case held {
              Some(#(lowest, highest)) -> #(
                int.min(lowest, captured),
                int.max(highest, captured),
              )
              None -> #(captured, captured)
            }
          },
        )
      }
      // A row whose creature has no row is refused (`client_checks`).
      Some(_), Error(Nil) | None, _ -> found
    }
  })
}

/// The formula's health of each creature and level of `rows`, worked out once for the many
/// rows that share it: working it out for each row doubles the selection's time.
fn healths_of(
  catalog catalog: Catalog,
  rows rows: List(Row),
) -> Dict(#(Int, Int), Result(Int, SpawnError)) {
  list.fold(rows, dict.new(), fn(found, row) {
    case creature2.get(catalog.tables, Creature2Id(row.creature_id)) {
      Ok(creature) -> {
        let level = level_of(row:, creature:)
        case dict.has_key(found, #(row.creature_id, level)) {
          True -> found
          False ->
            dict.insert(
              found,
              #(row.creature_id, level),
              base_health(catalog:, row: creature, level:),
            )
        }
      }
      // A row whose creature has no row is refused (`client_checks`).
      Error(Nil) -> found
    }
  })
}

/// A static object row through the client's checks (`client_checks`): the
/// object its 0x262 shows. Types 4, 8, 10, 11, 12 and 14 carry the stats the row
/// records; types 13 and 32 the creature's level and health (`creature_vitals`). With it
/// goes the creature's visibility prerequisite, whose sight key `sent_in` sets.
fn object_checks(
  catalog catalog: Catalog,
  row row: Row,
  unit_type unit_type: static_object.UnitType,
) -> Result(#(StaticObject, Option(PrerequisiteId)), SpawnError) {
  use Drawn(creature:, place:) <- result.try(client_checks(catalog:, row:))
  use #(level, health) <- result.try(case unit_type {
    static_object.Door
    | static_object.Collectible
    | static_object.Simple
    | static_object.Platform
    | static_object.Mailbox
    | static_object.InstancePortal
    | static_object.BindPoint ->
      Ok(#(
        option.map(row.level, float.truncate),
        option.map(row.health, fn(stat) {
          static_object.Health(
            value: float.truncate(stat),
            max: float.truncate(stat),
          )
        }),
      ))
    static_object.Creature
    | static_object.Turret
    | static_object.SimpleCollidable ->
      creature_vitals(catalog:, creature:, row:)
      |> result.map(fn(vitals) {
        #(
          Some(vitals.level),
          Some(static_object.Health(
            value: vitals.health,
            max: vitals.max_health,
          )),
        )
      })
  })
  let object =
    static_object.StaticObject(
      id: row.id,
      unit_type:,
      creature_id: Creature2Id(row.creature_id),
      place:,
      level:,
      health:,
      faction_id: row.faction_id,
      base_faction_id: row.base_faction_id,
      display_info_id: row.display_info_id,
      outfit_info_id: row.outfit_info_id,
      checklist_index: 0,
      world_object_id: row.world_object_id,
      world_socket_id: row.world_socket_id,
      visibility: None,
    )
  Ok(#(object, visibility_of(creature:)))
}

/// A NonPlayer row's checks that need no combat values: the client's (`client_checks`), the
/// unit type its creature makes of the row's (a harvest node whose creature is a plant is a
/// `Plant`) and its level and health, a node's and a plant's by `node_vitals` and any other's
/// by `creature_vitals`.
fn vitals_of(
  catalog catalog: Catalog,
  row row: Row,
  unit_type unit_type: CreatureUnitType,
) -> Result(#(Drawn, CreatureUnitType, Vitals), SpawnError) {
  use Drawn(creature:, place:) <- result.try(client_checks(catalog:, row:))
  let unit_type = case
    unit_type == Harvest
    && harvest_node.is_plant(tables: catalog.tables, creature:)
  {
    True -> Plant
    False -> unit_type
  }
  use vitals <- result.try(case unit_type {
    Harvest | Plant -> node_vitals(catalog:, creature:, row:)
    NonPlayer | Turret | Destructible ->
      creature_vitals(catalog:, creature:, row:)
  })
  Ok(#(Drawn(creature:, place:), unit_type, vitals))
}

/// A NonPlayer row through the client's checks (`client_checks`), with what the
/// creature brings to a fight, shared by the spawns of one creature, level,
/// display and faction.
fn load_checks(
  catalog catalog: Catalog,
  formulas formulas: Formulas,
  kinds kinds: Kinds,
  vendor_creatures vendor_creatures: Set(Creature2Id),
  shared shared: Shared,
  row row: Row,
  has_override has_override: Bool,
  unit_type unit_type: CreatureUnitType,
) -> Result(#(Checked, Shared), SpawnError) {
  let creature_id = Creature2Id(row.creature_id)
  use
    #(
      Drawn(creature:, place:),
      unit_type,
      Vitals(level:, health:, max_health:, health_source:),
    )
  <- result.try(vitals_of(catalog:, row:, unit_type:))
  let can_move =
    creature_unit_type.can_move(
      unit_type:,
      world_object_id: row.world_object_id,
    )
  let key = #(
    row.creature_id,
    level,
    row.display_info_id,
    row.faction_id,
    can_move,
  )
  use #(#(combat, context, bases), shared) <- result.try(
    case dict.get(shared.worked, key) {
      Ok(worked) -> Ok(#(worked, shared))
      Error(Nil) -> {
        use own <- result.try(bases_of(
          tables: catalog.tables,
          overrides: catalog.overrides,
          property_rows: catalog.property_rows,
          row: creature,
          level:,
        ))
        let #(bases, shared) = bases_shared(shared:, bases: own)
        combat_of(
          catalog:,
          formulas:,
          kind: creature_kind.kind_of(kinds:, creature2_id: row.creature_id),
          has_attack_row: creature_kind.has_row(
            kinds:,
            creature2_id: row.creature_id,
          ),
          no_strike: creature_kind.never_strikes(
            kinds:,
            creature2_id: row.creature_id,
          ),
          creature:,
          level:,
          bases:,
          display_info_id: row.display_info_id,
          faction_id: row.faction_id,
          has_override:,
          can_move:,
        )
        |> result.map(fn(built) {
          let worked = #(built.0, built.1, bases)
          let held = dict.insert(shared.worked, key, worked)
          #(worked, Shared(..shared, worked: held))
        })
      }
    },
  )
  let combat = case unit_type {
    Harvest -> harvest_node.combat(combat)
    // A creature's defence and armor, and areas pick it; that it picks no fight and
    // strikes nobody is a server choice (the client holds no rule for what it does).
    Destructible | Plant -> creature_combat.without_fight(combat)
    NonPlayer | Turret -> combat
  }
  Ok(#(
    Checked(
      row:,
      creature:,
      spawn: Spawn(
        id: row.id,
        creature_id:,
        place:,
        level:,
        health:,
        max_health:,
        health_source:,
        faction_id: row.faction_id,
        base_faction_id: row.base_faction_id,
        display_info_id: row.display_info_id,
        outfit_info_id: row.outfit_info_id,
        combat:,
        bases:,
        context:,
        vendor: set.contains(vendor_creatures, creature_id),
        unit_type:,
        world_object_id: row.world_object_id,
        // The last three are set by `started_in`, once the load's sets and the
        // checklist indexes are in hand.
        visibility: None,
        checklist_index: 0,
        set_id: 0,
      ),
    ),
    shared,
  ))
}

/// The list equal to `bases` that `shared` holds, and `bases` itself, then held,
/// when it holds none.
fn bases_shared(shared shared: Shared, bases bases: Bases) -> #(Bases, Shared) {
  case dict.get(shared.bases, bases) {
    Ok(held) -> #(held, shared)
    Error(Nil) -> {
      let held = dict.insert(shared.bases, bases, bases)
      #(bases, Shared(..shared, bases: held))
    }
  }
}

/// The creature's visibility prerequisite, `None` for 0, which the client reads
/// as no prerequisite; the server's own gate where it gives the creature one
/// (`quest_stand`).
fn visibility_of(creature creature: Creature2) -> Option(PrerequisiteId) {
  let prerequisite_id =
    quest_stand.gate_of(creature_id: creature.id)
    |> result.unwrap(creature2.prerequisite_id_visibility(creature))
  use <- bool.guard(when: prerequisite_id.value == 0, return: None)
  Some(prerequisite_id)
}

/// Each started spawn and sent object whose visibility prerequisite does not load is
/// refused as a row of the load (the client never tests the column, so the server
/// keeps the prerequisite and every one a started spawn names must load), and the
/// prerequisites that load, each once, by number. A row the load leaves out names
/// none, so a prerequisite only a left-out creature holds is neither loaded nor
/// required.
fn visibility_judged(
  tables tables: table_store.Tables,
  judged judged: List(Judged),
) -> #(List(Judged), Dict(Int, Prerequisite)) {
  let #(cache, rows) =
    list.map_fold(judged, dict.new(), fn(cache, one) {
      let named = case one {
        Started(checked:) ->
          Some(#(
            checked.row,
            checked.spawn.creature_id,
            visibility_of(creature: checked.creature),
          ))
        ObjectSent(row:, object:, visibility:) ->
          Some(#(row, object.creature_id, visibility))
        Other(..) | Excluded(..) | Refused(..) | ObjectDead(..) -> None
      }
      case named {
        Some(#(row, creature_id, visibility)) -> {
          let #(cache, found) =
            visible_or_refused(tables:, cache:, row:, creature_id:, visibility:)
          case found {
            Ok(Nil) -> #(cache, one)
            Error(refusal) -> #(cache, Refused(refusal))
          }
        }
        None -> #(cache, one)
      }
    })
  #(rows, loaded_in(cache))
}

/// The prerequisites of a cache that loaded, by number.
fn loaded_in(
  cache: Dict(Int, Result(Prerequisite, prerequisite.LoadError)),
) -> Dict(Int, Prerequisite) {
  dict.to_list(cache)
  |> list.filter_map(fn(one) {
    result.map(one.1, fn(prerequisite) { #(one.0, prerequisite) })
  })
  |> dict.from_list
}

/// Whether the visibility prerequisite a started spawn or a sent object names (`None`: none)
/// loads, with the cache of what was loaded; the refusal of the row if it does not.
fn visible_or_refused(
  tables tables: table_store.Tables,
  cache cache: Dict(Int, Result(Prerequisite, prerequisite.LoadError)),
  row row: Row,
  creature_id creature_id: Creature2Id,
  visibility visibility: Option(PrerequisiteId),
) -> #(
  Dict(Int, Result(Prerequisite, prerequisite.LoadError)),
  Result(Nil, Refusal),
) {
  case visibility {
    None -> #(cache, Ok(Nil))
    Some(prerequisite_id) -> {
      let #(cache, found) =
        loaded_prerequisite(tables:, cache:, prerequisite_id:)
      #(cache, case found {
        Ok(_) -> Ok(Nil)
        Error(reason) ->
          Error(refusal_of(
            row:,
            error: NoVisibilityRow(creature_id:, prerequisite_id:, reason:),
          ))
      })
    }
  }
}

/// The prerequisite loaded from the tables, kept in the cache by number.
fn loaded_prerequisite(
  tables tables: table_store.Tables,
  cache cache: Dict(Int, Result(Prerequisite, prerequisite.LoadError)),
  prerequisite_id prerequisite_id: PrerequisiteId,
) -> #(
  Dict(Int, Result(Prerequisite, prerequisite.LoadError)),
  Result(Prerequisite, prerequisite.LoadError),
) {
  case dict.get(cache, prerequisite_id.value) {
    Ok(found) -> #(cache, found)
    Error(Nil) -> {
      let found =
        prerequisite.load(
          id: prerequisite_id,
          lookups: quest_stand.lookups(prerequisite.lookups_of(tables:)),
        )
      #(dict.insert(cache, prerequisite_id.value, found), found)
    }
  }
}

/// The gates of a load's started spawns and sent objects, by world: a gate for each
/// prerequisite, in id order, with each distinct sight key of the world once, in the
/// order of list place.
fn visibility_index(
  loaded loaded: Dict(Int, Prerequisite),
  started started: List(Spawn),
  objects objects: List(StaticObject),
) -> Dict(Int, List(Gate)) {
  let named =
    list.append(
      list.map(started, fn(spawn) {
        #(start_place.world_id(spawn.place), spawn.visibility)
      }),
      list.map(objects, fn(object) {
        #(start_place.world_id(object.place), object.visibility)
      }),
    )
  list.filter_map(named, fn(one) {
    case one {
      #(world_id, Some(key)) -> Ok(#(world_id, key))
      #(_, None) -> Error(Nil)
    }
  })
  |> list.unique
  |> list.group(fn(one) { one.0 })
  |> dict.map_values(fn(_world_id, ones) {
    ones
    |> list.map(fn(one) { one.1 })
    |> list.sort(by_prerequisite_then_place)
    |> list.chunk(fn(key) { key.prerequisite_id })
    |> list.filter_map(fn(keys) {
      use first <- result.try(list.first(keys))
      dict.get(loaded, first.prerequisite_id.value)
      |> result.map(visibility.Gate(_, keys))
    })
  })
}

/// The order of the sight keys in a world's index: by prerequisite id, then by
/// list place.
fn by_prerequisite_then_place(one: SightKey, other: SightKey) -> order.Order {
  let place = fn(key: SightKey) {
    case key {
      visibility.EveryUnit(..) -> -1
      visibility.ListPlace(checklist_index:, ..) -> checklist_index
    }
  }
  int.compare(one.prerequisite_id.value, other.prerequisite_id.value)
  |> order.break_tie(int.compare(place(one), place(other)))
}

/// The row's outfit is 0, or has a Creature2OutfitInfo row.
fn outfit_exists(
  catalog catalog: Catalog,
  outfit_info_id outfit_info_id: Int,
) -> Result(Nil, SpawnError) {
  use <- bool.guard(when: outfit_info_id == 0, return: Ok(Nil))
  case set.contains(catalog.outfits, outfit_info_id) {
    True -> Ok(Nil)
    False -> Error(NoOutfitRow(outfit_info_id:))
  }
}

/// The row's display is an entry of the creature's display group and has a
/// Creature2DisplayInfo row.
fn display_in_group(
  catalog catalog: Catalog,
  creature creature: Creature2,
  display_info_id display_info_id: Int,
) -> Result(Nil, SpawnError) {
  let in_group =
    dict.get(catalog.display_groups, creature.creature2_display_group_id)
    |> result.map(set.contains(_, display_info_id))
    |> result.unwrap(False)
  use <- bool.guard(
    when: !in_group,
    return: Error(DisplayNotInGroup(
      creature_id: Creature2Id(creature.id),
      display_info_id:,
    )),
  )
  creature2_display_info.get(
    catalog.tables,
    Creature2DisplayInfoId(display_info_id),
  )
  |> result.replace(Nil)
  |> result.replace_error(NoDisplayRow(display_info_id:))
}

/// The Creature2 row of a unit a spawn made. The load fails for a spawn whose row the tables lack
/// (`valid_creature`), so a spawned unit has its row and a missing one is a broken invariant: the
/// caller crashes and its supervisor rebuilds it from storage.
pub fn row_of_spawned(
  tables tables: table_store.Tables,
  creature_id creature_id: Creature2Id,
) -> Creature2 {
  let assert Ok(row) = creature2.get(tables, creature_id)
    as "a spawned unit's Creature2 row is in the tables its spawn was loaded from"
  row
}

/// The unit a shown creature or object is to a TargetGroup, without its creature's set: it
/// carries 0 and no TargetGroup of type 9 holds it, so a use or a public event's talk goal
/// that waits on a type 9 group is not served. A quest's talk and the checklist index read
/// the unit with its set (genesis_prime/shared/creature/killed_unit).
pub fn shown_unit(
  creature creature: Creature2,
  faction_id faction_id: Int,
) -> target_group.Unit {
  target_group.Unit(
    creature_id: Creature2Id(creature.id),
    faction_id: Faction2Id(faction_id),
    unit_race_id: creature2.unit_race_id(creature),
    set_id: 0,
  )
}

/// The creature's row, when the client would load it (`0x140485790`).
fn valid_creature(
  catalog catalog: Catalog,
  creature_id creature_id: Creature2Id,
) -> Result(Creature2, SpawnError) {
  let tables = catalog.tables
  use row <- result.try(
    creature2.get(tables, creature_id)
    |> result.replace_error(NoCreatureRow(creature_id:)),
  )
  let exists = fn(found: Result(a, Nil), id: Int) {
    id == 0 || result.is_ok(found)
  }
  let rules = [
    #(row.model_scale >. 0.0, ModelScaleNotAbove0),
    #(
      creation_type.is_accepted(creation_type.kind_of(row.creation_type_enum)),
      CreationTypeNotBelow26,
    ),
    #(
      result.is_ok(creature2_arche_type.get(
        tables,
        Creature2ArcheTypeId(row.creature2_arche_type_id),
      )),
      NoArcheTypeRow,
    ),
    #(
      exists(
        creature2_difficulty.get(
          tables,
          Creature2DifficultyId(row.creature2_difficulty_id),
        ),
        row.creature2_difficulty_id,
      ),
      NoDifficultyRow,
    ),
    #(
      exists(
        creature2_resist.get(tables, Creature2ResistId(row.creature2_resist_id)),
        row.creature2_resist_id,
      ),
      NoResistRow,
    ),
    #(row.creature2_display_group_id != 0, NoDisplayGroup),
    // FillCreatureInfo (0x140483d20) fails the record for a soldier mission or an
    // instance portal with no row, and for an outfit group with no entries.
    #(
      exists(
        path_mission.get(tables, PathMissionId(row.path_mission_id_soldier)),
        row.path_mission_id_soldier,
      ),
      NoSoldierMissionRow,
    ),
    #(
      exists(
        instance_portal.get(tables, InstancePortalId(row.instance_portal_id)),
        row.instance_portal_id,
      ),
      NoInstancePortalRow,
    ),
    #(
      row.creature2_outfit_group_id == 0
        || dict.has_key(
        catalog.looks.first_outfits,
        row.creature2_outfit_group_id,
      ),
      NoOutfitEntries,
    ),
  ]
  case list.find(rules, fn(rule) { !rule.0 }) {
    Ok(#(_, rule)) -> Error(NotLoadedByTheClient(creature_id:, rule:))
    Error(Nil) -> Ok(row)
  }
}

/// The formula's health: Base Health (property 7) at `level` with Stamina's, truncated
/// (`bases_of`). The client looks the three multipliers up by the creature's words 4, 5
/// and 6, which are the archetype, difficulty and tier (`0x1404585c0`, `0x1404852b0`).
fn base_health(
  catalog catalog: Catalog,
  row row: Creature2,
  level level: Int,
) -> Result(Int, SpawnError) {
  use bases <- result.map(bases_of(
    tables: catalog.tables,
    overrides: catalog.overrides,
    property_rows: catalog.property_rows,
    row:,
    level:,
  ))
  health_in(bases:)
}

/// Base Health of the bases, truncated.
fn health_in(bases bases: Bases) -> Int {
  let assert Ok(health) = list.key_find(bases, unit_properties.base_health)
    as "bases_of builds every UnitProperty2 id 0 to 199"
  float.truncate(health)
}

/// The formula's health of a creature of the row at `level`, for a unit no spawn made: a
/// bot stands at its owner's level.
pub fn health_at(
  tables tables: table_store.Tables,
  row row: Creature2,
  level level: Int,
) -> Result(Int, SpawnError) {
  // The one creature's overrides: every creature's would be a dictionary built per call.
  let own =
    creature2_override_properties.all(tables)
    |> list.filter(fn(override) { override.creature2_id == row.id })
  use bases <- result.map(bases_of(
    tables:,
    overrides: overrides(rows: own),
    property_rows: property_rows(tables:),
    row:,
    level:,
  ))
  health_in(bases:)
}

/// The values the override rows give, by creature id and property id.
fn overrides(
  rows rows: List(creature2_override_properties.Creature2OverrideProperties),
) -> Dict(#(Int, Int), Float) {
  list.fold(rows, dict.new(), fn(found, override) {
    dict.insert(
      found,
      #(override.creature2_id, override.unit_property_index),
      override.unit_property_value,
    )
  })
}

/// The default and the flags of each UnitProperty2 row, by id.
fn property_rows(
  tables tables: table_store.Tables,
) -> Dict(Int, #(Float, Int)) {
  list.fold(unit_property2.all(tables), dict.new(), fn(found, row) {
    dict.insert(found, row.id, #(row.default_value, row.flags))
  })
}

/// One line of the coverage of a world, for the log at start and for the coverage
/// tool: how many spawns start, how many NonPlayer rows are left out and why, how
/// many static objects are sent, by unit type, and left out dead, and how many
/// rows each other entity type has.
pub fn describe_coverage(coverage coverage: WorldCoverage) -> String {
  "world "
  <> int.to_string(coverage.world_id)
  <> ": "
  <> int.to_string(coverage.started)
  <> " spawns start; left out: "
  <> string.join(
    list.map(coverage.left_out, fn(entry) {
      describe_left_out(entry.0) <> " " <> int.to_string(entry.1)
    }),
    ", ",
  )
  <> "; static objects sent: "
  <> string.join(
    list.map(coverage.objects_sent, fn(entry) {
      "type "
      <> int.to_string(static_object.type_number(unit_type: entry.0))
      <> " "
      <> int.to_string(entry.1)
    }),
    ", ",
  )
  <> ", left out dead "
  <> int.to_string(coverage.objects_dead)
  <> "; other entity types: "
  <> case coverage.other_types {
    [] -> "none"
    types ->
      string.join(
        list.map(types, fn(entry) {
          "type " <> int.to_string(entry.0) <> " " <> int.to_string(entry.1)
        }),
        ", ",
      )
  }
}

/// How many rows of a world each reason leaves out: every reason of a NonPlayer row, and each
/// reason of a harvest node that leaves a row out.
fn left_out_counts(ones ones: List(Judged)) -> List(#(LeftOut, Int)) {
  let counted = fn(reason) {
    #(
      reason,
      list.count(ones, fn(one) {
        case one {
          Excluded(reason: held, ..) -> held == reason
          Other(..)
          | Started(..)
          | Refused(..)
          | ObjectSent(..)
          | ObjectDead(..) -> False
        }
      }),
    )
  }
  let nodes =
    list.filter_map(ones, fn(one) {
      case one {
        Excluded(reason: UnservedNode(..) as reason, ..) -> Ok(reason)
        _ -> Error(Nil)
      }
    })
    |> list.unique
  list.map(list.append([FriendlyToBoth, ServiceLink, Dead], nodes), counted)
}

fn describe_left_out(reason: LeftOut) -> String {
  case reason {
    FriendlyToBoth -> "friendly to both"
    ServiceLink -> "a service link"
    Dead -> "health 0"
    UnservedNode(why:) ->
      "harvest node "
      <> case why {
        harvest_node.NoHealth -> "with no health"
        harvest_node.NoHarvestingInfo -> "with no harvesting info"
        harvest_node.NoTradeskillTier -> "with no tradeskill tier"
        harvest_node.Farming -> "of Farming"
        harvest_node.Fishing -> "of Fishing"
        harvest_node.OtherTradeskill -> "of another tradeskill"
      }
  }
}

/// A sentence that says why a row fails the load or a prop makes no unit, for the log
/// and the message the start stops with.
pub fn describe(error error: SpawnError) -> String {
  case error {
    SpecialWithNoPlan(creature_id: Creature2Id(creature_id), spell4_id:) ->
      "the special Spell4 "
      <> int.to_string(spell4_id)
      <> " of Creature2 "
      <> int.to_string(creature_id)
      <> ", or a child of one, has no plan"
    NoCreatureRow(creature_id: Creature2Id(creature_id)) ->
      "Creature2 " <> int.to_string(creature_id) <> " has no row"
    NotLoadedByTheClient(creature_id: Creature2Id(creature_id), rule:) ->
      "the client would not load Creature2 "
      <> int.to_string(creature_id)
      <> ": "
      <> describe_rule(rule)
    NoPropertyRow(creature_id: Creature2Id(creature_id), table:, id:) ->
      "Creature2 "
      <> int.to_string(creature_id)
      <> " has no "
      <> table
      <> " row "
      <> int.to_string(id)
      <> " for its properties"
    FieldUnitNotRead(
      creature_id: Creature2Id(creature_id),
      spell4_id:,
      table:,
      id:,
    ) ->
      "Spell4 "
      <> int.to_string(spell4_id)
      <> " of Creature2 "
      <> int.to_string(creature_id)
      <> " is a field whose unit needs the "
      <> table
      <> " row "
      <> int.to_string(id)
      <> ", which is missing"
    DisplayNotInGroup(creature_id: Creature2Id(creature_id), display_info_id:) ->
      "display "
      <> int.to_string(display_info_id)
      <> " is not in the display group of Creature2 "
      <> int.to_string(creature_id)
    NoDisplayRow(display_info_id:) ->
      "Creature2DisplayInfo " <> int.to_string(display_info_id) <> " has no row"
    NoOutfitRow(outfit_info_id:) ->
      "Creature2OutfitInfo " <> int.to_string(outfit_info_id) <> " has no row"
    InNoWorld(world_id:) -> "World " <> int.to_string(world_id) <> " has no row"
    NoStaticUnitType(creature_id: Creature2Id(creature_id), unit_type:) ->
      "Creature2 "
      <> int.to_string(creature_id)
      <> " stands as unit type "
      <> int.to_string(unit_type)
      <> ", which is no static object"
    NoVisibilityRow(
      creature_id: Creature2Id(creature_id),
      prerequisite_id:,
      reason:,
    ) ->
      "Creature2 "
      <> int.to_string(creature_id)
      <> " has visibility prerequisite "
      <> int.to_string(prerequisite_id.value)
      <> ", which does not load: "
      <> prerequisite.describe_load_error(error: reason)
    AttackNotEvaluated(creature_id: Creature2Id(creature_id), unevaluated:) ->
      "Creature2 "
      <> int.to_string(creature_id)
      <> "'s attack: "
      <> creature_attack.describe(unevaluated:)
    AttackAreaNotRead(creature_id: Creature2Id(creature_id), error:) ->
      "Creature2 "
      <> int.to_string(creature_id)
      <> "'s attack area: "
      <> spell_area.describe(error:)
    ChargeHasNoArea(creature_id: Creature2Id(creature_id), spell4_id:) ->
      "Creature2 "
      <> int.to_string(creature_id)
      <> "'s attack Spell4 "
      <> int.to_string(spell4_id)
      <> " has a cast time and no Spell4AoeTargetConstraints row, so a charge strikes nothing"
    SpecialNotPlanned(creature_id: Creature2Id(creature_id), spell4_id:, error:) ->
      "Creature2 "
      <> int.to_string(creature_id)
      <> "'s special Spell4 "
      <> int.to_string(spell4_id)
      <> " cannot be planned: "
      <> spell_plan.describe(error:)
  }
}

/// The client's rule a creature's row fails, in words.
fn describe_rule(rule: ValidityRule) -> String {
  case rule {
    ModelScaleNotAbove0 -> "its modelScale is not above 0"
    CreationTypeNotBelow26 -> "its CreationTypeEnum is not below 26"
    NoArcheTypeRow -> "its Creature2ArcheType row does not exist"
    NoDifficultyRow -> "its Creature2Difficulty row does not exist"
    NoResistRow -> "its Creature2Resist row does not exist"
    NoDisplayGroup -> "its display group is 0"
    NoSoldierMissionRow -> "its pathMissionIdSoldier row does not exist"
    NoInstancePortalRow -> "its instancePortalId row does not exist"
    NoOutfitEntries -> "its outfit group has no entries"
  }
}
