//// The ask table's six kinds for the mail (`character_ask` `FindingMailRecipient`,
//// `SendingMail`, `TakingMail`, `ListingMail`, `OpeningMail` and `DeletingMail`): how each ends when the store
//// gives no answer, when the answer is none the kind asked for, and what an end of the connection
//// does while one is out. Expected values come from these places.
//// - The ask table's own doc: an ask that ends with no answer is `Lost` (reason 8), since a write
////   may have committed and the client never asks again; an answer of another group, from
////   another process or from the map is `NotAsked`, a bug of the server; the end saves the
////   player's place while the ask is out, as it does for any ask of a player in the world.
//// - The inbox read at world entry is lost like a write: the connection ends and the next play
////   reads the rows (the issue's failure table). A read after it is asked again by the mail timer
////   (`mail_time_rule_test`), as a settle can be repeated.

import genesis_prime/character/character_ask.{
  Answered, Ended, EndedBeforeAnswer, Lost, Mapped, Misdirected, NoAnswerInTime,
  NotAsked, NotRunning, ReadStore, StoppedWaiting,
}
import genesis_prime/character/mail/mail
import genesis_prime/map/message as map_message
import genesis_prime/platform/store/store
import gleam/list
import gleam/option.{None}
import gleam/string
import support/facts_support
import tools/owned_test

fn a_draft() -> mail.Draft {
  mail.Draft(
    recipient_name: "Zed Qu",
    subject: "Hi",
    body: "Hello",
    delivery_speed: 0,
    gift_credits: 0,
    cod_credits: 0,
    items: [],
  )
}

/// The six kinds, each with what it is called in a line and the answer of the group it reads
/// and the reading that answer makes.
fn kinds() -> List(
  #(String, character_ask.Kind, store.Answer, character_ask.Reading),
) {
  let draft = a_draft()
  let parcel =
    mail.Parcel(
      draft:,
      recipient: store.character_id(number: 42),
      cost: 50,
      delay_seconds: 0,
    )
  let take = mail.CreditsTake(mail_id: 7, gift_credits: 5)
  let listing = mail.PlayBegins(own_realm: 1)
  let facts = facts_support.none()
  let friendships = store.CharacterNotFound
  let mail_answer = store.MailRemoved(mail_ids: [7])
  [
    #(
      "the find of the recipient",
      character_ask.FindingMailRecipient(draft:, facts:, seq: 1),
      store.ForFriendships(answer: friendships),
      character_ask.ForMail(character_ask.ReadMailRecipient(
        draft:,
        facts:,
        seq: 1,
        answer: friendships,
      )),
    ),
    #(
      "the send",
      character_ask.SendingMail(parcel:, facts:, seq: 1),
      store.ForMail(answer: mail_answer),
      character_ask.ForMail(character_ask.ReadMailSent(
        parcel:,
        facts:,
        seq: 1,
        answer: mail_answer,
      )),
    ),
    #(
      "the take",
      character_ask.TakingMail(take:, facts:, seq: 1),
      store.ForMail(answer: mail_answer),
      character_ask.ForMail(character_ask.ReadMailTaken(
        take:,
        facts:,
        seq: 1,
        answer: mail_answer,
      )),
    ),
    #(
      "the inbox read at entry",
      character_ask.ListingMail(listing:),
      store.ForMail(answer: mail_answer),
      character_ask.ForMail(character_ask.ReadMailListed(
        listing:,
        answer: mail_answer,
      )),
    ),
    #(
      "the open",
      character_ask.OpeningMail(seq: 1),
      store.ForMail(answer: mail_answer),
      character_ask.ForMail(character_ask.ReadMailOpened(
        seq: 1,
        answer: mail_answer,
      )),
    ),
    #(
      "the delete",
      character_ask.DeletingMail(mail_ids: [7], seq: 1),
      store.ForMail(answer: mail_answer),
      character_ask.ForMail(character_ask.ReadMailDeleted(
        mail_ids: [7],
        seq: 1,
        answer: mail_answer,
      )),
    ),
  ]
}

pub fn character_ask_mail_lost_test() -> Nil {
  use <- owned_test.run(10_000)
  let lost = [
    #(
      "the store unavailable",
      Answered(answer: store.Unavailable),
      "unavailable",
    ),
    #("the store not running", NotRunning, "not running"),
    #(
      "the store ended before it answered",
      EndedBeforeAnswer,
      "ended before it answered",
    ),
    #("no answer in time", NoAnswerInTime, "no answer in time"),
  ]
  list.each(kinds(), fn(kind_row) {
    let #(which, kind, right, reading) = kind_row
    list.each(lost, fn(row) {
      let #(name, outcome, cause) = row
      let as_well = which <> ", " <> name
      let assert Ended(Lost(text:)) = character_ask.next(kind:, outcome:)
        as { as_well <> ": is lost" }
      assert string.contains(text, cause)
        as { as_well <> ": the line says what went wrong" }
      assert string.contains(text, "mail")
        as { as_well <> ": and that it was a mail ask" }
    })
    // An answer of a group the kind did not ask, from the map or from another process, is a bug of
    // the server. The find asks the friendships, so an answer of the mail is wrong for it, and the
    // other five ask the mail.
    let wrong_group = case right {
      store.ForMail(..) ->
        Answered(answer: store.ForFriendships(answer: store.CharacterNotFound))
      _ ->
        Answered(answer: store.ForMail(answer: store.MailRemoved(mail_ids: [])))
    }
    let not_asked = [
      #("an answer of the other group", wrong_group),
      #(
        "an answer of the info",
        Answered(answer: store.ForInfo(store.InfoNotFound)),
      ),
      #(
        "an answer of the items",
        Answered(answer: store.ForItems(store.ItemsSaved)),
      ),
      #("an answer of the map", Mapped(answer: map_message.Left)),
      #("an answer of another process", Misdirected),
    ]
    list.each(not_asked, fn(row) {
      let #(name, outcome) = row
      let assert Ended(NotAsked(..)) = character_ask.next(kind:, outcome:)
        as { which <> ", " <> name <> ": is none the ask asked for" }
      Nil
    })
    // The right group is read with the kind's own data.
    let assert ReadStore(reading: read) =
      character_ask.next(kind:, outcome: Answered(answer: right))
      as { which <> ": an answer of its group is read" }
    assert read == reading
      as { which <> ": the reading holds the kind's data and the answer" }
    assert character_ask.next(kind:, outcome: StoppedWaiting)
      == character_ask.Ended(character_ask.Stopped)
      as { which <> ": a stop ends the wait" }
    assert character_ask.end_saves(kind:)
      as { which <> ": the end of the connection saves the place" }
    assert character_ask.saved_then(kind:) == None
      as { which <> ": the ask is no save of the place" }
  })
}
