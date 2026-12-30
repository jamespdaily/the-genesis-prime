//// The pure rule of a player's unit (`genesis_prime/unit/state`): how a unit starts, from what
//// the character gave it (`UnitStart`) and what the map and the tables gave the host
//// (`Derived`), and what its leaf rules decide from its state and `UnitSettings`: a resource timer,
//// a movement message, the answer to a report. Layer: pure rule, no process.

import character/world_entry_support
import genesis_prime/character/intent/character as intent_character
import genesis_prime/character/message as character_message
import genesis_prime/character/quest/quest
import genesis_prime/data/message/choose_resurrection.{ChooseResurrection}
import genesis_prime/data/message/path_change_request.{PathChangeRequest}
import genesis_prime/data/message/path_unlock_request.{PathUnlockRequest}
import genesis_prime/data/message/quest_abandon.{QuestAbandon}
import genesis_prime/data/message/terrain_loaded.{TerrainLoaded}
import genesis_prime/data/message/world_zone_changed.{WorldZoneChanged}
import genesis_prime/data/table/id.{
  ClassId, Creature2Id, Faction2Id, RaceId, Spell4Id, UnitRaceId,
}
import genesis_prime/data/world/start_place
import genesis_prime/data/world/target_group
import genesis_prime/link/link
import genesis_prime/map/message as map_message
import genesis_prime/platform/address/generation
import genesis_prime/platform/address/unit_address
import genesis_prime/platform/random
import genesis_prime/platform/socket/exchange as connection_exchange
import genesis_prime/platform/step/step.{TimerId}
import genesis_prime/shared/combat/ability_charges
import genesis_prime/shared/combat/cooldown
import genesis_prime/shared/combat/kill_credit.{Credit}
import genesis_prime/shared/combat/strike_tell
import genesis_prime/shared/creature/creature_combat.{Hostile}
import genesis_prime/shared/creature/creature_path
import genesis_prime/shared/player/character_address.{CharacterAddress}
import genesis_prime/shared/player/departures
import genesis_prime/shared/quest/objective_advance
import genesis_prime/shared/quest/objective_event
import genesis_prime/shared/spell/class_resource
import genesis_prime/shared/spell/sprint as sprint_rule
import genesis_prime/shared/unit/copy.{type Revisions, Revisions}
import genesis_prime/shared/unit/unit_facts
import genesis_prime/shared/unit/unit_news
import genesis_prime/shared/unit/unit_report.{Report}
import genesis_prime/unit/cast/state as cast_state
import genesis_prime/unit/entry as unit_entry
import genesis_prime/unit/exchange
import genesis_prime/unit/input
import genesis_prime/unit/intent/unit as intent_unit
import genesis_prime/unit/life/life as connection_life
import genesis_prime/unit/life/player_life
import genesis_prime/unit/movement/movement
import genesis_prime/unit/movement/movement_step
import genesis_prime/unit/out
import genesis_prime/unit/player/forward
import genesis_prime/unit/player/objective as connection_objective
import genesis_prime/unit/player/report
import genesis_prime/unit/readiness
import genesis_prime/unit/sight/frames
import genesis_prime/unit/sight/shown
import genesis_prime/unit/sight/unit_sent
import genesis_prime/unit/spell/strike
import genesis_prime/unit/start.{
  type Arrival, type Identity, type UnitStart, ArrivesFromPlay, ArrivesFromWorld,
  Identity, UnitStart,
}
import genesis_prime/unit/state.{type Derived, Derived}
import genesis_prime/unit/unit_timer
import gleam/dict
import gleam/list
import gleam/option.{None, Some}
import gleam/set
import root/unit_take_support
import support/character_tables
import support/kill_credit_support
import support/place_support
import support/quest_support
import support/shown_creature_support
import tools/owned_test
import unit/life/player_life_support

/// A unit as the entry of a Dominion character of the class 4 builds it: the held record the
/// start and the derived values are read from.
fn entered() -> state.State {
  let #(_, entered) =
    world_entry_support.entry(
      tables: character_tables.shared(),
      character: world_entry_support.character(class: 4, faction: 166, level: 1),
    )
  entered
}

fn derived(life life: player_life.Life) -> Derived {
  let entered = entered()
  Derived(
    map: entered.map,
    address: entered.address,
    incarnation: entered.incarnation,
    unit_id: entered.unit_id,
    unit: entered.unit,
    loadout: entered.loadout,
    clock_origin_ms: entered.clock_origin_ms,
    movement: entered.movement,
    life:,
    properties: entered.properties,
    look: entered.look,
    resources: entered.resources,
  )
}

