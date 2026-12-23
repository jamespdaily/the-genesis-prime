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
  type ConnectionId, type Now, type ServiceInput, type ServiceStep, type TimerId,
  type WatchId, Ask, AskId, Connection, Effects, EffectsThenAsk, Log, LogInfo,
  LogLine, LogWarning, OwnEffect, Rule, Send, StartServiceTimer, Stop, Stopping,
  TimerId, Unwatch, Watch, WatchId,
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
  /// The settle of every owed character.
  Settling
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
    asking: Option(#(step.AskId, Asking)),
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
    step.OwnEvent(step.ServiceTimerFired(timer:)) -> retry(state:, timer:, now:)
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
  let since = int.max(now_ms - last_saved_ms, 1000)
  0.0 -. int.to_float(since) /. int.to_float(ms_a_day)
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
    CharacterGone(guild:, character:, member_count:) ->
      done(gone(state:, guild:, character:, member_count:))
    FromCharacter(connection:, character:, command: Enter(level:, ..)) ->
      enter(state:, connection:, character:, level:, now:)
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
            Enter(..) -> panic as "an entry is taken from any connection"
          }
        _ ->
          done(
            #(state, [
              Log(LogLine(
                level: LogInfo,
                text: "the guilds service dropped a message from a connection that is not the character's",
                about: step.no_one,
              )),
            ]),
          )
      }
  }
}

/// The character entered, levelled or watched again: its connection is watched, it is owed its
/// standing, and it is settled unless the last settle failed.
fn enter(
  state state: State,
  connection connection: ConnectionId,
  character character: CharacterId,
  level level: Int,
  now now: Now,
) -> #(State, ServiceStep(store.Request, Addressed)) {
  let #(state, presence, effects) = case dict.get(state.online, character) {
    Ok(held) if held.connection == connection -> #(
      state,
      Presence(..held, level:),
      [],
    )
    held -> {
      let #(state, number) = numbered(state)
      let watch = WatchId(number)
      let #(member, unwatched) = case held {
        Ok(held) -> #(held.member, [Unwatch(held.watch)])
        Error(Nil) -> #(None, [])
      }
      #(state, Presence(connection:, watch:, level:, member:), [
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
  case state.retrying {
    Some(_) ->
      done(#(state, list.append(effects, send(state, character, Unsettled))))
    None ->
      ask(
        state:,
        effects:,
        request: store.SettleGuilds(state.owed),
        asking: Settling,
        now:,
      )
  }
}

