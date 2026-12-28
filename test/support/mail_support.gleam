//// What the tests of the mail share (`mail_send_rule_test`, `mail_text_rule_test`,
//// `mail_inbox_rule_test`, `mail_goods_rule_test`, `game_connection_mail_test`): the client's mail
//// messages as the unit forwards them with its facts, the mailbox those facts can hold, the asks
//// the rule makes, the answers of the store, and the frames the server writes read back into
//// their fields.
//// Expected values come from `opcode.0x168`, `opcode.0x122`, `opcode.0x11e`, `opcode.0x5a2`,
//// `opcode.0x5a3`, `opcode.0x5a7` and `opcode.0x919` (the layouts the generated codecs hold) and
//// from the tests' own choices, which each test names.

import bots/bot_frames
import bots/mail_bot
import character/world_entry_support
import genesis_prime/character/character.{type State}
import genesis_prime/character/character_ask.{Answered}
import genesis_prime/character/character_name
import genesis_prime/character/character_out.{type Out, Ask, AskMap}
import genesis_prime/character/character_rule
import genesis_prime/character/character_settings.{type Rules}
import genesis_prime/character/intent/character as intent_character
import genesis_prime/character/item/currency
import genesis_prime/character/mail/mail
import genesis_prime/character/message as character_message
import genesis_prime/data/message/currency_changed
import genesis_prime/data/message/currency_gained
import genesis_prime/data/message/float32
import genesis_prime/data/message/mail_deleted
import genesis_prime/data/message/mail_entry.{type MailEntry, MailEntry}
import genesis_prime/data/message/mail_inbox
import genesis_prime/data/message/mail_item_result
import genesis_prime/data/message/mail_result
import genesis_prime/data/message/mail_send.{type MailSend, MailSend}
import genesis_prime/data/table/game_formula
import genesis_prime/data/table/id.{Creature2Id, GameFormulaId, Item2Id}
import genesis_prime/data/world/start_place
import genesis_prime/link/message as link_message
import genesis_prime/platform/socket/frame.{type Frame}
import genesis_prime/platform/store/store.{MailedItem}
import genesis_prime/shared/creature/creature_combat.{Hostile}
import genesis_prime/shared/item/gear
import genesis_prime/shared/unit/unit_facts.{type Facts}
import genesis_prime/unit/message as unit_message
import gleam/dict
import gleam/list
import gleam/option.{None, Some}
import support/character_rule_driver_support as driver
import support/character_tables
import support/facts_support
import support/game_connection_support
import support/vendor_support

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

/// A Creature2 row of creation type 12, a mailbox.
pub const mailbox_creature = 10_956

/// The unit id of the mailbox in the facts these tests build.
pub const mailbox_unit = 9001

/// A shown static object of the Creature2 row `creature_id`, its edge 0.8 m from its centre,
/// `distance` metres east of where the facts' player stands, Hostile to both factions or to
/// neither.
pub fn object_at(
  creature_id creature_id: Int,
  distance distance: Float,
  hostile hostile: Bool,
) -> unit_facts.Fact {
  let at = game_connection_support.entry_place()
  unit_facts.Object(talkable: unit_facts.Talkable(
    creature_id: Creature2Id(creature_id),
    faction_id: 0,
    checklist_index: 0,
    place: game_connection_support.standing_at(
      x: start_place.x(at) +. distance,
      y: start_place.y(at),
      z: start_place.z(at),
    ),
    hit_radius: 0.8,
    alive: True,
    hostile_to: Hostile(exile: hostile, dominion: hostile),
    held: [],
    event_talk: False,
  ))
}

