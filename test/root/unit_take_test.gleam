//// The unit's taker (genesis_prime/unit/take): what the unit does with each input by what it is,
//// the stage the unit is in and who sent it (the Design, 4.2, 4.2a, 4.4, 4.6 and 4.7).
//// Layer: the pure unit rule, no process, except the one row that proves a panic ends its process.
//// Expected values come from these places.
//// - The leaf of each kind (`connection/movement`, `casting`, `copy`, `report`, `leave`,
////   `forward`, `unit_sent`, `unit_timer`, `unit/entry`), which is what the host's arms called
////   before the taker: a row's result equals the leaf's own.
//// - The host's arms the taker replaced: the camp's finish tells the character to save with the
////   camp to follow (`effects.carry_out`, `LeavesWorld`), a copy the unit cannot take ends the
////   connection with 0x036A reason 8 (`copied`), the camp's pull sends the leave and then the
////   pull of the report (`save_step` `pull`).
//// - Design 4.2a: a message from a character that is not the attached one is dropped.

import character/ability/limited_action_set_support
import character/world_entry_support
import genesis_prime/character/ability/limited_action_set
import genesis_prime/character/intent/character as intent_character
import genesis_prime/character/last_message
import genesis_prime/character/message as character_message
import genesis_prime/character/quest/quest
import genesis_prime/data/message/bit_stream
import genesis_prime/data/message/camp_finished.{CampFinished}
import genesis_prime/data/message/camp_request.{CampRequest}
import genesis_prime/data/message/cast_ability.{CastAbility}
import genesis_prime/data/message/cast_activate.{CastActivate}
import genesis_prime/data/message/cast_objective_ability.{CastObjectiveAbility}
import genesis_prime/data/message/choose_resurrection.{ChooseResurrection}
import genesis_prime/data/message/client_activate_unit.{ClientActivateUnit}
import genesis_prime/data/message/disconnect_reason.{LostUserServer}
import genesis_prime/data/message/friendship_presence
import genesis_prime/data/message/innate_index_chosen.{InnateIndexChosen}
import genesis_prime/data/message/item_place.{ItemPlace}
import genesis_prime/data/message/item_use.{ItemUse}
import genesis_prime/data/message/quest_abandon.{QuestAbandon}
import genesis_prime/data/message/rapid_transport_request.{RapidTransportRequest}
import genesis_prime/data/message/replay_level_up.{ReplayLevelUp}
import genesis_prime/data/message/spell_failed
import genesis_prime/data/message/sprint.{Sprint}
import genesis_prime/data/message/terrain_loaded.{TerrainLoaded}
import genesis_prime/data/message/unit_stealth
import genesis_prime/data/message/world_zone_changed.{WorldZoneChanged}
import genesis_prime/data/table/id.{Creature2Id, EldanAugmentationId, Faction2Id}
import genesis_prime/data/table/loader/store
import genesis_prime/data/world/start_place
import genesis_prime/map/message as map_message
import genesis_prime/platform/address/map_id.{MapId}
import genesis_prime/platform/socket/exchange as connection_exchange
import genesis_prime/platform/socket/frame.{type Frame, Frame}
import genesis_prime/platform/step/step.{type Now, LogDebug, LogWarning, TimerId}
import genesis_prime/shared/chat/chat_channel
import genesis_prime/shared/chat/chat_tell.{Line, Said, Speaker}
import genesis_prime/shared/combat/kill_credit.{Credit}
import genesis_prime/shared/creature/creature_path
import genesis_prime/shared/item/gear
import genesis_prime/shared/item/loadout.{Loadout}
import genesis_prime/shared/player/after_save
import genesis_prime/shared/player/character_address.{
  type CharacterAddress, CharacterAddress,
}
import genesis_prime/shared/player/departures
import genesis_prime/shared/quest/objective_event
import genesis_prime/shared/spell/class_resource
import genesis_prime/shared/spell/spell_tier
import genesis_prime/shared/spell/sprint as sprint_rule
import genesis_prime/shared/unit/copy
import genesis_prime/shared/unit/unit_carried
import genesis_prime/shared/unit/unit_news.{type PeerNews}
import genesis_prime/shared/unit/unit_report
import genesis_prime/unit/cast/state as cast_state
import genesis_prime/unit/creature/creature
import genesis_prime/unit/entry as unit_entry
import genesis_prime/unit/exchange
import genesis_prime/unit/input as unit_input
import genesis_prime/unit/intent/unit as intent_unit
import genesis_prime/unit/life/life as connection_life
import genesis_prime/unit/life/player_life
import genesis_prime/unit/message as unit_message
import genesis_prime/unit/movement/dash_step
import genesis_prime/unit/movement/movement
import genesis_prime/unit/movement/movement_step
import genesis_prime/unit/out.{type Out}
import genesis_prime/unit/player/camp
import genesis_prime/unit/player/copies
import genesis_prime/unit/player/copy as connection_copy
import genesis_prime/unit/player/forward
import genesis_prime/unit/player/innate_choice
import genesis_prime/unit/player/leave as connection_leave
import genesis_prime/unit/player/report
import genesis_prime/unit/readiness
import genesis_prime/unit/sight/shown.{ShownCreature}
import genesis_prime/unit/sight/unit_sent
import genesis_prime/unit/spell/casting as connection_casting
import genesis_prime/unit/spell/level_up_step
import genesis_prime/unit/spell/sprint_step
import genesis_prime/unit/stage
import genesis_prime/unit/start.{ArrivesFromPlay, ArrivesFromWorld, UnitStart}
import genesis_prime/unit/state as unit_state
import genesis_prime/unit/take as unit_take
import genesis_prime/unit/tell as unit_tell
import genesis_prime/unit/unit_settings.{type UnitSettings, UnitSettings}
import genesis_prime/unit/unit_timer
import gleam/dict
import gleam/float
import gleam/list
import gleam/option.{None, Some}
import gleam/result
import gleam/set
import gleam/string
import root/ask_support
import root/unit_take_support
import support/connection_rule_support as support
import support/creature_news_support
import support/fixture_tables
import support/game_connection_support
import support/kill_credit_support
import support/place_support
import support/route_walk_support as route_support
import tools/owned_test
import unit/cast/cast_support
import unit/life/player_life_support
import unit/spell/strike_support

/// Another character: the unit is attached to none but `the_character`.
fn another_character() -> CharacterAddress {
  CharacterAddress(play: 99)
}

/// The unit as the stage says: `Entering`, `Entered`, or `Ended` by the map's leave and answer.
fn in_stage(stage stage: String) -> unit_state.State {
  case stage {
    "entering" -> unit_take_support.entering()
    "entered" -> unit_take_support.entered()
    _ -> unit_entry.ended(state: unit_take_support.entered())
  }
}

const stages = ["entering", "entered", "ended"]

fn from_character(
  message message: unit_message.CharacterMessage,
) -> unit_input.Input {
  unit_input.FromCharacter(message:)
}

fn marked(message_id message_id: Int, mark mark: Int) -> Frame {
  Frame(message_id:, body: <<mark>>)
}

fn ids(outs outs: List(Out)) -> List(Int) {
  list.map(out.frames(outs:), fn(frame) { frame.message_id })
}

/// A log line of the unit at the debug level and nothing else.
fn only_a_debug_line(outs outs: List(Out)) -> Bool {
  case outs {
    [out.Log(level: LogDebug, ..)] -> True
    [] | [_, ..] -> False
  }
}

/// The last message of a unit that was left by the map: the counters the next stay goes on from
/// and the final report, each the unit's own count above its last (`state.reported`), the place it
/// stands at and the health a save keeps.
/// What the unit does with what its leaf made (Design D12): a leaf that ends the connection
/// (`End`) has what came before it stand, and the unit stops with its failure as the last message.
fn as_the_unit_ends(
  leaf result: #(unit_state.State, List(Out)),
) -> #(unit_state.State, List(Out)) {
  let #(state, outs) = result
  case
    list.split_while(outs, fn(each) {
      case each {
        out.End(..) -> False
        out.Write(..)
        | out.TellMap(..)
        | out.TellMove(..)
        | out.StartTimer(..)
        | out.CancelTimer(..)
        | out.Log(..)
        | out.ToCharacter(..) -> True
      }
    })
  {
    #(before, [out.End(text:, notice:), ..]) -> #(
      stopped_by_a_failure(state:),
      list.append(before, [failure_of(state:, text:, notice:)]),
    )
    #(_, [_, ..]) | #(_, []) -> result
  }
}

fn a_held_move() -> character_message.Move {
  character_message.Move(
    place: player_life_support.place(),
    health: Some(736),
    told: None,
    kind: character_message.Landing,
  )
}

fn tells_the_unit_ended(state state: unit_state.State) -> Out {
  out.ToCharacter(message: character_message.UnitEnded(
    from: state.address,
    carried: unit_carried.Carried(
      ..game_connection_support.carried(),
      move_seq: state.move_seq,
      report_seq: state.report_seq + 1,
      unrelayed_logged: state.unrelayed_logged,
      sprint_setting: sprint_rule.setting(state: state.sprint),
      camping: camp.is_running(camp: state.camp),
      moving: movement.is_moving(state: state.movement),
    ),
    report: Some(final_report(state:)),
  ))
}

fn final_report(state state: unit_state.State) -> unit_report.Report {
  unit_report.Report(
    revision: state.report_seq + 1,
    place: movement.place(state: state.movement),
    health: Some(player_life.saved_health(life: state.life)),
  )
}

