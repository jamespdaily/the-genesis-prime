//// What a player's unit holds while it is in the world: the state the unit's rule takes and
//// returns, beside the character's (genesis_prime/character/character `State`); the connection's
//// status holds both.
////
//// ```
//// character.State                        unit/state.State
//// items, currencies, quests, chat, ...   position, life, picture of other units, casts, ...
////      ─ Copy(revision, change) ─▶ copies ─ Applied(revision) ─▶
//// ```
////
//// - The unit's own record is where it stands, its life, its properties and look, its picture
////   of the units its client shows, the casts it holds and starts, the changes other casts
////   hold on it, what it tells its map and the counters it numbers its moves and reports by.
//// - `copies` is what the unit applies of the character's values and holds with the revision
////   it applied each at (genesis_prime/unit/player/copies): the unit alone writes it, so it is the
////   unit's field, not the character's.
//// - `identity` is what the character is, which the unit reads and never changes in a stay.
////   The level is the unit's stat 10 and moves with the character's `Level` copy.
//// - `character` is the character the unit takes messages from (`unit/message.UnitStart`).
//// - The chat speaker is not kept: the line the unit writes for a speaker it sees
////   (genesis_prime/character/chat/chat `said`) reads the speaker's own fields, and from the player only
////   its map, its incarnation and its faction, which `address` and `identity` hold.
//// - `random` is the unit's own stream, from the seed of its start; the unit's draws take the
////   connection's stream.

import genesis_prime/character/message as character_message
import genesis_prime/data/message/unit_create_player.{type UnitCreatePlayer}
import genesis_prime/data/table/id.{type PublicEventObjectiveId}
import genesis_prime/data/table/loader/store as table_store
import genesis_prime/data/world/start_place.{type Place}
import genesis_prime/platform/address/map_id.{type MapId}
import genesis_prime/platform/address/unit_address.{type UnitAddress}
import genesis_prime/platform/random.{type Random}
import genesis_prime/platform/step/step.{type Now}
import genesis_prime/shared/combat/ability_charges
import genesis_prime/shared/creature/creature_route_book
import genesis_prime/shared/item/loadout.{type Loadout}
import genesis_prime/shared/item/look
import genesis_prime/shared/player/character_address.{type CharacterAddress}
import genesis_prime/shared/public_event/goals
import genesis_prime/shared/quest/quest_view.{type QuestView}
import genesis_prime/shared/quest/visibility.{type SightKey}
import genesis_prime/shared/spell/class_resource
import genesis_prime/shared/spell/ride
import genesis_prime/shared/spell/sprint
import genesis_prime/shared/unit/move_stamp
import genesis_prime/shared/unit/unit_carried
import genesis_prime/shared/unit/unit_facts
import genesis_prime/shared/unit/unit_fields
import genesis_prime/shared/unit/unit_properties
import genesis_prime/shared/unit/unit_report
import genesis_prime/unit/cast/state as cast_state
import genesis_prime/unit/combat_log_options
import genesis_prime/unit/life/player_control
import genesis_prime/unit/life/player_life
import genesis_prime/unit/movement/movement
import genesis_prime/unit/player/camp
import genesis_prime/unit/player/copies
import genesis_prime/unit/player/group_report
import genesis_prime/unit/readiness.{type Readiness}
import genesis_prime/unit/sight/facers
import genesis_prime/unit/sight/held_changes
import genesis_prime/unit/sight/player_address
import genesis_prime/unit/sight/shown
import genesis_prime/unit/spell/client_casts
import genesis_prime/unit/spell/strike
import genesis_prime/unit/stage.{type Stage, Entering}
import genesis_prime/unit/start.{
  type Identity, type UnitStart, ArrivesFromPlay, ArrivesFromWorld,
}
import genesis_prime/unit/summon/summoned_unit
import gleam/dict.{type Dict}
import gleam/list
import gleam/option.{type Option, None, Some}
import gleam/result
import gleam/set.{type Set}

/// The player's latest visit of a dungeon's entrance (genesis_prime/unit/movement/portal), a
/// stay inside a walked one or a click of a clicked one: its number, the portal's unit, and
/// whether the dialog it was shown is open.
pub type Visit {
  Visit(number: Int, unit_id: Int, open: Bool)
}