fn start(
  character character: Int,
  identity identity: Identity,
  path path: Int,
  arrival arrival: Arrival,
  revisions revisions: Revisions,
  move_seq move_seq: Int,
) -> UnitStart {
  let entered = entered()
  UnitStart(
    character: CharacterAddress(play: character),
    identity:,
    arrival:,
    place: entered.entered_at,
    return_place: None,
    saved_health: None,
    moving: False,
    hidden: set.from_list([id.PrerequisiteId(7)]),
    bind_held: False,
    bars: entered.copies.bars,
    quests: entered.copies.quests,
    items: entered.copies.items,
    gear: entered.copies.gear,
    path:,
    revisions:,
    move_seq:,
    report_seq: move_seq + 1,
    unrelayed_logged: set.from_list([2, 5]),
    sprint_setting: sprint_rule.sprint_setting,
    charges: ability_charges.new(),
    collected: [],
    camping: False,
    seed: <<1, 2, 3, 4>>,
    stay: 1,
    schematics: set.new(),
    tradeskill_tiers: dict.new(),
    achievements: dict.new(),
    generic_unlocks: set.new(),
    looks: set.new(),
    group_id: 0,
  )
}

/// The arrival's readiness is the one the entry gives: a play loads the world as it was told
/// to (`ClientLoading`), and a join from inside the world leaves the ghost moving until the
/// join's 0xAD reaches the client (`InWorldLoading`): `world_entry`'s `Readiness` doc.
pub fn a_new_unit_starts_with_the_identity_and_the_copies_it_is_given_test() -> Nil {
  use <- owned_test.run(20_000)
  let human =
    Identity(
      race_id: RaceId(1),
      class_id: ClassId(4),
      faction_id: 166,
      gender: 0,
    )
  let cassian =
    Identity(
      race_id: RaceId(5),
      class_id: ClassId(1),
      faction_id: 167,
      gender: 1,
    )
  let rows = [
    // #(start, life, readiness, reason)
    #(
      start(
        character: 3,
        identity: human,
        path: 3,
        arrival: ArrivesFromPlay,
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
      ),
      unit_take_support.life_entering(saved: None),
      readiness.ClientLoading,
      "a play entry",
    ),
    #(
      start(
        character: 3,
        identity: human,
        path: 3,
        arrival: ArrivesFromWorld,
        revisions: Revisions(
          bars: 4,
          level: 2,
          quests: 6,
          items: 9,
          gear: 3,
          path: 5,
          title: 0,
          body: 0,
          guild: 0,
          tradeskills: 0,
          achievements: 0,
          group: 0,
          pvp_flag: 0,
        ),
        move_seq: 41,
      ),
      unit_take_support.life_entering(saved: None),
      readiness.InWorldLoading,
      "a map change: the revisions and the counters of the unit it leaves",
    ),
    #(
      start(
        character: 8,
        identity: cassian,
        path: 0,
        arrival: ArrivesFromPlay,
        revisions: Revisions(
          bars: 1,
          level: 1,
          quests: 1,
          items: 1,
          gear: 1,
          path: 1,
          title: 0,
          body: 0,
          guild: 0,
          tradeskills: 0,
          achievements: 0,
          group: 0,
          pvp_flag: 0,
        ),
        move_seq: 3,
      ),
      unit_take_support.life_entering(saved: Some(0)),
      readiness.ClientLoading,
      "dead at entry",
    ),
    #(
      start(
        character: 9,
        identity: cassian,
        path: 0,
        arrival: ArrivesFromPlay,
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
        move_seq: 5,
      ),
      unit_take_support.life_entering(saved: Some(100)),
      readiness.ClientLoading,
      "below max health",
    ),
  ]
  list.each(rows, fn(row) {
    let #(start, life, readiness, reason) = row
    let made = derived(life:)
    let unit = state.new(start:, derived: made)
    assert unit.character == start.character as reason
    assert unit.identity == start.identity as reason
    assert unit.readiness == readiness as reason
    assert unit.life == life as reason
    assert unit.entered_at == start.place as reason
    assert unit.hidden == start.hidden as reason
    assert unit.copies.revisions == start.revisions as reason
    assert unit.copies.bars == start.bars as reason
    assert unit.copies.items == start.items as reason
    assert unit.copies.gear == start.gear as reason
    assert unit.copies.path == start.path as reason
    assert unit.copies.unconfirmed == [] as reason
    assert unit.move_seq == start.move_seq as reason
    assert unit.report_seq == start.report_seq as reason
    assert unit.unrelayed_logged == start.unrelayed_logged as reason
    assert random.bytes(unit.random, 8)
      == random.bytes(
        random.new(
          seed: random.sub_seed(random.new(seed: start.seed), label: <<
            start.stay:size(64),
          >>),
        ),
        8,
      )
      as reason
  })
}

/// The client has no entry message that sets a cooldown, and the client starts one only when a
/// cast starts it (`StartSpellCooldowns`, 0x14046b1e0): a new unit has none running.
pub fn a_unit_starts_with_an_empty_cooldown_book_test() -> Nil {
  use <- owned_test.run(20_000)
  let identity =
    Identity(
      race_id: RaceId(1),
      class_id: ClassId(4),
      faction_id: 166,
      gender: 0,
    )
  let unit =
    state.new(
      start: start(
        character: 1,
        identity:,
        path: 3,
        arrival: ArrivesFromPlay,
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
      ),
      derived: derived(life: unit_take_support.life_entering(saved: None)),
    )
  assert unit.cast.cooldowns == cooldown.new()
  assert unit.cast.global_cooldown_ends_ms == None
  assert unit.cast.current == None
  assert unit.cast == cast_state.new()
}

