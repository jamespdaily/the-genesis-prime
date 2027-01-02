//// What the tests of the path change share: the frames the client reads, the character
//// rule's step on a forwarded request at a clock and a place of the test's choosing, and the
//// unit's side of the path copy: the gate each path has, a unit told a path, what it answers,
//// a press by it and the hidden set it tells the map. The frames of the unlock that the change
//// shares (the Service Token's total, the facts, the outs a step settles and asks) are
//// `path_unlock_support`'s.

import character/world_entry_support
import genesis_prime/character/character.{type State}
import genesis_prime/character/character_out.{type Out}
import genesis_prime/character/character_rule
import genesis_prime/character/character_settings.{type Rules}
import genesis_prime/character/intent/character as intent_character
import genesis_prime/character/message as character_message
import genesis_prime/data/message/bit_stream
import genesis_prime/data/message/float32
import genesis_prime/data/message/path_change_request.{PathChangeRequest}
import genesis_prime/data/message/path_change_result.{PathChangeResult}
import genesis_prime/data/message/path_clear.{PathClear}
import genesis_prime/data/message/path_current_episode
import genesis_prime/data/message/path_episode_progress
import genesis_prime/data/message/player_path.{PlayerPath}
import genesis_prime/data/world/start_place.{type Place}
import genesis_prime/map/message as map_message
import genesis_prime/platform/socket/exchange as connection_exchange
import genesis_prime/platform/socket/frame.{type Frame, Frame}
import genesis_prime/platform/step/step.{type Now, Now}
import genesis_prime/platform/store/store
import genesis_prime/shared/player/path_log
import genesis_prime/shared/quest/prerequisite.{type Prerequisite}
import genesis_prime/shared/spell/spell_plan.{CastGate}
import genesis_prime/shared/unit/copy
import genesis_prime/shared/unit/unit_facts.{type Facts, Facts}
import genesis_prime/unit/cast/state as cast_state
import genesis_prime/unit/exchange
import genesis_prime/unit/input as unit_input
import genesis_prime/unit/message as unit_message
import genesis_prime/unit/out as unit_out
import genesis_prime/unit/spell/casting
import genesis_prime/unit/state as unit_state
import genesis_prime/unit/take as unit_take
import genesis_prime/unit/unit_settings.{type UnitSettings}
import gleam/int
import gleam/list
import gleam/option.{None, Some}
import gleam/set
import root/unit_take_support
import shared/quest/prerequisite_support
import support/path_unlock_support as unlock_support
import support/place_support
import unit/cast/cast_support

/// The clock of the tests' entries, in Unix milliseconds.
pub fn entry_time() -> Int {
  world_entry_support.saved_at_entry()
}

/// The clock `later_ms` milliseconds after the tests' entries.
pub fn after(later_ms later_ms: Int) -> Now {
  let at = world_entry_support.now()
  Now(..at, filetime: at.filetime + later_ms * 10_000)
}

/// A zone with a path episode for each of the four paths: World 1387, WorldZone 1304
/// (PathEpisode rows 226 to 229), where the path log of a change is more than the clear.
pub fn zone_of_episodes() -> Place {
  place_support.at(world_id: 1387, world_zone_id: 1304, x: 1.5, y: 2.5, z: 3.5)
}

/// The 0x06B3 the client reads: `result`.
pub fn result_frame(result result: Int) -> Frame {
  Frame(
    message_id: 0x06B3,
    body: bit_stream.must(PathChangeResult(result:), path_change_result.encode),
  )
}

/// The 0x06BC the client reads: the active `path`, the experience on each of the four paths
/// (soldier, settler, scientist, explorer), the mask and the days as float32 bits.
pub fn path_frame(
  path path: Int,
  experience experience: store.PathExperience,
  mask mask: Int,
  days days: Float,
) -> Frame {
  Frame(
    message_id: 0x06BC,
    body: bit_stream.must(
      PlayerPath(
        path:,
        soldier_experience: experience.soldier,
        settler_experience: experience.settler,
        scientist_experience: experience.scientist,
        explorer_experience: experience.explorer,
        unlocked_paths: mask,
        last_path_change_days: float32.to_bits(days),
      ),
      player_path.encode,
    ),
  )
}

/// The path log the client is sent after the 0x06BC of a change: the clear 0x06B4, the episode
/// of the path in the zone (0x06B5) and the current episode (0x06BF). The client holds no
/// episode after the clear, so none is held when the episode is chosen.
pub fn log_frames(
  state state: State,
  rules rules: Rules,
  path path: Int,
  place place: Place,
) -> List(Frame) {
  let paths =
    path_log.entry(
      tables: rules.tables,
      path:,
      world_id: start_place.world_id(place),
      world_zone_id: start_place.world_zone_id(place),
      faction: state.loaded.faction_id,
      held: set.new(),
      stored: [],
    )
  list.flatten([
    [
      Frame(
        message_id: 0x06B4,
        body: bit_stream.must(PathClear, path_clear.encode),
      ),
    ],
    list.map(paths.episodes, fn(episode) {
      Frame(
        message_id: 0x06B5,
        body: bit_stream.must(episode, path_episode_progress.encode),
      )
    }),
    case paths.current {
      Some(current) -> [
        Frame(
          message_id: 0x06BF,
          body: bit_stream.must(current, path_current_episode.encode),
        ),
      ]
      None -> []
    },
  ])
}

/// The facts the unit read at `place`, with the fight flag as given.
pub fn facts(in_combat in_combat: Bool, place place: Place) -> Facts {
  Facts(..unlock_support.facts(in_combat:), place:)
}

