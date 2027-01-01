//// What the game connection's rule keeps and the parts every flow of it shares
//// (genesis_prime/connection/connection): the session and its status, the log lines,
//// the asks, the notice and every ending, the save of the player's place, and
//// the tells of news to the players who see the player.

import genesis_prime/data/world/touch_goal.{type TouchGoal}
import genesis_prime/character/character
import genesis_prime/character/character_ask
import genesis_prime/character/character_name
import genesis_prime/character/character_out
import genesis_prime/character/character_rule
import genesis_prime/character/character_settings
import genesis_prime/character/friendship/friend_invite
import genesis_prime/character/friendship/friend_status
import genesis_prime/character/item_store/store_catalog
import genesis_prime/character/message as character_message
import genesis_prime/character/quest/objective
import genesis_prime/character/quest/tutorial.{type Chain}
import genesis_prime/character/vendor/vendor.{type Vendors}
import genesis_prime/character/world_entry
import genesis_prime/connection/unit_handle
import genesis_prime/data/message/character_info_request.{
  type CharacterInfoRequest,
}
import genesis_prime/data/message/disconnect_reason.{
  type DisconnectReason, LostUserServer,
}
import genesis_prime/data/table/loader/store as table_store
import genesis_prime/data/world/cave_pads
import genesis_prime/data/world/game_number.{type GameNumbers}
import genesis_prime/data/world/spawn_id.{type LoadedSpawns}
import genesis_prime/data/world/start_place.{type Place}
import genesis_prime/link/link as game_link
import genesis_prime/link/message as link_message
import genesis_prime/map/message as map_message
import genesis_prime/platform/address/map_id
import genesis_prime/platform/client_connection.{type Bucket, type Link}
import genesis_prime/platform/game_settings.{type GameSettings}
import genesis_prime/platform/hand_off.{type Holder}
import genesis_prime/platform/socket/encrypted_frame.{GameWrapper}
import genesis_prime/platform/socket/exchange.{AskStore, Asking, Continue, Done} as connection_exchange
import genesis_prime/platform/socket/frame.{type Frame}
import genesis_prime/platform/step/step.{
  type About, type ConnectionEffect, type Effect, type Now, type TimerId, About,
  CancelTimer, LogWarning, OwnEffect, StartTimer, TimerId, WatchId, Write,
}
import genesis_prime/platform/store/store
import genesis_prime/platform/who_table
import genesis_prime/shared/creature/creature_drop.{type DropLists}
import genesis_prime/shared/creature/creature_set.{type Sets}
import genesis_prime/shared/deadline_timer
import genesis_prime/shared/item/loot_bag_content.{type BagContents}
import genesis_prime/shared/player/account_entitlement
import genesis_prime/shared/player/after_save.{type AfterSave}
import genesis_prime/shared/player/save_retry
import genesis_prime/shared/player/zone_welcome.{type ZoneWelcomes}
import genesis_prime/shared/quest/prerequisite.{type Prerequisite}
import genesis_prime/shared/spell/class_resource
import genesis_prime/shared/spell/server_proxy.{type ServerProxies}
import genesis_prime/shared/tradeskill/harvest_yield.{type Harvest}
import genesis_prime/shared/unit/unit_carried
import genesis_prime/unit/exchange.{type Request}
import genesis_prime/unit/message as unit_message
import genesis_prime/unit/movement/projector
import gleam/dict.{type Dict}
import gleam/int
import gleam/list
import gleam/option.{type Option, None, Some}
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
    /// camp's countdown (genesis_prime/platform/game_settings).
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
    /// (`genesis_prime/platform/client_connection.Bucket`).
    rate: Bucket,
    /// Each playable class's resource, from the content load
    /// (genesis_prime/root/content/class_resource), which a player entering the world
    /// starts with.
    class_resources: class_resource.Classes,
    /// The spells the server casts with a go of an ability where the client's
    /// tables link none, from the content load (genesis_prime/root/content/server_proxy),
    /// which the ability trees the cast rule reads hold (`plans_of`).
    server_proxies: ServerProxies,
    /// The Tutorial row each WorldZone shows when a player lands in it or walks into
    /// it, from the content load (genesis_prime/root/content/zone_welcome), which the
    /// client's zone reports send as 0x179 (genesis_prime/shared/player/zone_welcome).
    zone_welcomes: ZoneWelcomes,
    /// The creatures that sell and what each sells, from the content load
    /// (genesis_prime/root/content/vendor), which a request to open a vendor's window is
    /// answered from (genesis_prime/character/interaction).
    vendors: Vendors,
    /// What each creature's death can drop, from the content load
    /// (genesis_prime/root/content/creature_drop), which a kill's credit is answered from
    /// (genesis_prime/character/event_step).
    drops: DropLists,
    bag_contents: BagContents,
    /// What the item store sells.
    store_catalog: store_catalog.Catalog,
    /// What the harvest nodes give and the tools the quests hand out, from the content load
    /// (genesis_prime/root/content/harvest).
    harvest: Harvest,
    /// The creature-set value of each creature that has one, from the content load
    /// (genesis_prime/root/content/creature_set), which a kill, a quest's talk and a
    /// checklist's unit are tested against the objectives' type 9 groups with
    /// (genesis_prime/character/event_step).
    creature_sets: Sets,
    /// The numbers the server chose, from the content load
    /// (genesis_prime/root/content/game_number), of which a player entering the world
    /// reads its health regeneration (genesis_prime/unit/life/player_life).
    numbers: GameNumbers,
    /// The loaded visibility prerequisites of each world, from the content load
    /// (genesis_prime/root/content/spawn `visibility`): the prerequisites the started
    /// spawns and sent objects of the world hide behind, which the connection checks
    /// for its player to tell the map what to hide (genesis_prime/shared/quest/visibility).
    visibility: dict.Dict(Int, List(Prerequisite)),
    /// The quests no creature gives, in the order each faction is given them, from the
    /// content load (genesis_prime/root/content/tutorial_quest): a character entering World
    /// 3460 and one whose server-completed chain quest is done is given the next
    /// (genesis_prime/character/quest/tutorial).
    tutorial_chain: Chain,
    /// Where each of the training simulation's projectors puts a player, from the
    /// content load (genesis_prime/root/content/projector_landing): the cast's go reads it
    /// (genesis_prime/unit/movement/projector).
    projector_landings: projector.Landings,
    /// Where each pad of a hidden cave and each teleporter pad leads, from the content load
    /// (genesis_prime/root/content/cave_entrance).
    cave_pads: cave_pads.Pads,
    /// The goals a move through a creature counts, from the content load
    /// (genesis_prime/root/content/standing_creature).
    touch_goals: List(TouchGoal),
    /// The objectives whose unit counts again when it is used again, from the content
    /// load (genesis_prime/root/content/spawn `reused_unit_objectives`): the other objectives that
    /// count a use of a unit or a cast at one count each unit once
    /// (genesis_prime/character/quest/quest_log `used`).
    reused_unit_objectives: Set(Int),
    /// The stored spawn rows and the rows the server places, from the content load
    /// (genesis_prime/root/content/spawn `loaded_spawns`): what a saved quest's used objects are
    /// kept against at the load (genesis_prime/character/quest/quest_log `without_lost_spawns`).
    loaded_spawns: LoadedSpawns,
    /// Where a recall from the Stuck window lands a player, by BindPoint id, from the content
    /// load (genesis_prime/root/content/spawn `bind_places`): the character reads it for the
    /// bind recall (genesis_prime/character/travel_step `recall_taken`).
    bind_places: Dict(Int, Place),
    /// The scripted objectives that only an instance run or a PvP match can complete, from
    /// the content load (genesis_prime/root/content/objective_set, table `held_objective`): the
    /// settle leaves them open (genesis_prime/character/quest/objective `stand_in_scripts`).
    held_objectives: Set(Int),
    /// The scripted objectives whose text asks only to reach a place, from the content load
    /// (genesis_prime/root/content/objective_set, table `arrival_objective`): the settle completes
    /// one when the player stands at a marker (genesis_prime/character/quest/objective `script_of`).
    arrival_objectives: Set(Int),
    /// The scripted objectives whose real rule is a kill, a click or a press of a tool, from the
    /// content load (genesis_prime/root/content/objective_set, tables `kill_objective`,
    /// `click_objective` and `tool_objective`): a kill or an activation of a creature of the
    /// objective's reward pane counts for one, and so does a press of the tool's spell at one
    /// (genesis_prime/character/quest/objective `counts`).
    script_rows: objective.ScriptRows,
  )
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

