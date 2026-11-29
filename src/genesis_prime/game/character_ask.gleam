//// The character's asks and how each ends (the Design of #1483, 4.8 and 4.9): one table, kind
//// by outcome. A pure rule, read by genesis_prime/game/character_rule at an `Answered` and by
//// the host, which waits for the answer.
////
//// ```
//// kind ───────────────── outcome ──────────────────────────────────────────▶ next
//// TurningIn   an answer of the turn-in ─▶ Read   (quest_turn_in.answered: saved, or not saved)
////             unavailable, not running, ended, no answer in time
////                                     ─▶ Lost    reason 8, the pending work discarded,
////                                                nothing saved (the store may be committing)
//// SavingPlace an answer of the save    ─▶ Read   (movement.saved: the lines)
////             unavailable, not running, ended, no answer in time
////                                     ─▶ WarnsAndGoesOn   a warning, then `then` goes on
//// MovingItem, Buying, Selling, Granting, Spending
////             an answer of the items  ─▶ Read   (the kind's rule: saved, not saved, refused)
////             unavailable, not running, ended, no answer in time
////                                     ─▶ Lost    reason 8; the connection's end saves the place
////                                                (a spend: the charge stays, no copy is sent)
//// either      the server began stopping ─▶ Stopped
////             an answer none it asked   ─▶ NotAsked
//// ```
////
//// - **The settle deadline is read from this table** at part 11a: each kind's longest wait.

import genesis_prime/game/dev_command
import genesis_prime/game/inventory
import genesis_prime/game/item_charge
import genesis_prime/game/quest_turn_in.{type TurnIn}
import genesis_prime/game/shown
import genesis_prime/game/vendor_purchase
import genesis_prime/game/vendor_sale
import genesis_prime/message/disconnect_reason.{type DisconnectReason}
import genesis_prime/step.{type LogLevel, LogWarning}
import genesis_prime/store.{type HeldItem}
import gleam/int
import gleam/option.{type Option, None, Some}

/// What a save of the player's place is for, so its answer knows what comes next.
pub type AfterSave {
  /// The save the timer asked for: the player goes on playing.
  Playing
  /// The connection ends once the save is answered, whatever the answer: `notice` is written
  /// first when there is one, then the connection stops.
  Leaving(notice: Option(DisconnectReason))
  /// The player camps: once the save is answered, whatever the answer, the map's run is asked
  /// to take the player out.
  Camped
}

/// An ask the character has out. It is held in the state while it is out, and the next message
/// of the character is its answer.
pub type Kind {
  /// A turn-in the store is asked to save, made against `facts` (the place and life the ask
  /// carries, and what its answer counts), for the client's intent `seq` when a 0x035D asked it
  /// and for none when the server completes the quest.
  TurningIn(turn_in: TurnIn, facts: shown.Facts, seq: Option(Int))
  /// The place saved, with a report the unit gave, and what follows the answer.
  SavingPlace(then: AfterSave)
  /// A change of the held items the store is asked to save (`moving`: a move, merge, split or
  /// delete), made against `facts`, for the client's intent `seq`, or for none when the item ran
  /// out.
  MovingItem(moving: inventory.Moving, facts: shown.Facts, seq: Option(Int))
  /// A buy or buy back the store is asked to save, for the client's intent `seq`, or for none
  /// when a development command gives the items.
  Buying(
    purchase: vendor_purchase.Purchase,
    facts: shown.Facts,
    seq: Option(Int),
  )
  /// A sale the store is asked to save, for the client's intent `seq`.
  Selling(sale: vendor_sale.Sale, facts: shown.Facts, seq: Int)
  /// The currency total a development command sets, which the store is asked to save.
  Granting(grant: dev_command.Grant)
  /// The spend of `item`, as the character holds it, which the unit predicted as `ref` and the
  /// store is asked to save (`spend`: the lowered count or charges, or the item removed), made
  /// against `facts`. Its answer, whatever it is, is an items copy that names `ref` answered; a
  /// failure to answer ends the connection and sends none.
  Spending(
    ref: Int,
    item: HeldItem,
    spend: item_charge.Spend,
    facts: shown.Facts,
  )
}

/// How an ask ended, as the shell tells the character.
pub type Outcome {
  /// The store answered.
  Answered(answer: store.Answer)
  /// A process the ask did not ask answered.
  Misdirected
  /// The asked process was not running.
  NotRunning
  /// The asked process ended before it answered.
  EndedBeforeAnswer
  /// No answer came before the deadline: it is not known whether the asked process acted.
  NoAnswerInTime
  /// The server began stopping, so the shell stopped waiting.
  StoppedWaiting
}

