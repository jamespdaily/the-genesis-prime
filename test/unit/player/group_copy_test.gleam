//// A grouped player's unit: the copy of its group, what it tells and what a viewer and a
//// press make of it. Expected values come from these places.
//// - `opcode.0x936`: the client sets a unit's group id from 0x262 at its creation and from
////   0x936 after, and 0x936 must reach every client that has the unit, its own included.
//// - `0x1403ed9e4`: the client ignores a 0x936 of a unit it does not know.
//// - `0x140561e60` (`UnitsShareGroup`): two players share a group when their group ids are
////   equal and not 0.
//// - `opcode.0x9d.target_checks`, `Spell4ValidTargets.targetBitmask`: valid-target bit 16
////   refuses a target outside the caster's group with 286.

import character/world_entry_support
import genesis_prime/data/message/cast_result
import genesis_prime/data/message/unit_create_player.{UnitCreatePlayer}
import genesis_prime/data/message/unit_group_changed.{
  type UnitGroupChanged, UnitGroupChanged,
}
import genesis_prime/map/message as map_message
import genesis_prime/platform/address/generation
import genesis_prime/shared/spell/spell_plan.{Spell}
import genesis_prime/shared/spell/target_mechanic.{Targeted, Targeting}
import genesis_prime/shared/unit/copy
import genesis_prime/shared/unit/unit_news.{PeerNews}
import genesis_prime/unit/cast/press_target
import genesis_prime/unit/cast/state as cast_state
import genesis_prime/unit/entry as unit_entry
import genesis_prime/unit/out as unit_out
import genesis_prime/unit/sight/frames as connection_frames
import genesis_prime/unit/sight/shown
import genesis_prime/unit/sight/viewers
import genesis_prime/unit/spell/casting
import genesis_prime/unit/start.{UnitStart}
import genesis_prime/unit/state as unit_state
import genesis_prime/unit/tell as unit_tell
import gleam/dict
import gleam/list
import gleam/option.{None, Some}
import root/unit_take_support
import support/game_connection_support
import support/path_change_support as path_support
import support/spell_tables
import tools/owned_test

/// The unit after it took the copy of its group `group_id`.
fn grouped(
  unit unit: unit_state.State,
  group_id group_id: Int,
) -> #(unit_state.State, List(unit_out.Out)) {
  path_support.told_copy(
    unit:,
    unit_settings: unit_take_support.the_unit_settings(),
    revision: 1,
    change: copy.GroupChanged(group_id:),
  )
}

/// The news that another player, of the unit id `unit_id`, appeared beside `viewer` in no
/// group.
fn appeared(
  viewer viewer: unit_state.State,
  unit_id unit_id: Int,
) -> unit_news.PeerNews {
  let seen =
    connection_frames.appearance_at(
      entered: viewer,
      place: game_connection_support.entry_place(),
      now: world_entry_support.now(),
    )
  PeerNews(
    unit_id:,
    news: unit_news.Appeared(
      unit: UnitCreatePlayer(..seen, unit_id:, group_id: 0),
      generation: generation.first(),
    ),
  )
}

fn group_news(
  unit_id unit_id: Int,
  group_id group_id: Int,
) -> unit_news.PeerNews {
  PeerNews(unit_id:, news: unit_news.GroupChanged(group_id:))
}

fn group_frames(outs outs: List(unit_out.Out)) -> List(UnitGroupChanged) {
  list.filter_map(path_support.written(outs:), fn(frame) {
    case frame.message_id == unit_group_changed.message_id {
      True -> {
        let assert Ok(message) = unit_group_changed.decode(frame.body)
          as "0x936 decodes"
        Ok(message)
      }
      False -> Error(Nil)
    }
  })
}

pub fn a_group_copy_sets_the_unit_and_tells_its_own_client_and_viewers_once_test() -> Nil {
  use <- owned_test.run(60_000)
  let unit = unit_take_support.entered()
  let #(changed, outs) = grouped(unit:, group_id: 7)
  assert changed.unit.group_id == 7 as "the unit's record holds the group"
  let assert [unit_out.Write(_), relayed, held, unit_out.ToCharacter(..)] = outs
    as "the frame, the news for the viewers, the tell the map keeps and the answer"
  assert group_frames(outs:)
    == [UnitGroupChanged(unit_id: unit.unit_id, group_id: 7)]
  assert relayed
    == unit_tell.broadcast(
      entered: changed,
      news: unit_news.GroupChanged(group_id: 7),
    )
  assert held
    == unit_tell.to_the_map(told: map_message.GroupChanged(
      unit: changed.address,
      group_id: 7,
    ))
}

