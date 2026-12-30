//// The character's rule on the game connection (genesis_prime/character/character_rule): the host
//// steps the rule on the character the player holds and carries out what it decided, in the
//// order made. The unit is a process of its own, so each message for it is a tell
//// (genesis_prime/connection/unit_handle `tells`) and its answers come as the messages the
//// unit sends the connection, each taken as an input of its own.
////
//// ```
//// message ─▶ character_rule.step(entered.character, rules, now, message) ─▶ outs, in order
////   Log                 ─▶ a log line
////   ToLink(m)           ─▶ the link rule takes it at once; its writes follow the effects before it
////   ToUnit(m)           ─▶ a tell to the unit: Copy, ReportNow, Release, Begin, Place, Leave,
////                          Say, Probe, DepartureHeld, BindHeld
////   MovesDeadline       ─▶ the quest deadline, item expiry or loot holder timer started or cancelled
////   Breaks              ─▶ the connection ends with the error line and nothing written to the client
////   Draw(n)             ─▶ n bytes of the connection's stream ─▶ `Drawn`, which ends the step
////   Online(row, asked)  ─▶ the connection waits (`Looking`) while the directory reads whether the row's
////                          name is in the registry's group (`AskPresence`) ─▶ `Presence`, which ends the step
////   Ask(request, kind)  ─▶ the connection waits for the answer (a status for the kind: TurningIn, SavingPlace, MovingItem, MovingSatchel, Buying, Selling, Repairing, Granting, Spending)
////   AskMap(message, kind) ─▶ the connection waits for the map's answer (Summoning, LeavingMap)
////   AskCopy(map, message, kind) ─▶ the connection waits for the answer of the map of a dungeon's
////                          copy (Visiting, Resetting)
////   CancelsStayTimers   ─▶ the stay's timers cancelled (`state.stay_timers_cancelled`)
////   Joins(place, ..)    ─▶ handed back (`connection_chat.Rejoin`) for the world module to join
////   Goes(destination, facts, residence) ─▶ handed back (`connection_chat.Went`) for the dev commands' module
////   SaveDone, Ends, StopsWaiting ─▶ what an ended ask leaves to its caller
//// ```
////
//// - **The chat's outs** are carried out as the entry's and the camp's chat effects are
////   (genesis_prime/connection/chat): a line for the map is the unit's `Say`, a command
////   is handed back (`chatted`) because the commands' module imports this one.
//// - **A unit's last message** (`last_message`) tells the link the unit is gone, drops the host's
////   watch on the unit and keeps the counters the next stay goes on from.
//// - **The unit-first hop of a client intent** (`client`): the unit reads the facts at the moment
////   it takes the intent and forwards it with them.

import genesis_prime/character/character
import genesis_prime/character/character_ask
import genesis_prime/character/character_out.{
  Ask, CancelsSaveRetry, Draw, Ends, Log, MovesDeadline, SaveDone,
  StartsQuestResetTimer, StartsSaveRetry, StartsSaveTimer, StopsWaiting, ToLink,
  ToUnit, WaitsForTheStop,
}
import genesis_prime/character/character_rule
import genesis_prime/character/chat/chat
import genesis_prime/character/chat/chat_step
import genesis_prime/character/chat/custom_channels
import genesis_prime/character/friendship/friend_invite
import genesis_prime/character/friendship/friendship_step
import genesis_prime/character/group/group
import genesis_prime/character/group/group_step
import genesis_prime/character/guild/guild
import genesis_prime/character/guild/guild_invite
import genesis_prime/character/guild/guild_step
import genesis_prime/character/last_message
import genesis_prime/character/message as character_message
import genesis_prime/character/residence/neighbour_invite
import genesis_prime/character/residence/neighbours
import genesis_prime/character/residence/visit
import genesis_prime/character/trade/trade
import genesis_prime/character/who_list
import genesis_prime/connection/chat as connection_chat
import genesis_prime/connection/state.{type Session, Session} as connection_state
import genesis_prime/connection/unit_handle
import genesis_prime/data/message/disconnect_reason.{LostUserServer}
import genesis_prime/data/message/who_request.{type WhoRequest}
import genesis_prime/link/link as game_link
import genesis_prime/link/message as link_message
import genesis_prime/platform/channels/channels_rule
import genesis_prime/platform/client_connection
import genesis_prime/platform/groups/groups_rule
import genesis_prime/platform/guilds/guilds_rule
import genesis_prime/platform/hand_off.{type Holder}
import genesis_prime/platform/socket/exchange.{AskGame, Continue, Done} as connection_exchange
import genesis_prime/platform/step/step.{
  type Now, type WatchId, CancelTimer, OwnEffect, StartTimer, Unwatch, Watch,
}
import genesis_prime/platform/store/store.{GuildId}
import genesis_prime/platform/trades/trades_rule
import genesis_prime/platform/who_index
import genesis_prime/shared/chat/chat_tell
import genesis_prime/shared/chat/who.{type WhoPlayer}
import genesis_prime/shared/deadline_timer
import genesis_prime/shared/friendship/friend_tell
import genesis_prime/shared/friendship/neighbour_tell
import genesis_prime/shared/group/group_tell
import genesis_prime/shared/guild/guild_tell
import genesis_prime/shared/player/after_save
import genesis_prime/shared/player/place_save
import genesis_prime/unit/exchange.{
  type Handled, ReadWho, TellFriend, TellGroupPeer, TellGroups, TellGuildPeer,
  TellTrader, TellTrades, TellWhoIndex,
}
import genesis_prime/unit/message as unit_message
import gleam/int
import gleam/list
import gleam/option.{None, Some}

/// A message of the client or the link told to the unit of the player in the world, which takes
/// it from there: a client intent the unit decides itself, or one it reads the facts for and
/// forwards to the character (`Forwarded`). The rest of a read belongs to the stay it was sent
/// in: the unit held is the stay's until the map answers its leave,
/// so a frame taken after one that makes the unit leave is told to that unit, which takes it as
/// its own stay's (a second choice after the first brought the body back is refused) or, when it
/// has ended, finds no process and the tell is dropped with the unit's debug line. A message the
/// character decides after the unit is not lost so: the link tells it to the next unit
/// (genesis_prime/link/link `Holding`).
pub fn to_the_unit(
  session session: Session,
  now now: Now,
  told told: unit_message.HostTold,
) -> Handled(Session) {
  Continue(session, [unit_told_by_the_host(session:, now:, told:)])
}

/// The tell of the unit of the player in the world.
fn unit_told_by_the_host(
  session session: Session,
  now now: Now,
  told told: unit_message.HostTold,
) -> step.Effect(step.ConnectionEffect(exchange.Request)) {
  case connection_state.entered_of(session.status) {
    Some(unit) -> unit_handle.tells(unit:, told:, now:)
    None -> panic as "a message for the unit with no player in the world"
  }
}

/// What the player's unit sent the link, taken by the link: the effects it writes, the lines it
/// logs and what it tells the unit.
pub fn linked(
  session session: Session,
  now now: Now,
  mail mail: exchange.LinkMail,
) -> Handled(Session) {
  let #(session, written) =
    link_stepped(session:, now:, input: game_link.UnitSent(mail:))
  Continue(session, written)
}

