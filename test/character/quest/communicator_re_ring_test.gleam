//// The communicator calls the server rings again after a level rise and after a quest state
//// message (`genesis_prime/character/character_rule`). Expected values come from these places.
//// - The client rings every row without flags bit 1 itself, from its own lists of triggers
////   (zone, level, reputation, quest state) and not from the server (`0x14043aff0` for the
////   zone scan at the world load, `0x14043b4e0` for the level, `0x1405fb670` for the quest
////   state lists); it takes a row from 0x757 only with flags bit 1 (`0x14043b7b0`).
//// - A call the client drops is dropped, not queued, so a call sent before the client reads it
////   again is lost: the server sends the due calls again after the frames that change what the
////   client's own triggers would show (the level frame 0x938 and its points, the quest state
////   frame 0x35C), and only once the client reported its zone (0xF2 is sent after its world-load
////   scan, `0x1403e8000`).
//// - The rows are the committed fixture's: row 2083 (quest 4536, zone 459 under 13) rings in
////   zone 459, row 2291 (quest 8857) in zone 455. Quest 5895 is the fixture's kill quest; no
////   row delivers it.
//// - Marked guess: one set of calls follows the last 0x35C frame a step writes, not one set
////   after each, because the client's own trigger list runs once for the frames it has read.

import character/quest/dorian_support
import genesis_prime/character/character.{type State}
import genesis_prime/character/character_ask
import genesis_prime/character/character_out.{type Out, ToUnit}
import genesis_prime/character/character_rule
import genesis_prime/character/character_settings.{type Rules}
import genesis_prime/character/experience.{
  Credited, GainSent, LevelRose, Progress,
}
import genesis_prime/character/intent/character as intent_character
import genesis_prime/character/message as character_message
import genesis_prime/character/quest/communicator_call
import genesis_prime/character/quest/quest_log
import genesis_prime/data/message/communicator_message
import genesis_prime/data/message/quest_state
import genesis_prime/platform/address/unit_address.{type UnitAddress}
import genesis_prime/platform/socket/frame.{type Frame}
import genesis_prime/platform/store/store.{type QuestRow}
import genesis_prime/shared/player/top_zone
import genesis_prime/shared/unit/copy.{LevelChanged}
import genesis_prime/unit/message as unit_message
import gleam/list
import support/character_intent_support
import support/character_rule_driver_support.{type Player, Player} as driver
import support/character_tables
import support/facts_support
import support/message_support
import support/quest_request_support
import support/quest_support
import tools/owned_test
import unit/cast/cast_support

const the_call = 2083

const the_other_call = 2291

/// The explorer quest (Quest2 4645, giver 17035, behind path 3 and quest 4639), as the path
/// tests take it: a quest a level 20 explorer accepts.
const explorer_quest = 4645

const explorer_giver = 17_035

/// The body of row `row_id` as 0x757 carries it: the row in 15 bits, the check bit 1.
fn ring_of(row_id row_id: Int) -> BitArray {
  message_support.packed([#(15, row_id), #(1, 1)])
}

/// The bodies of the 0x757 frames among these, in order.
fn rung(frames frames: List(Frame)) -> List(BitArray) {
  list.filter_map(frames, fn(sent) {
    case sent.message_id == communicator_message.message_id {
      True -> Ok(sent.body)
      False -> Error(Nil)
    }
  })
}

/// The ids of the rows the server rings for an empty log in this zone.
fn due_in(zone zone: Int) -> List(Int) {
  communicator_call.calls_in_zone(
    tables: character_tables.shared(),
    log: quest_support.log_of(rows: []),
    world_zone_id: zone,
  )
}

/// The player's state after the client reported this zone, in the way `report` says.
fn reported_in(
  player player: Player,
  rules rules: Rules,
  report report: fn(Int, UnitAddress) -> character_message.Message,
  zone zone: Int,
) -> State {
  driver.steps(state: player.character, rules:, messages: [
    report(zone, player.unit.address),
  ]).0
}

/// The character's step on a credit that raises the level to `level`: the state and its outs.
fn rising(
  state state: State,
  rules rules: Rules,
  level level: Int,
) -> #(State, List(Out)) {
  driver.steps(state:, rules:, messages: [
    character_message.Credited(
      credited: Credited(
        progress: Progress(experience: 3000, level:, rest_experience: 0),
        effects: [
          GainSent(gain: 5, rest: 0, kind: 2, unit_id: 7),
          LevelRose(level:),
        ],
      ),
    ),
  ])
}

/// The character's frames of a level rise to `level` and what the unit writes after its 0x938.
fn rise_to(
  state state: State,
  rules rules: Rules,
  level level: Int,
) -> #(State, List(Frame), List(Frame)) {
  let #(after, outs) = rising(state:, rules:, level:)
  let assert [
    ToUnit(unit_message.Copy(change: LevelChanged(after_stat:, ..), before:, ..)),
  ] = outs
    as "a level rise is one copy of the level"
  #(after, before, after_stat)
}