/// The counters of the connection's life that each unit goes on from, taken from the unit when
/// it leaves its stay (`carrying`) and given to the next one (`world_entry.Origin`): the
/// sequence number of the last 0x637 accepted and told, so a creature never takes a move of an
/// earlier stay for a newer one (genesis_prime/unit/creature/creature_fight); the number of the
/// last report the unit gave the character, so a report of an earlier stay is never above a
/// newer one (genesis_prime/shared/unit/unit_report); the kinds of movement command already named
/// in a log line as not relayed to other players; and whether the player was moving, which a join
/// from inside the world keeps. The unit gives them in its last message (`UnitEnded`).
pub type Carried =
  unit_carried.Carried

/// The recoveries a connection has made from the loss of its player's map: how many since the
/// last stable stay, and the time the last one began.
pub type Recoveries {
  Recoveries(count: Int, began_ms: Int)
}

/// A connection that has made no recovery.
pub const no_recoveries = Recoveries(count: 0, began_ms: 0)

/// The most recoveries from a map's loss a connection makes before it ends with reason 8: this
/// project's guess.
pub const max_recoveries = 3

/// The time since the last recovery began after which the count of recoveries restarts: this
/// project's guess for a stay that is stable.
pub const stable_stay_ms = 60_000

/// The recoveries after one more begins at `now`, or `Error(Nil)` when the budget is spent: the
/// count restarts when `stable_stay_ms` have passed since the last recovery began.
pub fn recovery_begun(
  recoveries recoveries: Recoveries,
  now now: Now,
) -> Result(Recoveries, Nil) {
  let count = case now.monotonic_ms - recoveries.began_ms >= stable_stay_ms {
    True -> 0
    False -> recoveries.count
  }
  case count >= max_recoveries {
    True -> Error(Nil)
    False -> Ok(Recoveries(count: count + 1, began_ms: now.monotonic_ms))
  }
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
    /// (genesis_prime/link/link). `game_link.playing` holds exactly when `status` is not
    /// `NotPlaying`; the delivery of `Start`, `ToSelect`, `Refused` and `Ended` is the
    /// one place that changes both.
    linking: game_link.State,
    /// What the rest sent the link while its step ran, oldest first: the host
    /// delivers each at once, after that step's effects and before the next input
    /// (`genesis_prime/connection/link_host`).
    to_link: List(link_message.Message),
    /// The ids of the chat channel types already logged as unhandled on this
    /// connection (`chat.Unhandled`): once for each.
    unhandled_channels_logged: Set(Int),
    /// The WorldZone ids already logged as having no row on this connection.
    unknown_zones_logged: Set(Int),
    /// The number of the next whisper the connection's players make: it counts
    /// for the connection's life, so a reply to a whisper of an earlier stay in
    /// the world never meets a new whisper (genesis_prime/character/chat/chat).
    next_whisper: Int,
    /// The numbers the connection's players count their friend invites by, which count for the
    /// connection's life, so a reply to an invite of an earlier play never meets a new invite
    /// (genesis_prime/character/friendship/friend_invite).
    invite_numbers: friend_invite.Numbers,
    /// The number of the next watch of the connection's group features, which counts for the
    /// connection's life, so a late reply to a tell of an earlier play never names a new one
    /// (genesis_prime/character/group/group).
    next_group_watch: Int,
    /// The number of the connection's next guild invite, sent or held, which counts for the
    /// connection's life (genesis_prime/character/guild/guild_invite).
    next_guild_invite: Int,
    /// The number of the last entry the connection told the channels service, which counts for
    /// the connection's life (genesis_prime/character/chat/custom_channels).
    last_channel_entry: Int,
    /// What the connection's life carries from one unit to the next: the counters the unit
    /// holds while it is in the world (`Carried`).
    carried: Carried,
    /// The number of plays the link has started on this connection: the next play's character
    /// is `CharacterAddress(plays)` (genesis_prime/shared/player/character_address).
    plays: Int,
    /// The number of units the connection has started: the next unit's `UnitStart.stay`. It
    /// counts every join the connection asks, a play from character select, a map change and a
    /// recovery, so no two units of one connection start from the same stay.
    starts: Int,
    /// Whether the link paused the character (`Pause`) while it claims the account again
    /// with the player in the world: the stay's timers are cancelled until `Resume`. Only a
    /// player in the world is paused.
    paused: Bool,
    /// The end in progress: the node time by which it must have saved the player's place, and
    /// the notice of the cause that began it. The save asked after the unit's report is bounded
    /// by the time (`ask_deadline_ms`), and the end's deadline timer ends the connection at it
    /// (`end_deadline_due`).
    ending: Option(EndBegun),
    /// The recoveries from the loss of the player's map, which outlive each map and unit: the
    /// connection's process holds them, as the character's state is rebuilt at every join.
    recoveries: Recoveries,
    status: Status,
  )
}

/// The rest's one status: what the connection holds of a player.
pub type Status {
  /// No player: the link holds the connection (`game_link.stage`).
  NotPlaying
  /// The player is in the world, in `unit`'s map: the character and the unit it is
  /// attached to, which the connection watches (`unit_watch`).
  InWorld(holder: Holder, character: character.State, unit: unit_handle.Unit)
  /// An ask is out, and the shell takes no input but its answer, so what other processes send
  /// and the connection's own timers wait in the mailbox, in arrival order, until it is
  /// answered (`genesis_prime/platform/step/asking`).
  Waiting(holder: Holder, on: Waiting)
}