/// The throw that runs on the player (genesis_prime/unit/movement/step_on): the cast it
/// came by, the property changes the cast still holds, each by its source with the
/// monotonic time it ends, the next to end first, and the monotonic time the throw began.
pub type Throw {
  Throw(
    cast_id: Int,
    holds: List(#(Int, unit_properties.Source)),
    began_ms: Int,
  )
}

/// A player's unit in the world: the one process's state, which is one stay.
pub type State {
  State(
    /// The character the unit is attached to: the only sender of a character's message it
    /// takes.
    character: CharacterAddress,
    identity: Identity,
    /// The sequence number of the last 0x637 the unit's player's connection accepted and told:
    /// it counts for the connection's life, through a camp and the next entry, so a creature
    /// never takes a move of an earlier stay for a newer one
    /// (genesis_prime/unit/creature/creature_fight). The next unit starts at the last value.
    move_seq: Int,
    /// The number of the last report the unit gave the character
    /// (genesis_prime/shared/unit/unit_report), counted through a camp and the next entry so a
    /// report of an earlier stay is never above a newer one.
    report_seq: Int,
    /// The kinds of movement command already named in a log line as not relayed to other
    /// players.
    unrelayed_logged: Set(Int),
    /// The unit's random stream, from the seed of its start.
    random: Random,
    /// What the unit holds of the character's values it reads, each with the revision it was
    /// applied at (genesis_prime/unit/player/copies).
    copies: copies.Copies,
    entered_at: Place,
    address: UnitAddress,
    map: MapId,
    incarnation: Int,
    unit_id: Int,
    unit: UnitCreatePlayer,
    loadout: Loadout,
    clock_origin_ms: Int,
    /// The units whose clients see this one, each with its player's unit id as the map named
    /// them: the unit sends everything about its own unit to them.
    viewers: Dict(UnitAddress, player_address.Viewer),
    /// The units its own client shows (genesis_prime/unit/sight/shown).
    shown: shown.Picture,
    /// The health of each creature of `shown` as its owner's news last told
    /// (genesis_prime/unit/sight/shown `CreatureHealth`).
    creature_health: shown.Healths,
    /// The field units its client was sent (genesis_prime/shared/creature/field_unit), each
    /// with the unit id of the creature whose field it is. Nothing is read of one, so it is
    /// no unit of `shown`: it goes with its field's news or with its creature.
    field_units: Dict(Int, Int),
    /// The platforms its client shows that ride a path (genesis_prime/unit/sight/viewers), by unit id: each is
    /// told its path again at the client's first terrain-ready report.
    platforms: Dict(Int, creature_route_book.Platform),
    /// The units of the plots' buildings its client was sent, at the join
    /// (`map_message.Joined.buildings`) or since (`map_message.PlugsStood`). Nothing is read of
    /// one, so it is no unit of `shown`: only the map's `ObjectsUnseen` reaches it.
    buildings: Set(Int),
    /// The unit id the player's target is, which the client's last 0x0185 named and the
    /// picture showed: none when it holds none (genesis_prime/unit/sight/held_target).
    held_target: Option(Int),
    /// The unit id of the last player whose challenge to a duel the unit sent its client,
    /// which the player's yes and no name (genesis_prime/unit/player/duel).
    duel_challenger: Option(Int),
    /// The time from which a yes is no longer taken for a duel or a challenge that ended.
    duel_yes_from_ms: Option(Int),
    /// The unit id of the player this one is in a duel with, from its start to its end.
    duel_opponent: Option(Int),
    /// The pictured creatures that face each unit, derived from `shown`
    /// (genesis_prime/unit/sight/facers): every write of one unit of `shown` goes through
    /// `with_shown_unit_changed`; only the objects the sight inserts, which have no face, are
    /// written to `shown` without it.
    facers: facers.Facers,
    /// The casts the client holds that the unit must end (genesis_prime/unit/spell/client_casts).
    client_casts: client_casts.Casts,
    /// The units the map reported gone.
    gone: Set(Int),
    /// What the unit holds of the moves of the units it is sent: the sight of each and the
    /// chunks held for the map's notice of their generation (genesis_prime/shared/unit/move_stamp).
    viewing: move_stamp.Viewing,
    /// The ride this client shows of each other player, by the rider's unit id
    /// (genesis_prime/unit/sight/viewers).
    rides_shown: Dict(Int, ride.Seen),
    movement: movement.State,
    /// The combat log options the player's client sent: replaced by each of its 0xD5, 0x248
    /// and 0x249, and none until the first 0xD5 of the stay
    /// (genesis_prime/unit/combat_log_options).
    combat_log: combat_log_options.Options,
    readiness: Readiness,
    life: player_life.Life,
    properties: unit_properties.Properties,
    look: look.Look,
    /// The changes other players' casts hold on the unit, by caster
    /// (genesis_prime/unit/sight/held_changes).
    held: held_changes.Held,
    /// The crowd-control states creatures' strikes hold on the player, each with its timer
    /// (genesis_prime/unit/life/player_control).
    controls: player_control.State,
    resources: class_resource.Resources,
    /// The out-of-combat sprint (genesis_prime/shared/spell/sprint).
    sprint: sprint.State,
    camp: camp.Camp,
    cast: cast_state.State,
    strike: strike.State,
    /// The sight keys of the world that fail for the player, as the join named
    /// them and the unit's end-of-step check last told its map
    /// (genesis_prime/unit/sight/visibility_check).
    hidden: Set(SightKey),
    /// The place the player's departures terminal lands it at, from the end of its cast until
    /// the move begins (genesis_prime/shared/player/departures); none otherwise.
    departing: Option(Place),
    /// The latest visit of an entrance, `None` before the first and after a move ends one.
    visit: Option(Visit),
    /// The visits of this stay begun, the last one's number.
    visits: Int,
    /// The done objectives a lift waits for, as the map's event news told them
    /// (genesis_prime/data/world/dungeon).
    lift_goals_done: Set(PublicEventObjectiveId),
    /// The move the character bounced while it was paused, which the unit sends again when its
    /// departures timer fires (`DepartureHeld`); none otherwise.
    held_move: Option(character_message.Move),
    /// What the unit last told its group, and whether more waits
    /// (genesis_prime/unit/player/group_report).
    group_report: group_report.State,
    /// How many throws of a creature stepped on have begun in the stay, the last one's
    /// number, and the throw that runs (genesis_prime/unit/movement/step_on).
    throws: Int,
    throw: Option(Throw),
    /// The bots out and their steps (genesis_prime/unit/summon/summoned_unit).
    summoned: summoned_unit.State,
    /// Whether the character holds a bind point: the start's, and true from the character's
    /// `BindHeld` on. The cast reads it, since the Recall frame's button is shown, and so the
    /// Recall Ability item pressed, only with one (`lua.RecallFrame.RefreshDefaultCommand`).
    bind_held: Bool,
    /// Where the unit is in its entry (genesis_prime/unit/stage): `Entering` from its start
    /// until `Begin`, `Entered` while it plays, `Ended` once left.
    stage: Stage,
    /// The return place the character kept when the unit started (`UnitStart.return_place`).
    return_place: Option(Place),
    /// The goals of the public events the map told the unit of, as its client holds them
    /// (genesis_prime/shared/public_event/goals).
    goals: goals.Goals,
  )
}

/// What the unit takes beside its `UnitStart`: the map's answer to the join (the unit's
/// record with its unit id, the loadout, the address, the incarnation and the clock origin) and
/// what the unit's start works out from the tables, the gear and the saved health (the movement,
/// life, properties, look and class resources; genesis_prime/unit/entry `start`).
pub type Derived {
  Derived(
    map: MapId,
    address: UnitAddress,
    incarnation: Int,
    unit_id: Int,
    unit: UnitCreatePlayer,
    loadout: Loadout,
    clock_origin_ms: Int,
    movement: movement.State,
    life: player_life.Life,
    properties: unit_properties.Properties,
    look: look.Look,
    resources: class_resource.Resources,
  )
}

/// A unit that has just entered: attached to the character `start` names, with the identity,
/// the copies, the counters and the random stream it gives, the readiness its arrival leaves the
/// client in, and nothing else held: no viewers, no picture, no cast, no strike, no held
/// change, no camp and no departure.
pub fn new(start start: UnitStart, derived derived: Derived) -> State {
  State(
    character: start.character,
    identity: start.identity,
    move_seq: start.move_seq,
    report_seq: start.report_seq,
    unrelayed_logged: start.unrelayed_logged,
    random: random.new(seed: random.sub_seed(
      random: random.new(seed: start.seed),
      label: stream_label(stay: start.stay),
    )),
    copies: copies.entering(
      bars: start.bars,
      quests: start.quests,
      items: start.items,
      schematics: start.schematics,
      generic_unlocks: start.generic_unlocks,
      looks: start.looks,
      collected: start.collected,
      gear: start.gear,
      path: start.path,
      tradeskill_tiers: start.tradeskill_tiers,
      achievements: start.achievements,
      answered: 0,
      revisions: start.revisions,
    ),
    entered_at: start.place,
    address: derived.address,
    map: derived.map,
    incarnation: derived.incarnation,
    unit_id: derived.unit_id,
    unit: derived.unit,
    loadout: derived.loadout,
    clock_origin_ms: derived.clock_origin_ms,
    viewers: dict.new(),
    shown: dict.new(),
    creature_health: dict.new(),
    field_units: dict.new(),
    platforms: dict.new(),
    buildings: set.new(),
    held_target: None,
    duel_challenger: None,
    duel_yes_from_ms: None,
    duel_opponent: None,
    facers: facers.new(),
    client_casts: client_casts.new(),
    gone: set.new(),
    viewing: move_stamp.new(),
    rides_shown: dict.new(),
    movement: derived.movement,
    readiness: case start.arrival {
      ArrivesFromPlay -> readiness.ClientLoading
      ArrivesFromWorld -> readiness.InWorldLoading
    },
    life: derived.life,
    properties: derived.properties,
    look: derived.look,
    held: held_changes.new(),
    controls: player_control.new(),
    resources: derived.resources,
    sprint: sprint.starting(setting: start.sprint_setting),
    camp: camp.entering(camping: start.camping),
    cast: cast_state.State(..cast_state.new(), charges: start.charges),
    strike: strike.new(),
    hidden: start.hidden,
    departing: None,
    visit: None,
    lift_goals_done: set.new(),
    visits: 0,
    held_move: None,
    group_report: group_report.new(),
    throws: 0,
    throw: None,
    summoned: summoned_unit.new(),
    bind_held: start.bind_held,
    combat_log: combat_log_options.none,
    stage: Entering(held: [], life: []),
    return_place: start.return_place,
    goals: goals.none(),
  )
}

/// The units that see the player, each with what the player's copy holds of that
/// viewer (its unit id and the generation of its sight), in the order of their
/// addresses.
pub fn sorted_viewers(
  entered entered: State,
) -> List(#(UnitAddress, player_address.Viewer)) {
  unit_address.sorted_entries(entered.viewers)
}

/// The unit's level: its stat 10, 1 when it has none.
pub fn level_of(entered entered: State) -> Int {
  level_in(unit: entered.unit)
}

/// The level in a unit's record: its stat 10, 1 when it has none.
pub fn level_in(unit unit: UnitCreatePlayer) -> Int {
  unit_fields.stat(tail: unit.tail, stat_id: unit_fields.level_stat)
  |> result.unwrap(1)
}

/// The label of a unit's random stream under the connection's base seed: the connection's count
/// of unit starts, this one included, 64 bits (`UnitStart.stay`).
///
/// - The count, not the map's incarnation or the unit's address: those come from counters shared
///   by the node (the incarnation is `runtime.unique_id`), so a test that fixes its seeds got other
///   dice by what else had started first in the VM.
/// - Never twice on a node: a connection's base seed is its own (the live server draws it from the
///   operating system for each connection) and the connection never counts a start twice, so a
///   pair of base seed and stay names one stream.
/// - A server's choice: the client holds no rule for the server's random stream.
pub fn stream_label(stay stay: Int) -> BitArray {
  <<stay:size(64)>>
}

/// What the character's rules read of the unit at `now`: its picture, its life and its place
/// (genesis_prime/shared/unit/unit_facts `Facts`).
pub fn facts_of(entered entered: State, now now: Now) -> unit_facts.Facts {
  let in_sight =
    player_address.in_sight(viewers: entered.viewers, picture: entered.shown)
  shown.facts(
    picture: entered.shown,
    addresses: dict.map_values(in_sight, fn(_, found) { found.address }),
    life: entered.life,
    control: own_control(entered:),
    place: movement.place(state: entered.movement),
    own_unit_id: entered.unit_id,
    now_ms: now.monotonic_ms,
  )
}

/// What controls the player's own unit: whether the client moves it (the readiness holds
/// `ClientReady`) and each crowd control state it is held in, by its own casts and by
/// creatures' strikes. A creature's state holds the player like one of its own casts, also for
/// a sit: the client refuses a sit while the unit has any crowd control state with CCStates
/// flag 2, whoever put it there (the sit request 0x1403a0f80 asks `UnitHasCCStateFlag02`,
/// 0x14045e630).
pub fn own_control(entered entered: State) -> unit_facts.OwnControl {
  unit_facts.OwnControl(
    client_moves: entered.readiness == readiness.ClientReady,
    held_states: list.append(
      dict.values(entered.cast.restrictions)
        |> list.map(fn(held) { held.state }),
      player_control.states(state: entered.controls),
    ),
  )
}

/// The facts an event of the unit carries: its life and place, and its units only when the
/// player's quests count them (`quest_view.reads_units`), so a position that changes eight times a
/// second is not a copy of the whole picture each time.
pub fn event_facts_of(
  entered entered: State,
  tables tables: table_store.Tables,
  now now: Now,
) -> unit_facts.Facts {
  case
    quest_view.reads_units(view: entered.copies.quests.view, tables: tables)
  {
    True -> facts_of(entered:, now:)
    False -> own_facts_of(entered:)
  }
}

/// The facts of the player's own unit alone, with no unit of its picture: for a message whose
/// rule reads none, such as the two that come once for each prop of a plot.
pub fn own_facts_of(entered entered: State) -> unit_facts.Facts {
  unit_facts.Facts(
    units: dict.new(),
    life: player_life.own(life: entered.life),
    control: own_control(entered:),
    place: movement.place(state: entered.movement),
    own_unit_id: entered.unit_id,
  )
}

/// The unit with its report counter raised, and the report of the unit now: the place it stands
/// at and the health a save keeps.
pub fn reported(entered entered: State) -> #(State, unit_report.Report) {
  let revision = entered.report_seq + 1
  #(
    State(..entered, report_seq: revision),
    unit_report.Report(
      revision:,
      place: movement.place(state: entered.movement),
      health: Some(player_life.saved_health(life: entered.life)),
    ),
  )
}

