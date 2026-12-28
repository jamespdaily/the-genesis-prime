//// The development commands carried out on the game connection
//// (genesis_prime/connection/connection): a command line the chat took with the
//// setting on and the tables allowed (genesis_prime/character/chat/dev_command) is run
//// here, with the state the connection holds. The chat cannot run it itself:
//// the commands reach modules that import the connection's effects, which
//// import the chat.
////
//// ```
//// chat_message ─▶ Command(session, written, command) ─▶ run
////   Summon                           ─▶ chat.summoning ─▶ the map is asked
////   GiveItem                         ─▶ info log, vendor_purchase.given ─▶ the store is asked, or one system line
////   RaiseToLevel / RaiseToExperience ─▶ experience.raised(held, target)
////        Ok(credited) ─▶ info log, connection/character.taken `Credited` (0x1ac, 0x938 ...), one system line
////        Already, Lowering ─▶ one system line, nothing changes
////   SetCurrency                      ─▶ info log, store SetCurrency asked, status Granting
////        granted: CurrencySet ─▶ 0x919 (0xdd when higher), one system line
////                 ItemsNotSaved, SaveRefused ─▶ log, one "not set" line, nothing changes
////                 no answer ─▶ reason 8 after one SavePlace (character_ask)
////   SetAccountCurrency               ─▶ info log, store SetAccountCurrency asked, status Granting
////        granted: CurrencySet ─▶ 0x967 (no 0xdd: the client raises its own gain event), one system line
////                 ItemsNotSaved, SaveRefused ─▶ log, one "not set" line, nothing changes
////                 no answer ─▶ reason 8 after one SavePlace (character_ask)
////   CompleteQuest                    ─▶ character `QuestDone`
////        finished ─▶ one system line, nothing changes
////        else ─▶ info log, 0x35C state 3, the deadline timer moved, the objectives settled,
////                one system line (all the character's, genesis_prime/character/event_step)
////   PathExperience                   ─▶ character `PathExperienceAdd`
////        added ─▶ 0x1aa with the new total, one system line
////        nothing to add ─▶ one system line, nothing changes
////   Title                            ─▶ character `TitleGranted`
////        granted ─▶ the title saved, 0x18a, one system line
////        owned, no such title, refused ─▶ one system line, nothing changes
////   RevokeTitle                      ─▶ character `TitleRevoked`
////        revoked ─▶ the flag saved, 0x18a with the revoked bit, one system line
////        not owned, revoked already, refused ─▶ one system line, nothing changes
////   Go ─▶ dead ─▶ one system line, nothing changes
////      └ the Skyplot, no residence held ─▶ one system line, nothing changes
////      └ the map the player is in ─▶ info log, the current cast stopped, projector.placed_at,
////                                   one system line, objectives settled
////      └ another map (another world, or the Skyplot's map of the residence) ─▶ info log,
////        world.leaving_to (the unit leaves its viewers, the map is asked to take the player
////        out) ─▶ Left ─▶ the new map's join ─▶ Joined: the entry burst, the chat burst, one
////        system line
//// ```
////
//// - **The client takes experience only upward**, by 0x1ac adding to it, so a
////   target at or below what the player holds changes nothing and is answered
////   with a line (`opcode.0x1ac`).
//// - **A raise is a gain of kind 1, Cheat**, written as any gain is, with the
////   level rise's frames when it crosses a level (genesis_prime/character/quest/quest_progress_step).
//// - **Every accepted command is logged once** at info, naming the command and
////   what it changed; a refused one writes its line and no log, since the line is
////   its record.
//// - **A raise asks no process**: the new level and experience are saved with the
////   place by the next save, as any gain is.
//// - **A path gain asks no process**: `!pathxp` is a message to the character, which adds to
////   the active path's total (genesis_prime/character/path_gain), and the total is saved with
////   the place and at a turn-in, as the character's experience is.
//// - **A title grant asks the store**: `!title` is a message to the character, which asks the
////   store's `SaveTitle` (genesis_prime/character/title_grant decides) and answers the
////   client from the store's answer; `!title revoke` asks its `RevokeTitle` the same way.
//// - **A currency total is saved at once** by the store's `SetCurrency`, fenced by the
////   login's session epoch and the total the connection holds (a missing row is 0), so a
////   repeat of it or a set by another login changes nothing. The connection holds the
////   new total only from the answer: a set the store committed and the connection never
////   heard of is the database's, and the next login loads it.
//// - **The client's wallet is set by 0x919**, with 0xdd for the gain when the total is
////   higher (`opcode.0x919`, `opcode.0xdd.with_0x919`).
//// - **An account currency total is saved the same way** by the store's `SetAccountCurrency`,
////   fenced by the same epoch and the total the connection holds, and set on the client by
////   0x967 alone: the client raises its own gain event when the total rises
////   (`opcode.0x967`).
//// - **Lines read after an ask**: bytes, map messages and timers that arrive in
////   `Waiting` take no input until the answer, as in a buy, so a second line reads the
////   new total.
//// - **An item is a purchase of no cost**: `GiveItem` asks the store the buy of a vendor
////   asks (genesis_prime/character/vendor/vendor_purchase `given`), the connection waits in
////   `Waiting`, and the answer is a purchase's with the Cheat reason and a system line in
////   place of the vendor's 0x106. A store that gives no answer ends the connection with
////   reason 8 and saves the place; the statement may have committed, so the next login
////   holds the items though the connection never did.
//// - **A quest is done in the log only**: the entry becomes Completed at now and
////   the client takes state 3 for a quest it holds no entry of
////   (`opcode.0x35c.complete_unheld`), with none of the quest's own rewards. A
////   quest whose Completed entry is of the current period (`quest_log.finished`) is
////   answered with a line; a periodic quest completed in an earlier period is
////   completed again.
//// - **A quest's completion has a turn-in's follow-ups**: the deadline timer is
////   moved from the log before to the log after, and the objectives are settled, so
////   a quest waiting on this one finishes and a finished quest no creature receives
////   is completed by the server through its own store ask
////   (genesis_prime/character/quest/quest_turn_in `completing`). The command's own
////   line comes after those frames.
//// - **A `!go` in the player's world is the client's own in-world placement**: 0x83c,
////   0x639, 0x638 and 0x636 (`opcode.0x83c`), since an in-world 0xAD names a full world
////   change (`opcode.0xad.same_world`). The place carries the commanded zone until the
////   client's next zone report replaces it, which drives the zone chat group and the
////   objectives (`movement.take`). The place is saved by the next save, as a move is.
//// - **A `!go` into another map is the leave and join of the Holocrypt's move**
////   (`world.leaving_to`; the map is decided by `residence_map.go_outcome`, the character's join
////   by `residence_map.map_of`): the player keeps its items, credits, quests, level, experience and
////   saved health, and the place is saved by the next stay's timer, so a connection that ends
////   while it leaves or joins makes no final save. The line comes after the join.
//// - **A `!go` refuses while the player is dead**, as the departures' move does.

