//// A shown Dorian Walker (Creature2 74812), the creature of the tutorial that gives quest
//// 10528 and receives quest 10520, for the quest tests that need a creature in reach.

import character/world_entry_support
import genesis_prime/connection/connection as game_connection
import genesis_prime/connection/state.{Settings}
import genesis_prime/data/table/id
import genesis_prime/data/table/loader/store as table_store
import genesis_prime/data/world/spawn_id.{SpawnId}
import genesis_prime/data/world/start_place
import genesis_prime/platform/socket/exchange as connection_exchange
import genesis_prime/platform/step/step.{type ConnectionEvent, type Event}
import genesis_prime/platform/store/store
import genesis_prime/shared/creature/creature_combat.{Attackable, Hostile}
import genesis_prime/shared/creature/creature_path
import genesis_prime/shared/creature/creature_spawn.{Spawn}
import genesis_prime/shared/creature/creature_unit
import genesis_prime/shared/creature/creature_unit_type.{NonPlayer}
import genesis_prime/shared/unit/unit_news.{CreatureAppeared}
import genesis_prime/unit/exchange.{type Answer, type Message}
import genesis_prime/unit/sight/shown
import gleam/dict
import gleam/option
import shared/creature/spawn_support
import support/game_connection_support as connection_support

/// Dorian Walker (Creature2 74812) as unit 40 in a picture, `gap` from the player's edge,
pub fn walker(
  gap gap: Float,
  alive alive: Bool,
  hostile hostile: Bool,
) -> shown.Picture {
  creature(creature_id: 74_812, gap:, alive:, hostile:)
}

/// The creature Creature2 `creature_id`, standing where `walker` stands, as unit 40 in a picture:
/// the giver of a quest whose giver the test finds in the tables.
pub fn creature(
  creature_id creature_id: Int,
  gap gap: Float,
  alive alive: Bool,
  hostile hostile: Bool,
) -> shown.Picture {
  let entry = connection_support.entry_place()
  // The gap is between the two edges: the player's hit radius 1.2 (Race.hitRadius) and
  // Dorian Walker's 1.1 (Creature2DisplayInfo 25510) lie in between (`0x1403ad690`).
  let place =
    start_place.moved(
      place: entry,
      x: start_place.x(entry),
      y: start_place.y(entry),
      z: start_place.z(entry) -. { gap +. 1.2 +. 1.1 },
    )
  dict.from_list([
    #(
      40,
      shown.ShownCreature(
        spawn_id: SpawnId(1),
        creature_id: id.Creature2Id(creature_id),
        faction_id: 0,
        checklist_index: 0,
        path: creature_path.Standing(at: place),
        life: 4,
        alive:,
        hit_radius: 1.1,
        attackable: creature_combat.Attackable(exile: True, dominion: True),
        hostile_to: creature_combat.Hostile(exile: hostile, dominion: hostile),
        in_combat: False,
        held: [],
        unit_states: [],
        face: option.None,
        faced_yaw: option.None,
        area_pickable: True,
      ),
    ),
  ])
}

/// The connection of the tests' character in the world with these quest rows saved and
/// these tables, Dorian Walker shown to it as unit 40.
pub fn in_world_with_walker(
  tables tables: table_store.Tables,
  quests quests: List(store.QuestRow),
) -> game_connection.State {
  connection_support.feed(
    state: in_world(tables:, quests:),
    event: walker_appears(),
  ).0
}

/// The connection of the tests' character in the world with Dorian Walker shown to it, these
/// quest rows saved and these standings saved.
pub fn in_world_with_walker_holding_standings(
  tables tables: table_store.Tables,
  quests quests: List(store.QuestRow),
  reputations reputations: List(store.HeldReputation),
) -> game_connection.State {
  connection_support.feed(
    state: in_world_holding(
      tables:,
      quests:,
      character: connection_support.world_character(),
      reputations:,
    ),
    event: walker_appears(),
  ).0
}

/// The same connection with no creature shown to it.
pub fn in_world(
  tables tables: table_store.Tables,
  quests quests: List(store.QuestRow),
) -> game_connection.State {
  in_world_as(tables:, quests:, character: connection_support.world_character())
}

/// The same for a character of the test's choosing, for a quest whose rule reads the faction.
pub fn in_world_as(
  tables tables: table_store.Tables,
  quests quests: List(store.QuestRow),
  character character: store.Character,
) -> game_connection.State {
  in_world_holding(tables:, quests:, character:, reputations: [])
}

/// The same for a character whose store holds these standings.
fn in_world_holding(
  tables tables: table_store.Tables,
  quests quests: List(store.QuestRow),
  character character: store.Character,
  reputations reputations: List(store.HeldReputation),
) -> game_connection.State {
  let #(accepted, _) =
    connection_support.accepted(
      Settings(..connection_support.settings(), tables:),
    )
  let #(state, taken) =
    connection_support.joining_holding_currencies(
      in_character_select: connection_support.in_select_from(accepted),
      character:,
      saved_health: option.None,
      saved_experience: option.None,
      quests:,
      items: world_entry_support.novice_items(character:),
      currencies: [],
      action_sets: connection_support.no_action_sets(),
      reputations:,
    )
  connection_support.answer(
    state:,
    taken:,
    outcome: step.Answer(
      connection_exchange.FromGame(
        exchange.FromMap(connection_support.map_answer(taken)),
      ),
    ),
  ).0
}

/// The 0x262 news of Dorian Walker as unit 40, as his process sends it, standing 1.0 from the
/// player's edge as `walker` does.
pub fn walker_appears() -> Event(ConnectionEvent(Message, Answer)) {
  creature_appears(creature_id: 74_812)
}

/// The same news for the creature of this Creature2 id, as unit 40 at the walker's place and
/// with his hit radius, friendly and attackable by both factions.
pub fn creature_appears(
  creature_id creature_id: Int,
) -> Event(ConnectionEvent(Message, Answer)) {
  let assert Ok(shown_walker) =
    dict.get(walker(gap: 1.0, alive: True, hostile: False), 40)
    as "the picture holds unit 40"
  let assert shown.ShownCreature(path: creature_path.Standing(at: place), ..) =
    shown_walker
    as "the walker stands"
  creature_appears_at(creature_id:, place:)
}

/// The same news for the creature of this Creature2 id, as unit 40 standing at `place`.
pub fn creature_appears_at(
  creature_id creature_id: Int,
  place place: start_place.Place,
) -> Event(ConnectionEvent(Message, Answer)) {
  let beast = spawn_support.beast_at(number: 1, place:)
  let spawned =
    Spawn(
      ..beast,
      creature_id: id.Creature2Id(creature_id),
      combat: creature_combat.Combat(
        ..beast.combat,
        hit_radius: 1.1,
        attackable: Attackable(exile: True, dominion: True),
        hostile_to: Hostile(exile: False, dominion: False),
      ),
    )
  connection_support.sent_by_a_peer(connection_support.news_of(
    unit_id: 40,
    news: CreatureAppeared(
      spawn_id: spawned.id,
      unit_type: NonPlayer,
      unit: creature_unit.create(
        spawn: spawned,
        unit_id: 40,
        health: 52,
        shield: option.None,
        interrupt_armor: option.None,
        server_time_estimate_start: 0,
      ),
      life: 4,
      place:,
      hit_radius: 1.1,
      attackable: spawned.combat.attackable,
      hostile_to: spawned.combat.hostile_to,
      area_pickable: spawned.combat.area_pickable,
    ),
  ))
}
