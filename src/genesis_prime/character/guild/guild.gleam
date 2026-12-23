//// A character's side of its guild: what its connection holds to write the guild frames, and
//// its watch on the guilds service (genesis_prime/platform/guilds/guilds_rule).
////
//// ```
//// enter the world       ──▶ watch Guilds, tell Enter
//// level or path changed ──▶ tell Enter
//// Standing of the last Enter ──▶ the guild's channel, the view, the nameplate, then
////                     0x497 (the first since the entry) or 0x493 / 0x495 (a change)
//// the watch ends Crashed ──▶ view unsettled, watch again, tell Enter
////   and that watch ends before any delivery ──▶ retry timer (5 s) ──▶ watch, tell Enter
//// the watch ends Stopped ──▶ nothing (the server is stopping)
//// camp ──▶ tell Absent, stop watching, leave the channel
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
//// - With no service at the world entry, or `Unsettled` before the first standing, 0x497 goes
////   with a count of 0, so the client's guild window does not wait; a later standing adds the
////   guild with 0x493.

import genesis_prime/character/guild/guild_invite
import genesis_prime/data/gap
import genesis_prime/data/kind/guild_kind
import genesis_prime/data/message/bit_stream
import genesis_prime/data/message/float32
import genesis_prime/data/message/guild_bank_state.{
  type GuildBankState, GuildBankState,
}
import genesis_prime/data/message/guild_data.{type GuildData, GuildData}
import genesis_prime/data/message/guild_joined.{GuildJoined}
import genesis_prime/data/message/guild_list.{GuildList}
import genesis_prime/data/message/guild_member.{type GuildMember, GuildMember}
import genesis_prime/data/message/guild_member_change.{GuildMemberChange}
import genesis_prime/data/message/guild_member_removed.{GuildMemberRemoved}
import genesis_prime/data/message/guild_operation
import genesis_prime/data/message/guild_operation_request.{
  type GuildOperationRequest,
}
import genesis_prime/data/message/guild_rank.{type GuildRank, GuildRank}
import genesis_prime/data/message/guild_removed.{GuildRemoved}
import genesis_prime/data/message/guild_result.{type GuildResult}
import genesis_prime/data/message/guild_result_notice.{GuildResultNotice}
import genesis_prime/data/message/guild_roster.{GuildRoster}
import genesis_prime/data/message/guild_standard.{GuildStandard}
import genesis_prime/data/message/guild_standard_part.{
  type GuildStandardPart, GuildStandardPart,
}
import genesis_prime/platform/guilds/guilds_rule.{
  type Addressed, type Command, type Member, Absent, Done, Enter, FromCharacter,
  MemberChanged, MemberGone, Notice, Roster, RosterPart, Standing, Unsettled,
}
import genesis_prime/platform/socket/frame.{type Frame, Frame}
import genesis_prime/platform/step/step.{
  type ConnectionId, type EndKind, type LogLevel, type WatchId, LogInfo, WatchId,
}
import genesis_prime/platform/store/store.{
  type AccountId, type CharacterId, type GuildId, type GuildMemberRow,
  type GuildStanding, type SessionEpoch, GuildId,
}
import genesis_prime/shared/guild/guild_tell.{type Tell}
import genesis_prime/shared/unit/copy.{type Nameplate, Nameplate}
import gleam/bool
import gleam/int
import gleam/list
import gleam/option.{type Option, None, Some}

/// The one watch a connection holds on the guilds service. A camp stops watching it, so the
/// number is free again at the next entry.
pub const service_watch = WatchId(60)

/// How long after the service is lost the connection watches it again, a guess the server makes.
const retry_ms = 5000

/// The permission word of a rank slot no rank holds: bit 0, the rank is not valid
/// (`permission.bits`).
const no_rank = 1

/// The watch on the service: none outside the world, open, or lost while the retry timer runs.
/// `again` marks a watch opened after the service was lost that has delivered nothing.
pub type ServiceWatch {
  Unwatched
  Up(again: Bool)
  Down
}

/// What the client shows of the character's guild, and the watch on the service.
pub type State {
  State(
    service: ServiceWatch,
    /// The guild of the last standing, `None` for none.
    guild: Option(GuildStanding),
    /// The last standing still holds: none has come, or the service lost its own, when False.
    settled: Bool,
    /// 0x497 was sent since the world entry.
    listed: Bool,
    /// A roster request is out, ended by its `Done`.
    roster_out: Bool,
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
    /// A change asked of the service is out, ended by its `Done`.
    change_out: Bool,
  )
}