/// The last message of a unit that failed: the text and notice of the leaf's `End`, from the
/// unit's address, with the report of the place it stood at as it stopped.
fn failure_of(
  state state: unit_state.State,
  text text: String,
  notice notice: option.Option(disconnect_reason.DisconnectReason),
) -> Out {
  out.ToCharacter(message: character_message.UnitFailed(
    from: state.address,
    text:,
    notice:,
    report: final_report(state:),
  ))
}

/// The unit a failure stops: its last message is its last report, so it has numbered one more.
fn stopped_by_a_failure(state state: unit_state.State) -> unit_state.State {
  unit_entry.stopped(
    state: unit_state.State(..state, report_seq: state.report_seq + 1),
  )
}

fn a_bars_copy(
  state state: unit_state.State,
) -> #(Int, copy.Change, List(Frame)) {
  #(
    state.copies.revisions.bars + 1,
    copy.BarsChanged(
      bars: copy.Bars(open_sets: [], held_tiers: [], held_amps: [], bar: []),
    ),
    [marked(message_id: 0x0169, mark: 3)],
  )
}

/// A level whose bases the tables lack: the unit cannot take the copy.
fn a_copy_the_unit_cannot_take(
  state state: unit_state.State,
) -> #(Int, copy.Change, List(Frame)) {
  #(
    state.copies.revisions.level + 1,
    copy.LevelChanged(
      level: 100_000,
      gear: state.copies.gear,
      gear_revision: state.copies.revisions.gear + 1,
      after_stat: [],
    ),
    [],
  )
}

/// What the unit does with a copy it takes, as the host's `copied` carried it: the copy's own
/// outs, the standing spells' and the answer to the character, in that order.
fn copy_taken(
  state state: unit_state.State,
  revision revision: Int,
  change change: copy.Change,
  before before: List(Frame),
) -> #(unit_state.State, List(Out)) {
  let assert Ok(done) =
    connection_copy.applied(
      entered: state,
      unit_settings: unit_take_support.the_unit_settings(),
      now: world_entry_support.now(),
      revision:,
      change:,
      before:,
    )
    as "the unit takes this copy"
  let #(unit, standing) = case done.standing {
    True ->
      connection_casting.standing_changed(
        entered: done.state,
        unit_settings: unit_take_support.the_unit_settings(),
        now: world_entry_support.now(),
      )
    False -> #(done.state, [])
  }
  #(
    unit,
    list.flatten([
      done.outs,
      standing,
      [
        out.ToCharacter(message: character_message.Applied(
          from: state.address,
          kind: copy.kind_of(change:),
          revision:,
        )),
      ],
    ]),
  )
}

/// What the unit does with its leave: the leaf's outs and the unit ended.
fn left_by(state state: unit_state.State) -> #(unit_state.State, List(Out)) {
  let #(unit, outs) =
    connection_leave.left(
      entered: state,
      unit_settings: unit_take_support.the_unit_settings(),
      now: world_entry_support.now(),
    )
  #(unit_entry.ended(state: unit), outs)
}

fn a_speaker() -> chat_tell.Speaker {
  Speaker(
    realm_id: 1,
    character_id: 42,
    name: "Ab Cd",
    faction_id: 166,
    unit_id: 5,
    map: MapId(world_id: 3460, instance: 0),
    incarnation: 77,
    presence: friendship_presence.Available,
  )
}

fn a_line() -> chat_tell.Line {
  Line(
    channel_type: chat_channel.Say,
    channel_id: 0,
    text: bit_stream.utf16_units("Hello"),
    formats: [],
  )
}

fn a_zone_change() -> intent_unit.Movement {
  intent_unit.ZoneChanged(change: WorldZoneChanged(
    old_world_zone_id: 1,
    new_world_zone_id: 2,
  ))
}

fn a_character_intent() -> intent_character.Intent {
  intent_character.Quest(
    asked: quest.AbandonAsked(request: QuestAbandon(quest_id: 5)),
  )
}

// ---- which client message an ending unit took ----

/// What the link is told of each message `outs` send the character, in order.
fn link_is_told(outs outs: List(Out)) -> List(last_message.ForLink) {
  list.filter_map(outs, fn(each) {
    case each {
      out.ToCharacter(message:) -> last_message.for_link(message:)
      out.Write(..)
      | out.TellMap(..)
      | out.TellMove(..)
      | out.StartTimer(..)
      | out.CancelTimer(..)
      | out.Log(..)
      | out.End(..) -> Error(Nil)
    }
  })
}

pub fn an_ended_unit_names_the_last_message_it_took_test() -> Nil {
  use <- owned_test.run(10_000)
  // The unit names a client message it took by forwarding it, ahead of its last message, and
  // the link keeps any other for the next unit (genesis_prime/link/link `Unsettled`).
  let client =
    unit_input.FromLink(message: unit_message.Client(
      seq: 3,
      intent: a_character_intent(),
    ))
  let address = in_stage("entered").address
  // Entered: the message is taken, and named before the unit's end.
  let #(taken, forwarded) =
    unit_take_support.take(state: in_stage("entered"), input: client)
  let #(_, ending) =
    unit_take_support.take(state: taken, input: unit_input.MapLost)
  assert link_is_told(list.append(forwarded, ending))
    == [last_message.Took(seq: 3), last_message.Last(from: address)]
    as "a unit that took the message names it before its end"
  // Ended: the message is dropped, and nothing names it.
  let #(ended, dropped) =
    unit_take_support.take(state: in_stage("ended"), input: client)
  let #(stopped, ending) =
    unit_take_support.take(state: ended, input: unit_input.Left)
  assert link_is_told(list.append(dropped, ending))
    == [last_message.Last(from: address)]
    as "a unit that has ended names no message after it left"
  // Stopped: nothing at all.
  let #(_, dropped) = unit_take_support.take(state: stopped, input: client)
  assert link_is_told(dropped) == [] as "a stopped unit names none"
}

// ---- the leaf of each kind ----

