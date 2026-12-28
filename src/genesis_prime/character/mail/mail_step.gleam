//// The character's mail: what the mail rule reads of the player and what its plans become.

import genesis_prime/character/character.{type State, State}
import genesis_prime/character/character_ask
import genesis_prime/character/character_out.{
  type Out, Chatted, Ends, MovesDeadline, OfMail,
}
import genesis_prime/character/character_settings.{type Rules}
import genesis_prime/character/character_step.{AsCarried, AsFrame, AsLine}
import genesis_prime/character/friendship/friendship_step
import genesis_prime/character/item/currency
import genesis_prime/character/item/holding_step.{ItemsLeft}
import genesis_prime/character/item/inventory
import genesis_prime/character/mail/mail
import genesis_prime/character/trade/trade
import genesis_prime/platform/socket/frame.{type Frame}
import genesis_prime/platform/step/step.{type Now, LogError}
import genesis_prime/platform/store/store
import genesis_prime/shared/unit/unit_facts
import gleam/list
import gleam/option.{None, Some}

/// The answer to an ask of this feature (`character_ask.MailReading`).
pub fn answered(
  state state: State,
  rules rules: Rules,
  now now: Now,
  reading reading: character_ask.MailReading,
) -> #(State, List(Out)) {
  case reading {
    character_ask.ReadMailRecipient(draft:, facts:, seq:, answer:) ->
      mail_found(state:, rules:, draft:, facts:, seq:, answer:)
    character_ask.ReadMailSent(parcel:, facts:, seq:, answer:) ->
      mail_sent(state:, rules:, now:, parcel:, facts:, seq:, answer:)
    character_ask.ReadMailTaken(take:, facts:, seq:, answer:) ->
      mail_taken(state:, rules:, now:, take:, facts:, seq:, answer:)
    character_ask.ReadMailListed(listing:, answer:) ->
      mail_listed(state:, rules:, listing:, answer:)
    character_ask.ReadMailOpened(seq:, answer:) ->
      mail_opened(state:, seq:, answer:)
    character_ask.ReadMailDeleted(mail_ids:, seq:, answer:) ->
      mail_deleted(state:, mail_ids:, seq:, answer:)
    character_ask.MailUnlisted(text:) ->
      mail_told(state:, effects: mail.unlisted(text:))
  }
}

/// The client's mail request with the facts the unit read. The rule answers a request it can
/// judge at once (a refusal, or an open or delete that needs no write) with no ask; any other
/// asks the store: the find of the recipient of a send, the take, the mark of the mail read, or
/// the delete. The intent is settled by the step that answers it.
pub fn mail_asked(
  state state: State,
  rules rules: Rules,
  seq seq: Int,
  facts facts: unit_facts.Facts,
  asked asked: mail.Asked,
) -> #(State, List(Out)) {
  case
    mail.plan(
      asked:,
      state: state.mail,
      tables: rules.tables,
      realm_name: rules.realm_name,
    )
  {
    mail.Planned(plan:) -> mail_planned(state:, rules:, seq:, facts:, plan:)
    mail.ReadsPlayer(plan:) -> {
      use player <- with_mail_player(state:, rules:, facts:)
      mail_planned(state:, rules:, seq:, facts:, plan: plan(player))
    }
  }
}

/// Carries out the plan of the client's mail request.
fn mail_planned(
  state state: State,
  rules rules: Rules,
  seq seq: Int,
  facts facts: unit_facts.Facts,
  plan plan: mail.Plan,
) -> #(State, List(Out)) {
  case plan {
    mail.Settled(effects:) -> mail_settled(state:, seq:, effects:)
    mail.Find(draft:) ->
      character_step.asks_store(
        state:,
        request: mail.find_request(draft:),
        kind: character_ask.FindingMailRecipient(draft:, facts:, seq:),
      )
    mail.Taking(take:) ->
      character_step.asks_store(
        state:,
        request: mail.take_request(
          take:,
          account_id: rules.account_id,
          character_id: state.character_id,
          session_epoch: state.saves.session_epoch,
          credits_held: currency.credits(currencies: state.currencies),
        ),
        kind: character_ask.TakingMail(take:, facts:, seq:),
      )
    mail.MarkRead(mail_ids:) ->
      character_step.asks_store(
        state:,
        request: mail.open_request(
          mail_ids:,
          account_id: rules.account_id,
          character_id: state.character_id,
          session_epoch: state.saves.session_epoch,
        ),
        kind: character_ask.OpeningMail(seq:),
      )
    mail.Remove(mail_ids:) ->
      character_step.asks_store(
        state:,
        request: mail.delete_request(
          mail_ids:,
          account_id: rules.account_id,
          character_id: state.character_id,
          session_epoch: state.saves.session_epoch,
        ),
        kind: character_ask.DeletingMail(mail_ids:, seq:),
      )
  }
}

