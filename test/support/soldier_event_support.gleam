//// What the tests of the Soldier events share: events timed as the client's PathSoldierEvent
//// rows time them, with attackers the test chooses, tables whose content key holds them, and
//// `won_alone`, which works out one player's fight through an event.
////
//// ```
//// won_alone: first_ms ─▶ wave ─▶ each attacker killed in turn, the living ones striking
////                    ─▶ pause_ms ─▶ next wave ─▶ .. ─▶ time and damage taken
//// ```

import bots/fight_plan
import character/world_entry_support
import genesis_prime/character/character
import genesis_prime/character/character_rule
import genesis_prime/character/quest/quest_log.{type QuestLog}
import genesis_prime/data/table/id.{
  Creature2Id, PathSoldierEventId, Spell4BaseId,
}
import genesis_prime/data/table/loader/store as table_store
import genesis_prime/data/table/path_soldier_event
import genesis_prime/data/world/soldier_event.{
  type Attacker, type Event, type Wave, Attacker, Event, Players, Wave,
}
import genesis_prime/data/world/spawn_id.{SpawnId}
import genesis_prime/map/map.{type State}
import genesis_prime/map/message as map_message
import genesis_prime/platform/address/spawn_source
import genesis_prime/platform/step/step.{
  type QuietServiceStep, OwnEvent, ServiceTimerFired, Told,
}
import genesis_prime/root/content/creature_kind as content_creature_kind
import genesis_prime/root/content/dungeon as content_dungeon
import genesis_prime/root/content/soldier_event as content_soldier_event
import genesis_prime/root/content/spawn as content_spawn
import genesis_prime/shared/combat/damage
import genesis_prime/shared/combat/hit
import genesis_prime/shared/creature/creature_kind
import genesis_prime/shared/creature/spawn
import genesis_prime/shared/item/gear
import genesis_prime/shared/player/zone_exit
import genesis_prime/shared/quest/quest_view.{type QuestView}
import genesis_prime/shared/spell/spell_area
import genesis_prime/shared/spell/spell_plan
import genesis_prime/shared/unit/copy
import genesis_prime/unit/out
import genesis_prime/unit/player/copies
import genesis_prime/unit/sight/viewers
import genesis_prime/unit/spell/passed_in_value
import genesis_prime/unit/state as unit_state
import genesis_prime/unit/tell as unit_tell
import genesis_prime/unit/unit_settings.{UnitSettings}
import gleam/float
import gleam/int
import gleam/list
import gleam/option.{Some}
import gleam/result
import gleam/set
import map/map_support
import support/character_rule_driver_support as driver
import support/dungeon_content
import support/dungeon_scene_support as scene
import support/map_spawn_support as spawns
import support/owned_key
import support/place_support
import support/properties_support
import support/quest_support
import support/spell_tables

/// An event with the times of its client row and the server's 5 s pause after a dead wave.
pub fn event(
  tables tables: table_store.Tables,
  id id: Int,
  starter starter: Int,
  waves waves: List(Wave),
) -> Event {
  let assert Ok(row) =
    path_soldier_event.get(tables:, id: PathSoldierEventId(id))
    as "the tables hold the PathSoldierEvent row"
  Event(
    id: PathSoldierEventId(id),
    starter: Creature2Id(starter),
    pause_ms: 5000,
    first_ms: row.initial_spawn_time,
    longest_gap_ms: row.max_time_between_waves,
    limit_ms: row.max_event_time,
    waves:,
    attacks: Players,
    defended: [],
  )
}

pub fn wave(index: Int, attackers: List(Attacker)) -> Wave {
  Wave(index:, attackers:)
}

/// A level 9 attacker `x` along the x axis of the map tests' world, not the boss.
pub fn attacker(creature_id creature_id: Int, x x: Float) -> Attacker {
  Attacker(
    creature_id: Creature2Id(creature_id),
    level: 9,
    place: place_support.at(
      world_id: 3460,
      world_zone_id: 5967,
      x:,
      y: 0.0,
      z: 0.0,
    ),
    boss: False,
  )
}

/// `base` naming a new content key that holds the built dungeons, no zone exit and these
/// events, as a load's tables name its own.
pub fn tables(
  base base: table_store.Tables,
  events events: List(Event),
) -> table_store.Tables {
  let key = owned_key.new_fixture_key()
  content_dungeon.put(key:, selected: dungeon_content.records())
  zone_exit.put(key:, exits: zone_exit.none())
  content_soldier_event.put(key:, events: soldier_event.indexed(events:))
  table_store.with_content(tables: base, key:)
}

/// The quests of a log with the quest accepted and these goals done.
pub fn logged(
  tables tables: table_store.Tables,
  quest_id quest_id: Int,
  done done: List(Int),
) -> QuestView {
  quest_log.view(log: quest_support.logged(tables:, quest_id:, done:))
}

