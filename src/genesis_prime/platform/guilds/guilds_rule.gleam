//// The guilds service's rule: the one process that orders what is done to a guild and knows
//// which of its members are in the world. Guilds, ranks and members are in the database; the
//// service holds who is online, who is owed its standing, and whether the last settle failed.
//// Each connection's guild feature watches it (`step.Guilds`), tells it a `Message` and turns
//// each `Delivery` into the client's frames.
////
//// The server supervises it under a supervisor of its own, temporary, with three restarts in
//// 60 s (a choice). It makes one store ask at a time and takes no other input while it waits.
////
//// **Settle** is how the service learns the truth: one store transaction raises the guild
//// writer's epoch and reads each owed character's standing. A character is owed from its
//// `Enter` until a settle has answered for it.
////
//// ```
//// enter:   conn ── Enter ──▶ guilds ── SettleGuilds(owed) ──▶ store
////          store ── GuildsSettled ──▶ guilds ── Standing ──▶ each owed
////                 ── MemberChanged, Notice(MemberOnline) ──▶ the guild's other members online
//// roster:  conn ── Roster ──▶ guilds ── ReadGuildRoster ──▶ store
////          guilds ── RosterPart ... RosterPart(done) ──▶ conn; Done(None) ──▶ conn
//// camp:    conn ── Absent ──▶ guilds ── MemberChanged, Notice(MemberOffline) ──▶ the others
//// delete:  link ── CharacterGone ──▶ guilds ── MemberGone ──▶ the guild's members online
//// ```
////
//// What fails, and what a client sees. The times are guesses the server makes.
//// - **A settle gets no certain answer** (the store unavailable, not running, or no answer in
////   5 s): each owed character is sent `Unsettled` and stays owed. An `Enter` meanwhile joins
////   them, a roster request is refused with UnableToProcess, and only the retry timer (5 s)
////   asks again.
//// - **A roster read gets no rows:** `Done(UnableToProcess)`. Nothing was written, so nothing
////   is owed.
//// - **A roster request 5 s old** as the service takes it: `Done(UnableToProcess)`, no ask.
//// - **A connection ends** `Crashed`: its character is offline to the others. `Stopped`: the
////   server is stopping, and nothing is sent.
//// - **A message from a connection that is not the character's present one** is dropped.
////   `Enter` takes the place instead.
//// - **The service crashes:** its supervisor restarts it holding nothing. Each connection's
////   watch ends, so each enters again and is sent its standing.

import genesis_prime/data/message/guild_result.{type GuildResult}
import genesis_prime/platform/step/step.{
  type AskId, type ConnectionId, type ServiceInput, type ServiceStep,
  type TimerId, type WatchId, Effects, Rule, Stop, Stopping,
}
import genesis_prime/platform/store/store.{
  type CharacterId, type GuildId, type GuildMemberRow, type GuildStanding,
}
import gleam/dict.{type Dict}
import gleam/option.{type Option, None}

/// The service's name in its rule and its log lines.
const rule_name = "guilds"

/// How long the service waits, in milliseconds: for the store's answer, before it settles
/// again, and at most between a connection sending a request and the service taking it.
/// `roster_part` is the most members one `RosterPart` carries. All are guesses the server
/// makes.
pub type Settings {
  Settings(ask_ms: Int, retry_ms: Int, request_ms: Int, roster_part: Int)
}

/// What the service is told.
pub type Message {
  /// The connection says what its character does.
  FromCharacter(
    connection: ConnectionId,
    character: CharacterId,
    command: Command,
  )
  /// Character select deleted a member of `guild`, which has `member_count` members left.
  CharacterGone(guild: GuildId, character: CharacterId, member_count: Int)
}

/// What a character's connection tells. `sent_ms` is the sender's monotonic clock.
pub type Command {
  /// The character is in the world at `level`: at its entry, at a level up and after a new
  /// watch.
  Enter(level: Int, sent_ms: Int)
  /// The character left the world for character select.
  Absent
  /// 0x4B1, operation 11: the members of the character's guild.
  Roster(guild: GuildId, sent_ms: Int)
}

/// What the service sends a connection: a `Delivery` for the character `to`.
pub type Addressed {
  Addressed(to: CharacterId, delivery: Delivery)
}

/// A member as a client is shown it. `last_online_days` is 0.0 for a member in the world and
/// below 0.0 for one who is not.
pub type Member {
  Member(row: GuildMemberRow, last_online_days: Float)
}

/// What one of a connection's characters is sent.
pub type Delivery {
  /// The character's guild as it is, or `None` for a character in none.
  Standing(guild: Option(GuildStanding), online_count: Int)
  /// The service cannot say what the character's guild is now.
  Unsettled
  /// 0x4A3: a member's record.
  MemberChanged(
    guild: GuildId,
    member: Member,
    member_count: Int,
    online_count: Int,
  )
  /// 0x4A2: a member is gone.
  MemberGone(
    guild: GuildId,
    member: CharacterId,
    member_count: Int,
    online_count: Int,
  )
  /// 0x4C9: a result about the player `name`.
  Notice(guild: GuildId, result: GuildResult, name: String, rank_index: Int)
  /// 0x4A0: some of the members; `done` on the last.
  RosterPart(guild: GuildId, members: List(Member), done: Bool)
  /// The request the connection had out is over, with the result to show, if any.
  Done(result: Option(GuildResult))
}

/// The days since a member left the world, as the client reads them: below 0.0 for one not in
/// the world, never 0.0 (`0x140580d70`).
pub fn offline_days(
  last_saved_ms last_saved_ms: Int,
  now_ms now_ms: Int,
) -> Float {
  todo as "the days since a member left"
}

/// Where a character in the world is reached, its level and, once a settle answered for it,
/// its guild and member record.
type Presence {
  Presence(
    connection: ConnectionId,
    watch: WatchId,
    level: Int,
    member: Option(#(GuildId, GuildMemberRow)),
  )
}

/// What the one ask out is for.
type Asking {
  Settling(characters: List(CharacterId))
  ReadingRoster(character: CharacterId, guild: GuildId)
}

pub opaque type State {
  State(
    settings: Settings,
    online: Dict(CharacterId, Presence),
    /// Characters in the world whose standing no settle has answered for.
    owed: List(CharacterId),
    /// The members of each guild a standing named, as last counted.
    member_counts: Dict(GuildId, Int),
    asking: Option(#(AskId, Asking)),
    /// The last settle failed, and the retry timer runs.
    retrying: Option(TimerId),
    /// The number of the next watch and the next ask.
    next_number: Int,
  )
}

/// The rule as its service shell runs it.
pub fn rule() -> step.ServiceRule(
  Settings,
  State,
  store.Request,
  Message,
  store.Answer,
  Addressed,
) {
  Rule(
    name: rule_name,
    settings: Settings(
      ask_ms: 5000,
      retry_ms: 5000,
      request_ms: 5000,
      roster_part: 100,
    ),
    new:,
    step:,
  )
}

/// No character in the world.
pub fn new(settings: Settings) -> State {
  State(
    settings:,
    online: dict.new(),
    owed: [],
    member_counts: dict.new(),
    asking: None,
    retrying: None,
    next_number: 1,
  )
}

/// One input in, the new state and what the shell must do out.
pub fn step(
  state state: State,
  input input: ServiceInput(Message, store.Answer),
) -> #(State, ServiceStep(store.Request, Addressed)) {
  case input.event {
    Stopping(..) -> #(state, Effects([Stop]))
    step.OwnEvent(step.Started) -> #(state, Effects([]))
    _ -> todo as "the guilds service's inputs"
  }
}
