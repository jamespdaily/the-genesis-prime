//// The character rule's inbox, open and delete of a plain mail: the read of the due rows at world
//// entry and its frames, the open that marks rows read and answers nothing, the delete that
//// answers each id, the notice of a mail that arrived, and the gaps the plain mail states.
//// Expected values come from these places.
//// - `0x1406b33f0.inbox_fields`: the client's inbox merges the mails of a 0x05A3
////   by id and ignores an id it holds, so the server lists every due row and a repeat adds
////   nothing; the entry's values are the server's choices named in `mail.entry_of`.
//// - `opcode.0x5a3`: the 1-bit new-mail flag, the u32 count and the entries; the notice of an
////   arrival is a 0x05A3 with the flag set (the client raises its event only for added mail).
//// - `0x14062b0b0`, `opcode.0x122`: an open sets the read flag in the client and raises `MailRead`
////   locally; the client expects no answer.
//// - `0x14062ad80`, `opcode.0x11e`, `opcode.0x5a7`, `opcode.0x5a2`: a delete is answered with a
////   0x05A7 for each removed id; an id the store did not remove is `Mail_DoesNotExist`, 71, on
////   the action number 5, which is a lead from bezgelor.
//// - `Mail.lua` 775 to 792: the client asks for a confirmation of a delete and checks nothing of
////   the read state.
//// - The size of 20 mails to a frame is the server's guess: the client holds no limit.

import character/world_entry_support
import genesis_prime/character/character.{type State}
import genesis_prime/character/character_ask
import genesis_prime/character/character_rule.{Ask}
import genesis_prime/character/mail/mail
import genesis_prime/character/message as character_message
import genesis_prime/data/message/mail_delete.{MailDelete}
import genesis_prime/data/message/mail_entry.{type MailEntry}
import genesis_prime/data/message/mail_open.{MailOpen}
import genesis_prime/platform/store/store
import genesis_prime/shared/chat/chat_tell
import gleam/int
import gleam/list
import gleam/option.{None, Some}
import gleam/string
import support/mail_support as support
import tools/coverage/gaps
import tools/owned_test
import unitest

const does_not_exist = 71

const purse = 500

/// The character's step on the world entry's read of the mail.
fn entered(
  state state: State,
  rules rules: character_rule.Rules,
) -> #(State, List(character_rule.Out)) {
  character_rule.step(
    state:,
    rules:,
    now: world_entry_support.now(),
    message: character_message.MailEntered(own_realm: support.realm()),
  )
}

/// The rows the store lists, the sender's id 77 in each, `count` of them, ids from 1 up; every
/// third is read.
fn rows(count count: Int) -> List(store.StoredMail) {
  list.index_map(list.repeat(Nil, count), fn(_, index) {
    let id = index + 1
    support.stored(
      mail_id: id,
      sender: 77,
      subject: "Subject " <> int.to_string(id),
      body: "Body " <> int.to_string(id),
      read: id % 3 == 0,
    )
  })
}

fn entries_of(rows rows: List(store.StoredMail)) -> List(MailEntry) {
  list.map(rows, fn(row) {
    support.entry(
      mail_id: row.mail_id,
      sender: 77,
      subject: row.subject,
      body: row.body,
      read: row.read,
    )
  })
}

// ---- 1. the inbox ----

