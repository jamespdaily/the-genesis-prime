//// What a player's buy from the open vendor (genesis_prime/character/vendor/vendor_purchase) and sale
//// to it (genesis_prime/character/vendor/vendor_sale) share: the effects a rule asks the connection
//// for, the refusals that end the connection, the checks of the window and the player that
//// come before anything is looked up, and the answer to a store that did not save.
////
//// The two differ in the codes a dead player and a dead vendor get, in whether the window's
//// reach applies (a sale has a range of its own), and in the words of their log lines; a
//// `Trade` carries those.

import genesis_prime/character/interaction
import genesis_prime/character/vendor/vendor
import genesis_prime/data/table/id.{type Item2Id}
import genesis_prime/data/table/loader/store as table_store
import genesis_prime/platform/socket/frame.{type Frame}
import genesis_prime/platform/step/step.{type LogLevel, LogError, LogWarning}
import genesis_prime/shared/unit/interaction_player
import genesis_prime/shared/unit/unit_facts.{type Facts, type OwnLife}
import gleam/int
import gleam/option.{type Option, None, Some}
import gleam/result
import gleam/set.{type Set}

/// What the rule asks the connection to do.
pub type Effect {
  /// Write a frame to the player's client.
  Send(frame: Frame)
  /// Write a 0x106 with the client's code for why the request is refused.
  Refuse(code: Int)
  /// Write a log line.
  Log(level: LogLevel, text: String)
}

/// Why a request ends the connection with no answer: the client's own code never sends it,
/// or the server's own state is broken.
pub type Refusal {
  /// A held or stocked item, or a row its price reads, that the tables lack: the server's
  /// own state is broken, since the item rows require them.
  NoItemRow(item2_id: Item2Id)
}

/// A sentence that says what the client sent that is refused, for the log.
pub fn describe(refusal refusal: Refusal) -> String {
  let NoItemRow(item2_id:) = refusal
  "a held or stocked item has no row in the client's tables, or a row its price reads: Item2 "
  <> int.to_string(item2_id.value)
}

/// How a kind of trade words and codes the refusals of its window and player.
pub type Trade {
  Trade(
    /// The word its log keys start with.
    key: String,
    /// What the player does, for the log: "buys from" or "sells to".
    verb: String,
    /// What the client would refuse, for the log: "the interaction" or "the sale".
    refused: String,
    /// The client's code for a player who is dead.
    dead_player_code: Int,
    /// The client's code for a vendor who is dead.
    dead_vendor_code: Int,
    /// Whether the window's reach applies, or the trade has a range of its own.
    reach: interaction.ReachCheck,
    /// Whether the client's senders of this request test the control states (60, 61).
    control: ControlCheck,
  )
}

/// Whether a request is refused while the player or the vendor holds a crowd control state
/// that takes its actions away.
pub type ControlCheck {
  /// A sale (`0x1403d3a60`). On a buy and a buy back the client tests the player's states;
  /// the vendor's 61 there is the server's guess.
  CheckControl
  /// The client's repair senders test no control state (`0x14050cf00`, `0x1403c2a20`).
  SkipControl
}

/// The effects of a request the rule refused before it looked at what it asks for, with the
/// log keys met so far.
pub type Declined {
  Declined(effects: List(Effect), logged: Set(String))
}

/// The client's code for a request with no vendor window open (Vendor_NotAVendor).
const not_a_vendor = 16

/// The vendor's window the request is made in, once the player is alive and the vendor is
/// shown, stocked, alive and not Hostile (and within reach, when the trade checks it), or the
/// answer for the first check it breaks: the codes are the client's, and each reason is
/// logged once on the connection. A trade that checks the control states refuses 60 before
/// the dead player and 61 after the dead vendor, the client's order (`0x1403d3a60`).
pub fn opened(
  trade trade: Trade,
  label label: String,
  opened opened: Option(vendor.Opened),
  life life: OwnLife,
  player player: interaction_player.Player,
  facts facts: Facts,
  tables tables: table_store.Tables,
  vendors vendors: vendor.Vendors,
  logged logged: Set(String),
) -> Result(vendor.Opened, Declined) {
  case opened {
    None ->
      Error(refused_logged(
        trade:,
        reason: "no window",
        text: label
          <> " "
          <> trade.verb
          <> " a vendor with no vendor window open on the connection: the client sends it only in a vendor interaction, so the server answers "
          <> int.to_string(not_a_vendor),
        code: not_a_vendor,
        logged:,
      ))
    Some(window) -> {
      let controlled = fn(check: fn() -> Result(Nil, _)) {
        case trade.control {
          SkipControl -> Ok(Nil)
          CheckControl ->
            check()
            |> result.map_error(fn(refusal) {
              window_refused(trade:, label:, refusal:, logged:)
            })
        }
      }
      use _ <- result.try(
        controlled(fn() {
          interaction.player_has_actions(
            unit_id: window.unit_id,
            facts:,
            tables:,
          )
        }),
      )
      case
        refused_when_dead(
          key: trade.key <> " dead",
          text: label
            <> " "
            <> trade.verb
            <> " a vendor while the player is dead: the client sends nothing for a dead player, so the server answers "
            <> int.to_string(trade.dead_player_code),
          code: trade.dead_player_code,
          life:,
          logged:,
        )
      {
        Error(declined) -> Error(declined)
        Ok(Nil) ->
          case
            interaction.vendor_opened(
              unit_id: window.unit_id,
              player:,
              facts:,
              tables:,
              vendors:,
              reach: trade.reach,
            )
          {
            Error(refusal) ->
              Error(window_refused(trade:, label:, refusal:, logged:))
            Ok(stock) -> {
              use _ <- result.map(
                controlled(fn() {
                  interaction.vendor_has_actions(
                    unit_id: window.unit_id,
                    facts:,
                    tables:,
                  )
                }),
              )
              vendor.Opened(..window, vendor: stock)
            }
          }
      }
    }
  }
}