/// The unit's own timers: each id belongs to one family (the order is the host's: the cast rule's
/// ids start at 1000 (`cast/state`), the strike rule's is 3 (`strike.strike_timer`), the class
/// resource's dash refill is 15 and its sprint refill 16, the life's two regeneration timers 8 and 9 (`player_life`) and the
/// departures terminal's 12; the life's and the departures' are taken where they are decided), and the core takes the cast, strike and
/// resource timers: the dash energy's refill runs while the slot is below its maximum, 25 points
/// a second in 250 ms ticks (`class_resource_test`, the dash refill: a server guess), the sprint
/// energy's the same at 50 points a second (a marked guess), and a
/// timer that holds nothing changes nothing and starts nothing. A timer no family owns is the
/// connection's (the link's claim). The save, quest and item timers are the character's.
pub fn each_unit_timer_family_is_taken_by_its_owner_test() -> Nil {
  use <- owned_test.run(20_000)
  let entered = entered()
  let #(resources, _) =
    class_resource.pay(resources: entered.resources, payments: [
      class_resource.Payment(slot: class_resource.dash_slot, amount: 100),
    ])
  let dashed = state.State(..entered, resources:)
  let #(resources, _) =
    class_resource.pay(resources: entered.resources, payments: [
      class_resource.Payment(slot: class_resource.sprint_slot, amount: 25),
    ])
  let sprinted = state.State(..entered, resources:)
  let owners = [
    // #(timer, family, reason)
    #(TimerId(1000), Ok(input.CastTimer(timer: TimerId(1000))), "a cast timer"),
    #(strike.strike_timer, Ok(input.StrikeTimer), "the strike rounds' deadline"),
    #(
      class_resource.dash_timer,
      Ok(input.ResourceTimer(timer: class_resource.dash_timer)),
      "the dash energy's refill",
    ),
    #(
      class_resource.sprint_timer,
      Ok(input.ResourceTimer(timer: class_resource.sprint_timer)),
      "the sprint energy's refill",
    ),
    #(
      TimerId(8),
      Ok(input.RegenerationTimer(timer: TimerId(8))),
      "the health regeneration",
    ),
    #(departures.timer, Ok(input.DeparturesTimer), "the terminal's move"),
    #(
      TimerId(900),
      Ok(input.RegenerationTimer(timer: TimerId(900))),
      "the first of the heals that wait",
    ),
    #(
      TimerId(999),
      Ok(input.RegenerationTimer(timer: TimerId(999))),
      "the last of the heals that wait, below the cast timers",
    ),
    #(
      link.claim_timer,
      Error(Nil),
      "no family owns it: the link's claim timer is the connection's",
    ),
  ]
  list.each(owners, fn(row) {
    let #(timer, family, reason) = row
    assert unit_timer.of(timer:) == family as reason
  })
  let landing = player_life_support.place()
  let landed = state.State(..entered, departing: Some(landing))
  let rows = [
    // #(unit, timer, expected outs, reason)
    #(
      dashed,
      input.ResourceTimer(timer: class_resource.dash_timer),
      [
        out.Write(frames.resource_frame(
          unit_id: entered.unit_id,
          slot: class_resource.dash_slot,
          value: 106.25,
        )),
        out.StartTimer(timer: TimerId(15), after_ms: 250),
      ],
      "the dash energy refills a tick and starts the next",
    ),
    #(
      sprinted,
      input.ResourceTimer(timer: class_resource.sprint_timer),
      [
        out.Write(frames.resource_frame(
          unit_id: entered.unit_id,
          slot: class_resource.sprint_slot,
          value: 987.5,
        )),
        out.StartTimer(timer: TimerId(16), after_ms: 250),
      ],
      "the sprint energy refills a tick, 12.5 of the 975 it holds, and starts the next",
    ),
    #(
      dashed,
      input.CastTimer(timer: TimerId(1000)),
      [],
      "a cast timer of no cast the unit holds goes nowhere",
    ),
    #(dashed, input.StrikeTimer, [], "no strike round is open, so none closes"),
    #(
      state.State(..entered, life: player_life_support.alive()),
      input.RegenerationTimer(timer: TimerId(8)),
      [],
      "a unit at its maximum health has nothing to regenerate: the tick changes nothing",
    ),
    #(
      entered,
      input.DeparturesTimer,
      [],
      "a unit with no landing kept has nowhere to go",
    ),
    #(
      state.State(..landed, life: player_life_support.dead()),
      input.DeparturesTimer,
      [],
      "a dead unit does not leave: the landing is dropped",
    ),
    #(
      state.State(..landed, life: player_life_support.alive()),
      input.DeparturesTimer,
      [
        out.ToCharacter(character_message.MapChange(
          from: entered.address,
          move: character_message.Move(
            place: landing,
            health: Some(736),
            told: None,
            kind: character_message.Landing,
          ),
        )),
      ],
      "a live unit with a landing asks the character to move it, at the health a save keeps (a level-1 class 4: 736)",
    ),
  ]
  list.each(rows, fn(row) {
    let #(unit, timer, expected, reason) = row
    let #(_, outs) =
      unit_timer.fired(
        entered: unit,
        unit_settings: world_entry_support.unit_settings(),
        now: world_entry_support.now(),
        timer:,
      )
    assert outs == expected as reason
  })
  // The departure clears the landing it takes, whatever it decides.
  let #(left, _) =
    unit_timer.fired(
      entered: landed,
      unit_settings: world_entry_support.unit_settings(),
      now: world_entry_support.now(),
      timer: input.DeparturesTimer,
    )
  assert left.departing == None as "the landing is taken"
  // A health tick of the life's timer 8 writes the player's own 0x092F, tells its viewers the
  // health through the map and asks the next tick while the player is below its maximum
  // (`player_life.timer_fired`): 736 health at 0.025 each 500 ms adds 18, so 700 becomes 718
  // (the migration 0015 choices and UnitProperty2 8 = 1.0, as `game_connection_regeneration_test`).
  let hurt =
    state.State(
      ..entered,
      life: unit_take_support.life_entering(saved: Some(700)),
    )
  let #(after, outs) =
    unit_timer.fired(
      entered: hurt,
      unit_settings: world_entry_support.unit_settings(),
      now: world_entry_support.now(),
      timer: input.RegenerationTimer(timer: TimerId(8)),
    )
  let assert [
    out.Write(frame),
    out.TellMap(connection_exchange.AskGame(exchange.TellMap(told: map_message.PlayerBroadcast(
      news: unit_news.PeerNews(
        news: unit_news.Health(health: 718, dead: False),
        ..,
      ),
      ..,
    )))),
    out.StartTimer(timer: TimerId(8), after_ms: 500),
  ] = outs
    as "a hurt player's tick: its 0x092F, the health told to the viewers and the next tick"
  assert frame.message_id == 0x092F
  assert player_life.health(life: after.life) == 718
}