pub fn mail_rule_inbox_lists_every_due_row_test() -> Nil {
  use <- owned_test.run(10_000)
  let #(state, rules) = support.a_player(credits: purse)
  let #(held, outs) = entered(state:, rules:)
  assert outs
    == [
      Ask(
        request: store.Mail(request: store.ListDueMail(
          character_id: state.character_id,
        )),
        kind: character_ask.ListingMail(own_realm: support.realm()),
      ),
    ]
    as "the entry asks the store for the rows due for the character, and nothing else"
  assert held.asking
    == Some(character_ask.ListingMail(own_realm: support.realm()))
    as "the character holds the read as the ask in flight"
  // Three rows, a read one among them: one frame, the new-mail flag clear, each row's read flag.
  let few = rows(count: 3)
  let #(done, outs) =
    support.mail_answered(
      state: held,
      rules:,
      answer: store.DueMail(mails: few),
    )
  assert done.asking == None as "the read is answered"
  assert support.asks_nothing(outs:) as "nothing more is asked"
  let assert [inbox] = support.inboxes_of(outs:)
  assert inbox.new_mail == 0
    as "the entry's frame is not a notice of a new mail"
  assert inbox.mails == entries_of(rows: few)
    as "each due row is listed, with the read flag 0x2 on the read one and 0x8 and 0x20 on all"
  // Forty-five rows: frames of at most 20, in order, the flag clear in each.
  let many = rows(count: 45)
  let #(_, outs) =
    support.mail_answered(
      state: held,
      rules:,
      answer: store.DueMail(mails: many),
    )
  let inboxes = support.inboxes_of(outs:)
  assert list.map(inboxes, fn(inbox) { list.length(inbox.mails) })
    == [20, 20, 5]
    as "45 mails are 3 frames of 20, 20 and 5"
  assert list.all(inboxes, fn(inbox) { inbox.new_mail == 0 })
    as "no frame of the entry sets the new-mail flag"
  assert support.mails_of(outs:) == entries_of(rows: many)
    as "the frames hold every row once, in the order the store listed them"
  // No row: nothing is sent.
  let #(_, outs) =
    support.mail_answered(state: held, rules:, answer: store.DueMail(mails: []))
  assert support.written(outs:) == [] as "an empty inbox sends no frame"
}

// ---- 2. the open ----

pub fn mail_rule_open_asks_the_store_and_sends_nothing_test() -> Nil {
  use <- owned_test.run(10_000)
  let #(state, rules) = support.a_player(credits: purse)
  let #(held, outs) =
    support.taken(
      state:,
      rules:,
      asked: mail.Opens(message: MailOpen(mail_ids: [3, 5])),
    )
  assert outs == [support.open_ask(state:, rules:, mail_ids: [3, 5])]
    as "an open asks the store to mark the ids read, for this character, and nothing else"
  assert held.asking == Some(character_ask.OpeningMail)
    as "the character holds the open as the ask in flight"
  let #(done, outs) =
    support.mail_answered(
      state: held,
      rules:,
      answer: store.MailMarked(mail_ids: [3, 5]),
    )
  assert done.asking == None as "the open is answered"
  assert support.written(outs:) == []
    as "the client expects no answer to an open, so none is sent"
  assert support.asks_nothing(outs:) as "nothing more is asked"
  // An open of no id asks nothing.
  let #(same, outs) =
    support.taken(
      state:,
      rules:,
      asked: mail.Opens(message: MailOpen(mail_ids: [])),
    )
  assert outs == [] as "an open of no id does nothing"
  assert same == state as "an open of no id leaves the character as it was"
}

// ---- 3. the delete ----

