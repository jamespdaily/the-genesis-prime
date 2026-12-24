//// The unit's side of the messages it exchanges with the link and the character while it still
//// runs inside the host (part 10a; the Design's 4.2, 4.2a, 4.5, 4.7, 4.8 and 6.5):
//// the probe the character's own triggers use, the settled quest copy `Begin` carries, the
//// unit's own random stream, the move the character bounces, the cleanup that runs once
//// whichever of `Leave` and `Left` comes first, and the one terminal message a unit that has
//// begun ends with. Layer: the pure unit rule through `take`, no process.
//// Expected values come from these places.
//// - The facts a probe answers with are the picture, life and place of the unit as they stand
////   the moment it takes the probe (`shown.facts`), compared with the same state read directly.
//// - The cleanup is `connection/leave.left`, the leaf the host ran for a `Leave` before the
////   taker; its outs are what each order must give once.
//// - The final report is the unit's next report (`unit_state.reported`: the counter above the
////   unit's own, the place it stands at, the health a save keeps).
//// - The stream of a unit is the sub-seed of the base seed for the label of its stay on the
////   connection (`unit/state` `stream_label`; Design 6.5; genesis_prime/platform/random
////   `sub_seed`).

import character/world_entry_support
import genesis_prime/character/last_message
import genesis_prime/character/message as character_message
import genesis_prime/character/world_entry
import genesis_prime/data/message/camp_finished.{CampFinished}
import genesis_prime/data/message/disconnect_reason.{LostUserServer}
import genesis_prime/data/table/id.{Creature2Id, Faction2Id}
import genesis_prime/data/world/spawn_id.{SpawnId}
import genesis_prime/platform/random
import genesis_prime/platform/step/step.{LogDebug}
import genesis_prime/platform/store/store
import genesis_prime/shared/combat/ability_charges
import genesis_prime/shared/combat/kill_credit.{Credit}
import genesis_prime/shared/creature/creature_combat
import genesis_prime/shared/player/after_save
import genesis_prime/shared/player/character_address.{CharacterAddress}
import genesis_prime/shared/player/departures
import genesis_prime/shared/quest/quest_view
import genesis_prime/shared/spell/sprint as sprint_rule
import genesis_prime/shared/unit/copy
import genesis_prime/shared/unit/unit_facts
import genesis_prime/shared/unit/unit_report.{Report}
import genesis_prime/unit/entry as unit_entry
import genesis_prime/unit/exchange
import genesis_prime/unit/input as unit_input
import genesis_prime/unit/intent/unit as intent_unit
import genesis_prime/unit/life/player_life
import genesis_prime/unit/message as unit_message
import genesis_prime/unit/movement/movement
import genesis_prime/unit/movement/projector_step
import genesis_prime/unit/out.{type Out}
import genesis_prime/unit/player/copies
import genesis_prime/unit/player/leave as connection_leave
import genesis_prime/unit/sight/shown
import genesis_prime/unit/spell/casting as connection_casting
import genesis_prime/unit/spell/sprint_step
import genesis_prime/unit/stage
import genesis_prime/unit/start.{Placement, UnitStart}
import genesis_prime/unit/state as unit_state
import gleam/bit_array
import gleam/dict
import gleam/list
import gleam/option.{None, Some}
import gleam/set
import map/map_support
import root/unit_take_support
import support/character_tables
import support/place_support
import support/quest_support
import tools/owned_test
import unit/life/player_life_support

fn from_character(
  message message: unit_message.CharacterMessage,
) -> unit_input.Input {
  unit_input.FromCharacter(message:)
}

/// A unit holding a creature in its picture.
fn seeing_a_creature(state state: unit_state.State) -> unit_state.State {
  let creature =
    shown.ShownObject(
      spawn_id: SpawnId(9),
      creature_id: Creature2Id(1),
      faction_id: 0,
      checklist_index: 0,
      place: state.entered_at,
      hit_radius: 0.0,
      hostile_to: creature_combat.Hostile(exile: False, dominion: False),
    )
  unit_state.State(..state, shown: dict.insert(state.shown, 9, creature))
}

// ---- the probe ----

