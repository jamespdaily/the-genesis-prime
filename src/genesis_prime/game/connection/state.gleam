//// What the game connection's rule keeps and the parts every flow of it shares
//// (genesis_prime/game/connection): the session and its status, the log lines,
//// the asks, the notice and every ending, the save of the player's place, and
//// the tells of news to the players who see the player.

import genesis_prime/character/message as character_message
import genesis_prime/client_connection.{
  type Bucket, type Link, type Request, AskStore, Asking, Done,
}
import genesis_prime/connection/encrypted_frame.{GameWrapper}
import genesis_prime/connection/frame.{type Frame}
import genesis_prime/game/character
import genesis_prime/game/character_ask.{
  type AfterLeave, type AfterSave, Playing,
}
import genesis_prime/game/character_rule
import genesis_prime/game/deadline_timer
import genesis_prime/game/held_tier
import genesis_prime/game/level_up
import genesis_prime/game/link as game_link
import genesis_prime/game/movement
import genesis_prime/game/objective
import genesis_prime/game/player_address
import genesis_prime/game/player_life
import genesis_prime/game/projector
import genesis_prime/game/shortcut_spell
import genesis_prime/game/shown
import genesis_prime/game/tutorial.{type Chain}
import genesis_prime/game/vendor.{type Vendors}
import genesis_prime/game/world_entry
import genesis_prime/game/zone_welcome.{type ZoneWelcomes}
import genesis_prime/game_settings.{type GameSettings}
import genesis_prime/hand_off.{type Holder}
import genesis_prime/link/message as link_message
import genesis_prime/map/message.{type Inbound} as map_message
import genesis_prime/message/disconnect_reason.{
  type DisconnectReason, LostUserServer,
}
import genesis_prime/shared/activate
import genesis_prime/shared/class_resource
import genesis_prime/shared/prerequisite.{type Prerequisite}
import genesis_prime/shared/quest_view.{type QuestView}
import genesis_prime/shared/server_proxy.{type ServerProxies}
import genesis_prime/shared/spell_plan
import genesis_prime/shared/spell_tier
import genesis_prime/shared/unit_fields
import genesis_prime/shared/unit_news
import genesis_prime/shared/unit_report
import genesis_prime/step.{
  type About, type ConnectionEffect, type Effect, type Now, type TimerId, About,
  CancelTimer, LogWarning, OwnEffect, StartTimer, TimerId, WatchId, Write,
}
import genesis_prime/store
import genesis_prime/table/loader/store as table_store
import genesis_prime/unit/message as unit_message
import genesis_prime/world_map/game_number.{type GameNumbers}
import genesis_prime/world_map/spawn_id.{type LoadedSpawns}
import genesis_prime/world_map/unit_address.{type UnitAddress}
import gleam/dict
import gleam/list
import gleam/option.{type Option, None, Some}
import gleam/result
import gleam/set.{type Set}

/// What every game connection is made with, at start.
pub type Settings {
  Settings(
    /// The realm's id: the hello's, and the character list's, which becomes
    /// the client's current realm when it plays a character (opcode.0x117).
    realm_id: Int,
    /// The number of characters the client's list is told the account may
    /// have; the Lua keeps it and nothing reads it (lua.Character.OnCharacterList).
    max_characters: Int,
    /// The game's own settings: the characters an account may have and the
    /// camp's countdown (genesis_prime/game_settings).
    game: GameSettings,
    /// The realm's name, the one a whisper's realm name must equal, compared
    /// without case, for the whisper to be for this realm (opcode.0x1d4).
    realm_name: String,
    /// The client's game tables, which a create request and the list's body
    /// visuals are read from.
    tables: table_store.Tables,
    /// How long an ask to the hand-off, Sessions or the store may take.
    ask_deadline_ms: Int,
    /// How fast the client may send its frames
    /// (`genesis_prime/client_connection.Bucket`).
    rate: Bucket,
    /// Each playable class's resource, from the content load
    /// (genesis_prime/content/class_resource), which a player entering the world
    /// starts with.
    class_resources: class_resource.Classes,
    /// The spells the server casts with a go of an ability where the client's
    /// tables link none, from the content load (genesis_prime/content/server_proxy),
    /// which the ability trees the cast rule reads hold (`plans_of`).
    server_proxies: ServerProxies,
    /// The Tutorial row each WorldZone shows when a player lands in it or walks into
    /// it, from the content load (genesis_prime/content/zone_welcome), which the
    /// client's zone reports send as 0x179 (genesis_prime/game/zone_welcome).
    zone_welcomes: ZoneWelcomes,
    /// The creatures that sell and what each sells, from the content load
    /// (genesis_prime/content/vendor), which a request to open a vendor's window is
    /// answered from (genesis_prime/game/interaction).
    vendors: Vendors,
    /// The numbers the server chose, from the content load
    /// (genesis_prime/content/game_number), of which a player entering the world
    /// reads its health regeneration (genesis_prime/game/player_life).
    numbers: GameNumbers,
    /// The loaded visibility prerequisites of each world, from the content load
    /// (genesis_prime/content/spawn `visibility`): the prerequisites the started
    /// spawns and sent objects of the world hide behind, which the connection checks
    /// for its player to tell the map what to hide (genesis_prime/game/visibility).
    visibility: dict.Dict(Int, List(Prerequisite)),
    /// The quests no creature gives, in the order each faction is given them, from the
    /// content load (genesis_prime/content/tutorial_quest): a character entering World
    /// 3460 and one whose server-completed chain quest is done is given the next
    /// (genesis_prime/game/tutorial).
    tutorial_chain: Chain,
    /// Where each of the training simulation's projectors puts a player, from the
    /// content load (genesis_prime/content/projector_landing): the cast's go reads it
    /// (genesis_prime/game/projector).
    projector_landings: projector.Landings,
    /// The objectives whose unit counts again when it is used again, from the content
    /// load (genesis_prime/content/spawn `reused_unit_objectives`): the other objectives that
    /// count a use of a unit or a cast at one count each unit once
    /// (genesis_prime/game/quest_log `used`).
    reused_unit_objectives: Set(Int),
    /// The stored spawn rows and the rows the server places, from the content load
    /// (genesis_prime/content/spawn `loaded_spawns`): what a saved quest's used objects are
    /// kept against at the load (genesis_prime/game/quest_log `without_lost_spawns`).
    loaded_spawns: LoadedSpawns,
    /// The scripted objectives that only an instance run or a PvP match can complete, from
    /// the content load (genesis_prime/content/objective_set, table `held_objective`): the
    /// settle leaves them open (genesis_prime/game/objective `stand_in_scripts`).
    held_objectives: Set(Int),
    /// The scripted objectives whose text asks only to reach a place, from the content load
    /// (genesis_prime/content/objective_set, table `arrival_objective`): the settle completes
    /// one when the player stands at a marker (genesis_prime/game/objective `script_of`).
    arrival_objectives: Set(Int),
    /// The scripted objectives whose real rule is a kill or a click, from the content load
    /// (genesis_prime/content/objective_set, tables `kill_objective` and `click_objective`): a
    /// kill or an activation of a creature of the objective's reward pane counts for one
    /// (genesis_prime/game/objective `counts`).
    script_rows: objective.ScriptRows,
  )
}