/// What the one status that waits is waiting on: it replaces a status
/// for each ask, so a status missing from one of the lists that named them was a bug of its own.
///
/// ```
/// Status   NotPlaying | InWorld(holder, character, unit) | Waiting(holder, on)
/// Waiting  Asked(character, unit) the character holds the player and has an ask out:
///                                 `character.asking` is its kind (TurningIn, SavingPlace,
///                                 MovingItem, MovingSatchel, Buying, Selling, Repairing, Granting, Spending, Summoning,
///                                 LeavingMap), and `character_ask.end_saves` says whether an end
///                                 of the connection saves the place meanwhile
///          Looking(character, unit, what)
///                                 the character holds the player and asked the registry
///                                 whether the character of a looked-up row is online
///                                 (`character_out.Online`) or the who table for its friends'
///                                 rows (`character_out.ReadFriends`); it has no ask of its own out
///                                 (`character.asking` is `None`), and an end of the connection
///                                 saves the place meanwhile
///          Entering(entry, from)  no player is held yet, or the old one is gone: world entry's
///                                 own state waits for the store (`character_ask.Loading`) or
///                                 the map (`character_ask.Joining`)
///          Refused                the map refused a move's join: the character's last save is
///                                 out, and character select follows its answer
/// ```
pub type Waiting {
  /// The character's ask is out (`character.asking`).
  Asked(character: character.State, unit: unit_handle.Unit)
  /// A read the directory answers at once is out, for what `what` says.
  Looking(character: character.State, unit: unit_handle.Unit, what: Lookup)
  /// World entry's ask is out: a play's load, fill and join, or a map change's join.
  Entering(entry: world_entry.State, from: EntryFrom)
  /// The place save of a character whose map refused the join of a move is out
  /// (`world_entry.refused_save`).
  Refused
}

/// What a wait in `Looking` is for.
pub type Lookup {
  /// Whether the character of `row` is online, for the 0x599 that answers the client's 0x597
  /// `asked` (`character_out.Online`).
  Presence(row: store.CharacterInfo, asked: CharacterInfoRequest)
  /// Whether the player `name`, the character `target`, whom the character invites to be
  /// neighbours, is online.
  InvitedPresence(name: String, target: Int)
  /// The who table's rows of the characters or accounts `named`, for `reading`
  /// (`character_out.ReadFriends`).
  FriendRows(named: who_table.Named, reading: friend_status.Reading)
}

/// Where an entry into the world started, for what its refusal does.
pub type EntryFrom {
  /// A play in character select: the refusal is 0x0162 and the list again.
  FromCharacterSelect
  /// The Holocrypt, with the client still in the world: the refusal is 0x0594,
  /// as the camp's leave writes, then a new character select.
  FromInWorld
}

/// The watch on the player's unit, open from the map's answer to the unit's last message.
pub const unit_watch = WatchId(2)

/// The timer that saves the player's place every `place_save.save_period_ms`
/// while the player is in the world.
pub const save_timer = TimerId(2)

/// The timer that fires at the next daily quest reset while the player is in the
/// world (genesis_prime/character/quest/quest_log `reset_due`).
pub const quest_reset_timer = TimerId(10)

/// The timer that fires when the earliest running quest's time limit runs out while
/// the player is in the world (genesis_prime/character/quest/quest_log `next_deadline`).
pub const quest_deadline_timer = TimerId(11)

/// The timer that fires when the earliest moment a held timed item runs out comes, while the
/// player is in the world (genesis_prime/shared/item/item_expiry `next_deadline`).
pub const item_expiry_timer = TimerId(13)

/// The timer that fires when the earliest moment a drop's corpse in the player's loot holder
/// runs out comes, while the player is in the world (genesis_prime/character/loot_holder
/// `next_deadline`). Its number is the next free one after the unit's own timers
/// (`class_resource` 4 to 7 and 14 to 16, `player_life` 8 and 9), as they share the host's numbers.
pub const loot_holder_timer = TimerId(17)

/// The timer that fires at the next UTC midnight, the start of the next daily login day, while
/// the player is in the world (genesis_prime/character/daily_login `ms_to_next_day`). Its
/// number is the next free one after `loot_holder_timer`.
pub const daily_login_timer = TimerId(18)

/// The timer that fires when the place save that got no answer is asked again, while the player
/// is in the world (genesis_prime/shared/player/save_retry). Its number is the next free one
/// after `daily_login_timer`.
pub const save_retry_timer = TimerId(19)

/// The timer that fires when the end in progress has spent its time (`Session.ending`), while the
/// connection holds a player whose end saves: it gives the end up with the notice of the first
/// cause, so no lost timer or failed ask leaves the character in the world. Its number is the next
/// free one after `save_retry_timer`.
pub const end_deadline_timer = TimerId(20)

/// The timer that fires when the started challenge's time limit runs out, while the player is in
/// the world (genesis_prime/character/challenge/challenge `next_deadline`). Its number is the next
/// free one after `end_deadline_timer`.
pub const challenge_timer = TimerId(21)

/// The timer a connection waits on before it watches the groups service again.
pub const group_retry_timer = TimerId(22)

/// The timer that tells the who index the player's row again.
pub const who_resend_timer = TimerId(23)

/// The timer a connection waits on before it watches the guilds service again.
pub const guild_retry_timer = TimerId(24)

/// The timer that fires at the next moment a mail of the player is due or one to or from them
/// runs out, while the player is in the world (genesis_prime/character/mail/mail). Its number is
/// the next free one after `guild_retry_timer`.
pub const mail_timer = TimerId(25)

/// The timer a connection waits on before it watches the channels service again. Its number is
/// the next free one after `mail_timer`.
pub const channel_retry_timer = TimerId(26)

/// The timer that fires when the next commodity order of the player runs out, while the player is
/// in the world (genesis_prime/character/market/commodity). Its number is the next free one after
/// `channel_retry_timer`.
pub const market_timer = TimerId(27)

/// The timer of the next round of the friends' and neighbours' status, while the player is in the
/// world and has one (genesis_prime/character/friendship/friend_status). Its number is the next
/// free one after `market_timer`.
pub const friend_round_timer = TimerId(28)

/// The timer that fires when the next auction the player sells or leads runs out, while the
/// player is in the world (genesis_prime/character/market/auction).
pub const auction_timer = TimerId(29)

/// The timer that reads the home the player visits: at the stay's start, and 500 ms after its
/// owner's first change since the last read (genesis_prime/character/residence/visit).
pub const visit_timer = TimerId(30)

/// The wait of the invite to be neighbours the character holds
/// (genesis_prime/character/residence/neighbour_invite). Its number is the next free one after
/// `visit_timer`. It is none of the stay's timers: an open invite outlasts a map change.
pub const neighbour_invite_timer = TimerId(31)

/// The timer of the next round of the account friends' status, while the player is in the world
/// and has one (genesis_prime/character/friendship/account_status). Its number is the next free
/// one after `neighbour_invite_timer`.
pub const account_round_timer = TimerId(32)

