//// A character's side of its guild and circles: what its connection holds to write the guild
//// frames, and its watch on the guilds service (genesis_prime/platform/guilds/guilds_rule).
////
//// ```
//// enter the world       ──▶ watch Guilds, tell Enter
//// level or path changed ──▶ tell Enter
//// Standing of the last Enter ──▶ the channel of each guild and circle, the view, then 0x497
////                     (the first since the entry) or 0x493 / 0x495 (a change), 0x4AC when
////                     another one is shown, and the unit's name and ids
//// the watch ends Crashed ──▶ view unsettled, watch again, tell Enter
////   and that watch ends before any delivery ──▶ retry timer (5 s) ──▶ watch, tell Enter
//// the watch ends Stopped ──▶ nothing (the server is stopping)
//// camp ──▶ tell Absent, stop watching, leave the channels, end the invites
//// an operation that changes the guild, an accepted invite ──▶ tell Change; its `Done` ends it
////   an operation while one is out ──▶ waits; that `Done` ──▶ tell the first that waits
//// invite ──▶ `guild_invite`, whose effects are carried out here
//// ranks, a text or a member's record changed ──▶ the view, then 0x4C5, 0x4A5, 0x48F or 0x4A3
//// bank money or the day's use changed ──▶ the view, then 0x48D or 0x4A1 (`guild_bank` writes
////   the bank's frames)
//// 0x4A6, a new standard ──▶ checked (guild/guild_banner) ──▶ tell Change; `BannerChanged` ──▶
////   the view, 0x4D0 and the unit's holomark
//// log request (0x4B1, 31) ──▶ tell BankLog; its lines ──▶ 0x489; its `Done` ends it
//// a perk bought, activated or over ──▶ the view, then 0x4BD, 0x4B6 or 0x4BA; the member who
////   activated a perk that calls a creature ──▶ `Calls`, which the step tells the map
//// news list request (0x4B1, 32) ──▶ tell News; its lines ──▶ 0x489
//// a news line ──▶ 0x487, only to a client that was sent the list
//// tab opened (0x477) ──▶ tell BankTab; its content ──▶ 0x47A, and the tab is loaded
//// a tab's items changed ──▶ for the loaded tabs, 0x470, 0x46F and 0x476
//// guild, officer and circle chat ──▶ `may_say` and `hears` read the view's rank
//// operation 16, the pick of the nameplate ──▶ `Picks`; once the store has kept it, `picked`
////   ──▶ 0x4AC and the unit's name
//// ```
////
//// Founding is the connection's own store ask, not the service's:
////
//// ```
//// 0x7EA {registrar, 70} ──▶ the registrar's window is held
//// 0x481 ──▶ checked (guild/founding) ──▶ FoundGuild ──▶ GuildFounded
////   ──▶ 0x493, 0x4C9 YouCreated, tell Enter, then the character's own credits
//// ```
////
//// An ask with no certain answer ends the connection, since the credits may be spent.
////
//// - A map change sends no 0x497, because the client keeps its list; the new unit is told the
////   nameplate again.
//// - A delivery is taken only while the watch is up, and only for the character played. A
////   notice (a member's change) that comes while the view is unsettled is dropped.
//// - A tab is loaded from its content until the guild changes or the view is unsettled. Then
////   0x495 goes before 0x493, on which the client drops what its tabs hold.
//// - The view is unsettled when changes may have been missed, and when the rank no longer
////   sees a loaded tab: the client never asks again for a tab it holds (`0x14057ee50`), so
////   the service is told Enter again.
//// - One change or invite is out at a time, and the roster and the log requests apart from
////   them. An operation that changes the guild, asked while a change is out, waits its turn, at
////   most `waiting_changes` of them; a rank's tab rights take the place of those of the same
////   rank that wait. Another second change or invite is refused with UnableToProcess, and a
////   second roster request of one guild, or one for a log already asked, is dropped.
//// - A member has its guild's bonuses (`bonus`) while the view holds the perk as active: no
////   spell is cast on it and it holds no buff.
//// - A circle never stands for the guild (guild type 1): the bank and its tabs, the tax,
////   influence, the bonus, the banner and the news list are the guild's alone, and a request
////   for one of them that names a circle is refused with UnableToProcess, the server's choice.
//// - The nameplate shows the guild or circle the player picked while it is in it, else its
////   guild (the server's choice), else the circle it joined first. The unit, 0x497, 0x493 and
////   0x4AC all read this one rule (`opcode.0x4ac`, `lua.Character.guild_tag`). The pick is
////   kept when the group is left.
//// - The holomark is drawn only while the nameplate shows the guild: the client hides its
////   switches otherwise, and that nothing is drawn then is a guess.
//// - A line's channel type and the group's kind must agree (`guild_kind`,
////   `chat.society_channel`).
//// - A guild or circle the character joins, founds or leaves while it is in the world is one
////   0x493 or 0x495 of its own, and the others are left as they are.
//// - The client keeps the news list in the guild it was given, so a 0x497, 0x493 or 0x495
////   leaves it with none. Until the list is sent again no line goes with 0x487, since one line
////   would stop the client asking for the rest (`guild.news_window`).
//// - With no service at the world entry, or `Unsettled` before the first standing, 0x497 goes
////   with a count of 0, so the client's guild window does not wait; a later standing adds the
////   guild with 0x493.

import genesis_prime/character/guild/guild_bank
import genesis_prime/character/guild/guild_banner
import genesis_prime/character/guild/guild_invite
import genesis_prime/character/guild/guild_perk_bonus
import genesis_prime/data/gap
import genesis_prime/data/kind/guild_kind
import genesis_prime/data/message/bit_stream
import genesis_prime/data/message/chat_channel_result.{type ChatChannelResult}
import genesis_prime/data/message/float32
import genesis_prime/data/message/guild_bank_state.{type GuildBankState}
import genesis_prime/data/message/guild_bank_tab_request.{
  type GuildBankTabRequest,
}
import genesis_prime/data/message/guild_data.{type GuildData, GuildData}
import genesis_prime/data/message/guild_flags.{GuildFlags}
import genesis_prime/data/message/guild_info_message.{GuildInfoMessage}
import genesis_prime/data/message/guild_invite as invite_message
import genesis_prime/data/message/guild_joined.{GuildJoined}
import genesis_prime/data/message/guild_list.{GuildList}
import genesis_prime/data/message/guild_log.{GuildLog}
import genesis_prime/data/message/guild_log_entry.{
  type GuildLogEntry, GuildLogEntry,
}
import genesis_prime/data/message/guild_log_line.{GuildLogLine}
import genesis_prime/data/message/guild_member.{type GuildMember, GuildMember}
import genesis_prime/data/message/guild_member_change.{GuildMemberChange}
import genesis_prime/data/message/guild_member_removed.{GuildMemberRemoved}
import genesis_prime/data/message/guild_message_of_the_day.{GuildMessageOfTheDay}
import genesis_prime/data/message/guild_nameplate_change.{GuildNameplateChange}
import genesis_prime/data/message/guild_operation
import genesis_prime/data/message/guild_operation_request.{
  type GuildOperationRequest,
}
import genesis_prime/data/message/guild_perk.{GuildPerk} as _
import genesis_prime/data/message/guild_perk_activate.{type GuildPerkActivate}
import genesis_prime/data/message/guild_perk_activated.{GuildPerkActivated}
import genesis_prime/data/message/guild_perk_ended.{GuildPerkEnded}
import genesis_prime/data/message/guild_rank.{type GuildRank, GuildRank}
import genesis_prime/data/message/guild_ranks.{GuildRanks}
import genesis_prime/data/message/guild_removed.{GuildRemoved}
import genesis_prime/data/message/guild_result.{type GuildResult}
import genesis_prime/data/message/guild_result_notice.{GuildResultNotice}
import genesis_prime/data/message/guild_roster.{GuildRoster}
import genesis_prime/data/message/guild_standard.{type GuildStandard}
import genesis_prime/data/message/guild_standard_change.{
  type GuildStandardChange,
}
import genesis_prime/data/message/guild_standard_changed.{GuildStandardChanged}
import genesis_prime/data/table/guild_perk.{type GuildPerk as PerkRow}
import genesis_prime/data/table/id.{type Creature2Id, GuildPerkId}
import genesis_prime/data/table/loader/store as table_store
import genesis_prime/platform/guilds/guild_bank_change
import genesis_prime/platform/guilds/guild_change
import genesis_prime/platform/guilds/guilds_rule.{
  type Addressed, type Command, type Member, Absent, BankItemsChanged, BankLog,
  BankLogRead, BankMailed, BankTab, BankUseChanged, Change, ChangeRequest,
  Counted, Done, Earned, Enter, FromCharacter, FundsChanged, GuildAdded,
  GuildGone, InfluenceChanged, InfoChanged, LogRequest, MemberChanged,
  MemberGone, MessageChanged, News, NewsAdded, NewsRead, Notice, PerkActive,
  PerkEnded, PerkUnlocked, RanksChanged, Roster, RosterPart, RosterRequest,
  Standing, TabBought, TabNamesChanged, TabRead, TaxPaid, Unsettled,
}
import genesis_prime/platform/last_online
import genesis_prime/platform/socket/frame.{type Frame}
import genesis_prime/platform/step/step.{
  type ConnectionId, type EndKind, type LogLevel, type WatchId, LogInfo, WatchId,
}
import genesis_prime/platform/store/store.{
  type AccountId, type BankNews, type CharacterId, type GuildId,
  type GuildMemberRow, type GuildPerkHeld, type GuildStanding, type HeldItem,
  type SessionEpoch, BankAdded, BankCounted, BankRemoved, GuildId, GuildPerkHeld,
  GuildStanding, HeldItem,
}
import genesis_prime/shared/chat/chat_channel.{type ChannelType}
import genesis_prime/shared/guild/guild_tell.{type Tell}
import genesis_prime/shared/item/item_frame
import genesis_prime/shared/unit/copy.{type Nameplate, Nameplate}
import gleam/bool
import gleam/dict.{type Dict}
import gleam/int
import gleam/list
import gleam/option.{type Option, None, Some}
import gleam/result
import gleam/string

/// The one watch a connection holds on the guilds service. A camp stops watching it, so the
/// number is free again at the next entry.
pub const service_watch = WatchId(60)

/// How long after the service is lost the connection watches it again, a guess the server makes.
const retry_ms = 5000

/// The permission word of a rank slot no rank holds: bit 0, the rank is not valid
/// (`permission.bits`).
const no_rank = 1

/// The most changes that wait behind the one the service was told, a guess the server
/// makes. One Save of the client's rank window sends two, the rank's name and then its rights
/// (`GuildRoster.lua` `OnRankSettingsSaveBtn`), with no answer between them.
const waiting_changes = 3

/// A change of a guild as the character asked it: the guild's name then and the monotonic
/// time then, which the service counts the change's lateness from.
pub type AskedChange {
  AskedChange(change: store.GuildChange, guild_name: String, sent_ms: Int)
}

/// The changes the connection has with the service: none, or one told and ended by its
/// `Done`, with those that wait for it in the order they were asked.
pub type Changes {
  NoChange
  ChangeOut(waiting: List(AskedChange))
}

/// The guild's news list as the client holds it: none asked for, one asked of the service,
/// or one sent, to which each later line is added.
pub type NewsList {
  NewsNotAsked
  NewsAsked
  NewsHeld
}

/// The watch on the service: none outside the world, open, or lost while the retry timer runs.
/// `again` marks a watch opened after the service was lost that has delivered nothing.
pub type ServiceWatch {
  Unwatched
  Up(again: Bool)
  Down
}