/// One row for each kind of input: the unit it is given to, the input, and what the leaf of its
/// kind makes of it. The taker only chooses the leaf, so two arms swapped show here (the code rule
/// `each_unit_input_has_one_row_test` sees one arm per kind, not the right one).
pub fn each_input_kind_reaches_the_leaf_of_its_kind_test() -> Nil {
  use <- owned_test.run(60_000)
  let unit = unit_take_support.entered()
  let unit_settings = unit_take_support.the_unit_settings()
  let now = world_entry_support.now()
  let #(revision, change, before) = a_bars_copy(state: unit)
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
  let moved =
    movement_step.take(
      entered: unit,
      unit_settings:,
      now:,
      movement: a_zone_change(),
    )
  let procs =
    connection_casting.moved(
      entered: moved.0,
      unit_settings:,
      now:,
      from: unit.movement,
    )
  let camp_asked = intent_unit.CampAsked(request: CampRequest(start: 1))
  let assert Ok(#(running, [camp.Write(frame: countdown)])) =
    camp.take(
      camp: unit.camp,
      asked: camp_asked,
      countdown_ms: unit_settings.camp_countdown_ms,
    )
    as "a camp request is answered with the countdown"
  let cast =
    intent_unit.Pressed(press: CastAbility(
      client_cast_id: 1,
      bag_index: 0,
      target_unit_id: 0,
      press: 1,
    ))
  let activate = CastActivate(client_cast_id: 2, target_unit_id: 0)
  let shortcut =
    CastObjectiveAbility(
      client_cast_id: 3,
      spell4_id: 1,
      target_unit_id: 0,
      position_x: 0,
      position_y: 0,
      position_z: 0,
    )
  let activation = ClientActivateUnit(unit_id: 5)
  let item =
    ItemUse(
      client_cast_id: 4,
      item: ItemPlace(location: 0, bag_index: 0),
      target_unit_id: 0,
      second_item: ItemPlace(location: 0, bag_index: 0),
      position_x: 0,
      position_y: 0,
      position_z: 0,
    )
  let chosen =
    ChooseResurrection(unit_id: unit.unit_id, choice: 2, caster_unit_id: 0)
  let assert Error(refusal) =
    innate_choice.take(
      innate: unit.loadout.innate,
      chosen: InnateIndexChosen(innate_index: 9),
    )
    as "an index of 9 is never held"
  let timers = [
    #("a cast's", unit_input.CastTimer(timer: TimerId(1000))),
    #("a strike's", unit_input.StrikeTimer),
    #(
      "the class resource's",
      unit_input.ResourceTimer(timer: class_resource.regen_timer),
    ),
    #("the life's", unit_input.RegenerationTimer(timer: TimerId(8))),
    #("a departure's", unit_input.DeparturesTimer),
  ]
  let #(starting, _) = #(unit_take_support.entering(), Nil)
  let rows = [
    // #(kind, the unit, the input, what the leaf of the kind makes of it)
    #(
      "the link's Client",
      unit,
      unit_input.FromLink(message: unit_message.Client(
        seq: 4,
        intent: a_character_intent(),
      )),
      forward.forwarded(
        entered: unit,
        tables: world_entry_support.unit_settings().tables,
        now:,
        seq: 4,
        intent: a_character_intent(),
      ),
    ),
    #(
      "Moving: the move, then the procs it raised",
      unit,
      unit_input.Intended(intent: intent_unit.Moving(movement: a_zone_change())),
      #(procs.0, list.append(moved.1, procs.1)),
    ),
    #(
      "Camping: the countdown of the rules",
      unit,
      unit_input.Intended(intent: intent_unit.Camping(camp: camp_asked)),
      #(unit_state.State(..unit, camp: running), [out.Write(frame: countdown)]),
    ),
    #(
      "Casting",
      unit,
      unit_input.Intended(intent: intent_unit.Casting(cast:)),
      connection_casting.cast_message(
        entered: unit,
        unit_settings:,
        now:,
        asked: cast,
      ),
    ),
    #(
      "Activating",
      unit,
      unit_input.Intended(intent: intent_unit.Activating(press: activate)),
      connection_casting.activate_message(
        entered: unit,
        unit_settings:,
        now:,
        press: activate,
      ),
    ),
    #(
      "ShortcutPressed",
      unit,
      unit_input.Intended(intent: intent_unit.ShortcutPressed(press: shortcut)),
      connection_casting.shortcut_message(
        entered: unit,
        unit_settings:,
        now:,
        press: shortcut,
      ),
    ),
    #(
      "UnitActivated",
      unit,
      unit_input.Intended(intent: intent_unit.UnitActivated(activation:)),
      connection_casting.activate_unit_message(
        entered: unit,
        unit_settings:,
        now:,
        activation:,
        use_targets: unit_settings.use_targets(unit.copies.quests.view),
      ),
    ),
    #(
      "ItemUsed",
      unit,
      unit_input.Intended(intent: intent_unit.ItemUsed(request: item)),
      connection_casting.item_use_message(
        entered: unit,
        unit_settings:,
        now:,
        press: item,
      ),
    ),
    #(
      "ResurrectionChosen",
      unit,
      unit_input.Intended(intent: intent_unit.ResurrectionChosen(choice: chosen)),
      connection_life.life_message(entered: unit, unit_settings:, now:, chosen:),
    ),
    #(
      "LevelReplayed",
      unit,
      unit_input.Intended(
        intent: intent_unit.LevelReplayed(asked: ReplayLevelUp(level: 1)),
      ),
      level_up_step.take_message(
        entered: unit,
        unit_settings:,
        now:,
        asked: ReplayLevelUp(level: 1),
      ),
    ),
    #(
      "InnateChosen",
      unit,
      unit_input.Intended(
        intent: intent_unit.InnateChosen(chosen: InnateIndexChosen(
          innate_index: 9,
        )),
      ),
      #(stopped_by_a_failure(state: unit), [
        failure_of(
          state: unit,
          text: innate_choice.describe(refusal:),
          notice: None,
        ),
      ]),
    ),
    #(
      "Dashing",
      unit,
      unit_input.Intended(intent: intent_unit.Dashing(
        kind: intent_unit.Press,
        direction: 1,
      )),
      dash_step.take_message(
        entered: unit,
        unit_settings:,
        kind: intent_unit.Press,
        direction: 1,
      ),
    ),
    #(
      "Sprinting",
      unit,
      unit_input.Intended(
        intent: intent_unit.Sprinting(sprint: Sprint(start: 1)),
      ),
      sprint_step.took(
        entered: unit,
        unit_settings:,
        now:,
        input: sprint_rule.KeyChanged(start: True),
      ),
    ),
    #(
      "Copy",
      unit,
      from_character(unit_message.Copy(
        from: unit_take_support.the_character(),
        revision:,
        change:,
        before:,
      )),
      copy_taken(state: unit, revision:, change:, before:),
    ),
    #(
      "ReportNow",
      unit,
      from_character(unit_message.ReportNow(
        from: unit_take_support.the_character(),
        request: 5,
      )),
      report.pulled(entered: unit, request: 5),
    ),
    #(
      "TellMap",
      unit,
      from_character(unit_message.TellMap(
        from: unit_take_support.the_character(),
        told: map_message.Released(unit_id: 8),
      )),
      #(unit, [
        out.TellMap(
          request: connection_exchange.AskGame(
            exchange.TellMap(
              told: map_message.FromCharacter(map_message.Released(unit_id: 8)),
            ),
          ),
        ),
      ]),
    ),
    #(
      "Leave",
      unit,
      from_character(
        unit_message.Leave(from: unit_take_support.the_character()),
      ),
      left_by(state: unit),
    ),
    #(
      "Begin",
      starting,
      from_character(unit_message.Begin(
        from: unit_take_support.the_character(),
        block: [],
        quests: unit_take_support.loaded_quests(),
      )),
      with_the_standing_and_the_sprint(
        begun: unit_entry.begin(
          state: starting,
          from: unit_take_support.the_character(),
          block: [],
          unit_settings:,
          now:,
        ),
        unit_settings:,
        now:,
      ),
    ),
    #(
      "Sent",
      unit,
      unit_input.Sent(address: unit.address, sent: exchange.SentByKill(credit:)),
      unit_sent.taken(
        entered: unit,
        unit_settings:,
        now:,
        address: unit.address,
        sent: exchange.SentByKill(credit:),
      ),
    ),
    ..list.map(timers, fn(row) {
      let #(family, timer) = row
      #(
        family <> " timer",
        unit,
        unit_input.TimerFired(timer:),
        unit_timer.fired(entered: unit, unit_settings:, now:, timer:),
      )
    })
  ]
  list.each(rows, fn(row) {
    let #(kind, state, input, expected) = row
    assert unit_take_support.take(state:, input:)
      == as_the_unit_ends(leaf: expected)
      as kind
  })
  // The kind of a row is found by the leaf's result, so two kinds that both did nothing would
  // not be told apart: the rows that do something differ from each other.
  let results = list.map(rows, fn(row) { row.3 })
  assert list.length(list.unique(results)) > list.length(rows) / 2
    as "the rows' results are not all alike"
}

/// Each tell the character makes for the map is sent by the unit as one `FromCharacter` send, the
/// character's own value unchanged (`unit/take`: `attached(from)`, then the send), in each stage
/// a unit takes it in. The address a tell names is the character's to fill: it is the unit's, as
/// the map issued it (`a_character_tell_carries_the_units_address_the_character_holds_test`).
pub fn every_character_tell_to_the_map_leaves_the_unit_as_one_send_unchanged_test() -> Nil {
  use <- owned_test.run(20_000)
  let unit = unit_take_support.entered()
  let said = Said(speaker: a_speaker(), line: a_line())
  list.each(character_tells(unit:, said:), fn(told) {
    let #(kind, told) = told
    list.each(stages, fn(name) {
      let unit = in_stage(stage: name)
      let #(after, outs) =
        unit_take_support.take(
          state: unit,
          input: from_character(unit_message.TellMap(
            from: unit_take_support.the_character(),
            told:,
          )),
        )
      assert after == unit as { kind <> " while " <> name <> ": no change" }
      assert outs
        == [
          unit_tell.to_the_map(told: map_message.FromCharacter(told)),
        ]
        as { kind <> " while " <> name <> ": one send of the character's tell" }
    })
  })
}

/// The four tells a character makes for the map, each with the address of the unit it holds.
fn character_tells(
  unit unit: unit_state.State,
  said said: chat_tell.Said,
) -> List(#(String, map_message.CharacterTold)) {
  [
    #("Released", map_message.Released(unit_id: 8)),
    #(
      "ClaimChair",
      map_message.ClaimChair(unit: unit.address, chair_unit_id: 9),
    ),
    #(
      "ReleaseChair",
      map_message.ReleaseChair(unit: unit.address, chair_unit_id: 9),
    ),
    #("TalkedInCopy", map_message.TalkedInCopy(unit: unit.address, unit_id: 9)),
    #("Say", map_message.Say(from: unit.address, said:)),
  ]
}

/// A 0x141 that names a node the tables do not hold is bytes the client never makes
/// (`rapid_transport.decide` gives `UnknownNode`): `casting.rapid_transport_message` ends the
/// connection with the cast rule's words for the node, and the taker carries that end out.
pub fn a_rapid_transport_press_of_an_unknown_node_ends_the_connection_test() -> Nil {
  use <- owned_test.run(60_000)
  let unit = unit_take_support.entered()
  let unit_settings = unit_take_support.the_unit_settings()
  let now = world_entry_support.now()
  let press = RapidTransportRequest(taxi_node_id: 99_999, client_cast_id: 5)
  let leaf =
    connection_casting.rapid_transport_message(
      entered: unit,
      unit_settings:,
      now:,
      press:,
    )
  assert list.any(leaf.1, fn(each) {
    case each {
      out.End(text:, ..) -> string.contains(text, "99999")
      _ -> False
    }
  })
    as "the message ends the connection and names the node"
  assert unit_take_support.take(
      state: unit,
      input: unit_input.Intended(intent: intent_unit.RapidTransporting(press:)),
    )
    == as_the_unit_ends(leaf:)
    as "the taker carries that end out"
}

// ---- the camp and the innate ----