/// The unit forwards what the character decides on as `ToCharacter(Event(..))`, with the facts it
/// reads at that moment (genesis_prime/shared/unit/unit_facts): the zone the client reports changes
/// the unit's place, and the event that follows it carries the place it now stands at and its
/// life, and no units, since the character's quests count none.
pub fn the_unit_forwards_each_event_as_a_character_message_test() -> Nil {
  use <- owned_test.run(20_000)
  let entered = entered()
  let taken =
    movement_step.take(
      entered:,
      unit_settings: world_entry_support.unit_settings(),
      now: world_entry_support.now(),
      movement: intent_unit.ZoneChanged(change: WorldZoneChanged(
        old_world_zone_id: 1,
        new_world_zone_id: 2,
      )),
    )
  let #(_, outs, _) = taken
  let assert [
    out.TellMap(..),
    out.ToCharacter(character_message.Event(
      from: zone_from,
      facts: zone_facts,
      event: zone_event,
    )),
    out.ToCharacter(character_message.Event(from:, facts:, event:)),
  ] = outs
    as "the map is told the place, then the character the zone and then the move's event"
  assert zone_from == entered.address
  assert zone_event == character_message.ZoneChanged(world_zone_id: 2)
    as "the zone is the character's to follow"
  assert zone_facts.place == entered.entered_at
    as "the zone's facts are the place before the message, the move's the place after it"
  assert from == entered.address
  assert event == character_message.Moved
  assert start_place.world_zone_id(facts.place) == 2
    as "the facts are read after the move"
  assert facts.life == player_life.own(life: entered.life)
  assert facts.units == dict.new() as "no quest of the player counts units"
  // The other events, each the one `ToCharacter` with the facts read at the moment it comes,
  // and the unit as it was.
  let credit =
    Credit(
      unit_id: 77,
      creature_id: Creature2Id(52_900),
      faction_id: Faction2Id(171),
      level: 3,
      place: place_support.live_character_place(),
      corpse_for_ms: 60_000,
      share: kill_credit_support.paid_in_full(),
      checklist_index: 0,
    )
  let target =
    target_group.Unit(
      creature_id: Creature2Id(52_900),
      faction_id: Faction2Id(171),
      unit_race_id: UnitRaceId(0),
      set_id: 0,
    )
  let used =
    objective_event.Used(
      target:,
      checklist_index: 2,
      unit: quest_support.unit_ref(unit_id: 77),
      by_item: False,
    )
  let advances = [
    objective_advance.Advance(quest_id: 5, objective_index: 1, amount: 1),
  ]
  let now = world_entry_support.now()
  let rows = [
    // #(outs, the event told, reason)
    #(
      unit_sent.taken(
        entered:,
        unit_settings: world_entry_support.unit_settings(),
        now:,
        address: entered.address,
        sent: exchange.SentByKill(credit:),
      ).1,
      character_message.Killed(credit:),
      "a kill's credit",
    ),
    #(
      connection_objective.used(
        entered:,
        unit_settings: world_entry_support.unit_settings(),
        now:,
        target:,
        event: used,
      ).1,
      character_message.Counted(event: used),
      "a use of a creature that no landing names",
    ),
    #(
      connection_objective.counted(
        entered:,
        unit_settings: world_entry_support.unit_settings(),
        now:,
        event: objective_event.Cast(spell4_id: Spell4Id(1), target: None),
      ).1,
      character_message.Counted(event: objective_event.Cast(
        spell4_id: Spell4Id(1),
        target: None,
      )),
      "a cast count",
    ),
    #(
      connection_objective.counted(
        entered:,
        unit_settings: world_entry_support.unit_settings(),
        now:,
        event: objective_event.TalkedTo(target:, checklist_index: 2),
      ).1,
      character_message.Counted(event: objective_event.TalkedTo(
        target:,
        checklist_index: 2,
      )),
      "a talk",
    ),
    #(
      connection_objective.advanced(
        entered:,
        unit_settings: world_entry_support.unit_settings(),
        now:,
        advances:,
        with: Some(used),
      ).1,
      character_message.Advanced(advances:, with: Some(used)),
      "a cast's advances with the use that made them",
    ),
  ]
  list.each(rows, fn(row) {
    let #(outs, event, reason) = row
    let facts =
      unit_facts.Facts(
        units: dict.new(),
        life: player_life.own(life: entered.life),
        control: state.own_control(entered:),
        place: movement.place(entered.movement),
        own_unit_id: entered.unit_id,
      )
    assert outs
      == [
        out.ToCharacter(character_message.Event(
          from: entered.address,
          facts:,
          event:,
        )),
      ]
      as reason
  })
  // The terrain the client reports loaded is told to the map and then to the character as
  // `TerrainReady`, before the move's event.
  let #(_, loaded, _) =
    movement_step.take(
      entered:,
      unit_settings: world_entry_support.unit_settings(),
      now:,
      movement: intent_unit.TerrainReady(loaded: TerrainLoaded(world_zone_id: 2)),
    )
  let assert [
    out.TellMap(connection_exchange.AskGame(exchange.TellMap(
      told: map_message.Ready(..),
    ))),
    out.ToCharacter(character_message.Event(
      event: character_message.TerrainReady(world_zone_id: 2),
      ..,
    )),
    out.ToCharacter(character_message.Event(event: character_message.Moved, ..)),
  ] = loaded
    as "the terrain the client reported is told to the map, then to the character, before the move's event"
  Nil
}

