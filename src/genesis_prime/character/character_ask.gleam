//// The character's asks and how each ends (the Design of #1483, 4.8 and 4.9): one table, kind
//// by outcome. A pure rule, read by genesis_prime/character/character_rule at an `Answered` and by
//// the host, which waits for the answer.
////
//// ```
//// kind ───────────────── outcome ──────────────────────────────────────────▶ next
//// TurningIn   an answer of the turn-in ─▶ ReadItems   (quest_turn_in.answered: saved, or not saved)
////             unavailable, not running, ended, no answer in time
////                                     ─▶ Lost    reason 8, the pending work discarded,
////                                                nothing saved (the store may be committing)
//// SavingPlace an answer of the save    ─▶ ReadMove   (saved: the lines)
////             unavailable, not running, ended, no answer in time
////                                     ─▶ WarnsAndGoesOn   a warning, then `then` goes on
//// MovingItem, Buying, Selling, Granting, Spending
////             an answer of the items  ─▶ ReadItems   (the kind's rule: saved, not saved, refused)
////             unavailable, not running, ended, no answer in time
////                                     ─▶ Lost    reason 8; the connection's end saves the place
////                                                (a spend: the store may have committed the spend and
////                                                its recipes together, so the next entry reads both;
////                                                no copy and no 0x085F is sent)
//// Learning    an answer of the schematics ─▶ ReadSchematics   (Added, AlreadyStored, NotHeld, SchematicRefused)
////             unavailable, not running, ended, no answer in time
////                                     ─▶ Lost    reason 8; the connection's end saves the place
////                                                (the write may have committed; no frame, the set stays)
//// Tradeskilling an answer of the tradeskills ─▶ ReadTradeskills   (TradeskillsSaved, TradeskillsAlreadyStored,
////                                                                 TradeskillsNotHeld, TradeskillsRefused)
////             unavailable, not running, ended, no answer in time
////                                     ─▶ Lost    reason 8; the connection's end saves the place
////                                                (the write may have committed; no frame, the book stays;
////                                                the next login loads what the table holds)
//// Binding     an answer of the bind     ─▶ ReadBind   (BindSaved, BindNotHeld, BindRefused)
////             unavailable, not running, ended, no answer in time
////                                     ─▶ Lost    reason 8; the connection's end saves the place
////                                                (the write may have committed; no frame, the id stays)
//// Informing   an answer of the info     ─▶ ReadInfo   (InfoFound, InfoNotFound)
////             unavailable, not running, ended, no answer in time
////                                     ─▶ Lost    reason 8; the connection's end saves the place
////                                                (nothing was written; no 0x599 is sent)
//// Summoning   an answer of the map     ─▶ ReadMap   (Summoned, or NotSummoned with its reason)
////             not running, ended, no answer in time
////                                     ─▶ NotAnswered   one system line "not summoned", the player goes on
//// LeavingMap  Left, not running, ended ─▶ ReadMap(Left)   the unit's end is next (`character_rule`)
////             no answer in time       ─▶ Unanswered   reason 8 logged as a warning, nothing saved
////                                                (the map drops the player by its watch)
//// Loading     an answer of the store   ─▶ ReadWorld   (genesis_prime/character/world_entry)
//// Joining     an answer of the map     ─▶ ReadMap (genesis_prime/character/world_entry)
//// Loading, Joining
////             unavailable, not running, ended, no answer in time
////                                     ─▶ Unanswered   reason 8 logged as a warning, nothing saved
//// either      the server began stopping ─▶ Stopped
////             an answer none it asked   ─▶ NotAsked
//// ```
////
//// - **`end_saves`** says whether an end of the connection saves the place while a kind is out:
////   not for a kind whose own request holds the place (a turn-in, a save), the kinds that leave
////   the stay (`LeavingMap`) or hold no player yet (`Loading`, `Joining`). It replaces the
////   connection's status list `holds_a_player`.

