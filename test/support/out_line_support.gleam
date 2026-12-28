//// An out of the character's rule in one short line, so a test compares a whole list of outs.

import genesis_prime/character/character_out.{type Out, ToLink, ToUnit}
import genesis_prime/link/message as link_message
import genesis_prime/platform/socket/frame.{type Frame}
import genesis_prime/unit/message as unit_message
import gleam/int
import gleam/list
import gleam/string

/// The constructor of a value, without its fields.
fn named(value: a) -> String {
  case string.split(string.inspect(value), "(") {
    [name, ..] -> name
    [] -> ""
  }
}

fn ids(frames: List(Frame)) -> String {
  list.map(frames, fn(frame) { "0x" <> int.to_base16(frame.message_id) })
  |> string.join(" ")
}

/// The out's name, what it carries where one name covers several, and the message ids of its
/// frames.
pub fn line(out: Out) -> String {
  case out {
    ToLink(link_message.Frames(frames:)) -> "Frames " <> ids(frames)
    ToLink(link_message.Settled(frames:, ..)) -> "Settled " <> ids(frames)
    ToLink(message) -> "ToLink " <> named(message)
    ToUnit(unit_message.Copy(change:, ..)) -> "Copy " <> named(change)
    ToUnit(message) -> "ToUnit " <> named(message)
    character_out.Ask(kind:, ..) -> "Ask " <> named(kind)
    character_out.Log(level:, ..) -> "Log " <> named(level)
    character_out.Grouped(effect:) -> "Grouped " <> named(effect)
    character_out.Guilded(effect:) -> "Guilded " <> named(effect)
    character_out.Channelled(effect:) -> "Channelled " <> named(effect)
    character_out.Listed(effect:) -> "Listed " <> named(effect)
    other -> named(other)
  }
}