/// The ability trees the cast rule reads for the standing spells, every ability at tier 1: the
/// client's, with the server's Proxies planted into them (genesis_prime/shared/server_proxy). A
/// press reads `held_plans_of`.
pub fn plans_of(session session: Session) -> spell_plan.Plans {
  server_proxy.planted_into(
    plans: spell_plan.plans_with_later(session.settings.tables),
    proxies: session.settings.server_proxies,
  )
}

/// The ability trees a press reads for a player in the world: `plans_of`'s, with the plan of the
/// tier the player holds in the active set put under each ability they hold above tier 1
/// (genesis_prime/game/held_tier), then the server's Proxies planted into those plans.
pub fn held_plans_of(
  session session: Session,
  entered entered: world_entry.Entered,
) -> spell_plan.Plans {
  let tables = session.settings.tables
  server_proxy.planted_into(
    plans: held_tier.plans_of(
      plans: spell_plan.plans_with_later(tables),
      tier_plans: spell_plan.tier_plans(tables),
      tiers: spell_tier.tiers(tables),
      held: entered.copies.bars.held_tiers,
    ),
    proxies: session.settings.server_proxies,
  )
}

/// What the character's rules read of the unit of `entered` at `now`: its picture, its life
/// and its place (genesis_prime/game/shown `Facts`).
pub fn facts_of(
  entered entered: world_entry.Entered,
  now now: Now,
) -> shown.Facts {
  shown.facts(
    picture: entered.shown,
    life: entered.life,
    place: movement.place(state: entered.movement),
    now_ms: now.monotonic_ms,
  )
}

/// The facts an event of the unit carries: its life and place, and its units only when the
/// player's quests count them (`objective.reads_units`), so a position that changes eight times a
/// second is not a copy of the whole picture each time.
pub fn event_facts_of(
  session session: Session,
  entered entered: world_entry.Entered,
  now now: Now,
) -> shown.Facts {
  case
    objective.reads_units(
      view: entered.copies.quests.view,
      tables: session.settings.tables,
    )
  {
    True -> facts_of(entered:, now:)
    False ->
      shown.Facts(
        units: dict.new(),
        life: entered.life,
        place: movement.place(state: entered.movement),
      )
  }
}

/// The session with the unit's `Moved` event left for the character (`Session.to_character`): the
/// player's position, zone or terrain changed, so a marker or a visit may be reached.
pub fn moved(session session: Session, now now: Now) -> Session {
  case entered_of(session.status) {
    None -> session
    Some(entered) ->
      Session(
        ..session,
        to_character: list.append(session.to_character, [
          character_message.Event(
            from: entered.address,
            facts: event_facts_of(session:, entered:, now:),
            event: character_message.Moved,
          ),
        ]),
      )
  }
}

/// The quest view of a player in the world the cast and unit rules read quests through
/// (genesis_prime/shared/quest_view): the unit's copy of the character's log.
pub fn quests_of(entered entered: world_entry.Entered) -> QuestView {
  entered.copies.quests.view
}

/// The activate spells' plans and prerequisites the cast rule reads
/// (genesis_prime/shared/activate).
pub fn activations_of(session session: Session) -> activate.Activations {
  activate.activations(tables: session.settings.tables)
}

/// The plans of the spells the cast-a-spell objectives name
/// (genesis_prime/game/shortcut_spell).
pub fn shortcut_spells_of(
  session session: Session,
) -> shortcut_spell.Shortcuts {
  shortcut_spell.shortcuts(tables: session.settings.tables)
}

/// The plans of the level-up fanfares (genesis_prime/game/level_up).
pub fn level_ups_of(session session: Session) -> level_up.Fanfares {
  level_up.fanfares(tables: session.settings.tables)
}

/// What the link is made with, from the connection's settings.
pub fn link_settings(settings settings: Settings) -> game_link.Settings {
  game_link.Settings(
    realm_id: settings.realm_id,
    max_characters: settings.max_characters,
    character_slots: settings.game.character_slots,
    tables: settings.tables,
    starting_credits: settings.numbers.starting_credits,
    ask_deadline_ms: settings.ask_deadline_ms,
  )
}