import genesis_prime/character/chat/dev_command
import genesis_prime/character/item/inventory
import genesis_prime/character/quest/quest_turn_in.{type TurnIn}
import genesis_prime/character/tradeskill/tradeskill_book
import genesis_prime/character/vendor/vendor_purchase
import genesis_prime/character/vendor/vendor_sale
import genesis_prime/data/message/character_info_request.{
  type CharacterInfoRequest,
}
import genesis_prime/data/message/schematic_learned.{type SchematicLearned}
import genesis_prime/data/table/id.{type Creature2Id}
import genesis_prime/data/world/start_place.{type Place}
import genesis_prime/map/message as map_message
import genesis_prime/platform/step/step.{type LogLevel, LogWarning}
import genesis_prime/platform/store/store.{
  type HeldItem, type MoveAnswer, ActionSetRefused, ExperienceRefused,
  HealthRefused, NothingSaved, PlaceRefused, PlaceSaved, QuestLogRefused,
}
import genesis_prime/shared/item/item_charge
import genesis_prime/shared/player/after_save.{type AfterSave}
import genesis_prime/shared/unit/unit_facts
import gleam/int
import gleam/option.{type Option, None, Some}

/// What follows the map's answer to a leave (`LeavingMap`) and the end of the old unit that
/// follows it.
pub type AfterLeave {
  /// The camp: 0x0594 and a new character select (`link_message.ToSelect`).
  ToCharacterSelect
  /// The Holocrypt, a departures terminal or a `!go` into another world: the map of `place`'s
  /// world is asked to take the player there, with `health` as its saved health (`None` is a
  /// full one), and its entry burst follows, then the system line `told` when there is one. The
  /// old unit writes no burst for it.
  JoinAt(place: Place, health: Option(Int), told: Option(String))
}

/// An ask the character has out. It is held in the state while it is out, and the next message
/// of the character is its answer.
pub type Kind {
  /// A turn-in the store is asked to save, made against `facts` (the place and life the ask
  /// carries, and what its answer counts), for the client's intent `seq` when a 0x035D asked it
  /// and for none when the server completes the quest.
  TurningIn(turn_in: TurnIn, facts: unit_facts.Facts, seq: Option(Int))
  /// The place saved, with a report the unit gave, and what follows the answer.
  SavingPlace(then: AfterSave)
  /// A change of the held items the store is asked to save (`moving`: a move, merge, split or
  /// delete), made against `facts`, for the client's intent `seq`, or for none when the item ran
  /// out.
  MovingItem(
    moving: inventory.Moving,
    facts: unit_facts.Facts,
    seq: Option(Int),
  )
  /// A buy or buy back the store is asked to save, for the client's intent `seq`, or for none
  /// when a development command gives the items.
  Buying(
    purchase: vendor_purchase.Purchase,
    facts: unit_facts.Facts,
    seq: Option(Int),
  )
  /// A sale the store is asked to save, for the client's intent `seq`.
  Selling(sale: vendor_sale.Sale, facts: unit_facts.Facts, seq: Int)
  /// The currency total a development command sets, which the store is asked to save.
  Granting(grant: dev_command.Grant)
  /// The spend of `item`, as the character holds it, which the unit predicted as `ref` and the
  /// store is asked to save (`spend`: the lowered count or charges, or the item removed), made
  /// against `facts`, together with the recipes `teaches` its spell teaches, which the same
  /// store request saves. Its answer, whatever it is, is an items copy that names `ref`
  /// answered; a failure to answer ends the connection and sends none.
  Spending(
    ref: Int,
    item: HeldItem,
    spend: item_charge.Spend,
    facts: unit_facts.Facts,
    teaches: List(Int),
  )
  /// The learn of one crafting recipe the store is asked to save (`schematic_book.learn` made
  /// `message`): the frame and the set change wait for the store's answer.
  Learning(message: SchematicLearned)
  /// The entries `changes` of the character's tradeskill book the store is asked to save (a learn
  /// or a swap: `tradeskill_book.learn` made them), for the client's intent `seq`: the book change
  /// and the frames of 0x0860 wait for the store's answer, and so does the intent, so a second
  /// learn is judged against the book this answer leaves.
  Tradeskilling(changes: List(store.HeldTradeskill), seq: Int)
  /// The bind of the BindPoint id `bind_point_id` the store is asked to save (the unit's cast
  /// bound at a Transmat Terminal): the id and the client's message 0x16D wait for the store's
  /// answer.
  Binding(bind_point_id: Int)
  /// The player's map is asked to start the creature of a `!summon` (`map_message.Summon`):
  /// the player stays in the world, and the answer is told as one system line.
  Summoning(creature2_id: Creature2Id, level: Option(Int))
  /// The player's map is asked to take the player out (`map_message.Leave`), after the unit's
  /// leave (`unit_message.Leave`): `then` goes on once the map says `Left` and the old unit
  /// has ended. The camp's place is saved before the ask; a map change saves nothing.
  LeavingMap(then: AfterLeave)
  /// The store is asked for the character a play loads or fills (`world_entry` `LoadCharacter`,
  /// `FillCharges`). The entry's own state is the host's (`Waiting`'s `Joining` case).
  Loading
  /// The map is asked to take the character in (`map_message.Join`): a play's, or a map
  /// change's after the old unit's end. The entry's own state is the host's.
  Joining
  /// The store is asked for the row of the character the client's 0x597 `asked` names, which
  /// the 0x599 answers: the player stays in the world and nothing is written.
  Informing(asked: CharacterInfoRequest)
}

