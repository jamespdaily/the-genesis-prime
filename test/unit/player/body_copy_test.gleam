//// The unit's copy of a new body (`copy.BodyChanged`): the body visuals and the bone values of
//// a look bought at a stylist. Expected values come from these places.
//// - `opcode.0x933`: the client changes only the slots the message names.
//// - `opcode.0x931`: the client takes a unit's bones from this message ({unit id, bones}), so
////   the unit writes one to its own client and the map relays the news to each viewer.
//// - `opcode.0x262`: a viewer or a ghost made later is created with the record's bones and the
////   look's visuals.
//// - `shared/item/look`: what shows in a slot is a disguise's, else the guild's mark, else the
////   base's.

import character/world_entry_support
import genesis_prime/data/message/item_visual.{type ItemVisual, ItemVisual}
import genesis_prime/data/message/unit_bones_changed.{UnitBonesChanged}
import genesis_prime/data/message/unit_create_ghost
import genesis_prime/data/table/id.{ItemDisplayId, ItemSlotId}
import genesis_prime/platform/socket/frame.{type Frame}
import genesis_prime/shared/item/look
import genesis_prime/shared/item/worn_gear
import genesis_prime/shared/item/worn_visual.{WornVisual}
import genesis_prime/shared/unit/copy
import genesis_prime/shared/unit/unit_news
import genesis_prime/unit/life/player_life
import genesis_prime/unit/out as unit_out
import genesis_prime/unit/sight/frames as connection_frames
import genesis_prime/unit/sight/look as connection_look
import genesis_prime/unit/state as unit_state
import genesis_prime/unit/tell as unit_tell
import gleam/list
import root/unit_take_support
import support/game_connection_support
import support/path_change_support as path_support
import tools/owned_test
import unit/cast/cast_support
import unit/life/player_life_support

fn visual(slot: Int, display: Int) -> ItemVisual {
  ItemVisual(slot:, display_id: display, item_color_set_id: 0, dye: 0)
}

const bones = [0x3F800000, 0, 0xBF800000]

/// The unit told the new body and bones as the copy of `revision`.
fn told(
  unit unit: unit_state.State,
  revision revision: Int,
  visuals visuals: List(ItemVisual),
  bones bones: List(Int),
) -> #(unit_state.State, List(unit_out.Out)) {
  path_support.told_copy(
    unit:,
    unit_settings: unit_take_support.the_unit_settings(),
    revision:,
    change: copy.BodyChanged(visuals:, bones:),
  )
}

/// An entered unit given a body of a skin (slot 24) and a face (slot 25), its bones kept.
fn bodied() -> unit_state.State {
  let entered = unit_take_support.entered()
  told(
    unit: entered,
    revision: 1,
    visuals: [visual(24, 100), visual(25, 101)],
    bones: entered.unit.bone_values,
  ).0
}

fn changed_frame(unit: unit_state.State, visuals: List(ItemVisual)) -> Frame {
  connection_frames.item_visuals_frame(
    unit_id: unit.unit_id,
    item_visuals: visuals,
  )
}