/// What an accepted connection keeps.
pub type Session {
  Session(
    settings: Settings,
    link: Link,
    /// Bytes of a frame not yet whole, and whole frames not yet taken while
    /// an ask is out.
    pending: BitArray,
    /// The link's rule state: its stage, the cipher the connection's frames are
    /// read and written under, and the unhandled-message log
    /// (genesis_prime/game/link). `game_link.playing` holds exactly when `status` is not
    /// `NotPlaying`; the delivery of `Start`, `ToSelect`, `Refused` and `Ended` is the
    /// one place that changes both.
    linking: game_link.State,
    /// What the rest sent the link while its step ran, oldest first: the host
    /// delivers each at once, after that step's effects and before the next input
    /// (`genesis_prime/game/connection/link_host`).
    to_link: List(link_message.Message),
    /// What the unit told the character while the connection's step ran, oldest first: the host
    /// takes each at once, after that step's effects (genesis_prime/game/connection/character
    /// `delivered`). The unit's modules that the character's copies reach cannot call the
    /// character, so they leave their event here.
    to_character: List(character_message.Message),
    /// The kinds of movement command already named in a log line as not
    /// relayed to other players on this connection.
    unrelayed_logged: Set(Int),
    /// The ids of the chat channel types already logged as unhandled on this
    /// connection (`chat.Unhandled`): once for each.
    unhandled_channels_logged: Set(Int),
    /// The WorldZone ids already logged as having no row on this connection.
    unknown_zones_logged: Set(Int),
    /// The number of the next whisper the connection's players make: it counts
    /// for the connection's life, so a reply to a whisper of an earlier stay in
    /// the world never meets a new whisper (genesis_prime/game/chat).
    next_whisper: Int,
    /// The sequence number of the last 0x637 the connection accepted and told: it
    /// counts for the connection's life, through a camp and the next entry, so a
    /// creature never takes a move of an earlier stay for a newer one
    /// (genesis_prime/world_map/creature_fight).
    move_seq: Int,
    /// Starts and ends the player's standing spells to what the held AMPs want
    /// (genesis_prime/game/connection/casting `standing_changed`): the copy of the bars that
    /// changes them calls it, and the cast module is above the modules that copy.
    standing: fn(Session, Now) ->
      #(Session, List(Effect(ConnectionEffect(Request)))),
    /// The unit's leave (genesis_prime/game/connection/leave `left`), which the character's
    /// `ToUnit(Leave)` carries out: the leave's module imports the cast module, which imports the
    /// character's host.
    unit_leaves: fn(Session, Now, world_entry.Entered) ->
      #(Session, world_entry.Entered, List(Effect(ConnectionEffect(Request)))),
    /// The number of the last report the player's unit gave the character
    /// (genesis_prime/shared/unit_report): it counts for the connection's life, through a camp
    /// and the next entry, so a report of an earlier stay is never above a newer one.
    report_seq: Int,
    /// What reached the connection while an ask was out whose answer returns it
    /// to the world (`holds_map_messages`), oldest first: what other processes
    /// sent to a unit and the connection's own timers that fired. Each is taken,
    /// in this order, once the answer returns the connection there
    /// (genesis_prime/game/connection `unit_sent`, `timer_fired`).
    held: List(Held),
    /// Whether the link paused the character (`Pause`) while it claims the account again
    /// with the player in the world: the stay's timers are cancelled, and what other
    /// processes send for the stay and the connection's other timers are held, until
    /// `Resume`. Only a player in the world is paused.
    paused: Bool,
    status: Status,
  )
}

/// What the connection holds until an ask returns it to the world.
pub type Held {
  /// What another process sent to the unit `address`.
  HeldSend(address: UnitAddress, sent: client_connection.StaySent)
  /// A timer of the connection that fired during the wait.
  HeldTimer(timer: TimerId)
}

/// The rest's one status: what the connection holds of a player.
pub type Status {
  /// No player: the link holds the connection (`game_link.stage`).
  NotPlaying
  /// The client asked to play a character, or its dead player chose the
  /// Holocrypt (`from`); world entry asks the store, then the map, or the map
  /// alone for the Holocrypt. A refusal hands the client back to a new character
  /// select, after 0x0594 when it came from the world.
  EnteringWorld(holder: Holder, entry: world_entry.State, from: EntryFrom)
  /// The player is in the world, in `entered`'s map, which the connection
  /// watches (`map_watch`).
  InWorld(holder: Holder, entered: world_entry.Entered)
  /// The player is in the world and its map's run is asked to start a creature
  /// for a development command (`world_map/map_message.Summon`, genesis_prime/game/dev_command),
  /// whose answer is awaited with the client's frames held. The player's place is
  /// not saved yet, so a connection that ends in this status saves it as one in
  /// `InWorld` does; the shell takes no other input during the ask, so the
  /// creature's news of its unit waits until the status is `InWorld` again.
  Summoning(holder: Holder, entered: world_entry.Entered)
  /// The player is in the world and the store is asked to move the items of the player's
  /// 0x182, 0x17D or 0x149, or to delete an item that ran out (the character's ask,
  /// genesis_prime/game/character_ask `MovingItem`, which `entered.character.asking` holds), whose
  /// answer is awaited with the client's frames held. The player's place is not saved yet, so a
  /// connection that ends in this status saves it as one in `InWorld` does; the held items in
  /// `entered` are the ones before the move, which the answer replaces.
  MovingItem(holder: Holder, entered: world_entry.Entered)
  /// The player is in the world and the store is asked to save the spend of the charge the unit
  /// predicted at the player's 0x943 (the character's ask, genesis_prime/game/character_ask
  /// `Spending`, which `entered.character.asking` holds), whose answer is awaited with the
  /// client's frames held. The cast was started and shown at the press. The player's place is
  /// not saved yet, so a connection that ends in this status saves it as one in `InWorld` does.
  Spending(holder: Holder, entered: world_entry.Entered)
  /// The player is in the world and the store is asked to take the price of the buy the
  /// player's 0xBE or 0xBB made, or of the items a development command gives, and to add its
  /// items (`character_ask.Buying`), whose answer is awaited with the client's frames held. The
  /// player's place is not saved yet, so a connection that ends in this status saves it as one in
  /// `InWorld` does; the held items and credits in `entered` are the ones before the buy, which
  /// the answer replaces.
  Buying(holder: Holder, entered: world_entry.Entered)
  /// The player is in the world and the store is asked to take the items the sale the player's
  /// 0x166 or 0x167 made sells and to pay for them (`character_ask.Selling`), whose answer is
  /// awaited with the client's frames held. The player's place is not saved yet, so a connection
  /// that ends in this status saves it as one in `InWorld` does; the held items, credits and
  /// buyback list in `entered` are the ones before the sale, which the answer replaces.
  Selling(holder: Holder, entered: world_entry.Entered)
  /// The player is in the world and the store is asked to set a currency's total for the
  /// development command `!currency` (`character_ask.Granting`), whose answer is awaited with the
  /// client's frames held. The player's place is not saved yet, so a connection that ends in this
  /// status saves it as one in `InWorld` does; the currencies in `entered` are the ones before
  /// the command, which the answer replaces.
  Granting(holder: Holder, entered: world_entry.Entered)
  /// The player is in the world and the store is asked to complete the quest the player's
  /// 0x35D turned in and to give its rewards (the character's ask, genesis_prime/game/
  /// character_ask `TurningIn`, which `entered.character.asking` holds), whose answer is awaited
  /// with the client's frames held. The store's request saves the place with the turn-in, so a
  /// connection that ends in this status saves nothing more (a later save would carry the quest
  /// log and experience from before the turn-in); the quest log, items, credits and experience
  /// in `entered` are the ones before the turn-in, which the answer replaces.
  TurningIn(holder: Holder, entered: world_entry.Entered)
  /// The store is asked to save where the player stands, and its answer is
  /// awaited; what follows it is in `entered.character.asking` (`after_save`). A connection
  /// in this status ends without a second save: the save out is the one its end waits for.
  SavingPlace(holder: Holder, entered: world_entry.Entered)
  /// The map's run is asked to take the player out (`world_map/map_message.Leave`), and its
  /// answer is awaited. A connection in this status ends without a save, and the map
  /// drops a player whose connection ends. The camp's place is saved before the ask;
  /// a move to another place (`JoinAt`) saves nothing, so the next login finds the
  /// last save. `then` says what follows `Left`.
  LeavingMap(holder: Holder, entered: world_entry.Entered, then: AfterLeave)
}