/// What the feature reads of the character and its connection.
pub type Player {
  Player(
    connection: ConnectionId,
    character_id: CharacterId,
    name: String,
    faction_id: Int,
    account_id: AccountId,
    session_epoch: SessionEpoch,
    level: Int,
    path: Int,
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
  /// The unit shows this guild's id and name to the players who see it, or none.
  Shows(guild: Option(Nameplate))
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
    guild: None,
    settled: False,
    listed: False,
    roster_out: False,
    realm_id: 0,
    level: 0,
    path: 0,
    enter_number: 0,
    invites: guild_invite.starting(next_number: next_invite),
    change_out: False,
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
    tell(player, Enter(level: player.level, arrived:, enter_number:)),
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
  let channel = case state.guild {
    Some(guild) -> [Shell(LeaveChannel(guild.guild_id))]
    None -> []
  }
  #(new(), list.append(service, channel))
}

/// The client's 0x4B1. Only the roster is answered by the guild's service; every other
/// operation is one the server has not built.
pub fn operated(
  state state: State,
  player player: Player,
  request request: GuildOperationRequest,
  realm_id realm_id: Int,
  now_ms now_ms: Int,
) -> #(State, List(Effect)) {
  let refused = fn(code) {
    #(state, [
      notice(
        realm_id,
        guild_id: request.guild_id,
        rank_index: 0,
        name: "",
        result: code,
      ),
    ])
  }
  case request.operation {
    guild_operation.RequestRoster -> {
      use <- bool.lazy_guard(when: request.realm_id != realm_id, return: fn() {
        refused(guild_result.NotInThatGuild)
      })
      case state.service, state.settled {
        Up(..), True ->
          case state.roster_out {
            True -> #(state, [
              Log(LogInfo, "a roster request while one is out is dropped"),
            ])
            False -> #(State(..state, roster_out: True), [
              tell(
                player,
                Roster(guild: GuildId(request.guild_id), sent_ms: now_ms),
              ),
            ])
          }
        Up(..), False | Down, _ | Unwatched, _ ->
          refused(guild_result.UnableToProcess)
      }
    }
    guild_operation.Disband
    | guild_operation.AddRank
    | guild_operation.RemoveRank
    | guild_operation.ModifyRank
    | guild_operation.NominateOrVote
    | guild_operation.Promote
    | guild_operation.Demote
    | guild_operation.Invite
    | guild_operation.Kick
    | guild_operation.Leave
    | guild_operation.RenameRank
    | guild_operation.SetNameplate
    | guild_operation.MakeLeader
    | guild_operation.SetMessageOfTheDay
    | guild_operation.SetNote
    | guild_operation.SetFlags
    | guild_operation.SetInfo
    | guild_operation.SetRecruitment
    | guild_operation.Other(..) -> refused(guild_result.UnableToProcess)
  }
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
  case state.service {
    Up(..) if addressed.to == player.character_id -> {
      let state = State(..state, service: Up(again: False))
      case addressed.delivery {
        // One that answers an earlier Enter was read before what the last one tells of, a
        // founding say.
        Standing(guild:, online_count:, enter_number:) ->
          case enter_number == state.enter_number {
            True -> standing(state:, guild:, online_count:, now_unix_ms:)
            False -> #(state, [])
          }
        Unsettled -> empty_list(State(..state, settled: False))
        MemberChanged(guild:, member:, member_count:, online_count:) ->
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
        MemberGone(guild:, member:, member_count:, online_count:) ->
          noticed(state, guild, [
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
          ])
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
        Done(result:, ..) -> {
          let shown = case result {
            Some(code) -> [
              notice(
                state.realm_id,
                guild_id: case state.guild {
                  Some(guild) -> number(guild.guild_id)
                  None -> 0
                },
                rank_index: 0,
                name: "",
                result: code,
              ),
            ]
            None -> []
          }
          #(State(..state, roster_out: False), shown)
        }
      }
    }
    Up(..) | Down | Unwatched -> #(state, [])
  }
}

/// The character founded a guild: the standing it starts with is taken as the service's, and
/// the result is told.
pub fn founded(
  state state: State,
  player player: Player,
  guild guild: GuildStanding,
  now_unix_ms now_unix_ms: Int,
) -> #(State, List(Effect)) {
  let #(state, taken) =
    standing(state:, guild: Some(guild), online_count: 1, now_unix_ms:)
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