import genesis_prime/character/chat/chat
import genesis_prime/character/chat/dev_command
import genesis_prime/character/experience.{
  type Progress, Already, Lowering, Progress,
}
import genesis_prime/character/message as character_message
import genesis_prime/character/residence/residence_map
import genesis_prime/connection/character as connection_character
import genesis_prime/connection/chat as connection_chat
import genesis_prime/connection/state.{
  type Session, InWorld, NotPlaying, Waiting,
} as connection_state
import genesis_prime/connection/unit_handle
import genesis_prime/connection/world as connection_world
import genesis_prime/data/table/id.{type Item2Id, CurrencyTypeId}
import genesis_prime/data/world/start_place
import genesis_prime/platform/client_connection
import genesis_prime/platform/socket/exchange.{Asking, Continue, Done} as _
import genesis_prime/platform/step/step.{
  type ConnectionEffect, type Effect, type Now,
}
import genesis_prime/platform/store/store
import genesis_prime/shared/unit/unit_facts.{type Facts}
import genesis_prime/unit/exchange.{type Request}
import genesis_prime/unit/message as unit_message
import gleam/float
import gleam/int
import gleam/list
import gleam/option.{type Option, None, Some}
import gleam/string

/// What the chat messages do, decided by the character (genesis_prime/character/chat/chat_step),
/// with a command line it hands back carried out here.
pub fn chat_message(
  session session: Session,
  now now: Now,
  asked asked: chat.Asked,
) -> exchange.Handled(Session) {
  case connection_character.chatted(session:, now:, asked:) {
    connection_chat.Taken(handled:) -> handled
    connection_chat.Command(session:, written:, command:) ->
      run(session:, now:, written:, command:)
    connection_chat.Went(..) ->
      panic as "a chat line is taken by the character, which has no facts to send the player anywhere with"
    connection_chat.Rejoin(..) ->
      panic as "a chat line is taken by the character, which joins no map for it"
  }
}