/// What the mail rule reads of the player now, against the mailboxes of the facts the intent
/// came with, or the end of the connection for bags the tables cannot size.
fn with_mail_player(
  state state: State,
  rules rules: Rules,
  facts facts: unit_facts.Facts,
  then then: fn(mail.Player) -> #(State, List(Out)),
) -> #(State, List(Out)) {
  case inventory.size(items: state.items, tables: rules.tables) {
    Error(refusal) ->
      mail_unreadable(
        state:,
        text: "a mail met bags no size is read of: "
          <> inventory.describe(refusal:),
      )
    Ok(bag_size) ->
      then(mail.Player(
        character_id: state.character_id,
        account_id: rules.account_id,
        faction_id: state.loaded.faction_id,
        items: state.items,
        offered: trade.offered(trade: state.trade, items: state.items),
        credits: currency.credits(currencies: state.currencies),
        bag_size:,
        allowed: character_step.allowances_of(state:, rules:),
        mailboxes: mail.mailboxes_in_reach(
          facts:,
          player: character_step.standing_of(state:, place: facts.place),
          tables: rules.tables,
        ),
      ))
  }
}

/// The end of the connection for a mail request the server cannot go on with, which is a bug of
/// the server.
fn mail_unreadable(
  state state: State,
  text text: String,
) -> #(State, List(Out)) {
  #(state, [Ends(level: LogError, text:)])
}

/// The store's answer to the find of a mail's recipient: a refusal is told, and a recipient
/// found is sent the mail, which is the one more ask the send makes.
pub fn mail_found(
  state state: State,
  rules rules: Rules,
  draft draft: mail.Draft,
  facts facts: unit_facts.Facts,
  seq seq: Int,
  answer answer: store.FriendshipsAnswer,
) -> #(State, List(Out)) {
  use player <- with_mail_player(state:, rules:, facts:)
  case mail.found(draft:, player:, tables: rules.tables, answer:) {
    Ok(mail.Refused(effects:)) -> mail_settled(state:, seq:, effects:)
    Ok(mail.Deliver(parcel:)) ->
      character_step.asks_store(
        state:,
        request: mail.send_request(
          parcel:,
          account_id: rules.account_id,
          character_id: state.character_id,
          session_epoch: state.saves.session_epoch,
          credits_held: player.credits,
        ),
        kind: character_ask.SendingMail(parcel:, facts:, seq:),
      )
    Error(Nil) ->
      mail_unreadable(
        state:,
        text: "the find of a mail's recipient was answered with none a find has",
      )
  }
}

/// The store's answer to the save of a send (`mail.sent`).
pub fn mail_sent(
  state state: State,
  rules rules: Rules,
  now now: Now,
  parcel parcel: mail.Parcel,
  facts facts: unit_facts.Facts,
  seq seq: Int,
  answer answer: store.MailAnswer,
) -> #(State, List(Out)) {
  case
    mail.sent(
      parcel:,
      state: state.mail,
      items: state.items,
      credits_held: currency.credits(currencies: state.currencies),
      answer:,
    )
  {
    Ok(moved) -> mail_moved(state:, rules:, now:, facts:, seq:, moved:)
    Error(Nil) ->
      mail_unreadable(
        state:,
        text: "the save of a mail was answered with none a save has",
      )
  }
}

/// The store's answer to a take (`mail.taken`).
pub fn mail_taken(
  state state: State,
  rules rules: Rules,
  now now: Now,
  take take: mail.Take,
  facts facts: unit_facts.Facts,
  seq seq: Int,
  answer answer: store.MailAnswer,
) -> #(State, List(Out)) {
  case
    mail.taken(
      take:,
      state: state.mail,
      items: state.items,
      credits_held: currency.credits(currencies: state.currencies),
      tables: rules.tables,
      now_unix_ms: step.unix_milliseconds(now:),
      answer:,
    )
  {
    Ok(moved) -> mail_moved(state:, rules:, now:, facts:, seq:, moved:)
    Error(Nil) ->
      mail_unreadable(
        state:,
        text: "a take from a mail was answered with none a take has",
      )
  }
}

/// What the answer to a write that moved goods leaves: the mails held, the items and the
/// credits are taken together, and the change ends as every item change does (`items_left`),
/// with the effects on other characters after it.
fn mail_moved(
  state state: State,
  rules rules: Rules,
  now now: Now,
  facts facts: unit_facts.Facts,
  seq seq: Int,
  moved moved: mail.Moved,
) -> #(State, List(Out)) {
  let #(logs, frames, chats) = mail_parts(effects: moved.effects)
  let held_before = state.items
  let #(state, outs) =
    holding_step.items_left(
      state: State(..state, mail: moved.state),
      rules:,
      now:,
      facts:,
      seq: Some(seq),
      left: ItemsLeft(
        logs:,
        frames:,
        items: moved.items,
        currencies: currency.with_amount(
          currencies: state.currencies,
          currency_type_id: currency.credits_type,
          total: moved.credits,
        ),
        buyback: state.buyback,
        spend_answered: None,
        timer: fn(after) {
          holding_step.items_timer(before: held_before, after:, now:)
        },
      ),
    )
  #(state, list.append(outs, chats))
}