/// A camp request is answered with the countdown of the rules (the setting, not a constant), a
/// cancel clears the camp, a finish tells the character to save with the camp to follow, and a
/// finish with no camp ends the connection (`world.camp_message` and `effects.gleam` `LeavesWorld`,
/// as the host carried them; `camp.take`).
pub fn a_camp_message_takes_its_countdown_from_the_rules_and_a_finished_camp_tells_the_character_to_save_test() -> Nil {
  use <- owned_test.run(20_000)
  let unit = unit_take_support.entered()
  let asked = fn(start) {
    unit_input.Intended(
      intent: intent_unit.Camping(
        camp: intent_unit.CampAsked(request: CampRequest(start:)),
      ),
    )
  }
  let over =
    unit_input.Intended(
      intent: intent_unit.Camping(camp: intent_unit.CampOver(
        finished: CampFinished,
      )),
    )
  // The countdown is the rules'.
  let frames =
    list.map([3000, 7000], fn(countdown_ms) {
      let #(running, outs) =
        unit_take.take(
          state: unit,
          unit_settings: UnitSettings(
            ..unit_take_support.the_unit_settings(),
            camp_countdown_ms: countdown_ms,
          ),
          now: world_entry_support.now(),
          input: asked(1),
        )
      let assert Ok(#(_, [camp.Write(frame:)])) =
        camp.take(
          camp: camp.none(),
          asked: intent_unit.CampAsked(request: CampRequest(start: 1)),
          countdown_ms:,
        )
        as "the camp rule answers a request with the countdown"
      assert outs == [out.Write(frame:)]
        as "a request is answered with the countdown of the rules"
      assert running.camp != camp.none() as "a camp runs"
      frame
    })
  assert list.unique(frames) == frames
    as "two countdowns give two answers: it is read from the rules"
  // A cancel clears the camp and writes nothing.
  let #(running, _) = unit_take_support.take(state: unit, input: asked(1))
  let #(cancelled, outs) =
    unit_take_support.take(state: running, input: asked(0))
  assert outs == []
  assert cancelled.camp == camp.none()
  // A finish tells the character to save the place with the camp to follow.
  let #(finished, outs) = unit_take_support.take(state: running, input: over)
  assert outs
    == [
      out.ToCharacter(message: character_message.Save(then: after_save.Camped)),
    ]
  assert finished == running as "the unit is as it was"
  // A finish with no camp is refused and ends the connection.
  let #(refused, outs) = unit_take_support.take(state: unit, input: over)
  assert outs
    == [
      failure_of(
        state: unit,
        text: camp.describe(camp.FinishedWithNoCamp),
        notice: None,
      ),
    ]
  assert refused == stopped_by_a_failure(state: unit)
    as "a unit that failed stops: its last message is the failure"
}

/// A player moved to another map while its camp counts down (a visitor sent home, a dungeon's
/// exit): the client keeps its one camp across the move (GetCamp, UpdateCamp) and sends 0xC0 on
/// the new map, so the next unit starts with the camp the last one left and takes the finish. A
/// play from character select starts with none (`world_entry_start_test`).
pub fn a_camp_that_counts_down_across_a_map_change_ends_on_the_next_map_test() -> Nil {
  use <- owned_test.run(20_000)
  let camping = fn(asked) {
    unit_input.Intended(intent: intent_unit.Camping(camp: asked))
  }
  let ask = fn(start) {
    camping(intent_unit.CampAsked(request: CampRequest(start:)))
  }
  let left = unit_take_support.entered()
  let #(running, _) = unit_take_support.take(state: left, input: ask(1))
  let #(cancelled, _) = unit_take_support.take(state: running, input: ask(0))
  assert unit_state.carried(entered: running).camping
  assert !unit_state.carried(entered: left).camping
  assert !unit_state.carried(entered: cancelled).camping
  let #(start, placement) =
    world_entry_support.start_inputs(class_id: 4, level: 1)
  let assert Ok(next) =
    unit_entry.start(
      start: UnitStart(
        ..start,
        arrival: ArrivesFromWorld,
        camping: unit_state.carried(entered: running).camping,
      ),
      placement:,
      unit_settings: unit_take_support.the_unit_settings(),
    )
    as "the tables hold the level's rows"
  let #(_, outs) =
    unit_take_support.take(
      state: next,
      input: camping(intent_unit.CampOver(finished: CampFinished)),
    )
  assert outs
    == [
      out.ToCharacter(message: character_message.Save(then: after_save.Camped)),
    ]
    as "the camp ends in character select, not in a refusal"
}

/// The client's 0x016F names a slot: one the unit holds is a debug line, one it never sends ends
/// the connection with no notice (`innate_choice.take`, opcode.0x16f).
pub fn an_innate_choice_the_unit_refuses_ends_and_one_it_takes_is_logged_test() -> Nil {
  use <- owned_test.run(20_000)
  let unit = unit_take_support.entered()
  let assert Some(_) = unit.loadout.innate
    as "a class 4 unit holds the class's innate"
  let none_held =
    unit_state.State(..unit, loadout: Loadout(..unit.loadout, innate: None))
  let chose = fn(index) {
    unit_input.Intended(
      intent: intent_unit.InnateChosen(chosen: InnateIndexChosen(
        innate_index: index,
      )),
    )
  }
  let #(after, outs) = unit_take_support.take(state: unit, input: chose(0))
  assert after == unit as "a slot held changes nothing"
  let assert [out.Log(level: LogDebug, text:)] = outs
    as "a slot held is one debug line"
  assert string.contains(text, "0x016F")
  let #(after, outs) = unit_take_support.take(state: unit, input: chose(1))
  assert after == stopped_by_a_failure(state: unit)
  let assert [
    out.ToCharacter(character_message.UnitFailed(text:, notice: None, ..)),
  ] = outs
    as "a slot the client never sends ends the connection with no notice"
  assert string.contains(text, "0x016F")
  let #(_, outs) = unit_take_support.take(state: none_held, input: chose(0))
  let assert [out.ToCharacter(character_message.UnitFailed(notice: None, ..))] =
    outs
    as "a unit with no innate holds no slot"
  Nil
}

// ---- leave, left, the ends ----

/// A leave gives up the unit's casts and timers with its last frames (no 0x0594: that is the
/// link's) and ends it; the map's answer, `Left`, tells the character the unit ended, which the
/// character's leave needs from both (`travel_step` `leave_progressed`; Design 4.7).
pub fn a_leave_then_left_ends_the_unit_with_its_last_frames_and_tells_the_character_it_ended_test() -> Nil {
  use <- owned_test.run(20_000)
  let a_camp = fn(unit: unit_state.State) {
    let #(running, _) =
      unit_take_support.take(
        state: unit,
        input: unit_input.Intended(
          intent: intent_unit.Camping(
            camp: intent_unit.CampAsked(request: CampRequest(start: 1)),
          ),
        ),
      )
    running
  }
  let rows = [
    // #(the unit, whether the left follows a leave, reason)
    #(
      a_camp(unit_take_support.entered()),
      True,
      "a camp: the player pressed Exit, the camp ran",
    ),
    #(
      unit_take_support.entered(),
      True,
      "a map change: the unit leaves with no camp",
    ),
    #(unit_take_support.entered(), False, "a Left with no Leave before it"),
  ]
  list.each(rows, fn(row) {
    let #(unit, leaves, reason) = row
    let #(after_leave, leave_outs) = case leaves {
      True ->
        unit_take_support.take(
          state: unit,
          input: from_character(
            unit_message.Leave(from: unit_take_support.the_character()),
          ),
        )
      False -> #(unit, [])
    }
    assert leave_outs == left_by(state: unit).1 || !leaves as reason
    assert !list.contains(ids(outs: leave_outs), 0x0594)
      as "the camp's 0x0594 is the link's, not the unit's"
    assert after_leave.stage
      == case leaves {
        True -> stage.Ended
        False -> stage.Entered
      }
      as reason
    let #(after_left, left_outs) =
      unit_take_support.take(state: after_leave, input: unit_input.Left)
    let cleanup = case leaves {
      True -> []
      False -> left_by(state: unit).1
    }
    assert left_outs
      == list.append(cleanup, [
        tells_the_unit_ended(
          state: unit_state.State(
            ..after_leave,
            cast: left_by(state: unit).0.cast,
          ),
        ),
      ])
      as reason
    assert after_left.stage == stage.Stopped as reason
  })
}

/// A unit ended before its `Begin` (by the map's `Left`, the end of its map or of its character)
/// writes no burst and drops a `Begin` that comes later; a second `Begin` is dropped too (the
/// header of `unit/entry`; the leave before `Begin` is `unit_entry_test`'s).
pub fn a_unit_ended_before_its_begin_writes_no_burst_and_drops_a_later_begin_test() -> Nil {
  use <- owned_test.run(20_000)
  let held = marked(message_id: 0x0262, mark: 9)
  let ends = [
    #("the map's Left", unit_input.Left),
    #("the end of its map", unit_input.MapEnded),
    #("the end of its character", unit_input.CharacterEnded),
  ]
  list.each(ends, fn(row) {
    let #(reason, input) = row
    let #(waiting, _) =
      unit_entry.holding(state: unit_take_support.entering(), outs: [
        out.Write(frame: held),
      ])
    let #(ended, outs) = unit_take_support.take(state: waiting, input:)
    assert ids(outs:) == [] as { reason <> " writes nothing" }
    assert ended.stage == stage.Stopped as reason
    let #(after, begun) =
      unit_take_support.take(
        state: ended,
        input: from_character(unit_message.Begin(
          from: unit_take_support.the_character(),
          block: [
            marked(message_id: 0x092C, mark: 1),
          ],
          quests: unit_take_support.loaded_quests(),
        )),
      )
    assert only_a_debug_line(outs: begun)
      as { reason <> ": a Begin after it is a debug line and no burst" }
    assert after == ended as { reason <> ": and changes nothing" }
  })
  let #(begun, burst) =
    unit_take_support.take(
      state: unit_take_support.entering(),
      input: from_character(unit_message.Begin(
        from: unit_take_support.the_character(),
        block: [],
        quests: unit_take_support.loaded_quests(),
      )),
    )
  assert ids(outs: burst) != [] as "the first Begin writes the burst"
  let #(again, second) =
    unit_take_support.take(
      state: begun,
      input: from_character(unit_message.Begin(
        from: unit_take_support.the_character(),
        block: [],
        quests: unit_take_support.loaded_quests(),
      )),
    )
  assert only_a_debug_line(outs: second) as "a second Begin is a debug line"
  assert again == begun
}