pub fn a_unit_answers_a_probe_with_the_facts_at_the_moment_it_takes_it_test() -> Nil {
  use <- owned_test.run(20_000)
  // The state the unit is in, then the facts the probe must carry: the picture of its units, its
  // own life as the character's rules read it, and where it stands.
  let rows = [
    #("alive, none shown", unit_take_support.entered(), dict.new()),
    #(
      "dead, none shown",
      unit_state.State(
        ..unit_take_support.entered(),
        life: player_life_support.dead(),
      ),
      dict.new(),
    ),
    #(
      "alive with a creature shown",
      seeing_a_creature(state: unit_take_support.entered()),
      dict.from_list([#(9, 9)]),
    ),
    #(
      "still entering: a probe is no write, so it is answered at once",
      unit_take_support.entering(),
      dict.new(),
    ),
  ]
  list.each(rows, fn(row) {
    let #(reason, unit, shown_ids) = row
    let #(after, outs) =
      unit_take_support.take(
        state: unit,
        input: from_character(unit_message.Probe(
          from: unit_take_support.the_character(),
          probe: 7,
        )),
      )
    let assert [out.ToCharacter(character_message.Faced(from:, probe:, facts:))] =
      outs
      as reason
    assert from == unit.address as reason
    assert probe == 7 as reason
    assert dict.keys(facts.units) == dict.keys(shown_ids) as reason
    assert facts.life == player_life.own(life: unit.life) as reason
    assert facts.place == movement.place(state: unit.movement) as reason
    assert after == unit as "a probe changes nothing"
  })
  // The facts are those of the moment the probe is taken: the same probe after the player died
  // answers with the dead life.
  let alive = unit_take_support.entered()
  let dead = unit_state.State(..alive, life: player_life_support.dead())
  let probe =
    from_character(unit_message.Probe(
      from: unit_take_support.the_character(),
      probe: 1,
    ))
  let assert #(_, [out.ToCharacter(character_message.Faced(facts: before, ..))]) =
    unit_take_support.take(state: alive, input: probe)
  let assert #(_, [out.ToCharacter(character_message.Faced(facts: after, ..))]) =
    unit_take_support.take(state: dead, input: probe)
  assert before.life != after.life
    as "a unit that died answers with the life it has now, not the one it had"
  // A probe from a character the unit is not attached to is dropped.
  let #(_, outs) =
    unit_take_support.take(
      state: alive,
      input: from_character(unit_message.Probe(
        from: CharacterAddress(play: 99),
        probe: 1,
      )),
    )
  assert list.all(outs, fn(each) {
    case each {
      out.ToCharacter(..) -> False
      out.Write(..)
      | out.TellMap(..)
      | out.TellMove(..)
      | out.StartTimer(..)
      | out.CancelTimer(..)
      | out.Log(..)
      | out.End(..) -> True
    }
  })
    as "another character's probe is not answered"
}

// ---- the settled quest copy ----

pub fn a_begin_applies_the_settled_quest_copy_before_the_burst_and_writes_none_of_its_own_test() -> Nil {
  use <- owned_test.run(20_000)
  let loaded = unit_take_support.loaded_quests()
  let settled = copy.Quests(..loaded, held_buttons: set.from_list([77, 78]))
  let begin = fn(quests) {
    unit_take_support.take(
      state: unit_take_support.entering(),
      input: from_character(unit_message.Begin(
        from: unit_take_support.the_character(),
        block: [],
        quests:,
      )),
    )
  }
  let #(with_loaded, loaded_outs) = begin(loaded)
  let #(with_settled, settled_outs) = begin(settled)
  assert with_settled.copies.quests == settled
    as "the unit holds the settled copy once begun"
  assert with_loaded.copies.quests == loaded
  assert with_settled.copies.revisions
    == unit_take_support.entering().copies.revisions
    as "the copy is applied at the revision the unit starts at: the character's next quests copy is one above it"
  assert out.frames(outs: settled_outs) == out.frames(outs: loaded_outs)
    as "the settled copy writes no frame of its own: the frames are the character's block"
  assert with_settled.stage == stage.Entered
}