/// The client's inbox asked of the store, which first brings home the mail nobody can receive.
fn mail_listing_asked(
  state state: State,
  rules rules: Rules,
  listing listing: mail.Listing,
) -> #(State, List(Out)) {
  character_step.asks_store(
    state:,
    request: mail.listing_request(
      listing:,
      state: state.mail,
      account_id: rules.account_id,
      character_id: state.character_id,
      session_epoch: state.saves.session_epoch,
    ),
    kind: character_ask.ListingMail(listing:),
  )
}

/// A mail was saved for the player: the inbox is read again. Before the entry's listing nothing
/// is asked, as that listing shows every mail.
pub fn mail_waiting(
  state state: State,
  rules rules: Rules,
) -> #(State, List(Out)) {
  case state.mail {
    mail.NotListed -> #(state, [])
    mail.Listed(..) ->
      mail_listing_asked(state:, rules:, listing: mail.MailCame)
  }
}

/// The store's answer to a listing (`mail.listed`).
pub fn mail_listed(
  state state: State,
  rules rules: Rules,
  listing listing: mail.Listing,
  answer answer: store.MailAnswer,
) -> #(State, List(Out)) {
  case mail.listed(listing:, state: state.mail, tables: rules.tables, answer:) {
    Ok(#(held, effects)) -> {
      let #(state, told) =
        mail_told(state: State(..state, mail: held), effects:)
      // The entry's listing is followed by the read of the account's friends; a later listing
      // is not.
      case listing {
        mail.PlayBegins(..) -> {
          let #(state, asked) =
            friendship_step.account_friends_read(state:, rules:)
          #(state, list.append(told, asked))
        }
        mail.MailCame -> #(state, told)
      }
    }
    Error(Nil) ->
      mail_unreadable(
        state:,
        text: "the read of the due mail was answered with none it asks for",
      )
  }
}

/// The store's answer to the mark of mail as read.
pub fn mail_opened(
  state state: State,
  seq seq: Int,
  answer answer: store.MailAnswer,
) -> #(State, List(Out)) {
  case mail.opened(answer:) {
    Ok(effects) -> mail_settled(state:, seq:, effects:)
    Error(Nil) ->
      mail_unreadable(
        state:,
        text: "the mark of mail as read was answered with none it asks for",
      )
  }
}

/// The store's answer to the delete of mail.
pub fn mail_deleted(
  state state: State,
  mail_ids mail_ids: List(Int),
  seq seq: Int,
  answer answer: store.MailAnswer,
) -> #(State, List(Out)) {
  case mail.deleted(mail_ids:, state: state.mail, answer:) {
    Ok(#(held, effects)) ->
      mail_settled(state: State(..state, mail: held), seq:, effects:)
    Error(Nil) ->
      mail_unreadable(
        state:,
        text: "the delete of mail was answered with none it asks for",
      )
  }
}

/// A mail request answered with no item change: the intent is settled with the effects' lines
/// and frames.
fn mail_settled(
  state state: State,
  seq seq: Int,
  effects effects: List(mail.Effect),
) -> #(State, List(Out)) {
  let #(logs, frames, chats) = mail_parts(effects:)
  let #(state, outs) =
    character_step.intent_settled(
      state:,
      seq:,
      before: logs,
      frames:,
      told: character_step.quiet,
      copied: [],
    )
  #(state, list.append(outs, chats))
}

/// The log lines, the frames and the chat effects of the mail rule's effects, each in order.
fn mail_parts(
  effects effects: List(mail.Effect),
) -> #(List(Out), List(Frame), List(Out)) {
  character_step.sorted(effects:, by: fn(effect) {
    case effect {
      mail.Log(level:, text:) -> AsLine(level:, text:)
      mail.Send(frame:) -> AsFrame(frame:)
      mail.Chat(effect:) -> AsCarried(carried: Chatted(effect:))
      mail.Timer(move:) ->
        AsCarried(carried: MovesDeadline(timer: OfMail, move:))
    }
  })
}

/// The log lines, the frames and the chat effects of the mail rule's effects, in that order: the
/// lines first, as the other rules' effects are, then the frames behind a pending level.
pub fn mail_told(
  state state: State,
  effects effects: List(mail.Effect),
) -> #(State, List(Out)) {
  let #(logs, frames, chats) = mail_parts(effects:)
  let #(state, written) = character_step.writing(state:, frames:)
  #(state, list.flatten([logs, written, chats]))
}

/// Mail came for the character while it plays: by its timer or by another's word.
pub fn mail_arrived(
  state state: State,
  rules rules: Rules,
  now _now: Now,
) -> #(State, List(Out)) {
  mail_waiting(state:, rules:)
}

/// The player entered the world of the realm `own_realm`: its mail is listed.
pub fn mail_entered(
  state state: State,
  rules rules: Rules,
  now _now: Now,
  own_realm own_realm: Int,
) -> #(State, List(Out)) {
  mail_listing_asked(state:, rules:, listing: mail.PlayBegins(own_realm:))
}