/// What the unit leaves for the next stay: its counters, whether it is moving, its charges and
/// whether it is camping.
pub fn carried(entered entered: State) -> unit_carried.Carried {
  unit_carried.Carried(
    move_seq: entered.move_seq,
    report_seq: entered.report_seq,
    unrelayed_logged: entered.unrelayed_logged,
    sprint_setting: sprint.setting(state: entered.sprint),
    moving: movement.is_moving(state: entered.movement),
    charges: ability_charges.settled(book: entered.cast.charges),
    camping: camp.is_running(camp: entered.camp),
  )
}

/// The player's own unit and where it stands, which a creature that faces the player is
/// turned toward (genesis_prime/unit/sight/shown `pose_of`).
pub fn viewer(entered entered: State) -> shown.Viewer {
  shown.Viewer(
    unit_id: entered.unit_id,
    place: movement.place(state: entered.movement),
  )
}

/// The player's pictured creatures `unit_ids` holding the yaw their clients show at monotonic
/// time `now_ms` (genesis_prime/unit/sight/shown `with_resolved_ids`): called before a news
/// changes where a creature stands.
pub fn with_creatures_resolved(
  entered entered: State,
  unit_ids unit_ids: List(Int),
  now_ms now_ms: Int,
) -> State {
  State(
    ..entered,
    shown: shown.with_resolved_ids(
      picture: entered.shown,
      unit_ids:,
      now_ms:,
      viewer: viewer(entered:),
    ),
  )
}