/// The end of the map's run gives the character the unit's last report, after the cleanup and with
/// the report counter raised, and the unit stops; the end of the character gives its last message
/// too (Design 4.4, 4.8). A unit that has not begun ends silent: the entry report stands.
pub fn a_map_end_gives_the_last_report_and_ends_the_unit_test() -> Nil {
  use <- owned_test.run(20_000)
  let unit = unit_take_support.entered()
  let #(after, outs) =
    unit_take_support.take(state: unit, input: unit_input.MapEnded)
  let #(cleaned, cleanup) = left_by(state: unit)
  assert outs
    == list.append(cleanup, [
      out.ToCharacter(character_message.MapEnded(
        from: unit.address,
        report: final_report(state: cleaned),
      )),
    ])
  assert after.report_seq == unit.report_seq + 1
  assert after.stage == stage.Stopped
  let #(after, outs) =
    unit_take_support.take(
      state: unit_take_support.entering(),
      input: unit_input.MapEnded,
    )
  assert outs == [] as "an entering unit's map end is silent"
  assert after.stage == stage.Stopped
}

// ---- the stage matrix ----

/// What a kind of input does in each stage: `Alive` is taken `Entering` (its writes held for the
/// burst) and `Entered` and dropped `Ended`; `Always` is taken in every stage, as the host takes
/// it today; `Burst` only begins an `Entering` unit. The ends of the unit (`Leave`, `Left`, `MapEnded`,
/// `CharacterEnded`) are `unit_message_test`'s rows.
type Stages {
  Alive
  Always
  Burst
}

/// One row per kind of input: the input, how its stage rule reads, and what the leaf of the kind
/// does (`Entered`'s result, which the others are made from).
fn the_matrix() -> List(
  #(
    String,
    unit_input.Input,
    Stages,
    fn(unit_state.State) -> #(unit_state.State, List(Out)),
  ),
) {
  let unit_settings = unit_take_support.the_unit_settings()
  let now = world_entry_support.now()
  let #(revision, change, before) =
    a_bars_copy(state: unit_take_support.entered())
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
  let camp_asked = intent_unit.CampAsked(request: CampRequest(start: 1))
  [
    #(
      "the link's Client",
      unit_input.FromLink(message: unit_message.Client(
        seq: 4,
        intent: a_character_intent(),
      )),
      Alive,
      fn(unit: unit_state.State) {
        forward.forwarded(
          entered: unit,
          tables: world_entry_support.unit_settings().tables,
          now:,
          seq: 4,
          intent: a_character_intent(),
        )
      },
    ),
    #(
      "a camp request, which writes the countdown",
      unit_input.Intended(intent: intent_unit.Camping(camp: camp_asked)),
      Alive,
      fn(unit: unit_state.State) {
        let assert Ok(#(running, effects)) =
          camp.take(
            camp: unit.camp,
            asked: camp_asked,
            countdown_ms: unit_settings.camp_countdown_ms,
          )
          as "a camp request is answered"
        #(
          unit_state.State(..unit, camp: running),
          list.map(effects, fn(effect) {
            let assert camp.Write(frame:) = effect
              as "a request is only answered"
            out.Write(frame:)
          }),
        )
      },
    ),
    #(
      "a send",
      unit_input.Sent(
        address: unit_take_support.entered().address,
        sent: exchange.SentByKill(credit:),
      ),
      Alive,
      fn(unit: unit_state.State) {
        unit_sent.taken(
          entered: unit,
          unit_settings:,
          now:,
          address: unit.address,
          sent: exchange.SentByKill(credit:),
        )
      },
    ),
    #(
      "a timer",
      unit_input.TimerFired(timer: unit_input.StrikeTimer),
      Alive,
      fn(unit: unit_state.State) {
        unit_timer.fired(
          entered: unit,
          unit_settings:,
          now:,
          timer: unit_input.StrikeTimer,
        )
      },
    ),
    #(
      "a copy",
      from_character(unit_message.Copy(
        from: unit_take_support.the_character(),
        revision:,
        change:,
        before:,
      )),
      Always,
      fn(unit: unit_state.State) {
        copy_taken(state: unit, revision:, change:, before:)
      },
    ),
    #(
      "a report pull",
      from_character(unit_message.ReportNow(
        from: unit_take_support.the_character(),
        request: 6,
      )),
      Always,
      fn(unit: unit_state.State) { report.pulled(entered: unit, request: 6) },
    ),
    #(
      "a tell for the map",
      from_character(unit_message.TellMap(
        from: unit_take_support.the_character(),
        told: map_message.Released(unit_id: 8),
      )),
      Always,
      fn(unit: unit_state.State) {
        #(unit, [
          out.TellMap(
            request: connection_exchange.AskGame(
              exchange.TellMap(
                told: map_message.FromCharacter(map_message.Released(unit_id: 8)),
              ),
            ),
          ),
        ])
      },
    ),
    #(
      "a probe",
      from_character(unit_message.Probe(
        from: unit_take_support.the_character(),
        probe: 3,
      )),
      Always,
      fn(unit: unit_state.State) {
        #(unit, [
          out.ToCharacter(character_message.Faced(
            from: unit.address,
            probe: 3,
            facts: unit_state.facts_of(entered: unit, now:),
          )),
        ])
      },
    ),
    #(
      "a move the character bounced",
      from_character(unit_message.DepartureHeld(
        from: unit_take_support.the_character(),
        move: a_held_move(),
      )),
      Alive,
      fn(unit: unit_state.State) {
        #(unit_state.State(..unit, held_move: Some(a_held_move())), [
          out.StartTimer(timer: departures.timer, after_ms: 100),
        ])
      },
    ),
    #(
      "a begin",
      from_character(unit_message.Begin(
        from: unit_take_support.the_character(),
        block: [],
        quests: unit_take_support.loaded_quests(),
      )),
      Burst,
      fn(unit: unit_state.State) {
        with_the_standing_and_the_sprint(
          begun: unit_entry.begin(
            state: unit,
            from: unit_take_support.the_character(),
            block: [],
            unit_settings:,
            now:,
          ),
          unit_settings:,
          now:,
        )
      },
    ),
  ]
}

/// What `take` makes of a `Begin` that ends the entry: the burst, then the standing spells and
/// the sprint of the arrival.
fn with_the_standing_and_the_sprint(
  begun begun: #(unit_state.State, List(Out)),
  unit_settings unit_settings: UnitSettings,
  now now: Now,
) -> #(unit_state.State, List(Out)) {
  let #(unit, burst) = begun
  let #(unit, standing) =
    connection_casting.standing_changed(entered: unit, unit_settings:, now:)
  let #(unit, sprinting) =
    sprint_step.took(
      entered: unit,
      unit_settings:,
      now:,
      input: sprint_rule.Arrived(in_combat: False),
    )
  #(unit, list.flatten([burst, standing, sprinting]))
}

/// Each kind of input in each stage: an `Entering` unit changes its state as an entered one does
/// but holds what it writes for after the burst (`entry.holding`); an `Ended` unit drops what the
/// no input reaches (a client message, a send, a timer: `take` `while_alive` says why none does) with a
/// debug line, and still takes what the host took after a leave: the character's messages, `Left`
/// (the character is told the unit ended: the camp and the map change need it) and the end of the
/// map (the last report). A repeated `Left` or end of the map is taken the same way.
pub fn an_input_held_while_entering_writes_after_the_burst_and_is_dropped_after_the_end_test() -> Nil {
  use <- owned_test.run(60_000)
  list.each(the_matrix(), fn(row) {
    let #(kind, input, rule, leaf) = row
    list.each(stages, fn(name) {
      let unit = in_stage(stage: name)
      let reason = kind <> " while " <> name
      let taken = unit_take_support.take(state: unit, input:)
      let held = fn(result: #(unit_state.State, List(Out))) {
        unit_entry.holding(state: result.0, outs: result.1)
      }
      let expected = case rule, name {
        Alive, "ended" -> #(unit, [
          out.Log(
            level: LogDebug,
            text: "an input for a unit that has ended is dropped",
          ),
        ])
        Alive, _ | Always, _ -> held(leaf(unit))
        Burst, "entering" -> leaf(unit)
        Burst, _ ->
          unit_entry.begin(
            state: unit,
            from: unit_take_support.the_character(),
            block: [],
            unit_settings: unit_take_support.the_unit_settings(),
            now: world_entry_support.now(),
          )
      }
      assert taken == expected as reason
    })
  })
  // The camp's writes while entering wait for the burst, and come after it once begun.
  let #(waiting, at_once) =
    unit_take_support.take(
      state: unit_take_support.entering(),
      input: unit_input.Intended(
        intent: intent_unit.Camping(
          camp: intent_unit.CampAsked(request: CampRequest(start: 1)),
        ),
      ),
    )
  assert at_once == [] as "an entering unit writes nothing at once"
  let assert stage.Entering(held: [countdown], ..) = waiting.stage
    as "the 0x92 waits"
  assert countdown.message_id == 0x0092
  let #(_, burst) =
    unit_take_support.take(
      state: waiting,
      input: from_character(unit_message.Begin(
        from: unit_take_support.the_character(),
        block: [],
        quests: unit_take_support.loaded_quests(),
      )),
    )
  assert !list.contains(ids(outs: burst), 0x0092)
    as "the held 0x92 is not in the burst: the shell sends it after the burst and the character's frames of the entry"
  assert unit_entry.held(state: waiting) == [countdown]
    as "the unit's held frames are the 0x92, oldest first, for the shell to send after the burst"
}