/// A living player whose copy of the quests is this.
pub fn holding(quests: QuestView) -> unit_state.State {
  let unit =
    scene.unit_at(
      place: place_support.at(
        world_id: 3460,
        world_zone_id: 5967,
        x: 0.0,
        y: 0.0,
        z: 0.0,
      ),
      dead: False,
    )
  unit_state.State(
    ..unit,
    copies: copies.Copies(
      ..unit.copies,
      quests: copy.Quests(view: quests, held_buttons: set.new()),
    ),
  )
}

/// The firing, at `at_ms`, of the timer the step started to run for `after_ms`.
pub fn fired(
  state state: State,
  taken taken: QuietServiceStep(map_message.Outgoing),
  after_ms after_ms: Int,
  at_ms at_ms: Int,
) -> #(State, QuietServiceStep(map_message.Outgoing)) {
  let assert Ok(#(number, _)) =
    list.find(spawns.timers(taken), fn(timer) { timer.1 == after_ms })
    as "the step started the event's timer"
  spawns.feed(
    state:,
    at_ms:,
    event: OwnEvent(ServiceTimerFired(timer: step.TimerId(number))),
  )
}

/// The player's quest log once their unit is told the map's notice and the character has
/// taken what the unit sends it, as a player of `level`.
pub fn told_to_the_log(
  tables tables: table_store.Tables,
  level level: Int,
  log log: QuestLog,
  notice notice: map_message.Notice,
) -> QuestLog {
  let #(_, outs) =
    viewers.map_sent(
      entered: holding(quest_log.view(log:)),
      unit_settings: UnitSettings(
        ..world_entry_support.unit_settings(),
        tables:,
      ),
      now: world_entry_support.now(),
      notice:,
    )
  counted(tables:, level:, log:, outs:)
}

/// The log once the character has taken what these tells of its unit send it, as a player
/// of `level`.
pub fn counted(
  tables tables: table_store.Tables,
  level level: Int,
  log log: QuestLog,
  outs outs: List(out.Out),
) -> QuestLog {
  let #(player, rules) = driver.a_player_in(tables:, level:, quests: [])
  let held =
    character.State(
      ..player.character,
      quests: log,
      sent_quests: character.quests_copy(
        quests: log,
        buttons: player.character.buttons,
      ),
    )
  list.fold(outs, held, fn(state, sent) {
    case sent {
      out.ToCharacter(message:) ->
        character_rule.step(
          state:,
          rules:,
          now: world_entry_support.now(),
          message:,
        ).0
      _ -> state
    }
  }).quests
}

/// The tell of a press of the event by `holding`'s player, at the starter's spawn 5.
pub fn pressed(event_id: Int, quests: QuestView) -> out.Out {
  unit_tell.to_the_map(told: map_message.SoldierPressed(
    from: holding(quests).address,
    event_id: PathSoldierEventId(event_id),
    starter: SpawnId(5),
  ))
}

/// A player of the faction in the map at `x`, its client ready.
pub fn entered(
  state state: State,
  connection connection: Int,
  x x: Float,
  faction_id faction_id: Int,
) -> State {
  let #(state, _) =
    spawns.join_of_faction(state:, at_ms: 6000, connection:, x:, faction_id:)
  spawns.ready(state:, at_ms: 6000, connection:).0
}

/// The map's step when the connection's player presses the event's starter, spawn 1.
pub fn press_starter(
  state state: State,
  at_ms at_ms: Int,
  connection connection: Int,
  event_id event_id: Int,
) -> #(State, QuietServiceStep(map_message.Outgoing)) {
  spawns.feed(
    state:,
    at_ms:,
    event: OwnEvent(
      Told(
        message: map_message.Tells(map_message.SoldierPressed(
          from: map_support.unit(state:, connection:),
          event_id: PathSoldierEventId(event_id),
          starter: SpawnId(1),
        )),
      ),
    ),
  )
}

/// Each class's first ability, the one a bot kills with (`fight_plan_test`): the class and
/// its Spell4Base.
const abilities = [
  #("Warrior", 18_309),
  #("Engineer", 26_468),
  #("ESPer", 19_102),
  #("Medic", 38_201),
  #("Stalker", 23_148),
  #("Spellslinger", 27_638),
]

/// One player's fight through an event with one ability: how long it took from the press to
/// the last kill and what the attackers did to the player, against the event's limit and the
/// player's health.
pub type Fight {
  Fight(
    ability: String,
    took_ms: Int,
    limit_ms: Int,
    damage_taken: Int,
    health: Int,
  )
}