pub fn a_kill_credit_while_entering_reads_the_loaded_quest_view_and_the_login_does_not_change_whether_it_reads_units_test() -> Nil {
  use <- owned_test.run(20_000)
  let tables = character_tables.shared()
  // Quest 1823's objective 1915 is of type 14 (QuestObjective.type.14): it counts the units a
  // player stands among, so a view holding it reads them.
  let reading_rows = [quest_support.accepted(quest_id: 1823, progress: [0])]
  let reading = quest_support.view_of(rows: reading_rows)
  let none = quest_support.view_of(rows: [])
  assert quest_view.reads_units(view: reading, tables:)
  assert !quest_view.reads_units(view: none, tables:)
  // Quest 3487's objective 4489 is of type 10 with data 1322, a TargetGroup (QuestObjective.type.10):
  // the server counts a use or a kill of a unit of the group, so a view holding it reads the units too.
  let group_rows = [
    quest_support.accepted(quest_id: 3487, progress: [0, 0, 0]),
  ]
  let group = quest_support.view_of(rows: group_rows)
  assert quest_view.reads_units(view: group, tables:)
    as "a type 10 objective that names a group reads the units of the picture"
  let credit =
    Credit(
      unit_id: 9,
      creature_id: Creature2Id(1),
      faction_id: Faction2Id(1),
      level: 1,
      place: place_support.live_character_place(),
      corpse_for_ms: 60_000,
    )
  // A kill taken while the unit is entering carries the units of the picture only when the view
  // it holds reads them.
  let kill_taken = fn(view) {
    let unit = seeing_a_creature(state: unit_take_support.entering())
    let unit =
      unit_state.State(
        ..unit,
        copies: copies.Copies(
          ..unit.copies,
          quests: copy.Quests(view:, held_buttons: set.new()),
        ),
      )
    let #(_, outs) =
      unit_take_support.take(
        state: unit,
        input: unit_input.Sent(
          address: unit.address,
          sent: exchange.SentByKill(credit:),
        ),
      )
    let assert [
      out.ToCharacter(character_message.Event(
        facts: unit_facts.Facts(units:, ..),
        ..,
      )),
    ] = outs
      as "a kill is told to the character even while the unit is entering"
    dict.size(units)
  }
  assert kill_taken(reading) == 1
    as "a view that reads units gives the picture's"
  assert kill_taken(none) == 0 as "a view that reads none gives none"
  assert kill_taken(group) == 1
    as "a view holding a type 10 group objective gives the picture's: the kill's index is read from it"
  // The unit starts from the view as loaded, and the login (the settle, the reset, the tutorial
  // grant) does not change whether the view reads units, for each row of the fixture below.
  list.each(
    [
      #("no quest", []),
      #("a quest that counts units", reading_rows),
      #("a quest that counts the units of a type 10 group", group_rows),
      #("a quest that counts none", [
        quest_support.accepted(quest_id: 1857, progress: [0]),
      ]),
    ],
    fn(row) {
      let #(reason, rows) = row
      let loaded_view = quest_support.view_of(rows:)
      let #(_, played, _) =
        world_entry_support.entry_at_played(
          tables:,
          character: world_entry_support.character(
            class: 4,
            faction: 166,
            level: 1,
          ),
          items: [],
          quests: rows,
          now: world_entry_support.now(),
        )
      assert quest_view.reads_units(view: loaded_view, tables:)
        == quest_view.reads_units(view: played.sent_quests.view, tables:)
        as reason
    },
  )
  // The start the join builds holds the loaded view, which the settle replaces at `Begin`.
  let #(joining, origin) = joining_with(rows: reading_rows)
  let assert Ok(start) =
    world_entry.start_at_join(state: joining, tables:, origin:)
  assert start.quests.view == reading
    as "the start holds the quests as loaded, before the login's settle"
}

// ---- the unit's own random stream ----

/// The first 32 bytes the unit of `stay` under the base seed `base` draws, when the map issues
/// it the address `number` of the run `incarnation`.
fn first_draws(
  base base: BitArray,
  stay stay: Int,
  incarnation incarnation: Int,
  number number: Int,
) -> BitArray {
  let #(start, placement) =
    world_entry_support.start_inputs(class_id: 4, level: 1)
  let assert Ok(unit) =
    unit_entry.start(
      start: UnitStart(..start, seed: base, stay:),
      placement: Placement(
        ..placement,
        incarnation:,
        address: map_support.address_in(incarnation:, number:),
      ),
      unit_settings: unit_take_support.the_unit_settings(),
    )
    as "the tables hold the level's rows"
  random.bytes(random: unit.random, count: 32).1
}

// Design 6.5: the unit's stream is the sub-seed of the base seed for the label of its stay, the
// connection's count of unit starts. The map's incarnation is a counter of the whole VM, so a
// label made of it gave a test that fixes its seeds other dice by what else had started first.
pub fn a_units_stream_label_comes_from_the_connections_own_count_not_the_vm_counter_test() -> Nil {
  use <- owned_test.run(20_000)
  let base = <<1, 2, 3, 4, 5, 6, 7, 8>>
  let by_the_design =
    random.bytes(
      random: random.new(
        seed: random.sub_seed(random: random.new(seed: base), label: <<
          3:size(64),
        >>),
      ),
      count: 32,
    ).1
  assert first_draws(base:, stay: 3, incarnation: 6, number: 1) == by_the_design
    as "the stream is the base seed's sub-seed for the stay"
  // The VM's counter and the map's number are the unit's address; each start is a whole
  // unit entry, so a few addresses stand for them all.
  list.each([#(42, 1), #(7_000_000, 9), #(1, 123)], fn(address) {
    let #(incarnation, number) = address
    assert first_draws(base:, stay: 3, incarnation:, number:) == by_the_design
      as "whatever the VM's counter and the map's number say, a stay draws the same"
  })
  assert first_draws(base:, stay: 3, incarnation: 6, number: 1)
    != first_draws(base:, stay: 4, incarnation: 6, number: 1)
    as "two stays of one connection draw other streams"
  assert bit_array.byte_size(by_the_design) == 32
}

pub fn two_connections_with_different_base_seeds_draw_different_streams_for_the_same_label_test() -> Nil {
  use <- owned_test.run(20_000)
  let draws = fn(base) {
    first_draws(base:, stay: 1, incarnation: 6, number: 1)
  }
  assert draws(<<1>>) != draws(<<2>>)
    as "the same label under two base seeds never repeats a stream"
  assert draws(<<1>>) == draws(<<1>>) as "and under one base seed it repeats it"
}