/// What the character decided as it entered (`outs`: the unit's `Begin` and what its barrier
/// released), carried out in order with the player in the world.
pub fn entering(
  session session: Session,
  now now: Now,
  outs outs: List(character_out.Out),
) -> Handled(Session) {
  finished(carried_out(session:, original: session, now:, outs:, written: []))
}

/// A message for the character, stepped on the character of the player in the world and carried
/// out.
pub fn taken(
  session session: Session,
  now now: Now,
  message message: character_message.Message,
) -> Handled(Session) {
  finished(step_message(session:, now:, message:))
}

/// The client's chat line or whisper, decided by the character and carried out. A command
/// line the tables allow is handed back with the session and the effects before it, for the
/// commands' module to run.
pub fn chatted(
  session session: Session,
  now now: Now,
  asked asked: chat.Asked,
) -> connection_chat.Taken {
  step_message(session:, now:, message: character_message.Chatted(asked:))
}

/// The end of a watch the character opened, carried out; `Error(Nil)` when the watch is none
/// of the character's.
pub fn character_watch_ended(
  session session: Session,
  now now: Now,
  watch watch: WatchId,
  end end: step.EndKind,
) -> Result(Handled(Session), Nil) {
  case
    connection_state.character_of(session.status),
    connection_state.holder_of(session.status)
  {
    Some(character), Some(holder) ->
      case
        character_rule.watch_ended(
          state: character,
          rules: connection_state.character_rules(session:, holder:, character:),
          watch:,
          end:,
        )
      {
        Error(Nil) -> Error(Nil)
        Ok(#(state, outs)) ->
          Ok(
            finished(
              carried_out(
                session: with_character(session:, state:),
                original: session,
                now:,
                outs:,
                written: [],
              ),
            ),
          )
      }
    Some(_), None | None, Some(_) | None, None -> Error(Nil)
  }
}

/// What another player's connection told this one about chat (genesis_prime/shared/chat/chat_tell):
/// the character takes it with the player in the world; with none, the outs of
/// `chat_step.without_player` are carried out (a whisper is answered `NotHeard`, any other
/// tell is dropped).
pub fn told(
  session session: Session,
  now now: Now,
  tell tell: chat_tell.Tell,
) -> Handled(Session) {
  taken_or_without(
    session:,
    now:,
    message: character_message.Told(tell:),
    without: chat_step.without_player(tell:),
  )
}

/// What another player's connection told this one about a friend invite
/// (genesis_prime/shared/friendship/friend_tell): the character takes it with the player in the
/// world; with none, the outs of `friendship_step.friend_without_player` are carried out (an
/// invite is answered `Refused`, a reply is dropped).
pub fn friend_told(
  session session: Session,
  now now: Now,
  tell tell: friend_tell.Tell,
) -> Handled(Session) {
  taken_or_without(
    session:,
    now:,
    message: character_message.FriendTold(tell:),
    without: friendship_step.friend_without_player(tell:),
  )
}

/// What another player's connection told this one about a group
/// (genesis_prime/shared/group/group_tell): the character takes it with the player in the world;
/// with none, the outs of `group_step.group_without_player` are carried out (an invite or a
/// join request is answered `NotDelivered`, a reply is dropped).
pub fn group_told(
  session session: Session,
  now now: Now,
  tell tell: group_tell.Tell,
) -> Handled(Session) {
  taken_or_without(
    session:,
    now:,
    message: character_message.GroupTold(
      tell:,
      own_realm: session.settings.realm_id,
    ),
    without: group_step.group_without_player(tell:),
  )
}

/// What the groups service sent this connection: the character takes it with the player in the
/// world, and with none it is dropped.
pub fn group_delivered(
  session session: Session,
  now now: Now,
  addressed addressed: groups_rule.Addressed,
) -> Handled(Session) {
  taken_or_without(
    session:,
    now:,
    message: character_message.GroupDelivered(addressed:),
    without: [],
  )
}

/// What the guilds service sent this connection: the character takes it with the player in the
/// world, and with none it is dropped.
pub fn guild_delivered(
  session session: Session,
  now now: Now,
  addressed addressed: guilds_rule.Addressed,
) -> Handled(Session) {
  taken_or_without(
    session:,
    now:,
    message: character_message.GuildDelivered(addressed:),
    without: [],
  )
}

/// What the channels service or a custom channel's group sent this connection: the character
/// takes it with the player in the world, and with none it is dropped.
pub fn channels_delivered(
  session session: Session,
  now now: Now,
  addressed addressed: channels_rule.Addressed,
) -> Handled(Session) {
  taken_or_without(
    session:,
    now:,
    message: character_message.ChannelDelivered(addressed:),
    without: [],
  )
}

/// As `guild_left`, for the custom channels: the service is told and the groups are left, and
/// the session keeps the number of the last entry.
pub fn channels_left(
  session session: Session,
  held held: custom_channels.State,
  character_id character_id: store.CharacterId,
  name name: String,
) -> #(Session, List(step.Effect(step.ConnectionEffect(exchange.Request)))) {
  let #(left, effects) =
    custom_channels.left(
      state: held,
      player: custom_channels.Player(
        connection: client_connection.connection(session.link),
        character_id:,
        name:,
      ),
    )
  let shell =
    list.filter_map(effects, fn(effect) {
      case effect {
        custom_channels.Shell(effect:) -> Ok(channel_effect(effect:))
        // `left` only asks the shell.
        _ -> Error(Nil)
      }
    })
  #(Session(..session, last_channel_entry: left.entry), shell)
}

/// What another player's connection told this one about a guild invite
/// (genesis_prime/shared/guild/guild_tell): the character takes it with the player in the
/// world; with none, the outs of `guild_step.guild_without_player` are carried out.
pub fn guild_told(
  session session: Session,
  now now: Now,
  tell tell: guild_tell.Tell,
) -> Handled(Session) {
  taken_or_without(
    session:,
    now:,
    message: character_message.GuildTold(tell:),
    without: guild_step.guild_without_player(tell:),
  )
}

/// A character the map refused to take back, which no rule steps: its guild feature leaves
/// here. The effects are the shell's, and the session keeps the next invite's number.
pub fn guild_left(
  session session: Session,
  held held: guild.State,
  character_id character_id: store.CharacterId,
) -> #(Session, List(step.Effect(step.ConnectionEffect(exchange.Request)))) {
  let #(left, effects) =
    guild.left(
      state: held,
      connection: client_connection.connection(session.link),
      character_id:,
    )
  let shell =
    list.filter_map(effects, fn(effect) {
      case effect {
        guild.Shell(effect:) -> Ok(guild_effect(effect:))
        // `left` only asks the shell.
        _ -> Error(Nil)
      }
    })
  #(
    Session(..session, next_guild_invite: guild.next_invite(state: left)),
    shell,
  )
}

/// What the trades service sent this connection: the character takes it with the player in the
/// world, and with none it is dropped.
pub fn trade_delivered(
  session session: Session,
  now now: Now,
  delivery delivery: trades_rule.Delivery,
) -> Handled(Session) {
  taken_or_without(
    session:,
    now:,
    message: character_message.TradeDelivered(delivery:),
    without: [],
  )
}

