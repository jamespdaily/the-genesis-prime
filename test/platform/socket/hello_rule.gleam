//// A tiny connection rule for the shell's and the replay's tests: it greets
//// a client with the server hello and answers each ping with its pong, and
//// nothing else. The login card's rules replace it in the server.

import bots/frame_reader
import genesis_prime/data/message/server_hello.{type ServerHello}
import genesis_prime/platform/socket/frame
import genesis_prime/platform/socket/network_message.{
  Accepted, Answer, Malformed, NotNetwork,
}
import genesis_prime/platform/step/step.{
  type ConnectionInput, type ConnectionStep, Effects, Input, OwnEffect, OwnEvent,
  Stop, Write,
}
import gleam/list
import support/connection_rule_support

/// The rule's settings: the hello it greets each client with.
pub type Settings {
  Settings(hello: ServerHello)
}

/// What the rule keeps between inputs: the hello, and the bytes of a frame
/// not yet whole.
pub type State {
  State(hello: ServerHello, pending: BitArray)
}

/// The rule's first state.
pub fn new(settings: Settings) -> State {
  State(hello: settings.hello, pending: <<>>)
}

/// One input in, the new state and what the shell must do out.
pub fn step(
  state state: State,
  input input: ConnectionInput(Nil, Nil),
) -> #(State, ConnectionStep(Nil)) {
  let Input(event:, ..) = input
  case event {
    OwnEvent(step.Accepted(..)) -> #(
      state,
      Effects([OwnEffect(Write(hello_frame(state)))]),
    )
    OwnEvent(step.Read(bytes:)) ->
      read(state, <<state.pending:bits, bytes:bits>>)
    OwnEvent(step.PeerClosed) | step.Stopping(..) -> #(state, Effects([Stop]))
    OwnEvent(step.ReadFailed(..)) | OwnEvent(step.WriteFailed(..)) -> #(
      state,
      Effects([connection_rule_support.warn("the socket failed"), Stop]),
    )
    OwnEvent(step.Woken(..))
    | step.WatchEnded(..)
    | OwnEvent(step.TimerFired(..))
    | OwnEvent(step.Answered(..)) -> #(
      state,
      Effects([
        connection_rule_support.warn("an input a connection does not take"),
        Stop,
      ]),
    )
  }
}

fn read(state: State, received: BitArray) -> #(State, ConnectionStep(Nil)) {
  let #(frames, rest) = frame_reader.split(received:)
  let answers =
    list.map(frames, fn(found) {
      case network_message.handle(frame: found) {
        Answer(bytes:) -> [OwnEffect(Write(bytes))]
        Accepted -> []
        NotNetwork -> [
          connection_rule_support.warn(
            "a message the hello rule does not answer",
          ),
        ]
        Malformed(..) -> [
          connection_rule_support.warn("a malformed network message"),
          Stop,
        ]
      }
    })
    |> list.flatten
  case rest {
    Ok(pending) -> #(State(..state, pending:), Effects(answers))
    Error(error) -> #(
      State(..state, pending: <<>>),
      Effects(
        list.append(answers, [
          connection_rule_support.warn(frame_problem(error)),
          Stop,
        ]),
      ),
    )
  }
}

fn frame_problem(error: frame.FrameError) -> String {
  case error {
    frame.LengthOverLimit(..) -> "a frame over the size limit"
    frame.LengthBelowHeader(..) -> "a frame shorter than its header"
    frame.ShorterThanHeader(..)
    | frame.LengthDisagrees(..)
    | frame.MessageIdOutOfRange(..) -> "a frame the client never sends"
  }
}

fn hello_frame(state: State) -> BitArray {
  let assert Ok(body) = server_hello.encode(state.hello)
    as "every field of the settings' hello is within its width"
  let assert Ok(bytes) = frame.encode(server_hello.message_id, body)
    as "the hello is far below the size limit"
  bytes
}
