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
//// `Enter` until a settle has answered for it, its camp or its connection's end. The first
//// `Enter` starts a timer of 0 ms, whose firing lies behind the entries already in the
//// mailbox, so one settle answers them all.
////
//// ```
//// enter:   conn ── Enter ──▶ guilds ── timer 0 ms ──▶ guilds
////          guilds ── SettleGuilds(owed) ──▶ store ── GuildsSettled ──▶ guilds ── Standing ──▶ each owed
////                 ── MemberChanged ──▶ the members online that were known before the settle
////                 ── Notice(MemberOnline) ──▶ the same, for a character that arrived
//// roster:  conn ── Roster ──▶ guilds ── ReadGuildRoster ──▶ store
////          guilds ── RosterPart ... RosterPart(done) ──▶ conn; Done(None) ──▶ conn
//// camp:    conn ── Absent ──▶ guilds ── MemberChanged, Notice(MemberOffline) ──▶ the others
//// delete:  link ── CharacterGone ──▶ guilds ── CountGuildMembers ──▶ store
////          store ── GuildMembersCounted ──▶ guilds ── MemberGone ──▶ the members online
//// ```
////
//// What fails, and what a client sees. The times are guesses the server makes.
//// - **A settle gets no certain answer** (the store unavailable, not running, or no answer in
////   5 s): each owed character is sent `Unsettled` and stays owed. An `Enter` meanwhile joins
////   them, a roster request is refused with UnableToProcess, and only the retry timer (5 s)
////   asks again.
//// - **A roster read gets no certain answer:** `Done(UnableToProcess)`. Nothing was written,
////   so nothing is owed.
//// - **A count after a delete gets no certain answer,** or the last settle failed: nobody is
////   told, and the clients' counts stay old until the next 0x4A3, 0x4A2 or 0x493 reaches
////   them.
//// - **A roster request 5 s old** as the service takes it: `Done(UnableToProcess)`, no ask.
//// - **A connection ends** `Crashed`: its character is offline to the others. `Stopped`: the
////   server is stopping, and nothing is sent.
//// - **A message from a connection that is not the character's present one** is dropped.
////   An `Enter` from a newer connection, one with a higher number, takes the place.
//// - **The service crashes:** its supervisor restarts it holding nothing. Each connection's
////   watch ends, so each enters again and is sent its standing. No such Enter is an arrival,
////   so nobody is told that a member came online.

import genesis_prime/data/message/guild_result.{type GuildResult}
import genesis_prime/platform/step/step.{
  type ConnectionId, type Now, type ServiceInput, type ServiceStep, type TimerId,
  type WatchId, Ask, AskId, Connection, ConnectionId, Effects, EffectsThenAsk,
  Log, LogInfo, LogLine, LogWarning, OwnEffect, Rule, Send, StartServiceTimer,
  Stop, Stopping, TimerId, Unwatch, Watch, WatchId,
}
import genesis_prime/platform/store/store.{
  type CharacterId, type GuildId, type GuildMemberRow, type GuildStanding,
  GuildMemberRow, GuildStanding,
}
import gleam/dict.{type Dict}
import gleam/int
import gleam/list
import gleam/option.{type Option, None, Some}
import gleam/result

/// The service's name in its rule and its log lines.
const rule_name = "guilds"

const ms_a_day = 86_400_000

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
  /// Character select deleted a member of `guild`.
  CharacterGone(guild: GuildId, character: CharacterId)
}

/// What a character's connection tells. `sent_ms` is the sender's monotonic clock.
pub type Command {
  /// The character is in the world at `level`: at its entry, at a level or path change, at a
  /// founding and after a new watch. `arrived` is True only for a character that comes into
  /// the world. `enter_number` counts the Enters the connection has sent, this one included;
  /// the standing that answers it carries it.
  Enter(level: Int, arrived: Bool, enter_number: Int)
  /// The character left the world for character select.
  Absent
  /// 0x4B1, operation 11: the members of the character's guild.
  Roster(guild: GuildId, sent_ms: Int)
  /// A change of a guild's members: an invite accepted, or 0x4B1's leave, kick or disband.
  /// `guild_name` is the name the result shows; `account_id` and `session_epoch` are the
  /// login the store holds the write to.
  Change(
    change: store.GuildChange,
    guild_name: String,
    account_id: store.AccountId,
    session_epoch: store.SessionEpoch,
    sent_ms: Int,
  )
}