// ---- the move the character bounces ----

fn a_move(
  kind kind: character_message.MoveKind,
  told told: option.Option(String),
  health health: option.Option(Int),
) -> character_message.Move {
  character_message.Move(
    place: player_life_support.place(),
    health:,
    told:,
    kind:,
  )
}

pub fn a_departure_held_by_the_character_is_kept_whole_and_resent_unchanged_after_100_ms_test() -> Nil {
  use <- owned_test.run(20_000)
  let landing =
    a_move(kind: character_message.Landing, told: None, health: Some(736))
  let command =
    a_move(
      kind: character_message.Ordered,
      told: Some("moved to the Holocrypt"),
      health: Some(0),
    )
  let held = fn(state, move) {
    unit_take_support.take(
      state:,
      input: from_character(unit_message.DepartureHeld(
        from: unit_take_support.the_character(),
        move:,
      )),
    )
  }
  let fired = fn(state) {
    unit_take_support.take(
      state:,
      input: unit_input.TimerFired(timer: unit_input.DeparturesTimer),
    )
  }
  let sends = fn(state: unit_state.State, move) {
    out.ToCharacter(character_message.MapChange(from: state.address, move:))
  }
  let alive = unit_take_support.entered()
  let dead = unit_state.State(..alive, life: player_life_support.dead())
  // The unit keeps the move whole and starts its departures timer again after 100 ms.
  let #(kept, outs) = held(alive, landing)
  assert outs == [out.StartTimer(timer: departures.timer, after_ms: 100)]
    as "a bounced move waits 100 ms (`departures.retry_ms`)"
  assert kept.held_move == Some(landing)
  let #(sent, outs) = fired(kept)
  assert outs == [sends(alive, landing)]
    as "a departure of a player still alive is sent again unchanged"
  assert sent.held_move == None
  // The health a landing carries is the one at the resend, as `departures.leaving` reads it when
  // it first fires; an administrative move keeps the saved health it was made with.
  let later =
    unit_state.State(
      ..kept,
      life: unit_take_support.life_entering(saved: Some(500)),
    )
  let #(_, outs) = fired(later)
  assert outs
    == [
      sends(
        alive,
        character_message.Move(
          ..landing,
          health: Some(player_life.saved_health(life: later.life)),
        ),
      ),
    ]
    as "a landing bounced at 736 is sent again with the health the player has when it is sent"
  assert player_life.saved_health(life: later.life) == 500
    as "the player's health changed between the bounce and the resend"
  // A departure of a player dead by then is dropped, as `departures.leaving` drops it.
  let #(_, outs) =
    fired(unit_state.State(..kept, life: player_life_support.dead()))
  assert outs == [] as "a departure of a player dead by then is dropped"
  // An administrative move keeps its system line and its saved health, the player dead or alive.
  let #(kept, _) = held(dead, command)
  let #(_, outs) = fired(kept)
  assert outs == [sends(dead, command)]
    as "a move of the Holocrypt or a command is sent as it was, with its line and health, the player dead"
  let #(kept, _) = held(alive, command)
  let #(_, outs) = fired(kept)
  assert outs == [sends(alive, command)] as "and the player alive"
  // A second move held while one is held replaces it.
  let #(kept, _) = held(alive, landing)
  let #(kept, _) = held(kept, command)
  assert kept.held_move == Some(command)
  let #(_, outs) = fired(kept)
  assert outs == [sends(alive, command)] as "the second is the one sent"
  // A unit that ended keeps nothing and starts no timer.
  let #(ended, _) = unit_take_support.take(state: alive, input: unit_input.Left)
  let #(after, outs) = held(ended, landing)
  assert after.held_move == None as "an ended unit drops the move"
  assert list.all(outs, fn(each) {
    case each {
      out.StartTimer(..) -> False
      out.Write(..)
      | out.TellMap(..)
      | out.TellMove(..)
      | out.CancelTimer(..)
      | out.Log(..)
      | out.ToCharacter(..)
      | out.End(..) -> True
    }
  })
    as "and starts no timer"
}

// ---- the end of a unit ----

/// A hurt unit, whose cleanup has a regeneration timer to cancel, begun.
fn hurt_unit() -> unit_state.State {
  unit_state.State(
    ..unit_take_support.entered(),
    life: unit_take_support.life_entering(saved: Some(700)),
  )
}

/// What the unit's cleanup does, as the leaf the host ran for a `Leave` gives it.
fn cleanup_of(unit unit: unit_state.State) -> List(Out) {
  connection_leave.left(
    entered: unit,
    unit_settings: unit_take_support.the_unit_settings(),
    now: world_entry_support.now(),
  ).1
}

fn is_terminal(out out: Out) -> Bool {
  case out {
    out.ToCharacter(message) -> last_message.from_unit(message:) != Error(Nil)
    out.Write(..)
    | out.TellMap(..)
    | out.TellMove(..)
    | out.StartTimer(..)
    | out.CancelTimer(..)
    | out.Log(..)
    | out.End(..) -> False
  }
}