/// What the client shows of the character's guild and circles, and the watch on the service.
pub type State {
  State(
    service: ServiceWatch,
    /// The guilds and circles the client holds, in the order the character joined them.
    guilds: List(GuildStanding),
    /// The last standing still holds: none has come, or the service lost its own, when False.
    settled: Bool,
    /// 0x497 was sent since the world entry.
    listed: Bool,
    /// The guilds whose roster is asked for, each until its `Done`.
    rosters_out: List(GuildId),
    /// The bank's logs asked for, until a `Done` of a log request.
    logs_out: List(Int),
    news: NewsList,
    /// What each loaded tab holds, by its guid.
    loaded: Loaded,
    /// The realm the server serves, which the frames name; 0 before the world entry.
    realm_id: Int,
    /// The level the service was last told.
    level: Int,
    /// The path the service was last told.
    path: Int,
    /// The number of the last Enter sent.
    enter_number: Int,
    /// The invite sent and the one held.
    invites: guild_invite.Invites,
    /// The changes asked of the service.
    changes: Changes,
    /// The guild or circle the player picked for its nameplate, as the character's own status
    /// holds it (genesis_prime/character/friendship/own_status). It may name one the character
    /// is not in.
    pick: Option(GuildId),
  )
}

/// The content of each tab the client was sent, by tab and then guid.
pub type Loaded =
  Dict(Int, Dict(Int, HeldItem))

/// What the feature reads of the character and its connection.
pub type Player {
  Player(
    connection: ConnectionId,
    character_id: CharacterId,
    name: String,
    account_id: AccountId,
    session_epoch: SessionEpoch,
    level: Int,
    path: Int,
    /// The game tables, for a perk's cost and the day's bonus pool.
    tables: table_store.Tables,
  )
}

/// What the connection carries out for the guild feature.
pub type ShellEffect {
  Watch(watch: WatchId, target: step.Address)
  Unwatch(watch: WatchId)
  /// Tell the guilds service, through the watch on it.
  TellGuilds(watch: WatchId, message: guilds_rule.Message)
  JoinChannel(guild: GuildId)
  LeaveChannel(guild: GuildId)
  StartsRetry(after_ms: Int)
  CancelsRetry
  Inviting(effect: guild_invite.ShellEffect)
}

/// What one step of the feature decided, in order.
pub type Effect {
  Log(level: LogLevel, text: String)
  Send(frame: Frame)
  Shell(effect: ShellEffect)
  /// What the unit shows of the guilds changed: the name, its type or the ids, or the banner
  /// its holomark is drawn from. The step reads both from the new state (`nameplate`,
  /// `banner`).
  Shows
  /// The player picked this guild or circle of its own for the nameplate, which the store is
  /// asked to keep in the character's own status.
  Picks(account_id: AccountId, guild: GuildId)
  /// Mail has been sent to the character, which it now asks the store for.
  Mailed
  /// The character activated a perk that calls a creature, which the map stands where the
  /// character is for `lasts_ms`.
  Calls(creature_id: Creature2Id, lasts_ms: Int)
}

/// A character that has not entered the world, on a connection that has had no invite.
pub fn new() -> State {
  starting(next_invite: guild_invite.first_number())
}

/// A character that has not entered the world, on a connection whose next guild invite takes
/// the number `next_invite`.
pub fn starting(next_invite next_invite: Int) -> State {
  State(
    service: Unwatched,
    guilds: [],
    settled: False,
    listed: False,
    rosters_out: [],
    logs_out: [],
    news: NewsNotAsked,
    loaded: dict.new(),
    realm_id: 0,
    level: 0,
    path: 0,
    enter_number: 0,
    invites: guild_invite.starting(next_number: next_invite),
    changes: NoChange,
    pick: None,
  )
}

/// The store kept `guild` as the player's pick for its nameplate.
pub fn picked(
  state state: State,
  guild guild: GuildId,
) -> #(State, List(Effect)) {
  let new = State(..state, pick: Some(guild))
  #(
    new,
    list.append(nameplate_moved(old: state, new:), shows(old: state, new:)),
  )
}

/// The number the connection's next guild invite takes.
pub fn next_invite(state state: State) -> Int {
  state.invites.next_number
}

/// The character entered the world: the service is watched and told, unless it was told before.
pub fn entered(
  state state: State,
  player player: Player,
  realm_id realm_id: Int,
) -> #(State, List(Effect)) {
  let state = State(..state, realm_id:)
  case state.service {
    Unwatched -> watching(state:, player:, again: False)
    Up(..) | Down -> #(state, [])
  }
}

/// The service is watched and told that the character is in the world.
fn watching(
  state state: State,
  player player: Player,
  again again: Bool,
) -> #(State, List(Effect)) {
  let #(state, told) =
    entering(State(..state, service: Up(again:)), player, !again)
  #(state, [Shell(Watch(watch: service_watch, target: step.Guilds)), told])
}

/// The service told that the character is in the world, at its level of now, in an Enter of
/// the next number.
fn entering(state: State, player: Player, arrived: Bool) -> #(State, Effect) {
  let enter_number = state.enter_number + 1
  #(
    State(..state, level: player.level, path: player.path, enter_number:),
    tell(
      player,
      Enter(level: player.level, path: player.path, arrived:, enter_number:),
    ),
  )
}

fn tell(player: Player, command: Command) -> Effect {
  tell_as(player.connection, player.character_id, command)
}

fn tell_as(
  connection: ConnectionId,
  character: CharacterId,
  command: Command,
) -> Effect {
  Shell(TellGuilds(
    watch: service_watch,
    message: FromCharacter(connection:, character:, command:),
  ))
}

/// The guild of the view when its loot is taxed, which a looted sum is asked of the store
/// with.
pub fn taxing_guild(state state: State) -> Option(GuildId) {
  case the_guild(state) {
    Some(guild) ->
      case guild_change.taxes(flags: guild.flags) {
        True -> Some(guild.guild_id)
        False -> None
      }
    None -> None
  }
}

/// A looted tax of the character went to the bank of `guild`, which the service is told.
pub fn tax_paid(
  state state: State,
  player player: Player,
  guild guild: GuildId,
) -> #(State, List(Effect)) {
  case state.service {
    Up(..) -> #(state, [tell(player, TaxPaid(guild:))])
    Unwatched | Down -> #(state, [])
  }
}

/// Tells the service of the character's level and path when either is not the one last
/// told.
pub fn changed(
  state state: State,
  player player: Player,
) -> #(State, List(Effect)) {
  case state.service {
    Up(..) if state.level != player.level || state.path != player.path -> {
      let #(state, told) = entering(state, player, False)
      #(state, [told])
    }
    Up(..) | Unwatched | Down -> #(state, [])
  }
}

/// The character left the world for character select.
pub fn left(
  state state: State,
  connection connection: ConnectionId,
  character_id character_id: CharacterId,
) -> #(State, List(Effect)) {
  let service = case state.service {
    Up(..) -> [
      tell_as(connection, character_id, Absent),
      Shell(Unwatch(watch: service_watch)),
    ]
    Down -> [Shell(CancelsRetry)]
    Unwatched -> []
  }
  let channels = channels_moved(old: state.guilds, new: [])
  let #(state, invited) =
    inviting(state, guild_invite.left(invites: state.invites))
  #(
    starting(next_invite: next_invite(state)),
    list.flatten([service, channels, invited]),
  )
}

/// The client's 0x4B1. A vote and recruitment are operations the server has not built. A
/// pick of the nameplate that names a guild or circle the player is not in is told
/// NotInThatGuild, and one of the pick already held asks nothing. A bank tab's name and a
/// perk's activation have messages of their own.
pub fn operated(
  state state: State,
  player player: Player,
  request request: GuildOperationRequest,
  realm_id realm_id: Int,
  now_ms now_ms: Int,
) -> #(State, List(Effect)) {
  let refused = fn(code) {
    refusal(state, realm_id, request.guild_id, "", code)
  }
  let built = fn(carry_out: fn() -> #(State, List(Effect))) {
    answered_here(
      state,
      realm_id:,
      asked_realm: request.realm_id,
      guild_id: request.guild_id,
      carry_out:,
    )
  }
  let guild = GuildId(request.guild_id)
  let change = fn(change) {
    built(fn() { asked_change(state, player, change, now_ms) })
  }
  // A change of one of a rank's bank values, whose word the request's data is.
  let bank_value = fn(value: store.BankValue) {
    change(store.SetRankBank(guild:, rank_index: request.rank, value:))
  }
  // A change of the member the request names. The database holds no text with the unit 0, so
  // no member has such a name.
  let named = fn(of_member: fn(String) -> store.GuildChange) {
    case string.contains(request.name, "\u{0000}") {
      True ->
        refusal(
          state,
          realm_id,
          request.guild_id,
          request.name,
          guild_result.CharacterNotInYourGuild,
        )
      False -> change(of_member(request.name))
    }
  }
  case request.operation {
    guild_operation.RequestRoster -> {
      use <- built
      // The client has the guild's window and a circle's open at once, each with its roster
      // (`lua.CirclesMain.rosters`). A character holds at most as many as the bound.
      case
        list.contains(state.rosters_out, guild)
        || list.length(state.rosters_out) >= guild_kind.most_memberships()
      {
        True -> #(state, [
          Log(LogInfo, "a roster request while one is out is dropped"),
        ])
        False -> #(State(..state, rosters_out: [guild, ..state.rosters_out]), [
          tell(player, Roster(guild:, sent_ms: now_ms)),
        ])
      }
    }
    guild_operation.Invite -> {
      use <- built
      invite(state, player, request)
    }
    guild_operation.Leave -> change(store.Leave(guild:))
    guild_operation.Disband -> change(store.Disband(guild:))
    guild_operation.Kick -> named(fn(name) { store.Kick(guild:, name:) })
    guild_operation.Promote -> named(fn(name) { store.Promote(guild:, name:) })
    guild_operation.Demote -> named(fn(name) { store.Demote(guild:, name:) })
    guild_operation.MakeLeader ->
      named(fn(name) { store.MakeLeader(guild:, name:, data: request.data) })
    guild_operation.AddRank ->
      change(store.AddRank(guild:, rank_index: request.rank, name: request.name))
    guild_operation.RemoveRank ->
      change(store.RemoveRank(guild:, rank_index: request.rank))
    guild_operation.ModifyRank ->
      change(store.ModifyRank(
        guild:,
        rank_index: request.rank,
        word: request.data,
      ))
    guild_operation.RenameRank ->
      change(store.RenameRank(
        guild:,
        rank_index: request.rank,
        name: request.name,
      ))
    guild_operation.SetMessageOfTheDay ->
      change(store.SetMessageOfTheDay(guild:, text: request.name))
    guild_operation.SetInfo -> change(store.SetInfo(guild:, text: request.name))
    guild_operation.SetNote -> change(store.SetNote(guild:, note: request.name))
    guild_operation.SetBankTabRights ->
      bank_value(store.TabRights(request.data))
    guild_operation.SetBankMoneyLimit ->
      bank_value(store.MoneyLimit(request.data))
    guild_operation.SetBankRepairLimit ->
      bank_value(store.RepairLimit(request.data))
    // The guild's flags word, of which the client's window sends bTax (GuildInfo.lua).
    guild_operation.SetFlags ->
      change(store.SetFlags(guild:, flags: request.data))
    guild_operation.RequestBankLog -> {
      use <- built
      log_requested(state, player, request, now_ms)
    }
    guild_operation.UnlockPerk -> {
      use <- built
      perk_asked(
        state,
        player,
        request.guild_id,
        request.data,
        fn(perk) {
          case guild_bank.tab_of(perk: perk.id) {
            Ok(tab) ->
              store.BuyTab(guild:, tab:, cost: perk.purchase_influence_cost)
            Error(Nil) ->
              store.BuyPerk(
                guild:,
                perk: perk.id,
                cost: perk.purchase_influence_cost,
                requires: list.filter(
                  [
                    perk.guild_perk_id_required00,
                    perk.guild_perk_id_required01,
                    perk.guild_perk_id_required02,
                  ],
                  fn(required) { required != 0 },
                ),
                needs_achievement: perk.achievement_id_required != 0,
              )
          }
        },
        now_ms,
      )
    }
    guild_operation.RequestEventLog -> {
      use <- built
      news_requested(state, player, request, now_ms)
    }
    guild_operation.SetNameplate -> {
      use <- built
      case membership(state.guilds, guild) {
        Error(Nil) -> refused(guild_result.NotInThatGuild)
        Ok(_) if state.pick == Some(guild) -> #(state, [])
        Ok(_) -> #(state, [Picks(account_id: player.account_id, guild:)])
      }
    }
    // A tab's name is asked with 0x4B3 alone, a perk's activation with 0x4B2 alone.
    guild_operation.ActivatePerk
    | guild_operation.NominateOrVote
    | guild_operation.SetRecruitment
    | guild_operation.RenameBankTab
    | guild_operation.Other(..) -> refused(guild_result.UnableToProcess)
  }
}

