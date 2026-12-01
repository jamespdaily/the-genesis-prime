//// The look at a mailbox that does not wait (`support/already_there`). Expected
//// values are its doc comments: a message the process sent itself is there; an
//// empty mailbox gives nothing; a failed `message` or `nothing` names its
//// reason; messages come out in the order they reached the mailbox, one
//// sender's in its send order; a look at one subject leaves the mail of another.

import gleam/erlang/process
import gleam/string
import root/ask_support
import support/already_there
import tools/open_wait
import tools/owned_test

/// What a process that runs `work` raised, as text: the process makes its own
/// subjects, since only the process that made a subject can receive from it.
fn panic_text_of(work: fn() -> a) -> String {
  let ended =
    ask_support.ended_running(fn() {
      let _result = work()
      Nil
    })
  ask_support.panic_message(ask_support.raised(ended))
}

pub fn look_gives_a_message_this_process_sent_itself_test() -> Nil {
  use <- owned_test.run(5000)
  let subject = process.new_subject()
  process.send(subject, "hello")
  assert already_there.look(from: subject, because: "this process sent it")
    == Ok("hello")
    as "a message sent by the process itself is there at once"
}

pub fn look_gives_an_error_on_an_empty_subject_test() -> Nil {
  use <- owned_test.run(5000)
  let subject = process.new_subject()
  assert already_there.look(from: subject, because: "nothing was sent")
    == Error(Nil)
    as "an empty subject gives no message"
}

pub fn look_selected_gives_an_error_on_an_empty_selector_and_a_waiting_message_test() -> Nil {
  use <- owned_test.run(5000)
  let subject = process.new_subject()
  let selector = process.new_selector() |> process.select(subject)
  assert already_there.look_selected(
      from: selector,
      because: "nothing was sent",
    )
    == Error(Nil)
    as "an empty selector gives no message"
  process.send(subject, 7)
  assert already_there.look_selected(
      from: selector,
      because: "this process sent it",
    )
    == Ok(7)
    as "a message the selector selects is there at once"
}

pub fn message_returns_the_message_and_names_the_reason_when_none_is_there_test() -> Nil {
  use <- owned_test.run(5000)
  let subject = process.new_subject()
  process.send(subject, "hello")
  assert already_there.message(from: subject, because: "this process sent it")
    == "hello"
    as "message returns the message that is there"
  let text =
    panic_text_of(fn() {
      already_there.message(
        from: process.new_subject(),
        because: "the reason named in the failure",
      )
    })
  assert string.contains(text, "the reason named in the failure")
    as "a message that is not there fails the test naming the reason"
}

pub fn nothing_names_the_reason_and_the_stray_message_when_one_is_there_test() -> Nil {
  use <- owned_test.run(5000)
  already_there.nothing(on: process.new_subject(), because: "nothing was sent")
  let text =
    panic_text_of(fn() {
      let subject = process.new_subject()
      process.send(subject, "the stray message")
      already_there.nothing(
        on: subject,
        because: "the reason named in the failure",
      )
    })
  assert string.contains(text, "the reason named in the failure")
    as "a message that is there fails the test naming the reason"
  assert string.contains(text, "the stray message")
    as "and naming the message that was there"
}

pub fn drained_gives_no_message_on_an_empty_subject_test() -> Nil {
  use <- owned_test.run(5000)
  assert already_there.drained(
      from: process.new_subject(),
      because: "nothing was sent",
    )
    == []
    as "an empty subject drains to no message"
}

pub fn drained_gives_each_message_in_the_order_it_reached_the_mailbox_test() -> Nil {
  use <- owned_test.run(5000)
  let subject = process.new_subject()
  let sender =
    process.spawn_unlinked(fn() {
      process.send(subject, "sender first")
      process.send(subject, "sender second")
    })
  let watched = process.monitor(sender)
  let _down = ask_support.ended(watched:, what: "the sender to end")
  process.send(subject, "this process")
  assert already_there.drained(
      from: subject,
      because: "the sender's end came after its sends, and this process sent last",
    )
    == ["sender first", "sender second", "this process"]
    as "the sender's own two in its send order, then the one that reached the mailbox after its end"
}

pub fn drained_leaves_the_mail_of_another_subject_test() -> Nil {
  use <- owned_test.run(5000)
  let drained = process.new_subject()
  let other = process.new_subject()
  process.send(other, "for the other subject")
  process.send(drained, "for the drained subject")
  assert already_there.drained(from: drained, because: "this process sent it")
    == ["for the drained subject"]
    as "the drained subject gives its own message only"
  assert already_there.look(from: other, because: "this process sent it")
    == Ok("for the other subject")
    as "the other subject's message is still in the mailbox"
}

pub fn message_finds_what_a_sender_sent_before_its_answer_test() -> Nil {
  use <- owned_test.run(5000)
  let news = process.new_subject()
  let answer = process.new_subject()
  let _sender =
    process.spawn(fn() {
      process.send(news, "the news")
      process.send(answer, "the answer")
    })
  let _answered = open_wait.received(from: answer, what: "the sender's answer")
  assert already_there.message(
      from: news,
      because: "the sender sent the news before its answer",
    )
    == "the news"
    as "one sender's earlier message is there once its later one has come"
}
