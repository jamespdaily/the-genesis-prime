//// A page for the tests of a process that keeps pages: a process of its own,
//// since such a process monitors the process that owns a page's subject.

import gleam/erlang/process.{type Pid, type Subject}
import gleam/json
import gleam/string
import lustre/server_component
import tools/open_wait

/// A page: it hands the test the subject it owns and forwards what that subject
/// is sent to `seen`. The pid is the page's, to end it as a closed tab ends.
pub fn a_page(seen: Subject(item)) -> #(Pid, Subject(item)) {
  let handed = process.new_subject()
  let page =
    process.spawn_unlinked(fn() {
      let mine = process.new_subject()
      process.send(handed, mine)
      forward(from: mine, to: seen)
    })
  #(page, open_wait.received(from: handed, what: "the page's subject"))
}

fn forward(from from: Subject(item), to to: Subject(item)) -> Nil {
  process.send(to, process.receive_forever(from))
  forward(from:, to:)
}

/// Reads what a page's runtime sends its client until a message holds `text`:
/// the message as the websocket would send it, as JSON.
pub fn read_until(
  client: Subject(server_component.ClientMessage(message)),
  text: String,
) -> Nil {
  let _sent = read_through(client, text)
  Nil
}

/// Reads what a page's runtime sends its client until a message holds `text`,
/// and gives every message it read, the last one the one that holds it, each as
/// the websocket would send it: for a test that must also see what the page
/// showed on the way.
pub fn read_through(
  client: Subject(server_component.ClientMessage(message)),
  text: String,
) -> List(String) {
  let message =
    open_wait.received(
      from: client,
      what: "a message of the page's runtime holding " <> text,
    )
  let sent = json.to_string(server_component.client_message_to_json(message))
  case string.contains(sent, text) {
    True -> [sent]
    False -> [sent, ..read_through(client, text)]
  }
}
