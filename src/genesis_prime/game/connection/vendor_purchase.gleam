//// The player's buy from the open vendor on the game connection
//// (genesis_prime/game/connection): the client's 0x00BE and 0x00BB, and the store's answer to
//// the buy or buy back it asked for. The rule's decisions are genesis_prime/game/vendor_purchase's, which holds
//// the checks and the failure table; this module carries them out.
////
//// ```
//// 0xBE ─▶ vendor_purchase.take(entered, picture, body)   (0xBB: take_back, the same ask and answer) ─▶ Refused(0x106 code, log once per reason)   status stays InWorld
////                                                      └▶ Asks(purchase) ─▶ AskStore(Items(BuyFromVendor ...))   status Buying(holder, entered, purchase), frames held
//// store worker: lock_character_for_save then buy_from_vendor.sql, one transaction
////    ─▶ Bought(amount, made)   ─▶ answered: entered.character.currencies and entered.character.items updated; 0x919 of the currency's kind, then 0x111 / 0x17F reason 7 (16 and a 0xBD after them for a buy back); status InWorld; held frames replayed
////    ─▶ ItemsNotSaved | SaveRefused(constraint) ─▶ 0x106 5 and a warning; nothing in memory changes; status InWorld
////    ─▶ unavailable, not running, past deadline ─▶ the connection ends, reason 8 (as an item move)
//// a development command's `given` ─▶ the same ask at a cost of 0 after the command's own effects and its info line;
////    no room: the rule's one system line after those effects, nothing asked; the answer is a purchase's
////    with the reason 4, no 0x919 and a system line in place of the 0x106 (genesis_prime/game/connection/dev_command)
//// ```
////
//// | Case | Killed there | Twice at once | Times out |
//// |---|---|---|---|
//// | take, before asking | nothing written, and the client's window stays | a second 0xBE is held while Buying, then taken against the new totals | n/a |
//// | store asked, transaction open | Postgres rolls back; the monitor ends the connection with reason 8; the next login loads the old state | the epoch fence and the guard on the amount held of the currency make the second change nothing | the connection ends with reason 8, and the result, if it commits, is loaded next login |
//// | store answered, before `answered` runs | the save is done; the next login loads the new state | n/a (frames held) | n/a |
//// | connection dies while Buying | the store finishes or rolls back; the next login loads whichever | n/a | n/a |

import genesis_prime/client_connection.{type Answer, Continue}
import genesis_prime/game/character
import genesis_prime/game/connection/item_expiry as connection_item_expiry
import genesis_prime/game/connection/state.{type Session, Buying, Session} as connection_state
import genesis_prime/game/connection/vendor_trade
import genesis_prime/game/interaction
import genesis_prime/game/movement
import genesis_prime/game/shown.{type Facts}
import genesis_prime/game/vendor_purchase
import genesis_prime/game/vendor_trade as trade_rule
import genesis_prime/game/world_entry
import genesis_prime/hand_off.{type Holder}
import genesis_prime/message/vendor_buyback.{type VendorBuyback}
import genesis_prime/message/vendor_purchase as vendor_purchase_message
import genesis_prime/step.{
  type ConnectionEffect, type Effect, type Now, type Outcome,
}
import genesis_prime/table/id.{type Item2Id}
import gleam/list

/// The client's 0x00BE, taken from inside 0x038C with the player in the world: a refusal is
/// written and the player stays in the world; an accepted buy asks the store and the
/// connection waits in `Buying`.
pub fn purchase_message(
  session session: Session,
  now now: Now,
  holder holder: Holder,
  entered entered: world_entry.Entered,
  facts facts: Facts,
  buy buy: vendor_purchase_message.VendorPurchase,
) -> client_connection.Handled(Session) {
  let player = player_of(entered:)
  taken(
    session:,
    now:,
    holder:,
    entered:,
    before: [],
    taken: vendor_purchase.take(
      buy:,
      items: entered.character.items,
      currencies: entered.character.currencies,
      opened: entered.character.vendor,
      life: entered.life,
      player:,
      facts:,
      tables: session.settings.tables,
      vendors: session.settings.vendors,
      now_unix_ms: step.unix_milliseconds(now:),
      logged: session.interaction_logged,
    ),
  )
}

/// The client's 0x00BB, taken the same way as a buy: the entry's price and items go through
/// the buy's checks and request, and the player stays in the world on a refusal.
pub fn buy_back_message(
  session session: Session,
  now now: Now,
  holder holder: Holder,
  entered entered: world_entry.Entered,
  facts facts: Facts,
  back back: VendorBuyback,
) -> client_connection.Handled(Session) {
  let player = player_of(entered:)
  taken(
    session:,
    now:,
    holder:,
    entered:,
    before: [],
    taken: vendor_purchase.take_back(
      back:,
      items: entered.character.items,
      currencies: entered.character.currencies,
      opened: entered.character.vendor,
      buyback: entered.character.buyback,
      life: entered.life,
      player:,
      facts:,
      tables: session.settings.tables,
      vendors: session.settings.vendors,
      now_unix_ms: step.unix_milliseconds(now:),
      logged: session.interaction_logged,
    ),
  )
}