/// The client's founding is refused with `result`.
pub fn refused(state state: State, result result: GuildResult) -> List(Effect) {
  [notice(state.realm_id, guild_id: 0, rank_index: 0, name: "", result:)]
}

/// The frames of a notice about the guild `guild`, only while the client shows that guild and
/// the view holds.
fn noticed(
  state: State,
  guild: GuildId,
  effects: List(Effect),
) -> #(State, List(Effect)) {
  case state.settled, state.guild {
    True, Some(shown) if shown.guild_id == guild -> #(state, effects)
    _, _ -> #(state, [])
  }
}

/// 0x497 with no guild, if none went since the world entry, so that the client's guild window
/// does not wait.
fn empty_list(state: State) -> #(State, List(Effect)) {
  case state.listed {
    True -> #(state, [])
    False -> #(State(..state, listed: True), [list_frame([])])
  }
}

/// Takes a standing: the guild's channel, the view, the nameplate, then what the client is
/// sent of it.
fn standing(
  state state: State,
  guild guild: Option(GuildStanding),
  online_count online_count: Int,
  now_unix_ms now_unix_ms: Int,
) -> #(State, List(Effect)) {
  let old = state.guild
  let channel = case
    option.map(old, fn(guild) { guild.guild_id }),
    option.map(guild, fn(guild) { guild.guild_id })
  {
    one, other if one == other -> []
    one, other ->
      [option.map(one, LeaveChannel), option.map(other, JoinChannel)]
      |> option.values
      |> list.map(Shell)
  }
  let shows = case nameplate_of(old) == nameplate_of(guild) {
    True -> []
    False -> [Shows(guild: nameplate_of(guild))]
  }
  let frames = case state.listed, guild {
    False, _ -> [
      list_frame(case guild {
        Some(guild) -> [
          #(
            data(guild, online_count, now_unix_ms),
            own_record(state.realm_id, guild.member),
          ),
        ]
        None -> []
      }),
    ]
    True, Some(guild) ->
      case state.settled && shown_alike(old, guild) {
        True -> []
        False -> [
          sent(
            guild_joined.message_id,
            GuildJoined(
              guild: data(guild, online_count, now_unix_ms),
              member: own_record(state.realm_id, guild.member),
              bank_state: bank_state(),
              nameplate_flag: 1,
            ),
            guild_joined.encode,
          ),
        ]
      }
    True, None ->
      case old {
        Some(old) -> [
          sent(
            guild_removed.message_id,
            GuildRemoved(
              realm_id: state.realm_id,
              guild_id: number(old.guild_id),
            ),
            guild_removed.encode,
          ),
        ]
        None -> []
      }
  }
  #(
    State(..state, guild:, settled: True, listed: True),
    list.flatten([channel, shows, frames]),
  )
}

/// Whether the client shows `old` as it would show `guild`.
fn shown_alike(old: Option(GuildStanding), guild: GuildStanding) -> Bool {
  case old {
    None -> False
    Some(old) ->
      old.guild_id == guild.guild_id
      && old.name == guild.name
      && old.message_of_the_day == guild.message_of_the_day
      && old.info_message == guild.info_message
      && old.ranks == guild.ranks
      && old.member.rank_index == guild.member.rank_index
  }
}

fn nameplate_of(guild: Option(GuildStanding)) -> Option(Nameplate) {
  option.map(guild, fn(guild) {
    Nameplate(guild_id: number(guild.guild_id), name: guild.name)
  })
}

/// The id and name of the guild the character's unit shows, for a unit made after the standing
/// came.
pub fn nameplate(state state: State) -> Option(Nameplate) {
  nameplate_of(state.guild)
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
          let state = State(..state, settled: False, roster_out: False)
          Ok(watching(state:, player:, again: True))
        }
        step.Crashed, True -> {
          let #(state, effects) =
            empty_list(State(..state, service: Down, roster_out: False))
          Ok(#(
            state,
            list.append(effects, [Shell(StartsRetry(after_ms: retry_ms))]),
          ))
        }
      }
    Up(..), False | Down, _ | Unwatched, _ -> Error(Nil)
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
  player _player: Player,
  tell _tell: Tell,
  ignores _ignores: List(Int),
) -> #(State, List(Effect)) {
  #(state, [])
}