fn without_terminal(outs outs: List(Out)) -> List(Out) {
  list.filter(outs, fn(out) { !is_terminal(out) })
}

pub fn a_leave_after_a_left_or_a_left_after_a_leave_runs_the_cleanup_once_test() -> Nil {
  use <- owned_test.run(20_000)
  let unit = hurt_unit()
  let cleanup = cleanup_of(unit:)
  assert cleanup != []
    as "the hurt unit has a timer to cancel, so the cleanup is seen"
  let leave =
    from_character(unit_message.Leave(from: unit_take_support.the_character()))
  let left = unit_input.Left
  let report_now =
    from_character(unit_message.ReportNow(
      from: unit_take_support.the_character(),
      request: 3,
    ))
  // `Leave` first, then the map's `Left`.
  let #(left_behind, leave_outs) =
    unit_take_support.take(state: unit, input: leave)
  assert leave_outs == cleanup as "a Leave runs the cleanup"
  assert list.count(leave_outs, is_terminal) == 0
    as "and sends no terminal message: the unit lives until the map's Left"
  // A report asked between `Leave` and `Left` is answered: the unit is alive.
  let #(_, answered) =
    unit_take_support.take(state: left_behind, input: report_now)
  let assert [out.ToCharacter(character_message.Reported(request: 3, ..))] =
    answered
    as "a ReportNow between Leave and Left is answered"
  let #(ended, left_outs) =
    unit_take_support.take(state: left_behind, input: left)
  assert without_terminal(left_outs) == []
    as "the Left after a Leave runs no cleanup again"
  assert list.count(left_outs, is_terminal) == 1
  assert ended.stage == stage.Stopped
  // `Left` first, then the `Leave` that was queued behind it.
  let #(stopped, left_first) = unit_take_support.take(state: unit, input: left)
  assert without_terminal(left_first) == cleanup
    as "a Left that overtakes the Leave runs the cleanup the Leave would have run"
  assert list.count(left_first, is_terminal) == 1
  assert list.last(left_first) |> result_is_terminal
    as "and the terminal message is last"
  let #(after_leave, late_leave) =
    unit_take_support.take(state: stopped, input: leave)
  assert after_leave == stopped
  assert without_debug(late_leave) == []
    as "the queued Leave finds the unit ended: nothing is run again, no message is sent"
  // A `ReportNow` after the unit's end gets no answer, by contract: the process has stopped and
  // its last message carried the final report.
  let #(_, after_end) =
    unit_take_support.take(state: stopped, input: report_now)
  assert list.all(after_end, fn(each) { !is_report(each) })
    as "a ReportNow after the end gets no answer"
  // `Left` twice.
  let #(_, again) = unit_take_support.take(state: stopped, input: left)
  assert list.count(again, is_terminal) == 0
    as "a second Left sends no second terminal message"
  // In `Entering` the cleanup has nothing to undo and the end is silent.
  let #(_, entering_outs) =
    unit_take_support.take(state: unit_take_support.entering(), input: left)
  assert list.count(entering_outs, is_terminal) == 0
    as "an entering unit's Left is silent: the entry report stands"
  // The cleanup's outs are equal in both orders.
  assert without_terminal(left_first) == leave_outs
}

fn result_is_terminal(last last: Result(Out, Nil)) -> Bool {
  case last {
    Ok(out) -> is_terminal(out:)
    Error(Nil) -> False
  }
}

fn without_debug(outs outs: List(Out)) -> List(Out) {
  list.filter(outs, fn(each) {
    case each {
      out.Log(level: LogDebug, ..) -> False
      out.Log(..)
      | out.Write(..)
      | out.TellMap(..)
      | out.TellMove(..)
      | out.StartTimer(..)
      | out.CancelTimer(..)
      | out.ToCharacter(..)
      | out.End(..) -> True
    }
  })
}

fn is_report(out out: Out) -> Bool {
  case out {
    out.ToCharacter(character_message.Reported(..)) -> True
    out.ToCharacter(..)
    | out.Write(..)
    | out.TellMap(..)
    | out.TellMove(..)
    | out.StartTimer(..)
    | out.CancelTimer(..)
    | out.Log(..)
    | out.End(..) -> False
  }
}