/// What an ended ask does next.
pub type Next {
  /// The answer is the ask's own: the rule of the kind reads it.
  Read(answer: store.Answer)
  /// There is no answer to read and the player goes on, with this line first; what follows the
  /// ask (`AfterSave`) is as if it had answered.
  WarnsAndGoesOn(level: LogLevel, text: String)
  /// The connection ends with reason 8 and the ask's pending work is discarded. The end saves
  /// the player's place, unless the ask's own request did (a turn-in's: a later save would carry
  /// the log from before it, and the store may be committing it).
  Lost(text: String)
  /// The server began stopping: the connection stops waiting.
  Stopped
  /// The answer is none this ask asked: reason 8, a server's bug.
  NotAsked(text: String)
}

/// What follows the place save `kind` is: `Some` for the save, `None` for every other kind
/// of ask. The one place a kind is told a save from the rest.
pub fn saved_then(kind kind: Kind) -> Option(AfterSave) {
  case kind {
    SavingPlace(then:) -> Some(then)
    TurningIn(..)
    | MovingItem(..)
    | Buying(..)
    | Selling(..)
    | Granting(..)
    | Spending(..) -> None
  }
}

/// What the ask `kind` does at `outcome`.
pub fn next(kind kind: Kind, outcome outcome: Outcome) -> Next {
  case outcome {
    StoppedWaiting -> Stopped
    Answered(answer:) ->
      case answer {
        store.Unavailable ->
          without_answer(kind:, why: "the store is unavailable")
        store.ForItems(..) ->
          case saved_then(kind:) {
            Some(_) -> not_asked(kind:)
            None -> Read(answer:)
          }
        store.ForMove(..) ->
          case saved_then(kind:) {
            Some(_) -> Read(answer:)
            None -> not_asked(kind:)
          }
        store.ForLogin(..) | store.ForSelect(..) | store.ForWorld(..) ->
          not_asked(kind:)
      }
    Misdirected -> not_asked(kind:)
    NotRunning -> without_answer(kind:, why: "the store was not running")
    EndedBeforeAnswer ->
      without_answer(kind:, why: "the store ended before it answered")
    NoAnswerInTime ->
      without_answer(kind:, why: "the store gave no answer in time")
  }
}

/// What the ask is called in a line: the turn-in of its quest, the save, or the change that was
/// not saved.
pub fn what(kind kind: Kind) -> String {
  case kind {
    TurningIn(turn_in:, ..) -> quest_turn_in.not_turned_in(turn_in:)
    SavingPlace(..) -> "the save of the player's place"
    MovingItem(moving:, ..) -> inventory.not_done(moving.change)
    Buying(purchase:, ..) -> vendor_purchase.not_bought(purchase:)
    Selling(sale:, ..) -> vendor_sale.not_sold(sale:)
    Granting(grant:) ->
      "dev command !currency " <> int.to_string(grant.currency_type_id)
    Spending(item:, ..) ->
      "the spend of a charge of the item " <> int.to_string(item.item_guid)
  }
}

/// An ask that ended with no answer: a save goes on with a warning; any other is lost, with the
/// player's place saved by the connection's end unless the ask's own request saved it (a
/// turn-in's), for the store may be committing it.
fn without_answer(kind kind: Kind, why why: String) -> Next {
  case saved_then(kind:) {
    Some(_) ->
      WarnsAndGoesOn(
        level: LogWarning,
        text: "the place was not saved: " <> why,
      )
    None -> Lost(text: what(kind:) <> ": " <> why)
  }
}

/// An answer none this kind of ask asked for.
fn not_asked(kind kind: Kind) -> Next {
  case kind {
    SavingPlace(..) ->
      NotAsked(
        text: "the answer is none a save of the player's place asked for",
      )
    TurningIn(..) ->
      NotAsked(text: what(kind:) <> ": the answer is none a turn-in asked for")
    MovingItem(..) -> asked_for(kind:, asked: "an item change")
    Buying(..) -> asked_for(kind:, asked: "a buy")
    Selling(..) -> asked_for(kind:, asked: "a sale")
    Granting(..) -> asked_for(kind:, asked: "a currency set")
    Spending(..) -> asked_for(kind:, asked: "a spend")
  }
}

fn asked_for(kind kind: Kind, asked asked: String) -> Next {
  NotAsked(
    text: what(kind:) <> ": the answer is none " <> asked <> " asked for",
  )
}