pub fn mail_rule_delete_answers_5a7_per_removed_id_and_71_per_missing_test() -> Nil {
  use <- owned_test.run(10_000)
  let #(state, rules) = support.a_player(credits: purse)
  let ids = [3, 5, 8]
  let #(held, outs) =
    support.taken(
      state:,
      rules:,
      asked: mail.Deletes(message: MailDelete(mail_ids: ids)),
    )
  // The ask carries the character the state holds, so another character's id is never the
  // store's own.
  assert outs == [support.delete_ask(state:, rules:, mail_ids: ids)]
    as "a delete asks the store to remove the ids of this character, and nothing else"
  assert held.asking == Some(character_ask.DeletingMail(mail_ids: ids))
    as "the character holds the delete as the ask in flight"
  // The store removed 3 and 8: each gets a 0x05A7, and 5 gets result 71.
  let #(done, outs) =
    support.mail_answered(
      state: held,
      rules:,
      answer: store.MailRemoved(mail_ids: [3, 8]),
    )
  assert done.asking == None as "the delete is answered"
  assert support.deleted_of(outs:) == [3, 8]
    as "each removed id gets one 0x05A7"
  assert support.results_of(outs:)
    == [#(support.delete_action, 5, does_not_exist)]
    as "an id the store did not remove gets Mail_DoesNotExist, 71, with its own id"
  // All removed: no result. None removed: a result for each.
  let #(_, outs) =
    support.mail_answered(
      state: held,
      rules:,
      answer: store.MailRemoved(mail_ids: ids),
    )
  assert support.deleted_of(outs:) == ids && support.results_of(outs:) == []
    as "every id removed gives a 0x05A7 for each and no result"
  let #(_, outs) =
    support.mail_answered(
      state: held,
      rules:,
      answer: store.MailRemoved(mail_ids: []),
    )
  assert support.deleted_of(outs:) == []
    && support.result_numbers(outs:)
    == [does_not_exist, does_not_exist, does_not_exist]
    as "no id removed gives a result 71 for each"
}

pub fn mail_rule_delete_unread_mail_is_allowed_test() -> Nil {
  use <- owned_test.run(10_000)
  let #(state, rules) = support.a_player(credits: purse)
  // The inbox lists an unread mail; its delete is asked and answered like a read one's: the
  // client's delete asks only for a confirmation (`Mail.lua` 775 to 792).
  let unread =
    support.stored(mail_id: 4, sender: 77, subject: "S", body: "B", read: False)
  let #(held, _) = entered(state:, rules:)
  let #(listed, outs) =
    support.mail_answered(
      state: held,
      rules:,
      answer: store.DueMail(mails: [unread]),
    )
  let assert [inbox] = support.inboxes_of(outs:)
  let assert [entry] = inbox.mails
  assert entry.flags == 0x28 as "the mail is listed unread"
  let #(held, outs) =
    support.taken(
      state: listed,
      rules:,
      asked: mail.Deletes(message: MailDelete(mail_ids: [4])),
    )
  assert outs == [support.delete_ask(state:, rules:, mail_ids: [4])]
    as "the delete of an unread mail is asked"
  let #(_, outs) =
    support.mail_answered(
      state: held,
      rules:,
      answer: store.MailRemoved(mail_ids: [4]),
    )
  assert support.deleted_of(outs:) == [4] as "the unread mail's delete is told"
}

// ---- 4. the notice ----

pub fn mail_rule_notice_sends_one_5a3_with_the_new_flag_test() -> Nil {
  use <- owned_test.run(10_000)
  let #(state, rules) = support.a_player(credits: purse)
  let entry =
    support.entry(
      mail_id: 9,
      sender: 77,
      subject: "Hi",
      body: "There",
      read: False,
    )
  let #(held, outs) =
    character_rule.step(
      state:,
      rules:,
      now: world_entry_support.now(),
      message: character_message.Told(tell: chat_tell.MailArrived(mail: entry)),
    )
  let assert [inbox] = support.inboxes_of(outs:)
  assert inbox.new_mail == 1 as "the notice sets the new-mail flag"
  assert inbox.mails == [entry] as "the notice carries the one mail"
  assert list.length(support.written(outs:)) == 1 as "one frame is written"
  assert support.asks_nothing(outs:) as "no ask is made"
  assert held == state
    as "the character holds no set of the ids it listed: the client merges by id"
  // The same mail told twice is two frames the client merges to one.
  let #(_, again) =
    character_rule.step(
      state: held,
      rules:,
      now: world_entry_support.now(),
      message: character_message.Told(tell: chat_tell.MailArrived(mail: entry)),
    )
  assert support.mails_of(outs: again) == [entry]
    as "a repeat is told like the first"
}

// ---- 5. the gaps ----

pub fn mail_rule_gaps_list_what_is_not_built_test() -> Nil {
  use <- owned_test.run(10_000)
  use <- unitest.tags(["registry", "coverage", "gaps"])
  let entries = mail.gaps()
  assert entries != [] as "the plain mail states what it does not carry"
  let text = string.join(list.map(entries, fn(entry) { entry.missing }), "\n")
  list.each(
    [
      "gift", "cash on delivery", "attachment", "return", "expir", "cap",
      "ignore", "faction", "sort", "timed",
    ],
    fn(words) {
      assert string.contains(text, words)
        as { "the gaps name " <> words <> ": " <> text }
    },
  )
  assert gaps.breaches(entries:) == []
    as "no sentence holds a change-log word and every entry is whole"
  // The coverage measure prints each entry.
  let printed = list.map(gaps.registry(), fn(entry) { entry.missing })
  list.each(entries, fn(entry) {
    assert list.contains(printed, entry.missing)
      as { "the coverage measure prints: " <> entry.missing }
  })
}