/// The answer for a window the vendor's unit fails: the window's own code, except that a dead
/// vendor has the trade's.
fn window_refused(
  trade trade: Trade,
  label label: String,
  refusal refusal: interaction.VendorRefusal,
  logged logged: Set(String),
) -> Declined {
  let code = case refusal.reason {
    interaction.VendorDead -> trade.dead_vendor_code
    interaction.PlayerUnderControl
    | interaction.VendorUnderControl
    | interaction.VendorNotShown
    | interaction.VendorNotACreature
    | interaction.VendorNoStock
    | interaction.VendorTooFar
    | interaction.VendorHostile -> refusal.code
  }
  refused_logged(
    trade:,
    reason: interaction.reason_key(reason: refusal.reason),
    text: label
      <> " "
      <> trade.verb
      <> " unit "
      <> int.to_string(refusal.unit_id)
      <> ", "
      <> refusal.why
      <> ": the client would refuse "
      <> trade.refused
      <> " with code "
      <> int.to_string(code)
      <> ", so the server answers that",
    code:,
    logged:,
  )
}

/// The refusal of a request a dead player makes, which the client never sends: `Ok` for a
/// living player, else the effects that answer with `code` and log `text` once for `key` on
/// the connection, with the log keys met so far. A buy, a sale and a quest's turn-in each ask
/// it before they look at what the request names.
pub fn refused_when_dead(
  key key: String,
  text text: String,
  code code: Int,
  life life: OwnLife,
  logged logged: Set(String),
) -> Result(Nil, Declined) {
  case life.dead {
    False -> Ok(Nil)
    True -> {
      let #(level, logged) = interaction.log_level(key:, logged:)
      Error(Declined(effects: [Log(level:, text:), Refuse(code:)], logged:))
    }
  }
}

/// A refusal by a code the client's own check gives for a request it never sends, or that
/// this server cannot yet make, with a line to log once for each reason on the connection.
pub fn refused_logged(
  trade trade: Trade,
  reason reason: String,
  text text: String,
  code code: Int,
  logged logged: Set(String),
) -> Declined {
  let #(level, logged) =
    interaction.log_level(key: trade.key <> " " <> reason, logged:)
  Declined(effects: [Log(level:, text:), Refuse(code:)], logged:)
}

/// The client's code for a change that was not saved (DbFailure).
const db_failure = 5

/// The log line for a store that answered ItemsNotSaved to the change of `what`: a later
/// login holds the character, or the credits or the items are not as the connection holds
/// them.
pub fn not_saved_log(what what: String) -> Effect {
  Log(
    level: LogWarning,
    text: what
      <> ": a later login holds the character, or the credits or the items are not as the connection holds them",
  )
}

/// The effects for a store that answered ItemsNotSaved to the change of `what`: its log
/// line and the 0x106 of DbFailure.
pub fn not_saved(what what: String) -> List(Effect) {
  [not_saved_log(what:), Refuse(code: db_failure)]
}

/// The log line for a store that refused the change of `what` by a constraint.
pub fn save_refused_log(
  what what: String,
  constraint constraint: String,
) -> Effect {
  Log(
    level: LogError,
    text: what
      <> ": the store refused the change by the constraint "
      <> constraint,
  )
}

/// The effects for a store that refused the change of `what` by a constraint: its log line
/// and the 0x106 of DbFailure.
pub fn save_refused(
  what what: String,
  constraint constraint: String,
) -> List(Effect) {
  [save_refused_log(what:, constraint:), Refuse(code: db_failure)]
}