/// What the who table gave for the /who `request` of the row `asker`: dropped when the player
/// has left the world.
pub fn who_found(
  session session: Session,
  now now: Now,
  asker asker: WhoPlayer,
  request request: WhoRequest,
  found found: Result(List(WhoPlayer), Nil),
) -> Handled(Session) {
  taken_or_without(
    session:,
    now:,
    message: character_message.WhoFound(asker:, request:, found:),
    without: [],
  )
}

/// The message taken by the character when the session holds a player in the world; with none,
/// the outs `without` are carried out.
fn taken_or_without(
  session session: Session,
  now now: Now,
  message message: character_message.Message,
  without without: List(character_out.Out),
) -> Handled(Session) {
  case connection_state.held_in_the_world(session) {
    Some(_) -> taken(session:, now:, message:)
    None ->
      finished(
        carried_out(
          session:,
          original: session,
          now:,
          outs: without,
          written: [],
        ),
      )
  }
}

fn finished(taken: connection_chat.Taken) -> Handled(Session) {
  case taken {
    connection_chat.Taken(handled:) -> handled
    connection_chat.Command(..) ->
      panic as "only the client's chat line can be a command"
    connection_chat.Rejoin(..) ->
      panic as "only the end of a leaving unit can start a join"
    connection_chat.Went(..) ->
      panic as "only the unit's answer to a probe can send the player to a place"
  }
}

fn with_character(
  session session: Session,
  state state: character.State,
) -> Session {
  connection_state.with_character(session:, change: fn(_) { state })
}

/// A message for the character, stepped on the player the session holds; `original` is the
/// session as the step began, whose status an end of the connection keeps.
fn stepped(
  session session: Session,
  original original: Session,
  now now: Now,
  message message: character_message.Message,
) -> connection_chat.Taken {
  let #(session, told) = link_told_by_the_unit(session:, now:, message:)
  case
    connection_state.character_of(session.status),
    connection_state.holder_of(session.status)
  {
    Some(character), Some(holder) -> {
      let #(state, outs) =
        character_rule.step(
          state: character,
          rules: connection_state.character_rules(session:, holder:, character:),
          now:,
          message:,
        )
      carried_out(
        session: with_character(session:, state:),
        original:,
        now:,
        outs:,
        written: told,
      )
    }
    Some(_), None | None, Some(_) | None, None ->
      connection_chat.Taken(Continue(session, told))
  }
}

/// The session with the link told what a message of the unit says (`last_message.for_link`): that
/// the unit forwarded a client message, which the character now has, or that it has ended, when
/// the message is its last. The link then holds what the character writes until the next unit
/// enters, the watch on the unit is dropped (its end after the last message is none), and the
/// counters the unit leaves for the next stay are kept. The effects are what the link answers,
/// which come before what the character does with the message.
fn link_told_by_the_unit(
  session session: Session,
  now now: Now,
  message message: character_message.Message,
) -> #(Session, List(step.Effect(step.ConnectionEffect(exchange.Request)))) {
  case last_message.for_link(message:) {
    Ok(last_message.Took(seq:)) ->
      link_stepped(session:, now:, input: game_link.IntentForwarded(seq:))
    Ok(last_message.Last(from:)) -> {
      let #(session, written) =
        link_stepped(
          session:,
          now:,
          input: game_link.UnitSent(mail: exchange.Gone(from:)),
        )
      let session = case last_message.carried_of(message:) {
        Ok(carried) -> connection_state.carrying(session:, carried:)
        Error(Nil) -> session
      }
      #(session, [step.Unwatch(watch: connection_state.unit_watch), ..written])
    }
    Error(Nil) -> #(session, [])
  }
}

/// One input of the unit's to the link rule, and the effects of its answer.
fn link_stepped(
  session session: Session,
  now now: Now,
  input input: game_link.Input,
) -> #(Session, List(step.Effect(step.ConnectionEffect(exchange.Request)))) {
  let #(linking, outs) = game_link.step(session.linking, now, input)
  let session = Session(..session, linking:)
  #(session, link_written(session:, now:, outs:))
}

/// The effects of the link's answer to what a unit sent: the frames it writes, the lines it logs
/// and, at a unit's entry, the client message it tells that unit. A unit is answered with nothing
/// else.
fn link_written(
  session session: Session,
  now now: Now,
  outs outs: List(game_link.Out),
) -> List(step.Effect(step.ConnectionEffect(exchange.Request))) {
  list.map(outs, fn(out) {
    case out {
      game_link.Do(effect:) -> effect
      game_link.Log(level:, text:) ->
        connection_state.log(session:, level:, text:)
      game_link.ToUnit(message:) ->
        unit_told_by_the_host(
          session:,
          now:,
          told: unit_message.FromLinkTold(message:),
        )
      game_link.Unhandled(..) | game_link.Ask(..) | game_link.ToCharacter(..) ->
        panic as "the link answered a unit's mail with something other than a write, a line or a message for the unit"
    }
  })
}

/// A message for the character, stepped on the player the session holds, for a caller that
/// handles a join (`Rejoin`) itself.
pub fn step_message(
  session session: Session,
  now now: Now,
  message message: character_message.Message,
) -> connection_chat.Taken {
  stepped(session:, original: session, now:, message:)
}

/// The ask the character had out ended with `outcome`.
pub fn answered(
  session session: Session,
  now now: Now,
  outcome outcome: step.Outcome(exchange.Answer),
) -> Handled(Session) {
  finished(answered_step(session:, now:, outcome:))
}

/// How an ask ended, as the character's ask table reads it.
pub fn ask_outcome(
  outcome outcome: step.Outcome(exchange.Answer),
) -> character_ask.Outcome {
  case outcome {
    step.Answer(connection_exchange.FromStore(answer)) ->
      character_ask.Answered(answer:)
    step.Answer(connection_exchange.FromGame(exchange.FromMap(answer))) ->
      character_ask.Mapped(answer:)
    step.Answer(connection_exchange.FromGame(exchange.FromTrades(delivery:))) ->
      character_ask.Readied(delivery:)
    step.Answer(connection_exchange.FromGame(exchange.FromGuilds(delivery:))) ->
      character_ask.Banked(delivery:)
    step.Answer(connection_exchange.FromGame(exchange.FromPresence(..)))
    | step.Answer(connection_exchange.FromGame(exchange.FromFriends(..)))
    | step.Answer(connection_exchange.FromHandOff(..))
    | step.Answer(connection_exchange.FromSessions(..)) ->
      character_ask.Misdirected
    step.NotRunning -> character_ask.NotRunning
    step.NoAnswerInTime -> character_ask.NoAnswerInTime
    step.EndedBeforeAnswer -> character_ask.EndedBeforeAnswer
    step.StoppedWaiting -> character_ask.StoppedWaiting
  }
}

/// The ask the character had out ended with `outcome`, for a caller that handles a join
/// itself.
pub fn answered_step(
  session session: Session,
  now now: Now,
  outcome outcome: step.Outcome(exchange.Answer),
) -> connection_chat.Taken {
  in_world_step(
    session:,
    now:,
    message: character_message.Answered(outcome: ask_outcome(outcome:)),
  )
}