/// How an ask ended, as the shell tells the character.
pub type Outcome {
  /// The store answered.
  Answered(answer: store.Answer)
  /// The map answered.
  Mapped(answer: map_message.Outgoing)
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
  /// The store's answer of the items, the ask's own: the rule of the kind reads it.
  ReadItems(answer: store.ItemsAnswer)
  /// The store's answer of a save of the player's place, the ask's own.
  ReadMove(answer: store.MoveAnswer)
  /// The store's answer of a learned recipe, the ask's own.
  ReadSchematics(answer: store.SchematicsAnswer)
  /// The store's answer of saved tradeskill entries, the ask's own.
  ReadTradeskills(answer: store.TradeskillsAnswer)
  /// The store's answer of a saved bind point, the ask's own.
  ReadBind(answer: store.BindAnswer)
  /// The store's answer of a character's row, the ask's own.
  ReadInfo(answer: store.InfoAnswer)
  /// The store's answer of the character's load, which world entry reads.
  ReadWorld(answer: store.WorldAnswer)
  /// The map's answer, which the rule of the kind reads (`Summoning`, `LeavingMap`, `Joining`).
  ReadMap(answer: map_message.Outgoing)
  /// No map holds the player (the map was not running, or ended before it answered): the leave
  /// is done, as if the map had said `Left`.
  NoMapHolds
  /// A summon the map did not answer: one system line says why, and the player goes on.
  NotAnswered(text: String)
  /// There is no answer to read and the player goes on, with this line first; what follows the
  /// ask (`AfterSave`) is as if it had answered.
  WarnsAndGoesOn(level: LogLevel, text: String)
  /// The connection ends with reason 8 and the ask's pending work is discarded. The end saves
  /// the player's place, unless the ask's own request did (a turn-in's: a later save would carry
  /// the log from before it, and the store may be committing it).
  Lost(text: String)
  /// A process the connection waits for did not answer (a leave, a load, a join): the connection
  /// ends with reason 8, logged as a warning, since a process that is slow or gone is not by
  /// itself a bug of the server. Nothing is saved: nothing is held, or the place was.
  Unanswered(text: String)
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
    | Spending(..)
    | Learning(..)
    | Tradeskilling(..)
    | Binding(..)
    | Summoning(..)
    | LeavingMap(..)
    | Loading
    | Joining
    | Informing(..) -> None
  }
}

/// Whether an end of the connection while `kind` is out saves the player's place: the kinds
/// whose own request holds the place (a turn-in, a save), that leave the stay or that hold no
/// player yet do not, since the last save stands; every other kind is a player in the world.
pub fn end_saves(kind kind: Kind) -> Bool {
  case kind {
    TurningIn(..) | SavingPlace(..) | LeavingMap(..) | Loading | Joining ->
      False
    MovingItem(..)
    | Buying(..)
    | Selling(..)
    | Granting(..)
    | Spending(..)
    | Learning(..)
    | Tradeskilling(..)
    | Binding(..)
    | Informing(..)
    | Summoning(..) -> True
  }
}