/// The change `of` makes of the perk `perk_id`, whose row the tables must hold.
fn perk_asked(
  state: State,
  player: Player,
  guild_id: Int,
  perk_id: Int,
  of: fn(PerkRow) -> store.GuildChange,
  now_ms: Int,
) -> #(State, List(Effect)) {
  case guild_perk.get(tables: player.tables, id: GuildPerkId(perk_id)) {
    Ok(perk) -> asked_change(state, player, of(perk), now_ms)
    Error(Nil) ->
      refusal(
        state,
        state.realm_id,
        guild_id,
        "",
        guild_result.PerkDoesNotExist,
      )
  }
}

/// The client asks its guild's news list. One asked while another is out is dropped.
fn news_requested(
  state: State,
  player: Player,
  request: GuildOperationRequest,
  now_ms: Int,
) -> #(State, List(Effect)) {
  case shown_guild(state, request.guild_id), state.news {
    Error(code), _ -> refusal(state, state.realm_id, request.guild_id, "", code)
    Ok(_), NewsAsked -> #(state, [
      Log(LogInfo, "a news list request while one is out is dropped"),
    ])
    Ok(guild), NewsNotAsked | Ok(guild), NewsHeld -> #(
      State(..state, news: NewsAsked),
      [tell(player, News(guild: guild.guild_id, sent_ms: now_ms))],
    )
  }
}

/// Carries out a request that is of this realm while the view holds, and refuses any other.
fn answered_here(
  state: State,
  realm_id realm_id: Int,
  asked_realm asked_realm: Int,
  guild_id guild_id: Int,
  carry_out carry_out: fn() -> #(State, List(Effect)),
) -> #(State, List(Effect)) {
  let refused = fn(code) { refusal(state, realm_id, guild_id, "", code) }
  use <- bool.lazy_guard(when: asked_realm != realm_id, return: fn() {
    refused(guild_result.NotInThatGuild)
  })
  case state.service, state.settled {
    Up(..), True -> carry_out()
    Up(..), False | Down, _ | Unwatched, _ ->
      refused(guild_result.UnableToProcess)
  }
}

/// As `answered_here`, for a message the client sends for one operation alone, which `takes`
/// says the request names: any other is refused.
fn answered_for_one_operation(
  state: State,
  realm_id realm_id: Int,
  asked_realm asked_realm: Int,
  guild_id guild_id: Int,
  takes takes: Bool,
  carry_out carry_out: fn() -> #(State, List(Effect)),
) -> #(State, List(Effect)) {
  use <- answered_here(state, realm_id:, asked_realm:, guild_id:)
  case takes {
    True -> carry_out()
    False ->
      refusal(state, realm_id, guild_id, "", guild_result.UnableToProcess)
  }
}

/// The client's 0x4B2, the activation of a guild perk: its data is the GuildPerk id
/// (`opcode.0x4b2`).
pub fn activation_asked(
  state state: State,
  player player: Player,
  request request: GuildPerkActivate,
  realm_id realm_id: Int,
  now_ms now_ms: Int,
) -> #(State, List(Effect)) {
  use <- answered_for_one_operation(
    state,
    realm_id:,
    asked_realm: request.realm_id,
    guild_id: request.guild_id,
    takes: request.operation == guild_operation.ActivatePerk,
  )
  perk_asked(
    state,
    player,
    request.guild_id,
    request.data,
    fn(perk) {
      store.ActivatePerk(
        guild: GuildId(request.guild_id),
        perk: perk.id,
        cost: perk.activate_influence_cost,
        lasts_ms: guild_perk_bonus.lasts_ms(
          tables: player.tables,
          perk: perk.id,
        ),
      )
    },
    now_ms,
  )
}

/// The client's 0x4A6, a new standard from the designer window (`opcode.0x4a6`), which only a
/// guild registrar's window opens (`lua.GuildDesigner.OnCommitBtn`): refused unless that one is
/// held (`registrar`) and the tables allow the standard. The guilds service judges the right and
/// the influence.
pub fn standard_asked(
  state state: State,
  player player: Player,
  registrar registrar: Bool,
  message message: GuildStandardChange,
  realm_id realm_id: Int,
  now_ms now_ms: Int,
) -> #(State, List(Effect)) {
  use <- answered_here(
    state,
    realm_id:,
    asked_realm: message.realm_id,
    guild_id: message.guild_id,
  )
  let checked = case registrar {
    True ->
      guild_banner.checked(tables: player.tables, standard: message.standard)
    False -> Error(guild_result.VendorOutOfRange)
  }
  case checked {
    Error(code) -> refusal(state, realm_id, message.guild_id, "", code)
    Ok(banner) ->
      asked_change(
        state,
        player,
        store.SetBanner(
          guild: GuildId(message.guild_id),
          banner:,
          cost: guild_banner.change_cost(tables: player.tables),
        ),
        now_ms,
      )
  }
}

/// The client's 0x4B3, the operation that carries a text for a bank tab: its data is the tab,
/// counted from 0, plus 100 (`0x14057f920`). Only the name of a tab is taken this way.
pub fn tab_asked(
  state state: State,
  player player: Player,
  request request: GuildBankTabRequest,
  realm_id realm_id: Int,
  now_ms now_ms: Int,
) -> #(State, List(Effect)) {
  use <- answered_for_one_operation(
    state,
    realm_id:,
    asked_realm: request.realm_id,
    guild_id: request.guild_id,
    takes: request.operation == guild_operation.RenameBankTab,
  )
  asked_change(
    state,
    player,
    store.NameTab(
      guild: GuildId(request.guild_id),
      tab: request.data - tab_data_base,
      name: request.name,
    ),
    now_ms,
  )
}

/// The character was paid a kill in full, of `experience` before the stop at the highest level,
/// in a group of the characters `group`.
pub fn earned(
  state state: State,
  player player: Player,
  experience experience: Int,
  group group: List(CharacterId),
) -> #(State, List(Effect)) {
  let with_another = list.any(group, fn(other) { other != player.character_id })
  case state.service, the_guild(state) {
    Up(..), Some(guild) if experience > 0 && with_another -> #(state, [
      tell(player, Earned(experience:, group:, guild: guild.guild_id)),
    ])
    Up(..), _ | Down, _ | Unwatched, _ -> #(state, [])
  }
}

/// The client asks a log of its guild's bank by its key. Only a rank with the right reads one,
/// and a tab's only when it sees the tab.
fn log_requested(
  state: State,
  player: Player,
  request: GuildOperationRequest,
  now_ms: Int,
) -> #(State, List(Effect)) {
  let refused = fn(code) {
    refusal(state, state.realm_id, request.guild_id, "", code)
  }
  case shown_guild(state, request.guild_id) {
    Error(code) -> refused(code)
    Ok(guild) -> {
      use <- bool.lazy_guard(
        when: !guild_change.may_read_bank_log(permissions: own_rights(guild)),
        return: fn() { refused(guild_result.RankLacksSufficientPermissions) },
      )
      case guild_bank.asked_log(key: request.data) {
        Ok(guild_bank.StoredLog(log:)) -> {
          use <- bool.lazy_guard(
            when: log != store.guild_money_log
              && log != store.guild_repair_log
              && !sees(guild, log),
            return: fn() { refused(guild_result.BankTabNotVisible) },
          )
          use <- bool.guard(
            when: list.contains(state.logs_out, log),
            return: #(state, [
              Log(LogInfo, "a log request while one is out is dropped"),
            ]),
          )
          #(State(..state, logs_out: [log, ..state.logs_out]), [
            tell(player, BankLog(guild: guild.guild_id, log:, sent_ms: now_ms)),
          ])
        }
        Error(Nil) -> refused(guild_result.UnableToProcess)
      }
    }
  }
}

/// The client asks what the tab of the item location `location` holds (0x477), of the guild
/// `bank_asked` named. A tab not bought is no tab, and one the rank may not see is not read.
pub fn tab_opened(
  state state: State,
  player player: Player,
  location location: Int,
  now_ms now_ms: Int,
) -> #(State, List(Effect)) {
  let tab = store.tab_of_location(location)
  case the_guild(state) {
    None -> #(state, [])
    Some(guild) -> {
      let refused = fn(code) {
        refusal(state, state.realm_id, number(guild.guild_id), "", code)
      }
      case tab >= 0 && tab < list.length(guild.bank_tabs), sees(guild, tab) {
        False, _ -> refused(guild_result.NotABankTab)
        True, False -> refused(guild_result.BankTabNotVisible)
        True, True -> #(state, [
          tell(player, BankTab(guild: guild.guild_id, tab:, sent_ms: now_ms)),
        ])
      }
    }
  }
}

/// Whether the character's rank sees the tab.
fn sees(guild: GuildStanding, tab: Int) -> Bool {
  own_rank(guild)
  |> result.map(fn(rank) {
    guild_bank_change.visible(rights: rank.bank.tab_rights, tab:)
  })
  |> result.unwrap(False)
}

/// The tab's content as the service read it: the tab is loaded, unless the rank no longer sees
/// it.
fn tab_read(
  state: State,
  player: Player,
  guild: GuildStanding,
  tab: Int,
  items: List(HeldItem),
  now_unix_ms: Int,
) -> #(State, List(Effect)) {
  use <- bool.lazy_guard(when: !sees(guild, tab), return: fn() {
    refusal(
      state,
      state.realm_id,
      number(guild.guild_id),
      "",
      guild_result.BankTabNotVisible,
    )
  })
  let by_guid =
    list.map(items, fn(item) { #(item.item_guid, item) }) |> dict.from_list
  let shown =
    list.map(items, item_frame.shared_item_of(
      tables: player.tables,
      item: _,
      now_unix_ms:,
    ))
  #(State(..state, loaded: dict.insert(state.loaded, tab, by_guid)), [
    Send(guild_bank.tab_content(
      realm_id: state.realm_id,
      guild_id: number(guild.guild_id),
      tab:,
      items: shown,
    )),
  ])
}

/// The items of the guild's tabs changed: the frames that tell the client of each change of a
/// loaded tab, in order.
fn bank_changed(
  state state: State,
  player player: Player,
  guild guild: GuildId,
  news news: List(BankNews),
  now_unix_ms now_unix_ms: Int,
) -> #(State, List(Effect)) {
  case held_guild(state, number(guild)) {
    Error(Nil) -> #(state, [])
    Ok(_) -> {
      let #(state, frames) =
        list.map_fold(news, state, fn(state, one) {
          told_of(state, player, number(guild), one, now_unix_ms)
        })
      #(state, list.flatten(frames) |> list.map(Send))
    }
  }
}