/// A message that answers what the character asked (an ask's outcome, or a read the directory
/// answers at once: `Presence`, `FriendsRead`), stepped with the player in the world.
pub fn in_world_step(
  session session: Session,
  now now: Now,
  message message: character_message.Message,
) -> connection_chat.Taken {
  stepped(session: in_world(session:), original: session, now:, message:)
}

/// The session with the player in the world while the character takes an answer, so what the
/// answer changes reaches the session (`with_entered` leaves an ask's status as it is); an end of
/// the connection keeps the status of the ask, which saves nothing more.
fn in_world(session session: Session) -> Session {
  case
    option.then(connection_state.holder_of(session.status), fn(holder) {
      connection_state.in_world(session.status, holder:)
    })
  {
    Some(status) -> Session(..session, status:)
    None -> session
  }
}

/// The holder, the character and the player in the world that the session holds, for an effect
/// that asks about them. The character decides such an effect only with a player held, so a
/// session that holds none is the server's bug, and `else_panic` is the caller's text for it.
fn held_player(
  session session: Session,
  else_panic text: String,
) -> #(Holder, character.State, unit_handle.Unit) {
  case
    connection_state.holder_of(session.status),
    connection_state.character_of(session.status),
    connection_state.entered_of(session.status)
  {
    Some(holder), Some(character), Some(entered) -> #(
      holder,
      character,
      entered,
    )
    _, _, _ -> panic as text
  }
}

/// An end's save asked with no end begun is one the unit's last message brought: the end begins
/// here, with the settings' ask deadline as its budget, so the save is asked again while it lasts
/// and the notice follows the save that lands.
fn begun_by_its_save(
  session session: Session,
  now now: Now,
  kind kind: character_ask.Kind,
  written written: List(step.Effect(step.ConnectionEffect(exchange.Request))),
) -> #(Session, List(step.Effect(step.ConnectionEffect(exchange.Request)))) {
  case character_ask.saved_then(kind:), session.ending {
    Some(after_save.Leaving(notice:)), None -> {
      let #(session, started) =
        connection_state.end_begun(
          session:,
          now:,
          notice:,
          within_ms: session.settings.ask_deadline_ms,
        )
      #(session, list.append(written, [started]))
    }
    Some(_), _ | None, _ -> #(session, written)
  }
}

/// The character's ask of the store, waited for `within_ms`, which ends the step: nothing may
/// follow it in `rest`.
fn asked_store(
  session session: Session,
  now now: Now,
  request request: store.Request,
  rest rest: List(character_out.Out),
  written written: List(step.Effect(step.ConnectionEffect(exchange.Request))),
  within_ms within_ms: Int,
) -> connection_chat.Taken {
  case rest {
    [_, ..] -> panic as "the character decided outputs after its ask"
    [] -> {
      let #(holder, character, entered) =
        held_player(
          session:,
          else_panic: "the character asks while the player is in the world",
        )
      connection_chat.Taken(connection_state.asking_character(
        session:,
        now:,
        holder:,
        character:,
        entered:,
        request:,
        before: written,
        within_ms:,
      ))
    }
  }
}

/// The character's ask of a service (the trades', the guilds'), which `ask` builds from the
/// character and the monotonic time the connection stops waiting at. It ends the step: nothing
/// may follow it in `rest`.
fn asked_service(
  session session: Session,
  now now: Now,
  rest rest: List(character_out.Out),
  written written: List(step.Effect(step.ConnectionEffect(exchange.Request))),
  else_panic text: String,
  ask ask: fn(store.CharacterId, Int) -> exchange.GameAsk,
) -> connection_chat.Taken {
  case rest {
    [_, ..] -> panic as "the character decided outputs after its ask"
    [] -> {
      let #(holder, character, entered) =
        held_player(session:, else_panic: text)
      let within_ms = connection_state.ask_deadline_ms(session:, now:)
      connection_chat.Taken(connection_state.asking_service(
        session:,
        now:,
        holder:,
        character:,
        entered:,
        ask: ask(character.character_id, now.monotonic_ms + within_ms),
        before: written,
        within_ms:,
      ))
    }
  }
}

/// The read the directory answers at once, asked for the character: the last of its outs.
fn looked_up(
  session session: Session,
  now now: Now,
  what what: connection_state.Lookup,
  rest rest: List(character_out.Out),
  written written: List(step.Effect(step.ConnectionEffect(exchange.Request))),
) -> connection_chat.Taken {
  case rest {
    [_, ..] -> panic as "the character decided outputs after its lookup"
    [] -> {
      let #(holder, character, entered) =
        held_player(
          session:,
          else_panic: "the character looks other characters up while the player is in the world",
        )
      connection_chat.Taken(connection_state.looking(
        session:,
        now:,
        holder:,
        character:,
        entered:,
        what:,
        before: written,
        within_ms: connection_state.ask_deadline_ms(session:, now:),
      ))
    }
  }
}

