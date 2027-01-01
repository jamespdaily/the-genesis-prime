//// The contract between a process's rule and its shell. A rule is a pure
//// function `step(state, input) -> #(state, Step)`: it takes one input and
//// returns its new state and what its shell must carry out. The shell turns
//// everything that reaches its process into an input, carries out the effects
//// in order and decides nothing, so every decision is the rule's, and a
//// connection's recorded session (genesis_prime/platform/recording/wire_recording) replays them
//// through the real server.
////
//// There are two kinds of process, each with its own shell: a connection
//// (genesis_prime/platform/socket/shell), which owns a client socket, and a service
//// (genesis_prime/platform/service/shell), which other processes ask. `Event` and
//// `Effect` hold only what both shells give and carry out: the end of a
//// watch, the server stopping, opening and closing a watch, a log line and
//// the end of the process. Everything only one shell gives or carries out is
//// in that kind's own type, which comes in through `OwnEvent` and `OwnEffect`:
//// - a connection: `ConnectionEvent(message, answer)` in (its socket, a
////   message sent to it, a timer, the outcome of its ask) and
////   `ConnectionEffect` out (a write, a timer, a tell);
//// - a service: `ServiceEvent(message, answer)` in (its start, an ask, a tell,
////   the outcome of its own ask) and `ServiceEffect(outgoing)` out (a reply, a
////   send).
//// A shell is handed only its kind's types, so a rule that returns an effect
//// its shell does not carry out, or takes an input its shell never gives, does
//// not compile. The rule's own types are:
//// - `message`: what another process sends or asks it;
//// - `outgoing`: what a service sends another process without waiting, and
////   the answers it gives to asks; a send names its receiver in the effect
////   (`Send(to, message)`), not in the message;
//// - `request`: what a connection asks another process, each value naming the
////   process it asks; a service that makes no ask has the request type
////   `NoAsk`, which has no values;
//// - `answer`: what comes back from a connection's or a service's asks; a
////   service that makes no ask has the answer type `NoAnswer`.
////
//// No value here holds a function, a process id, a monitor or a subject:
//// other processes are named by `Address`, watches, timers and asks by ids
//// the rule chooses, and a process that asks this one by an id the shell
//// chooses.

import genesis_prime/data/world/start_place.{type Place}
import genesis_prime/platform/address/generation.{type Generation}
import genesis_prime/platform/address/map_id.{type MapId}
import genesis_prime/platform/address/spawn_source.{type SpawnSource}
import genesis_prime/platform/address/unit_address.{type UnitAddress}
import gleam/option.{type Option, None}

/// A rule as its shell runs it. `name` is the rule's module path, which a
/// connection's wire recording names in its header, and `settings` are what `new` is given,
/// made once as the listener or service starts. This is the shell's view of a rule, so it holds functions; no
/// type a rule takes or returns does. `own_input` and `own_effect` are the
/// kind's own types, which `ConnectionRule` and `ServiceRule` fix.
pub type Rule(settings, state, request, own_input, own_effect) {
  Rule(
    name: String,
    settings: settings,
    new: fn(settings) -> state,
    step: fn(state, Input(own_input)) -> #(state, Step(request, own_effect)),
  )
}

/// A connection's rule: the one kind with a socket. The connection shell runs
/// only this kind.
pub type ConnectionRule(settings, state, request, message, answer) =
  Rule(
    settings,
    state,
    request,
    ConnectionEvent(message, answer),
    ConnectionEffect(request),
  )

/// An input to a connection's rule.
pub type ConnectionInput(message, answer) =
  Input(ConnectionEvent(message, answer))

/// What a connection's rule returns.
pub type ConnectionStep(request) =
  Step(request, ConnectionEffect(request))

/// A service's rule: the one kind other processes ask, and, when its request
/// type has values, the one that asks as a connection's does. The service
/// shell runs only this kind. A rule that makes no ask is `QuietServiceRule`.
pub type ServiceRule(settings, state, request, message, answer, outgoing) =
  Rule(
    settings,
    state,
    request,
    ServiceEvent(message, answer),
    ServiceEffect(outgoing),
  )

/// A service's rule that makes no ask: its request type is `NoAsk` and it takes
/// no answers.
pub type QuietServiceRule(settings, state, message, outgoing) =
  ServiceRule(settings, state, NoAsk, message, NoAnswer, outgoing)

/// An input to a service's rule.
pub type ServiceInput(message, answer) =
  Input(ServiceEvent(message, answer))

