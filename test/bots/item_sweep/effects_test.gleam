//// How the item sweep reads a recipe the use taught: a 0x085F frame is read with the client's
//// reader (`schematic_learned.decode`), as the other frames the bot reads are, so a body the
//// reader refuses stops the read, since the server wrote it.

import bots/sitting_bot/effects
import genesis_prime/data/message/schematic_learned.{SchematicLearned}
import genesis_prime/platform/socket/frame.{type Frame, Frame}
import gleam/erlang/process
import root/ask_support
import tools/owned_test

const tradeskill = 3

const schematic = 4417

fn learned_frame() -> Frame {
  let assert Ok(body) =
    schematic_learned.encode(SchematicLearned(
      tradeskill_id: tradeskill,
      tradeskill_schematic2_id: schematic,
      field_3: 0,
      field_4: 0,
    ))
    as "0x85F encodes"
  Frame(message_id: schematic_learned.message_id, body:)
}

/// A 0x85F reads as the recipe it teaches, with the tradeskill and the TradeskillSchematic2 id;
/// any other message reads as none; a body the client's reader refuses (one byte short of the
/// message) ends the read with a crash, as a body of the other frames the bot reads does.
pub fn a_0x85f_frame_reads_as_a_learned_recipe_and_a_malformed_body_ends_the_read_test() -> Nil {
  use <- owned_test.run(60_000)
  assert effects.read_schematic(frame: learned_frame())
    == [
      SchematicLearned(
        tradeskill_id: tradeskill,
        tradeskill_schematic2_id: schematic,
        field_3: 0,
        field_4: 0,
      ),
    ]
    as "the frame reads with its two ids"
  assert effects.read_schematic(frame: Frame(message_id: 0x07FE, body: <<>>))
    == []
    as "another message teaches no recipe"
  let Frame(body:, ..) = learned_frame()
  let assert <<short:bytes-size(15), _:bytes>> = body as "the body is 16 bytes"
  let ended =
    ask_support.ended_running(fn() {
      let assert [] =
        effects.read_schematic(frame: Frame(
          message_id: schematic_learned.message_id,
          body: short,
        ))
        as "a short body reads as no recipe"
      Nil
    })
  assert ended != process.Normal
    as "a short body ends the read, it is not skipped"
}