fn carried_out(
  session session: Session,
  original original: Session,
  now now: Now,
  outs outs: List(character_out.Out),
  written written: List(step.Effect(step.ConnectionEffect(exchange.Request))),
) -> connection_chat.Taken {
  case outs {
    [] -> connection_chat.Taken(Continue(session, written))
    [Log(level:, text:), ..rest] ->
      carried_out(
        session:,
        original:,
        now:,
        outs: rest,
        written: list.append(written, [
          connection_state.log(session:, level:, text:),
        ]),
      )
    [character_out.Chatted(effect:), ..rest] -> {
      let #(session, effects) =
        connection_chat.chat_effects(session:, effects: [effect])
      carried_out(
        session:,
        original:,
        now:,
        outs: rest,
        written: list.append(written, effects),
      )
    }
    [character_out.Invited(effect:), ..rest] ->
      carried_out(
        session:,
        original:,
        now:,
        outs: rest,
        written: list.append(written, [invite_effect(effect:)]),
      )
    [character_out.Visitors(effect:), ..rest] ->
      carried_out(
        session:,
        original:,
        now:,
        outs: rest,
        written: list.append(written, [visitors_effect(effect:)]),
      )
    [character_out.Grouped(effect:), ..rest] ->
      carried_out(
        session:,
        original:,
        now:,
        outs: rest,
        written: list.append(written, [group_effect(effect:)]),
      )
    [character_out.Channelled(effect:), ..rest] ->
      carried_out(
        session:,
        original:,
        now:,
        outs: rest,
        written: list.append(written, [channel_effect(effect:)]),
      )
    [character_out.Guilded(effect:), ..rest] ->
      carried_out(
        session:,
        original:,
        now:,
        outs: rest,
        written: list.append(written, [guild_effect(effect:)]),
      )
    [character_out.Traded(effect:), ..rest] ->
      carried_out(
        session:,
        original:,
        now:,
        outs: rest,
        written: list.append(written, [trade_effect(effect:)]),
      )
    [character_out.Listed(effect:), ..rest] ->
      carried_out(
        session:,
        original:,
        now:,
        outs: rest,
        written: list.append(written, [who_effect(effect:)]),
      )
    [character_out.RunCommand(command:), ..rest] ->
      case rest {
        [] -> connection_chat.Command(session:, written:, command:)
        [_, ..] -> panic as "the character decided outputs after a command"
      }
    [ToLink(message:), ..rest] -> {
      // The link takes it at once, after the effects before it, as the host delivers every
      // message in the order made: its writes stay in order with the unit's and the host's.
      let #(linking, linked) =
        game_link.step(session.linking, now, game_link.CharacterSent(message:))
      // A new character select holds no player: the character's end is the host's too.
      let session = case message {
        link_message.ToSelect(..) ->
          Session(..session, status: connection_state.NotPlaying, paused: False)
        link_message.Frames(..)
        | link_message.Settled(..)
        | link_message.Refused(..)
        | link_message.UnitNamed(..)
        | link_message.Ended(..) -> session
      }
      let effects =
        list.map(linked, fn(out) {
          case out {
            game_link.Do(effect:) -> effect
            game_link.Log(level:, text:) ->
              connection_state.log(session:, level:, text:)
            game_link.Unhandled(..)
            | game_link.Ask(..)
            | game_link.ToCharacter(..)
            | game_link.ToUnit(..) ->
              panic as "the link did more than write for a message of the character"
          }
        })
      carried_out(
        session: Session(..session, linking:),
        original:,
        now:,
        outs: rest,
        written: list.append(written, effects),
      )
    }
    [ToUnit(message:), ..rest] ->
      to_unit(session:, original:, now:, message:, rest:, written:)
    [character_out.CancelsStayTimers, ..rest] ->
      carried_out(
        session:,
        original:,
        now:,
        outs: rest,
        written: list.append(written, connection_state.stay_timers_cancelled()),
      )
    [character_out.AsksReady(connection:, invite:, attempt:, trader:), ..rest] ->
      asked_service(
        session:,
        now:,
        rest:,
        written:,
        else_panic: "the character asks the trades service with the player held",
        ask: fn(_, answer_by_ms) {
          let ready =
            trades_rule.Ready(invite:, attempt:, trader:, answer_by_ms:)
          exchange.AskTrades(trades_rule.Message(connection:, command: ready))
        },
      )
    [
      character_out.AsksGuildBank(
        connection:,
        guild:,
        amount:,
        held:,
        cap:,
        account_id:,
        session_epoch:,
      ),
      ..rest
    ] ->
      asked_service(
        session:,
        now:,
        rest:,
        written:,
        else_panic: "the character asks the guilds service with the player held",
        ask: fn(character, answer_by_ms) {
          let move =
            guilds_rule.BankMoney(
              guild:,
              amount:,
              held:,
              cap:,
              account_id:,
              session_epoch:,
              answer_by_ms:,
            )
          exchange.AskGuilds(guilds_rule.FromCharacter(
            connection:,
            character:,
            command: move,
          ))
        },
      )
    [
      character_out.AsksGuildRepair(
        connection:,
        guild:,
        worn:,
        cost:,
        account_id:,
        session_epoch:,
      ),
      ..rest
    ] ->
      asked_service(
        session:,
        now:,
        rest:,
        written:,
        else_panic: "the character asks the guilds service with the player held",
        ask: fn(character, answer_by_ms) {
          exchange.AskGuilds(guilds_rule.FromCharacter(
            connection:,
            character:,
            command: guilds_rule.BankRepair(
              guild:,
              worn:,
              cost:,
              account_id:,
              session_epoch:,
              answer_by_ms:,
            ),
          ))
        },
      )
    [
      character_out.AsksGuildItem(
        connection:,
        guild:,
        move:,
        limits:,
        account_id:,
        session_epoch:,
      ),
      ..rest
    ] ->
      asked_service(
        session:,
        now:,
        rest:,
        written:,
        else_panic: "the character asks the guilds service with the player held",
        ask: fn(character, answer_by_ms) {
          exchange.AskGuilds(guilds_rule.FromCharacter(
            connection:,
            character:,
            command: guilds_rule.BankItem(
              guild:,
              move:,
              limits:,
              account_id:,
              session_epoch:,
              answer_by_ms:,
            ),
          ))
        },
      )
    [character_out.AskBy(request:, by_ms:, ..), ..rest] ->
      asked_store(
        session:,
        now:,
        request:,
        rest:,
        written:,
        within_ms: int.min(
          int.max(0, by_ms - now.monotonic_ms),
          connection_state.ask_deadline_ms(session:, now:),
        ),
      )
    [character_out.AskCopy(map:, message:, ..), ..rest] ->
      case rest {
        [_, ..] -> panic as "the character decided outputs after its ask"
        [] -> {
          let #(holder, character, entered) =
            held_player(
              session:,
              else_panic: "the character asks a copy with the player held",
            )
          connection_chat.Taken(connection_state.asking_copy(
            session:,
            now:,
            holder:,
            character:,
            entered:,
            map:,
            message:,
            before: written,
          ))
        }
      }
    [character_out.AskMap(message:, ..), ..rest] ->
      case rest {
        [_, ..] -> panic as "the character decided outputs after its ask"
        [] -> {
          let #(holder, character, entered) =
            held_player(
              session:,
              else_panic: "the character asks the map with the player held",
            )
          connection_chat.Taken(connection_state.asking_map(
            session:,
            now:,
            holder:,
            character:,
            entered:,
            message:,
            before: written,
          ))
        }
      }
    [character_out.Goes(destination:, facts:, residence:), ..rest] ->
      case rest {
        [_, ..] -> panic as "the character decided outputs after a `!go`"
        [] ->
          connection_chat.Went(
            session:,
            written:,
            destination:,
            facts:,
            residence:,
          )
      }
    [character_out.Joins(place:, health:, told:), ..rest] ->
      case rest {
        [_, ..] -> panic as "the character decided outputs after its join"
        [] -> connection_chat.Rejoin(session:, written:, place:, health:, told:)
      }
    [Draw(count:), ..rest] ->
      case rest {
        [_, ..] -> panic as "the character decided outputs after its draw"
        [] -> {
          let #(link, entropy) = client_connection.draw(session.link, count)
          after_nested(
            nested: taken(
              session: Session(..session, link:),
              now:,
              message: character_message.Drawn(entropy:),
            ),
            original:,
            now:,
            rest: [],
            written:,
          )
        }
      }
    [character_out.Online(row:, asked:), ..rest] ->
      looked_up(
        session:,
        now:,
        what: connection_state.Presence(row:, asked:),
        rest:,
        written:,
      )
    [character_out.LooksUpInvited(name:, target:), ..rest] ->
      looked_up(
        session:,
        now:,
        what: connection_state.InvitedPresence(name:, target:),
        rest:,
        written:,
      )
    [character_out.ReadFriends(named:, reading:), ..rest] ->
      looked_up(
        session:,
        now:,
        what: connection_state.FriendRows(named:, reading:),
        rest:,
        written:,
      )
    [character_out.StartsFriendRound(after_ms:), ..rest] ->
      carried_out(
        session:,
        original:,
        now:,
        outs: rest,
        written: list.append(written, [
          OwnEffect(StartTimer(
            timer: connection_state.friend_round_timer,
            after_ms:,
          )),
        ]),
      )
    [character_out.StartsAccountRound(after_ms:), ..rest] ->
      carried_out(
        session:,
        original:,
        now:,
        outs: rest,
        written: list.append(written, [
          OwnEffect(StartTimer(
            timer: connection_state.account_round_timer,
            after_ms:,
          )),
        ]),
      )
    [Ask(request:, kind:), ..rest] -> {
      let #(session, written) =
        begun_by_its_save(session:, now:, kind:, written:)
      asked_store(
        session:,
        now:,
        request:,
        rest:,
        written:,
        within_ms: connection_state.ask_deadline_ms(session:, now:),
      )
    }
    [SaveDone(..), ..rest] ->
      // What follows a save is its caller's: the status says which ask ended.
      case rest {
        [_, ..] -> panic as "the character decided outputs after its save ended"
        [] -> connection_chat.Taken(Continue(session, written))
      }
    [Ends(level:, text:), ..rest] ->
      case rest {
        [_, ..] ->
          panic as "the character decided outputs after it ended the connection"
        [] ->
          connection_chat.Taken(
            connection_state.told(
              session: Session(..session, status: original.status),
              now:,
              reason: LostUserServer,
              level:,
              text:,
            )
            |> client_connection.prepended(effects: written),
          )
      }
    [StopsWaiting, ..rest] ->
      case rest {
        [_, ..] ->
          panic as "the character decided outputs after the server began stopping"
        [] ->
          connection_chat.Taken(
            connection_state.stopped(
              Session(..session, status: original.status),
              now,
            )
            |> client_connection.prepended(effects: written),
          )
      }
    [WaitsForTheStop, ..rest] ->
      case rest {
        [_, ..] ->
          panic as "the character decided outputs after the server began stopping"
        [] -> connection_chat.Taken(Done(session, written))
      }
    [StartsSaveTimer, ..rest] ->
      carried_out(
        session:,
        original:,
        now:,
        outs: rest,
        written: list.append(written, [
          OwnEffect(StartTimer(
            timer: connection_state.save_timer,
            after_ms: place_save.save_period_ms,
          )),
        ]),
      )
    [StartsSaveRetry(after_ms:), ..rest] ->
      carried_out(
        session:,
        original:,
        now:,
        outs: rest,
        written: list.append(written, [
          OwnEffect(StartTimer(
            timer: connection_state.save_retry_timer,
            after_ms:,
          )),
        ]),
      )
    [CancelsSaveRetry, ..rest] ->
      carried_out(
        session:,
        original:,
        now:,
        outs: rest,
        written: list.append(written, [
          OwnEffect(CancelTimer(timer: connection_state.save_retry_timer)),
        ]),
      )
    [StartsQuestResetTimer(after_ms:), ..rest] ->
      carried_out(
        session:,
        original:,
        now:,
        outs: rest,
        written: list.append(written, [
          OwnEffect(StartTimer(
            timer: connection_state.quest_reset_timer,
            after_ms:,
          )),
        ]),
      )
    [character_out.StartsDailyLoginTimer(after_ms:), ..rest] ->
      carried_out(
        session:,
        original:,
        now:,
        outs: rest,
        written: list.append(written, [
          OwnEffect(StartTimer(
            timer: connection_state.daily_login_timer,
            after_ms:,
          )),
        ]),
      )
    [character_out.StartsReportDeadline(request:), ..rest] ->
      carried_out(
        session:,
        original:,
        now:,
        outs: rest,
        written: list.append(written, [
          OwnEffect(StartTimer(
            timer: connection_state.report_deadline_timer(request:),
            after_ms: session.settings.ask_deadline_ms,
          )),
        ]),
      )
    [character_out.CancelsReportDeadline(request:), ..rest] ->
      carried_out(
        session:,
        original:,
        now:,
        outs: rest,
        written: list.append(written, [
          OwnEffect(
            step.CancelTimer(timer: connection_state.report_deadline_timer(
              request:,
            )),
          ),
        ]),
      )
    [character_out.Fails(text:, notice:), ..rest] ->
      case rest {
        [_, ..] -> panic as "the character decided outputs after the unit failed"
        [] ->
          connection_chat.Taken(
            case notice {
              None -> connection_state.end_for(session:, now:, text:)
              Some(reason) ->
                connection_state.told(
                  session:,
                  now:,
                  reason:,
                  level: step.LogError,
                  text:,
                )
            }
            |> client_connection.prepended(effects: written),
          )
      }
    [character_out.Breaks(text:), ..rest] ->
      case rest {
        [_, ..] ->
          panic as "the character decided outputs after it broke the connection"
        [] ->
          connection_chat.Taken(
            connection_state.end_for(session:, now:, text:)
            |> client_connection.prepended(effects: written),
          )
      }
    [MovesDeadline(timer:, move:), ..rest] ->
      carried_out(
        session:,
        original:,
        now:,
        outs: rest,
        written: list.append(
          written,
          connection_state.deadline_timer_moved(
            session:,
            timer: connection_state.timer_of(deadline: timer),
            move:,
          ),
        ),
      )
  }
}