pub fn a_unit_that_ends_gives_exactly_one_terminal_message_last_and_none_before_it_has_begun_test() -> Nil {
  use <- owned_test.run(20_000)
  let ends = [
    #("Left", unit_input.Left),
    #("MapEnded", unit_input.MapEnded),
    #("CharacterEnded", unit_input.CharacterEnded),
  ]
  list.each(ends, fn(row) {
    let #(name, input) = row
    let unit = hurt_unit()
    let #(stopped, outs) = unit_take_support.take(state: unit, input:)
    assert list.count(outs, is_terminal) == 1 as name
    assert result_is_terminal(list.last(outs)) as name
    // The report is the unit's next, taken after the cleanup.
    let expected =
      Report(
        revision: unit.report_seq + 1,
        place: movement.place(state: unit.movement),
        health: Some(player_life.saved_health(life: unit.life)),
      )
    let assert Ok(out.ToCharacter(last)) = list.last(outs) as name
    let #(from, report) = case last {
      character_message.MapEnded(from:, report:)
      | character_message.MapLost(from:, report:, ..) -> #(from, Some(report))
      character_message.UnitEnded(from:, report:, ..) -> #(from, report)
      character_message.UnitFailed(..)
      | character_message.Fired(..)
      | character_message.Faced(..)
      | character_message.UnitLost(..)
      | character_message.Start(..)
      | character_message.Stop(..)
      | character_message.Pause
      | character_message.Resume
      | character_message.Forwarded(..)
      | character_message.GridFinish(..)
      | character_message.Event(..)
      | character_message.Expiring(..)
      | character_message.ItemsGiven(..)
      | character_message.CurrencySet(..)
      | character_message.AccountCurrencySet(..)
      | character_message.AccountItemGiven(..)
      | character_message.Settle
      | character_message.DailyLoginEntered
      | character_message.DailyLoginRequested
      | character_message.RewardTrackClaimRequested(..)
      | character_message.ChallengeChosen(..)
      | character_message.GenericUnlockRequested(..)
      | character_message.ItemSalvageRequested(..)
      | character_message.PathExperienceAdd(..)
      | character_message.TitleGranted(..)
      | character_message.TitleRevoked(..)
      | character_message.HeldChanged(..)
      | character_message.QuestDone(..)
      | character_message.Spend(..)
      | character_message.Learn(..)
      | character_message.Bind(..)
      | character_message.Recall(..)
      | character_message.LeavePlot(..)
      | character_message.RapidTransport(..)
      | character_message.Craft(..)
      | character_message.Credited(..)
      | character_message.Timer(..)
      | character_message.Completing(..)
      | character_message.Drawn(..)
      | character_message.Answered(..)
      | character_message.Reported(..)
      | character_message.ReportLate(..)
      | character_message.Camped(..)
      | character_message.MapChange(..)
      | character_message.Save(..)
      | character_message.SaveRetry
      | character_message.Applied(..)
      | character_message.Chatted(..)
      | character_message.Told(..)
      | character_message.FriendTold(..)
      | character_message.Informed(..)
      | character_message.Friended(..)
      | character_message.MailEntered(..)
      | character_message.GroupEntered(..)
      | character_message.GroupAsked(..)
      | character_message.GroupTold(..)
      | character_message.GroupDelivered(..)
      | character_message.GuildEntered(..)
      | character_message.GuildAsked(..)
      | character_message.GuildDelivered(..)
      | character_message.GuildTold(..)
      | character_message.GuildInviteAnswered(..)
      | character_message.TradeDelivered(..)
      | character_message.ReportAsked(..)
      | character_message.KeysAsked(..)
      | character_message.RotationAsked(..)
      | character_message.RollRequested(..)
      | character_message.Emoted(..)
      | character_message.FlightPurchased(..)
      | character_message.TitleShowRequested(..)
      | character_message.Presence(..)
      | character_message.WhoEntered
      | character_message.WhoAsked(..)
      | character_message.WhoFound(..) -> panic as "the last out is an end"
    }
    assert from == unit.address as name
    assert report == Some(expected) as name
    // Every other end that follows gives none.
    list.each(list.map(ends, fn(each) { each.1 }), fn(next) {
      let #(_, later) = unit_take_support.take(state: stopped, input: next)
      assert list.count(later, is_terminal) == 0
        as "no second terminal message, whichever end follows"
    })
    // An unit that has not begun sends none.
    let #(_, silent) =
      unit_take_support.take(state: unit_take_support.entering(), input:)
    assert list.count(silent, is_terminal) == 0 as name
  })
  // A refused camp finish ends the connection: the writes before it, then `UnitFailed` last,
  // with no report; a copy the unit cannot take carries the notice.
  let failures = [
    #(
      "an invalid camp",
      from_character_intent(
        intent_unit.Camping(camp: intent_unit.CampOver(finished: CampFinished)),
      ),
      None,
    ),
    #(
      "a copy the unit cannot take",
      from_character(
        unit_message.Copy(
          from: unit_take_support.the_character(),
          revision: unit_take_support.entered().copies.revisions.level + 1,
          change: copy.LevelChanged(
            level: 100_000,
            gear: unit_take_support.entered().copies.gear,
            gear_revision: unit_take_support.entered().copies.revisions.gear + 1,
            after_stat: [],
          ),
          before: [],
        ),
      ),
      Some(LostUserServer),
    ),
  ]
  list.each(failures, fn(row) {
    let #(name, input, notice) = row
    let #(stopped, outs) =
      unit_take_support.take(state: unit_take_support.entered(), input:)
    let assert Ok(out.ToCharacter(character_message.UnitFailed(
      from:,
      notice: told,
      ..,
    ))) = list.last(outs)
      as name
    assert from == unit_take_support.entered().address as name
    assert told == notice as name
    assert list.count(outs, is_terminal) == 1 as name
    assert stopped.stage == stage.Stopped as name
    let #(_, later) =
      unit_take_support.take(state: stopped, input: unit_input.Left)
    assert list.count(later, is_terminal) == 0 as name
    // Before it has begun the unit sends no terminal message: its failure is logged.
    let #(_, silent) =
      unit_take_support.take(state: unit_take_support.entering(), input:)
    assert list.count(silent, is_terminal) == 0 as name
  })
}

