//// What the tests of the plain mail share (`mail_send_rule_test`, `mail_text_rule_test`,
//// `mail_inbox_rule_test`, `game_connection_mail_test`): the client's 0x0168, 0x0122 and 0x011E
//// as they arrive, the asks the rule makes, the answers of the store, and the 0x05A2, 0x05A3,
//// 0x05A7 and 0x0919 the server writes read back into their fields.
//// Expected values come from `opcode.0x168`, `opcode.0x122`, `opcode.0x11e`, `opcode.0x5a2`,
//// `opcode.0x5a3`, `opcode.0x5a7` and `opcode.0x919` (the layouts the generated codecs hold) and
//// from the tests' own choices, which each test names.

import bots/bot_frames
import character/character_loot_support
import character/world_entry_support
import genesis_prime/character/character.{type State}
import genesis_prime/character/character_ask.{Answered}
import genesis_prime/character/character_name
import genesis_prime/character/character_rule.{type Out, type Rules, Ask, AskMap}
import genesis_prime/character/item/currency
import genesis_prime/character/mail/mail
import genesis_prime/character/message as character_message
import genesis_prime/data/message/currency_changed
import genesis_prime/data/message/mail_deleted
import genesis_prime/data/message/mail_entry.{type MailEntry, MailEntry}
import genesis_prime/data/message/mail_inbox
import genesis_prime/data/message/mail_result
import genesis_prime/data/message/mail_send.{type MailSend, MailSend}
import genesis_prime/data/table/game_formula
import genesis_prime/data/table/id.{GameFormulaId}
import genesis_prime/platform/socket/frame.{type Frame}
import genesis_prime/platform/store/store
import gleam/list
import gleam/option.{Some}
import support/character_rule_driver_support as driver
import support/character_tables
import support/game_connection_support

/// The realm id the tests' server holds (`game_connection_support.settings`).
pub fn realm() -> Int {
  game_connection_support.settings().realm_id
}

/// The realm name the tests' server holds.
pub fn realm_name() -> String {
  game_connection_support.settings().realm_name
}

/// A recipient whose name passes text rule 0, as the tests send it.
pub const recipient = "Zed Qu"

/// The id of the character the tests' finds give for the recipient.
pub const recipient_number = 1234

/// The action number a refusal of a send carries: the server's guess (`mail.send_action`).
pub const send_action = 1

/// The action number a result of a delete carries: bezgelor's value, a lead
/// (`mail.delete_action`).
pub const delete_action = 5

/// The credits one send costs: GameFormula 860 `dataint0` (`FUN_1403e0370`), read from the real
/// tables.
pub fn cost() -> Int {
  let assert Ok(row) =
    game_formula.get(tables: character_tables.shared(), id: GameFormulaId(860))
    as "the real tables hold the row of the cost of a send"
  row.dataint0
}

/// A medic of level 3 holding `credits`, and the rules it runs under.
pub fn a_player(credits credits: Int) -> #(State, Rules) {
  let #(player, rules) = driver.a_medic_at(level: 3)
  #(holding(state: player.character, credits:), rules)
}

/// The character holding this many credits.
pub fn holding(state state: State, credits credits: Int) -> State {
  character.State(
    ..state,
    currencies: currency.with_amount(
      currencies: state.currencies,
      currency_type_id: currency.credits_type,
      total: credits,
    ),
  )
}

/// The credits the character holds.
pub fn credits(state state: State) -> Int {
  currency.credits(currencies: state.currencies)
}

/// The id of the character the state holds.
pub fn own_number(state state: State) -> Int {
  store.character_id_number(id: state.character_id)
}

/// The client's plain 0x0168 to `recipient` of the realm named `realm_name`: no cash on delivery,
/// no mailbox unit and no item ids.
pub fn message(
  recipient recipient: String,
  realm_name realm_name: String,
  subject subject: String,
  body body: String,
  gift gift: Int,
  speed speed: Int,
) -> MailSend {
  MailSend(
    recipient_name: recipient,
    recipient_realm_name: realm_name,
    subject:,
    body:,
    gift_amount: gift,
    cash_on_delivery_amount: 0,
    delivery_speed: speed,
    mailbox_unit_id: 0,
    item_ids: <<0:size(640)>>,
  )
}

/// A plain send of `subject` and `body` to the recipient, in this realm's own name, at the
/// speed.
pub fn plain(
  subject subject: String,
  body body: String,
  speed speed: Int,
) -> MailSend {
  message(recipient:, realm_name: "", subject:, body:, gift: 0, speed:)
}