/// The player the buyer is.
fn player_of(entered entered: world_entry.Entered) -> interaction.Player {
  let assert Ok(faction) = shown.faction_of(entered.unit.tail.faction_id)
    as "a character's faction is Exile or Dominion (start_place)"
  interaction.Player(
    race_id: entered.character.loaded.race_id,
    faction:,
    place: movement.place(state: entered.movement),
  )
}

/// The items a development command gives, from the player in the world: the one info line
/// `logged_as` after the effects `written` and then the ask of the store, when the bag has the
/// room; otherwise the rule's one system line after `written` and nothing is asked.
pub fn given(
  session session: Session,
  now now: Now,
  holder holder: Holder,
  entered entered: world_entry.Entered,
  written written: List(Effect(ConnectionEffect(client_connection.Request))),
  logged_as logged_as: String,
  item2_id item2_id: Item2Id,
  count count: Int,
) -> client_connection.Handled(Session) {
  let given =
    vendor_purchase.given(
      item2_id:,
      count:,
      items: entered.character.items,
      currencies: entered.character.currencies,
      tables: session.settings.tables,
      now_unix_ms: step.unix_milliseconds(now:),
      logged: session.interaction_logged,
    )
  let logged = case given {
    Ok(vendor_purchase.Asks(..)) -> [
      connection_state.log(session:, level: step.LogInfo, text: logged_as),
    ]
    Ok(vendor_purchase.Refused(..)) | Error(trade_rule.NoItemRow(..)) -> []
  }
  taken(
    session:,
    now:,
    holder:,
    entered:,
    before: list.append(written, logged),
    taken: given,
  )
}

/// What the rule made of a buy, a buy back or items a command gives: a refusal is written
/// after the effects `before`, an accepted one asks the store after them, and a refusal that
/// ends the connection ends it.
fn taken(
  session session: Session,
  now now: Now,
  holder holder: Holder,
  entered entered: world_entry.Entered,
  before before: List(Effect(ConnectionEffect(client_connection.Request))),
  taken taken: Result(vendor_purchase.Taken, trade_rule.Refusal),
) -> client_connection.Handled(Session) {
  case taken {
    Ok(vendor_purchase.Refused(effects:, logged:)) ->
      Continue(
        Session(..session, interaction_logged: logged),
        list.append(before, vendor_trade.effects_of(session:, effects:)),
      )
    Ok(vendor_purchase.Asks(purchase:, logged:)) -> {
      let tables = session.settings.tables
      let #(link, entropy) =
        client_connection.draw(
          session.link,
          vendor_purchase.entropy_needed(purchase:, tables:),
        )
      let purchase = vendor_purchase.rolled(purchase:, tables:, entropy:)
      connection_state.ask(
        session: Session(
          ..session,
          link:,
          interaction_logged: logged,
          status: Buying(holder:, entered:, purchase:),
        ),
        now:,
        request: client_connection.AskStore(vendor_purchase.request(
          purchase:,
          account_id: holder.account_id,
          character_id: entered.character.character_id,
          session_epoch: entered.character.saves.session_epoch,
        )),
        before:,
      )
    }
    Error(refusal) ->
      connection_state.end_for(
        session:,
        now:,
        text: trade_rule.describe(refusal:),
      )
  }
}

/// The store's answer to the buy: the player is in the world again with the items, credits
/// and buyback list the answer leaves and the buy's replies or a 0x106 written; a store that
/// failed ends the connection with reason 8.
pub fn buy_answered(
  session session: Session,
  now now: Now,
  holder holder: Holder,
  entered entered: world_entry.Entered,
  purchase purchase: vendor_purchase.Purchase,
  outcome outcome: Outcome(Answer),
) -> client_connection.Handled(Session) {
  connection_item_expiry.rearmed(
    handled: vendor_trade.answered(
      session:,
      now:,
      holder:,
      entered:,
      what: vendor_purchase.not_bought(purchase:),
      kind: "buy",
      outcome:,
      left: fn(answer) {
        let #(items, currencies, buyback, effects) =
          vendor_purchase.answered(
            purchase:,
            items: entered.character.items,
            currencies: entered.character.currencies,
            buyback: entered.character.buyback,
            answer:,
            now_unix_ms: step.unix_milliseconds(now:),
          )
        #(
          world_entry.Entered(
            ..entered,
            character: character.State(
              ..entered.character,
              items:,
              currencies:,
              buyback:,
            ),
          ),
          effects,
        )
      },
    ),
    before: entered.character.items,
    now:,
  )
}