/// What the ask `kind` does at `outcome`.
pub fn next(kind kind: Kind, outcome outcome: Outcome) -> Next {
  case kind {
    Summoning(..) -> next_of_the_map_or_entry(kind:, ask: Summon, outcome:)
    LeavingMap(..) -> next_of_the_map_or_entry(kind:, ask: Leave, outcome:)
    Loading -> next_of_the_map_or_entry(kind:, ask: Load, outcome:)
    Joining -> next_of_the_map_or_entry(kind:, ask: Join, outcome:)
    TurningIn(..)
    | SavingPlace(..)
    | MovingItem(..)
    | Buying(..)
    | Selling(..)
    | Granting(..)
    | Spending(..)
    | Learning(..)
    | Tradeskilling(..)
    | Binding(..)
    | Informing(..) -> next_of_the_store(kind:, outcome:)
  }
}

/// The four asks of the map and of world entry, the only kinds `next_of_the_map_or_entry` takes.
type MapOrEntry {
  Summon
  Leave
  Load
  Join
}

fn next_of_the_store(kind kind: Kind, outcome outcome: Outcome) -> Next {
  case outcome {
    StoppedWaiting -> Stopped
    Mapped(..) -> not_asked(kind:)
    Answered(answer:) ->
      case answer {
        store.Unavailable ->
          without_answer(kind:, why: "the store is unavailable")
        store.ForItems(answer:) ->
          case saved_then(kind:), kind {
            Some(_), _
            | None, Learning(..)
            | None, Tradeskilling(..)
            | None, Binding(..)
            | None, Informing(..)
            -> not_asked(kind:)
            None, _ -> ReadItems(answer:)
          }
        store.ForSchematics(answer:) ->
          case kind {
            Learning(..) -> ReadSchematics(answer:)
            TurningIn(..)
            | SavingPlace(..)
            | MovingItem(..)
            | Buying(..)
            | Selling(..)
            | Granting(..)
            | Spending(..)
            | Tradeskilling(..)
            | Binding(..)
            | Informing(..)
            | Summoning(..)
            | LeavingMap(..)
            | Loading
            | Joining -> not_asked(kind:)
          }
        store.ForTradeskills(answer:) ->
          case kind {
            Tradeskilling(..) -> ReadTradeskills(answer:)
            TurningIn(..)
            | SavingPlace(..)
            | MovingItem(..)
            | Buying(..)
            | Selling(..)
            | Granting(..)
            | Spending(..)
            | Learning(..)
            | Binding(..)
            | Informing(..)
            | Summoning(..)
            | LeavingMap(..)
            | Loading
            | Joining -> not_asked(kind:)
          }
        store.ForAchievements(..) -> not_asked(kind:)
        store.ForBind(answer:) ->
          case kind {
            Binding(..) -> ReadBind(answer:)
            TurningIn(..)
            | SavingPlace(..)
            | MovingItem(..)
            | Buying(..)
            | Selling(..)
            | Granting(..)
            | Spending(..)
            | Learning(..)
            | Tradeskilling(..)
            | Informing(..)
            | Summoning(..)
            | LeavingMap(..)
            | Loading
            | Joining -> not_asked(kind:)
          }
        store.ForInfo(answer:) ->
          case kind {
            Informing(..) -> ReadInfo(answer:)
            TurningIn(..)
            | SavingPlace(..)
            | MovingItem(..)
            | Buying(..)
            | Selling(..)
            | Granting(..)
            | Spending(..)
            | Learning(..)
            | Tradeskilling(..)
            | Binding(..)
            | Summoning(..)
            | LeavingMap(..)
            | Loading
            | Joining -> not_asked(kind:)
          }
        store.ForMove(answer:) ->
          case saved_then(kind:) {
            Some(_) -> ReadMove(answer:)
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

/// What the asks of the map and of world entry do at `outcome`, as `summon_answered`,
/// `leave_answered` and `entry_answered` did: a map that is not running or ended before it
/// answered leaves a summon "not summoned" and a leave done, any other ask ends the connection,
/// and an answer none the ask asked for is the server's bug.
fn next_of_the_map_or_entry(
  kind kind: Kind,
  ask ask: MapOrEntry,
  outcome outcome: Outcome,
) -> Next {
  let who = case ask {
    Load -> "the store"
    Summon | Leave | Join -> "the map"
  }
  let absent = fn(why) {
    let text = who <> " " <> why
    case ask {
      Summon -> NotAnswered(text:)
      Load | Join | Leave -> Unanswered(text:)
    }
  }
  case outcome {
    StoppedWaiting -> Stopped
    NotRunning ->
      case ask {
        Leave -> NoMapHolds
        Summon | Load | Join -> absent("was not running")
      }
    EndedBeforeAnswer ->
      case ask {
        Leave -> NoMapHolds
        Summon | Load | Join -> absent("ended before it answered")
      }
    NoAnswerInTime -> absent("gave no answer in time")
    Misdirected -> not_asked(kind:)
    Answered(answer:) ->
      case ask, answer {
        Load, store.ForWorld(answer:) -> ReadWorld(answer:)
        Load, store.Unavailable | Join, store.Unavailable ->
          Unanswered(text: "the store is unavailable")
        Summon, _ | Leave, _ | Load, _ | Join, _ -> not_asked(kind:)
      }
    Mapped(answer:) ->
      case ask, answer {
        Summon, map_message.Summoned(..)
        | Summon, map_message.NotSummoned(..)
        | Leave, map_message.Left
        | Join, map_message.Joined(..)
        | Join, map_message.NotJoined(..)
        -> ReadMap(answer:)
        Summon, _ | Leave, _ | Load, _ | Join, _ -> not_asked(kind:)
      }
  }
}

/// What the ask is called in a line: the turn-in of its quest, the save, or the change that was
/// not saved.
fn what(kind kind: Kind) -> String {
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
    Learning(message:) ->
      "the learn of the recipe "
      <> int.to_string(message.tradeskill_schematic2_id)
    Tradeskilling(changes:, ..) -> tradeskill_book.save_named(changes:)
    Binding(bind_point_id:) ->
      "the bind at the bind point " <> int.to_string(bind_point_id)
    Summoning(creature2_id:, ..) ->
      "dev command !summon " <> int.to_string(creature2_id.value)
    LeavingMap(..) -> "the map's leave"
    Loading -> "the load of the character"
    Joining -> "the map's join"
    Informing(..) -> "the character info lookup"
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
    Learning(..) -> asked_for(kind:, asked: "a learn")
    Tradeskilling(..) -> asked_for(kind:, asked: "a tradeskill save")
    Binding(..) -> asked_for(kind:, asked: "a bind")
    Informing(..) -> asked_for(kind:, asked: "a character info lookup")
    Summoning(..) -> NotAsked(text: "the answer is none a summon asked for")
    LeavingMap(..) ->
      NotAsked(text: "the answer is none the leave of the map asked for")
    Loading | Joining ->
      NotAsked(text: "the answer is none world entry asked for")
  }
}

fn asked_for(kind kind: Kind, asked asked: String) -> Next {
  NotAsked(
    text: what(kind:) <> ": the answer is none " <> asked <> " asked for",
  )
}

/// What the store's answer to a save says, for the game connection's rule to
/// write as a log line.
pub type SaveLine {
  /// Log an error: a bug of the server's.
  Fault(text: String)
  /// Log at info.
  Note(text: String)
}

/// What the store's answer to the save says: nothing for a saved place, a note
/// for a save that changed nothing, and an error for a place, a quest row, an
/// action slot, a health or an experience the database refused.
pub fn saved(answer answer: MoveAnswer) -> List(SaveLine) {
  case answer {
    PlaceSaved -> []
    NothingSaved -> [
      Note(
        text: "a save changed nothing: a later login holds the character, a newer save of this login was stored first, or the account has no such character",
      ),
    ]
    PlaceRefused(constraint:) -> [
      Fault(
        text: "the database refused the place it was asked to save, by the constraint "
        <> constraint,
      ),
    ]
    QuestLogRefused(constraint:) -> [
      Fault(
        text: "the database refused a quest row of the log it was asked to save, by the constraint "
        <> constraint,
      ),
    ]
    ActionSetRefused(constraint:) -> [
      Fault(
        text: "the database refused a slot, a tier or an AMP of the action sets it was asked to save, by the constraint "
        <> constraint,
      ),
    ]
    HealthRefused -> [
      Fault(text: "the database refused the health it was asked to save"),
    ]
    ExperienceRefused -> [
      Fault(text: "the database refused the experience it was asked to save"),
    ]
  }
}