/// What the one status that waits will hold (the Design of #1483, 4.9): `Waiting` replaces the
/// ten statuses of an ask out (`EnteringWorld`, `Summoning`, `MovingItem`, `Spending`, `Buying`,
/// `Granting`, `Selling`, `TurningIn`, `SavingPlace`, `LeavingMap`), each of which every status
/// list (`holds_map_messages`, `holds_timer`, `saves_the_place`, `with_entered`,
/// `holds_a_player`, `standing`, `asking`) named, so a status missing from one was a bug of its
/// own. The held list (`Session.held`, `Held`) and `Standing`'s `Busy` go with them: while an ask
/// is out the shell's selective receive takes no message but the answer, and what arrived is
/// taken after it in arrival order.
///
/// ```
/// Status   NotPlaying | InWorld(holder, entered) | Waiting(holder, waiting)
/// Waiting  Asked(entered)         the character holds the player and has an ask out:
///                                 `entered.character.asking` is its kind (TurningIn, SavingPlace,
///                                 MovingItem, Buying, Selling, Granting, Spending, Summoning,
///                                 LeavingMap), and `character_ask.end_saves` says whether an end
///                                 of the connection saves the place meanwhile
///          Entering(entry, from)  no player is held yet, or the old one is gone: world entry's
///                                 own state waits for the store (`character_ask.Loading`) or
///                                 the map (`character_ask.Joining`)
/// ```
pub type Waiting {
  /// The character's ask is out (`entered.character.asking`).
  Asked(entered: world_entry.Entered)
  /// World entry's ask is out: a play's load, fill and join, or a map change's join.
  Entering(entry: world_entry.State, from: EntryFrom)
}

/// Where an entry into the world started, for what its refusal does.
pub type EntryFrom {
  /// A play in character select: the refusal is 0x0162 and the list again.
  FromCharacterSelect
  /// The Holocrypt, with the client still in the world: the refusal is 0x0594,
  /// as the camp's leave writes, then a new character select.
  FromInWorld
}

/// The watch on the player's map, open while the player is in the world.
pub const map_watch = WatchId(2)

/// The timer that saves the player's place every `movement.save_period_ms`
/// while the player is in the world.
pub const save_timer = TimerId(2)

/// The timer that fires at the next daily quest reset while the player is in the
/// world (genesis_prime/game/quest_log `reset_due`).
pub const quest_reset_timer = TimerId(10)

/// The timer that fires when the earliest running quest's time limit runs out while
/// the player is in the world (genesis_prime/game/quest_log `next_deadline`).
pub const quest_deadline_timer = TimerId(11)

/// The timer that fires when the earliest moment a held timed item runs out comes, while the
/// player is in the world (genesis_prime/game/item_expiry `next_deadline`).
pub const item_expiry_timer = TimerId(13)

/// The timers the player's stay in the world runs, which the claim made again and the leaving
/// of the world cancel and the claim starts again.
const stay_timers = [
  save_timer,
  quest_reset_timer,
  quest_deadline_timer,
  item_expiry_timer,
]

