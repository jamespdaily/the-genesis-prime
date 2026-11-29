//// The player's changes of held items on the game connection
//// (genesis_prime/game/connection): the client's 0x182 (a move, swap or merge),
//// 0x17D (a split) and 0x149 (a delete), and the store's answer to the change it
//// asked for. The rule's decisions are genesis_prime/game/inventory's, which
//// holds the sequence and the failure table; this module carries them out.
////
//// ```
//// InWorld ─ 0x182, 0x17D or 0x149 ─▶ refused: the 0x56A written, the status stays
////                    accepted: ask the store (the change's request), MovingItem, frames held
//// MovingItem ─ the store's answer ─▶ InWorld with the items the answer leaves
////                                    and the change's replies or the 0x56A written
////             the store unavailable, not running, ended or past its deadline
////                                 ─▶ the connection ends with reason 8
//// ```
////
//// - **The held items at location 0 are the only source of the player's gear**
////   (genesis_prime/game/gear): after an answer the worn items are worked out again,
////   and when they give other gear the wearer and each viewer are told the new look
////   and the new properties after the move's own frames (`regeared`). The move's
////   frames, 0x569, 0x568 and 0x148, change no unit's model, so the 0x933 is always
////   ours to send (`opcode.0x569.model_unchanged`, `opcode.0x148.model_unchanged`);
////   the Character window re-maps its equipment on its own event
////   (`lua.Character.MapEquipment`), so the order of the 0x569 and the 0x93a does not
////   change what it shows.

import genesis_prime/client_connection.{type Answer, Continue, FromStore}
import genesis_prime/game/character
import genesis_prime/game/character_state
import genesis_prime/game/connection/item_expiry as connection_item_expiry
import genesis_prime/game/connection/look as connection_look
import genesis_prime/game/connection/objective as connection_objective
import genesis_prime/game/connection/prerequisite_player
import genesis_prime/game/connection/properties as connection_properties
import genesis_prime/game/connection/state.{
  type Session, InWorld, MovingItem, Session,
} as connection_state
import genesis_prime/game/equip_requirement
import genesis_prime/game/gear
import genesis_prime/game/inventory
import genesis_prime/game/reward_property
import genesis_prime/game/shown.{type Facts}
import genesis_prime/game/world_entry
import genesis_prime/hand_off.{type Holder}
import genesis_prime/message/disconnect_reason.{LostUserServer}
import genesis_prime/shared/class_resource
import genesis_prime/shared/player_unit
import genesis_prime/shared/unit_properties
import genesis_prime/step.{
  type ConnectionEffect, type Effect, type Now, type Outcome,
}
import genesis_prime/store.{type ItemsAnswer, ForItems}
import genesis_prime/table/loader/store as table_store
import gleam/bool
import gleam/list
import gleam/option.{Some}

/// What brings the player's standing spells to the worn items after a change of them
/// (`casting.standing_changed`), given by the caller because the casting module reaches the
/// inventory through the item spend.
pub type Standing =
  fn(Session, Now) ->
    #(Session, List(Effect(ConnectionEffect(client_connection.Request))))

/// The client's 0x182, 0x17D or 0x149, taken from inside 0x038C with the player
/// in the world: a refusal is written and the player stays in the world; an
/// accepted change asks the store and the connection waits in `MovingItem`.
pub fn item_message(
  session session: Session,
  now now: Now,
  holder holder: Holder,
  entered entered: world_entry.Entered,
  facts facts: Facts,
  asked asked: inventory.Asked,
) -> client_connection.Handled(Session) {
  case
    inventory.take(
      items: entered.character.items,
      life: facts.life,
      tables: session.settings.tables,
      wearer: wearer_of(tables: session.settings.tables, entered:),
      // The value world entry sent in 0x92C.
      bag_slots: reward_property.bag_slots(
        tables: session.settings.tables,
        system: reward_property.hybrid_system,
        tier: reward_property.signature_tier,
      ),
      asked:,
    )
  {
    Ok(inventory.Refused(effects:)) ->
      Continue(session, effects_of(session:, effects:))
    Ok(inventory.Asks(moving:)) ->
      connection_state.ask(
        session: Session(
          ..session,
          status: MovingItem(holder:, entered:, moving:),
        ),
        now:,
        request: client_connection.AskStore(inventory.request(
          moving:,
          account_id: holder.account_id,
          character_id: entered.character.character_id,
          session_epoch: entered.character.saves.session_epoch,
        )),
        before: [],
      )
    Error(refusal) ->
      connection_state.end_for(
        session:,
        now:,
        text: inventory.describe(refusal:),
      )
  }
}