/// What a service's rule returns.
pub type ServiceStep(request, outgoing) =
  Step(request, ServiceEffect(outgoing))

/// An input to the rule of a service that makes no ask.
pub type QuietServiceInput(message) =
  ServiceInput(message, NoAnswer)

/// What the rule of a service that makes no ask returns.
pub type QuietServiceStep(outgoing) =
  ServiceStep(NoAsk, outgoing)

/// The request type of a rule that makes no ask: it has no values, so such a
/// rule cannot build an `EffectsThenAsk`.
pub type NoAsk

/// The answer type of a rule that makes no ask: it has no values, so such a
/// rule never takes an `Answered` with an answer.
pub type NoAnswer

/// The time an input reached the shell, read once as the shell takes it, so
/// every part of one step reads the same time.
pub type Now {
  Now(
    /// Milliseconds on the monotonic clock, for deadlines, rate limits and
    /// the frame cut. It can be negative, so 0 never means none.
    monotonic_ms: Int,
    /// The system time as a Windows FILETIME, 100-nanosecond intervals since
    /// 1601, the form the client's messages carry the server's time in
    /// (opcode.0x117).
    filetime: Int,
  )
}

/// The clock in whole Unix milliseconds, the unit the quest resets are counted
/// in (`FILETIME` is counted from 1601, the Unix epoch from 1970).
@external(erlang, "genesis_prime_step_runtime_ffi", "unix_milliseconds")
pub fn unix_milliseconds(now now: Now) -> Int

/// The clock in whole Unix seconds, the unit a title's receipt time is kept in.
pub fn unix_seconds_of(now now: Now) -> Int {
  unix_milliseconds(now:) / 1000
}

/// One input to a rule: what happened, and when. `own` is the kind's own
/// input type, `ConnectionEvent` or `ServiceEvent`.
pub type Input(own) {
  Input(now: Now, event: Event(own))
}

/// What happened to the process: what both kinds of process take, or, in
/// `OwnEvent`, what only its kind takes.
pub type Event(own) {
  /// What only this kind of process takes.
  OwnEvent(event: own)
  /// A process the rule watched ended, or was not running when the watch
  /// began; `end` says whether it was stopped or crashed.
  WatchEnded(watch: WatchId, end: EndKind)
  /// The server is stopping. The process has until `deadline_ms` on the
  /// monotonic clock to finish, and is then stopped whatever its state.
  Stopping(deadline_ms: Int)
}

/// How a watched process ended, as its DOWN reason says
/// (`runtime.end_kind`): `Stopped` for an exit its supervisor asked for
/// (`shutdown`, `{shutdown, _}`), `Crashed` for every other reason and for a
/// target no process held.
pub type EndKind {
  Stopped
  Crashed
}

/// What only a service takes.
pub type ServiceEvent(message, answer) {
  /// A service started. It is the first input of a service.
  Started
  /// A timer the rule started with `StartServiceTimer` fired. A timer that was
  /// cancelled gives none.
  ServiceTimerFired(timer: TimerId)
  /// The creature a `StartCreature` named under `watch` was not started: the
  /// reason as the creature supervisor reported it, for the rule's log line. The
  /// watch was never opened, so no `WatchEnded` follows for it.
  CreatureNotStarted(watch: WatchId, reason: String)
  /// The unit a `StartUnit` named under `watch` is running and watched: the next input after the
  /// step that ended in `StartUnit`, before any other input. A rule that publishes something the
  /// unit must be there for (the map's `Joined`) does it in the step that takes this, never in
  /// the step of `StartUnit`.
  UnitStarted(watch: WatchId)
  /// The unit a `StartUnit` named under `watch` was not started: the reason as the unit
  /// supervisor reported it, for the rule's log line. The watch was never opened, so no
  /// `WatchEnded` follows for it. A rule that starts no unit never takes it.
  UnitNotStarted(watch: WatchId, reason: String)
  /// Another process asked the process something; the rule answers it once,
  /// with `Reply`.
  Asked(caller: CallerId, message: message)
  /// Another process told the process something with no answer expected (a
  /// connection's `Tell` effect); the rule replies to no one, and a rule that
  /// gets a message in the form it takes only as an ask, or the reverse, has a
  /// bug.
  Told(message: message)
  /// The outcome of the ask that ended the rule's last step, as for a
  /// connection (`ConnectionEvent`). While the ask is out the service takes no
  /// call, tell, timer firing or watch end: they wait in its mailbox and come
  /// after this input, in the order they arrived.
  ServiceAnswered(ask: AskId, outcome: Outcome(answer))
}