/// The player and its holder when the character is in the world, `None` for every other
/// status: the one place the statuses are listed to pick out `InWorld`.
pub fn in_the_world(
  status status: Status,
) -> Option(#(Holder, world_entry.Entered)) {
  case status {
    InWorld(holder:, entered:) -> Some(#(holder, entered))
    NotPlaying
    | EnteringWorld(..)
    | Summoning(..)
    | MovingItem(..)
    | Spending(..)
    | Buying(..)
    | Granting(..)
    | Selling(..)
    | TurningIn(..)
    | SavingPlace(..)
    | LeavingMap(..) -> None
  }
}

/// The effects that cancel each of the stay's timers.
pub fn stay_timers_cancelled() -> List(Effect(ConnectionEffect(Request))) {
  list.map(stay_timers, fn(timer) { OwnEffect(CancelTimer(timer:)) })
}

/// The effect that carries out a move of the deadline timer `timer`
/// (genesis_prime/game/deadline_timer `moved`).
pub fn deadline_timer_move(
  timer timer: TimerId,
  move move: deadline_timer.DeadlineTimer,
) -> Effect(ConnectionEffect(Request)) {
  case move {
    deadline_timer.StartDeadlineTimer(after_ms:) ->
      OwnEffect(StartTimer(timer:, after_ms:))
    deadline_timer.CancelDeadlineTimer -> OwnEffect(CancelTimer(timer:))
  }
}

/// A message in the game wrapper under the cipher the connection holds.
pub fn to_client(
  session session: Session,
  inner inner: Frame,
) -> Effect(ConnectionEffect(Request)) {
  OwnEffect(
    Write(client_connection.wrapped(
      GameWrapper,
      inner,
      game_link.cipher(session.linking),
    )),
  )
}

/// Where the connection stands when a message of the client's reaches the player's
/// rules: what the message's feature needs of the status.
pub type Standing {
  /// The link holds the connection: no player is in the world.
  NoPlayer
  /// The player is in the world.
  Present(holder: Holder, entered: world_entry.Entered)
  /// The player is in the world and Sessions ended: the link waits on the claim timer with the
  /// character paused (`Session.paused`). A frame ends the connection; a departures timer starts
  /// again and the server's quest completion waits, so neither asks while the claim is out.
  Paused(holder: Holder, entered: world_entry.Entered)
  /// An ask is out, so no frame is taken: `text` is why that frame ends the connection.
  Busy(text: String)
}

pub fn standing(session: Session) -> Standing {
  case session.status {
    InWorld(holder:, entered:) if session.paused -> Paused(holder:, entered:)
    InWorld(holder:, entered:) -> Present(holder:, entered:)
    NotPlaying -> NoPlayer
    EnteringWorld(..)
    | Summoning(..)
    | MovingItem(..)
    | Spending(..)
    | Buying(..)
    | Granting(..)
    | Selling(..)
    | TurningIn(..)
    | SavingPlace(..)
    | LeavingMap(..) -> Busy(text: "a frame was taken while an ask was out")
  }
}

/// A message the table routes to a feature at a stage that feature cannot
/// take it in: a bug of the table, so the connection ends.
pub fn misrouted(
  session session: Session,
  now now: Now,
  inner inner: Frame,
) -> client_connection.Handled(Session) {
  end_for(session:, now:, text: game_link.misrouted_text(inner:))
}

/// The units that see the player, each with what the player's copy holds of that
/// viewer (its unit id and the generation of its sight), in the order of their
/// addresses.
pub fn sorted_viewers(
  entered entered: world_entry.Entered,
) -> List(#(UnitAddress, player_address.Viewer)) {
  unit_address.sorted_entries(entered.viewers)
}

/// The player's level: its unit's stat 10, 1 when it has none.
pub fn level_of(entered entered: world_entry.Entered) -> Int {
  unit_fields.stat(tail: entered.unit.tail, stat_id: unit_fields.level_stat)
  |> result.unwrap(1)
}

/// Makes the connection's next ask, after the effects `before`, with the
/// settings' deadline.
pub fn ask(
  session session: Session,
  now now: Now,
  request request: Request,
  before before: List(Effect(ConnectionEffect(Request))),
) -> client_connection.Handled(Session) {
  ask_within(
    session:,
    now:,
    request:,
    before:,
    within_ms: session.settings.ask_deadline_ms,
  )
}

/// Makes the connection's next ask, after the effects `before`, which gets
/// `within_ms` from the time of the input to be answered.
fn ask_within(
  session session: Session,
  now now: Now,
  request request: Request,
  before before: List(Effect(ConnectionEffect(Request))),
  within_ms within_ms: Int,
) -> client_connection.Handled(Session) {
  let #(link, made) =
    client_connection.ask(session.link, now:, deadline_ms: within_ms, request:)
  Asking(Session(..session, link:), before, made)
}

/// The player the client holds in this connection's world, with its account's
/// holder, while it holds one where a send is taken: the player in the world, also while
/// the link waits on the claim timer with the character paused, since the client still holds
/// the world. A claim with its ask out, a save and a leave take no send.
pub fn held_in_the_world(
  session: Session,
) -> Option(#(Holder, world_entry.Entered)) {
  case session.status {
    InWorld(holder:, entered:) ->
      case game_link.claim_asked(session.linking) {
        True -> None
        False -> Some(#(holder, entered))
      }
    NotPlaying
    | EnteringWorld(..)
    | Summoning(..)
    | MovingItem(..)
    | Spending(..)
    | Buying(..)
    | Granting(..)
    | Selling(..)
    | TurningIn(..)
    | SavingPlace(..)
    | LeavingMap(..) -> None
  }
}

/// Whether the session is one whose answer returns the connection to the world: a
/// summon, an item move, a purchase, a sale, a currency set, a quest turn-in, the
/// periodic place save, or the claim made again with the player in the world while its ask is
/// out (`game_link.claim_asked`). What other processes send for a stay meanwhile, and the
/// connection's own timers that fire, are held, not dropped. A save before leaving or
/// camping is not one: its stay ends, and the timers of the stay were cancelled with it.
/// Nor is a claim made again from character select, which holds no player.
pub fn holds_map_messages(session: Session) -> Bool {
  case session.status {
    InWorld(..) -> session.paused && game_link.claim_asked(session.linking)
    Summoning(..)
    | MovingItem(..)
    | Spending(..)
    | Buying(..)
    | Granting(..)
    | Selling(..)
    | TurningIn(..) -> True
    SavingPlace(entered:, ..) -> after_save(entered:) == Playing
    NotPlaying | EnteringWorld(..) | LeavingMap(..) -> False
  }
}

/// What follows the player's place save that is out: the character's ask says.
pub fn after_save(entered entered: world_entry.Entered) -> AfterSave {
  case option.then(entered.character.asking, character_ask.saved_then) {
    Some(then) -> then
    None ->
      panic as "a connection saves the place only with the character's save out"
  }
}

/// Whether a firing of the connection's own `timer` is held in `session`, as a message
/// for a stay is (`holds_map_messages`). The pause cancelled the save, quest reset, quest
/// deadline and item expiry timers (`stay_timers`) and `Resume` starts them again, so a
/// firing of one of them while paused is not held: it is a bug (`stay_timer_fired_paused`).
/// While the claim waits on its timer no timer is held.
pub fn holds_timer(session session: Session, timer timer: TimerId) -> Bool {
  holds_map_messages(session) && !stay_timer_fired_paused(session:, timer:)
}

/// Whether `timer` is one of the stay's timers firing while the character is paused: the
/// pause cancelled them, so it never fires.
pub fn stay_timer_fired_paused(
  session session: Session,
  timer timer: TimerId,
) -> Bool {
  session.paused && list.contains(stay_timers, timer)
}

/// Whether the status is one whose ask saves the player's place itself: a quest
/// turn-in, whose request holds the place, and the periodic place save. A save
/// timer that fires during such a wait has nothing to add.
pub fn saves_the_place(status: Status) -> Bool {
  case status {
    TurningIn(..) -> True
    SavingPlace(entered:, ..) -> after_save(entered:) == Playing
    Summoning(..)
    | MovingItem(..)
    | Spending(..)
    | Buying(..)
    | Granting(..)
    | Selling(..)
    | InWorld(..)
    | NotPlaying
    | EnteringWorld(..)
    | LeavingMap(..) -> False
  }
}

/// The tell of `news` about the player's own unit to the run of its map, which relays it
/// to each player whose relation with this one relays, in the map's order
/// (genesis_prime/world_map/map `PlayerBroadcast`): the owner tells no viewer itself.
pub fn broadcast(
  entered entered: world_entry.Entered,
  news news: unit_news.News,
) -> Effect(ConnectionEffect(Request)) {
  tells_the_map(
    entered:,
    request: client_connection.TellBroadcast(
      unit: entered.address,
      news: unit_news.PeerNews(unit_id: entered.unit_id, news:),
    ),
  )
}

/// The tell of `landing` to the run of the player's map, for the unit `to`: what the
/// player's cast lands on that player, or its answer to one. The map admits it by the kind's checks and relays it to `to`
/// (genesis_prime/world_map/map `TellLanding`), in the order this connection told it
/// beside its broadcasts; the player tells no other player itself.
pub fn tells_the_landing(
  entered entered: world_entry.Entered,
  to to: UnitAddress,
  landing landing: map_message.Landing,
) -> Effect(ConnectionEffect(Request)) {
  tells_the_map(
    entered:,
    request: client_connection.TellLanding(unit: entered.address, to:, landing:),
  )
}

/// The tell of `request` to the run of the player's map, which no answer follows
/// (`step.Tell`): the player's move, its readiness or its stealth, each of which the
/// map takes in the order this connection sent it.
pub fn tells_the_map(
  entered entered: world_entry.Entered,
  request request: Request,
) -> Effect(ConnectionEffect(Request)) {
  OwnEffect(step.Tell(
    to: step.Map(map: entered.map, incarnation: entered.incarnation),
    request:,
  ))
}

/// The tell of `payload` to the creature `unit_id` of life `life`, which no answer
/// follows (`step.Tell`): sent to the run of the player's map with the unit address the
/// player entered as, for the map to admit and pass on to the creature
/// (genesis_prime/world_map/map `TellCreature`). A connection tells a creature only
/// through its map, so a creature hears about a player from one sender in one order.
pub fn tells_the_creature(
  entered entered: world_entry.Entered,
  unit_id unit_id: Int,
  life life: Int,
  payload payload: Inbound,
) -> Effect(ConnectionEffect(Request)) {
  tells_the_map(
    entered:,
    request: client_connection.TellCreature(
      from: entered.address,
      unit_id:,
      life:,
      payload:,
    ),
  )
}

/// The session with the player it holds in the world changed by `change`: the
/// player in the world, where a send is taken. A status that takes no send, since the
/// shell takes none while an ask is out, or that holds no player in the world, is as it
/// was.
pub fn with_entered(
  session session: Session,
  change change: fn(world_entry.Entered) -> world_entry.Entered,
) -> Session {
  case session.status {
    InWorld(..) -> with_entered_in_any_status(session:, change:)
    NotPlaying
    | EnteringWorld(..)
    | Summoning(..)
    | MovingItem(..)
    | Spending(..)
    | Buying(..)
    | Granting(..)
    | Selling(..)
    | TurningIn(..)
    | SavingPlace(..)
    | LeavingMap(..) -> session
  }
}

/// The session with the player it holds in any status that holds one, an ask's included,
/// changed by `change`: for a record of what the connection has already done, which an
/// answer's handler reads back from the status (`with_entered` leaves an ask's status as
/// it is, because the rules that decide something wait for the answer). A status that holds
/// no player is as it was.
pub fn with_entered_in_any_status(
  session session: Session,
  change change: fn(world_entry.Entered) -> world_entry.Entered,
) -> Session {
  let status = case session.status {
    InWorld(holder:, entered:) -> InWorld(holder:, entered: change(entered))
    Summoning(holder:, entered:) -> Summoning(holder:, entered: change(entered))
    MovingItem(holder:, entered:) ->
      MovingItem(holder:, entered: change(entered))
    Spending(holder:, entered:) -> Spending(holder:, entered: change(entered))
    Buying(holder:, entered:) -> Buying(holder:, entered: change(entered))
    Granting(holder:, entered:) -> Granting(holder:, entered: change(entered))
    Selling(holder:, entered:) -> Selling(holder:, entered: change(entered))
    TurningIn(holder:, entered:) -> TurningIn(holder:, entered: change(entered))
    SavingPlace(holder:, entered:) ->
      SavingPlace(holder:, entered: change(entered))
    LeavingMap(holder:, entered:, then:) ->
      LeavingMap(holder:, entered: change(entered), then:)
    NotPlaying | EnteringWorld(..) -> session.status
  }
  Session(..session, status:)
}

/// The rule's reading of the content for the character of `entered` the connection plays for
/// `holder`.
pub fn character_rules(
  session session: Session,
  holder holder: Holder,
  entered entered: world_entry.Entered,
) -> character_rule.Rules {
  character_rule.Rules(
    tables: session.settings.tables,
    numbers: session.settings.numbers,
    loadout: entered.loadout,
    account_id: holder.account_id,
    realm_name: session.settings.realm_name,
    connection: client_connection.connection(session.link),
    dev_commands: session.settings.game.dev_commands,
    quests: character_rule.QuestRules(
      reused_unit_objectives: session.settings.reused_unit_objectives,
      held_objectives: session.settings.held_objectives,
      arrival_objectives: session.settings.arrival_objectives,
      script_rows: session.settings.script_rows,
      tutorial_chain: session.settings.tutorial_chain,
      vendors: session.settings.vendors,
    ),
  )
}

/// The session with the unit's report counter raised, and the report of the unit of `entered`
/// now: the place it stands at and the health a save keeps (the Design of #1483, 4.4).
pub fn unit_report_of(
  session session: Session,
  entered entered: world_entry.Entered,
) -> #(Session, unit_report.Report) {
  let revision = session.report_seq + 1
  #(
    Session(..session, report_seq: revision),
    unit_report.Report(
      revision:,
      place: movement.place(state: entered.movement),
      health: Some(player_life.saved_health(life: entered.life)),
    ),
  )
}