/// The client's answer to the guild invite it was shown (0x0490).
pub fn invite_answered(
  state state: State,
  player _player: Player,
  accepted _accepted: Bool,
  now_ms _now_ms: Int,
) -> #(State, List(Effect)) {
  #(state, [])
}

/// The timer of the held invite numbered `number` fired.
pub fn invite_due(
  state state: State,
  number _number: Int,
) -> #(State, List(Effect)) {
  #(state, [])
}

/// The server's gaps in what a connection does about guilds, for the coverage measure.
pub fn gaps() -> List(gap.Entry) {
  list.map(
    [
      "A guild operation other than the roster (0x04B1) is answered UnableToProcess.",
      "Guild perks and their purchase (0x04BD, 0x04B6, 0x04BA) are not built; a guild has none.",
      "The guild bank (0x04A1), its tab names and money, and influence (0x048D) are not built.",
      "A founder's holomark parts are only checked to exist, not matched to a slot; colours are unchecked; a standard is sent as zero (0x0481, 0x04D0).",
      "War parties, arena teams, circles and communities (guild types 2 to 7 of 0x0481) are not built.",
      "A guild's tax flag, its recruitment listing and classification (0x048B, 0x0480, 0x049F) are not built.",
      "PvP ratings and the queue of a guild (0x04C1, 0x04C3) are sent as zero.",
      "A guild's name is not changed (0x04AF), and a member does not choose which guild's name is shown (0x04AC).",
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
  guild: GuildStanding,
  online_count: Int,
  now_unix_ms: Int,
) -> GuildData {
  let slot = fn(index) { rank_slot(guild, index) }
  GuildData(
    guild_id: number(guild.guild_id),
    name: guild.name,
    flags: 0,
    guild_type: guild_kind.guild,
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
    standard: GuildStandard(
      background_icon: no_part(),
      foreground_icon: no_part(),
      scan_lines: no_part(),
    ),
    member_count: guild.member_count,
    online_count:,
    influence: 0,
    bonus_influence_remaining: 0,
    money: 0,
    war_coins: 0,
    bank_tab_count: 0,
    bank_tab_name_1: "",
    bank_tab_name_2: "",
    bank_tab_name_3: "",
    bank_tab_name_4: "",
    bank_tab_name_5: "",
    bank_tab_name_6: "",
    bank_tab_name_7: "",
    bank_tab_name_8: "",
    bank_tab_name_9: "",
    bank_tab_name_10: "",
    field_33: <<0:size(128)>>,
    perks: [],
    message_of_the_day: guild.message_of_the_day,
    info_message: guild.info_message,
    queue_state: 0,
    pvp_wins: 0,
    pvp_losses: 0,
    pvp_draws: 0,
    pvp_rating: 0,
    field_42: <<0:size(64)>>,
    creation_date_days: float32.to_bits(
      guilds_rule.days_ago(int.max(now_unix_ms - guild.created_ms, 0)),
    ),
  )
}

fn rank_slot(guild: GuildStanding, index: Int) -> GuildRank {
  let #(name, permissions) = case
    list.find(guild.ranks, fn(rank) { rank.rank_index == index })
  {
    Ok(rank) -> #(rank.name, rank.permissions)
    Error(Nil) -> #("", no_rank)
  }
  GuildRank(
    name:,
    permissions:,
    bank_tab_flags: 0,
    bank_withdraw_limit: 0,
    bank_repair_limit: 0,
  )
}

fn no_part() -> GuildStandardPart {
  GuildStandardPart(part_id: 0, color_1: 0, color_2: 0, color_3: 0)
}

fn bank_state() -> GuildBankState {
  GuildBankState(
    money_withdrawn_today: 0,
    items_withdrawn_today: <<0:size(320)>>,
    money_repair_today: 0,
  )
}

/// 0x497 with each guild of the character, the member's record of it and its bank state.
fn list_frame(guilds: List(#(GuildData, GuildMember))) -> Effect {
  sent(
    guild_list.message_id,
    GuildList(
      nameplate_guild_index: 0,
      guilds: list.map(guilds, fn(guild) { guild.0 }),
      members: list.map(guilds, fn(guild) { guild.1 }),
      bank_states: list.map(guilds, fn(_) { bank_state() }),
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
  Send(Frame(message_id:, body: bit_stream.must(message, encode)))
}