// ---- the creatures the first terrain-ready report writes again ----

/// The unit id of the patrolling creature of the rows below (the creature of the recording that the area ability
/// missed), set apart from the player's own.
const patroller_unit = 449

/// A creature that patrols a route of mode 1 at 3 m a second: the route book it walks, its process after its start at
/// 1,417 ms and the news of its first picture, a create and its walk.
type Patroller {
  Patroller(book: store.Key, state: creature.State, news: List(PeerNews))
}

fn patroller() -> Patroller {
  let book =
    route_support.installed([
      route_support.plain(spawn: 1, mode: 1, speed: 3.0),
    ])
  let #(state, started) =
    creature.step(
      route_support.creature(
        book: Some(book),
        x: 0.0,
        unit_id: patroller_unit,
        origin_ms: 0,
        viewers: [1],
      ),
      support.input_at_ms(ms: 1417, event: step.OwnEvent(step.Started)),
    )
  Patroller(book:, state:, news: creature_news_support.snapshot_burst(started))
}

/// A unit that took the patroller's news at 1,417 ms while it was `Entering` and was begun at 2,408 ms: the unit as
/// begun and the frames its client was written by then, each with the time it was written at (the burst, then the
/// frames the entry held, which the shell writes after it).
fn begun_after_the_news(
  unit unit: unit_state.State,
  patroller patroller: Patroller,
) -> #(unit_state.State, List(#(Int, Frame))) {
  let entering =
    unit_take_support.with_news(
      state: unit,
      news: patroller.news,
      monotonic_ms: 1417,
    )
  let #(begun, burst) =
    unit_take_support.take_at(
      state: entering,
      input: from_character(unit_message.Begin(
        from: unit_take_support.the_character(),
        block: [],
        quests: unit_take_support.loaded_quests(),
      )),
      monotonic_ms: 2408,
    )
  #(
    begun,
    list.map(
      list.append(out.frames(outs: burst), unit_entry.held(state: entering)),
      fn(frame) { #(2408, frame) },
    ),
  )
}

fn terrain_ready() -> unit_input.Input {
  unit_input.Intended(
    intent: intent_unit.Moving(
      movement: intent_unit.TerrainReady(loaded: TerrainLoaded(world_zone_id: 2)),
    ),
  )
}

/// The 0x638 frames of the patroller among the outs, by the kind 0 each starts with.
fn patroller_frames(outs outs: List(Out)) -> List(Int) {
  list.filter_map(out.frames(outs:), fn(frame) {
    route_support.kind_5_of(frame:, unit_id: patroller_unit)
    |> result.map(fn(walk) { walk.0 })
  })
}

/// A patroller taken while the unit enters is written by the shell after the burst, and the client starts its walk
/// when it handles that frame, so it is behind the server's place by the time the frame waited (991 ms, about 3 m
/// here) for the whole stay. The stay's first 0xF2 writes it again from where the server holds it then.
pub fn a_patroller_taken_while_entering_is_where_the_server_puts_it_after_terrain_ready_test() -> Nil {
  use <- owned_test.run(60_000)
  let patroller = patroller()
  let #(begun, written) =
    begun_after_the_news(unit: unit_take_support.entering(), patroller:)
  assert list.any(written, fn(entry) {
    result.is_ok(route_support.kind_5_of(
      frame: entry.1,
      unit_id: patroller_unit,
    ))
  })
    as "the entry held the patroller's walk, which the client takes after the burst"
  let #(_, ready) =
    unit_take_support.take_at(
      state: begun,
      input: terrain_ready(),
      monotonic_ms: 6000,
    )
  assert patroller_frames(outs: ready) == [6000]
    as "the first 0xF2 writes the patroller's walk again at its own time"
  let written =
    list.append(
      written,
      list.map(out.frames(outs: ready), fn(frame) { #(6000, frame) }),
    )
  let server =
    start_place.x(creature_path.place_at(
      path: route_support.path_of(state: patroller.state),
      now_ms: 7000,
    ))
  let client =
    route_support.client_x_of(
      book: patroller.book,
      unit_id: patroller_unit,
      written:,
      client_ms: 7000,
    )
  assert float.absolute_value(client -. server) <=. 0.1
    as {
      "the client shows the patroller at "
      <> float.to_string(client)
      <> " m where the server holds it at "
      <> float.to_string(server)
      <> " m"
    }
}

/// What a 0xF2 or a zone change at 6,000 ms writes of the patroller, for each unit whose readiness the report finds:
/// one frame for a stay's first report, which a zone change before it does not use up, none for a report after it
/// and none for a placed unit whose readiness before the placement was ready.
pub fn a_later_terrain_ready_or_a_zone_change_frames_no_creature_again_test() -> Nil {
  use <- owned_test.run(60_000)
  let #(begun, _) =
    begun_after_the_news(
      unit: unit_take_support.entering(),
      patroller: patroller(),
    )
  let #(ready, _) =
    unit_take_support.take_at(
      state: begun,
      input: terrain_ready(),
      monotonic_ms: 6000,
    )
  let placed = fn(before) {
    unit_state.State(
      ..begun,
      readiness: readiness.Placed(echo_value: 1, before:),
    )
  }
  let zone_change =
    unit_input.Intended(intent: intent_unit.Moving(movement: a_zone_change()))
  let #(zoned, _) =
    unit_take_support.take_at(
      state: begun,
      input: zone_change,
      monotonic_ms: 6000,
    )
  list.each(
    [
      #("the first 0xF2 of the stay", begun, terrain_ready(), [6500]),
      #("a second 0xF2", ready, terrain_ready(), []),
      #("a zone change before the first 0xF2", begun, zone_change, []),
      #("the first 0xF2 after a zone change", zoned, terrain_ready(), [6500]),
      #(
        "a placed unit whose terrain was not ready",
        placed(readiness.ClientLoading),
        terrain_ready(),
        [6500],
      ),
      #(
        "a placed unit whose readiness before the placement was ready",
        placed(readiness.ClientReady),
        terrain_ready(),
        [],
      ),
    ],
    fn(row) {
      let #(name, unit, input, expected) = row
      let #(_, outs) =
        unit_take_support.take_at(state: unit, input:, monotonic_ms: 6500)
      assert patroller_frames(outs:) == expected
        as { name <> ": the kind 0 of each patroller frame it writes" }
    },
  )
}

/// A stay's first 0xF2 writes the creatures again, whichever way the unit came into the world: its first, at the
/// character's entry from the select screen, and the first of the stay a join from inside the world starts (the
/// readiness is `InWorldLoading` until it), and no second one of either does.
pub fn the_first_terrain_ready_of_each_stay_frames_the_creatures_again_test() -> Nil {
  use <- owned_test.run(60_000)
  list.each(
    [
      #("from play", ArrivesFromPlay, readiness.ClientLoading),
      #("from the world", ArrivesFromWorld, readiness.InWorldLoading),
    ],
    fn(row) {
      let #(name, arrival, loading) = row
      let #(begun, _) =
        begun_after_the_news(
          unit: unit_take_support.entering_by(arrival:),
          patroller: patroller(),
        )
      assert begun.readiness == loading
        as { name <> ": the readiness the stay starts in" }
      let #(ready, first) =
        unit_take_support.take_at(
          state: begun,
          input: terrain_ready(),
          monotonic_ms: 6000,
        )
      assert patroller_frames(outs: first) == [6000]
        as { name <> ": the stay's first 0xF2 frames the patroller" }
      let #(_, second) =
        unit_take_support.take_at(
          state: ready,
          input: terrain_ready(),
          monotonic_ms: 6500,
        )
      assert patroller_frames(outs: second) == []
        as { name <> ": its second frames none" }
    },
  )
}

// ---- the sender ----

/// The four messages a character sends, from a character the unit is not attached to, in each
/// stage a unit takes them in: no change and one debug line (Design 4.2a; the link's `Client`
/// names no character). `Begin` is the entry's own check (`unit_entry_test`) and is a row here
/// because the taker is the one function every message goes through.
pub fn a_message_from_an_unattached_character_is_dropped_by_the_unit_for_each_kind_test() -> Nil {
  use <- owned_test.run(20_000)
  let other = another_character()
  let #(revision, change, before) =
    a_bars_copy(state: unit_take_support.entered())
  let messages = [
    #("Copy", unit_message.Copy(from: other, revision:, change:, before:)),
    #("ReportNow", unit_message.ReportNow(from: other, request: 5)),
    #("Leave", unit_message.Leave(from: other)),
    #(
      "Begin",
      unit_message.Begin(
        from: other,
        block: [],
        quests: unit_take_support.loaded_quests(),
      ),
    ),
  ]
  list.each(messages, fn(row) {
    let #(kind, message) = row
    assert_dropped_in_each_stage(kind:, message:)
  })
}

