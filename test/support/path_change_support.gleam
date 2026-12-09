//// What the tests of the path change share: the frames the client reads, and the character
//// rule's step on a forwarded request at a clock and a place of the test's choosing. The
//// frames of the unlock that the change shares (the Service Token's total, the facts, the
//// outs a step settles and asks) are `path_unlock_support`'s.

import character/world_entry_support
import genesis_prime/character/character.{type State}
import genesis_prime/character/character_rule.{type Out, type Rules}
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
import genesis_prime/platform/socket/frame.{type Frame, Frame}
import genesis_prime/platform/step/step.{type Now, Now}
import genesis_prime/platform/store/store
import genesis_prime/shared/player/path_log
import genesis_prime/shared/unit/unit_facts.{type Facts, Facts, OwnLife}
import gleam/list
import gleam/option.{None, Some}
import gleam/set
import support/facts_support
import support/place_support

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
  let none = facts_support.none()
  Facts(..none, life: OwnLife(..none.life, in_combat:), place:)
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