pub fn a_new_body_shows_under_gear_and_disguise_test() -> Nil {
  use <- owned_test.run(60_000)
  let unit = bodied()
  let shown = look.visuals(look: unit.look)
  assert list.contains(shown, visual(24, 100))
    && list.contains(shown, visual(25, 101))
    as "the body is the look's base"

  // Only the changed slot is written.
  let #(changed, outs) =
    told(
      unit:,
      revision: 2,
      visuals: [visual(24, 100), visual(25, 102)],
      bones: unit.unit.bone_values,
    )
  assert path_support.written(outs) == [changed_frame(unit, [visual(25, 102)])]
  assert path_support.applied_by(outs:) == [#(copy.BodyKind, 2)]

  // A slot a disguise holds is not written, and shows the new body when the disguise ends.
  let source = cast_support.source_of(cast_id: 1, effect_id: 112_543)
  let #(disguised, _) =
    connection_look.started(
      entered: unit,
      source:,
      disguise: look.Disguise([
        WornVisual(
          slot: ItemSlotId(25),
          display: ItemDisplayId(500),
          color_set: 0,
          dye: 0,
        ),
      ]),
    )
  let #(under, outs) =
    told(
      unit: disguised,
      revision: 2,
      visuals: [visual(24, 100), visual(25, 103)],
      bones: unit.unit.bone_values,
    )
  assert path_support.written(outs) == []
  let #(_, outs) = connection_look.ended(entered: under, source:)
  assert path_support.written(outs) == [changed_frame(unit, [visual(25, 103)])]

  // A change of gear afterwards keeps the new body.
  let weapon = visual(20, 3409)
  let #(geared, _) =
    path_support.told_copy(
      unit: changed,
      unit_settings: unit_take_support.the_unit_settings(),
      revision: changed.copies.revisions.gear + 1,
      change: copy.GearChanged(
        gear: worn_gear.Gear(..changed.copies.gear, visuals: [weapon]),
      ),
    )
  list.each([visual(24, 100), visual(25, 102), weapon], fn(held) {
    assert list.contains(geared.unit.tail.item_visuals, held)
      && list.contains(look.visuals(look: geared.look), held)
  })

  // The guild's marks are left as they are.
  let mark = visual(52, 777)
  let #(marked, _) = connection_look.marked(entered: unit, marks: [mark])
  let #(still_marked, outs) =
    told(
      unit: marked,
      revision: 2,
      visuals: [visual(24, 100), visual(25, 102)],
      bones: unit.unit.bone_values,
    )
  assert path_support.written(outs) == [changed_frame(unit, [visual(25, 102)])]
  assert list.contains(look.visuals(look: still_marked.look), mark)
}

pub fn new_bones_reach_the_player_each_viewer_and_a_later_one_test() -> Nil {
  use <- owned_test.run(60_000)
  let unit = bodied()
  let body = [visual(24, 100), visual(25, 102)]
  let #(changed, outs) = told(unit:, revision: 2, visuals: body, bones:)

  // The player's own client and each viewer there now.
  let written = path_support.written(outs)
  let assert [own] =
    list.filter(written, fn(frame) {
      frame.message_id == unit_bones_changed.message_id
    })
    as "one 0x931 to the player's client"
  assert unit_bones_changed.decode(own.body)
    == Ok(UnitBonesChanged(unit_id: unit.unit_id, bone_values: bones))
  assert list.contains(
    outs,
    unit_tell.broadcast(entered: changed, news: unit_news.BonesChanged(bones:)),
  )
  let viewer = game_connection_support.viewer_showing_unit_9()
  let #(_, taken) =
    game_connection_support.feed(
      viewer,
      game_connection_support.news_sent_by_a_peer(
        unit_id: 9,
        news: unit_news.BonesChanged(bones:),
      ),
    )
  let assert [heard] =
    game_connection_support.heard(taken, game_connection_support.keyed())
    as "a viewer that shows the unit writes one frame"
  assert heard.message_id == unit_bones_changed.message_id
  assert unit_bones_changed.decode(heard.body)
    == Ok(UnitBonesChanged(unit_id: 9, bone_values: bones))
  let #(_, early) =
    game_connection_support.feed(
      game_connection_support.in_world(),
      game_connection_support.news_sent_by_a_peer(
        unit_id: 9,
        news: unit_news.BonesChanged(bones:),
      ),
    )
  assert game_connection_support.heard(early, game_connection_support.keyed())
    == []
    as "an unshown unit: nothing is written"

  // A later viewer and the ghost are created with them.
  let created =
    connection_frames.appearance_at(
      entered: changed,
      place: game_connection_support.entry_place(),
      now: world_entry_support.now(),
    )
  assert created.bone_values == bones
  assert list.contains(created.tail.item_visuals, visual(25, 102))
  let ghost =
    connection_frames.own_unit_frame(
      entered: changed,
      tables: unit_take_support.the_unit_settings().tables,
      now: world_entry_support.now(),
      written: player_life.GhostCreated(
        place: game_connection_support.entry_place(),
      ),
    )
  let assert Ok(ghost) = unit_create_ghost.decode(ghost.body)
  assert ghost.bone_values == bones
  assert list.contains(ghost.tail.item_visuals, visual(25, 102))

  // The same bones again: no 0x931.
  let #(_, outs) = told(unit: changed, revision: 3, visuals: body, bones:)
  assert path_support.written(outs) == []
}

pub fn a_dead_players_body_changes_and_its_ghost_is_not_told_test() -> Nil {
  use <- owned_test.run(60_000)
  let unit = bodied()
  let dead = unit_state.State(..unit, life: player_life_support.dead())
  let #(changed, outs) =
    told(
      unit: dead,
      revision: 2,
      visuals: [visual(24, 100), visual(25, 102)],
      bones:,
    )
  assert path_support.written(outs)
    == [
      changed_frame(unit, [visual(25, 102)]),
      connection_frames.unit_bones_frame(unit_id: unit.unit_id, bones:),
    ]
    as "the frames name the body's unit and none the ghost's"
  assert changed.life == dead.life as "the player stays dead"
  assert changed.unit.bone_values == bones
    && list.contains(look.visuals(look: changed.look), visual(25, 102))
    as "a ghost made later is created from these"
}