fn from_character_intent(
  intent intent: intent_unit.Intent,
) -> unit_input.Input {
  unit_input.Intended(intent:)
}

pub fn the_units_terminal_message_gives_the_counters_the_next_stay_goes_on_from_test() -> Nil {
  use <- owned_test.run(20_000)
  let at = player_life_support.place()
  // A camp leaves the unit standing, a map change leaves it moving; `Leave` then the map's
  // `Left` is the end of both.
  let rows = [
    #("after a camp", False, 7, 3, [4]),
    #("after a map change", True, 12, 9, [4, 5]),
  ]
  list.each(rows, fn(row) {
    let #(reason, moving, move_seq, report_seq, logged) = row
    let unit =
      unit_state.State(
        ..unit_take_support.entered(),
        move_seq:,
        report_seq:,
        unrelayed_logged: set.from_list(logged),
        movement: movement.entered_moving(place: at, moving:),
      )
    let #(left_behind, _) =
      unit_take_support.take(
        state: unit,
        input: from_character(
          unit_message.Leave(from: unit_take_support.the_character()),
        ),
      )
    let #(_, outs) =
      unit_take_support.take(state: left_behind, input: unit_input.Left)
    let assert Ok(out.ToCharacter(character_message.UnitEnded(carried:, ..))) =
      list.last(outs)
      as reason
    assert carried.move_seq == move_seq as reason
    assert carried.report_seq == report_seq + 1
      as "the final report the message carries counts: the next unit numbers above it"
    assert carried.unrelayed_logged == set.from_list(logged) as reason
    assert carried.moving == moving as reason
  })
}

// ---- the steps the character's messages start in the unit ----

pub fn a_begin_starts_the_standing_spells_in_its_own_step_after_the_burst_test() -> Nil {
  use <- owned_test.run(20_000)
  // The burst, then the standing spells the cast rule starts on the begun unit
  // (`cast.standing_changed`), in one step: the host adds none after it. The Engineer's
  // passive (Spell4 45000, `Class.spell4IdInnateAbilityPassive00`) is a standing spell every
  // entry starts.
  let unit_settings = unit_take_support.the_unit_settings()
  let now = world_entry_support.now()
  let #(unit_start, placement) =
    world_entry_support.start_inputs(class_id: 2, level: 1)
  let assert Ok(entering) =
    unit_entry.start(
      start: UnitStart(..unit_start, arrival: start.ArrivesFromPlay),
      placement:,
      unit_settings:,
    )
    as "the tables hold the level's rows"
  let #(begun, burst) =
    unit_entry.begin(
      state: entering,
      from: entering.character,
      block: [],
      unit_settings:,
      now:,
    )
  let #(standing_started, standing) =
    connection_casting.standing_changed(entered: begun, unit_settings:, now:)
  assert standing != []
    as "an Engineer has a standing spell to start at its begin"
  let #(arrived, sprinting) =
    sprint_step.took(
      entered: standing_started,
      unit_settings:,
      now:,
      input: sprint_rule.Arrived(in_combat: False),
    )
  assert sprinting != []
    as "and the arrival out of combat at the Sprint setting starts the sprint"
  let begin =
    from_character(unit_message.Begin(
      from: entering.character,
      block: [],
      quests: entering.copies.quests,
    ))
  let #(after, outs) = unit_take_support.take(state: entering, input: begin)
  assert outs == list.flatten([burst, standing, sprinting])
    as "the standing spells and the sprint follow the burst in the step of the Begin"
  assert after == arrived as "and the unit holds the cast state they made"
  // A Begin the unit drops starts nothing.
  let #(again, outs) = unit_take_support.take(state: after, input: begin)
  assert again == after as "a second Begin changes nothing"
  assert list.all(outs, fn(each) {
    case each {
      out.Log(..) -> True
      out.Write(..)
      | out.TellMap(..)
      | out.TellMove(..)
      | out.StartTimer(..)
      | out.CancelTimer(..)
      | out.ToCharacter(..)
      | out.End(..) -> False
    }
  })
    as "and starts no standing spell again"
}