/// The request for `path`, with the pay flag, that the unit forwarded as intent `seq` at
/// `now`, with the combat and the place it read.
pub fn requested(
  state state: State,
  rules rules: Rules,
  now now: Now,
  seq seq: Int,
  path path: Int,
  pays pays: Bool,
  in_combat in_combat: Bool,
  place place: Place,
) -> #(State, List(Out)) {
  character_rule.step(
    state:,
    rules:,
    now:,
    message: character_message.Forwarded(
      seq:,
      intent: intent_character.PathChange(
        request: PathChangeRequest(path:, pays_to_skip_cooldown: case pays {
          True -> 1
          False -> 0
        }),
      ),
      facts: facts(in_combat:, place:),
    ),
  )
}

/// The id of the Prerequisite row that holds one condition, type 52 equal to `path`: 2965
/// (Soldier, 0), 2968 (Settler, 1), 2966 (Scientist, 2) and 2967 (Explorer, 3), as the client's
/// table has them (`Prerequisite.prerequisiteTypeId.52`).
pub fn gate_row(path path: Int) -> Int {
  let assert Ok(row) =
    list.key_find([#(0, 2965), #(1, 2968), #(2, 2966), #(3, 2967)], path)
    as "a path is 0 to 3"
  row
}

/// The gate of `gate_row`: it passes for a player of `path` and fails for any other.
pub fn gate_of(path path: Int) -> Prerequisite {
  prerequisite_support.fixture_row(row: gate_row(path:))
}

/// The unit's taker's step on a message of its character.
pub fn copy_taken(
  unit unit: unit_state.State,
  unit_settings unit_settings: UnitSettings,
  message message: unit_message.CharacterMessage,
) -> #(unit_state.State, List(unit_out.Out)) {
  unit_take.take(
    state: unit,
    unit_settings:,
    now: world_entry_support.now(),
    input: unit_input.FromCharacter(message:),
  )
}

/// The unit told `change` as the copy of `revision`, by the character it is attached to.
pub fn told_copy(
  unit unit: unit_state.State,
  unit_settings unit_settings: UnitSettings,
  revision revision: Int,
  change change: copy.Change,
) -> #(unit_state.State, List(unit_out.Out)) {
  copy_taken(
    unit:,
    unit_settings:,
    message: unit_message.Copy(
      from: unit.character,
      revision:,
      change:,
      before: [],
    ),
  )
}

/// The unit told `path` as the copy of `revision`, by the character it is attached to.
pub fn told_path(
  unit unit: unit_state.State,
  unit_settings unit_settings: UnitSettings,
  revision revision: Int,
  path path: Int,
) -> #(unit_state.State, List(unit_out.Out)) {
  told_copy(unit:, unit_settings:, revision:, change: copy.PathChanged(path:))
}

/// The unit told its group is `group_id` (0 for none) as the copy of `revision`, by the
/// character it is attached to.
pub fn told_group(
  unit unit: unit_state.State,
  unit_settings unit_settings: UnitSettings,
  revision revision: Int,
  group_id group_id: Int,
) -> #(unit_state.State, List(unit_out.Out)) {
  told_copy(
    unit:,
    unit_settings:,
    revision:,
    change: copy.GroupChanged(group_id:),
  )
}

/// The frames the unit's outs write, in order.
pub fn written(outs outs: List(unit_out.Out)) -> List(Frame) {
  list.filter_map(outs, fn(out) {
    case out {
      unit_out.Write(frame:) -> Ok(frame)
      _ -> Error(Nil)
    }
  })
}

/// The kind and revision of each `Applied` the unit's outs answer the character with.
pub fn applied_by(outs outs: List(unit_out.Out)) -> List(#(copy.Kind, Int)) {
  list.filter_map(outs, fn(out) {
    case out {
      unit_out.ToCharacter(message: character_message.Applied(
        kind:,
        revision:,
        ..,
      )) -> Ok(#(kind, revision))
      _ -> Error(Nil)
    }
  })
}

/// The results a press refuses with, for a spell that `gate` gates, when the unit presses it
/// as the unit's own caster reads the player: its path and what it holds (`casting.caster_of`),
/// in the cast rule's test caster otherwise. An allowed press refuses with none; a failed gate
/// is 151.
pub fn pressed_for(
  unit unit: unit_state.State,
  gate gate: Prerequisite,
) -> List(Int) {
  let held =
    casting.caster_of(
      tables: unit_take_support.the_unit_settings().tables,
      entered: unit,
    )
  let #(_, effects) =
    cast_support.press_by(
      plans: cast_support.plans_with(spell: cast_support.gated(
        caster_cast: CastGate(prerequisite: gate),
        target_cast: None,
      )),
      state: cast_state.new(),
      caster: cast_state.Caster(
        ..cast_support.caster(),
        player: held.player,
        checker: held.checker,
      ),
      bag: cast_support.gated_bag_index,
      at: 1000,
    )
  cast_support.refusal_results(effects:)
}

/// The hidden set (the ids of the failed visibility prerequisites, in order) of each tell of it
/// to the map among the unit's outs.
pub fn told_hidden(outs outs: List(unit_out.Out)) -> List(List(Int)) {
  list.filter_map(outs, fn(out) {
    case out {
      unit_out.TellMap(request: connection_exchange.AskGame(exchange.TellMap(told: map_message.VisibilityChanged(
        hidden:,
        ..,
      )))) ->
        Ok(list.sort(
          list.map(set.to_list(hidden), fn(each) { each.prerequisite_id.value }),
          int.compare,
        ))
      _ -> Error(Nil)
    }
  })
}