/// The timer that fires when the time until the player's PvP flag goes off runs out, while the
/// player is in the world (genesis_prime/character/pvp_flag). Its number is the next free one
/// after `account_round_timer`.
pub const pvp_flag_timer = TimerId(33)

/// The timer that fires when the earliest running rental's time is over, while the player is in
/// the world (genesis_prime/shared/spell/ability_book `next_rental_end`).
pub const rental_timer = TimerId(34)

/// The first timer number of the report deadlines. A cast family's range (`cast_state.owns`, every
/// number from its first timer) covers these numbers too, so the host reads a timer as a report deadline
/// before it asks the unit's families (`connection` `timer_due`).
const report_deadline_base = 2_000_000_000

/// The timer of the deadline of the pull numbered `request`.
pub fn report_deadline_timer(request request: Int) -> TimerId {
  TimerId(report_deadline_base + request)
}

/// The pull a report deadline timer is for, when `timer` is one.
pub fn report_deadline_of(timer timer: TimerId) -> Result(Int, Nil) {
  let TimerId(number) = timer
  case number >= report_deadline_base {
    True -> Ok(number - report_deadline_base)
    False -> Error(Nil)
  }
}

/// The first timer number of the countdowns to a removal from a dungeon copy, below the held
/// guild invites': a connection counts its countdowns from 1.
const removal_timer_base = 400_000_000

/// The timer of the removal countdown numbered `number`.
pub fn removal_timer(number number: Int) -> TimerId {
  TimerId(removal_timer_base + number)
}

/// The countdown a removal timer is for, when `timer` is one.
pub fn removal_timer_of(timer timer: TimerId) -> Result(Int, Nil) {
  counted_in(timer:, from: removal_timer_base, below: guild_invite_timer_base)
}

/// What `timer` counts in the range of timer numbers from `from` to below `below`, when it is
/// one of them.
fn counted_in(
  timer timer: TimerId,
  from from: Int,
  below below: Int,
) -> Result(Int, Nil) {
  let TimerId(number) = timer
  case number >= from && number < below {
    True -> Ok(number - from)
    False -> Error(Nil)
  }
}

/// The first timer number of the held guild invites, below the friend invites'. The host reads
/// one before it asks the unit's cast families, whose range may cover these numbers too.
const guild_invite_timer_base = 500_000_000

/// The timer of the held guild invite numbered `invite`.
pub fn guild_invite_timer(invite invite: Int) -> TimerId {
  TimerId(guild_invite_timer_base + invite)
}

/// The held invite a guild invite timer is for, when `timer` is one.
pub fn guild_invite_timer_of(timer timer: TimerId) -> Result(Int, Nil) {
  counted_in(timer:, from: guild_invite_timer_base, below: invite_timer_base)
}

/// The first timer number of the held friend invites: the timer of invite `n` is this plus `n`. The
/// numbers run from here up to the report deadlines' base, `friend_invite.id_bound` invites, and the
/// host reads a timer as a report deadline first (`connection` `timer_due`), then as an invite timer,
/// before it asks the unit's cast families, whose range covers these numbers too.
const invite_timer_base = 1_000_000_000

/// The timer of the held friend invite numbered `invite`.
pub fn invite_timer(invite invite: Int) -> TimerId {
  TimerId(invite_timer_base + invite)
}

/// The held invite an invite timer is for, when `timer` is one: a number from the invite base up to
/// the report deadlines' base.
pub fn invite_timer_of(timer timer: TimerId) -> Result(Int, Nil) {
  counted_in(timer:, from: invite_timer_base, below: report_deadline_base)
}

/// The end of a connection that has begun: its first cause's notice stands whatever causes
/// follow, and the earliest deadline of the causes is its time.
pub type EndBegun {
  EndBegun(by_ms: Int, notice: Option(DisconnectReason))
}

/// The node time by which the end in progress must be over, when one has begun.
pub fn ending_by_ms(session session: Session) -> Option(Int) {
  option.map(session.ending, fn(begun) { begun.by_ms })
}

/// The timers the player's stay in the world runs, which the claim made again and the leaving
/// of the world cancel and the claim starts again. The save retry's timer is not one of them: the
/// character's rule alone starts and cancels it (`CancelsSaveRetry`), for an end's wait must run
/// through a pause and a lost map.
const stay_timers = [
  save_timer,
  quest_reset_timer,
  quest_deadline_timer,
  item_expiry_timer,
  rental_timer,
  loot_holder_timer,
  challenge_timer,
  daily_login_timer,
  who_resend_timer,
  mail_timer,
  market_timer,
  friend_round_timer,
  auction_timer,
  visit_timer,
  account_round_timer,
  pvp_flag_timer,
]

/// The timer of a deadline of the character: the one place a deadline is tied to its timer.
pub fn timer_of(deadline deadline: character_out.Deadline) -> TimerId {
  case deadline {
    character_out.OfQuests -> quest_deadline_timer
    character_out.OfItems -> item_expiry_timer
    character_out.OfRentals -> rental_timer
    character_out.OfLoot -> loot_holder_timer
    character_out.OfChallenge -> challenge_timer
    character_out.OfMail -> mail_timer
    character_out.OfMarket -> market_timer
    character_out.OfAuction -> auction_timer
    character_out.OfVisit -> visit_timer
    character_out.OfNeighbourInvite -> neighbour_invite_timer
    character_out.OfPvpFlag -> pvp_flag_timer
  }
}

/// The deadline of a character that a fired timer is for, when it is one.
pub fn deadline_of(
  timer timer: TimerId,
) -> Result(character_out.Deadline, Nil) {
  case timer {
    _ if timer == quest_deadline_timer -> Ok(character_out.OfQuests)
    _ if timer == item_expiry_timer -> Ok(character_out.OfItems)
    _ if timer == rental_timer -> Ok(character_out.OfRentals)
    _ if timer == loot_holder_timer -> Ok(character_out.OfLoot)
    _ if timer == challenge_timer -> Ok(character_out.OfChallenge)
    _ if timer == mail_timer -> Ok(character_out.OfMail)
    _ if timer == market_timer -> Ok(character_out.OfMarket)
    _ if timer == auction_timer -> Ok(character_out.OfAuction)
    _ if timer == visit_timer -> Ok(character_out.OfVisit)
    _ if timer == neighbour_invite_timer -> Ok(character_out.OfNeighbourInvite)
    _ if timer == pvp_flag_timer -> Ok(character_out.OfPvpFlag)
    _ -> Error(Nil)
  }
}