/// Carries out a command, after the effects `written` that come before it (the
/// 0x1c2 that answers its line).
pub fn run(
  session session: Session,
  now now: Now,
  written written: List(Effect(ConnectionEffect(Request))),
  command command: dev_command.Command,
) -> exchange.Handled(Session) {
  case command {
    dev_command.Summon(..) ->
      panic as "the character asks the map for a `!summon` itself and hands none back"
    dev_command.RaiseToLevel(level:) ->
      raised(
        session:,
        now:,
        written:,
        named: "!level " <> int.to_string(level),
        target: experience.ToLevel(level:),
      )
    dev_command.RaiseToExperience(experience: total) ->
      raised(
        session:,
        now:,
        written:,
        named: "!xp " <> int.to_string(total),
        target: experience.ToExperience(experience: total),
      )
    dev_command.SetCurrency(
      currency_type_id: CurrencyTypeId(type_number),
      amount:,
    ) -> granting(session:, now:, written:, type_number:, amount:)
    dev_command.SetAccountCurrency(account_currency_type_id:, total:) ->
      in_world(
        session:,
        now:,
        written:,
        message: character_message.AccountCurrencySet(
          account_currency_type_id: account_currency_type_id.value,
          total:,
        ),
        command: "!currency account",
      )
    dev_command.AddAccountItem(account_item_id:) ->
      in_world(
        session:,
        now:,
        written:,
        message: character_message.AccountItemGiven(
          account_item_id: account_item_id.value,
        ),
        command: "!account-item",
      )
    dev_command.GiveItem(item2_id:, count:) ->
      given(session:, now:, written:, item2_id:, count:)
    dev_command.CompleteQuest(quest2_id:) ->
      completed(session:, now:, written:, quest_id: quest2_id.value)
    dev_command.Go(destination:) ->
      probed(session:, now:, written:, destination:)
    dev_command.Settle ->
      in_world(
        session:,
        now:,
        written:,
        message: character_message.Settle,
        command: "!settle",
      )
    dev_command.PathExperience(amount:) ->
      in_world(
        session:,
        now:,
        written:,
        message: character_message.PathExperienceAdd(amount:),
        command: "!pathxp",
      )
    dev_command.Title(id:) ->
      in_world(
        session:,
        now:,
        written:,
        message: character_message.TitleGranted(title_id: id),
        command: "!title",
      )
    dev_command.RevokeTitle(id:) ->
      in_world(
        session:,
        now:,
        written:,
        message: character_message.TitleRevoked(title_id: id),
        command: "!title revoke",
      )
  }
}

/// The character takes `message` of a development command, and the connection goes on as that
/// message's rule says. A status other than `InWorld` cannot have taken the line, so it is a bug
/// that ends the connection, naming `command`.
fn in_world(
  session session: Session,
  now now: Now,
  written written: List(Effect(ConnectionEffect(Request))),
  message message: character_message.Message,
  command command: String,
) -> exchange.Handled(Session) {
  case session.status {
    InWorld(..) ->
      connection_character.taken(session:, now:, message:)
      |> client_connection.prepended(effects: written)
    Waiting(..) | NotPlaying ->
      connection_state.end_for(
        session:,
        now:,
        text: command <> " was run while the player was not in the world",
      )
  }
}