/// The connection waits for the answer to the character's ask, with `within_ms` to be answered,
/// after the effects `before`: the status says which ask is out, and the ask itself is in
/// `entered.character.asking`.
pub fn asking_character(
  session session: Session,
  now now: Now,
  holder holder: Holder,
  entered entered: world_entry.Entered,
  request request: store.Request,
  kind kind: character_ask.Kind,
  before before: List(Effect(ConnectionEffect(Request))),
  within_ms within_ms: Int,
) -> client_connection.Handled(Session) {
  ask_within(
    session: Session(..session, status: case kind {
      character_ask.TurningIn(..) -> TurningIn(holder:, entered:)
      character_ask.SavingPlace(..) -> SavingPlace(holder:, entered:)
      character_ask.MovingItem(..) -> MovingItem(holder:, entered:)
      character_ask.Buying(..) -> Buying(holder:, entered:)
      character_ask.Selling(..) -> Selling(holder:, entered:)
      character_ask.Granting(..) -> Granting(holder:, entered:)
      character_ask.Spending(..) -> Spending(holder:, entered:)
      character_ask.Summoning(..)
      | character_ask.LeavingMap(..)
      | character_ask.Loading
      | character_ask.Joining ->
        panic as "not built: the asks of the map are waited for in `Waiting`"
    }),
    now:,
    request: AskStore(request),
    before:,
    within_ms:,
  )
}

