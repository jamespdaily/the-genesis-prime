//// The unit's copy of the player's shown title (`copies.take`, `copy.applied` with
//// `TitleChanged`). Expected values come from these places.
//// - `opcode.0x189`: the client shows a unit's title only from this message ({unit id, title
////   id}), so the unit writes one to its own client when it takes the copy, then tells the map
////   to relay the news to each viewer (`look.gleam` writes the frame first and then
////   broadcasts, as the look does).
//// - `copies.take`: a copy is applied only above the held revision of its kind; the unit
////   crashes at a stale one by design (`copy.applied`), so no test drops one silently.
//// - The value lives in the unit's own record (`state.unit.title_id`), as the level does, so a
////   viewer that enters later and the ghost are created with it (`appearance_at`).
//// - A choice made while the player is dead is shown at once on the body unit (marked guess 2):
////   the 0x189 names the body's id, never `ghost_unit_id` of it, and nothing is addressed to
////   the ghost.

import genesis_prime/platform/socket/frame.{type Frame}
import genesis_prime/shared/unit/copy
import genesis_prime/shared/unit/unit_id_range
import genesis_prime/shared/unit/unit_news
import genesis_prime/unit/message as unit_message
import genesis_prime/unit/out as unit_out
import genesis_prime/unit/player/copies.{Applied, Stale}
import genesis_prime/unit/sight/frames as connection_frames
import genesis_prime/unit/state as unit_state
import genesis_prime/unit/tell as unit_tell
import gleam/list
import root/unit_take_support
import support/path_change_support as path_support
import tools/owned_test
import unit/life/player_life_support

fn told_title(
  unit unit: unit_state.State,
  revision revision: Int,
  title_id title_id: Int,
) -> #(unit_state.State, List(unit_out.Out)) {
  path_support.copy_taken(
    unit:,
    unit_settings: unit_take_support.the_unit_settings(),
    message: unit_message.Copy(
      from: unit.character,
      revision:,
      change: copy.TitleChanged(title_id:),
      before: [],
    ),
  )
}

fn written(outs outs: List(unit_out.Out)) -> List(Frame) {
  list.filter_map(outs, fn(out) {
    case out {
      unit_out.Write(frame) -> Ok(frame)
      _ -> Error(Nil)
    }
  })
}

pub fn a_title_copy_at_or_below_the_held_revision_is_stale_test() -> Nil {
  use <- owned_test.run(60_000)
  let held = unit_take_support.entered().copies
  let change = copy.TitleChanged(title_id: 3)
  // A revision above the held one is applied: only the title's revision moves.
  let assert Applied(copies:, change: applied, corrections: []) =
    copies.take(copies: held, revision: 1, change:)
    as "revision 1 is above the held 0"
  assert applied == change as "the change is handed back to be written"
  assert copies.revisions == copy.Revisions(..held.revisions, title: 1)
    as "the title's revision is 1 and the other six revisions are untouched"
  assert copies == copies.Copies(..held, revisions: copies.revisions)
    as "nothing else of the copies changed"
  // The revision held and the revisions below it are stale, with the held one named.
  let assert Applied(copies: at_three, ..) =
    copies.take(copies: held, revision: 3, change:)
  assert copies.take(copies: at_three, revision: 3, change:) == Stale(held: 3)
    as "a revision equal to the held one is stale"
  assert copies.take(copies: at_three, revision: 2, change:) == Stale(held: 3)
    as "a revision below the held one is stale"
  assert copies.take(copies: at_three, revision: 0, change:) == Stale(held: 3)
    as "revision 0 is stale"
  let assert Applied(copies: at_four, ..) =
    copies.take(copies: at_three, revision: 4, change:)
  assert at_four.revisions.title == 4 as "the next revision is applied"
}

pub fn a_title_copy_writes_0x189_and_tells_the_map_test() -> Nil {
  use <- owned_test.run(60_000)
  let unit = unit_take_support.entered()
  // (1) The outs in order: the 0x189 to the unit's own client, the broadcast to the map, then
  // the Applied that `take` answers.
  let #(titled, outs) = told_title(unit:, revision: 1, title_id: 3)
  let assert [
    unit_out.Write(frame),
    unit_out.TellMap(told),
    unit_out.ToCharacter(..),
  ] = outs
    as "the frame, the tell to the map, then the answer to the character"
  assert frame
    == connection_frames.unit_title_frame(unit_id: unit.unit_id, title_id: 3)
    as "opcode.0x189: {the unit's own id, the title}"
  assert frame.message_id == 0x0189
  assert told
    == unit_tell.broadcast(
      entered: titled,
      news: unit_news.TitleChanged(title_id: 3),
    )
    as "the map is told the news to relay to each viewer"
  assert path_support.applied_by(outs:) == [#(copy.TitleKind, 1)]
    as "the unit answers the copy with Applied for the title's kind and revision"
  // (2) The unit's own record holds the title, so a later viewer and the ghost are made with it.
  assert titled.unit.title_id == 3 as "the unit's record holds the title"
  assert titled.copies.revisions.title == 1
  // (3) A clear of a nonzero title writes and tells id 0.
  let #(cleared, outs) = told_title(unit: titled, revision: 2, title_id: 0)
  assert written(outs)
    == [
      connection_frames.unit_title_frame(unit_id: unit.unit_id, title_id: 0),
    ]
    as "the clear is written as id 0"
  assert cleared.unit.title_id == 0
  assert list.contains(
    outs,
    unit_out.TellMap(unit_tell.broadcast(
      entered: cleared,
      news: unit_news.TitleChanged(title_id: 0),
    )),
  )
    as "and told to the map as id 0"
  // (4) A repeated clear and successive different choices in revision order: the last stands.
  let #(again, outs) = told_title(unit: cleared, revision: 3, title_id: 0)
  assert again.unit.title_id == 0 && list.length(written(outs)) == 1
    as "a clear of none is written like any other copy: the character decides what to send"
  let #(five, _) = told_title(unit: again, revision: 4, title_id: 5)
  let #(seven, outs) = told_title(unit: five, revision: 5, title_id: 7)
  assert seven.unit.title_id == 7 as "the last copy in revision order stands"
  assert path_support.applied_by(outs:) == [#(copy.TitleKind, 5)]
  // (5) A dead player: the same outs, naming the body's id; nothing is addressed to the ghost.
  let dead = unit_state.State(..unit, life: player_life_support.dead())
  let #(dead_titled, outs) = told_title(unit: dead, revision: 1, title_id: 3)
  assert written(outs)
    == [connection_frames.unit_title_frame(unit_id: unit.unit_id, title_id: 3)]
    as "marked guess 2: the 0x189 names the body unit's id"
  assert written(outs)
    != [
      connection_frames.unit_title_frame(
        unit_id: unit_id_range.ghost_unit_id(unit.unit_id),
        title_id: 3,
      ),
    ]
    as "and not the ghost's"
  assert dead_titled.unit.title_id == 3
    as "the body's record holds the title, so a ghost created later carries it"
  assert list.length(outs) == 3
    as "the frame, the tell to the map and the answer: nothing is addressed to the ghost"
}