/// A client intent the character decides is forwarded by the unit with the facts it reads when it
/// takes it: its place, and its life with whether it is dead and in a fight and the health a save
/// keeps (genesis_prime/shared/unit/unit_facts). The unit is not changed, and a later news does not
/// reach a forwarded intent (the Design, 4.5, X3). Health 736 is the class-4 level-1
/// character's, as in the report rows below.
pub fn a_client_intent_the_character_decides_is_forwarded_with_the_facts_read_when_taken_test() -> Nil {
  use <- owned_test.run(20_000)
  let entered = state.State(..entered(), life: player_life_support.alive())
  let moved_to = player_life_support.place()
  let intent =
    intent_character.Quest(
      asked: quest.AbandonAsked(request: QuestAbandon(quest_id: 5)),
    )
  let #(threatened, _) =
    player_life.threatened(
      life: entered.life,
      unit_id: 9,
      creature_life: 100,
      gone: set.new(),
    )
  let first_place =
    place_support.at(
      world_id: 3460,
      world_zone_id: 5967,
      x: 3.0,
      y: 0.0,
      z: -3.0,
    )
  let second_place =
    place_support.at(
      world_id: 3460,
      world_zone_id: 5967,
      x: 9.0,
      y: 0.0,
      z: -3.0,
    )
  let with_creature =
    state.State(
      ..entered,
      shown: dict.from_list([
        #(
          9,
          shown_creature_support.a_creature(
            at: first_place,
            face: None,
            faced_yaw: None,
          ),
        ),
      ]),
    )
  let rows = [
    // #(unit, expected facts, reason)
    #(
      entered,
      unit_facts.Facts(
        units: dict.new(),
        life: unit_facts.OwnLife(
          dead: False,
          in_combat: False,
          saved_health: 736,
        ),
        control: state.own_control(entered:),
        place: entered.entered_at,
        own_unit_id: entered.unit_id,
      ),
      "alive, standing at its entry",
    ),
    #(
      state.State(
        ..entered,
        movement: movement.placed(state: entered.movement, place: moved_to),
      ),
      unit_facts.Facts(
        units: dict.new(),
        life: unit_facts.OwnLife(
          dead: False,
          in_combat: False,
          saved_health: 736,
        ),
        control: state.own_control(entered:),
        place: moved_to,
        own_unit_id: entered.unit_id,
      ),
      "after a move: the place it stands at when taken",
    ),
    #(
      state.State(..entered, life: player_life_support.dead()),
      unit_facts.Facts(
        units: dict.new(),
        life: unit_facts.OwnLife(dead: True, in_combat: False, saved_health: 0),
        control: state.own_control(entered:),
        place: entered.entered_at,
        own_unit_id: entered.unit_id,
      ),
      "dead: the save keeps 0",
    ),
    #(
      state.State(..entered, life: threatened),
      unit_facts.Facts(
        units: dict.new(),
        life: unit_facts.OwnLife(
          dead: False,
          in_combat: True,
          saved_health: 736,
        ),
        control: state.own_control(entered:),
        place: entered.entered_at,
        own_unit_id: entered.unit_id,
      ),
      "a creature holds it in a fight: the save still keeps the health",
    ),
    #(
      with_creature,
      unit_facts.Facts(
        units: dict.from_list([#(9, standing_at(first_place))]),
        life: unit_facts.OwnLife(
          dead: False,
          in_combat: False,
          saved_health: 736,
        ),
        control: state.own_control(entered:),
        place: entered.entered_at,
        own_unit_id: entered.unit_id,
      ),
      "a creature of the picture stands where its news put it",
    ),
  ]
  list.each(rows, fn(row) {
    let #(unit, facts, reason) = row
    let #(after, outs) =
      forward.forwarded(
        entered: unit,
        tables: world_entry_support.unit_settings().tables,
        now: world_entry_support.now(),
        seq: 7,
        intent:,
      )
    assert outs
      == [
        out.ToCharacter(character_message.Forwarded(seq: 7, intent:, facts:)),
      ]
      as reason
    assert after == unit as "forwarding changes nothing of the unit"
  })
  // The unlock of a path takes the same hop: in a fight it is forwarded with the combat the
  // unit read when it took it (opcode.0x89a), and the unit is left as it was.
  let unlock = intent_character.PathUnlock(request: PathUnlockRequest(path: 2))
  let in_a_fight = state.State(..entered, life: threatened)
  let #(after_unlock, unlock_outs) =
    forward.forwarded(
      entered: in_a_fight,
      tables: world_entry_support.unit_settings().tables,
      now: world_entry_support.now(),
      seq: 9,
      intent: unlock,
    )
  assert unlock_outs
    == [
      out.ToCharacter(character_message.Forwarded(
        seq: 9,
        intent: unlock,
        facts: unit_facts.Facts(
          units: dict.new(),
          life: unit_facts.OwnLife(
            dead: False,
            in_combat: True,
            saved_health: 736,
          ),
          control: state.own_control(entered:),
          place: entered.entered_at,
          own_unit_id: entered.unit_id,
        ),
      )),
    ]
    as "an unlock in a fight is forwarded with the combat flag set"
  assert after_unlock == in_a_fight
    as "forwarding the unlock changes nothing of the unit"
  // The change of the active path takes the same hop, with the combat the unit read when it
  // took the request (opcode.0x6b2); a combat that starts after that step is the next request's.
  let change =
    intent_character.PathChange(request: PathChangeRequest(
      path: 1,
      pays_to_skip_cooldown: 0,
    ))
  let #(after_change, change_outs) =
    forward.forwarded(
      entered: in_a_fight,
      tables: world_entry_support.unit_settings().tables,
      now: world_entry_support.now(),
      seq: 11,
      intent: change,
    )
  assert change_outs
    == [
      out.ToCharacter(character_message.Forwarded(
        seq: 11,
        intent: change,
        facts: unit_facts.Facts(
          units: dict.new(),
          life: unit_facts.OwnLife(
            dead: False,
            in_combat: True,
            saved_health: 736,
          ),
          control: state.own_control(entered:),
          place: entered.entered_at,
          own_unit_id: entered.unit_id,
        ),
      )),
    ]
    as "a path change in a fight is forwarded with the combat flag set"
  assert after_change == in_a_fight
    as "forwarding the path change changes nothing of the unit"
  // The creature moves by a later news: what was forwarded keeps the place it was read at, and
  // the next intent reads the place the news gave.
  let #(_, read_first) =
    forward.forwarded(
      entered: with_creature,
      tables: world_entry_support.unit_settings().tables,
      now: world_entry_support.now(),
      seq: 7,
      intent:,
    )
  let moved =
    state.State(
      ..with_creature,
      shown: shown.with_path(
        picture: with_creature.shown,
        unit_id: 9,
        path: creature_path.Standing(at: second_place),
      ),
    )
  let #(_, read_second) =
    forward.forwarded(
      entered: moved,
      tables: world_entry_support.unit_settings().tables,
      now: world_entry_support.now(),
      seq: 8,
      intent:,
    )
  let assert [out.ToCharacter(character_message.Forwarded(facts: first, ..))] =
    read_first
  let assert [out.ToCharacter(character_message.Forwarded(facts: second, ..))] =
    read_second
  assert dict.get(first.units, 9) == Ok(standing_at(first_place))
    as "the intent forwarded before the news holds the creature where it was"
  assert dict.get(second.units, 9) == Ok(standing_at(second_place))
    as "the intent taken after the news reads the creature where it moved"
}

