//// The pure rule of a player's unit (`genesis_prime/unit/state`): how a unit starts, from what
//// the character gave it (`UnitStart`) and what the map and the tables gave the host
//// (`Derived`), and what its leaf rules decide from its state and `UnitRules`: a resource timer,
//// a movement message, the answer to a report. Layer: pure rule, no process.

import character_tables
import genesis_prime/character/message as character_message
import genesis_prime/game/cast/state as cast_state
import genesis_prime/game/connection/forward
import genesis_prime/game/connection/frames
import genesis_prime/game/connection/movement as connection_movement
import genesis_prime/game/connection/report
import genesis_prime/game/connection/unit_timer
import genesis_prime/game/departures
import genesis_prime/game/intent/character as intent_character
import genesis_prime/game/intent/unit as intent_unit
import genesis_prime/game/movement
import genesis_prime/game/player_life
import genesis_prime/game/quest
import genesis_prime/game/start_place
import genesis_prime/game/strike
import genesis_prime/message/quest_abandon.{QuestAbandon}
import genesis_prime/message/world_zone_changed.{WorldZoneChanged}
import genesis_prime/random
import genesis_prime/shared/character_address.{CharacterAddress}
import genesis_prime/shared/class_resource
import genesis_prime/shared/cooldown
import genesis_prime/shared/copy.{type Revisions, Revisions}
import genesis_prime/shared/unit_facts
import genesis_prime/shared/unit_report.{Report}
import genesis_prime/step.{TimerId}
import genesis_prime/table/id.{ClassId, RaceId}
import genesis_prime/unit/entry as unit_entry
import genesis_prime/unit/message.{
  type Arrival, type Identity, type UnitStart, ArrivesFromPlay, ArrivesFromWorld,
  Identity, UnitStart,
}
import genesis_prime/unit/out
import genesis_prime/unit/readiness
import genesis_prime/unit/state.{type Derived, Derived}
import gleam/dict
import gleam/list
import gleam/option.{None, Some}
import gleam/result
import gleam/set
import owned_test
import player_life_support
import world_entry_support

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
    saved_health: None,
    moving: False,
    hidden: set.from_list([id.PrerequisiteId(7)]),
    bars: entered.copies.bars,
    quests: entered.copies.quests,
    items: entered.copies.items,
    gear: entered.copies.gear,
    revisions:,
    move_seq:,
    report_seq: move_seq + 1,
    unrelayed_logged: set.from_list([2, 5]),
    seed: <<1, 2, 3, 4>>,
  )
}

fn life_entering(saved saved: option.Option(Int)) -> player_life.Life {
  player_life.entering(
    saved:,
    max_health: 736,
    shield: 450,
    regeneration: player_life_support.regeneration,
    place: player_life_support.place(),
  ).0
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
      path: 3,
    )
  let cassian =
    Identity(
      race_id: RaceId(5),
      class_id: ClassId(1),
      faction_id: 167,
      gender: 1,
      path: 0,
    )
  let rows = [
    // #(start, life, readiness, reason)
    #(
      start(
        character: 3,
        identity: human,
        arrival: ArrivesFromPlay,
        revisions: Revisions(bars: 0, level: 0, quests: 0, items: 0, gear: 0),
        move_seq: 0,
      ),
      life_entering(saved: None),
      readiness.ClientLoading,
      "a play entry",
    ),
    #(
      start(
        character: 3,
        identity: human,
        arrival: ArrivesFromWorld,
        revisions: Revisions(bars: 4, level: 2, quests: 6, items: 9, gear: 3),
        move_seq: 41,
      ),
      life_entering(saved: None),
      readiness.InWorldLoading,
      "a map change: the revisions and the counters of the unit it leaves",
    ),
    #(
      start(
        character: 8,
        identity: cassian,
        arrival: ArrivesFromPlay,
        revisions: Revisions(bars: 1, level: 1, quests: 1, items: 1, gear: 1),
        move_seq: 3,
      ),
      life_entering(saved: Some(0)),
      readiness.ClientLoading,
      "dead at entry",
    ),
    #(
      start(
        character: 9,
        identity: cassian,
        arrival: ArrivesFromPlay,
        revisions: Revisions(bars: 0, level: 0, quests: 0, items: 0, gear: 0),
        move_seq: 5,
      ),
      life_entering(saved: Some(100)),
      readiness.ClientLoading,
      "below max health",
    ),
  ]
  list.each(rows, fn(row) {
    let #(start, life, readiness, reason) = row
    let unit = state.new(start:, derived: derived(life:))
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
    assert unit.copies.unconfirmed == [] as reason
    assert unit.move_seq == start.move_seq as reason
    assert unit.report_seq == start.report_seq as reason
    assert unit.unrelayed_logged == start.unrelayed_logged as reason
    assert random.bytes(unit.random, 8)
      == random.bytes(random.new(seed: start.seed), 8)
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
      path: 3,
    )
  let unit =
    state.new(
      start: start(
        character: 1,
        identity:,
        arrival: ArrivesFromPlay,
        revisions: Revisions(bars: 0, level: 0, quests: 0, items: 0, gear: 0),
        move_seq: 0,
      ),
      derived: derived(life: life_entering(saved: None)),
    )
  assert unit.cast.cooldowns == cooldown.new()
  assert unit.cast.global_cooldown_ends_ms == None
  assert unit.cast.current == None
  assert unit.cast == cast_state.new()
}