/// What only a connection takes: what happened to its socket, what reached it
/// from other processes, and what it waited for.
pub type ConnectionEvent(message, answer) {
  /// The connection's socket is the process's own. It is the first input of a
  /// connection. `seed` is 32 bytes from the operating system's strong random
  /// source, drawn once for the connection; every random value the rule needs
  /// comes from it (genesis_prime/platform/random), so a recording replays them. `ordinal` is the place
  /// of the connection in the order its server accepted connections (`script.Issued`), by which
  /// a unit started for the player finds the script of its player's second shell.
  Accepted(connection: ConnectionId, peer: Peer, seed: BitArray, ordinal: Int)
  /// Bytes arrived, in the order the socket received them; a read may hold
  /// part of a frame or several frames.
  Read(bytes: BitArray)
  /// The client closed the connection.
  PeerClosed
  /// Reading from the socket failed.
  ReadFailed(failure: SocketFailure)
  /// A write of the last step failed. The shell carried out none of that
  /// step's effects after the failed write.
  WriteFailed(failure: SocketFailure)
  /// Another process sent the connection a message.
  Woken(message: message)
  /// A timer the rule started fired.
  TimerFired(timer: TimerId)
  /// The outcome of the ask that ended the rule's last step.
  Answered(ask: AskId, outcome: Outcome(answer))
}

/// Why a socket operation failed.
pub type SocketFailure {
  /// The socket was already closed: a write to a socket the peer has closed
  /// fails as closed, and so does arming the read of one (the shell's Erlang
  /// file reports the `einval` that answers). It ends a connection as the
  /// peer's close does.
  Closed
  /// The peer reset the connection.
  Reset
  /// A write did not finish within the socket's send deadline.
  SendTimedOut
  /// Any other reason, as the socket reported it.
  OtherSocketFailure(reason: String)
}

/// A sentence that says why a socket operation failed, for the log.
pub fn describe_socket_failure(failure failure: SocketFailure) -> String {
  case failure {
    Closed -> "the socket was closed"
    Reset -> "the peer reset the connection"
    SendTimedOut -> "the write timed out"
    OtherSocketFailure(reason:) -> reason
  }
}

/// The address and port the client connected from, for logs before login.
pub type Peer {
  Peer(address: String, port: Int)
}

/// What the shell does after the rule's step.
pub type Step(request, own) {
  /// Carry out the effects in order, then take the next input.
  Effects(effects: List(Effect(own)))
  /// Carry out the effects in order, then make the ask, and take no other
  /// input until its outcome comes back as `Answered`. Work the rule had not
  /// finished, such as the rest of a read's frames, stays in its state. A
  /// rule whose request type is `NoAsk` cannot build it.
  EffectsThenAsk(effects: List(Effect(own)), ask: Ask(request))
}

/// One thing the shell carries out: what both kinds of process carry out, or,
/// in `OwnEffect`, what only its kind does.
pub type Effect(own) {
  /// What only this kind of process carries out.
  OwnEffect(effect: own)
  /// Start watching a process. Its end comes back as `WatchEnded`, once.
  Watch(watch: WatchId, target: Address)
  /// Stop watching. A `WatchEnded` for it already waiting is dropped.
  Unwatch(watch: WatchId)
  /// Write a log line through Erlang's logger.
  Log(line: LogLine)
  /// End the process normally once the step's other effects are carried
  /// out; a connection closes its socket first.
  Stop
}