/// Which of the two requests a connection may have out a `Done` ends.
pub type Request {
  RosterRequest
  ChangeRequest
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
  Standing(guild: Option(GuildStanding), online_count: Int, enter_number: Int)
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
  /// A request the connection had out is over, with the result to show, if any, about
  /// `name` in the guild `guild`, which the connection's view may no longer hold.
  Done(ends: Request, guild: GuildId, name: String, result: Option(GuildResult))
}

/// Where a character in the world is reached, its level, the number of its last Enter,
/// whether it came into the world since a settle last answered for it and, once one did, its
/// guild and member record.
type Presence {
  Presence(
    connection: ConnectionId,
    watch: WatchId,
    level: Int,
    enter_number: Int,
    arrived: Bool,
    member: Option(#(GuildId, GuildMemberRow)),
  )
}

/// What the one ask out is for.
type Asking {
  /// The settle of every owed character.
  Settling
  ReadingRoster(character: CharacterId, guild: GuildId)
  /// The count of the members left after `character` was deleted.
  Counting(guild: GuildId, character: CharacterId)
}

pub opaque type State {
  State(
    settings: Settings,
    online: Dict(CharacterId, Presence),
    /// Characters in the world whose standing no settle has answered for.
    owed: List(CharacterId),
    /// The members of each guild a standing named, as last counted.
    member_counts: Dict(GuildId, Int),
    asking: Option(#(step.AskId, Asking)),
    /// The timer of 0 ms that settles the owed characters runs.
    settle_due: Option(TimerId),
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
    settle_due: None,
    retrying: None,
    next_number: 1,
  )
}

type Out =
  step.Effect(step.ServiceEffect(Addressed))

/// The new state and the effects that bring the clients up to it.
type Done =
  #(State, List(Out))

/// One input in, the new state and what the shell must do out.
pub fn step(
  state state: State,
  input input: ServiceInput(Message, store.Answer),
) -> #(State, ServiceStep(store.Request, Addressed)) {
  let now = input.now
  case input.event {
    Stopping(..) -> #(state, Effects([Stop]))
    step.OwnEvent(step.Started) -> done(#(state, []))
    step.OwnEvent(step.Told(message:)) -> told(state:, message:, now:)
    step.OwnEvent(step.ServiceTimerFired(timer:)) ->
      timer_fired(state:, timer:, now:)
    step.OwnEvent(step.ServiceAnswered(ask:, outcome:)) ->
      done(answered(state:, ask:, outcome:, now:))
    step.WatchEnded(watch:, end:) ->
      done(watch_ended(state:, watch:, end:, now:))
    step.OwnEvent(step.Asked(..)) ->
      panic as "the guilds service takes tells only; nothing asks it"
    step.OwnEvent(step.CreatureNotStarted(..))
    | step.OwnEvent(step.UnitNotStarted(..))
    | step.OwnEvent(step.UnitStarted(..)) ->
      panic as "the guilds service starts no creature and no unit"
  }
}

/// The days since a member left the world, as the client reads them: below 0.0 for one not in
/// the world, never 0.0 (`0x140580d70`). One that left this moment counts as a second ago.
pub fn offline_days(
  last_saved_ms last_saved_ms: Int,
  now_ms now_ms: Int,
) -> Float {
  days_ago(int.max(now_ms - last_saved_ms, 1000))
}

/// A time `age_ms` in the past as the client reads it: in days, below 0.0.
pub fn days_ago(age_ms: Int) -> Float {
  0.0 -. int.to_float(age_ms) /. int.to_float(ms_a_day)
}

fn done(done: Done) -> #(State, ServiceStep(store.Request, Addressed)) {
  #(done.0, Effects(done.1))
}

/// Ends the step in an ask of the store, numbered and due `ask_ms` from now.
fn ask(
  state state: State,
  effects effects: List(Out),
  request request: store.GuildsRequest,
  asking asking: Asking,
  now now: Now,
) -> #(State, ServiceStep(store.Request, Addressed)) {
  let #(state, number) = numbered(state)
  let id = AskId(number)
  let due = now.monotonic_ms + state.settings.ask_ms
  #(
    State(..state, asking: Some(#(id, asking))),
    EffectsThenAsk(
      effects:,
      ask: Ask(ask: id, request: store.Guilds(request), deadline_ms: due),
    ),
  )
}

fn numbered(state: State) -> #(State, Int) {
  #(State(..state, next_number: state.next_number + 1), state.next_number)
}