/// The connection waits for the map's answer to the character's ask (`Summon`, `Leave`), after
/// the effects `before`: the status says which ask is out, and the ask itself is in
/// `entered.character.asking`.
pub fn asking_map(
  session session: Session,
  now now: Now,
  holder holder: Holder,
  entered entered: world_entry.Entered,
  message message: map_message.Message,
  kind kind: character_ask.Kind,
  before before: List(Effect(ConnectionEffect(Request))),
) -> client_connection.Handled(Session) {
  let status = case kind {
    character_ask.Summoning(..) -> Summoning(holder:, entered:)
    character_ask.LeavingMap(then:) -> LeavingMap(holder:, entered:, then:)
    character_ask.TurningIn(..)
    | character_ask.SavingPlace(..)
    | character_ask.MovingItem(..)
    | character_ask.Buying(..)
    | character_ask.Selling(..)
    | character_ask.Granting(..)
    | character_ask.Spending(..)
    | character_ask.Loading
    | character_ask.Joining ->
      panic as "the character asks the map only a summon or a leave"
  }
  ask(
    session: Session(..session, status:),
    now:,
    request: client_connection.AskMapRun(
      map: entered.map,
      incarnation: entered.incarnation,
      message:,
    ),
    before:,
  )
}

/// Asks the store to save where the player stands, after the effects `before`, with
/// `within_ms` to be answered: the character pulls the unit's report, numbers the save and asks,
/// and the connection waits in `SavingPlace` for the answer. The unit is part of this process, so
/// its report is taken before the next input.
pub fn saving(
  session session: Session,
  now now: Now,
  holder holder: Holder,
  entered entered: world_entry.Entered,
  then then: AfterSave,
  before before: List(Effect(ConnectionEffect(Request))),
  within_ms within_ms: Int,
) -> client_connection.Handled(Session) {
  let rules = character_rules(session:, holder:, entered:)
  let #(state, pulled) =
    character_rule.step(
      state: entered.character,
      rules:,
      now:,
      message: character_message.Save(then:),
    )
  let assert [character_rule.ToUnit(unit_message.ReportNow(request:))] = pulled
    as "a save pulls one report"
  let #(session, report) = unit_report_of(session:, entered:)
  let #(state, saved) =
    character_rule.step(
      state:,
      rules:,
      now:,
      message: character_message.Reported(
        from: entered.address,
        request:,
        report:,
      ),
    )
  let assert [character_rule.Ask(request: asked, kind:)] = saved
    as "the report that answers the pull is saved"
  asking_character(
    session:,
    now:,
    holder:,
    entered: world_entry.Entered(..entered, character: state),
    request: asked,
    kind:,
    before:,
    within_ms:,
  )
}