/// The state after a level rise to `level` once the unit applied it, and what the unit writes
/// after its 0x938.
fn rise_applied(
  state state: State,
  rules rules: Rules,
  level level: Int,
) -> #(State, List(Frame)) {
  let #(after, outs) = rising(state:, rules:, level:)
  let assert [
    ToUnit(unit_message.Copy(change: LevelChanged(after_stat:, ..), ..)),
  ] = outs
    as "a level rise is one copy of the level"
  #(driver.applied_each(state: after, rules:, outs:).0, after_stat)
}

/// The frames a step writes to the link once the unit applied what it was sent: the frames of
/// the step, then those the settled intents add.
fn written_after_applied(
  state state: State,
  rules rules: Rules,
  outs outs: List(Out),
) -> List(Frame) {
  let #(_, released) = driver.applied_each(state:, rules:, outs:)
  list.append(driver.link_frames(outs:), driver.settled_frames(outs: released))
}

pub fn a_level_rise_sends_the_due_calls_after_the_level_frame_test() -> Nil {
  use <- owned_test.run(10_000)
  // The rise from 3 to 4 gives a Medic Fissure: 0x1ac before the unit's 0x938, then the ability
  // and its book entry after it; the due calls of the reported zone follow those, at the end of
  // what the unit writes after the level.
  let #(player, rules) = driver.a_medic_at(level: 3)
  let in_459 =
    reported_in(player:, rules:, report: driver.a_zone_changed, zone: 459)
  let #(risen, before, after_stat) = rise_to(state: in_459, rules:, level: 4)
  assert risen.loaded.level == 4 as "the level is the character's"
  assert cast_support.ids(frames: before) == [0x01AC]
    as "the gain frame stays before the level"
  let ids = cast_support.ids(frames: after_stat)
  assert list.take(ids, 2) == [0x0111, 0x01A0]
    as "the points and the ability frames come first after the level"
  let due = due_in(zone: 459)
  assert list.contains(due, the_call) as "row 2083 is due in zone 459"
  assert list.drop(ids, 2)
    == list.repeat(communicator_message.message_id, list.length(due))
    as "one 0x757 for each due row follows them"
  assert rung(frames: after_stat)
    == list.map(due, fn(row_id) { ring_of(row_id:) })
    as "each in row id order with the check bit set"
}