/// A tell for the map from a character the unit is not attached to is dropped in each stage: no
/// change, one debug line, and no send to the map.
pub fn a_character_tell_from_a_stale_sender_is_dropped_by_the_unit_test() -> Nil {
  use <- owned_test.run(20_000)
  let said = Said(speaker: a_speaker(), line: a_line())
  list.each(character_tells(unit: unit_take_support.entered(), said:), fn(row) {
    let #(kind, told) = row
    assert_dropped_in_each_stage(
      kind:,
      message: unit_message.TellMap(from: another_character(), told:),
    )
  })
}

fn assert_dropped_in_each_stage(
  kind kind: String,
  message message: unit_message.CharacterMessage,
) -> Nil {
  list.each(stages, fn(name) {
    let unit = in_stage(stage: name)
    let #(after, outs) =
      unit_take_support.take(state: unit, input: from_character(message))
    assert only_a_debug_line(outs:) as { kind <> " while " <> name }
    assert after == unit as { kind <> " while " <> name }
  })
}

/// A copy of the shown title is taken as the other copies are (`unit_take`'s sender guard): one
/// from the attached character is applied and answered `Applied` for the title's kind and
/// revision, its frame held with the burst while the unit is entering, and taken after a leave as
/// the character's other messages are; one from a character the unit is not attached to is dropped in every stage. The
/// character's side of the guard is the `Applied` row of `character_rule_test`.
pub fn a_title_copy_is_taken_only_from_the_attached_character_test() -> Nil {
  use <- owned_test.run(30_000)
  let copy_from = fn(from) {
    unit_message.Copy(
      from:,
      revision: 1,
      change: copy.TitleChanged(title_id: 3),
      before: [],
    )
  }
  // From the attached character, while entered: the 0x189 and the tell, then Applied.
  let entered = unit_take_support.entered()
  let #(titled, outs) =
    unit_take_support.take(
      state: entered,
      input: from_character(copy_from(unit_take_support.the_character())),
    )
  assert ids(outs) == [0x0189] as "opcode.0x189 is written once"
  assert list.contains(
    outs,
    out.ToCharacter(message: character_message.Applied(
      from: entered.address,
      kind: copy.TitleKind,
      revision: 1,
    )),
  )
    as "and the character is answered Applied(from the unit's address, TitleKind, revision 1)"
  assert titled.unit.title_id == 3 as "and the unit holds the title"
  // From the attached character, while entering: the frame is held with the burst, the rest goes.
  let entering = unit_take_support.entering()
  let #(held, entering_outs) =
    unit_take_support.take(
      state: entering,
      input: from_character(copy_from(unit_take_support.the_character())),
    )
  assert ids(entering_outs) == [] as "an entering unit writes nothing at once"
  let assert stage.Entering(held: [frame], ..) = held.stage
    as "the 0x189 waits for the burst"
  assert frame.message_id == 0x0189
  // From the attached character, once ended: taken as the character's other messages are after
  // a leave (`an_input_held_while_entering_...`), so the character is answered `Applied`.
  let ended = unit_entry.ended(state: unit_take_support.entered())
  let #(still_ended, ended_outs) =
    unit_take_support.take(
      state: ended,
      input: from_character(copy_from(unit_take_support.the_character())),
    )
  assert still_ended.stage == stage.Ended && still_ended.unit.title_id == 3
    as "an ended unit takes the title copy and stays ended"
  assert list.contains(
    ended_outs,
    out.ToCharacter(message: character_message.Applied(
      from: ended.address,
      kind: copy.TitleKind,
      revision: 1,
    )),
  )
    as "and answers the character Applied for the title's kind and revision"
  // From a character the unit is not attached to: dropped in every stage.
  list.each(stages, fn(name) {
    let unit = in_stage(stage: name)
    let #(after, outs) =
      unit_take_support.take(
        state: unit,
        input: from_character(copy_from(another_character())),
      )
    assert only_a_debug_line(outs:)
      as { "a foreign title copy while " <> name <> " is a debug line" }
    assert after == unit as { "and changes nothing while " <> name }
  })
}

/// A report is answered in every stage, the camp's pull sends the leave and then the pull
/// (`save_step` `pull`), and the camp saves the report it gets; one from an unattached
/// character changes no report counter and is not answered (Design 4.4, 4.2a).
pub fn a_report_is_answered_in_every_stage_with_the_place_and_health_at_the_answer_test() -> Nil {
  use <- owned_test.run(20_000)
  let after_leave =
    unit_take_support.take(
      state: unit_take_support.entered(),
      input: from_character(
        unit_message.Leave(from: unit_take_support.the_character()),
      ),
    ).0
  let after_left =
    unit_take_support.take(state: after_leave, input: unit_input.Left).0
  let rows = [
    #("entering", unit_take_support.entering()),
    #("entered", unit_take_support.entered()),
    #("after the leave", after_leave),
  ]
  list.each(rows, fn(row) {
    let #(name, unit) = row
    let #(counted, _) = unit_state.reported(entered: unit)
    let #(after, outs) =
      unit_take_support.take(
        state: unit,
        input: from_character(unit_message.ReportNow(
          from: unit_take_support.the_character(),
          request: 7,
        )),
      )
    let assert [
      out.ToCharacter(character_message.Reported(from:, request:, report:)),
    ] = outs
      as { name <> ": the attached character's pull is answered" }
    assert from == unit.address as name
    assert request == 7 as name
    assert report.revision == unit.report_seq + 1 as name
    assert report.place == unit.entered_at as name
    assert after.report_seq == counted.report_seq as name
    let #(after, outs) =
      unit_take_support.take(
        state: unit,
        input: from_character(unit_message.ReportNow(
          from: another_character(),
          request: 8,
        )),
      )
    assert only_a_debug_line(outs:)
      as { name <> ": another character's pull is not answered" }
    assert after.report_seq == unit.report_seq
      as { name <> ": and raises no report counter" }
    assert after == unit as name
  })
  // After the map's answer the unit has stopped: a pull gets no answer, by contract, and the
  // unit's last message carried the final report.
  let #(_, outs) =
    unit_take_support.take(
      state: after_left,
      input: from_character(unit_message.ReportNow(
        from: unit_take_support.the_character(),
        request: 7,
      )),
    )
  assert outs == [] as "a pull after the unit's end gets no answer"
}

/// A copy from a character the unit is not attached to is dropped before its revision is read,
/// whatever it is: below, at or above the held one, with no panic and no `Applied` (the
/// attached character's copy at or below is a panic: `the_attached_characters_old_copy_ends_the_unit_process_test`).
pub fn an_old_characters_copy_is_dropped_before_its_revision_is_read_test() -> Nil {
  use <- owned_test.run(20_000)
  let unit = unit_take_support.entered()
  let held = unit.copies.revisions.bars
  let change =
    copy.BarsChanged(
      bars: copy.Bars(open_sets: [], held_tiers: [], held_amps: [], bar: []),
    )
  list.each([held - 1, held, held + 1], fn(revision) {
    let #(after, outs) =
      unit_take_support.take(
        state: unit,
        input: from_character(
          unit_message.Copy(
            from: another_character(),
            revision:,
            change:,
            before: [marked(message_id: 0x0169, mark: 3)],
          ),
        ),
      )
    assert only_a_debug_line(outs:)
      as "an old character's copy is a debug line: no frame, no Applied"
    assert after == unit as "and changes nothing"
  })
}

/// A copy of the attached character at or below the held revision is a panic: no sender gives the
/// unit one (`connection/copy` `applied`); the process that took it ends abnormally with the
/// panic's message. The `copies.take` row (`character_rule_test`) proves the classification, this
/// the enforcement.
pub fn the_attached_characters_old_copy_ends_the_unit_process_test() -> Nil {
  use <- owned_test.run(30_000)
  let unit = unit_take_support.entered()
  let held = unit.copies.revisions.bars
  list.each([held, held - 1], fn(revision) {
    let reason =
      ask_support.ended_running(fn() {
        let #(_, _) =
          unit_take_support.take(
            state: unit,
            input: from_character(
              unit_message.Copy(
                from: unit_take_support.the_character(),
                revision:,
                change: copy.BarsChanged(
                  bars: copy.Bars(
                    open_sets: [],
                    held_tiers: [],
                    held_amps: [],
                    bar: [],
                  ),
                ),
                before: [],
              ),
            ),
          )
        Nil
      })
    let message = ask_support.panic_message(ask_support.raised(reason))
    assert string.contains(
      message,
      "no sender gives a unit a copy that is not above it",
    )
      as "the process ended with the panic's message"
  })
}