/// One change of a tab: what its content becomes and the frame of it, nothing for a tab not
/// loaded.
fn told_of(
  state: State,
  player: Player,
  guild_id: Int,
  news: BankNews,
  now_unix_ms: Int,
) -> #(State, List(Frame)) {
  let tab = case news {
    BankAdded(item:) -> guild_bank_change.tab_of(item)
    BankRemoved(tab:, ..) | BankCounted(tab:, ..) -> tab
  }
  case dict.get(state.loaded, tab) {
    Error(Nil) -> #(state, [])
    Ok(items) -> {
      let realm_id = state.realm_id
      let #(items, frame) = case news {
        BankRemoved(item_guid:, ..) -> #(
          dict.delete(items, item_guid),
          guild_bank.item_removed(realm_id:, guild_id:, item_guid:),
        )
        BankAdded(item:) -> #(
          dict.insert(items, item.item_guid, item),
          guild_bank.item_added(
            realm_id:,
            guild_id:,
            item: item_frame.shared_item_of(
              tables: player.tables,
              item:,
              now_unix_ms:,
            ),
          ),
        )
        BankCounted(item_guid:, count:, ..) -> #(
          case dict.get(items, item_guid) {
            Ok(item) ->
              dict.insert(
                items,
                item_guid,
                HeldItem(..item, stack_count: count),
              )
            Error(Nil) -> items
          },
          guild_bank.item_count(realm_id:, guild_id:, item_guid:, count:),
        )
      }
      #(State(..state, loaded: dict.insert(state.loaded, tab, items)), [frame])
    }
  }
}

/// After a delivery that leaves a loaded tab out of the rank's sight, the view is unsettled
/// with no tab loaded and the service is told Enter again. The standing that answers makes
/// the client drop its tabs, so it asks for one anew once the rank sees it (`0x14057ee50`).
fn unsettled_by_hidden_tab(
  state: State,
  player: Player,
) -> #(State, List(Effect)) {
  let hidden = case the_guild(state) {
    Some(guild) ->
      list.any(dict.keys(state.loaded), fn(tab) { !sees(guild, tab) })
    None -> False
  }
  case hidden {
    False -> #(state, [])
    True -> {
      let unsettled = State(..state, settled: False, loaded: dict.new())
      let #(state, told) = entering(unsettled, player, False)
      #(state, [told])
    }
  }
}

/// The view's guild or circle that a request names, else the result the request is refused
/// with.
fn shown_membership(
  state: State,
  guild_id: Int,
) -> Result(GuildStanding, GuildResult) {
  membership(state.guilds, GuildId(guild_id))
  |> result.replace_error(case state.guilds {
    [] -> guild_result.NotInAGuild
    _ -> guild_result.NotInThatGuild
  })
}

/// As `shown_membership`, for what only a guild has: its bank and its news list.
fn shown_guild(
  state: State,
  guild_id: Int,
) -> Result(GuildStanding, GuildResult) {
  let named = GuildId(guild_id)
  case the_guild(state), membership(state.guilds, named) {
    Some(guild), _ if guild.guild_id == named -> Ok(guild)
    _, Ok(_) -> Error(guild_result.UnableToProcess)
    Some(_), Error(Nil) -> Error(guild_result.NotInThatGuild)
    None, Error(Nil) -> Error(guild_result.NotInAGuild)
  }
}

/// The view's guild of the guild type, which a bank, a tax and the who list are of.
pub fn the_guild(state: State) -> Option(GuildStanding) {
  guild_among(state.guilds)
}

/// Whether the view holds a guild or circle of this kind.
pub fn holds(state state: State, kind kind: guild_kind.Kind) -> Bool {
  list.any(state.guilds, fn(one) { one.kind == kind })
}

/// The guild or circle whose name stands over the character: the pick while it is in it, else
/// its guild, else the circle it joined first.
fn shown(state: State) -> Option(GuildStanding) {
  state.pick
  |> option.then(fn(pick) {
    membership(state.guilds, pick) |> option.from_result
  })
  |> option.lazy_or(fn() { the_guild(state) })
  |> option.lazy_or(fn() { list.first(state.guilds) |> option.from_result })
}

fn shown_id(state: State) -> Option(GuildId) {
  option.map(shown(state), fn(guild) { guild.guild_id })
}

fn guild_among(guilds: List(GuildStanding)) -> Option(GuildStanding) {
  list.find(guilds, fn(one) { one.kind == guild_kind.guild })
  |> option.from_result
}

/// The guild or circle `guild` among `guilds`.
fn membership(
  guilds: List(GuildStanding),
  guild: GuildId,
) -> Result(GuildStanding, Nil) {
  list.find(guilds, fn(one) { one.guild_id == guild })
}

/// How many bank tabs the character's guild has, 0 in none.
pub fn tab_count(state state: State) -> Int {
  case the_guild(state) {
    Some(guild) -> list.length(guild.bank_tabs)
    None -> 0
  }
}

/// The guild a client's request at its banker is asked of, or the result it is refused with before
/// the banker is looked for: this realm, a view that holds and the character's own guild.
pub fn bank_asked(
  state state: State,
  realm_id realm_id: Int,
  guild_id guild_id: Int,
) -> Result(GuildId, GuildResult) {
  use <- bool.guard(
    when: realm_id != state.realm_id,
    return: Error(guild_result.NotInThatGuild),
  )
  case state.service {
    Unwatched | Down -> Error(guild_result.UnableToProcess)
    Up(..) ->
      case state.settled {
        True ->
          shown_guild(state, guild_id)
          |> result.map(fn(guild) { guild.guild_id })
        False -> Error(guild_result.UnableToProcess)
      }
  }
}

/// A request refused with `result` about `name`; the state is as it was.
fn refusal(
  state: State,
  realm_id: Int,
  guild_id: Int,
  name: String,
  result: GuildResult,
) -> #(State, List(Effect)) {
  #(state, [notice(realm_id, guild_id:, rank_index: 0, name:, result:)])
}

/// Whether a change or an invite is out.
fn busy(state: State) -> Bool {
  state.changes != NoChange || option.is_some(state.invites.sent)
}

/// The change told to the service, or kept to wait while another is out. It is refused while
/// an invite is out, or when `waiting_changes` wait already. The service refuses one for a
/// guild the character is not in.
fn asked_change(
  state: State,
  player: Player,
  change: store.GuildChange,
  now_ms: Int,
) -> #(State, List(Effect)) {
  let guild_name =
    membership(state.guilds, change.guild)
    |> result.map(fn(one) { one.name })
    |> result.unwrap("")
  let asked = AskedChange(change:, guild_name:, sent_ms: now_ms)
  let refused = fn() {
    refusal(
      state,
      state.realm_id,
      number(change.guild),
      "",
      guild_result.UnableToProcess,
    )
  }
  case state.invites.sent, state.changes {
    Some(_), _ -> refused()
    None, NoChange -> telling(state, player, asked, waiting: [])
    None, ChangeOut(waiting:) ->
      case overtaking(waiting, asked), list.length(waiting) < waiting_changes {
        Ok(waiting), _ -> #(State(..state, changes: ChangeOut(waiting:)), [])
        Error(Nil), True -> {
          let waiting = list.append(waiting, [asked])
          #(State(..state, changes: ChangeOut(waiting:)), [])
        }
        Error(Nil), False -> refused()
      }
  }
}

/// The waiting changes with `asked` in the place of those it makes void: the client writes a
/// rank's whole tab rights word for each tab it changes (`GuildBank.lua`), so only the last of
/// one rank need be told. `Error(Nil)` when none is.
fn overtaking(
  waiting: List(AskedChange),
  asked: AskedChange,
) -> Result(List(AskedChange), Nil) {
  let rank = rights_word_of(asked.change)
  let void = fn(other: AskedChange) {
    option.is_some(rank) && rights_word_of(other.change) == rank
  }
  case list.any(waiting, void) {
    False -> Error(Nil)
    True ->
      Ok(
        list.map(waiting, fn(other) {
          case void(other) {
            True -> asked
            False -> other
          }
        }),
      )
  }
}

/// The guild and the rank slot whose tab rights word a change writes, when it writes one.
fn rights_word_of(change: store.GuildChange) -> Option(#(GuildId, Int)) {
  case change {
    store.SetRankBank(guild:, rank_index:, value: store.TabRights(_)) ->
      Some(#(guild, rank_index))
    _ -> None
  }
}

/// The change told to the service ended: the first that waits is told.
fn next_change(state: State, player: Player) -> #(State, List(Effect)) {
  case state.changes {
    ChangeOut(waiting: [next, ..waiting]) ->
      telling(state, player, next, waiting:)
    ChangeOut(waiting: []) | NoChange -> #(
      State(..state, changes: NoChange),
      [],
    )
  }
}

/// The change `asked` told to the service, with `waiting` behind it.
fn telling(
  state: State,
  player: Player,
  asked: AskedChange,
  waiting waiting: List(AskedChange),
) -> #(State, List(Effect)) {
  let told =
    Change(
      change: asked.change,
      guild_name: asked.guild_name,
      account_id: player.account_id,
      session_epoch: player.session_epoch,
      sent_ms: asked.sent_ms,
    )
  #(State(..state, changes: ChangeOut(waiting:)), [tell(player, told)])
}

/// An invite by name, checked against the view: the character's guild, its rank's right to
/// invite, room in the guild and nothing else out.
fn invite(
  state: State,
  player: Player,
  request: GuildOperationRequest,
) -> #(State, List(Effect)) {
  let refused = fn(name, code) {
    refusal(state, state.realm_id, request.guild_id, name, code)
  }
  case shown_membership(state, request.guild_id) {
    Error(code) -> refused("", code)
    Ok(guild) -> {
      let may = guild_change.may_invite(permissions: own_rights(guild))
      case may, guild.member_count >= guild.kind.member_cap, busy(state) {
        False, _, _ -> refused("", guild_result.RankLacksSufficientPermissions)
        True, True, _ ->
          refused(request.name, guild_result.CannotInviteGuildFull)
        True, False, True -> refused("", guild_result.UnableToProcess)
        True, False, False ->
          inviting(
            state,
            guild_invite.start(
              invites: state.invites,
              from: player.connection,
              inviter: player.character_id,
              inviter_name: player.name,
              guild: guild.guild_id,
              kind: guild.kind,
              guild_name: guild.name,
              name: request.name,
            ),
          )
      }
    }
  }
}

/// The invite rule's new state and what it decided, as the feature's effects.
fn inviting(
  state: State,
  decided: #(guild_invite.Invites, List(guild_invite.Effect)),
) -> #(State, List(Effect)) {
  let #(invites, effects) = decided
  let effects =
    list.map(effects, fn(effect) {
      case effect {
        guild_invite.Shell(effect:) -> Shell(Inviting(effect:))
        guild_invite.Said(guild:, name:, result:) ->
          notice(
            state.realm_id,
            guild_id: number(guild),
            rank_index: 0,
            name:,
            result:,
          )
        guild_invite.Shown(invitation:) ->
          sent(
            invite_message.message_id,
            invite_message.GuildInvite(
              guild_name: invitation.guild_name,
              inviter_name: invitation.inviter_name,
              flags: 0,
              guild_type: invitation.kind.guild_type,
              field_5: 0,
            ),
            invite_message.encode,
          )
      }
    })
  #(State(..state, invites:), effects)
}

/// The service told this connection something. One that comes while the watch is down, or for a
/// character the connection does not play, is dropped. `now_unix_ms` is the wall clock, which
/// the guild's age is counted by.
pub fn delivered(
  state state: State,
  player player: Player,
  addressed addressed: Addressed,
  now_unix_ms now_unix_ms: Int,
) -> #(State, List(Effect)) {
  let #(state, effects) = taken(state, player, addressed, now_unix_ms)
  let #(state, entered) = unsettled_by_hidden_tab(state, player)
  #(state, list.append(effects, entered))
}