/// The unit's own timers: each id belongs to one family (the order is the host's: the cast rule's
/// ids start at 1000 (`cast/state`), the strike rule's is 3 (`strike.strike_timer`), the class
/// resource's dash refill is 15, the life's two regeneration timers 8 and 9 (`player_life`) and the
/// departures terminal's 12; the life's and the departures' are taken where they are decided), and the core takes the cast, strike and
/// resource timers: the dash energy's refill runs while the slot is below its maximum, 25 points
/// a second in 250 ms ticks (`class_resource_test`, the dash refill: a server guess), and a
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
  let owners = [
    // #(timer, family, reason)
    #(
      TimerId(1000),
      Ok(message.CastTimer(timer: TimerId(1000))),
      "a cast timer",
    ),
    #(
      strike.strike_timer,
      Ok(message.StrikeTimer),
      "the strike rounds' deadline",
    ),
    #(
      class_resource.dash_timer,
      Ok(message.ResourceTimer(timer: class_resource.dash_timer)),
      "the dash energy's refill",
    ),
    #(
      TimerId(8),
      Ok(message.RegenerationTimer(timer: TimerId(8))),
      "the health regeneration",
    ),
    #(departures.timer, Ok(message.DeparturesTimer), "the terminal's move"),
    #(
      TimerId(999),
      Error(Nil),
      "no family owns it: the link's claim timer is the connection's",
    ),
  ]
  list.each(owners, fn(row) {
    let #(timer, family, reason) = row
    assert unit_timer.of(timer:) == family as reason
  })
  let rows = [
    // #(timer, expected outs, reason)
    #(
      message.ResourceTimer(timer: class_resource.dash_timer),
      Ok([
        out.Write(frames.resource_frame(
          unit_id: entered.unit_id,
          slot: class_resource.dash_slot,
          value: 106.25,
        )),
        out.StartTimer(timer: TimerId(15), after_ms: 250),
      ]),
      "the dash energy refills a tick and starts the next",
    ),
    #(
      message.CastTimer(timer: TimerId(1000)),
      Ok([]),
      "a cast timer of no cast the unit holds goes nowhere",
    ),
    #(message.StrikeTimer, Ok([]), "no strike round is open, so none closes"),
    #(
      message.RegenerationTimer(timer: TimerId(8)),
      Error(Nil),
      "the life takes its regeneration where it is decided",
    ),
    #(
      message.DeparturesTimer,
      Error(Nil),
      "the departures terminal takes its move where it is decided",
    ),
  ]
  list.each(rows, fn(row) {
    let #(timer, expected, reason) = row
    let taken =
      unit_timer.fired(
        entered: dashed,
        rules: world_entry_support.unit_rules(),
        now: world_entry_support.now(),
        timer:,
      )
    assert result.map(taken, fn(done) { done.1 }) == expected as reason
  })
}

/// The unit forwards what the character decides on as `ToCharacter(Event(..))`, with the facts it
/// reads at that moment (genesis_prime/shared/unit_facts): the zone the client reports changes
/// the unit's place, and the event that follows it carries the place it now stands at and its
/// life, and no units, since the character's quests count none.
pub fn the_unit_forwards_each_event_as_a_character_message_test() -> Nil {
  use <- owned_test.run(20_000)
  let entered = entered()
  let taken =
    connection_movement.take(
      entered:,
      rules: world_entry_support.unit_rules(),
      now: world_entry_support.now(),
      movement: intent_unit.ZoneChanged(change: WorldZoneChanged(
        old_world_zone_id: 1,
        new_world_zone_id: 2,
      )),
    )
  assert taken.zone
    == Some(connection_movement.ZoneReport(
      world_zone_id: 2,
      by: movement.ReportedByZoneChanged(old_world_zone_id: 1),
    ))
    as "the zone is the character's to follow"
  let assert [out.ToCharacter(character_message.Event(from:, facts:, event:))] =
    taken.after
    as "one event follows the zone report"
  assert from == entered.address
  assert event == character_message.Moved
  assert start_place.world_zone_id(facts.place) == 2
    as "the facts are read after the move"
  assert facts.life == player_life.own(life: entered.life)
  assert facts.units == dict.new() as "no quest of the player counts units"
}

/// A client intent the character decides is forwarded by the unit with the facts it reads when it
/// takes it: its place, and its life with whether it is dead and in a fight and the health a save
/// keeps (genesis_prime/shared/unit_facts). The unit is not changed, and a later news does not
/// reach a forwarded intent (the Design of #1483, 4.5, X3). Health 736 is the class-4 level-1
/// character's, as in the report rows below.
pub fn a_client_intent_the_character_decides_is_forwarded_with_the_facts_read_when_taken_test() -> Nil {
  use <- owned_test.run(20_000)
  let entered = state.State(..entered(), life: player_life_support.alive())
  let moved_to = player_life_support.place()
  let intent =
    intent_character.Quest(
      asked: quest.AbandonAsked(request: QuestAbandon(quest_id: 5)),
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
        place: entered.entered_at,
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
        place: moved_to,
      ),
      "after a move: the place it stands at when taken",
    ),
    #(
      state.State(..entered, life: player_life_support.dead()),
      unit_facts.Facts(
        units: dict.new(),
        life: unit_facts.OwnLife(dead: True, in_combat: False, saved_health: 0),
        place: entered.entered_at,
      ),
      "dead: the save keeps 0",
    ),
  ]
  list.each(rows, fn(row) {
    let #(unit, facts, reason) = row
    let #(after, outs) =
      forward.forwarded(
        entered: unit,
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
}

/// The unit answers a pull of its place and health with its next report number, the place it
/// stands at now and the health a save keeps: 0 while dead (`player_life.saved_health`, the
/// design of #1483, 4.4).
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
      rules: world_entry_support.unit_rules(),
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
