//// The host's delivery of what the rest sent the link (`genesis_prime/connection/link_host`),
//// run as the pure function it is: a session and its `to_link` in, the session and the effects out.

import genesis_prime/connection/link_host
import genesis_prime/connection/state.{NotPlaying, Session}
import genesis_prime/link/character_select
import genesis_prime/link/link.{InCharacterSelect}
import genesis_prime/link/message as link_message
import genesis_prime/platform/socket/encrypted_frame.{GameWrapper}
import genesis_prime/platform/socket/exchange.{Continue}
import genesis_prime/platform/socket/frame.{Frame}
import genesis_prime/platform/step/step.{ConnectionId, Now, OwnEffect, Write}
import support/game_connection_support as support
import tools/owned_test

/// The link writes each `Frames` message of the character as it takes it, so the writes
/// come in the order the messages were queued (the module's doc comment: "Delivery is in
/// the order made"): two queued messages give two writes, the first message's first.
pub fn the_link_takes_every_message_queued_for_it_in_one_step_test() -> Nil {
  use <- owned_test.run(10_000)
  let stage =
    InCharacterSelect(holder: support.holder(), select: character_select.new())
  let linking =
    link.staged(
      settings: state.link_settings(support.settings()),
      connection: ConnectionId(1),
      cipher: support.keyed(),
      stage:,
    )
  let first = Frame(0x01AC, <<1>>)
  let second = Frame(0x01AD, <<2>>)
  let session =
    Session(..support.session_in(status: NotPlaying), linking:, to_link: [
      link_message.Frames(frames: [first]),
      link_message.Frames(frames: [second]),
    ])
  let assert Continue(after, effects) =
    link_host.delivered(
      handled: Continue(session, []),
      now: Now(monotonic_ms: 0, filetime: 0),
    )
    as "a step that neither asks nor ends stays a continue"
  assert after.to_link == [] as "every queued message was taken"
  assert effects
    == [
      OwnEffect(
        Write(encrypted_frame.must_wrap(GameWrapper, first, support.keyed())),
      ),
      OwnEffect(
        Write(encrypted_frame.must_wrap(GameWrapper, second, support.keyed())),
      ),
    ]
    as "both messages were written, the first queued first"
}