fn taken(
  state: State,
  player: Player,
  addressed: Addressed,
  now_unix_ms: Int,
) -> #(State, List(Effect)) {
  case state.service {
    Up(..) if addressed.to == player.character_id -> {
      let state = State(..state, service: Up(again: False))
      case addressed.delivery {
        PerkUnlocked(guild:, perk:) -> {
          let state = perk_kept(state, guild, perk, None)
          noticed(state, guild, [
            Send(guild_bank.perk_unlocked(
              realm_id: state.realm_id,
              guild_id: number(guild),
              perk_id: perk,
            )),
          ])
        }
        PerkActive(guild:, perk:, active_until_ms:, own:) -> {
          let state = perk_kept(state, guild, perk, Some(active_until_ms))
          let #(state, shown) =
            noticed(state, guild, [
              perk_activated(
                state.realm_id,
                guild,
                perk,
                active_until_ms,
                now_unix_ms,
              ),
            ])
          // The guild has paid for the creature, whatever the view holds.
          let called = case
            own,
            guild_perk_bonus.summon(tables: player.tables, perk:)
          {
            True, Some(summon) -> [
              Calls(creature_id: summon.creature_id, lasts_ms: summon.lasts_ms),
            ]
            _, _ -> []
          }
          #(state, list.append(shown, called))
        }
        PerkEnded(guild:, perk:) -> {
          let state = perk_kept(state, guild, perk, None)
          noticed(state, guild, [perk_ended(state.realm_id, guild, perk)])
        }
        NewsRead(guild:, read: Ok(lines)) ->
          noticed(State(..state, news: NewsHeld), guild, [
            news_frame(state.realm_id, guild, lines, now_unix_ms),
          ])
        NewsRead(guild:, read: Error(code)) ->
          refusal(
            State(..state, news: NewsNotAsked),
            state.realm_id,
            number(guild),
            "",
            code,
          )
        NewsAdded(guild:, line:) ->
          case state.news {
            NewsHeld ->
              noticed(state, guild, [
                sent(
                  guild_log_line.message_id,
                  GuildLogLine(
                    realm_id: state.realm_id,
                    guild_id: number(guild),
                    entry: news_entry(line, now_unix_ms),
                  ),
                  guild_log_line.encode,
                ),
              ])
            NewsNotAsked | NewsAsked -> #(state, [])
          }
        // One that answers an earlier Enter was read before what the last one tells of, a
        // founding say.
        Standing(guilds:, enter_number:) ->
          case enter_number == state.enter_number {
            True ->
              standing(
                state:,
                tables: player.tables,
                counted: guilds,
                now_unix_ms:,
              )
            False -> #(state, [])
          }
        // On a view that does not hold, the standing that makes it hold brings the change.
        GuildAdded(counted) if state.settled ->
          added(state, player.tables, counted, now_unix_ms)
        GuildGone(guild) if state.settled -> gone(state, guild)
        GuildAdded(..) | GuildGone(..) -> #(state, [])
        Unsettled -> empty_list(State(..state, settled: False))
        MemberChanged(guild:, member:, member_count:, online_count:) -> {
          let state =
            kept(state, guild, fn(shown) {
              let own = member.row.character_id == player.character_id
              GuildStanding(..shown, member_count:, member: case own {
                True -> member.row
                False -> shown.member
              })
            })
          noticed(state, guild, [
            sent(
              guild_member_change.message_id,
              GuildMemberChange(
                realm_id: state.realm_id,
                guild_id: number(guild),
                member: record(state.realm_id, member),
                member_count:,
                online_count:,
              ),
              guild_member_change.encode,
            ),
          ])
        }
        MemberGone(guild:, member:, member_count:, online_count:) ->
          noticed(
            kept(state, guild, fn(shown) {
              GuildStanding(..shown, member_count:)
            }),
            guild,
            [
              sent(
                guild_member_removed.message_id,
                GuildMemberRemoved(
                  realm_id: state.realm_id,
                  guild_id: number(guild),
                  removed_realm_id: state.realm_id,
                  removed_character_id: store.character_id_number(member),
                  member_count:,
                  online_count:,
                ),
                guild_member_removed.encode,
              ),
            ],
          )
        Notice(guild:, result:, name:, rank_index:) ->
          noticed(state, guild, [
            notice(
              state.realm_id,
              guild_id: number(guild),
              rank_index:,
              name:,
              result:,
            ),
          ])
        RosterPart(guild:, members:, done:) ->
          noticed(state, guild, [
            sent(
              guild_roster.message_id,
              GuildRoster(
                realm_id: state.realm_id,
                guild_id: number(guild),
                members: list.map(members, record(state.realm_id, _)),
                done: case done {
                  True -> 1
                  False -> 0
                },
              ),
              guild_roster.encode,
            ),
          ])
        RanksChanged(guild:, ranks:) -> {
          let state =
            kept(state, guild, fn(shown) { GuildStanding(..shown, ranks:) })
          noticed(state, guild, [
            ranks_frame(state.realm_id, number(guild), ranks),
          ])
        }
        MessageChanged(guild:, text:) -> {
          let state =
            kept(state, guild, fn(shown) {
              GuildStanding(..shown, message_of_the_day: text)
            })
          noticed(state, guild, [
            sent(
              guild_message_of_the_day.message_id,
              GuildMessageOfTheDay(
                realm_id: state.realm_id,
                guild_id: number(guild),
                text:,
              ),
              guild_message_of_the_day.encode,
            ),
          ])
        }
        InfoChanged(guild:, text:) -> {
          let state =
            kept(state, guild, fn(shown) {
              GuildStanding(..shown, info_message: text)
            })
          noticed(state, guild, [
            sent(
              guild_info_message.message_id,
              GuildInfoMessage(
                realm_id: state.realm_id,
                guild_id: number(guild),
                text:,
              ),
              guild_info_message.encode,
            ),
          ])
        }
        InfluenceChanged(guild:, influence:, bonus_used:) ->
          funds_shown(
            kept(state, guild, fn(shown) {
              GuildStanding(..shown, influence:, bonus_used:)
            }),
            player,
            guild,
          )
        TabBought(guild:, tab:) -> {
          let state =
            kept(state, guild, fn(shown) {
              // Its tabs are bought in order, so the new one is the last and has no name.
              GuildStanding(
                ..shown,
                bank_tabs: list.append(shown.bank_tabs, [""]),
              )
            })
          noticed(
            state,
            guild,
            list.map(
              guild_bank.tab_bought(
                realm_id: state.realm_id,
                guild_id: number(guild),
                tab:,
              ),
              Send,
            ),
          )
        }
        TabNamesChanged(guild:, names:) -> {
          let state =
            kept(state, guild, fn(shown) {
              GuildStanding(..shown, bank_tabs: names)
            })
          noticed(state, guild, [
            Send(guild_bank.names(
              realm_id: state.realm_id,
              guild_id: number(guild),
              names:,
            )),
          ])
        }
        // The answer of the character's own ask reaches it as that ask's answer.
        guilds_rule.BankAnswered(..) -> #(state, [])
        guilds_rule.BannerChanged(guild:, banner:) -> {
          let new =
            kept(state, guild, fn(shown) { GuildStanding(..shown, banner:) })
          let #(new, told) =
            noticed(new, guild, [
              standard_changed(new.realm_id, guild, banner),
            ])
          // The unit draws the new holomark whether the client's window holds or not: the
          // next standing would find the view holding this banner already.
          #(new, list.append(told, shows(old: state, new:)))
        }
        guilds_rule.FlagsChanged(guild:, flags:) -> {
          let state =
            kept(state, guild, fn(shown) { GuildStanding(..shown, flags:) })
          noticed(state, guild, [
            sent(
              guild_flags.message_id,
              GuildFlags(
                realm_id: state.realm_id,
                guild_id: number(guild),
                flags:,
              ),
              guild_flags.encode,
            ),
          ])
        }
        FundsChanged(guild:, money:) ->
          funds_shown(
            kept(state, guild, fn(shown) {
              GuildStanding(..shown, bank_money: money)
            }),
            player,
            guild,
          )
        BankUseChanged(guild:, bank_use:) -> {
          let state =
            kept(state, guild, fn(shown) { GuildStanding(..shown, bank_use:) })
          noticed(state, guild, [own_use(state.realm_id, guild, bank_use)])
        }
        TabRead(guild:, tab:, read:) ->
          case held_guild(state, number(guild)), read {
            Ok(shown), Ok(items) ->
              tab_read(state, player, shown, tab, items, now_unix_ms)
            Ok(_), Error(code) ->
              refusal(state, state.realm_id, number(guild), "", code)
            Error(Nil), _ -> #(state, [])
          }
        BankItemsChanged(guild:, news:) ->
          bank_changed(state:, player:, guild:, news:, now_unix_ms:)
        BankLogRead(guild:, log:, entries:) ->
          noticed(state, guild, [
            Send(guild_bank.log(
              realm_id: state.realm_id,
              guild_id: number(guild),
              log:,
              entries:,
              now_unix_ms:,
            )),
          ])
        BankMailed -> #(state, [Mailed])
        Done(ends:, guild:, name:, result:, rank_index:) -> {
          let shown = case result {
            Some(code) -> [
              notice(
                state.realm_id,
                guild_id: number(guild),
                rank_index:,
                name: subject(player, code, name),
                result: code,
              ),
            ]
            None -> []
          }
          let #(state, told) = case ends {
            RosterRequest -> #(
              State(
                ..state,
                rosters_out: list.filter(state.rosters_out, fn(out) {
                  out != guild
                }),
              ),
              [],
            )
            ChangeRequest -> next_change(state, player)
            LogRequest -> #(State(..state, logs_out: []), [])
          }
          #(state, list.append(shown, told))
        }
      }
    }
    Up(..) | Down | Unwatched -> #(state, [])
  }
}

/// The name the client's text of a request's end is about: the player that could not join for
/// the three results that name it (LocalizedText rows 470405, 470457 and 470491), else
/// `name`.
fn subject(player: Player, result: GuildResult, name: String) -> String {
  let of_player =
    result == guild_result.CharacterCannotJoinMoreGuilds
    || result == guild_result.CannotInviteGuildFull
    || result == guild_result.AlreadyAMember
  case of_player {
    True -> player.name
    False -> name
  }
}

/// 0x4A1 with what the character has taken from the bank today.
fn own_use(realm_id: Int, guild: GuildId, bank_use: store.BankUse) -> Effect {
  Send(guild_bank.own_use(realm_id:, guild_id: number(guild), use_: bank_use))
}

/// 0x48D with all it carries of the guild as the view holds it, only while the client shows
/// that guild.
fn funds_shown(
  state: State,
  player: Player,
  guild: GuildId,
) -> #(State, List(Effect)) {
  case held(state, number(guild)) {
    Ok(shown) -> #(state, [funds(state.realm_id, player.tables, shown)])
    Error(Nil) -> #(state, [])
  }
}

/// 0x48D with the guild's influence, bonus and money.
fn funds(
  realm_id: Int,
  tables: table_store.Tables,
  guild: GuildStanding,
) -> Effect {
  Send(guild_bank.funds(
    realm_id:,
    guild_id: number(guild.guild_id),
    influence: guild.influence,
    bonus_left: guild_bank.bonus_left(tables:, used: guild.bonus_used),
    money: guild.bank_money,
  ))
}

/// The view with what the service told of one of its guilds, which the character's rights
/// and its invites are checked against.
fn kept(
  state: State,
  guild: GuildId,
  change: fn(GuildStanding) -> GuildStanding,
) -> State {
  let guilds =
    list.map(state.guilds, fn(one) {
      case one.guild_id == guild {
        True -> change(one)
        False -> one
      }
    })
  State(..state, guilds:)
}