/// The facts of a player who sees the one object `fact` as the unit `mailbox_unit`.
pub fn seeing(fact fact: unit_facts.Fact) -> Facts {
  unit_facts.Facts(
    ..facts_support.none(),
    units: dict.from_list([#(mailbox_unit, fact)]),
  )
}

/// The facts of a player five metres from a mailbox.
pub fn at_mailbox() -> Facts {
  seeing(object_at(creature_id: mailbox_creature, distance: 5.0, hostile: False))
}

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

/// The client's send to the recipient that carries `gift` credits and the items `guids` from the
/// mailbox of the unit id `mailbox`.
pub fn goods(
  gift gift: Int,
  guids guids: List(Int),
  mailbox mailbox: Int,
) -> MailSend {
  MailSend(
    ..plain(subject: "Hello", body: "A line", speed: 0),
    gift_amount: gift,
    mailbox_unit_id: mailbox,
    item_ids: mail_bot.item_ids(guids:),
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
    gift_credits: message.gift_amount,
    cod_credits: message.cash_on_delivery_amount,
    items: [],
  )
}

/// The rule's step on the client's request `asked`, forwarded with no unit in the facts and
/// numbered 1.
pub fn taken(
  state state: State,
  rules rules: Rules,
  asked asked: mail.Asked,
) -> #(State, List(Out)) {
  taken_seeing(state:, rules:, facts: facts_support.none(), asked:)
}

/// The rule's step on the client's request `asked`, forwarded with `facts` and numbered 1.
pub fn taken_seeing(
  state state: State,
  rules rules: Rules,
  facts facts: Facts,
  asked asked: mail.Asked,
) -> #(State, List(Out)) {
  character_rule.step(
    state:,
    rules:,
    now: world_entry_support.now(),
    message: character_message.Forwarded(
      seq: 1,
      intent: intent_character.Mail(asked:),
      facts:,
    ),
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
    account_id: store.AccountId(8),
    name: recipient,
    faction_id: 166,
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
  assert held.asking == Some(finding_kind(message:))
    as "the character holds the find as the ask in flight"
  held
}

/// The ask for the find of the recipient of `message`.
pub fn find_ask(message message: MailSend) -> Out {
  Ask(
    request: store.Friendships(
      request: store.FindCharacterByName(folded_name: character_name.fold(
        name: message.recipient_name,
      )),
    ),
    kind: finding_kind(message:),
  )
}

/// The find in flight of the send `message` the client sent with `taken`.
fn finding_kind(message message: MailSend) -> character_ask.Kind {
  character_ask.FindingMailRecipient(
    draft: draft(message:),
    facts: facts_support.none(),
    seq: 1,
  )
}

/// The ask that saves the plain mail `message` for the character `recipient_id` from the
/// character `state` holds under `rules`, with the cost taken from the credits it holds: due at
/// once and running out in 30 days.
pub fn save_ask(
  state state: State,
  rules rules: Rules,
  message message: MailSend,
  recipient_id recipient_id: Int,
) -> Out {
  let draft = draft(message:)
  let recipient = store.character_id(number: recipient_id)
  Ask(
    request: store.Mail(request: store.SendMail(
      account_id: rules.account_id,
      character_id: state.character_id,
      session_epoch: state.saves.session_epoch,
      recipient_id: recipient,
      credits_held: credits(state:),
      cost: cost(),
      gift_credits: message.gift_amount,
      cod_credits: 0,
      items: [],
      subject: message.subject,
      body: message.body,
      deliver_after_seconds: 0,
      expire_after_days: 30,
      inbox_cap: 200,
    )),
    kind: character_ask.SendingMail(
      parcel: mail.Parcel(draft:, recipient:, cost: cost(), delay_seconds: 0),
      facts: facts_support.none(),
      seq: 1,
    ),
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

/// The frames the outs write: to the link at once, ahead of a copy of the items to the unit, and
/// with the settling of the client's intent, in that order.
pub fn written(outs outs: List(Out)) -> List(Frame) {
  list.flat_map(outs, fn(out) {
    case out {
      character_out.ToLink(link_message.Frames(frames:)) -> frames
      character_out.ToLink(link_message.Settled(frames:, ..)) -> frames
      character_out.ToUnit(unit_message.Copy(before:, ..)) -> before
      _ -> []
    }
  })
}

/// The number of each intent the outs settle, in order.
pub fn settled(outs outs: List(Out)) -> List(Int) {
  list.filter_map(outs, fn(out) {
    case out {
      character_out.ToLink(link_message.Settled(seq:, ..)) -> Ok(seq)
      _ -> Error(Nil)
    }
  })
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

/// The amount of each 0x00DD the outs write, in order.
pub fn credit_gains_of(outs outs: List(Out)) -> List(Int) {
  list.map(
    bot_frames.decoded(
      written(outs:),
      currency_gained.message_id,
      currency_gained.decode,
    ),
    fn(sent) { sent.amount },
  )
}

/// A stored mail of the character `sender`, as the store lists it.
pub fn stored(
  mail_id mail_id: Int,
  sender sender: Int,
  subject subject: String,
  body body: String,
  read read: Bool,
) -> store.StoredMail {
  store.StoredMail(
    mail_id:,
    sender_id: Some(sender),
    subject:,
    body:,
    read:,
    gift_credits: 0,
    cod_credits: 0,
    returnable: False,
    kind: store.Written,
    expires_in_ms: None,
    items: [],
  )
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
    kind: character_ask.OpeningMail(seq: 1),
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
    kind: character_ask.DeletingMail(mail_ids:, seq: 1),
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
    gift_currency_type: 1,
    gift_amount: 0,
    cash_on_delivery_amount: 0,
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

/// `entry` as the store lists a mail a player sent with no goods: it may be returned and runs
/// out, so neither flag of a mail that stays is set.
pub fn sent_entry(
  mail_id mail_id: Int,
  sender sender: Int,
  subject subject: String,
  body body: String,
  read read: Bool,
) -> MailEntry {
  let flags = case read {
    True -> 0x2
    False -> 0
  }
  MailEntry(..entry(mail_id:, sender:, subject:, body:, read:), flags:)
}

/// These mails of a real store with their days left set to 0, so that a test can compare whole
/// entries. Each must have the 30 days of a new mail less the test's own time.
pub fn month_checked(mails mails: List(MailEntry)) -> List(MailEntry) {
  list.map(mails, fn(mail) {
    assert mail.expiry_days > float32.to_bits(value: 29.9)
      && mail.expiry_days <= float32.to_bits(value: 30.0)
      as "a new mail has 30 days to run"
    MailEntry(..mail, expiry_days: 0)
  })
}

/// A mail the client holds that asks nothing for its goods and may be returned.
pub fn held(
  mail_id mail_id: Int,
  gift_credits gift_credits: Int,
  items items: List(store.MailedItem),
) -> mail.Held {
  mail.Held(mail_id:, gift_credits:, cod_credits: 0, returnable: True, items:)
}

/// The answer of a settle that lists `mails`, takes none from the inbox and has no next moment.
pub fn due(mails mails: List(store.StoredMail)) -> store.MailAnswer {
  store.DueMail(mails:, gone: [], next_in_ms: None, destroyed: [])
}

/// The faction of the tests' sender, Dominion.
pub const own_faction = 166

/// One of the Item2 row in the bag slot `bag_index`.
pub fn item(
  guid guid: Int,
  item2_id item2_id: Int,
  bag_index bag_index: Int,
) -> store.HeldItem {
  vendor_support.in_bag(guid:, item2_id:, index: bag_index, count: 1)
}

/// One of the Item2 row as a mail holds it.
pub fn mailed(guid guid: Int, item2_id item2_id: Int) -> store.MailedItem {
  MailedItem(
    item_guid: guid,
    item2_id: Item2Id(item2_id),
    stack_count: 1,
    words: store.plain_words,
  )
}

/// A medic holding `credits` and `items`.
pub fn a_sender(
  credits credits: Int,
  items items: List(store.HeldItem),
) -> #(State, Rules) {
  let #(state, rules) = a_player(credits:)
  #(character.State(..state, items:), rules)
}

/// A medic holding `credits` and `items` whose client was listed the mails `mails`.
pub fn a_receiver(
  credits credits: Int,
  items items: List(store.HeldItem),
  mails mails: List(mail.Held),
) -> #(State, Rules) {
  let #(state, rules) = a_sender(credits:, items:)
  // World entry gave the unit this gear: without it, the first answer would wait for the unit.
  let worn =
    gear.of_items(tables: rules.tables, items:, level: state.loaded.level)
  let listed = mail.Listed(own_realm: realm(), mails:)
  #(character.State(..state, gear: worn, mail: listed), rules)
}

/// The rule's step on the send `message` beside a mailbox.
pub fn sent_at_mailbox(
  state state: State,
  rules rules: Rules,
  message message: mail_send.MailSend,
) -> #(State, List(Out)) {
  taken_seeing(state:, rules:, facts: at_mailbox(), asked: mail.Sends(message:))
}

/// Whether the step asked the store to find the recipient.
pub fn finds(state state: State) -> Bool {
  case state.asking {
    Some(character_ask.FindingMailRecipient(..)) -> True
    _ -> False
  }
}

/// The answer of a find that found another character, of the account `account` and the faction
/// `faction`.
pub fn recipient_of(
  account account: Int,
  faction faction: Int,
) -> store.FriendshipsAnswer {
  store.CharacterFound(
    character_id: store.character_id(number: recipient_number),
    account_id: store.AccountId(account),
    name: recipient,
    faction_id: faction,
  )
}

/// The send `message` at a mailbox as far as the rule carries it before the store's write: the
/// state and outs of the step that decided it, the take itself or the answer of the find.
pub fn decided(
  state state: State,
  rules rules: Rules,
  message message: mail_send.MailSend,
  account account: Int,
) -> #(State, List(Out)) {
  decided_for(state:, rules:, message:, account:, faction: own_faction)
}

/// `decided` for a recipient of the faction `faction`.
pub fn decided_for(
  state state: State,
  rules rules: Rules,
  message message: mail_send.MailSend,
  account account: Int,
  faction faction: Int,
) -> #(State, List(Out)) {
  let #(held, outs) = sent_at_mailbox(state:, rules:, message:)
  case finds(state: held) {
    False -> #(held, outs)
    True ->
      found_answered(
        state: held,
        rules:,
        answer: recipient_of(account:, faction:),
      )
  }
}

/// Whether the outs ask the store to save a mail.
pub fn saves(outs outs: List(Out)) -> Bool {
  list.any(outs, fn(out) {
    case out {
      Ask(request: store.Mail(request: store.SendMail(..)), ..) -> True
      _ -> False
    }
  })
}

/// Whether the outs ask the store anything of the mail, such as the inbox's list.
pub fn asks_the_mail(outs outs: List(Out)) -> Bool {
  list.any(outs, fn(out) {
    case out {
      Ask(request: store.Mail(..), ..) -> True
      _ -> False
    }
  })
}

/// Each 0x05A8 the outs write, as the mail, the result and the position, in order.
pub fn item_results(outs outs: List(Out)) -> List(#(Int, Int, Int)) {
  list.map(
    bot_frames.decoded(
      written(outs:),
      mail_item_result.message_id,
      mail_item_result.decode,
    ),
    fn(sent) { #(sent.mail_id, sent.result, sent.position) },
  )
}