/// A level whose bases the tables lack is a copy the unit cannot take: it ends the connection
/// with 0x036A reason 8 (`Out.End` with a notice), as `copied` did, and the unit is as it was. A
/// copy it can take has no end (`gear.describe`, `connection/copy`).
pub fn a_copy_the_unit_cannot_take_ends_the_connection_with_the_clients_reason_8_test() -> Nil {
  use <- owned_test.run(20_000)
  let unit = unit_take_support.entered()
  let #(revision, change, before) = a_copy_the_unit_cannot_take(state: unit)
  let assert Error(error) =
    connection_copy.applied(
      entered: unit,
      unit_settings: unit_take_support.the_unit_settings(),
      now: world_entry_support.now(),
      revision:,
      change:,
      before:,
    )
    as "the tables have no bases for level 100000"
  let #(after, outs) =
    unit_take_support.take(
      state: unit,
      input: from_character(unit_message.Copy(
        from: unit_take_support.the_character(),
        revision:,
        change:,
        before:,
      )),
    )
  assert outs
    == [
      failure_of(
        state: unit,
        text: gear.describe(error:),
        notice: Some(LostUserServer),
      ),
    ]
    as "the client is told reason 8 and the text is logged"
  assert after == stopped_by_a_failure(state: unit)
  let #(revision, change, before) = a_bars_copy(state: unit)
  let #(_, outs) =
    unit_take_support.take(
      state: unit,
      input: from_character(unit_message.Copy(
        from: unit_take_support.the_character(),
        revision:,
        change:,
        before:,
      )),
    )
  assert list.all(outs, fn(each) {
    case each {
      out.End(..) -> False
      out.Write(..)
      | out.TellMap(..)
      | out.TellMove(..)
      | out.StartTimer(..)
      | out.CancelTimer(..)
      | out.Log(..)
      | out.ToCharacter(..) -> True
    }
  })
    as "a copy it can take does not end the connection"
}

/// A unit that has reported four times and fails stands at the place it last was, with the
/// health a save keeps: its failure is its last message and carries that place as report 5, the
/// next number, and it has numbered the report as it stopped.
pub fn a_failing_unit_sends_unit_failed_with_the_report_it_stood_at_as_it_stopped_test() -> Nil {
  use <- owned_test.run(20_000)
  let unit = unit_state.State(..unit_take_support.entered(), report_seq: 4)
  let #(revision, change, before) = a_copy_the_unit_cannot_take(state: unit)
  let #(after, outs) =
    unit_take_support.take(
      state: unit,
      input: from_character(unit_message.Copy(
        from: unit_take_support.the_character(),
        revision:,
        change:,
        before:,
      )),
    )
  let assert [
    out.ToCharacter(message: character_message.UnitFailed(report:, from:, ..)),
  ] = outs
    as "the failure is the unit's one message"
  assert from == unit.address
  assert report
    == unit_report.Report(
      revision: 5,
      place: movement.place(state: unit.movement),
      health: Some(player_life.saved_health(life: unit.life)),
    )
    as "the report is the place the unit stood at and the health a save keeps, numbered after its last"
  assert after.report_seq == 5 && after.stage == stage.Stopped
    as "the unit numbered the report as it stopped"
}

/// What one out of the after leaves is, for the order row: the client frame's opcode, the
/// creature told its view of a cast ended, or the hidden set told to the map.
type Settled {
  FrameWritten(message_id: Int)
  CreatureViewEnded(unit_id: Int, cast_id: Int)
  SightChanged(hidden: List(Int))
}

fn settled_kind(out out: Out) -> Result(Settled, Nil) {
  case out {
    out.Write(frame:) -> Ok(FrameWritten(message_id: frame.message_id))
    out.TellMap(request: connection_exchange.AskGame(exchange.TellMap(told: map_message.TellCreature(
      unit_id:,
      payload: map_message.CastViewEnds(cast_id:),
      ..,
    )))) -> Ok(CreatureViewEnded(unit_id:, cast_id:))
    out.TellMap(request: connection_exchange.AskGame(exchange.TellMap(told: map_message.VisibilityChanged(
      hidden:,
      ..,
    )))) ->
      Ok(
        SightChanged(
          hidden: list.map(set.to_list(hidden), fn(each) { each.value }),
        ),
      )
    out.TellMap(..)
    | out.TellMove(..)
    | out.StartTimer(..)
    | out.CancelTimer(..)
    | out.Log(..)
    | out.ToCharacter(..)
    | out.End(..) -> Error(Nil)
  }
}

/// The order of the unit's after leaves (the host's `input_settled`): a hiding cast whose
/// persistence stopped holding ends with its frames, a creature told its view of that cast is
/// told it ended, and the sight, which the cast's stealth had hidden the player from, is
/// rechecked, in that order.
pub fn a_step_ends_with_the_casts_that_stopped_persisting_ended_each_creature_told_and_the_sight_rechecked_in_that_order_test() -> Nil {
  use <- owned_test.run(20_000)
  let entered = unit_take_support.entered()
  let unit_settings = unit_take_support.unit_settings_with_sight(unit: entered)
  let #(buff, hiding) =
    unit_take_support.hiding_past_its_persistence(unit: entered)
  // The unit is not in combat, so the cast's persistence has stopped holding.
  let #(after, outs) =
    unit_take.settled(
      state: hiding,
      unit_settings:,
      now: cast_support.at(ms: 1100),
    )
  assert list.filter_map(outs, settled_kind)
    == [
      FrameWritten(message_id: spell_failed.message_id),
      FrameWritten(message_id: 0x07FE),
      FrameWritten(message_id: unit_stealth.message_id),
      CreatureViewEnded(
        unit_id: unit_take_support.creature_told_of_the_cast,
        cast_id: buff,
      ),
      SightChanged(hidden: []),
    ]
    as "the cast ends (0x7f9 fails it, 0x7fe takes it out of the client's table and 0x8f5 shows the player out of stealth, as `cast_persistence_test` has it), then the creature is told the view ended, then the sight is rechecked: stealth left with the cast, so the hidden set is told empty"
  assert after.hidden == set.new()
    && !cast_state.stealthed(cast: after.cast)
    && dict.is_empty(after.cast.creature_told)
    as "the unit keeps what the leaves changed: the hidden set, the cast and what the creatures were told"
}

/// AMP 220 of Spellslinger names Spell4 57379 (`EldanAugmentation.spell4IdAugment`), which
/// stands while the AMP is held: the bars an AMP reset leaves no longer hold it, so it ends with
/// its 0x7fe (`opcode.0x7fe`).
pub fn a_standing_spell_of_a_removed_amp_ends_when_the_bars_change_test() -> Nil {
  use <- owned_test.run(20_000)
  let tables = fixture_tables.shared()
  let #(unit_start, _) =
    world_entry_support.start_inputs(class_id: 7, level: 50)
  let begun = unit_take_support.entered_as(class_id: 7, level: 50)
  let class_bar =
    limited_action_set_support.class_abilities_of(tables:, class_id: 7)
  let held =
    limited_action_set_support.saved_with_amps(
      tables:,
      class_id: 7,
      level: 50,
      amps: [#(0, 220)],
    )
  let #(left, _) =
    limited_action_set.reset(
      tiers: spell_tier.tiers(tables:),
      player: limited_action_set_support.player_of(
        tables:,
        class_id: 7,
        level: 50,
      ),
      saved: held,
      class_bar:,
      remaining: [],
    )
  let bars_changed = fn(unit: unit_state.State, saved) {
    unit_take_support.take(
      state: unit,
      input: from_character(
        unit_message.Copy(
          from: unit_start.character,
          revision: unit.copies.revisions.bars + 1,
          change: copy.BarsChanged(bars: limited_action_set.held_bars(
            saved:,
            class_bar:,
          )),
          before: [],
        ),
      ),
    )
  }
  let stands = fn(unit: unit_state.State) {
    dict.values(unit.cast.standing)
    |> list.any(fn(key) { key.spell4_id == 57_379 })
  }
  let #(holding, _) = bars_changed(begun, held)
  assert holding.copies.bars.held_amps == [EldanAugmentationId(220)]
    && stands(holding)
    as "the setup: the AMP is held and its spell stands"
  let #(after, outs) = bars_changed(holding, left)
  assert after.copies.bars.held_amps == [] && !stands(after)
    as "the spell of the removed AMP stands no more"
  assert list.contains(ids(outs:), 0x07FE) as "and the client is told it ended"
}

/// Creature2 35434, the Exile Soldier beacon of PathMission 1965: its `pathMissionIdSoldier`
/// is 1965 and it has no activate spell, so the client uses it with 0xb3.
const a_soldier_beacon = 35_434

/// A use is offered for a path mission of the character's path (`path_target.offers`) with no
/// quest objective for the unit: the Soldier's use of a Soldier beacon is told to the
/// character to count, and the Explorer's (path 3) is refused.
pub fn a_soldier_beacon_no_objective_counts_is_used_by_a_soldier_only_test() -> Nil {
  use <- owned_test.run(60_000)
  let unit = unit_take_support.entered()
  let assert ShownCreature(..) as creature =
    strike_support.foe_at(x: 0.0, z: 0.0)
  let beacon =
    ShownCreature(
      ..creature,
      creature_id: Creature2Id(a_soldier_beacon),
      path: creature_path.Standing(at: movement.place(unit.movement)),
    )
  let used_by = fn(path) {
    unit_take_support.take(
      state: unit_state.State(
        ..unit,
        shown: dict.from_list([#(5000, beacon)]),
        copies: copies.Copies(..unit.copies, path:),
      ),
      input: unit_input.Intended(
        intent: intent_unit.UnitActivated(activation: ClientActivateUnit(
          unit_id: 5000,
        )),
      ),
    ).1
  }
  let counted =
    list.filter_map(used_by(0), fn(sent) {
      case sent {
        out.ToCharacter(message: character_message.Event(
          event: character_message.Counted(event: objective_event.Used(
            target:,
            ..,
          )),
          ..,
        )) -> Ok(target.creature_id)
        _ -> Error(Nil)
      }
    })
  assert counted == [Creature2Id(a_soldier_beacon)]
    as "the Soldier's use is told to the character"
  let assert [out.Log(level: LogWarning, text:)] = used_by(3)
    as "the Explorer's use is logged and nothing else"
  assert string.contains(text, "not offered")
}