/// The character founded a guild or a circle: the standing it starts with is added to the
/// view, the result is told, and the service is told Enter.
pub fn founded(
  state state: State,
  player player: Player,
  guild guild: GuildStanding,
  now_unix_ms now_unix_ms: Int,
) -> #(State, List(Effect)) {
  let #(state, taken) =
    added(state, player.tables, Counted(guild:, online_count: 1), now_unix_ms)
  let told =
    notice(
      state.realm_id,
      guild_id: number(guild.guild_id),
      rank_index: 0,
      name: guild.name,
      result: guild_result.YouCreated,
    )
  let #(state, entered) = case state.service {
    Up(..) -> {
      let #(state, entered) = entering(state, player, False)
      #(state, [entered])
    }
    Unwatched | Down -> #(state, [])
  }
  #(state, list.flatten([taken, [told], entered]))
}

/// The client's founding or its answer to an invitation it does not hold (with no guild,
/// `guild_id` 0), or its money move with the guild `guild_id`, is refused with `result`.
pub fn refused(
  state state: State,
  guild_id guild_id: Int,
  result result: GuildResult,
) -> List(Effect) {
  [notice(state.realm_id, guild_id:, rank_index: 0, name: "", result:)]
}

/// The frames of a notice about the guild `guild`, only while the client shows that guild and
/// the view holds.
fn noticed(
  state: State,
  guild: GuildId,
  effects: List(Effect),
) -> #(State, List(Effect)) {
  case held(state, number(guild)) {
    Ok(_) -> #(state, effects)
    Error(Nil) -> #(state, [])
  }
}

/// 0x497 with no guild, if none went since the world entry, so that the client's guild window
/// does not wait.
fn empty_list(state: State) -> #(State, List(Effect)) {
  case state.listed {
    True -> #(state, [])
    False -> #(State(..state, listed: True), [list_frame([], None)])
  }
}

/// Takes a standing: the channels, the view, what the client is sent of it, the nameplate's
/// flag when another one is shown, then what the unit shows.
fn standing(
  state state: State,
  tables tables: table_store.Tables,
  counted counted: List(guilds_rule.Counted),
  now_unix_ms now_unix_ms: Int,
) -> #(State, List(Effect)) {
  let guilds = list.map(counted, fn(one) { one.guild })
  let old = the_guild(state)
  let new = guild_among(guilds)
  // Changes of the tabs may have been missed while the view did not hold: the client drops
  // what the guild's hold on 0x495.
  let dropped = case !state.settled && state.listed, old {
    True, Some(old) ->
      case membership(guilds, old.guild_id) {
        Ok(_) -> [removed(state.realm_id, old)]
        Error(Nil) -> []
      }
    _, _ -> []
  }
  let gone = case state.listed {
    True ->
      not_among(state.guilds, guilds)
      |> list.map(removed(state.realm_id, _))
    False -> []
  }
  let loaded = case dropped, same_guild(old:, new:) {
    [], True -> state.loaded
    _, _ -> dict.new()
  }
  // A guild the client is given anew holds no news list.
  let news = case option.map(new, alike(state, _)) {
    Some(True) -> state.news
    Some(False) | None -> NewsNotAsked
  }
  let held =
    State(..state, guilds:, loaded:, news:, settled: True, listed: True)
  let #(frames, moved) = case state.listed {
    False -> #(
      [
        list_frame(
          list.map(counted, fn(one) {
            #(
              data(tables, one.guild, one.online_count, now_unix_ms),
              own_record(state.realm_id, one.guild.member),
              guild_bank.state(one.guild.bank_use),
            )
          }),
          shown_id(held),
        ),
      ],
      [],
    )
    True -> #(
      list.flat_map(counted, told_of_standing(
        state,
        tables,
        _,
        shown_id(held),
        now_unix_ms,
      )),
      nameplate_moved(old: state, new: held),
    )
  }
  #(
    held,
    // The unit writes the nameplate for the player too, after the frame that gives the guild.
    list.flatten([
      channels_moved(old: state.guilds, new: guilds),
      dropped,
      gone,
      frames,
      moved,
      shows(old: state, new: held),
    ]),
  )
}

/// Whether the client holds `guild` as a standing of it would show it, but for what 0x48D and
/// 0x4A1 carry.
fn alike(state: State, guild: GuildStanding) -> Bool {
  state.listed
  && state.settled
  && shown_alike(
    membership(state.guilds, guild.guild_id) |> option.from_result,
    guild,
  )
}

/// What a client that holds its list is told of one guild or circle of a standing.
fn told_of_standing(
  state: State,
  tables: table_store.Tables,
  counted: guilds_rule.Counted,
  shown: Option(GuildId),
  now_unix_ms: Int,
) -> List(Effect) {
  let guild = counted.guild
  let old = membership(state.guilds, guild.guild_id) |> option.from_result
  // The client takes a 0x493 as a guild joined: it shows the message of the day again, so a
  // change it has a frame for is sent in that frame.
  case alike(state, guild) {
    True ->
      list.flatten([
        perks_moved(state.realm_id, old, guild, now_unix_ms),
        case funds_alike(old, guild) {
          True -> []
          False -> [funds(state.realm_id, tables, guild)]
        },
        case use_alike(old, guild) {
          True -> []
          False -> [own_use(state.realm_id, guild.guild_id, guild.bank_use)]
        },
        case banner_of(old) == Some(guild.banner) {
          True -> []
          False -> [
            standard_changed(state.realm_id, guild.guild_id, guild.banner),
          ]
        },
      ])
    False -> [
      joined_frame(state.realm_id, tables, counted, shown, now_unix_ms),
    ]
  }
}

/// 0x493: a guild or circle the client is given whole. Its flag is set only for `shown`, the
/// one whose name the nameplate shows: the client writes the flag of this guild alone, so a
/// clear one would take the nameplate from it (`opcode.0x4ac`).
fn joined_frame(
  realm_id: Int,
  tables: table_store.Tables,
  counted: guilds_rule.Counted,
  shown: Option(GuildId),
  now_unix_ms: Int,
) -> Effect {
  let guild = counted.guild
  sent(
    guild_joined.message_id,
    GuildJoined(
      guild: data(tables, guild, counted.online_count, now_unix_ms),
      member: own_record(realm_id, guild.member),
      bank_state: guild_bank.state(guild.bank_use),
      nameplate_flag: case shown == Some(guild.guild_id) {
        True -> 1
        False -> 0
      },
    ),
    guild_joined.encode,
  )
}

/// A guild or circle added at the end of the view. Before the first 0x497 it has no frame of
/// its own, since that one brings it. One the view holds is left: a standing read after a
/// founding can come before the founding's own answer.
fn added(
  state: State,
  tables: table_store.Tables,
  counted: guilds_rule.Counted,
  now_unix_ms: Int,
) -> #(State, List(Effect)) {
  let held = membership(state.guilds, counted.guild.guild_id)
  use <- bool.guard(result.is_ok(held), #(state, []))
  let guilds = list.append(state.guilds, [counted.guild])
  let frames = case state.listed {
    True -> [
      joined_frame(
        state.realm_id,
        tables,
        counted,
        shown_id(State(..state, guilds:)),
        now_unix_ms,
      ),
    ]
    False -> []
  }
  regrouped(state, guilds, frames)
}

/// A guild or circle taken out of the view.
fn gone(state: State, guild: GuildId) -> #(State, List(Effect)) {
  case membership(state.guilds, guild) {
    Error(Nil) -> #(state, [])
    Ok(left) ->
      regrouped(
        state,
        list.filter(state.guilds, fn(one) { one.guild_id != guild }),
        [removed(state.realm_id, left)],
      )
  }
}

/// The view with `guilds` in place of its own, one added or taken out: the channels, the
/// loaded tabs and the news list follow, and `frames` go before the nameplate's flag and what
/// the unit shows.
fn regrouped(
  state: State,
  guilds: List(GuildStanding),
  frames: List(Effect),
) -> #(State, List(Effect)) {
  let #(loaded, news) = case
    same_guild(old: the_guild(state), new: guild_among(guilds))
  {
    True -> #(state.loaded, state.news)
    False -> #(dict.new(), NewsNotAsked)
  }
  let new = State(..state, guilds:, loaded:, news:)
  let moved = case state.listed {
    True -> nameplate_moved(old: state, new:)
    False -> []
  }
  #(
    new,
    list.flatten([
      channels_moved(old: state.guilds, new: guilds),
      frames,
      moved,
      shows(old: state, new:),
    ]),
  )
}

/// The guilds and circles of `guilds` that `others` does not hold.
fn not_among(
  guilds: List(GuildStanding),
  others: List(GuildStanding),
) -> List(GuildStanding) {
  list.filter(guilds, fn(one) {
    result.is_error(membership(others, one.guild_id))
  })
}

/// The chat channel of each guild and circle that is gone left, then that of each new one
/// joined.
fn channels_moved(
  old old: List(GuildStanding),
  new new: List(GuildStanding),
) -> List(Effect) {
  list.append(
    list.map(not_among(old, new), fn(guild) { LeaveChannel(guild.guild_id) }),
    list.map(not_among(new, old), fn(guild) { JoinChannel(guild.guild_id) }),
  )
  |> list.map(Shell)
}

/// 0x4AC, when the nameplate moves from one guild or circle to another: the client sets its
/// flag there and clears the others (`opcode.0x4ac`). The first one a character comes to hold
/// needs none, since its 0x493 sets the flag and no other holds one.
fn nameplate_moved(old old: State, new new: State) -> List(Effect) {
  case shown_id(old), shown_id(new) {
    Some(before), Some(after) if before != after -> [
      sent(
        guild_nameplate_change.message_id,
        GuildNameplateChange(realm_id: new.realm_id, guild_id: number(after)),
        guild_nameplate_change.encode,
      ),
    ]
    Some(_), _ | None, _ -> []
  }
}

fn same_guild(
  old old: Option(GuildStanding),
  new new: Option(GuildStanding),
) -> Bool {
  option.map(old, fn(guild) { guild.guild_id })
  == option.map(new, fn(guild) { guild.guild_id })
}

/// 0x4D0: the guild's standard.
fn standard_changed(
  realm_id: Int,
  guild: GuildId,
  standard: GuildStandard,
) -> Effect {
  sent(
    guild_standard_changed.message_id,
    GuildStandardChanged(realm_id:, guild_id: number(guild), standard:),
    guild_standard_changed.encode,
  )
}

/// 0x495: the character's guild is gone, with all the client holds of it.
fn removed(realm_id: Int, guild: GuildStanding) -> Effect {
  sent(
    guild_removed.message_id,
    GuildRemoved(realm_id:, guild_id: number(guild.guild_id)),
    guild_removed.encode,
  )
}

/// Whether the client shows `old` as it would show `guild`, but for what 0x48D and 0x4A1
/// carry.
fn shown_alike(old: Option(GuildStanding), guild: GuildStanding) -> Bool {
  case old {
    None -> False
    Some(old) ->
      old.guild_id == guild.guild_id
      && old.name == guild.name
      && old.message_of_the_day == guild.message_of_the_day
      && old.info_message == guild.info_message
      && old.ranks == guild.ranks
      && old.bank_tabs == guild.bank_tabs
      && old.flags == guild.flags
      && old.member.rank_index == guild.member.rank_index
  }
}

/// Whether what 0x48D carries of `old` is as it is of `guild`.
fn funds_alike(old: Option(GuildStanding), guild: GuildStanding) -> Bool {
  case old {
    None -> False
    Some(old) ->
      old.influence == guild.influence
      && old.bonus_used == guild.bonus_used
      && old.bank_money == guild.bank_money
  }
}

/// Whether what 0x4A1 carries of `old` is as it is of `guild`.
fn use_alike(old: Option(GuildStanding), guild: GuildStanding) -> Bool {
  option.map(old, fn(old) { old.bank_use }) == Some(guild.bank_use)
}

/// What the character's unit shows of its guilds: the name and type of the one its nameplate
/// shows and the ids of all, for a unit made after the standing came.
pub fn nameplate(state state: State) -> Option(Nameplate) {
  option.map(shown(state), fn(guild) {
    Nameplate(
      name: guild.name,
      guild_type: guild.kind.guild_type,
      guild_ids: list.map(state.guilds, fn(one) { number(one.guild_id) }),
    )
  })
}