/// The draft the rule holds for a send as `message` sends it.
pub fn draft(message message: MailSend) -> mail.Draft {
  mail.Draft(
    recipient_name: message.recipient_name,
    subject: message.subject,
    body: message.body,
    delivery_speed: message.delivery_speed,
    own_realm: realm(),
  )
}

/// The rule's step on the client's request `asked`.
pub fn taken(
  state state: State,
  rules rules: Rules,
  asked asked: mail.Asked,
) -> #(State, List(Out)) {
  character_rule.step(
    state:,
    rules:,
    now: world_entry_support.now(),
    message: character_message.Mailed(asked:, own_realm: realm()),
  )
}

/// The rule's step on the client's send `message`.
pub fn sent(
  state state: State,
  rules rules: Rules,
  message message: MailSend,
) -> #(State, List(Out)) {
  taken(state:, rules:, asked: mail.Sends(message:))
}

/// The rule's step on the store's answer of the ask it made.
pub fn answered(
  state state: State,
  rules rules: Rules,
  answer answer: store.Answer,
) -> #(State, List(Out)) {
  character_rule.step(
    state:,
    rules:,
    now: world_entry_support.now(),
    message: character_message.Answered(outcome: Answered(answer:)),
  )
}

/// The rule's step on the answer of the find of a character.
pub fn found_answered(
  state state: State,
  rules rules: Rules,
  answer answer: store.FriendshipsAnswer,
) -> #(State, List(Out)) {
  answered(state:, rules:, answer: store.ForFriendships(answer:))
}

/// The rule's step on an answer of the mail.
pub fn mail_answered(
  state state: State,
  rules rules: Rules,
  answer answer: store.MailAnswer,
) -> #(State, List(Out)) {
  answered(state:, rules:, answer: store.ForMail(answer:))
}

/// The answer of a find that found the character `number`.
pub fn found(number number: Int) -> store.FriendshipsAnswer {
  store.CharacterFound(
    character_id: store.character_id(number:),
    name: recipient,
  )
}

/// The character after the rule took `message` and asked the store to find the recipient, which
/// the step must do and nothing else.
pub fn finding(
  state state: State,
  rules rules: Rules,
  message message: MailSend,
) -> State {
  let #(held, outs) = sent(state:, rules:, message:)
  assert outs == [find_ask(message:)]
    as "a send that passes the checks asks the store to find the recipient, and nothing else"
  assert held.asking
    == Some(character_ask.FindingMailRecipient(draft: draft(message:)))
    as "the character holds the find as the ask in flight"
  held
}

/// The ask for the find of the recipient of `message`.
pub fn find_ask(message message: MailSend) -> Out {
  let draft = draft(message:)
  Ask(
    request: store.Friendships(
      request: store.FindCharacterByName(folded_name: character_name.fold(
        name: message.recipient_name,
      )),
    ),
    kind: character_ask.FindingMailRecipient(draft:),
  )
}

/// The ask that saves the mail `message` for the character `recipient_id` from the character
/// `state` holds under `rules`, with the cost taken from the credits it holds, as the rule makes
/// it.
pub fn save_ask(
  state state: State,
  rules rules: Rules,
  message message: MailSend,
  recipient_id recipient_id: Int,
) -> Out {
  let draft = draft(message:)
  Ask(
    request: mail.send_request(
      draft:,
      recipient: store.character_id(number: recipient_id),
      account_id: rules.account_id,
      character_id: state.character_id,
      session_epoch: state.saves.session_epoch,
      credits_held: credits(state:),
      cost: cost(),
    ),
    kind: character_ask.SendingMail(draft:, sender_id: own_number(state:)),
  )
}

/// The character after the find answered the character `recipient_id` and the rule asked the
/// store to save the mail, which the step must do and nothing else.
pub fn saving(
  state state: State,
  rules rules: Rules,
  message message: MailSend,
  recipient_id recipient_id: Int,
) -> State {
  let held = finding(state:, rules:, message:)
  let #(held, outs) =
    found_answered(state: held, rules:, answer: found(number: recipient_id))
  assert outs == [save_ask(state:, rules:, message:, recipient_id:)]
    as "a recipient found asks the store to save the mail and take its cost, and nothing else"
  held
}

/// The frames the outs write to the link.
pub fn written(outs outs: List(Out)) -> List(Frame) {
  character_loot_support.written(outs:)
}

/// The asks the outs make.
pub fn asks_of(outs outs: List(Out)) -> List(Out) {
  list.filter(outs, fn(out) {
    case out {
      Ask(..) | AskMap(..) -> True
      _ -> False
    }
  })
}

/// Nothing more is asked of the store or the map.
pub fn asks_nothing(outs outs: List(Out)) -> Bool {
  asks_of(outs:) == []
}

