//// A character's side of its guild: what its connection holds to write the guild frames, and
//// its watch on the guilds service (genesis_prime/platform/guilds/guilds_rule).
////
//// ```
//// enter the world ──▶ watch Guilds, tell Enter
//// level up        ──▶ tell Enter
//// Standing        ──▶ the guild's channel, the view, the nameplate, then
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
//// 0x481 ──▶ checked ──▶ FoundGuild ──▶ GuildFounded ──▶ 0x493, 0x4C9 YouCreated, credits, tell Enter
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

import genesis_prime/data/message/guild_operation_request.{
  type GuildOperationRequest,
}
import genesis_prime/platform/guilds/guilds_rule.{type Addressed}
import genesis_prime/platform/socket/frame.{type Frame}
import genesis_prime/platform/step/step.{
  type ConnectionId, type EndKind, type LogLevel, type WatchId, WatchId,
}
import genesis_prime/platform/store/store.{
  type CharacterId, type GuildId, type GuildStanding,
}
import gleam/option.{type Option, None}

/// The one watch a connection holds on the guilds service. A camp stops watching it, so the
/// number is free again at the next entry.
pub const service_watch = WatchId(60)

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
  )
}

/// What the feature reads of the character and its connection.
pub type Player {
  Player(
    connection: ConnectionId,
    character_id: CharacterId,
    realm_id: Int,
    level: Int,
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
}

/// What one step of the feature decided, in order.
pub type Effect {
  Log(level: LogLevel, text: String)
  Send(frame: Frame)
  Shell(effect: ShellEffect)
  /// The unit shows this guild's id and name to the players who see it, or none.
  Shows(guild: Option(#(GuildId, String)))
}

/// A character that has not entered the world.
pub fn new() -> State {
  State(
    service: Unwatched,
    guild: None,
    settled: False,
    listed: False,
    roster_out: False,
  )
}

/// The character entered the world: the service is watched and told.
pub fn entered(
  state state: State,
  player player: Player,
  now_ms now_ms: Int,
) -> #(State, List(Effect)) {
  todo
}

/// The character gained a level: the service is told.
pub fn levelled(
  state state: State,
  player player: Player,
  now_ms now_ms: Int,
) -> #(State, List(Effect)) {
  todo
}

/// The character left the world for character select.
pub fn left(
  state state: State,
  player player: Player,
) -> #(State, List(Effect)) {
  todo
}

/// The client's 0x4B1.
pub fn operated(
  state state: State,
  player player: Player,
  request request: GuildOperationRequest,
  now_ms now_ms: Int,
) -> #(State, List(Effect)) {
  todo
}

/// The service told this connection something.
pub fn delivered(
  state state: State,
  player player: Player,
  addressed addressed: Addressed,
) -> #(State, List(Effect)) {
  todo
}

/// A watch ended; `Error(Nil)` when it is not the feature's.
pub fn watch_ended(
  state state: State,
  player player: Player,
  watch watch: WatchId,
  end end: EndKind,
  now_ms now_ms: Int,
) -> Result(#(State, List(Effect)), Nil) {
  todo
}

/// The retry timer fired.
pub fn retry_due(
  state state: State,
  player player: Player,
  now_ms now_ms: Int,
) -> #(State, List(Effect)) {
  todo
}