/// A `!currency` line: the character logs it and asks the store to set the currency to
/// `amount` while the player holds what the character holds, and the connection waits in
/// `Waiting`. A status other than `InWorld` cannot have taken the line, so it is a bug that
/// ends the connection.
fn granting(
  session session: Session,
  now now: Now,
  written written: List(Effect(ConnectionEffect(Request))),
  type_number type_number: Int,
  amount amount: Int,
) -> exchange.Handled(Session) {
  in_world(
    session:,
    now:,
    written:,
    message: character_message.CurrencySet(
      currency_type_id: type_number,
      amount:,
    ),
    command: "!currency",
  )
}

/// The items of an `!item` line put in the bag: the character asks the store for them as a
/// purchase of no cost and the answer's frames and one system line follow
/// (genesis_prime/character/vendor/vendor_purchase), or one system line says the bag has no room. A status
/// other than `InWorld` cannot have taken the line, so it is a bug that ends the connection.
fn given(
  session session: Session,
  now now: Now,
  written written: List(Effect(ConnectionEffect(Request))),
  item2_id item2_id: Item2Id,
  count count: Int,
) -> exchange.Handled(Session) {
  in_world(
    session:,
    now:,
    written:,
    message: character_message.Fired(trigger: character_message.ItemGiven(
      item2_id:,
      count:,
      logged_as: "dev command !item "
        <> int.to_string(item2_id.value)
        <> " "
        <> int.to_string(count),
    )),
    command: "!item",
  )
}

/// A `!quest N done` line: the character completes the quest in its log (genesis_prime/character/
/// event_step `quest_done`), against the unit's facts. A status other than `InWorld` cannot
/// have taken the line, so it is a bug that ends the connection.
fn completed(
  session session: Session,
  now now: Now,
  written written: List(Effect(ConnectionEffect(Request))),
  quest_id quest_id: Int,
) -> exchange.Handled(Session) {
  in_world(
    session:,
    now:,
    written:,
    message: character_message.Fired(trigger: character_message.QuestFinished(
      quest_id:,
    )),
    command: "!quest " <> int.to_string(quest_id) <> " done",
  )
}

/// A `!go`: the unit is asked for its facts (`Probe`), and the command goes on when the character
/// has them (`went`). A status other than `InWorld` cannot have taken the line, so it is a bug
/// that ends the connection.
fn probed(
  session session: Session,
  now now: Now,
  written written: List(Effect(ConnectionEffect(Request))),
  destination destination: dev_command.Destination,
) -> exchange.Handled(Session) {
  in_world(
    session:,
    now:,
    written:,
    message: character_message.Fired(trigger: character_message.Went(
      destination:,
    )),
    command: "!go",
  )
}

/// A `!go` with the facts the unit read: the player placed at the destination when the map the
/// character would join there is the map it is in, taken to that map when it is another
/// (`crossed`: another world, or in the Skyplot the map of its residence), or one system line and
/// nothing changed when the player is dead, the tables lack what the place needs or the place is
/// in the Skyplot and the character holds no residence. A
/// status other than `InWorld` cannot have taken the line, so it is a bug that ends the
/// connection.
pub fn went(
  session session: Session,
  now now: Now,
  facts facts: Facts,
  written written: List(Effect(ConnectionEffect(Request))),
  destination destination: dev_command.Destination,
  residence residence: Option(store.HeldResidence),
) -> exchange.Handled(Session) {
  case session.status {
    InWorld(unit: entered, character:, ..) ->
      case facts.life.dead {
        True -> refused(session:, written:, text: dead_text)
        False ->
          case
            dev_command.place_of(
              destination:,
              facing: start_place.facing(facts.place),
              tables: session.settings.tables,
            )
          {
            Error(refusal) ->
              refused(session:, written:, text: dev_command.describe(refusal:))
            Ok(place) ->
              case
                residence_map.go_outcome(
                  tables: session.settings.tables,
                  current: entered.map,
                  place:,
                  residence:,
                  character_id: character.character_id,
                )
              {
                residence_map.Refused ->
                  refused(session:, written:, text: no_residence_text)
                residence_map.Stays -> placed(session:, now:, written:, place:)
                residence_map.Leaves ->
                  crossed(session:, now:, entered:, facts:, written:, place:)
              }
          }
      }
    Waiting(..) | NotPlaying ->
      connection_state.end_for(
        session:,
        now:,
        text: "!go was run while the player was not in the world",
      )
  }
}

const dead_text = "!go is refused while the player is dead"