/// The fight of a player of `level` with no gear through the event, once with each class's
/// first ability. The player kills one attacker at a time, pressing at the pace of
/// `fight_plan.killer`, each press striking once, while every attacker of the wave that
/// still lives strikes at its attack's pace. Health and shield do not come back, the shield
/// takes no blow and nothing is dodged: each leaves the player weaker than the game does. A
/// wave comes only once the last one is dead, which the game does not wait for past
/// `maxTimeBetweenWaves`: that leaves the player better off than the game does.
pub fn won_alone(
  tables tables: table_store.Tables,
  content content: table_store.Key,
  event event: Event,
  level level: Int,
) -> List(Fight) {
  let areas = spell_tables.fixture_areas()
  let properties = properties_support.fresh(level:)
  let player =
    damage.attacker_of(
      properties:,
      level:,
      passed_in: passed_in_value.of_level(tables:, level:),
    )
  let assert Ok(health) =
    gear.max_health(
      tables:,
      gear: gear.of_items(tables:, items: [], level:),
      level:,
    )
    as "the level has a health"
  let attackers =
    list.map(event.waves, fn(wave) {
      list.map(wave.attackers, fn(attacker) { foe(content:, attacker:) })
    })
  let plans = spell_tables.fixture_plans()
  use #(name, base) <- list.map(abilities)
  let assert Ok(press) =
    fight_plan.killer(
      bag: [#(0, base)],
      rows: fight_plan.Rows(plans:, areas:, aggro_range_metres: 10.0),
    )
    as { name <> "'s first ability is a press a bot makes" }
  let assert Ok(spell) = spell_plan.in_plans(plans, Spell4BaseId(base))
    as { name <> "'s first ability is planned" }
  let assert Ok(cast_damage) =
    spell_plan.tree(spell:, started: fn(_) { True })
    |> list.find_map(fn(member) { first_strike(areas:, member:, player:) })
    as { name <> "'s first ability strikes" }
  let #(took_ms, damage_taken) =
    list.index_fold(attackers, #(event.first_ms, 0), fn(so_far, wave, index) {
      let pause = case index {
        0 -> 0
        _ -> event.pause_ms
      }
      let #(took_ms, taken) =
        fought(wave:, cast_damage:, press_ms: press.wait_ms)
      #(so_far.0 + pause + took_ms, so_far.1 + taken)
    })
  Fight(
    ability: name,
    took_ms:,
    limit_ms: event.limit_ms,
    damage_taken:,
    health:,
  )
}

/// The health the event's defended units start with, each as the load's checks make it.
pub fn defended_health(
  content content: table_store.Key,
  event event: Event,
) -> Float {
  list.fold(event.defended, 0.0, fn(sum, unit) {
    let assert Ok(built) =
      spawn.brought(
        checks: content_spawn.summon_checks(content),
        summoned: spawn_source.Summoned(
          id: SpawnId(-1),
          creature_id: unit.creature_id,
          level: Some(unit.level),
          place: unit.place,
        ),
        duty: spawn_source.Defended(unit.health_share),
      )
      as "the load's checks take the defended unit"
    sum +. int.to_float(built.max_health) *. unit.health_share
  })
}

/// An attacker as the fight reads it: its health and what it strikes for a second.
type Foe {
  Foe(health: Int, damage_per_second: Float)
}

fn foe(content content: table_store.Key, attacker attacker: Attacker) -> Foe {
  let assert Ok(built) =
    spawn.summoned(
      checks: content_spawn.summon_checks(content),
      summoned: spawn_source.Summoned(
        id: SpawnId(-1),
        creature_id: attacker.creature_id,
        level: Some(attacker.level),
        place: attacker.place,
      ),
    )
    as "the load's checks take the attacker"
  let kind =
    creature_kind.kind_of(
      kinds: content_creature_kind.kinds(content),
      creature2_id: attacker.creature_id.value,
    )
  // Its own attack: each blow as the load worked it out.
  let blows =
    list.map(built.combat.attack.offence.blows, fn(blow) {
      let assert hit.Worked(amount) = blow.damage
        as "a creature's blow is worked"
      amount
    })
  Foe(
    health: built.max_health,
    damage_per_second: int.to_float(int.sum(blows))
      *. 1000.0
      /. int.to_float(kind.attack_interval_ms),
  )
}

/// The wave's length and what the player takes of it, killing its attackers in turn.
fn fought(
  wave wave: List(Foe),
  cast_damage cast_damage: Int,
  press_ms press_ms: Int,
) -> #(Int, Int) {
  case wave {
    [] -> #(0, 0)
    [first, ..rest] -> {
      let casts = { first.health + cast_damage - 1 } / cast_damage
      let ms = casts * press_ms
      let per_second =
        list.fold(wave, 0.0, fn(sum, foe) { sum +. foe.damage_per_second })
      let taken = float.round(per_second *. int.to_float(ms) /. 1000.0)
      let #(later_ms, later) = fought(wave: rest, cast_damage:, press_ms:)
      #(ms + later_ms, taken + later)
    }
  }
}

/// The damage of one strike of the spell: its first phase's damage rows, or of its first
/// ticking rows where it has no other; none for a spell that strikes nothing itself.
fn first_strike(
  areas areas: spell_area.Areas,
  member member: spell_plan.Spell,
  player player: damage.Attacker,
) -> Result(Int, Nil) {
  use area <- result.try(spell_area.of_spell(
    areas:,
    spell4_id: member.spell4_id,
  ))
  let rows = case area.damage {
    [] -> list.map(area.ticking, fn(ticking) { ticking.damage })
    damage -> damage
  }
  case rows {
    [] -> Error(Nil)
    [_, ..] ->
      Ok(
        int.sum(
          list.map(rows, fn(effect) {
            float.round(damage.value(formula: effect.formula, attacker: player))
          }),
        ),
      )
  }
}