fn told(
  state state: State,
  message message: Message,
  now now: Now,
) -> #(State, ServiceStep(store.Request, Addressed)) {
  case message {
    CharacterGone(guild:, character:) -> gone(state:, guild:, character:, now:)
    FromCharacter(
      connection:,
      character:,
      command: Enter(level:, arrived:, enter_number:),
    ) ->
      done(enter(
        state:,
        connection:,
        character:,
        level:,
        arrived:,
        enter_number:,
      ))
    FromCharacter(connection:, character:, command:) ->
      case dict.get(state.online, character) {
        Ok(presence) if presence.connection == connection ->
          case command {
            Roster(guild:, sent_ms:) ->
              roster(state:, character:, presence:, guild:, sent_ms:, now:)
            Absent -> {
              let #(state, effects) = offline(state:, character:, now:)
              done(#(state, [Unwatch(presence.watch), ..effects]))
            }
            Change(..) -> done(#(state, []))
            Enter(..) -> panic as "an entry is taken from any connection"
          }
        _ -> done(dropped(state))
      }
  }
}

fn dropped(state: State) -> Done {
  #(state, [
    Log(LogLine(
      level: LogInfo,
      text: "the guilds service dropped a message from a connection that is not the character's",
      about: step.no_one,
    )),
  ])
}

/// The character entered, levelled or watched again: its connection is watched and it is owed
/// its standing. An older connection's entry, taken late, is dropped: connection numbers only
/// rise.
fn enter(
  state state: State,
  connection connection: ConnectionId,
  character character: CharacterId,
  level level: Int,
  arrived arrived: Bool,
  enter_number enter_number: Int,
) -> Done {
  let ConnectionId(number) = connection
  case dict.get(state.online, character) {
    Ok(Presence(connection: ConnectionId(present), ..)) if present > number ->
      dropped(state)
    held ->
      taken_in(
        state:,
        connection:,
        character:,
        level:,
        arrived:,
        enter_number:,
        held:,
      )
  }
}

fn taken_in(
  state state: State,
  connection connection: ConnectionId,
  character character: CharacterId,
  level level: Int,
  arrived arrived: Bool,
  enter_number enter_number: Int,
  held held: Result(Presence, Nil),
) -> Done {
  let #(state, presence, effects) = case held {
    Ok(held) if held.connection == connection -> #(
      state,
      Presence(..held, level:, enter_number:, arrived: held.arrived || arrived),
      [],
    )
    held -> {
      let #(state, number) = numbered(state)
      let watch = WatchId(number)
      let #(member, arrived, unwatched) = case held {
        Ok(held) -> #(held.member, held.arrived || arrived, [
          Unwatch(held.watch),
        ])
        Error(Nil) -> #(None, arrived, [])
      }
      let presence =
        Presence(connection:, watch:, level:, enter_number:, arrived:, member:)
      #(state, presence, [
        Watch(watch:, target: Connection(connection)),
        ..unwatched
      ])
    }
  }
  let state =
    State(
      ..state,
      online: dict.insert(state.online, character, presence),
      owed: list.unique([character, ..state.owed]),
    )
  case state.retrying, state.settle_due {
    Some(_), _ -> #(
      state,
      list.append(effects, send(state, character, Unsettled)),
    )
    None, Some(_) -> #(state, effects)
    None, None -> {
      let #(state, number) = numbered(state)
      let timer = TimerId(number)
      #(
        State(..state, settle_due: Some(timer)),
        list.append(effects, [
          OwnEffect(StartServiceTimer(timer:, after_ms: 0)),
        ]),
      )
    }
  }
}

/// The settle of the entries, or the retry of a failed one. With nobody owed any more, nothing
/// is asked.
fn timer_fired(
  state state: State,
  timer timer: TimerId,
  now now: Now,
) -> #(State, ServiceStep(store.Request, Addressed)) {
  let settles = state.settle_due == Some(timer)
  let retries = state.retrying == Some(timer)
  let state = case settles, retries {
    True, _ -> State(..state, settle_due: None)
    False, True if state.owed == [] -> State(..state, retrying: None)
    False, _ -> state
  }
  case settles || retries, state.owed {
    True, [_, ..] ->
      ask(
        state:,
        effects: [],
        request: store.SettleGuilds(state.owed),
        asking: Settling,
        now:,
      )
    _, _ -> done(#(state, []))
  }
}