/// The banner the character's holomark is drawn from: its guild's, while the nameplate shows
/// the guild.
pub fn banner(state state: State) -> Option(GuildStandard) {
  case shown(state) {
    Some(guild) if guild.kind == guild_kind.guild -> Some(guild.banner)
    Some(_) | None -> None
  }
}

fn banner_of(guild: Option(GuildStanding)) -> Option(GuildStandard) {
  option.map(guild, fn(guild) { guild.banner })
}

/// `Shows` when what the unit shows of the guilds differs between two views.
fn shows(old old: State, new new: State) -> List(Effect) {
  case nameplate(old) == nameplate(new) && banner(old) == banner(new) {
    True -> []
    False -> [Shows]
  }
}

/// Whether the character may say a line on this channel of the guild or circle `channel_id`:
/// it holds that one, the channel is one of its kind and its rank has the channel's right. A
/// view that does not hold has no channel.
pub fn may_say(
  state state: State,
  channel_type channel_type: ChannelType,
  channel_id channel_id: Int,
) -> Result(Nil, ChatChannelResult) {
  case state.service, held_channel(state, channel_type, channel_id) {
    Up(..), Ok(guild) -> {
      let rights = own_rights(guild)
      let may = case channel_type == chat_channel.GuildOfficer {
        True -> guild_change.may_chat_as_officer(permissions: rights)
        False -> guild_change.may_chat(permissions: rights)
      }
      case may, channel_type == chat_channel.GuildOfficer {
        True, _ -> Ok(Nil)
        False, True -> Error(chat_channel_result.NotGuildOfficer)
        False, False -> Error(chat_channel_result.NoPermissions)
      }
    }
    Up(..), Error(Nil) | Down, _ | Unwatched, _ ->
      Error(chat_channel_result.DoesntExist)
  }
}

/// Whether the character's client is shown a line told on this channel of the guild or circle
/// `channel_id`: it holds that one, and officer chat shows only to the officers.
pub fn hears(
  state state: State,
  channel_type channel_type: ChannelType,
  channel_id channel_id: Int,
) -> Bool {
  case held_channel(state, channel_type, channel_id) {
    Ok(guild) ->
      channel_type != chat_channel.GuildOfficer
      || guild_change.may_chat_as_officer(permissions: own_rights(guild))
    Error(Nil) -> False
  }
}

/// The guild or circle of the id `guild_id` as the view holds it, if it does.
fn held(state: State, guild_id: Int) -> Result(GuildStanding, Nil) {
  case state.settled {
    True -> membership(state.guilds, GuildId(guild_id))
    False -> Error(Nil)
  }
}

/// As `held`, for what only a guild has.
fn held_guild(state: State, guild_id: Int) -> Result(GuildStanding, Nil) {
  let named = GuildId(guild_id)
  case state.settled, the_guild(state) {
    True, Some(guild) if guild.guild_id == named -> Ok(guild)
    _, _ -> Error(Nil)
  }
}

/// As `held`, when the channel is one of that group's kind.
fn held_channel(
  state: State,
  channel_type: ChannelType,
  guild_id: Int,
) -> Result(GuildStanding, Nil) {
  use guild <- result.try(held(state, guild_id))
  case list.contains(guild.kind.chat_channels, chat_channel.id(channel_type)) {
    True -> Ok(guild)
    False -> Error(Nil)
  }
}

/// The permission word of the character's rank, 0 for a rank the view does not hold.
fn own_rights(guild: GuildStanding) -> Int {
  own_rank(guild)
  |> result.map(fn(rank) { rank.permissions })
  |> result.unwrap(0)
}

/// The character's rank, when the view holds it.
fn own_rank(guild: GuildStanding) -> Result(store.GuildRank, Nil) {
  list.find(guild.ranks, fn(rank) { rank.rank_index == guild.member.rank_index })
}

/// A watch ended; `Error(Nil)` when it is not the feature's.
pub fn watch_ended(
  state state: State,
  player player: Player,
  watch watch: WatchId,
  end end: EndKind,
) -> Result(#(State, List(Effect)), Nil) {
  case state.service, watch == service_watch {
    Up(again:), True ->
      case end, again {
        step.Stopped, _ -> Ok(#(state, []))
        step.Crashed, False -> {
          let state =
            State(
              ..state,
              settled: False,
              rosters_out: [],
              logs_out: [],
              changes: NoChange,
            )
          Ok(watching(state:, player:, again: True))
        }
        step.Crashed, True -> {
          let #(state, effects) =
            empty_list(
              State(
                ..state,
                service: Down,
                rosters_out: [],
                logs_out: [],
                changes: NoChange,
              ),
            )
          Ok(#(
            state,
            list.append(effects, [Shell(StartsRetry(after_ms: retry_ms))]),
          ))
        }
      }
    Up(..), False | Down, _ | Unwatched, _ ->
      guild_invite.watch_ended(invites: state.invites, watch:)
      |> result.map(inviting(state, _))
  }
}

/// The retry timer fired.
pub fn retry_due(
  state state: State,
  player player: Player,
) -> #(State, List(Effect)) {
  case state.service {
    Down -> watching(state:, player:, again: True)
    Up(..) | Unwatched -> #(state, [])
  }
}

/// What another player's connection told this one about a guild invite. `ignores` are the
/// characters the player ignores.
pub fn told(
  state state: State,
  player player: Player,
  tell tell: Tell,
  ignores ignores: List(Int),
) -> #(State, List(Effect)) {
  case tell {
    guild_tell.Invite(invitation:, invitee: name) -> {
      let invitee =
        guild_invite.Invitee(
          name: player.name,
          member: result.is_ok(membership(state.guilds, invitation.guild)),
          full: guild_kind.full(
            kind: invitation.kind,
            held: list.map(state.guilds, fn(one) { one.kind }),
          ),
          settled: state.settled,
          ignores: list.contains(
            ignores,
            store.character_id_number(invitation.inviter),
          ),
        )
      inviting(
        state,
        guild_invite.invited(
          invites: state.invites,
          invitation:,
          name:,
          invitee:,
        ),
      )
    }
    guild_tell.Held(..)
    | guild_tell.Refused(..)
    | guild_tell.Declined(..)
    | guild_tell.Expired(..) ->
      inviting(
        state,
        guild_invite.replied(
          invites: state.invites,
          own: player.character_id,
          tell:,
        ),
      )
  }
}

/// The client's answer to the guild invite it was shown (0x0490). An accept asks the service
/// for the join; one it cannot ask now is told both players.
pub fn invite_answered(
  state state: State,
  player player: Player,
  accepted accepted: Bool,
  now_ms now_ms: Int,
) -> #(State, List(Effect)) {
  let #(invites, answered, effects) =
    guild_invite.answered(invites: state.invites, accepted:)
  let #(state, effects) = inviting(state, #(invites, effects))
  case answered {
    // The window of a circle's invitation stays open when the invitation runs out
    // (`lua.CirclesMain.invite_window`), so an accept may find none held.
    guild_invite.NothingHeld if accepted -> {
      let none =
        refused(state:, guild_id: 0, result: guild_result.NoPendingInvites)
      #(state, list.append(effects, none))
    }
    guild_invite.NothingHeld | guild_invite.Declined -> #(state, effects)
    guild_invite.Accepted(held:) -> {
      let guild = held.invitation.guild
      case state.service, busy(state) {
        Up(..), False -> {
          let join = store.Join(guild:, inviter: held.invitation.inviter)
          let asked =
            AskedChange(
              change: join,
              guild_name: held.invitation.guild_name,
              sent_ms: now_ms,
            )
          let #(state, told) = telling(state, player, asked, waiting: [])
          #(state, list.append(effects, told))
        }
        Up(..), True | Down, _ | Unwatched, _ -> {
          let unable =
            notice(
              state.realm_id,
              guild_id: number(guild),
              rank_index: 0,
              name: "",
              result: guild_result.UnableToProcess,
            )
          let expired = Shell(Inviting(guild_invite.expired(held)))
          #(state, list.append(effects, [unable, expired]))
        }
      }
    }
  }
}

/// The timer of the held invite numbered `number` fired.
pub fn invite_due(
  state state: State,
  number number: Int,
) -> #(State, List(Effect)) {
  inviting(state, guild_invite.due(invites: state.invites, number:))
}

/// The number 0x4B3 adds to a tab in its data (`0x14057f920`).
const tab_data_base = 100

/// The server's gaps in what a connection does about guilds, for the coverage measure.
pub fn gaps() -> List(gap.Entry) {
  list.map(
    [
      "The guild operations of a vote and recruitment (0x04B1) are answered UnableToProcess.",
      "A paid guild summon that does not appear (the map refuses the creature, the store's answer is lost, or the member who activated it is gone before the answer) leaves its influence spent and the perk active for its ten minutes.",
      "A member whose character is deleted leaves its guild without a line in the guild's news list.",
      "A guild perk that needs a guild achievement (the money bonus, the repair vendor and the flask perks 16, 21 and 25) cannot be bought: guild achievements are not built.",
      "The other guild flask perks can be bought and do nothing: the flasks are not built.",
      "The guild's experience bonus does not raise path experience: no client text says that it does.",
      "No achievement line (type 0) is sent in a guild's news list.",
      "An open guild perks window does not redraw when a perk ends: the client's add-on misses the event (guild.perk_window_end).",
      "An item dragged between the bags and a bank tab onto another item is refused, not swapped (0x0473).",
      "That one withdrawal of an item counts one against a rank's daily limit, whatever its count, is a guess.",
      "That the guild's 5% of looted money is rounded down to whole credits is a guess.",
      "The authenticator bit of a rank's tab rights is stored and never asked for.",
      "The bank window's own use of today is not renewed at midnight (UTC): it shows the old day's until the next money move or item withdrawal.",
      "The war party bank (interaction kind 73) is refused.",
      "The letter that brings a disbanded guild's money shows no sender's name: the client has no text for the name of its creature.",
      "War coins (0x048D) are not built and sent as 0.",
      "The influence of a kill, a tenth of its experience and as much again while the day's bonus lasts, is a guess: the client holds no amount.",
      "Quests, dungeons and events give no influence of their own: no source in the client was found for one.",
      "The influence of the last 10 s of kills is lost when the guilds service stops.",
      "What is left of the day's bonus, on a client that stays in the world over midnight (UTC), is the old day's until the guild's influence next changes, which it does not at the cap, or the character logs in or gains a level.",
      "Each change of the guild's influence or money shows \"success\" for 1.5 s to a member who has the bank window's Cash page open: the client does so for every 0x048D.",
      "Which of the holomark's three item slots is the left, the right and the back mark is read from the names of the client's ItemSlot and ItemDisplay rows: no retail unit with a mark was seen.",
      "A banner's colours reach the item visuals and change nothing to see, since no banner display has a dye map.",
      "A guild's standard is not planted as an object in the world and not shown in a house.",
      "The second request that sets a guild's standard (0x04CF, Lua SetStandard) is not taken: no shipped window sends it, and what retail did with it is not known.",
      "War parties, arena teams and communities (guild types 3 to 7 of 0x0481) are not built.",
      "That the nameplate shows the guild before a circle when nothing was picked is the server's choice.",
      "That no holomark is drawn while the nameplate shows a circle is a guess.",
      "A guild and a circle of one name are both marked in the character window, since the client compares names.",
      "An accept pressed on the window of a circle's invitation that ran out takes whichever invitation the player holds, a guild's too: the client's answer (0x0490) names none.",
      "The vote right of a circle's ranks gives nothing: votes are not built.",
      "That a request a circle has no use for is answered UnableToProcess is the server's choice.",
      "A player who holds an invitation is told that its own invitation which ran out was declined.",
      "Of a guild's flags word only the tax is kept: a change with the recruiting, mercenary or rename flag is refused, and a guild's recruitment listing and classification (0x0480, 0x049F) are not built.",
      "PvP ratings and the queue of a guild (0x04C1, 0x04C3) are sent as zero.",
      "A guild's name is not changed (0x04AF).",
    ],
    gap.Entry(area: "Guilds", missing: _),
  )
}