/// The connection ends after the save it waited for: the lines the answer made, then
/// the character tells the link it is done (`Ended`), which writes the notice when there
/// is one and stops. The host delivers it after the lines (`link_host.delivered`).
pub fn left(
  session session: Session,
  lines lines: List(Effect(ConnectionEffect(Request))),
  notice told: Option(DisconnectReason),
) -> client_connection.Handled(Session) {
  Done(
    Session(
      ..session,
      to_link: list.append(session.to_link, [link_message.Ended(notice: told)]),
    ),
    lines,
  )
}

/// The one end of a connection, for every cause. A connection that holds a
/// player in the world (`holds_a_player`) first asks the store to save where the
/// player stands, with `within_ms` to be answered, and ends when the answer
/// comes, whatever it is (`save_answered`); the log line comes before the ask,
/// the notice after the answer. A connection with no player, or one whose save
/// is already out, ends at once, so no end saves twice. When `within_ms` is
/// 0 or less, as the server's stop can leave it, no ask is made, and a warning
/// says the place was not saved.
pub fn end_with(
  session session: Session,
  now now: Now,
  ending ending: character_message.Ending,
  within_ms within_ms: Int,
) -> client_connection.Handled(Session) {
  let reason_line = case ending.log {
    Some(#(level, text)) -> [log(session:, level:, text:)]
    None -> []
  }
  case holds_a_player(session.status) {
    None -> left(session:, lines: reason_line, notice: ending.notice)
    Some(_) if within_ms <= 0 ->
      left(
        session:,
        lines: list.append(reason_line, [
          log(
            session:,
            level: LogWarning,
            text: "the place was not saved: no time was left before the stop's deadline",
          ),
        ]),
        notice: ending.notice,
      )
    Some(#(holder, entered)) ->
      saving(
        session:,
        now:,
        holder:,
        entered:,
        then: character_ask.Leaving(notice: ending.notice),
        before: reason_line,
        within_ms:,
      )
  }
}

/// The player the connection holds in the world and the holder it plays for,
/// when its place is to be saved by an end: in the world, or claiming its
/// account again with the player in the world. A connection already in
/// `SavingPlace` or `TurningIn` holds the player too, but its save is out (the
/// turn-in's transaction saves the place), so its end saves nothing more; in
/// `LeavingMap` and `EnteringWorld` an end saves nothing, and the next login finds
/// the last save.
pub fn holds_a_player(
  status: Status,
) -> Option(#(Holder, world_entry.Entered)) {
  case status {
    InWorld(holder:, entered:)
    | Summoning(holder:, entered:)
    | MovingItem(holder:, entered:)
    | Spending(holder:, entered:)
    | Buying(holder:, entered:)
    | Granting(holder:, entered:)
    | Selling(holder:, entered:) -> Some(#(holder, entered))
    TurningIn(..)
    | SavingPlace(..)
    | LeavingMap(..)
    | NotPlaying
    | EnteringWorld(..) -> None
  }
}

/// The connection ends after 0x036A with the reason, and a log line saying
/// why.
pub fn told(
  session session: Session,
  now now: Now,
  reason reason: DisconnectReason,
  level level: step.LogLevel,
  text text: String,
) -> client_connection.Handled(Session) {
  end_with(
    session:,
    now:,
    ending: character_message.Ending(
      log: Some(#(level, text)),
      notice: Some(reason),
    ),
    within_ms: session.settings.ask_deadline_ms,
  )
}

/// The server is stopping while an ask is out: the client is told, with no
/// log line, since a stop is no failure.
pub fn stopped(
  session session: Session,
  now now: Now,
) -> client_connection.Handled(Session) {
  end_with(
    session:,
    now:,
    ending: character_message.Ending(log: None, notice: Some(LostUserServer)),
    within_ms: session.settings.ask_deadline_ms,
  )
}

/// The client broke the protocol: an error log line and the end of the
/// connection, with nothing written to a client that is no client.
pub fn end_for(
  session session: Session,
  now now: Now,
  text text: String,
) -> client_connection.Handled(Session) {
  end_with(
    session:,
    now:,
    ending: character_message.Ending(
      log: Some(#(step.LogError, text)),
      notice: None,
    ),
    within_ms: session.settings.ask_deadline_ms,
  )
}

// ---- log lines ----

pub fn log(
  session session: Session,
  level level: step.LogLevel,
  text text: String,
) -> Effect(ConnectionEffect(Request)) {
  client_connection.log(about: about_of(session), level:, text:)
}

/// What a log line of the connection is about: the connection, the peer and
/// the account once the hand-off has named it; in the world also the map and
/// the character.
pub fn about_of(session: Session) -> About {
  let about =
    client_connection.about(
      session.link,
      account_id: game_link.account_id(session.linking),
    )
  case entered_of(session.status) {
    Some(world_entry.Entered(
      character: character.State(character_id: id, ..),
      map:,
      ..,
    )) ->
      About(
        ..about,
        character_id: Some(store.character_id_number(id)),
        map: Some(map),
      )
    None -> about
  }
}

/// The holder the connection plays for and the player it holds, in each status that holds a
/// player in the world (an ask's included).
fn held_by(status: Status) -> Option(#(Holder, world_entry.Entered)) {
  case status {
    InWorld(holder:, entered:)
    | Summoning(holder:, entered:)
    | MovingItem(holder:, entered:)
    | Spending(holder:, entered:)
    | Buying(holder:, entered:)
    | Granting(holder:, entered:)
    | Selling(holder:, entered:)
    | TurningIn(holder:, entered:)
    | SavingPlace(holder:, entered:)
    | LeavingMap(holder:, entered:, ..) -> Some(#(holder, entered))
    NotPlaying | EnteringWorld(..) -> None
  }
}

/// The holder the connection plays for, in each status that holds a player in the world.
pub fn holder_of(status: Status) -> Option(Holder) {
  option.map(held_by(status), fn(held) { held.0 })
}

/// The player in the world, while the connection holds one.
pub fn entered_of(status: Status) -> Option(world_entry.Entered) {
  option.map(held_by(status), fn(held) { held.1 })
}