/// What only a connection carries out. `request` is what the rule asks or
/// tells another process (the rule's request type).
pub type ConnectionEffect(request) {
  /// Write bytes to the connection's socket. A failed write stops the step's
  /// remaining effects and comes back as `WriteFailed`.
  Write(bytes: BitArray)
  /// Start a timer. Its firing comes back as `TimerFired`, once.
  StartTimer(timer: TimerId, after_ms: Int)
  /// Cancel a timer. A `TimerFired` for it already waiting is dropped.
  CancelTimer(timer: TimerId)
  /// Tell the process at `to` something and go on at once: nothing waits for
  /// an answer, no deadline runs and no outcome comes back. The shell tells
  /// through the way to `to` that the rule's open watch on `to` found, so the
  /// rule watches `to` before it tells; a tell with no such watch, or after the
  /// process has ended, is dropped with a warning, and a rule that must know
  /// watches it. A `Connection`, a `Unit`, a `ZoneChannel` and a `RealmChannel` need no watch: the shell
  /// sends the tell through the registry, to the connection, to the unit's one
  /// member or to every member of the group. The process takes it as `ServiceEvent`'s `Told`.
  Tell(to: Address, request: request)
  /// Tell the process that the open watch `watch` found, through that watch's
  /// own way to tell it (`Tellable`), and go on at once, as `Tell` does. It is
  /// dropped with no line when the watch found no process or is no longer open:
  /// the rule learns that from the watch's end, so a whisper to an offline name
  /// logs nothing. A tell by address would use any open watch on the address,
  /// which can be a watch on a connection that is ending.
  TellWatched(watch: WatchId, request: request)
  /// Make this connection's process a member of the registry's group at
  /// `address`, which only a `CharacterNamed`, a `ZoneChannel` or a `RealmChannel` names. The
  /// group holds the process until it leaves it or ends: the registry notices
  /// an end by itself, so a connection that crashes leaves every group it
  /// joined.
  JoinGroup(address: Address)
  /// Remove this connection's process from the group at `address`; nothing
  /// happens when it is not a member.
  LeaveGroup(address: Address)
}

/// What only a service carries out.
pub type ServiceEffect(outgoing) {
  /// Answer an ask. An answer to a caller that has ended or stopped waiting
  /// is dropped.
  Reply(caller: CallerId, answer: outgoing)
  /// Send the process at `to` a message without waiting. The shell finds the
  /// process from the address (a connection or a creature through OTP's `pg`,
  /// by its id); a receiver that is not running drops the message, and a rule
  /// that must know watches the receiver.
  Send(to: Address, message: outgoing)
  /// Start the creature the value describes under the creature supervisor, wait
  /// for it to be running, then watch it under `watch`, so the step's later
  /// effects (a `Send` to its `Creature` address) find it and its end comes back
  /// as `WatchEnded`. A creature that does not start comes back as
  /// `CreatureNotStarted`, with no watch opened.
  StartCreature(watch: WatchId, creature: CreatureStart)
  /// Start the unit of the player whose address is `address`, from `launch`, wait for it to be
  /// running, then watch it under `watch` as `Unit(address)`, so the step's later effects (a
  /// `Send` to its `Unit` address) find it and its end comes back as `WatchEnded`. A unit
  /// that does not start comes back as `UnitNotStarted`, with no watch opened; one that runs
  /// comes back as `UnitStarted`. It is the last effect of its step: the shell carries out the
  /// effects before it, starts the unit and takes the outcome as the next input, so the rule's
  /// remaining effects (a `Reply`, the sends that publish the unit) are those of the step that
  /// takes the outcome, and a failed start publishes nothing. An effect after it in the same
  /// step is a rule's bug and ends the process. A step that ends in an ask is not one to start a
  /// unit in: the ask's answer is taken first, and the outcome waits for a later step. `launch` is a
  /// value of the rule's own `outgoing` type, which only the rule's `Reach.start_unit` reads:
  /// the unit's start holds types of levels above this module's, so it cannot be named here
  /// (genesis_prime/unit/start `UnitLaunch`).
  StartUnit(watch: WatchId, address: UnitAddress, launch: outgoing)
  /// Start a timer. Its firing comes back as `ServiceTimerFired`, once.
  StartServiceTimer(timer: TimerId, after_ms: Int)
  /// Cancel a timer. A `ServiceTimerFired` for it already waiting is dropped.
  CancelServiceTimer(timer: TimerId)
}