/// What a click reads of the creature `shown_creature_support.a_creature` shows standing at `place`.
fn standing_at(place: start_place.Place) -> unit_facts.Fact {
  unit_facts.Creature(talkable: unit_facts.Talkable(
    creature_id: Creature2Id(73_464),
    faction_id: 0,
    checklist_index: 0,
    place:,
    hit_radius: 3.0,
    alive: True,
    hostile_to: Hostile(exile: False, dominion: False),
    held: [],
    event_talk: False,
  ))
}

/// The unit answers a pull of its place and health with its next report number, the place it
/// stands at now and the health a save keeps: 0 while dead (`player_life.saved_health`, the
/// design, 4.4).
pub fn a_report_is_answered_with_the_place_and_health_at_the_answer_test() -> Nil {
  use <- owned_test.run(20_000)
  let entered = state.State(..entered(), life: player_life_support.alive())
  let moved_to = player_life_support.place()
  // A unit that has been started and not begun: the character saves it at the place it was
  // started at and the health its last save kept.
  let #(entry_start, placement) =
    world_entry_support.start_inputs(class_id: 4, level: 1)
  let assert Ok(entering) =
    unit_entry.start(
      start: UnitStart(..entry_start, saved_health: Some(100)),
      placement:,
      unit_settings: world_entry_support.unit_settings(),
    )
    as "the tables hold the level's rows"
  let rows = [
    // #(unit, expected report, reason)
    #(
      entering,
      Report(
        revision: entering.report_seq + 1,
        place: entry_start.place,
        health: Some(100),
      ),
      "entering: the entry place and the health the last save kept",
    ),
    #(
      entered,
      Report(
        revision: entered.report_seq + 1,
        place: entered.entered_at,
        health: Some(736),
      ),
      "standing",
    ),
    #(
      state.State(
        ..entered,
        movement: movement.placed(state: entered.movement, place: moved_to),
      ),
      Report(
        revision: entered.report_seq + 1,
        place: moved_to,
        health: Some(736),
      ),
      "mid-move: the place it stands at now",
    ),
    #(
      state.State(..entered, life: player_life_support.dead()),
      Report(
        revision: entered.report_seq + 1,
        place: entered.entered_at,
        health: Some(0),
      ),
      "dead: the save keeps 0",
    ),
  ]
  list.each(rows, fn(row) {
    let #(unit, expected, reason) = row
    let #(after, outs) = report.pulled(entered: unit, request: 12)
    assert outs
      == [
        out.ToCharacter(character_message.Reported(
          from: unit.address,
          request: 12,
          report: expected,
        )),
      ]
      as reason
    assert after.report_seq == expected.revision as reason
  })
}