/// A message of the character for the unit of the player in the world, told to the unit, then the
/// rest of the character's outs. A `Leave` also copies the whisper number and the invite numbers: a reply to a
/// whisper or an invite of this stay never meets a new one.
fn to_unit(
  session session: Session,
  original original: Session,
  now now: Now,
  message message: unit_message.CharacterMessage,
  rest rest: List(character_out.Out),
  written written: List(step.Effect(step.ConnectionEffect(exchange.Request))),
) -> connection_chat.Taken {
  case connection_state.entered_of(session.status) {
    None -> without_a_unit(session:, original:, now:, message:, rest:, written:)
    Some(unit) -> {
      let session = case message {
        unit_message.Leave(..) -> numbers_kept(session:)
        unit_message.Begin(..)
        | unit_message.Copy(..)
        | unit_message.ReportNow(..)
        | unit_message.TellMap(..)
        | unit_message.Probe(..)
        | unit_message.Place(..)
        | unit_message.DepartureHeld(..)
        | unit_message.EntranceAnswered(..)
        | unit_message.ResetAnswered(..)
        | unit_message.MovedOut(..)
        | unit_message.BindHeld(..) -> session
      }
      carried_out(
        session:,
        original:,
        now:,
        outs: rest,
        written: list.append(written, [
          unit_handle.tells(
            unit:,
            told: unit_message.FromCharacterTold(message:),
            now:,
          ),
        ]),
      )
    }
  }
}

/// A message of the character for a connection that holds no unit: a bind saved is not told (the
/// next unit starts with the bind point the character holds), and any other is the character's bug.
fn without_a_unit(
  session session: Session,
  original original: Session,
  now now: Now,
  message message: unit_message.CharacterMessage,
  rest rest: List(character_out.Out),
  written written: List(step.Effect(step.ConnectionEffect(exchange.Request))),
) -> connection_chat.Taken {
  case message {
    unit_message.BindHeld(..) ->
      carried_out(session:, original:, now:, outs: rest, written:)
    unit_message.Copy(..)
    | unit_message.ReportNow(..)
    | unit_message.TellMap(..)
    | unit_message.Leave(..)
    | unit_message.Begin(..)
    | unit_message.Probe(..)
    | unit_message.Place(..)
    | unit_message.DepartureHeld(..)
    | unit_message.EntranceAnswered(..)
    | unit_message.ResetAnswered(..)
    | unit_message.MovedOut(..) ->
      panic as "the character sent the unit of the player in the world a message with no unit held"
  }
}