pub fn a_placement_the_character_asks_stops_the_cast_and_places_the_unit_test() -> Nil {
  use <- owned_test.run(20_000)
  // The cast the player has stopped as the client's 0x83c stops it
  // (`casting.stopped_by_placement`), then the placement's frames and tells
  // (`projector.placed_at`): one step of the unit, where a development command's `!go` placed
  // the player from the host.
  let unit_settings = unit_take_support.the_unit_settings()
  let now = world_entry_support.now()
  let unit = unit_take_support.entered()
  let place = player_life_support.place()
  let #(stopped, stop_outs) =
    connection_casting.stopped_by_placement(entered: unit, unit_settings:, now:)
  let #(placed, place_outs) =
    projector_step.placed_at(entered: stopped, unit_settings:, now:, place:)
  assert place_outs != [] as "a placement writes its frames"
  let #(after, outs) =
    unit_take_support.take(
      state: unit,
      input: from_character(unit_message.Place(
        from: unit_take_support.the_character(),
        place:,
      )),
    )
  assert outs == list.append(stop_outs, place_outs)
    as "the cast stops, then the unit is placed"
  assert after == placed
  assert after.move_seq == unit.move_seq + 1
    as "the placement is a move the client echoes"
  // A placement from another character is dropped, and an ended unit takes none.
  let other = CharacterAddress(play: 99_999)
  let #(unchanged, outs) =
    unit_take_support.take(
      state: unit,
      input: from_character(unit_message.Place(from: other, place:)),
    )
  assert unchanged == unit
    as "a character the unit is not attached to places nothing"
  assert list.all(outs, fn(each) {
    case each {
      out.Log(level: LogDebug, ..) -> True
      out.Log(..)
      | out.Write(..)
      | out.TellMap(..)
      | out.TellMove(..)
      | out.StartTimer(..)
      | out.CancelTimer(..)
      | out.ToCharacter(..)
      | out.End(..) -> False
    }
  })
  let #(ended, _) = unit_take_support.take(state: unit, input: unit_input.Left)
  let #(after, outs) =
    unit_take_support.take(
      state: ended,
      input: from_character(unit_message.Place(
        from: unit_take_support.the_character(),
        place:,
      )),
    )
  assert after == ended as "an ended unit is not placed"
  assert !list.any(outs, fn(each) {
    case each {
      out.Write(..) -> True
      out.TellMap(..)
      | out.TellMove(..)
      | out.StartTimer(..)
      | out.CancelTimer(..)
      | out.Log(..)
      | out.ToCharacter(..)
      | out.End(..) -> False
    }
  })
}

pub fn a_units_last_message_is_decided_by_one_function_for_the_host_the_link_and_the_tests_test() -> Nil {
  use <- owned_test.run(20_000)
  let unit = unit_take_support.entered().address
  let report =
    Report(revision: 1, place: player_life_support.place(), health: Some(1))
  let carried = unit_state.carried(entered: unit_take_support.entered())
  let rows = [
    #(
      "the unit ended",
      character_message.UnitEnded(from: unit, carried:, report: Some(report)),
      True,
    ),
    #("its map ended", character_message.MapEnded(from: unit, report:), True),
    #(
      "it failed",
      character_message.UnitFailed(
        from: unit,
        text: "a fault",
        notice: None,
        report:,
      ),
      True,
    ),
    #("the host lost it", character_message.UnitLost(from: unit), True),
    #(
      "a report it answered",
      character_message.Reported(from: unit, request: 1, report:),
      False,
    ),
    #(
      "its camp, which the unit goes on from",
      character_message.Camped(from: unit, report:),
      False,
    ),
    #(
      "a copy it applied",
      character_message.Applied(from: unit, kind: copy.BarsKind, revision: 2),
      False,
    ),
    #(
      "a save the connection asked",
      character_message.Save(then: after_save.Camped),
      False,
    ),
  ]
  list.each(rows, fn(row) {
    let #(reason, message, last) = row
    assert last_message.from_unit(message:)
      == case last {
        True -> Ok(unit)
        False -> Error(Nil)
      }
      as reason
  })
}

// ---- support for the start and quest rows ----

/// The join of a play that the store answered with these quest rows, and the counters and base
/// seed its unit starts with.
fn joining_with(
  rows rows: List(store.QuestRow),
) -> #(world_entry.State, world_entry.Origin) {
  let character =
    world_entry_support.character(class: 4, faction: 166, level: 1)
  let #(_, loaded) =
    world_entry_support.loaded_holding(
      tables: character_tables.shared(),
      character:,
      items: world_entry_support.novice_items(character:),
      saved_experience: None,
      quests: rows,
    )
  let assert world_entry.Join(state:, ..) = loaded
    as "the store holds the character, its place and its level's row"
  #(
    state,
    world_entry.Origin(
      play: 1,
      move_seq: 0,
      report_seq: 0,
      unrelayed_logged: set.new(),
      sprint_setting: sprint_rule.sprint_setting,
      charges: ability_charges.new(),
      seed: <<1, 2, 3>>,
      stay: 1,
      ordinal: 1,
      stamp: world_entry_support.now(),
    ),
  )
}