/// A send names the unit it was sent to, and the unit takes it only when that is its own address:
/// one sent to an earlier unit (before a camp or the Holocrypt) changes nothing and writes
/// nothing (the Design, 4.2a). Taken for its own, the same send does its kind's work.
pub fn a_send_to_an_earlier_units_address_is_dropped_and_one_to_its_own_is_taken_test() -> Nil {
  use <- owned_test.run(20_000)
  let entered = entered()
  let earlier =
    unit_address.issue(
      map: entered.map,
      incarnation: entered.incarnation,
      number: unit_address.number(address: entered.address) + 1,
      rank: unit_address.rank(address: entered.address),
    )
  let credit =
    Credit(
      unit_id: 77,
      creature_id: Creature2Id(52_900),
      faction_id: Faction2Id(171),
      level: 3,
      place: place_support.live_character_place(),
      corpse_for_ms: 60_000,
      share: kill_credit_support.paid_in_full(),
      checklist_index: 0,
    )
  let sends = [
    // #(send, taken for its own: is anything changed or done, reason)
    #(
      exchange.SentByKill(credit:),
      fn(after: state.State, outs: List(out.Out)) {
        after == entered && outs != []
      },
      "a kill's credit is told to the character",
    ),
    #(
      exchange.SentByMap(notice: map_message.Gone(unit_id: 9)),
      fn(after: state.State, _outs: List(out.Out)) {
        set.contains(after.gone, 9)
      },
      "the map's Gone marks the unit gone",
    ),
    #(
      exchange.SentByPeer(news: unit_news.PeerNews(
        unit_id: 9,
        news: unit_news.Removed,
      )),
      fn(after: state.State, outs: List(out.Out)) {
        after == entered && outs == []
      },
      "the removal of a unit the client does not show writes nothing",
    ),
    #(
      exchange.SentByFoe(fight: strike_tell.Released(unit_id: 9)),
      fn(after: state.State, _outs: List(out.Out)) { after == entered },
      "a creature's release of a player that no fight holds changes nothing",
    ),
  ]
  list.each(sends, fn(row) {
    let #(sent, takes, reason) = row
    let dropped =
      unit_sent.taken(
        entered:,
        unit_settings: world_entry_support.unit_settings(),
        now: world_entry_support.now(),
        address: earlier,
        sent:,
      )
    assert dropped == #(entered, [])
      as { reason <> ": sent to an earlier unit" }
    let #(after, outs) =
      unit_sent.taken(
        entered:,
        unit_settings: world_entry_support.unit_settings(),
        now: world_entry_support.now(),
        address: entered.address,
        sent:,
      )
    assert takes(after, outs) as { reason <> ": sent to its own address" }
  })
}