fn retry(
  state state: State,
  timer timer: TimerId,
  now now: Now,
) -> #(State, ServiceStep(store.Request, Addressed)) {
  case state.retrying == Some(timer), state.owed {
    False, _ -> done(#(state, []))
    True, [] -> done(#(State(..state, retrying: None), []))
    True, owed ->
      ask(
        state:,
        effects: [],
        request: store.SettleGuilds(owed),
        asking: Settling,
        now:,
      )
  }
}

fn answered(
  state state: State,
  ask ask: step.AskId,
  outcome outcome: step.Outcome(store.Answer),
  now now: Now,
) -> Done {
  let assert Some(#(out, asking)) = state.asking
    as "an outcome comes only for the ask out"
  assert out == ask as "the service makes one ask at a time"
  let state = State(..state, asking: None)
  case asking, outcome {
    Settling, step.Answer(store.ForGuilds(store.GuildsSettled(standings:, ..)))
    -> settled(state:, standings:)
    Settling, _ -> settle_failed(state)
    ReadingRoster(character:, guild:),
      step.Answer(store.ForGuilds(store.GuildRosterRead(members:)))
    -> #(state, roster_read(state:, character:, guild:, members:, now:))
    ReadingRoster(character:, ..), _ -> #(state, [
      warning("the guilds service could not read a roster"),
      ..send(state, character, Done(Some(guild_result.UnableToProcess)))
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

/// Takes what the settle read, tells each character it was read for its standing, and then
/// the other members online of each guild of its record.
fn settled(
  state state: State,
  standings standings: List(store.CharacterStanding),
) -> Done {
  // Each character's standing, with whether the service did not know it as a member before.
  let present =
    list.filter_map(standings, fn(standing) {
      use presence <- result.map(dict.get(state.online, standing.character_id))
      #(standing, presence.member == None)
    })
  let state =
    list.fold(present, State(..state, owed: [], retrying: None), fn(state, one) {
      let #(store.CharacterStanding(character_id:, standing:), _) = one
      let assert Ok(presence) = dict.get(state.online, character_id)
      let member = case standing {
        Some(standing) -> Some(#(standing.guild_id, standing.member))
        None -> None
      }
      let member_counts = case standing {
        Some(standing) ->
          dict.insert(
            state.member_counts,
            standing.guild_id,
            standing.member_count,
          )
        None -> state.member_counts
      }
      State(
        ..state,
        online: dict.insert(
          state.online,
          character_id,
          Presence(..presence, member:),
        ),
        member_counts:,
      )
    })
  let standing_effects =
    list.flat_map(present, fn(one) {
      let #(store.CharacterStanding(character_id:, standing:), _) = one
      let delivery = case standing {
        Some(standing) ->
          Standing(
            guild: Some(at_level(state, standing)),
            online_count: online_count(state, standing.guild_id),
          )
        None -> Standing(guild: None, online_count: 0)
      }
      send(state, character_id, delivery)
    })
  let record_effects =
    list.flat_map(present, fn(one) {
      let #(store.CharacterStanding(character_id:, standing:), new) = one
      case standing {
        Some(standing) -> {
          let guild = standing.guild_id
          let record = in_world(state, standing.member)
          let changed = member_changed(state, guild, record)
          let notice = case new {
            True -> [notice(guild, guild_result.MemberOnline, standing.member)]
            False -> []
          }
          to_others(state, guild, character_id, [changed, ..notice])
        }
        None -> []
      }
    })
  #(state, list.append(standing_effects, record_effects))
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
    done(#(state, send(state, character, Done(Some(code)))))
  }
  let late = now.monotonic_ms - sent_ms > state.settings.request_ms
  case late || state.retrying != None, presence.member {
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
  |> list.append(send(state, character, Done(None)))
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
  let member =
    dict.get(state.online, character)
    |> result.map(fn(presence) { #(presence, presence.member) })
  let state = forget(state, character)
  case member {
    Ok(#(presence, Some(#(guild, row)))) -> {
      let now_ms = step.unix_milliseconds(now:)
      let record =
        Member(
          row: GuildMemberRow(..row, level: presence.level),
          last_online_days: offline_days(last_saved_ms: now_ms, now_ms:),
        )
      #(
        state,
        to_others(state, guild, character, [
          member_changed(state, guild, record),
          notice(guild, guild_result.MemberOffline, row),
        ]),
      )
    }
    _ -> #(state, [])
  }
}

/// Character select deleted a member: the others drop its record.
fn gone(
  state state: State,
  guild guild: GuildId,
  character character: CharacterId,
  member_count member_count: Int,
) -> Done {
  let unwatched = case dict.get(state.online, character) {
    Ok(presence) -> [Unwatch(presence.watch)]
    Error(Nil) -> []
  }
  let state = forget(state, character)
  let state =
    State(
      ..state,
      member_counts: dict.insert(state.member_counts, guild, member_count),
    )
  let removed =
    MemberGone(
      guild:,
      member: character,
      member_count:,
      online_count: online_count(state, guild),
    )
  #(
    state,
    list.append(unwatched, to_others(state, guild, character, [removed])),
  )
}

/// The characters in the world that the service knows as members of the guild.
fn online_members(state: State, guild: GuildId) -> List(CharacterId) {
  dict.to_list(state.online)
  |> list.filter_map(fn(entry) {
    case { entry.1 }.member {
      Some(#(own, _)) if own == guild -> Ok(entry.0)
      _ -> Error(Nil)
    }
  })
  |> list.sort(fn(a, b) {
    int.compare(store.character_id_number(a), store.character_id_number(b))
  })
}

fn online_count(state: State, guild: GuildId) -> Int {
  list.length(online_members(state, guild))
}

fn member_changed(state: State, guild: GuildId, member: Member) -> Delivery {
  let assert Ok(member_count) = dict.get(state.member_counts, guild)
    as "a standing counted the guild before a record of it is sent"
  MemberChanged(
    guild:,
    member:,
    member_count:,
    online_count: online_count(state, guild),
  )
}

fn notice(
  guild: GuildId,
  result: GuildResult,
  row: GuildMemberRow,
) -> Delivery {
  Notice(guild:, result:, name: row.name, rank_index: row.rank_index)
}

/// The deliveries to each member online of the guild but `character`, in order.
fn to_others(
  state: State,
  guild: GuildId,
  character: CharacterId,
  deliveries: List(Delivery),
) -> List(Out) {
  online_members(state, guild)
  |> list.filter(fn(member) { member != character })
  |> list.flat_map(fn(member) {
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