/// A character the map refused to take back, which no rule steps: its group feature leaves
/// here. The effects are the shell's, and the session keeps the next watch's number.
pub fn groups_left(
  session session: Session,
  held held: group.State,
) -> #(Session, List(step.Effect(step.ConnectionEffect(exchange.Request)))) {
  let connection = client_connection.connection(session.link)
  let #(left, effects) = group.left(group: held, connection:)
  let shell =
    list.filter_map(effects, fn(effect) {
      case effect {
        group.Shell(effect:) -> Ok(group_effect(effect:))
        // `left` only asks the shell.
        _ -> Error(Nil)
      }
    })
  #(Session(..session, next_group_watch: left.next_watch), shell)
}

/// As `groups_left`, for the friend invites: each sender is told and each watch released, as at a
/// camp, and the session keeps the invites' numbers.
pub fn invites_left(
  session session: Session,
  held held: friend_invite.Invites,
) -> #(Session, List(step.Effect(step.ConnectionEffect(exchange.Request)))) {
  let #(left, effects) = friend_invite.left(invites: held)
  let shell =
    list.filter_map(effects, fn(effect) {
      case effect {
        friend_invite.Shell(effect:) -> Ok(invite_effect(effect:))
        // The client goes to character select, which clears its invites.
        _ -> Error(Nil)
      }
    })
  #(
    Session(..session, invite_numbers: friend_invite.numbers_of(invites: left)),
    shell,
  )
}

/// As `invites_left`, for the invite to be neighbours that `neighbouring` of the character `own`
/// holds: its timer is cancelled and its sender told it expired.
pub fn neighbour_invite_left(
  neighbouring neighbouring: neighbour_invite.State,
  own own: neighbour_tell.Sender,
) -> List(step.Effect(step.ConnectionEffect(exchange.Request))) {
  let #(_, effects) = neighbour_invite.left(state: neighbouring, own:)
  list.flat_map(effects, fn(effect) {
    case effect {
      neighbours.Tell(name:, tell:) ->
        list.map(
          friend_invite.told_by_name(name:, tell: friend_tell.Neighbour(tell:)),
          invite_effect,
        )
      neighbours.CancelsTimer -> [
        connection_state.deadline_timer_move(
          timer: connection_state.timer_of(
            deadline: character_out.OfNeighbourInvite,
          ),
          move: deadline_timer.CancelDeadlineTimer,
        ),
      ]
      // The client goes to character select, which clears what it was shown.
      neighbours.Send(..) | neighbours.Log(..) | neighbours.StartsTimer -> []
    }
  })
}

/// The session with the chat's next whisper number, the friend invites' numbers and the group's
/// next watch number, which count for the connection's life, copied from the character that
/// leaves, so a reply to a whisper, an invite or a tell of this stay never meets a new one.
fn numbers_kept(session session: Session) -> Session {
  case connection_state.character_of(session.status) {
    Some(character) ->
      Session(
        ..session,
        next_whisper: chat.next_whisper(chat: character.chat),
        invite_numbers: friend_invite.numbers_of(invites: character.invites),
        next_group_watch: character.group.next_watch,
        next_guild_invite: guild.next_invite(state: character.guild),
        last_channel_entry: character.channels.entry,
      )
    None -> session
  }
}

/// A message the character took in the middle of carrying out its outs (the unit's report, its
/// entropy): what it answered is carried out before the outs that follow. An ask, or the end of
/// the connection, ends the step and nothing may follow it.
fn after_nested(
  nested nested: Handled(Session),
  original original: Session,
  now now: Now,
  rest rest: List(character_out.Out),
  written written: List(step.Effect(step.ConnectionEffect(exchange.Request))),
) -> connection_chat.Taken {
  case nested {
    Continue(session, answered) ->
      carried_out(
        session:,
        original:,
        now:,
        outs: rest,
        written: list.append(written, answered),
      )
    connection_exchange.Asking(..) | Done(..) ->
      case rest {
        [] ->
          connection_chat.Taken(client_connection.prepended(
            handled: nested,
            effects: written,
          ))
        [_, ..] ->
          panic as "the character decided outputs after a step that asks or ends"
      }
  }
}

/// The effects of a step of the character that only writes, or the step that asked or ended the
/// connection instead (a gear copy the unit cannot work out ends it with reason 8). For a caller
/// that returns `Handled`: it puts the effects it wrote before in front of the `Error`.
pub fn written_or_ended(
  handled handled: Handled(Session),
) -> Result(
  #(Session, List(step.Effect(step.ConnectionEffect(exchange.Request)))),
  Handled(Session),
) {
  case handled {
    Continue(session, effects) -> Ok(#(session, effects))
    connection_exchange.Asking(..) | Done(..) -> Error(handled)
  }
}

/// The effects of a step of the character that only writes: a step that asks or ends the
/// connection is a bug where the caller takes an event of the unit, which cannot end the
/// connection.
pub fn written(
  handled handled: Handled(Session),
) -> #(Session, List(step.Effect(step.ConnectionEffect(exchange.Request)))) {
  case handled {
    Continue(session, effects) -> #(session, effects)
    connection_exchange.Asking(..) | Done(..) ->
      panic as "a step of the character that takes an event of the unit asked or ended the connection: only the end of an input asks"
  }
}

/// What the end of an input leaves for the character to complete: the next quest the server owes
/// the player, the achievements a kill ticked or the next drop a kill owes them is taken
/// (`character_rule` `Completing`), only when the input goes on with the player in the world, and
/// carried out after the input's effects. The facts are built only when one is owed.
pub fn completing(
  handled handled: Handled(Session),
  now now: Now,
) -> Handled(Session) {
  case handled {
    Continue(session, effects) ->
      case connection_state.standing(session) {
        connection_state.Present(character: player, ..) ->
          case character.owes_completion(state: player) {
            False -> handled
            True ->
              taken(
                session:,
                now:,
                message: character_message.Fired(
                  trigger: character_message.OwedCompletion,
                ),
              )
              |> client_connection.prepended(effects:)
          }
        connection_state.NoPlayer | connection_state.Paused(..) -> handled
      }
    connection_exchange.Asking(..) | Done(..) -> handled
  }
}

/// The shell's effect for a watch, tell or retry timer of the group feature.
fn group_effect(
  effect effect: group.ShellEffect,
) -> step.Effect(step.ConnectionEffect(exchange.Request)) {
  case effect {
    group.Watch(watch:, target:) -> Watch(watch:, target:)
    group.Unwatch(watch:) -> Unwatch(watch:)
    group.TellGroups(watch:, message:) ->
      OwnEffect(step.TellWatched(watch:, request: AskGame(TellGroups(message))))
    group.TellPeer(watch:, tell:) ->
      OwnEffect(step.TellWatched(watch:, request: AskGame(TellGroupPeer(tell))))
    group.TellConnection(to:, tell:) ->
      OwnEffect(step.Tell(
        to: step.Connection(to),
        request: AskGame(TellGroupPeer(tell)),
      ))
    group.StartsRetry(after_ms:) ->
      OwnEffect(StartTimer(timer: connection_state.group_retry_timer, after_ms:))
    group.CancelsRetry ->
      OwnEffect(CancelTimer(timer: connection_state.group_retry_timer))
    group.StartsRemoval(number:, after_ms:) ->
      OwnEffect(StartTimer(
        timer: connection_state.removal_timer(number:),
        after_ms:,
      ))
    group.CancelsRemoval(number:) ->
      OwnEffect(CancelTimer(timer: connection_state.removal_timer(number:)))
  }
}