/// The line for a `!go` into the Skyplot by a character that holds no residence: the client's
/// loading screen of World 1229 waits for a residence's messages, so there is no map to take
/// the player to (the design's choice, a System line as the other refusals are).
const no_residence_text =
  "!go into the Skyplot is refused: the character holds no residence"

/// Where a `!go` put the player, for its log and its system line.
fn described(place place: start_place.Place) -> String {
  "world "
  <> int.to_string(start_place.world_id(place))
  <> ", zone "
  <> int.to_string(start_place.world_zone_id(place))
  <> ", ("
  <> plain_decimal(value: start_place.x(place))
  <> ", "
  <> plain_decimal(value: start_place.y(place))
  <> ", "
  <> plain_decimal(value: start_place.z(place))
  <> ")"
}

/// A position as a plain decimal in the shortest digits that read back the same:
/// the exponent form of `float.to_string` (`-7.7e3`) is written out (`-7700.0`).
pub fn plain_decimal(value value: Float) -> String {
  case string.split(float.to_string(value), "e") {
    [mantissa, exponent] -> {
      let assert Ok(exponent) = int.parse(string.replace(exponent, "+", ""))
        as "float.to_string writes an integer exponent"
      let #(sign, mantissa) = case string.starts_with(mantissa, "-") {
        True -> #("-", string.drop_start(mantissa, 1))
        False -> #("", mantissa)
      }
      let #(whole, fraction) = case string.split(mantissa, ".") {
        [whole, fraction] -> #(whole, fraction)
        _ -> #(mantissa, "")
      }
      // The digits and where the point falls among them.
      let digits = whole <> fraction
      let point = string.length(whole) + exponent
      let #(before, after) = case point <= 0 {
        True -> #("0", string.repeat("0", -point) <> digits)
        False ->
          case point >= string.length(digits) {
            True -> #(
              digits <> string.repeat("0", point - string.length(digits)),
              "",
            )
            False -> #(
              string.slice(digits, 0, point),
              string.drop_start(digits, point),
            )
          }
      }
      sign <> before <> "." <> trimmed_fraction(fraction: after)
    }
    _ -> float.to_string(value)
  }
}

/// A fraction without its trailing zeros, one zero when nothing is left.
fn trimmed_fraction(fraction fraction: String) -> String {
  case string.ends_with(fraction, "0") {
    True -> trimmed_fraction(fraction: string.drop_end(fraction, 1))
    False ->
      case fraction {
        "" -> "0"
        _ -> fraction
      }
  }
}

/// The player taken to `place`, in another world: the info log, then the map is asked
/// to take the player out and, once it has, the map `residence_map.map_of` gives for `place` to take it
/// in with the saved health (`world.leaving_to`). The system line comes after the
/// entry burst and nothing is saved before it. A departures landing still kept is
/// cleared, so its timer finds nothing.
fn crossed(
  session session: Session,
  now now: Now,
  entered entered: unit_handle.Unit,
  facts facts: Facts,
  written written: List(Effect(ConnectionEffect(Request))),
  place place: start_place.Place,
) -> exchange.Handled(Session) {
  let logged =
    connection_state.log(
      session:,
      level: step.LogInfo,
      text: "dev command !go: left for " <> described(place:),
    )
  connection_world.leaving_to(
    session:,
    now:,
    entered:,
    place:,
    health: Some(facts.life.saved_health),
    told: Some("moved to " <> described(place:)),
    before: list.append(written, [logged]),
  )
}

/// The player placed at `place`, in their world: the unit stops the current cast as the client's
/// 0x83c stops it and writes the placement's frames, then, once the unit has answered the probe
/// that follows, one system line and the objectives settled at the new place (`Placed`).
fn placed(
  session session: Session,
  now now: Now,
  written written: List(Effect(ConnectionEffect(Request))),
  place place: start_place.Place,
) -> exchange.Handled(Session) {
  let logged =
    connection_state.log(
      session:,
      level: step.LogInfo,
      text: "dev command !go: placed at " <> described(place:),
    )
  let moved = case connection_state.entered_of(session.status) {
    Some(unit) -> [
      unit_handle.tells(
        unit:,
        told: unit_message.FromCharacterTold(message: unit_message.Place(
          from: unit.character,
          place:,
        )),
        now:,
      ),
    ]
    None -> []
  }
  let before = list.flatten([written, [logged], moved])
  case connection_state.entered_of(session.status) {
    None -> Continue(session, before)
    Some(_) ->
      connection_character.taken(
        session:,
        now:,
        message: character_message.Fired(trigger: character_message.Placed(
          text: "moved to " <> described(place:),
        )),
      )
      |> client_connection.prepended(effects: before)
  }
}