pub fn a_quest_state_change_sends_the_due_calls_after_its_frame_test() -> Nil {
  use <- owned_test.run(60_000)
  // Each change of a quest's state is answered with 0x35C; the due calls follow it, as the
  // client reads the state before its own quest trigger list runs. Quest 5895 is the quest
  // that changes: no row delivers it, so row 2083 (quest 4536) is the one that rings.
  let scenes: List(#(String, fn() -> List(Frame))) = [
    #("an accept", fn() {
      let #(player, rules) =
        driver.a_player_in(
          tables: character_tables.shared(),
          level: 20,
          quests: [quest_support.completed(quest_id: 4639, at: 1)],
        )
      let explorer = character.State(..player.character, unlocked_paths: 0b1100)
      let state =
        reported_in(
          player: Player(..player, character: explorer),
          rules:,
          report: driver.a_zone_changed,
          zone: 459,
        )
      let #(after, outs) =
        quest_request_support.accepted_from(
          state:,
          rules:,
          quest_id: explorer_quest,
          creature_id: explorer_giver,
        )
      written_after_applied(state: after, rules:, outs:)
    }),
    #("a turn-in", fn() {
      let #(player, rules, facts) =
        dorian_support.a_player_at_dorian(tables: character_tables.shared())
      let state =
        reported_in(player:, rules:, report: driver.a_zone_changed, zone: 459)
      let #(asked, outs) =
        dorian_support.turn_in_asked(
          entered: Player(..player, character: state),
          rules:,
          facts:,
        )
      let assert [
        character_out.Ask(kind: character_ask.TurningIn(turn_in:, ..), ..),
      ] = outs
        as "the turn-in asks the store once"
      dorian_support.after(
        state: asked,
        rules:,
        message: dorian_support.saved(turn_in:),
      ).1
    }),
    #("an abandon", fn() {
      forwarded_in(
        zone: 459,
        rows: [quest_support.accepted(quest_id: 5895, progress: [0, 0])],
        intent: character_intent_support.quest_abandon_of(quest_id: 5895),
      )
    }),
    #("an ignore", fn() {
      forwarded_in(
        zone: 459,
        rows: [quest_support.known(quest_id: 5895, state: 5)],
        intent: character_intent_support.quest_ignore_of(
          quest_id: 5895,
          ignored: 1,
        ),
      )
    }),
    #("a withdrawal of the ignore", fn() {
      forwarded_in(
        zone: 459,
        rows: [quest_support.known(quest_id: 5895, state: 7)],
        intent: character_intent_support.quest_ignore_of(
          quest_id: 5895,
          ignored: 0,
        ),
      )
    }),
  ]
  list.each(scenes, fn(scene) {
    let frames = scene.1()
    let ids = cast_support.ids(frames:)
    let assert Ok(last_state) =
      list.last(
        list.index_map(ids, fn(id, at) { #(id, at) })
        |> list.filter(fn(entry) { entry.0 == quest_state.message_id }),
      )
      as { scene.0 <> ": the step writes a quest state frame" }
    let after = list.drop(frames, last_state.1 + 1)
    assert rung(frames: after) == list.map(due_in(zone: 459), ring_of)
      as {
        scene.0 <> ": the due calls of zone 459 follow its quest state frame"
      }
    assert list.length(after) == list.length(due_in(zone: 459))
      as { scene.0 <> ": and nothing else follows it" }
    assert list.count(ids, fn(id) { id == communicator_message.message_id })
      == list.length(due_in(zone: 459))
      as { scene.0 <> ": one set of calls for the step" }
  })
}

/// A level 3 player with these quest rows who reported this zone (0: none), after the client's
/// intent was forwarded and the unit applied what it was sent: the frames the step writes.
fn forwarded_in(
  zone zone: Int,
  rows rows: List(QuestRow),
  intent intent: intent_character.Intent,
) -> List(Frame) {
  let #(player, rules) = driver.a_player_with(quests: rows)
  let state = case zone {
    0 -> player.character
    _ -> reported_in(player:, rules:, report: driver.a_zone_changed, zone:)
  }
  let #(after, outs) =
    driver.steps(state:, rules:, messages: [
      character_message.Forwarded(seq: 1, intent:, facts: facts_support.none()),
    ])
  written_after_applied(state: after, rules:, outs:)
}

pub fn a_quest_with_a_logged_state_is_not_called_again_test() -> Nil {
  use <- owned_test.run(10_000)
  // Quest 4536 is Mentioned in the log (state 5) or Ignored (7): the call that delivers it is
  // not sent again, so a rise rings the other calls of the zone only.
  let #(free, free_rules) = driver.a_medic_at(level: 3)
  let free_in_459 =
    reported_in(
      player: free,
      rules: free_rules,
      report: driver.a_terrain_ready,
      zone: 459,
    )
  let #(_, _, control) =
    rise_to(state: free_in_459, rules: free_rules, level: 4)
  assert list.contains(rung(frames: control), ring_of(row_id: the_call))
    as "a player who holds no state of the quest is called after the same rise"
  list.each([5, 7], fn(held) {
    let #(player, rules) =
      driver.a_player_with(quests: [
        quest_support.known(quest_id: 4536, state: held),
      ])
    assert quest_log.stored_state(log: player.character.quests, quest_id: 4536)
      == held
      as "the log holds the state"
    let in_459 =
      reported_in(player:, rules:, report: driver.a_terrain_ready, zone: 459)
    let #(_, _, after_stat) = rise_to(state: in_459, rules:, level: 4)
    assert !list.contains(rung(frames: after_stat), ring_of(row_id: the_call))
      as "a quest the log holds a state of is not called again after a rise"
    let due =
      communicator_call.calls_due(
        tables: rules.tables,
        log: in_459.quests,
        zone_chain: top_zone.chain_or_zone(
          tables: rules.tables,
          world_zone_id: 459,
        ),
      )
    assert rung(frames: after_stat)
      == list.map(due, fn(row_id) { ring_of(row_id:) })
      as "the calls sent are the due ones of the log"
  })
}

pub fn no_call_is_sent_for_a_zone_chain_without_rows_test() -> Nil {
  use <- owned_test.run(10_000)
  // Zone 999999 is no zone of the tables and no row rings in it: a rise writes the ability
  // frames alone, as it does before any report of a zone.
  let #(player, rules) = driver.a_medic_at(level: 3)
  assert due_in(zone: 999_999) == [] as "no row rings in the zone"
  let state =
    reported_in(player:, rules:, report: driver.a_zone_changed, zone: 999_999)
  assert state.reported_zone == 999_999 as "the zone is the reported one"
  let #(_, _, after_stat) = rise_to(state:, rules:, level: 4)
  assert cast_support.ids(frames: after_stat) == [0x0111, 0x01A0]
    as "no call follows the level"
}

pub fn the_last_reported_zone_is_kept_and_used_by_the_re_ring_test() -> Nil {
  use <- owned_test.run(60_000)
  // Both reports keep their zone; a later report of another zone replaces it, and the rise
  // after it rings the calls of that zone's chain: row 2291 for zone 455, not row 2083.
  assert list.contains(due_in(zone: 455), the_other_call)
    as "row 2291 is due in zone 455"
  assert !list.contains(due_in(zone: 455), the_call)
    as "row 2083 is not due in zone 455"
  list.each(
    [#("0x63a", driver.a_zone_changed), #("0xf2", driver.a_terrain_ready)],
    fn(report) {
      let #(player, rules) = driver.a_medic_at(level: 3)
      let first = reported_in(player:, rules:, report: report.1, zone: 459)
      assert first.reported_zone == 459
        as { report.0 <> ": the report is kept" }
      let #(_, _, after_stat) = rise_to(state: first, rules:, level: 4)
      assert list.contains(rung(frames: after_stat), ring_of(row_id: the_call))
        as { report.0 <> ": the rise rings the calls of the kept zone" }
      let second =
        driver.steps(state: first, rules:, messages: [
          report.1(455, player.unit.address),
        ]).0
      assert second.reported_zone == 455
        as { report.0 <> ": a later report replaces the zone" }
      let #(_, _, after_stat) = rise_to(state: second, rules:, level: 4)
      let rows = rung(frames: after_stat)
      assert list.contains(rows, ring_of(row_id: the_other_call))
        as { report.0 <> ": the rise rings the calls of the later zone" }
      assert !list.contains(rows, ring_of(row_id: the_call))
        as { report.0 <> ": and none of the first zone's" }
    },
  )
}

pub fn no_re_ring_is_sent_before_the_first_zone_report_test() -> Nil {
  use <- owned_test.run(60_000)
  // The gate's side-list test reads the scan-done word 0x140c7cd64 (0x14043d650), which only the
  // world-load scan sets, just before the client sends 0xf2 (0x1403e8000): nothing is rung again
  // until a report, and a new stay (the unit attached again) starts with none.
  let #(player, rules) = driver.a_medic_at(level: 3)
  assert player.character.reported_zone == 0
    as "a character that entered has reported no zone"
  let #(_, _, after_stat) = rise_to(state: player.character, rules:, level: 4)
  assert cast_support.ids(frames: after_stat) == [0x0111, 0x01A0]
    as "a rise before the first report writes no call"
  let abandoned =
    forwarded_in(
      zone: 0,
      rows: [quest_support.accepted(quest_id: 5895, progress: [0, 0])],
      intent: character_intent_support.quest_abandon_of(quest_id: 5895),
    )
  assert rung(frames: abandoned) == []
    as "a quest state change before the first report writes no call"
  assert list.contains(
    cast_support.ids(frames: abandoned),
    quest_state.message_id,
  )
    as "though it writes its state frame"
  let reported =
    reported_in(player:, rules:, report: driver.a_terrain_ready, zone: 459)
  let #(_, _, after_report) = rise_to(state: reported, rules:, level: 4)
  assert list.contains(rung(frames: after_report), ring_of(row_id: the_call))
    as "the same rise after the report writes the call"
  let #(attached, _) = character_rule.attached(state: reported)
  assert attached.reported_zone == 0
    as "a new stay of the unit holds no zone until its first report"
  let #(_, _, after_stat) = rise_to(state: attached, rules:, level: 4)
  assert rung(frames: after_stat) == []
    as "a rise in the new stay before its first report writes no call"
}

pub fn an_objective_change_sends_no_call_test() -> Nil {
  use <- owned_test.run(10_000)
  // A kill that advances an objective writes 0x1ac and the objective's 0x361; the client's
  // trigger lists do not run on 0x361, so no call follows it.
  let #(player, rules) = driver.a_hunter()
  let state =
    reported_in(player:, rules:, report: driver.a_zone_changed, zone: 459)
  let #(_, outs) =
    driver.steps(state:, rules:, messages: [
      driver.a_kill_of(creature: 26_037, from: player.unit.address),
    ])
  assert driver.written_ids(outs:) == [0x01AC, 0x0361]
    as "the kill writes its experience and its objective frame and no call"
  let #(abandoned, outs) =
    driver.steps(state:, rules:, messages: [
      character_message.Forwarded(
        seq: 1,
        intent: character_intent_support.quest_abandon_of(quest_id: 5895),
        facts: facts_support.none(),
      ),
    ])
  assert list.contains(
    rung(frames: written_after_applied(state: abandoned, rules:, outs:)),
    ring_of(row_id: the_call),
  )
    as "the same player's abandon of the quest does ring the call"
}

pub fn the_character_process_re_rings_after_a_level_rise_and_a_quest_change_test() -> Nil {
  use <- owned_test.run(60_000)
  // The zone report rings row 2083 as 0x757; a rise and a later abandon each ring it again, as
  // long as the client has not answered with its 0x0360, which holds quest 4536 Mentioned; then
  // neither rings it.
  let #(player, rules) =
    driver.a_player_with(quests: [
      quest_support.accepted(quest_id: 5895, progress: [0, 0]),
    ])
  let from = player.unit.address
  let #(entered, outs) =
    driver.steps(state: player.character, rules:, messages: [
      driver.a_terrain_ready(459, from),
    ])
  assert list.contains(
    rung(frames: driver.link_frames(outs:)),
    ring_of(row_id: the_call),
  )
    as "the zone report rings row 2083"
  // The unit applies the level before the abandon is decided, as it does between two intents.
  let #(risen, after_stat) = rise_applied(state: entered, rules:, level: 4)
  assert list.contains(rung(frames: after_stat), ring_of(row_id: the_call))
    as "the level rise rings it again, as the client may not have read the first"
  let #(abandoned, outs) =
    driver.steps(state: risen, rules:, messages: [
      character_message.Forwarded(
        seq: 1,
        intent: character_intent_support.quest_abandon_of(quest_id: 5895),
        facts: facts_support.none(),
      ),
    ])
  assert list.contains(
    rung(frames: written_after_applied(state: abandoned, rules:, outs:)),
    ring_of(row_id: the_call),
  )
    as "the abandon rings it again"
  let #(mentioned, _) =
    driver.steps(state: abandoned, rules:, messages: [
      character_message.Forwarded(
        seq: 2,
        intent: character_intent_support.quest_mention_of(quest_id: 4536),
        facts: facts_support.none(),
      ),
    ])
  assert quest_log.stored_state(log: mentioned.quests, quest_id: 4536) == 5
    as "the client's 0x0360 holds the mention"
  let #(_, _, after_stat) = rise_to(state: mentioned, rules:, level: 5)
  assert !list.contains(rung(frames: after_stat), ring_of(row_id: the_call))
    as "a rise after the mention rings nothing for the quest"
}