fn answered(
  state state: State,
  ask ask: step.AskId,
  outcome outcome: step.Outcome(store.Answer),
  now now: Now,
) -> Done {
  let #(out, asking) = case state.asking {
    Some(asking) -> asking
    None -> panic as "an outcome comes only for the ask out"
  }
  assert out == ask as "the service makes one ask at a time"
  let state = State(..state, asking: None)
  case asking, outcome {
    Settling, step.Answer(store.ForGuilds(store.GuildsSettled(standings:, ..)))
    -> settled(state:, standings:)
    Settling, _ -> settle_failed(state)
    ReadingRoster(character:, guild:),
      step.Answer(store.ForGuilds(store.GuildRosterRead(members:)))
    -> #(state, roster_read(state:, character:, guild:, members:, now:))
    ReadingRoster(character:, guild:), _ -> #(state, [
      warning("the guilds service could not read a roster"),
      ..send(
        state,
        character,
        roster_done(guild, Some(guild_result.UnableToProcess)),
      )
    ])
    Counting(guild:, character:),
      step.Answer(store.ForGuilds(store.GuildMembersCounted(member_count:)))
    -> removed(state:, guild:, character:, member_count:)
    Counting(..), _ -> #(state, [
      warning("the guilds service could not count a guild's members"),
    ])
  }
}

/// Nothing certain is known: each owed character is told so and stays owed, and the retry
/// timer asks again.
fn settle_failed(state: State) -> Done {
  let #(state, number) = numbered(state)
  let timer = TimerId(number)
  let told = list.flat_map(state.owed, send(state, _, Unsettled))
  #(
    State(..state, retrying: Some(timer)),
    list.flatten([
      [
        warning("the guilds service could not settle its members"),
        OwnEffect(StartServiceTimer(timer:, after_ms: state.settings.retry_ms)),
      ],
      told,
    ]),
  )
}

/// Takes what the settle read, tells each character it was read for its standing, and then,
/// of each that is in a guild, the guild's members online who are told of it.
fn settled(
  state before: State,
  standings standings: List(store.CharacterStanding),
) -> Done {
  // Each character's standing, with its presence as it was before this settle.
  let present =
    list.filter_map(standings, fn(standing) {
      use presence <- result.map(dict.get(before.online, standing.character_id))
      #(standing, presence)
    })
  let state =
    list.fold(
      present,
      State(..before, owed: [], retrying: None),
      fn(state, one) {
        let #(store.CharacterStanding(character_id:, standing:), presence) = one
        let #(member, member_counts) = case standing {
          Some(standing) -> #(
            Some(#(standing.guild_id, standing.member)),
            dict.insert(
              state.member_counts,
              standing.guild_id,
              standing.member_count,
            ),
          )
          None -> #(None, state.member_counts)
        }
        State(
          ..state,
          online: dict.insert(
            state.online,
            character_id,
            Presence(..presence, arrived: False, member:),
          ),
          member_counts:,
        )
      },
    )
  // One walk of everyone in the world for the whole settle.
  let online = online_by_guild(state)
  // Records and notices go to the members the service knew as members before this settle. One
  // first answered here needs none: its standing carries the counts, and the 0x497 or 0x493 it
  // causes marks the client's roster as not received.
  let told =
    dict.map_values(online, fn(guild, members) {
      list.filter(members, known_member(before, _, guild))
    })
  let standing_effects =
    list.flat_map(present, fn(one) {
      let #(store.CharacterStanding(character_id:, standing:), presence) = one
      let enter_number = presence.enter_number
      let delivery = case standing {
        Some(standing) ->
          Standing(
            guild: Some(at_level(state, standing)),
            online_count: list.length(members_of(online, standing.guild_id)),
            enter_number:,
          )
        None -> Standing(guild: None, online_count: 0, enter_number:)
      }
      send(state, character_id, delivery)
    })
  let record_effects =
    list.flat_map(present, fn(one) {
      let #(store.CharacterStanding(standing:, ..), presence) = one
      case standing {
        Some(standing) -> {
          let guild = standing.guild_id
          let changed =
            member_changed(
              state,
              guild,
              in_world(state, standing.member),
              online_count: list.length(members_of(online, guild)),
            )
          let notice = case presence.arrived && presence.member == None {
            True -> [notice(guild, guild_result.MemberOnline, standing.member)]
            False -> []
          }
          to_each(state, members_of(told, guild), [changed, ..notice])
        }
        None -> []
      }
    })
  #(state, list.append(standing_effects, record_effects))
}