/// One system line after the effects `written`, and nothing else changed.
fn refused(
  session session: Session,
  written written: List(Effect(ConnectionEffect(Request))),
  text text: String,
) -> exchange.Handled(Session) {
  Continue(session, list.append(written, [line(session:, text:)]))
}

/// A raise of the held level or experience to the target: the gain's frames and
/// one system line with the level and experience reached, or one system line and
/// nothing changed when the target is the held value or below it.
fn raised(
  session session: Session,
  now now: Now,
  written written: List(Effect(ConnectionEffect(Request))),
  named named: String,
  target target: experience.Target,
) -> exchange.Handled(Session) {
  case connection_state.character_of(session.status) {
    None ->
      connection_state.end_for(
        session:,
        now:,
        text: named <> " was run while the player was not in the world",
      )
    Some(character) -> {
      let held =
        Progress(
          experience: character.experience,
          level: character.loaded.level,
          rest_experience: character.rest_experience,
        )
      case
        experience.raised(
          progress: held,
          target:,
          tables: session.settings.tables,
        )
      {
        Error(Already) ->
          Continue(
            session,
            list.append(written, [
              line(
                session:,
                text: "already at level "
                  <> int.to_string(held.level)
                  <> ", experience "
                  <> int.to_string(held.experience),
              ),
            ]),
          )
        Error(Lowering) ->
          Continue(
            session,
            list.append(written, [
              line(session:, text: lowering_text(named:, held:, target:)),
            ]),
          )
        Ok(credited) ->
          gained(session:, now:, written:, named:, held:, credited:)
      }
    }
  }
}

/// The gain carried out, between the log of the command and its system line.
fn gained(
  session session: Session,
  now now: Now,
  written written: List(Effect(ConnectionEffect(Request))),
  named named: String,
  held held: Progress,
  credited credited: experience.Credited,
) -> exchange.Handled(Session) {
  let reached = credited.progress
  let logged =
    connection_state.log(
      session:,
      level: step.LogInfo,
      text: "dev command "
        <> named
        <> ": level "
        <> int.to_string(held.level)
        <> ", experience "
        <> int.to_string(held.experience)
        <> " to level "
        <> int.to_string(reached.level)
        <> ", experience "
        <> int.to_string(reached.experience),
    )
  case
    connection_character.taken(
      session:,
      now:,
      message: character_message.Credited(credited:),
    )
  {
    Continue(session, told) ->
      Continue(
        session,
        list.flatten([
          written,
          [logged],
          told,
          [
            line(
              session:,
              text: "level "
                <> int.to_string(reached.level)
                <> ", experience "
                <> int.to_string(reached.experience),
            ),
          ],
        ]),
      )
    Done(session, effects) -> Done(session, list.append(written, effects))
    Asking(..) as asking -> asking
  }
}

/// The text that says a target is below what the player holds, and why it is
/// refused.
fn lowering_text(
  named named: String,
  held held: Progress,
  target target: experience.Target,
) -> String {
  let #(held_text, asked_text) = case target {
    experience.ToLevel(level:) -> #(
      "level " <> int.to_string(held.level),
      "level " <> int.to_string(level),
    )
    experience.ToExperience(experience:) -> #(
      "experience " <> int.to_string(held.experience),
      "experience " <> int.to_string(experience),
    )
  }
  named
  <> " would lower "
  <> held_text
  <> "; the client takes experience only upward: use a character at or below "
  <> asked_text
}

/// A system line, written to the player's client.
fn line(
  session session: Session,
  text text: String,
) -> Effect(ConnectionEffect(Request)) {
  connection_state.to_client(session, chat.system_line_frame(text:))
}