/// What the equip checks read of the entered character: its faction, its level
/// now (the unit's, which a kill's level-up raises), the player facts the
/// prerequisites read, race and class among them (`prerequisite_player`), and the
/// class's item proficiencies.
fn wearer_of(
  tables tables: table_store.Tables,
  entered entered: world_entry.Entered,
) -> equip_requirement.Wearer {
  let character = entered.character.loaded
  equip_requirement.Wearer(
    faction_id: character.faction_id,
    level: connection_state.level_of(entered:),
    player: prerequisite_player.of(tables:, entered:),
    checker: prerequisite_player.checker_of(entered:),
    item_proficiencies: character_state.item_proficiencies(
      tables:,
      class_id: character.class_id,
    ),
  )
}

/// The store's answer to the change: the player is in the world again with the items
/// the answer leaves and the change's replies or a 0x56A written; a store that
/// failed ends the connection with reason 8.
pub fn move_answered(
  session session: Session,
  now now: Now,
  holder holder: Holder,
  entered entered: world_entry.Entered,
  moving moving: inventory.Moving,
  outcome outcome: Outcome(Answer),
  standing standing: Standing,
) -> client_connection.Handled(Session) {
  let before = entered.character.items
  answered(
    session:,
    now:,
    holder:,
    entered:,
    what: inventory.not_done(moving.change),
    asked: "an item change",
    outcome:,
    saved: fn(session, answer) {
      let #(items, effects) =
        inventory.answered(
          items: entered.character.items,
          moving:,
          answer:,
          now_unix_ms: step.unix_milliseconds(now:),
        )
      let entered =
        world_entry.Entered(
          ..entered,
          character: character.State(..entered.character, items:),
        )
      let session = Session(..session, status: InWorld(holder:, entered:))
      let #(session, settled) = connection_objective.settled(session:, now:)
      let handled =
        regeared(
          session:,
          now:,
          holder:,
          entered:,
          moved: list.append(effects_of(session:, effects:), settled),
          standing:,
        )
      case moving.change {
        // The timer fired to start this removal: it goes on to the next moment, or tries
        // again later when the store did not delete the item.
        inventory.Deleted(by: inventory.RemovedByExpiry, ..) ->
          case answer {
            store.ItemsSaved -> connection_item_expiry.restarted(handled:, now:)
            store.ItemsNotSaved
            | store.SaveRefused(..)
            | store.ItemMade(..)
            | store.Bought(..)
            | store.Sold(..)
            | store.TurnedIn(..)
            | store.CurrencySet(..) -> connection_item_expiry.retried(handled:)
          }
        inventory.Moved(..)
        | inventory.Merged(..)
        | inventory.Split(..)
        | inventory.Deleted(by: inventory.RemovedByPlayer, ..) ->
          connection_item_expiry.rearmed(handled:, before:, now:)
      }
    },
  )
}

/// The store's answer to a change of the player's items, for every change that asks the
/// store for one (a move, a trade, a spend): the answer of the store goes to `saved`, which
/// puts the player in the world again. A server that is stopping ends the connection with
/// no log line. A store that is unavailable, gone, past its deadline, or whose answer is
/// none `asked` names ends the connection with reason 8 and an error line that starts with
/// `what` (the change that was not done), the player's place saved as in the world with
/// `entered`.
pub fn answered(
  session session: Session,
  now now: Now,
  holder holder: Holder,
  entered entered: world_entry.Entered,
  what what: String,
  asked asked: String,
  outcome outcome: Outcome(Answer),
  saved saved: fn(Session, ItemsAnswer) -> client_connection.Handled(Session),
) -> client_connection.Handled(Session) {
  let lost = fn(text) { lost(session:, now:, holder:, entered:, text:) }
  case outcome {
    step.Answer(FromStore(ForItems(answer))) -> saved(session, answer)
    step.StoppedWaiting ->
      connection_state.stopped(
        Session(..session, status: InWorld(holder:, entered:)),
        now,
      )
    step.Answer(FromStore(store.Unavailable)) ->
      lost(what <> ": the store is unavailable")
    step.NotRunning | step.NoAnswerInTime | step.EndedBeforeAnswer ->
      lost(
        what
        <> ": "
        <> client_connection.without_answer(who: "the store", outcome:),
      )
    step.Answer(FromStore(store.ForLogin(..)))
    | step.Answer(FromStore(store.ForSelect(..)))
    | step.Answer(FromStore(store.ForWorld(..)))
    | step.Answer(FromStore(store.ForMove(..)))
    | step.Answer(client_connection.FromHandOff(..))
    | step.Answer(client_connection.FromSessions(..))
    | step.Answer(client_connection.FromMap(..)) ->
      lost(what <> ": the answer is none " <> asked <> " asked for")
  }
}