/// The action, the mail id and the result of each 0x05A2 among these frames, in order.
pub fn results_in(frames frames: List(Frame)) -> List(#(Int, Int, Int)) {
  list.map(
    bot_frames.decoded(frames, mail_result.message_id, mail_result.decode),
    fn(sent) { #(sent.action, sent.mail_id, sent.result) },
  )
}

/// The action, the mail id and the result of each 0x05A2 the outs write, in order.
pub fn results_of(outs outs: List(Out)) -> List(#(Int, Int, Int)) {
  results_in(frames: written(outs:))
}

/// The result of each 0x05A2 the outs write, in order.
pub fn result_numbers(outs outs: List(Out)) -> List(Int) {
  list.map(results_of(outs:), fn(row) { row.2 })
}

/// The id of each 0x05A7 among these frames, in order.
pub fn deleted_in(frames frames: List(Frame)) -> List(Int) {
  list.map(
    bot_frames.decoded(frames, mail_deleted.message_id, mail_deleted.decode),
    fn(sent) { sent.mail_id },
  )
}

/// The id of each 0x05A7 the outs write, in order.
pub fn deleted_of(outs outs: List(Out)) -> List(Int) {
  deleted_in(frames: written(outs:))
}

/// The 0x05A3 frames among these frames, each read back, in order.
pub fn inboxes_in(frames frames: List(Frame)) -> List(mail_inbox.MailInbox) {
  bot_frames.decoded(frames, mail_inbox.message_id, mail_inbox.decode)
}

/// The 0x05A3 frames the outs write, each read back, in order.
pub fn inboxes_of(outs outs: List(Out)) -> List(mail_inbox.MailInbox) {
  inboxes_in(frames: written(outs:))
}

/// The mails of every 0x05A3 among these frames, in order.
pub fn mails_in(frames frames: List(Frame)) -> List(MailEntry) {
  list.flat_map(inboxes_in(frames:), fn(inbox) { inbox.mails })
}

/// The mails of every 0x05A3 the outs write, in order.
pub fn mails_of(outs outs: List(Out)) -> List(MailEntry) {
  mails_in(frames: written(outs:))
}

/// The total of each 0x0919 among these frames, in order.
pub fn credit_totals_in(frames frames: List(Frame)) -> List(Int) {
  list.map(
    bot_frames.decoded(
      frames,
      currency_changed.message_id,
      currency_changed.decode,
    ),
    fn(sent) { sent.total },
  )
}

/// The total of each 0x0919 the outs write for the credits, in order.
pub fn credit_totals_of(outs outs: List(Out)) -> List(Int) {
  credit_totals_in(frames: written(outs:))
}

/// A stored mail of the character `sender`, as the store lists it.
pub fn stored(
  mail_id mail_id: Int,
  sender sender: Int,
  subject subject: String,
  body body: String,
  read read: Bool,
) -> store.StoredMail {
  store.StoredMail(mail_id:, sender_id: Some(sender), subject:, body:, read:)
}

/// The ask for the open of these mails for the character `state` holds under `rules`.
pub fn open_ask(
  state state: State,
  rules rules: Rules,
  mail_ids mail_ids: List(Int),
) -> Out {
  Ask(
    request: mail.open_request(
      mail_ids:,
      account_id: rules.account_id,
      character_id: state.character_id,
      session_epoch: state.saves.session_epoch,
    ),
    kind: character_ask.OpeningMail,
  )
}

/// The ask for the delete of these mails for the character `state` holds under `rules`.
pub fn delete_ask(
  state state: State,
  rules rules: Rules,
  mail_ids mail_ids: List(Int),
) -> Out {
  Ask(
    request: mail.delete_request(
      mail_ids:,
      account_id: rules.account_id,
      character_id: state.character_id,
      session_epoch: state.saves.session_epoch,
    ),
    kind: character_ask.DeletingMail(mail_ids:),
  )
}

/// The entry the client's inbox lists for a plain mail of the character `sender` in this realm:
/// the values the server chooses (`mail.entry_of`), written out field by field.
pub fn entry(
  mail_id mail_id: Int,
  sender sender: Int,
  subject subject: String,
  body body: String,
  read read: Bool,
) -> MailEntry {
  MailEntry(
    mail_id:,
    sender_type: 0,
    text_value: 0,
    subject:,
    body:,
    subject_text_id: 0,
    body_text_id: 0,
    creature_id: 0,
    cash_on_delivery_type: 1,
    cash_on_delivery_amount: 0,
    gift_amount: 0,
    expiry_days: 0,
    flags: case read {
      True -> 0x2a
      False -> 0x28
    },
    sender_realm_id: realm(),
    sender_character_id: sender,
    attachments: [],
  )
}