/// The player and its holder when the character is in the world, `None` for every other
/// status: the one place that picks out `InWorld`.
pub fn in_the_world(
  status status: Status,
) -> Option(#(Holder, character.State, unit_handle.Unit)) {
  case status {
    InWorld(holder:, character:, unit:) -> Some(#(holder, character, unit))
    _ -> None
  }
}

/// The effects that cancel each of the stay's timers.
pub fn stay_timers_cancelled() -> List(Effect(ConnectionEffect(Request))) {
  list.map(stay_timers, fn(timer) { OwnEffect(CancelTimer(timer:)) })
}

/// The effect that carries out a move of the deadline timer `timer`
/// (genesis_prime/shared/deadline_timer `moved`).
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

/// The effects of a move of a deadline timer the character decided: none for a start of one of
/// the stay's timers while the character is paused. The resume starts each from its deadline,
/// and a start of a timer that already runs ends the connection (`platform/socket/shell`).
pub fn deadline_timer_moved(
  session session: Session,
  timer timer: TimerId,
  move move: deadline_timer.DeadlineTimer,
) -> List(Effect(ConnectionEffect(Request))) {
  case move {
    deadline_timer.StartDeadlineTimer(..) ->
      case session.paused && list.contains(stay_timers, timer) {
        True -> []
        False -> [deadline_timer_move(timer:, move:)]
      }
    deadline_timer.CancelDeadlineTimer -> [deadline_timer_move(timer:, move:)]
  }
}

/// A message in the game wrapper under the cipher the connection holds.
pub fn to_client(
  session session: Session,
  inner inner: Frame,
) -> Effect(ConnectionEffect(Request)) {
  OwnEffect(
    Write(encrypted_frame.must_wrap(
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
  Present(holder: Holder, character: character.State, entered: unit_handle.Unit)
  /// The player is in the world and Sessions ended: the link waits on the claim timer with the
  /// character paused (`Session.paused`). A frame ends the connection; a departures timer starts
  /// again and the server's quest completion waits, so neither asks while the claim is out.
  Paused(holder: Holder, character: character.State, entered: unit_handle.Unit)
}

/// Where the connection stands for a message of the client's, a timer or the end of an input.
/// While an ask is out nothing is taken but its answer (`Waiting`, the shell's selective
/// receive in `genesis_prime/platform/step/asking`), so a connection that asks `standing` in `Waiting`
/// has a bug: the panic says so.
pub fn standing(session: Session) -> Standing {
  case session.status {
    InWorld(holder:, character:, unit:) if session.paused ->
      Paused(holder:, character:, entered: unit)
    InWorld(holder:, character:, unit:) ->
      Present(holder:, character:, entered: unit)
    NotPlaying -> NoPlayer
    Waiting(..) ->
      panic as "an input was taken while an ask was out, which the shell takes none for"
  }
}

/// A message the table routes to a feature at a stage that feature cannot
/// take it in: a bug of the table, so the connection ends.
pub fn misrouted(
  session session: Session,
  now now: Now,
  inner inner: Frame,
) -> exchange.Handled(Session) {
  end_for(session:, now:, text: game_link.misrouted_text(inner:))
}

/// The time a character's ask gets from the time of the input: the settings' deadline, or what
/// is left of the time the end in progress was given when that is less.
pub fn ask_deadline_ms(session session: Session, now now: Now) -> Int {
  case session.ending {
    Some(EndBegun(by_ms:, ..)) ->
      int.min(session.settings.ask_deadline_ms, by_ms - now.monotonic_ms)
    None -> session.settings.ask_deadline_ms
  }
}

/// Makes the connection's next ask, after the effects `before`, with the
/// settings' deadline.
pub fn ask(
  session session: Session,
  now now: Now,
  request request: Request,
  before before: List(Effect(ConnectionEffect(Request))),
) -> exchange.Handled(Session) {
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
) -> exchange.Handled(Session) {
  let #(link, made) =
    client_connection.ask(session.link, now:, within_ms:, request:)
  Asking(Session(..session, link:), before, made)
}

/// The player the client holds in this connection's world, with its account's
/// holder, while it holds one where a send is taken: the player in the world, also while
/// the link waits on the claim timer with the character paused, since the client still holds
/// the world. A claim with its ask out, a save and a leave take no send.
pub fn held_in_the_world(
  session: Session,
) -> Option(#(Holder, unit_handle.Unit)) {
  case session.status {
    InWorld(holder:, unit:, ..) ->
      case game_link.claim_asked(session.linking) {
        True -> None
        False -> Some(#(holder, unit))
      }
    _ -> None
  }
}

/// The ask the character has out while the status is `Asked`.
fn asked_of(character character: character.State) -> character_ask.Kind {
  case character.asking {
    Some(kind) -> kind
    None -> panic as "the status waits on the character's ask, which it has out"
  }
}

/// What follows the player's place save that is out: the character's ask says.
pub fn after_save(character character: character.State) -> AfterSave {
  case option.then(character.asking, character_ask.saved_then) {
    Some(then) -> then
    None ->
      panic as "a connection saves the place only with the character's save out"
  }
}

/// Whether the character's save of the place got no answer and waits to be asked again when its
/// retry timer fires (`character_out.StartsSaveRetry`): its ask is not out, and it holds the
/// request.
pub fn waits_to_ask_again(session session: Session) -> Bool {
  case character_of(session.status) {
    Some(character.State(retry: Some(_), asking: None, ..)) -> True
    Some(_) | None -> False
  }
}

/// Whether the player is held for a camp's save that waits for its timer
/// (`character.camp_held`): no ask is out, and the client's frames wait as they did during the
/// ask.
pub fn held_for_a_retry(session session: Session) -> Bool {
  case character_of(session.status) {
    Some(character.State(retry:, asking: None, ..)) ->
      character.camp_held(retry)
    Some(_) | None -> False
  }
}

/// Whether `timer` is one of the stay's timers firing while the character is paused: the
/// pause cancelled them, so it never fires.
pub fn stay_timer_fired_paused(
  session session: Session,
  timer timer: TimerId,
) -> Bool {
  session.paused && list.contains(stay_timers, timer)
}

/// The session with the player it holds in the world changed by `change`: the
/// player in the world, where a send is taken. A status that takes no send, since the
/// shell takes none while an ask is out, or that holds no player in the world, is as it
/// was.
pub fn with_entered(
  session session: Session,
  change change: fn(unit_handle.Unit) -> unit_handle.Unit,
) -> Session {
  case session.status {
    InWorld(..) -> with_entered_in_any_status(session:, change:)
    NotPlaying | Waiting(..) -> session
  }
}

/// The session with the character it holds in the world changed by `change`. A status that
/// takes no send, since the shell takes none while an ask is out, or that holds no player in
/// the world, is as it was.
pub fn with_character(
  session session: Session,
  change change: fn(character.State) -> character.State,
) -> Session {
  case session.status {
    InWorld(..) ->
      with_held(session:, change: fn(character, unit) {
        #(change(character), unit)
      })
    NotPlaying | Waiting(..) -> session
  }
}

/// The session with the player it holds in any status that holds one, an ask's included,
/// changed by `change`: for a record of what the connection has already done, which an
/// answer's handler reads back from the status (`with_entered` leaves an ask's status as
/// it is, because the rules that decide something wait for the answer). A status that holds
/// no player is as it was.
pub fn with_entered_in_any_status(
  session session: Session,
  change change: fn(unit_handle.Unit) -> unit_handle.Unit,
) -> Session {
  with_held(session:, change: fn(character, unit) { #(character, change(unit)) })
}

/// The session with the character and the unit it holds changed by `change`, in each
/// status that holds a player in the world (an ask's included). A status that holds no
/// player is as it was.
fn with_held(
  session session: Session,
  change change: fn(character.State, unit_handle.Unit) ->
    #(character.State, unit_handle.Unit),
) -> Session {
  let status = case session.status {
    InWorld(holder:, character:, unit:) -> {
      let #(character, unit) = change(character, unit)
      InWorld(holder:, character:, unit:)
    }
    Waiting(holder:, on: Asked(character:, unit:)) -> {
      let #(character, unit) = change(character, unit)
      Waiting(holder:, on: Asked(character:, unit:))
    }
    Waiting(holder:, on: Looking(character:, unit:, what:)) -> {
      let #(character, unit) = change(character, unit)
      Waiting(holder:, on: Looking(character:, unit:, what:))
    }
    NotPlaying | Waiting(on: Entering(..), ..) | Waiting(on: Refused, ..) ->
      session.status
  }
  Session(..session, status:)
}

/// The rule's reading of the content for the character the connection plays for `holder`.
pub fn character_rules(
  session session: Session,
  holder holder: Holder,
  character character: character.State,
) -> character_settings.Rules {
  character_settings.Rules(
    tables: session.settings.tables,
    numbers: session.settings.numbers,
    loadout: character.loadout,
    account_id: holder.account_id,
    realm_name: session.settings.realm_name,
    realm_id: session.settings.realm_id,
    connection: client_connection.connection(session.link),
    dev_commands: session.settings.game.dev_commands,
    given_entitlements: account_entitlement.given(
      character_slots: session.settings.game.character_slots,
    ),
    drops: session.settings.drops,
    bag_contents: session.settings.bag_contents,
    store_catalog: session.settings.store_catalog,
    harvest: session.settings.harvest,
    bind_places: session.settings.bind_places,
    beaconed_missions: session.settings.loaded_spawns.beaconed,
    ending_by_ms: ending_by_ms(session:),
    quests: character_settings.QuestRules(
      reused_unit_objectives: session.settings.reused_unit_objectives,
      held_objectives: session.settings.held_objectives,
      arrival_objectives: session.settings.arrival_objectives,
      script_rows: session.settings.script_rows,
      tutorial_chain: session.settings.tutorial_chain,
      vendors: session.settings.vendors,
      creature_sets: session.settings.creature_sets,
    ),
  )
}

/// The session waiting for the answer to the character's own ask.
fn awaiting(
  session session: Session,
  holder holder: Holder,
  character character: character.State,
  entered entered: unit_handle.Unit,
) -> Session {
  Session(
    ..session,
    status: Waiting(holder:, on: Asked(character:, unit: entered)),
  )
}

/// The connection waits for the answer to the character's ask, with `within_ms` to be answered,
/// after the effects `before`: the ask itself is in `character.asking`.
pub fn asking_character(
  session session: Session,
  now now: Now,
  holder holder: Holder,
  character character: character.State,
  entered entered: unit_handle.Unit,
  request request: store.Request,
  before before: List(Effect(ConnectionEffect(Request))),
  within_ms within_ms: Int,
) -> exchange.Handled(Session) {
  ask_within(
    session: awaiting(session:, holder:, character:, entered:),
    now:,
    request: AskStore(request),
    before:,
    within_ms:,
  )
}

/// The connection waits for the map's answer to the character's ask (`Summon`, `Leave`), after
/// the effects `before`: the ask itself is in `character.asking`.
pub fn asking_map(
  session session: Session,
  now now: Now,
  holder holder: Holder,
  character character: character.State,
  entered entered: unit_handle.Unit,
  message message: map_message.Message,
  before before: List(Effect(ConnectionEffect(Request))),
) -> exchange.Handled(Session) {
  ask(
    session: awaiting(session:, holder:, character:, entered:),
    now:,
    request: connection_exchange.AskGame(exchange.AskMapRun(
      map: entered.map,
      incarnation: entered.incarnation,
      message:,
    )),
    before:,
  )
}

/// The connection waits, as `asking_map` does, for the answer of a map it names by its id to the
/// character's question about a dungeon's copy, which may be none the player stands on.
pub fn asking_copy(
  session session: Session,
  now now: Now,
  holder holder: Holder,
  character character: character.State,
  entered entered: unit_handle.Unit,
  map map: map_id.MapId,
  message message: map_message.Message,
  before before: List(Effect(ConnectionEffect(Request))),
) -> exchange.Handled(Session) {
  ask(
    session: awaiting(session:, holder:, character:, entered:),
    now:,
    request: connection_exchange.AskGame(exchange.AskRunning(map:, message:)),
    before:,
  )
}

/// The connection waits for a service's answer to the character's ask `ask` (the trades'
/// `Ready`, the guilds' `BankMoney`), with `within_ms` to be answered, after the effects
/// `before`.
pub fn asking_service(
  session session: Session,
  now now: Now,
  holder holder: Holder,
  character character: character.State,
  entered entered: unit_handle.Unit,
  ask ask: exchange.GameAsk,
  before before: List(Effect(ConnectionEffect(Request))),
  within_ms within_ms: Int,
) -> exchange.Handled(Session) {
  ask_within(
    session: awaiting(session:, holder:, character:, entered:),
    now:,
    request: connection_exchange.AskGame(ask),
    before:,
    within_ms:,
  )
}

/// The connection waits for the directory's answer to the read `what` names, with `within_ms` to
/// be answered, after the effects `before`: the character has no ask out, so the status holds
/// what the answer is for.
pub fn looking(
  session session: Session,
  now now: Now,
  holder holder: Holder,
  character character: character.State,
  entered entered: unit_handle.Unit,
  what what: Lookup,
  before before: List(Effect(ConnectionEffect(Request))),
  within_ms within_ms: Int,
) -> exchange.Handled(Session) {
  let request = case what {
    Presence(row:, ..) ->
      exchange.AskPresence(
        folded_name: character_name.fold(name: row.name),
        read_as: Some(exchange.ReadAs(
          asker: store.character_id_number(id: character.character_id),
          target: store.character_id_number(id: row.character_id),
        )),
      )
    // A neighbour invite: a hidden player still gets invites.
    InvitedPresence(name:, ..) ->
      exchange.AskPresence(
        folded_name: character_name.fold(name:),
        read_as: None,
      )
    FriendRows(named:, ..) ->
      exchange.AskFriends(
        asker: store.character_id_number(id: character.character_id),
        named:,
      )
  }
  ask_within(
    session: Session(
      ..session,
      status: Waiting(holder:, on: Looking(character:, unit: entered, what:)),
    ),
    now:,
    request: connection_exchange.AskGame(request),
    before:,
    within_ms:,
  )
}

/// Saves where the player stands for the end of the connection, after the effects `before`,
/// with `within_ms` to be answered: the character pulls the unit's report and numbers the save,
/// and its outs are carried out in the order it gave them (`carried_save`). With a report held
/// the connection asks the store and waits in `Waiting(Asked)`. With a pull out, the unit is
/// told `ReportNow` and a report deadline starts, the connection goes on taking what the unit
/// sends, and the save is asked when the unit's report or the deadline comes (`save_step`
/// `reported`, `ReportLate`); a pull the periodic save left out is cancelled first. A unit that
/// has sent its last message answers nothing: the character saves the report that message
/// carried. `notice` is written to the client when the connection ends.
fn saving(
  session session: Session,
  now now: Now,
  holder holder: Holder,
  character character: character.State,
  entered entered: unit_handle.Unit,
  notice notice: Option(DisconnectReason),
  before before: List(Effect(ConnectionEffect(Request))),
  within_ms within_ms: Int,
) -> exchange.Handled(Session) {
  let rules = character_rules(session:, holder:, character:)
  let #(state, pulled) =
    character_rule.step(
      state: character,
      rules:,
      now:,
      message: character_message.Save(then: after_save.Leaving(notice:)),
    )
  carried_save(
    session:,
    now:,
    holder:,
    character: state,
    entered:,
    outs: pulled,
    carried: before,
    within_ms:,
  )
}

/// The outs of a save's step carried out in the order the rule gave them, after the effects
/// `carried`: a deadline cancelled or started (the new one with `within_ms`, the time the end
/// has), the unit told, a line logged. The ask or the end of the save is the last out, as in
/// `connection/character.gleam` `carried_out`; an out of any other kind is not one a save of an
/// end gives.
fn carried_save(
  session session: Session,
  now now: Now,
  holder holder: Holder,
  character character: character.State,
  entered entered: unit_handle.Unit,
  outs outs: List(character_out.Out),
  carried carried: List(Effect(ConnectionEffect(Request))),
  within_ms within_ms: Int,
) -> exchange.Handled(Session) {
  case outs {
    [] ->
      Continue(
        Session(..session, status: InWorld(holder:, character:, unit: entered)),
        carried,
      )
    [out, ..rest] -> {
      let carry = fn(effect) {
        carried_save(
          session:,
          now:,
          holder:,
          character:,
          entered:,
          outs: rest,
          carried: list.append(carried, [effect]),
          within_ms:,
        )
      }
      case out {
        character_out.CancelsReportDeadline(request:) ->
          carry(OwnEffect(CancelTimer(timer: report_deadline_timer(request:))))
        character_out.CancelsSaveRetry ->
          carry(OwnEffect(CancelTimer(timer: save_retry_timer)))
        character_out.StartsReportDeadline(request:) ->
          carry(
            OwnEffect(StartTimer(
              timer: report_deadline_timer(request:),
              after_ms: within_ms,
            )),
          )
        character_out.ToUnit(message:) ->
          carry(unit_handle.tells(
            unit: entered,
            told: unit_message.FromCharacterTold(message:),
            now:,
          ))
        character_out.Log(level:, text:) -> carry(log(session:, level:, text:))
        character_out.Ask(request: asked, ..) ->
          case rest {
            [_, ..] -> panic as "the character decided outputs after its ask"
            [] ->
              asking_character(
                session:,
                now:,
                holder:,
                character:,
                entered:,
                request: asked,
                before: carried,
                within_ms:,
              )
          }
        character_out.SaveDone(then: after_save.Leaving(notice:)) ->
          case rest {
            [_, ..] ->
              panic as "the character decided outputs after the end of its save"
            [] -> left(session:, lines: carried, notice:)
          }
        character_out.SaveDone(then: after_save.Playing)
        | character_out.SaveDone(then: after_save.Camped)
        | character_out.SaveDone(then: after_save.Rejoining(..))
        | character_out.ToLink(..)
        | character_out.Draw(..)
        | character_out.Ends(..)
        | character_out.StopsWaiting
        | character_out.WaitsForTheStop
        | character_out.AskMap(..)
        | character_out.AskCopy(..)
        | character_out.AsksReady(..)
        | character_out.AsksGuildBank(..)
        | character_out.AsksGuildRepair(..)
        | character_out.AsksGuildItem(..)
        | character_out.AskBy(..)
        | character_out.Joins(..)
        | character_out.CancelsStayTimers
        | character_out.StartsSaveTimer
        | character_out.StartsSaveRetry(..)
        | character_out.StartsQuestResetTimer(..)
        | character_out.StartsDailyLoginTimer(..)
        | character_out.Invited(..)
        | character_out.Grouped(..)
        | character_out.Visitors(..)
        | character_out.Guilded(..)
        | character_out.Channelled(..)
        | character_out.Traded(..)
        | character_out.Listed(..)
        | character_out.MovesDeadline(..)
        | character_out.Chatted(..)
        | character_out.Online(..)
        | character_out.LooksUpInvited(..)
        | character_out.ReadFriends(..)
        | character_out.StartsFriendRound(..)
        | character_out.StartsAccountRound(..)
        | character_out.RunCommand(..)
        | character_out.Goes(..)
        | character_out.Fails(..)
        | character_out.Breaks(..) ->
          panic as "a save of an end gives a cancel, a deadline, a tell to the unit, a line, then its ask or its end"
      }
    }
  }
}

/// The connection ends after the save it waited for: the lines the answer made, then
/// the character tells the link it is done (`Ended`), which writes the notice when there
/// is one and stops. The host delivers it after the lines (`link_host.delivered`).
pub fn left(
  session session: Session,
  lines lines: List(Effect(ConnectionEffect(Request))),
  notice told: Option(DisconnectReason),
) -> exchange.Handled(Session) {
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
/// says the end made no save: it does not say the place was not saved, for an
/// earlier save of it that the connection stopped waiting for may have been
/// committed since. The character's rule has no stop of its own, so
/// this is the one place where an end saves the place and then writes the notice.
pub fn end_with(
  session session: Session,
  now now: Now,
  ending ending: character_message.Ending,
  within_ms within_ms: Int,
) -> exchange.Handled(Session) {
  let reason_line = case ending.log {
    Some(#(level, text)) -> [log(session:, level:, text:)]
    None -> []
  }
  case session.ending, holds_a_player(session.status) {
    // A second cause while an end is begun: the first end's notice and save stand, the earlier
    // deadline of the two bounds the end, and this cause only says its line. An end whose
    // save is out cannot have its ask's deadline moved, so a cause with an earlier deadline
    // ends the connection at once, as the store's worker is left to the stop's budget, with the
    // first cause's notice. An end that waits for its report or its retry moves its deadline
    // timer to the earlier one.
    Some(EndBegun(by_ms:, notice: first)), _ ->
      case session.status, now.monotonic_ms + within_ms < by_ms {
        Waiting(..), True -> left(session:, lines: reason_line, notice: first)
        InWorld(..), True ->
          Continue(
            Session(
              ..session,
              ending: Some(EndBegun(
                by_ms: now.monotonic_ms + within_ms,
                notice: first,
              )),
            ),
            list.append(reason_line, [
              OwnEffect(CancelTimer(timer: end_deadline_timer)),
              OwnEffect(StartTimer(
                timer: end_deadline_timer,
                after_ms: int.max(within_ms, 0),
              )),
            ]),
          )
        Waiting(..), False | InWorld(..), False | NotPlaying, _ ->
          Continue(session, reason_line)
      }
    None, None -> left(session:, lines: reason_line, notice: ending.notice)
    None, Some(#(_, character, _)) if within_ms <= 0 ->
      left(
        session:,
        lines: list.flatten([
          reason_line,
          [
            log(
              session:,
              level: LogWarning,
              text: "the end made no save of the place: no time was left before the stop's deadline",
            ),
          ],
          unknown_before_the_end(session:, character:),
        ]),
        notice: ending.notice,
      )
    None, Some(#(holder, character, entered)) -> {
      let #(session, started) =
        end_begun(session:, now:, notice: ending.notice, within_ms:)
      saving(
        session:,
        now:,
        holder:,
        character:,
        entered:,
        notice: ending.notice,
        before: list.append(reason_line, [started]),
        within_ms:,
      )
    }
  }
}

/// The end of the connection begun at `now`, over within `within_ms` and then writing `notice`:
/// the session that holds it and the effect that starts its deadline's timer.
pub fn end_begun(
  session session: Session,
  now now: Now,
  notice notice: Option(DisconnectReason),
  within_ms within_ms: Int,
) -> #(Session, Effect(ConnectionEffect(Request))) {
  #(
    Session(
      ..session,
      ending: Some(EndBegun(by_ms: now.monotonic_ms + within_ms, notice:)),
    ),
    OwnEffect(StartTimer(timer: end_deadline_timer, after_ms: within_ms)),
  )
}

/// The end's deadline timer fired: the end has spent its time, with no ask answered that ended
/// it, so the connection ends with the notice of the cause that began it. A warning says the place
/// was not saved, or that it is unknown whether it was when an ask of it was out.
pub fn end_deadline_due(session session: Session) -> exchange.Handled(Session) {
  case session.ending {
    None -> Continue(session, [])
    Some(EndBegun(notice:, ..)) -> {
      let saved = case character_of(session.status) {
        Some(character.State(retry: Some(character.Retry(saved:, ..)), ..)) ->
          saved
        Some(_) | None -> character_ask.MaybeSaved
      }
      left(
        session:,
        lines: [
          log(
            session:,
            level: LogWarning,
            text: character_ask.unsaved_line(
              saved:,
              reason: "the end's time was spent before its save was answered",
            ),
          ),
        ],
        notice:,
      )
    }
  }
}

/// Whether an end's save waits to be asked again and the end's deadline leaves no more than the
/// wait between asks: the retry is asked again at once with what time is left (the retry's timer
/// would fire after the deadline). An end with no time left is given up by its deadline's timer.
pub fn end_retry_out_of_time(session session: Session, now now: Now) -> Bool {
  case session.ending, character_of(session.status) {
    Some(EndBegun(by_ms:, ..)),
      Some(character.State(
        retry: Some(character.Retry(then: after_save.Leaving(..), ..)),
        asking: None,
        ..,
      ))
    -> by_ms - now.monotonic_ms <= save_retry.retry_wait_ms
    None, _ | Some(_), Some(_) | Some(_), None -> False
  }
}

/// The warning of a periodic or a camp's save whose ask got no answer in time and is waiting to
/// be asked again, when the end that begins makes no save: the store may have committed it, so
/// the line says it is unknown whether the place was saved.
fn unknown_before_the_end(
  session session: Session,
  character character: character.State,
) -> List(Effect(ConnectionEffect(Request))) {
  case character.retry {
    Some(character.Retry(
      saved: character_ask.MaybeSaved,
      then: after_save.Playing,
      ..,
    ))
    | Some(character.Retry(
        saved: character_ask.MaybeSaved,
        then: after_save.Camped,
        ..,
      )) -> [
      log(
        session:,
        level: LogWarning,
        text: character_ask.unsaved_line(
          saved: character_ask.MaybeSaved,
          reason: "the store gave no answer in time",
        ),
      ),
    ]
    Some(_) | None -> []
  }
}

/// The player the connection holds in the world and the holder it plays for,
/// when its place is to be saved by an end: in the world, or claiming its
/// account again with the player in the world. A connection already waiting on
/// a save or a turn-in holds the player too, but its save is out (the turn-in's transaction
/// saves the place), so its end saves nothing more; while it waits on a leave of the map or on
/// world entry an end saves nothing, and the next login finds the last save
/// (`character_ask.end_saves`).
pub fn holds_a_player(
  status: Status,
) -> Option(#(Holder, character.State, unit_handle.Unit)) {
  case status {
    InWorld(holder:, character:, unit:) -> Some(#(holder, character, unit))
    Waiting(holder:, on: Asked(character:, unit:)) ->
      case character_ask.end_saves(kind: asked_of(character:)) {
        True -> Some(#(holder, character, unit))
        False -> None
      }
    Waiting(holder:, on: Looking(character:, unit:, ..)) ->
      Some(#(holder, character, unit))
    NotPlaying | Waiting(on: Entering(..), ..) | Waiting(on: Refused, ..) ->
      None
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
) -> exchange.Handled(Session) {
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
) -> exchange.Handled(Session) {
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
) -> exchange.Handled(Session) {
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
  case held_by(session.status) {
    Some(#(_, character.State(character_id: id, ..), unit)) ->
      About(
        ..about,
        character_id: Some(store.character_id_number(id)),
        map: Some(unit.map),
      )
    None -> about
  }
}

/// The holder the connection plays for and the player it holds, in each status that holds a
/// player in the world (an ask's included).
fn held_by(
  status: Status,
) -> Option(#(Holder, character.State, unit_handle.Unit)) {
  case status {
    InWorld(holder:, character:, unit:)
    | Waiting(holder:, on: Asked(character:, unit:))
    | Waiting(holder:, on: Looking(character:, unit:, ..)) ->
      Some(#(holder, character, unit))
    NotPlaying | Waiting(on: Entering(..), ..) | Waiting(on: Refused, ..) ->
      None
  }
}

/// The status of the player in the world that `holder` plays, from a status that holds the
/// player in the world (an ask's included); `None` where it holds none.
pub fn in_world(status: Status, holder holder: Holder) -> Option(Status) {
  option.map(held_by(status), fn(held) {
    InWorld(holder:, character: held.1, unit: held.2)
  })
}

/// The holder the connection plays for, in each status that holds a player in the world.
pub fn holder_of(status: Status) -> Option(Holder) {
  option.map(held_by(status), fn(held) { held.0 })
}

/// The player in the world, while the connection holds one.
pub fn entered_of(status: Status) -> Option(unit_handle.Unit) {
  option.map(held_by(status), fn(held) { held.2 })
}

/// The character the connection plays, while it holds a player in the world.
pub fn character_of(status: Status) -> Option(character.State) {
  option.map(held_by(status), fn(held) { held.1 })
}

/// The session carrying the counters of `unit`, which leaves its stay.
pub fn carrying(session session: Session, carried carried: Carried) -> Session {
  Session(..session, carried:)
}