fn number(guild: GuildId) -> Int {
  let GuildId(number) = guild
  number
}

/// The record of the character itself, which is in the world.
fn own_record(realm_id: Int, row: GuildMemberRow) -> GuildMember {
  record(realm_id, guilds_rule.Member(row:, last_online_days: 0.0))
}

fn record(realm_id: Int, member: Member) -> GuildMember {
  let row = member.row
  GuildMember(
    realm_id:,
    character_id: store.character_id_number(row.character_id),
    rank_index: row.rank_index,
    name: row.name,
    gender: row.gender,
    class_id: row.class_id.value,
    path: row.path,
    level: row.level,
    last_online_days: float32.to_bits(member.last_online_days),
    pvp_wins: 0,
    pvp_losses: 0,
    pvp_draws: 0,
    note: row.note,
    field_14: 0,
    plot_index: 0,
  )
}

/// The guild as the client keeps it: its ten rank slots, its counts and texts and its age in
/// days, below 0.0 for the past. What the server has not built is sent as zero and empty.
fn data(
  tables: table_store.Tables,
  guild: GuildStanding,
  online_count: Int,
  now_unix_ms: Int,
) -> GuildData {
  let slot = fn(index) { rank_slot(guild.ranks, index) }
  let tab_count = list.length(guild.bank_tabs)
  let tab_name = guild_bank.tab_name(guild.bank_tabs, _)
  GuildData(
    guild_id: number(guild.guild_id),
    name: guild.name,
    flags: guild.flags,
    guild_type: guild.kind.guild_type,
    rank_1: slot(0),
    rank_2: slot(1),
    rank_3: slot(2),
    rank_4: slot(3),
    rank_5: slot(4),
    rank_6: slot(5),
    rank_7: slot(6),
    rank_8: slot(7),
    rank_9: slot(8),
    rank_10: slot(9),
    standard: guild.banner,
    member_count: guild.member_count,
    online_count:,
    influence: guild.influence,
    bonus_influence_remaining: case guild.kind.holds_things {
      True -> guild_bank.bonus_left(tables:, used: guild.bonus_used)
      False -> 0
    },
    money: guild.bank_money,
    war_coins: 0,
    bank_tab_count: tab_count,
    bank_tab_name_1: tab_name(0),
    bank_tab_name_2: tab_name(1),
    bank_tab_name_3: tab_name(2),
    bank_tab_name_4: tab_name(3),
    bank_tab_name_5: tab_name(4),
    bank_tab_name_6: tab_name(5),
    bank_tab_name_7: tab_name(6),
    bank_tab_name_8: tab_name(7),
    bank_tab_name_9: tab_name(8),
    bank_tab_name_10: tab_name(9),
    unlocked_perks: guild_bank.unlocked(
      count: tab_count,
      perks: list.map(guild.perks, fn(perk) { perk.perk_id }),
    ),
    perks: list.filter_map(guild.perks, fn(perk) {
      running_until(perk, now_unix_ms)
      |> result.map(fn(until) {
        GuildPerk(
          perk_id: perk.perk_id,
          days_left: days_left(until, now_unix_ms),
        )
      })
    }),
    message_of_the_day: guild.message_of_the_day,
    info_message: guild.info_message,
    queue_state: 0,
    pvp_wins: 0,
    pvp_losses: 0,
    pvp_draws: 0,
    pvp_rating: 0,
    field_42: <<0:size(64)>>,
    creation_date_days: guild_bank.age_days(guild.created_ms, now_unix_ms),
  )
}

fn rank_slot(ranks: List(store.GuildRank), index: Int) -> GuildRank {
  let #(name, permissions, bank) = case
    list.find(ranks, fn(rank) { rank.rank_index == index })
  {
    Ok(rank) -> #(rank.name, rank.permissions, rank.bank)
    Error(Nil) -> #("", no_rank, guild_change.no_bank)
  }
  GuildRank(
    name:,
    permissions:,
    bank_tab_flags: bank.tab_rights,
    bank_withdraw_limit: bank.money_limit,
    bank_repair_limit: bank.repair_limit,
  )
}

/// 0x4C5 with the guild's ten rank slots.
fn ranks_frame(
  realm_id: Int,
  guild_id: Int,
  ranks: List(store.GuildRank),
) -> Effect {
  let slot = fn(index) { rank_slot(ranks, index) }
  sent(
    guild_ranks.message_id,
    GuildRanks(
      realm_id:,
      guild_id:,
      rank_1: slot(0),
      rank_2: slot(1),
      rank_3: slot(2),
      rank_4: slot(3),
      rank_5: slot(4),
      rank_6: slot(5),
      rank_7: slot(6),
      rank_8: slot(7),
      rank_9: slot(8),
      rank_10: slot(9),
    ),
    guild_ranks.encode,
  )
}

/// 0x497 with each guild and circle of the character, the member's record of it and its bank
/// state. Its index is the place of `shown`, whose name the nameplate shows; the count of the
/// list shows none (`opcode.0x497.no_nameplate`).
fn list_frame(
  guilds: List(#(GuildData, GuildMember, GuildBankState)),
  shown: Option(GuildId),
) -> Effect {
  let ahead =
    list.take_while(guilds, fn(guild) {
      Some(GuildId({ guild.0 }.guild_id)) != shown
    })
  sent(
    guild_list.message_id,
    GuildList(
      nameplate_guild_index: list.length(ahead),
      guilds: list.map(guilds, fn(guild) { guild.0 }),
      members: list.map(guilds, fn(guild) { guild.1 }),
      bank_states: list.map(guilds, fn(guild) { guild.2 }),
    ),
    guild_list.encode,
  )
}

fn notice(
  realm_id: Int,
  guild_id guild_id: Int,
  rank_index rank_index: Int,
  name name: String,
  result result: GuildResult,
) -> Effect {
  sent(
    guild_result_notice.message_id,
    GuildResultNotice(realm_id:, guild_id:, rank_index:, name:, result:),
    guild_result_notice.encode,
  )
}

fn sent(
  message_id: Int,
  message: a,
  encode: fn(a) -> Result(BitArray, bit_stream.EncodeError),
) -> Effect {
  Send(frame.of(message_id:, message:, encode:))
}

/// The bonuses the character has of its guild's active perks. A perk whose end has passed
/// gives none, so a bonus ends on time also while the guilds service is down and sends no end.
pub fn bonus(
  state state: State,
  tables tables: table_store.Tables,
  now_unix_ms now_unix_ms: Int,
) -> guild_perk_bonus.Bonus {
  guild_perk_bonus.of(
    tables:,
    perks: list.filter_map(perks_of(the_guild(state)), fn(perk) {
      running_until(perk, now_unix_ms)
      |> result.replace(perk.perk_id)
    }),
  )
}

/// The end of the perk, while it is still to come.
fn running_until(perk: GuildPerkHeld, now_unix_ms: Int) -> Result(Int, Nil) {
  case perk.active_until_ms {
    Some(until) if until > now_unix_ms -> Ok(until)
    Some(_) | None -> Error(Nil)
  }
}

/// The perks a standing holds; none without a guild.
fn perks_of(guild: Option(GuildStanding)) -> List(GuildPerkHeld) {
  option.map(guild, fn(guild) { guild.perks }) |> option.unwrap([])
}

/// The view with the perk `perk` of the guild held, active until `until` or not active.
fn perk_kept(
  state: State,
  guild: GuildId,
  perk: Int,
  until: Option(Int),
) -> State {
  kept(state, guild, fn(shown) {
    let held = GuildPerkHeld(perk_id: perk, active_until_ms: until)
    let others = list.filter(shown.perks, fn(other) { other.perk_id != perk })
    GuildStanding(..shown, perks: list.append(others, [held]))
  })
}

/// The frames of the perks that a standing shows bought, active or over since `old`.
fn perks_moved(
  realm_id: Int,
  old: Option(GuildStanding),
  guild: GuildStanding,
  now_unix_ms: Int,
) -> List(Effect) {
  let before = perks_of(old)
  list.flat_map(guild.perks, fn(perk) {
    let held = list.find(before, fn(other) { other.perk_id == perk.perk_id })
    let unlocked = case held {
      Ok(_) -> []
      Error(Nil) -> [
        Send(guild_bank.perk_unlocked(
          realm_id:,
          guild_id: number(guild.guild_id),
          perk_id: perk.perk_id,
        )),
      ]
    }
    let was =
      result.map(held, fn(other) { other.active_until_ms })
      |> result.unwrap(None)
    let moved = case was, perk.active_until_ms {
      _, Some(until) if was != perk.active_until_ms -> [
        perk_activated(
          realm_id,
          guild.guild_id,
          perk.perk_id,
          until,
          now_unix_ms,
        ),
      ]
      Some(_), None -> [perk_ended(realm_id, guild.guild_id, perk.perk_id)]
      _, _ -> []
    }
    list.append(unlocked, moved)
  })
}

/// 0x4B6: the perk is active for the days left until `until_ms`.
fn perk_activated(
  realm_id: Int,
  guild: GuildId,
  perk: Int,
  until_ms: Int,
  now_unix_ms: Int,
) -> Effect {
  sent(
    guild_perk_activated.message_id,
    GuildPerkActivated(
      realm_id:,
      guild_id: number(guild),
      perk_id: perk,
      days_left: days_left(until_ms, now_unix_ms),
    ),
    guild_perk_activated.encode,
  )
}

/// 0x4BA: the perk's time is over.
fn perk_ended(realm_id: Int, guild: GuildId, perk: Int) -> Effect {
  sent(
    guild_perk_ended.message_id,
    GuildPerkEnded(realm_id:, guild_id: number(guild), perk_id: perk),
    guild_perk_ended.encode,
  )
}

/// The days from now until `until_ms`, as the client keeps them.
fn days_left(until_ms: Int, now_unix_ms: Int) -> Int {
  float32.to_bits(
    0.0 -. last_online.days_ago(int.max(until_ms - now_unix_ms, 0)),
  )
}

/// 0x489 with its bank bit clear: the guild's news list.
fn news_frame(
  realm_id: Int,
  guild: GuildId,
  lines: List(store.GuildNewsLine),
  now_unix_ms: Int,
) -> Effect {
  sent(
    guild_log.message_id,
    GuildLog(
      realm_id:,
      guild_id: number(guild),
      bank_log: 0,
      entries: list.map(lines, news_entry(_, now_unix_ms)),
    ),
    guild_log.encode,
  )
}

/// A news line as the client reads it: its 32 bytes by its type (`guild.news_entry`).
fn news_entry(line: store.GuildNewsLine, now_unix_ms: Int) -> GuildLogEntry {
  let #(entry_type, character, value_1, value_2) =
    store.news_fields(event: line.event)
  let data = case line.event {
    store.PerkWasUnlocked(..) | store.PerkWasActivated(..) -> <<
      value_1:little-size(32),
      0:size(224),
    >>
    store.MemberWasAdded(..)
    | store.MemberWasRemoved(..)
    | store.RankWasChanged(..)
    | store.MessageOfTheDayWasSet -> <<
      character:little-size(64),
      value_1:little-size(32),
      0:size(32),
      value_2:little-size(32),
      0:size(96),
    >>
  }
  GuildLogEntry(
    entry_id: line.entry_id,
    entry_type:,
    data:,
    age_days: guild_bank.age_days(line.at_ms, now_unix_ms),
  )
}
