//// What a character in the world does with the who list (layer: rule of the character; no
//// process). It tells the who index the row the list shows of the player, and it answers the
//// client's /who (0x959) with 0x95A.
////
//// ```
//// the world is entered   ─▶ Enter(row), the resend timer
//// the row changes        ─▶ Enter(row)
//// the resend timer fires ─▶ Enter(row), the resend timer
//// the camp ends          ─▶ Exit
//// 0x959                  ─▶ ReadTable, or 0x95A with no row over the cooldown
//// the table's players    ─▶ 0x95A
//// ```
////
//// The index is only told, so a tell can be lost: the index ended with it unread, no index ran,
//// or the table ended with the index. The resend alone heals a lost `Enter`, so a listed player
//// is right again within `who_index.resend_ms`. A player who has left resends nothing, so after
//// a lost `Exit` the row stays until the index, two periods after it starts again, drops it
//// (genesis_prime/platform/who_index). A connection that ends tells nothing: the index's watch
//// removes its row.

import genesis_prime/data/message/bit_stream
import genesis_prime/data/message/who_entry.{WhoEntry}
import genesis_prime/data/message/who_request.{type WhoRequest}
import genesis_prime/data/message/who_response.{WhoResponse}
import genesis_prime/data/table/loader/store.{type Tables}
import genesis_prime/platform/socket/frame.{type Frame, Frame}
import genesis_prime/platform/step/step.{
  type ConnectionId, type LogLevel, LogWarning,
}
import genesis_prime/platform/who_index
import genesis_prime/shared/chat/who.{type WhoPlayer}
import gleam/list
import gleam/option.{type Option, None, Some}

/// The asker's count of /who requests, and the row the who index was last told, none while the
/// character is not listed.
pub type State {
  State(limiter: who.Limiter, listed: Option(WhoPlayer))
}

/// What the host carries out for the who list.
pub type ShellEffect {
  /// Tell the who index.
  TellIndex(message: who_index.Message(WhoPlayer))
  /// Read the who table for the request of the player whose row is `asker`; both come back with
  /// the players, so that the answer is for the row the table was filtered by.
  ReadTable(
    asker: WhoPlayer,
    request: WhoRequest,
    conditions: List(List(who_index.Condition)),
  )
  /// Start the timer that tells the row again, after `who_index.resend_ms`.
  StartResend
}

/// What a step of the who list decided, in order.
pub type Effect {
  Shell(effect: ShellEffect)
  Send(frame: Frame)
  Log(level: LogLevel, text: String)
}

pub fn new() -> State {
  State(limiter: who.new_limiter(), listed: None)
}

fn enter(row: WhoPlayer, connection: ConnectionId) -> Effect {
  Shell(
    TellIndex(
      who_index.Enter(row: who_index.WhoRow(
        character_id: row.character_id,
        connection:,
        player: row,
      )),
    ),
  )
}

/// The player is in the world, on the connection `connection`.
pub fn entered(
  state state: State,
  row row: WhoPlayer,
  connection connection: ConnectionId,
) -> #(State, List(Effect)) {
  #(State(..state, listed: Some(row)), [
    enter(row, connection),
    Shell(StartResend),
  ])
}

/// `row` is what the list shows of the player now: a listed player whose row differs from the one
/// told tells it.
pub fn changed(
  state state: State,
  row row: WhoPlayer,
  connection connection: ConnectionId,
) -> #(State, List(Effect)) {
  case state.listed {
    Some(told) if told != row -> #(State(..state, listed: Some(row)), [
      enter(row, connection),
    ])
    Some(_) | None -> #(state, [])
  }
}

/// The resend timer fired: a listed player's row is told again.
pub fn resend(
  state state: State,
  connection connection: ConnectionId,
) -> #(State, List(Effect)) {
  case state.listed {
    Some(row) -> #(state, [enter(row, connection), Shell(StartResend)])
    None -> #(state, [])
  }
}

/// The stay goes on after a pause, which cancelled the timer.
pub fn resumed(state state: State) -> #(State, List(Effect)) {
  case state.listed {
    Some(_) -> #(state, [Shell(StartResend)])
    None -> #(state, [])
  }
}

/// The player left the world with its connection open.
pub fn left(
  state state: State,
  connection connection: ConnectionId,
) -> #(State, List(Effect)) {
  case state.listed {
    Some(row) -> #(State(..state, listed: None), [
      Shell(exit(character_id: row.character_id, connection:)),
    ])
    None -> #(state, [])
  }
}

/// The tell that takes the character off the list of the index.
pub fn exit(
  character_id character_id: Int,
  connection connection: ConnectionId,
) -> ShellEffect {
  TellIndex(who_index.Exit(character_id:, connection:))
}

/// The client's /who at `now_ms` from the player of the row `asker`: counted against the
/// cooldown, checked, and, if it stands, the table is read for it.
pub fn asked(
  state state: State,
  tables tables: Tables,
  now_ms now_ms: Int,
  asker asker: WhoPlayer,
  request request: WhoRequest,
) -> #(State, List(Effect)) {
  // No candidate is given: the players come with the table's answer, and only the limit and the
  // request's values are judged here.
  let #(limiter, judged) =
    who.ask(
      tables:,
      limiter: state.limiter,
      now_ms:,
      asker:,
      request:,
      candidates: [],
    )
  let effect = case judged {
    Ok(who.Answer(result: who.WhoUnderCooldown, ..) as answer) ->
      answered(answer)
    Ok(who.Answer(..)) ->
      Shell(ReadTable(
        asker:,
        request:,
        conditions: who.conditions(tables:, asker:, request:),
      ))
    Error(refused) -> refusal(refused)
  }
  #(State(..state, limiter:), [effect])
}

/// The players the table gave for `request`, or `Error(Nil)` when there was no table: the
/// answer is then Partial with no row, which is a guess. `asker` is the row the request was made
/// with, so a change of the asker's zone since then changes nothing of the answer.
pub fn found(
  state state: State,
  tables tables: Tables,
  asker asker: WhoPlayer,
  request request: WhoRequest,
  found found: Result(List(WhoPlayer), Nil),
) -> #(State, List(Effect)) {
  let effect = case found {
    Ok(candidates) ->
      case who.answer(tables:, asker:, request:, candidates:) {
        Ok(answer) -> answered(answer)
        Error(refused) -> refusal(refused)
      }
    Error(Nil) -> answered(who.Answer(rows: [], result: who.WhoPartial))
  }
  #(state, [effect])
}

fn refusal(refused: who.Refused) -> Effect {
  let held = case refused {
    who.BadGroupValues(..) -> "group values"
    who.BadTerm(..) -> "a term"
  }
  Log(
    level: LogWarning,
    text: "a /who with " <> held <> " the client cannot send is not answered",
  )
}

fn answered(answer: who.Answer) -> Effect {
  let entries =
    list.map(answer.rows, fn(row) {
      WhoEntry(
        name: row.name,
        realm_name: row.realm_name,
        level: row.level,
        race_id: row.race_id,
        class_id: row.class_id,
        sex: row.sex,
        faction_id: row.faction_id,
        path: row.path,
        world_zone_id: row.world_zone_id,
      )
    })
  Send(Frame(
    message_id: who_response.message_id,
    body: bit_stream.must(
      WhoResponse(entries:, result: who.result_number(answer.result)),
      who_response.encode,
    ),
  ))
}