pub fn a_viewer_hears_the_group_of_a_unit_it_sees_and_of_no_other_test() -> Nil {
  use <- owned_test.run(60_000)
  let viewer = unit_take_support.entered()
  let other = viewer.unit_id + 1
  let seeing =
    unit_take_support.with_news(
      state: viewer,
      news: [appeared(viewer:, unit_id: other)],
      monotonic_ms: 0,
    )
  let taken = fn(unit_id) {
    viewers.viewer_takes(
      entered: seeing,
      unit_settings: unit_take_support.the_unit_settings(),
      now: world_entry_support.now(),
      news: group_news(unit_id:, group_id: 7),
    )
  }
  let #(changed, outs) = taken(other)
  assert group_frames(outs:) == [UnitGroupChanged(unit_id: other, group_id: 7)]
  let assert Ok(shown.ShownPlayer(state:)) = dict.get(changed.shown, other)
    as "the other player is shown"
  assert state.group_id == 7 as "the viewer's picture holds the group"
  let #(unseen, outs) = taken(other + 1)
  assert outs == [] && unseen == seeing as "a unit not in sight"
}

pub fn a_unit_started_in_a_group_shows_it_in_its_first_frame_test() -> Nil {
  use <- owned_test.run(60_000)
  list.each([7, 0], fn(group_id) {
    let #(start, placement) =
      world_entry_support.start_inputs(class_id: 4, level: 1)
    let assert Ok(unit) =
      unit_entry.start(
        start: UnitStart(..start, group_id:),
        placement:,
        unit_settings: unit_take_support.the_unit_settings(),
      )
      as "the tables hold the level's rows"
    let #(begun, outs) =
      unit_entry.begin(
        state: unit,
        from: start.character,
        block: [],
        unit_settings: unit_take_support.the_unit_settings(),
        now: world_entry_support.now(),
      )
    let assert [created] =
      list.filter_map(path_support.written(outs:), fn(frame) {
        case frame.message_id == unit_create_player.message_id {
          True ->
            case unit_create_player.decode(frame.body) {
              Ok(message) -> Ok(message)
              Error(_) -> panic as "0x262 decodes"
            }
          False -> Error(Nil)
        }
      })
      as "one 0x262"
    assert created.group_id == group_id
    let told =
      list.filter(outs, fn(out) {
        case out {
          unit_out.TellMap(request:) ->
            case unit_tell.told_to_the_map(request:) {
              Ok(map_message.GroupChanged(..)) -> True
              _ -> False
            }
          _ -> False
        }
      })
    let expected = case group_id {
      0 -> []
      _ -> [
        unit_tell.to_the_map(told: map_message.GroupChanged(
          unit: begun.address,
          group_id:,
        )),
      ]
    }
    assert told == expected
  })
}

/// What the client's checks make of a press of a party-only spell by a caster in the group
/// `caster` at a player in the group `target` (0 for none).
fn judged(
  caster caster: Int,
  target target: Int,
) -> option.Option(cast_state.Verdict) {
  let settings = unit_take_support.the_unit_settings()
  let entered = unit_take_support.entered()
  let caster_unit = case caster {
    0 -> entered
    group_id -> grouped(unit: entered, group_id:).0
  }
  let other = caster_unit.unit_id + 1
  let seeing =
    unit_take_support.with_news(
      state: caster_unit,
      news: [
        appeared(viewer: caster_unit, unit_id: other),
        group_news(unit_id: other, group_id: target),
      ],
      monotonic_ms: 0,
    )
  let assert Ok(shown.ShownPlayer(state:)) = dict.get(seeing.shown, other)
    as "the other player is shown"
  // Mind Over Body, an instant heal on an ally, made party-only.
  let spell = spell_tables.client_spell(spell4_id: 32_820)
  press_target.judge(
    spell: Spell(
      ..spell,
      targeting: Targeting(
        kind: Targeted,
        mechanics_flags: spell.targeting.mechanics_flags,
        valid_targets: target_mechanic.valid_same_group_only,
      ),
    ),
    caster: casting.caster_of(tables: settings.tables, entered: seeing),
    target: state,
  )
}

pub fn a_party_only_press_needs_the_same_group_test() -> Nil {
  use <- owned_test.run(60_000)
  let refused =
    Some(cast_state.Refuse(result: cast_result.TargetNotInSameGroup))
  list.each(
    [
      #("the same group", 7, 7, None),
      #("another group", 7, 8, refused),
      #("a target in no group", 7, 0, refused),
      #("a caster in no group", 0, 7, refused),
      #("neither in a group", 0, 0, refused),
    ],
    fn(row) {
      let #(name, caster, target, expected) = row
      assert #(name, judged(caster:, target:)) == #(name, expected)
    },
  )
}