/// Whether the service knows the character, in the world, as a member of the guild.
fn known_member(state: State, character: CharacterId, guild: GuildId) -> Bool {
  case dict.get(state.online, character) {
    Ok(Presence(member: Some(#(own, _)), ..)) -> own == guild
    _ -> False
  }
}

/// The standing with the character's level as its connection told it, which a save may not
/// hold yet.
fn at_level(
  state: State,
  standing: store.GuildStanding,
) -> store.GuildStanding {
  GuildStanding(..standing, member: in_world(state, standing.member).row)
}

/// The record of a member in the world, at the level its connection told.
fn in_world(state: State, row: GuildMemberRow) -> Member {
  let level = case dict.get(state.online, row.character_id) {
    Ok(presence) -> presence.level
    Error(Nil) -> row.level
  }
  Member(row: GuildMemberRow(..row, level:), last_online_days: 0.0)
}

fn roster(
  state state: State,
  character character: CharacterId,
  presence presence: Presence,
  guild guild: GuildId,
  sent_ms sent_ms: Int,
  now now: Now,
) -> #(State, ServiceStep(store.Request, Addressed)) {
  let refuse = fn(code) {
    done(#(state, send(state, character, roster_done(guild, Some(code)))))
  }
  let late = now.monotonic_ms - sent_ms > state.settings.request_ms
  // A character whose first settle has not run yet has no known guild.
  let unsettled =
    presence.member == None && list.contains(state.owed, character)
  case late || state.retrying != None || unsettled, presence.member {
    True, _ -> refuse(guild_result.UnableToProcess)
    False, None -> refuse(guild_result.NotInAGuild)
    False, Some(#(own, _)) if own != guild -> refuse(guild_result.NotInThatGuild)
    False, Some(_) ->
      ask(
        state:,
        effects: [],
        request: store.ReadGuildRoster(guild),
        asking: ReadingRoster(character:, guild:),
        now:,
      )
  }
}

fn roster_read(
  state state: State,
  character character: CharacterId,
  guild guild: GuildId,
  members members: List(GuildMemberRow),
  now now: Now,
) -> List(Out) {
  let now_ms = step.unix_milliseconds(now:)
  let records =
    list.map(members, fn(row) {
      case dict.has_key(state.online, row.character_id) {
        True -> in_world(state, row)
        False ->
          Member(
            row:,
            last_online_days: offline_days(
              last_saved_ms: row.last_saved_ms,
              now_ms:,
            ),
          )
      }
    })
  let parts = list.sized_chunk(records, state.settings.roster_part)
  let last = list.length(parts) - 1
  list.index_map(parts, fn(part, index) {
    send(
      state,
      character,
      RosterPart(guild:, members: part, done: index == last),
    )
  })
  |> list.flatten
  |> list.append(send(state, character, roster_done(guild, None)))
}

fn roster_done(guild: GuildId, result: Option(GuildResult)) -> Delivery {
  Done(ends: RosterRequest, guild:, name: "", result:)
}

/// A connection that crashed leaves its character offline to the others; a stopping server
/// sends nothing.
fn watch_ended(
  state state: State,
  watch watch: WatchId,
  end end: step.EndKind,
  now now: Now,
) -> Done {
  let watched =
    state.online
    |> dict.to_list
    |> list.find(fn(entry) { { entry.1 }.watch == watch })
  case watched, end {
    Error(Nil), _ -> #(state, [])
    Ok(#(character, _)), step.Stopped -> #(forget(state, character), [])
    Ok(#(character, _)), step.Crashed -> offline(state:, character:, now:)
  }
}

fn forget(state: State, character: CharacterId) -> State {
  State(
    ..state,
    online: dict.delete(state.online, character),
    owed: list.filter(state.owed, fn(owed) { owed != character }),
  )
}

/// The character left the world: the other members of its guild take its record and hear it.
fn offline(
  state state: State,
  character character: CharacterId,
  now now: Now,
) -> Done {
  let held = dict.get(state.online, character)
  let state = forget(state, character)
  case held {
    Ok(Presence(level:, member: Some(#(guild, row)), ..)) -> {
      let now_ms = step.unix_milliseconds(now:)
      let record =
        Member(
          row: GuildMemberRow(..row, level:),
          last_online_days: offline_days(last_saved_ms: now_ms, now_ms:),
        )
      let members = online_members(state, guild)
      #(
        state,
        to_each(state, members, [
          member_changed(
            state,
            guild,
            record,
            online_count: list.length(members),
          ),
          notice(guild, guild_result.MemberOffline, row),
        ]),
      )
    }
    _ -> #(state, [])
  }
}

/// Character select deleted a member: the members online are to drop its record, with the
/// count the store has now, since two deletes may tell of themselves in the wrong order.
fn gone(
  state state: State,
  guild guild: GuildId,
  character character: CharacterId,
  now now: Now,
) -> #(State, ServiceStep(store.Request, Addressed)) {
  let unwatched = case dict.get(state.online, character) {
    Ok(presence) -> [Unwatch(presence.watch)]
    Error(Nil) -> []
  }
  let state = forget(state, character)
  case state.retrying, online_members(state, guild) {
    None, [_, ..] ->
      ask(
        state:,
        effects: unwatched,
        request: store.CountGuildMembers(guild),
        asking: Counting(guild:, character:),
        now:,
      )
    _, _ -> done(#(state, unwatched))
  }
}

fn removed(
  state state: State,
  guild guild: GuildId,
  character character: CharacterId,
  member_count member_count: Int,
) -> Done {
  let state =
    State(
      ..state,
      member_counts: dict.insert(state.member_counts, guild, member_count),
    )
  let members = online_members(state, guild)
  let gone =
    MemberGone(
      guild:,
      member: character,
      member_count:,
      online_count: list.length(members),
    )
  #(state, to_each(state, members, [gone]))
}

/// The characters in the world that the service knows as members, by their guild.
fn online_by_guild(state: State) -> Dict(GuildId, List(CharacterId)) {
  dict.fold(state.online, dict.new(), fn(guilds, character, presence) {
    case presence.member {
      Some(#(guild, _)) ->
        dict.upsert(guilds, guild, fn(members) {
          [character, ..option.unwrap(members, [])]
        })
      None -> guilds
    }
  })
}

/// The guild's members of `guilds`, none for a guild it does not hold.
fn members_of(
  guilds: Dict(GuildId, List(CharacterId)),
  guild: GuildId,
) -> List(CharacterId) {
  dict.get(guilds, guild) |> result.unwrap([])
}

/// The characters in the world that the service knows as members of the guild.
fn online_members(state: State, guild: GuildId) -> List(CharacterId) {
  members_of(online_by_guild(state), guild)
}

fn member_changed(
  state: State,
  guild: GuildId,
  member: Member,
  online_count online_count: Int,
) -> Delivery {
  let member_count = case dict.get(state.member_counts, guild) {
    Ok(member_count) -> member_count
    Error(Nil) ->
      panic as "a standing counted the guild before a record of it is sent"
  }
  MemberChanged(guild:, member:, member_count:, online_count:)
}

fn notice(
  guild: GuildId,
  result: GuildResult,
  row: GuildMemberRow,
) -> Delivery {
  Notice(guild:, result:, name: row.name, rank_index: row.rank_index)
}

/// The deliveries to each of the members, in order.
fn to_each(
  state: State,
  members: List(CharacterId),
  deliveries: List(Delivery),
) -> List(Out) {
  list.flat_map(members, fn(member) {
    list.flat_map(deliveries, send(state, member, _))
  })
}

/// The send of one delivery to the character's connection, none for a character not in the
/// world.
fn send(state: State, to: CharacterId, delivery: Delivery) -> List(Out) {
  case dict.get(state.online, to) {
    Ok(presence) -> [
      OwnEffect(Send(
        to: Connection(presence.connection),
        message: Addressed(to:, delivery:),
      )),
    ]
    Error(Nil) -> []
  }
}

fn warning(text: String) -> Out {
  Log(LogLine(level: LogWarning, text:, about: step.no_one))
}