/// The player after its items changed, `entered` holding the items now: the `moved`
/// frames are written first, then, when the worn items give other gear than `entered`
/// holds, the look and the properties follow it: 0x933 and `LookChanged` for the slots
/// that changed, one 0x93a and `PropertiesChanged` for the properties, then the life's
/// own writes, a warning for each worn item newly read as giving nothing, and last the
/// standing spells: the 0x7ff of the equip spell of an item put on, the 0x7fe of one taken
/// off (`casting.standing_changed`; the server's order, since no client fact needs the
/// other). A sale that sold a worn item (genesis_prime/game/connection/vendor_sale) follows
/// its frames the same way.
pub fn regeared(
  session session: Session,
  now now: Now,
  holder holder: Holder,
  entered entered: world_entry.Entered,
  moved moved: List(Effect(ConnectionEffect(client_connection.Request))),
  standing standing: Standing,
) -> client_connection.Handled(Session) {
  let tables = session.settings.tables
  let level = connection_state.level_of(entered:)
  let worn = gear.of_items(tables:, items: entered.character.items, level:)
  use <- bool.guard(
    when: worn == entered.character.gear,
    return: Continue(session, moved),
  )
  case
    gear.bases(
      tables:,
      gear: worn,
      level:,
      focus_pool: class_resource.base_focus_pool(resources: entered.resources),
    )
  {
    Error(error) ->
      lost(session:, now:, holder:, entered:, text: gear.describe(error:))
    Ok(bases) -> {
      let unit =
        player_unit.with_gear(
          record: entered.unit,
          replacing: entered.character.gear.visuals,
          item_visuals: worn.visuals,
          bases:,
          defaults: unit_properties.defaults(tables:),
          shield: gear.shield_capacity(gear: worn),
        )
      let warnings =
        list.map(
          gear.warnings(gear: worn, known: Some(entered.character.gear)),
          fn(text) {
            connection_state.log(session:, level: step.LogWarning, text:)
          },
        )
      let session =
        connection_state.with_entered(session:, change: fn(entered) {
          world_entry.Entered(
            ..entered,
            unit:,
            character: character.State(..entered.character, gear: worn),
          )
        })
      let #(session, look_told) =
        connection_look.rebased(session:, base: unit.tail.item_visuals)
      let #(session, properties_told) =
        connection_properties.rebased(
          session:,
          now:,
          bases:,
          shield: worn.properties.shield,
        )
      let #(session, standing_told) = standing(session, now)
      Continue(
        session,
        list.flatten([
          moved,
          look_told,
          properties_told,
          warnings,
          standing_told,
        ]),
      )
    }
  }
}

/// The connection ends with reason 8 and saves the player's place as in the
/// world, which the player is in.
pub fn lost(
  session session: Session,
  now now: Now,
  holder holder: Holder,
  entered entered: world_entry.Entered,
  text text: String,
) -> client_connection.Handled(Session) {
  connection_state.told(
    session: Session(..session, status: InWorld(holder:, entered:)),
    now:,
    reason: LostUserServer,
    level: step.LogError,
    text:,
  )
}

/// The connection's effects for what the rule decided, in order.
fn effects_of(
  session session: Session,
  effects effects: List(inventory.Effect),
) -> List(Effect(ConnectionEffect(client_connection.Request))) {
  connection_state.told_effects(session:, effects:, told: fn(effect) {
    case effect {
      inventory.Send(frame:) -> connection_state.Sent(frame:)
      inventory.Log(level:, text:) -> connection_state.Logged(level:, text:)
    }
  })
}