/// A creature a map has its supervisor start: which creature of the map's
/// run it is, the spawn it stands at and the clock it stamps its 0x262 from. The creature's rule and its process are
/// `genesis_prime/unit/creature/creature`; this is the rule's start settings, with
/// no process in it.
pub type CreatureStart {
  CreatureStart(
    /// The map the creature stands in.
    map: MapId,
    /// The run of that map the creature belongs to: it ends with the run.
    incarnation: Int,
    /// The creature's unit id in its run: its spawn's own, from the map's counter
    /// when the spawn first has a creature, and kept while the creature stops
    /// cleanly.
    unit_id: Int,
    /// The creature's life: the number of the watch the map opens on it, unique in
    /// the run, so the address `Creature(map, incarnation, unit_id, life)` is
    /// one creature process and no other.
    life: Int,
    /// The spawn it stands at (genesis_prime/shared/creature/spawn): a stored spawn by
    /// its id, or the run-only spawn a development command made, which the start
    /// carries whole since no stored term holds it
    /// (genesis_prime/platform/address/spawn_source).
    spawn: SpawnSource,
    /// The monotonic time the map's clock started at, from which the creature
    /// stamps its 0x262 (genesis_prime/shared/server_clock `server_time`).
    clock_origin_ms: Int,
    /// The players who see the spawn as it starts, by their unit's address and the
    /// generation the map gave the pair, in the order of their connections: the
    /// creature answers each with a snapshot of its first picture under that
    /// generation as it starts, so a burst of starts is not followed by a burst of
    /// `Seen` sends, and names the address in everything it relays to the player.
    viewers: List(#(UnitAddress, Generation)),
    /// The ready, living, unstealthed players who stand in the spawn's ring, in the order
    /// of their connections, for the next life of a creature that expired and for an
    /// attacker a Soldier event brings. The new creature takes them all in its `Started`
    /// step and starts one fight over those of them that are its viewers. Empty for every
    /// other start: the map then sends the creature an `Approached` for each player of the
    /// ring after it started.
    ring: List(RingMember),
  )
}

/// A player in the ring of a creature, as the map tells the creature of it with
/// `Approached` or in `CreatureStart.ring`: the player's unit address, its unit id, its
/// place and the move's sequence number and the hit radius of its race.
pub type RingMember {
  RingMember(
    by: UnitAddress,
    unit_id: Int,
    place: Place,
    seq: Int,
    hit_radius: Float,
  )
}

/// An ask of another process, answered once.
pub type Ask(request) {
  Ask(
    ask: AskId,
    request: request,
    /// The time on the monotonic clock after which the outcome is
    /// `NoAnswerInTime`.
    deadline_ms: Int,
  )
}

/// How an ask ended.
pub type Outcome(answer) {
  /// The process answered before the deadline.
  Answer(answer: answer)
  /// No process was running at the asked address; nothing was sent.
  NotRunning
  /// No answer came before the deadline. Nothing is known about whether
  /// the asked process acted; an answer after it gives the rule no input.
  NoAnswerInTime
  /// The asked process ended before it answered.
  EndedBeforeAnswer
  /// The server began stopping, so the shell stopped waiting; `Stopping`
  /// follows once a step ends without an ask. Nothing is known about whether
  /// the asked process acted; an answer after it gives the rule no input.
  StoppedWaiting
}

/// A process another process can watch, named by its role or its id.
pub type Address {
  /// The registry of who is logged in, one slot per account.
  Sessions
  /// The one-time keys a client carries from one server to the next.
  HandOff
  /// The workers that read and write the database.
  Store
  /// The registry that starts and finds maps.
  Maps
  /// One map, in the one run of it that started with `incarnation`
  /// (genesis_prime/map/registry): a map that ends and is started again
  /// is another address, so a watch never lands on a copy that never held
  /// the watcher's player.
  Map(map: MapId, incarnation: Int)
  /// One connection.
  Connection(connection: ConnectionId)
  /// One unit of a player in one run of a map, as the map issued it
  /// (genesis_prime/platform/address/unit_address): the unit's process, found by the unit registry.
  /// A send or a tell to it reaches that process while it runs; once it ended, or when it
  /// never started, it reaches no process. It also names the sender of a player's strike
  /// (`strike_tell.Tell.from`).
  Unit(address: UnitAddress)
  /// One creature, in one run of one map: its unit id there and its life, the
  /// number of the map's watch it was started under. A spawn's unit id is kept
  /// across a clean stop, so the unit id alone names the stopped creature and
  /// the one started in its place; the life tells them apart, so a watch or a
  /// send never lands on a replacement and no two members of one group exist
  /// (genesis_prime/unit/creature/creature_registry).
  Creature(map: MapId, incarnation: Int, unit_id: Int, life: Int)
  /// The one connection whose player is in the world under this name, folded
  /// to lower case (genesis_prime/character/chat/chat): a group of the connections'
  /// registry (genesis_prime/platform/socket/registry) that the connection joins as
  /// its player enters the world and leaves as it camps. A whisper is told to
  /// it through a watch, as a tell to a map run is, so a name no connection
  /// holds ends the watch.
  CharacterNamed(folded_name: String)
  /// The connections whose players are in this run of this map under this top
  /// zone (genesis_prime/shared/player/top_zone): a group of the connections' registry
  /// that each connection joins and leaves by its own effects. A tell to it
  /// goes to every member, and needs no watch.
  ZoneChannel(map: MapId, incarnation: Int, top_zone_id: Int)
  /// The connections whose players hold the realm-wide chat channel of this
  /// ChatChannel row (`channel_type`, its row id): a group of the connections'
  /// registry, joined and left as `ZoneChannel` is, that spans every map and run.
  RealmChannel(channel_type: Int)
  /// The process that keeps the who list's rows and holds each row's connection watch
  /// (genesis_prime/platform/who_index): a connection tells it that its player entered the
  /// world or left it.
  WhoIndex
  /// The process that owns the who list's table and is the only one that writes it
  /// (genesis_prime/platform/who_table): the index sends it each change of a row.
  WhoTable
  /// The service that holds every group (genesis_prime/platform/groups/groups_rule): a
  /// connection watches it and tells it what its player does about a group.
  Groups
  /// The service that orders what is done to guilds (genesis_prime/platform/guilds/guilds_rule):
  /// a connection watches it and tells it what its player does about a guild.
  Guilds
  /// The connections whose players are in this guild: a group of the connections' registry,
  /// joined and left as `ZoneChannel` is, that spans every map and run.
  GuildChannel(guild_id: Int)
  /// The connections whose players visit the home `residence_id`: a group of the connections'
  /// registry, joined as the visitor's unit is attached and left as the stay ends.
  HomeVisitors(residence_id: Int)
  /// The service that orders what is done to custom chat channels
  /// (genesis_prime/platform/channels/channels_rule): a connection watches it and tells it what
  /// its player does about a channel.
  Channels
  /// The connections whose players are in this custom chat channel: a group of the
  /// connections' registry, joined and left as `ZoneChannel` is, that spans every map and run.
  CustomChannel(channel_id: Int)
  /// The one trades service, which holds every trade between players
  /// (genesis_prime/platform/trades/trades_rule).
  Trades
}

/// The connection the address names, when it is a connection's.
pub fn connection_of(address address: Address) -> Result(ConnectionId, Nil) {
  case address {
    Connection(connection:) -> Ok(connection)
    _ -> Error(Nil)
  }
}

/// The life of the creature the address names, when it is a creature's.
pub fn creature_of(address address: Address) -> Result(Int, Nil) {
  case address {
    Creature(life:, ..) -> Ok(life)
    _ -> Error(Nil)
  }
}

/// One connection, unique for the node's life; the shell picks it when it
/// accepts the connection.
pub type ConnectionId {
  ConnectionId(Int)
}

/// A process that asked this one, chosen by the shell when the ask arrives;
/// unique within the process's life.
pub type CallerId {
  CallerId(Int)
}

/// One watch, chosen by the rule; unique among the process's open watches.
pub type WatchId {
  WatchId(Int)
}

/// One timer, chosen by the rule; unique among the process's running timers.
pub type TimerId {
  TimerId(Int)
}

/// One ask, chosen by the rule; unique within the process's life, so a late
/// answer is never taken for a newer ask's.
pub type AskId {
  AskId(Int)
}

/// A log line, with the who and where it is about.
pub type LogLine {
  LogLine(level: LogLevel, text: String, about: About)
}

/// Who and where a log line is about, each written as its own logger
/// metadata key. A field is `None` until the process knows it. No field holds
/// a password, a session key or another secret.
pub type About {
  About(
    connection: Option(ConnectionId),
    /// Where the client connected from, for lines before login.
    peer: Option(Peer),
    account_id: Option(Int),
    character_id: Option(Int),
    map: Option(MapId),
    /// The unit of a player the line is about (genesis_prime/platform/address/unit_address).
    unit: Option(UnitAddress),
    /// The client message the line is about: its name and its number.
    message: Option(#(String, Int)),
  )
}

/// What a log line is about when it is about no one in particular.
pub const no_one =
  About(
    connection: None,
    peer: None,
    account_id: None,
    character_id: None,
    map: None,
    unit: None,
    message: None,
  )

/// How much a log line matters.
pub type LogLevel {
  /// A bug, always looked into.
  LogError
  /// An outside failure the server recovered from.
  LogWarning
  /// Start, stop, login and logout.
  LogInfo
  /// Detail of each message, off by default.
  LogDebug
}