/// The player's pictured creatures that face the unit `unit_id` holding the yaw their clients
/// show at monotonic time `now_ms`: called before a move changes where the unit stands.
pub fn with_facers_resolved(
  entered entered: State,
  unit_id unit_id: Int,
  now_ms now_ms: Int,
) -> State {
  case facers.facing(facers: entered.facers, unit_id:) {
    [] -> entered
    unit_ids -> with_creatures_resolved(entered:, unit_ids:, now_ms:)
  }
}

/// The unit with the picture changed by `change` at the unit `unit_id`, and the index of the
/// creatures that face each unit following the face that creature held before and holds after.
pub fn with_shown_unit_changed(
  entered entered: State,
  unit_id unit_id: Int,
  change change: fn(shown.Picture) -> shown.Picture,
) -> State {
  let picture = change(entered.shown)
  State(
    ..entered,
    shown: picture,
    facers: facers.changed(
      facers: entered.facers,
      creature_id: unit_id,
      was: shown.face_of(picture: entered.shown, unit_id:),
      now: shown.face_of(picture:, unit_id:),
    ),
  )
}

/// The quest view of a player in the world the cast and unit rules read quests through
/// (genesis_prime/shared/quest/quest_view): the unit's copy of the character's log.
pub fn quests_of(entered entered: State) -> QuestView {
  entered.copies.quests.view
}