/// The shell's effect for a watch, tell, channel change or retry timer of the guild feature.
fn guild_effect(
  effect effect: guild.ShellEffect,
) -> step.Effect(step.ConnectionEffect(exchange.Request)) {
  case effect {
    guild.Watch(watch:, target:) -> Watch(watch:, target:)
    guild.Unwatch(watch:) -> Unwatch(watch:)
    guild.TellGuilds(watch:, message:) ->
      OwnEffect(step.TellWatched(
        watch:,
        request: AskGame(exchange.TellGuilds(message)),
      ))
    guild.JoinChannel(guild: GuildId(guild_id)) ->
      OwnEffect(step.JoinGroup(address: step.GuildChannel(guild_id)))
    guild.LeaveChannel(guild: GuildId(guild_id)) ->
      OwnEffect(step.LeaveGroup(address: step.GuildChannel(guild_id)))
    guild.StartsRetry(after_ms:) ->
      OwnEffect(StartTimer(timer: connection_state.guild_retry_timer, after_ms:))
    guild.CancelsRetry ->
      OwnEffect(CancelTimer(timer: connection_state.guild_retry_timer))
    guild.Inviting(effect:) -> guild_invite_effect(effect:)
  }
}

/// The shell's effect for a watch, tell, group or retry timer of the custom channels feature.
fn channel_effect(
  effect effect: custom_channels.ShellEffect,
) -> step.Effect(step.ConnectionEffect(exchange.Request)) {
  case effect {
    custom_channels.Watch(watch:, target:) -> Watch(watch:, target:)
    custom_channels.Unwatch(watch:) -> Unwatch(watch:)
    custom_channels.TellChannels(watch:, message:) ->
      OwnEffect(step.TellWatched(
        watch:,
        request: AskGame(exchange.TellChannels(message)),
      ))
    custom_channels.JoinGroup(channel_id:) ->
      OwnEffect(step.JoinGroup(address: step.CustomChannel(channel_id)))
    custom_channels.LeaveGroup(channel_id:) ->
      OwnEffect(step.LeaveGroup(address: step.CustomChannel(channel_id)))
    custom_channels.StartsRetry(after_ms:) ->
      OwnEffect(StartTimer(
        timer: connection_state.channel_retry_timer,
        after_ms:,
      ))
    custom_channels.CancelsRetry ->
      OwnEffect(CancelTimer(timer: connection_state.channel_retry_timer))
  }
}

/// The shell's effect for a watch or tell of the trade feature.
fn trade_effect(
  effect effect: trade.ShellEffect,
) -> step.Effect(step.ConnectionEffect(exchange.Request)) {
  case effect {
    trade.Watch(watch:, target:) -> Watch(watch:, target:)
    trade.Unwatch(watch:) -> Unwatch(watch:)
    trade.TellTrades(watch:, message:) ->
      OwnEffect(step.TellWatched(watch:, request: AskGame(TellTrades(message))))
    trade.TellPartner(to:, tell:) ->
      OwnEffect(step.Tell(to: step.Unit(to), request: AskGame(TellTrader(tell))))
  }
}

/// The shell's effect for a watch, tell or timer of a guild invite.
fn guild_invite_effect(
  effect effect: guild_invite.ShellEffect,
) -> step.Effect(step.ConnectionEffect(exchange.Request)) {
  case effect {
    guild_invite.Watch(watch:, target:) -> Watch(watch:, target:)
    guild_invite.Unwatch(watch:) -> Unwatch(watch:)
    guild_invite.TellWatched(watch:, tell:) ->
      OwnEffect(step.TellWatched(watch:, request: AskGame(TellGuildPeer(tell))))
    guild_invite.Tell(to:, tell:) ->
      OwnEffect(step.Tell(
        to: step.Connection(to),
        request: AskGame(TellGuildPeer(tell)),
      ))
    guild_invite.StartsTimer(invite:, after_ms:) ->
      OwnEffect(StartTimer(
        timer: connection_state.guild_invite_timer(invite:),
        after_ms:,
      ))
    guild_invite.CancelsTimer(invite:) ->
      OwnEffect(
        CancelTimer(timer: connection_state.guild_invite_timer(invite:)),
      )
  }
}

/// The shell's effect for a tell, table read or timer of the who list.
pub fn who_effect(
  effect effect: who_list.ShellEffect,
) -> step.Effect(step.ConnectionEffect(exchange.Request)) {
  case effect {
    who_list.TellIndex(message:) ->
      OwnEffect(step.Tell(
        to: step.WhoIndex,
        request: AskGame(TellWhoIndex(message:)),
      ))
    who_list.ReadTable(asker:, request:, conditions:) ->
      OwnEffect(step.Tell(
        to: step.WhoTable,
        request: AskGame(ReadWho(asker:, request:, conditions:)),
      ))
    who_list.StartResend ->
      OwnEffect(StartTimer(
        timer: connection_state.who_resend_timer,
        after_ms: who_index.resend_ms,
      ))
  }
}

/// The shell's effect for a watch, tell or timer of the friend invites.
fn invite_effect(
  effect effect: friend_invite.ShellEffect,
) -> step.Effect(step.ConnectionEffect(exchange.Request)) {
  case effect {
    friend_invite.Watch(watch:, target:) -> Watch(watch:, target:)
    friend_invite.Unwatch(watch:) -> Unwatch(watch:)
    friend_invite.TellWatched(watch:, tell:) ->
      OwnEffect(step.TellWatched(watch:, request: AskGame(TellFriend(tell))))
    friend_invite.Tell(to:, tell:) ->
      OwnEffect(step.Tell(
        to: step.Connection(to),
        request: AskGame(TellFriend(tell)),
      ))
    friend_invite.StartsTimer(invite:) ->
      OwnEffect(StartTimer(
        timer: connection_state.invite_timer(invite:),
        after_ms: friend_invite.timeout_ms,
      ))
    friend_invite.CancelsTimer(invite:) ->
      OwnEffect(CancelTimer(timer: connection_state.invite_timer(invite:)))
  }
}

/// What the host carries out for the group of a home's visitors.
fn visitors_effect(
  effect effect: visit.VisitorsEffect,
) -> step.Effect(step.ConnectionEffect(exchange.Request)) {
  case effect {
    visit.JoinsVisitors(residence_id:) ->
      OwnEffect(step.JoinGroup(address: step.HomeVisitors(residence_id)))
    visit.LeavesVisitors(residence_id:) ->
      OwnEffect(step.LeaveGroup(address: step.HomeVisitors(residence_id)))
    visit.TellsVisitors(residence_id:) ->
      OwnEffect(step.Tell(
        to: step.HomeVisitors(residence_id),
        request: AskGame(TellFriend(friend_tell.HomeChanged(residence_id:))),
      ))
  }
}