/// A viewer that the map says now sees the unit (`SeenBy`) gets the unit's snapshot of that sight:
/// the snapshot is told by the unit's own address and names the viewer, never the other way
/// round (`by` of `SeenBy` is the viewer, `by` of `PlayerSnapshot` is the owner).
pub fn the_snapshot_told_for_a_viewer_names_the_unit_as_owner_and_the_viewer_as_viewer_test() -> Nil {
  use <- owned_test.run(20_000)
  let entered = entered()
  let viewer =
    unit_address.issue(
      map: entered.map,
      incarnation: entered.incarnation,
      number: unit_address.number(address: entered.address) + 1,
      rank: unit_address.rank(address: entered.address),
    )
  let seen = generation.first()
  let #(_, outs) =
    unit_sent.taken(
      entered:,
      unit_settings: world_entry_support.unit_settings(),
      now: world_entry_support.now(),
      address: entered.address,
      sent: exchange.SentByMap(notice: map_message.SeenBy(
        by: viewer,
        unit_id: 9,
        generation: seen,
      )),
    )
  let assert [
    out.TellMap(connection_exchange.AskGame(exchange.TellMap(told: map_message.PlayerSnapshot(
      by: owner,
      viewer: named,
      generation: told_generation,
      ..,
    )))),
  ] =
    list.filter(outs, fn(each) {
      case each {
        out.TellMap(..) -> True
        _ -> False
      }
    })
    as "the unit tells the map one snapshot of the sight"
  assert owner == entered.address as "the unit is the owner of its snapshot"
  assert named == viewer as "the viewer is the one the map named"
  assert told_generation == seen
    as "the snapshot is of the generation the map named"
}

/// The unit moves the player to another world by telling the character (`MapChange`), after its
/// own last frames and as the last of what it does: the Holocrypt's choice, taken by a dead
/// player (`resurrection.take`), writes the coming back and then asks for the move to the
/// race's and faction's start in the world it is in (`start_place.holocrypt`: the server's
/// choice), with a full health and no system line. A camp's leave and the map change's end
/// (`Left`) are the entry's build.
pub fn a_map_change_and_a_camp_are_the_characters_messages_after_the_units_last_frames_test() -> Nil {
  use <- owned_test.run(20_000)
  let dead = state.State(..entered(), life: player_life_support.dead())
  let #(after, outs) =
    connection_life.life_message(
      entered: dead,
      unit_settings: world_entry_support.unit_settings(),
      now: world_entry_support.now(),
      chosen: ChooseResurrection(
        unit_id: dead.unit_id,
        choice: 2,
        caster_unit_id: 0,
      ),
    )
  let assert #(frames_first, [last]) = list.split(outs, list.length(outs) - 1)
    as "the outs end with one message"
  let assert out.ToCharacter(character_message.MapChange(
    from:,
    move: character_message.Move(place:, health:, told:, kind:),
  )) = last
    as "the unit's last out is the move"
  assert from == dead.address
  assert health == None as "the Holocrypt's join gives a full health"
  assert told == None as "the Holocrypt writes no system line"
  assert kind == character_message.Ordered
    as "the Holocrypt's move is sent again as it was, the player dead or alive"
  assert start_place.world_id(place) == start_place.world_id(dead.entered_at)
    as "the Holocrypt is in the world the player is in"
  assert !list.any(frames_first, fn(each) {
    case each {
      out.ToCharacter(..) | out.End(..) -> True
      out.Write(..)
      | out.TellMap(..)
      | out.TellMove(..)
      | out.StartTimer(..)
      | out.CancelTimer(..)
      | out.Log(..) -> False
    }
  })
    as "everything the unit does before is a frame, a tell, a timer or a line"
  assert list.any(frames_first, fn(each) {
    case each {
      out.Write(frame) -> frame.message_id == 0x088C
      out.ToCharacter(..)
      | out.End(..)
      | out.TellMap(..)
      | out.TellMove(..)
      | out.StartTimer(..)
      | out.CancelTimer(..)
      | out.Log(..) -> False
    }
  })
    as "the coming back is written first (0x088C, opcode.0x88c)"
  assert player_life.state(life: after.life) == player_life.Alive
}
