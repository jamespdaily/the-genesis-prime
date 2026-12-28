//// What a map remembers as a dungeon's copy: the spawns players killed in it, which the
//// map does not start again until the copy is made new, and when it last was. A map of any
//// other world remembers nothing. The map (genesis_prime/map/map) tells it of each kill,
//// of the last player's going and of a join that finds no player, and asks it before it
//// starts a creature. The map's events (genesis_prime/map/public_event) work a dungeon's
//// progress out from what it holds, and become new when it is fresh. A creature's life
//// numbers only grow in one map, so the first life of the run parts it from the runs before.
////
//// ```
//// the map starts, at u            ─▶ made new at u
//// kill of spawn s                 ─▶ s stays dead
//// the last player goes, at t      ─▶ empty since t
//// a join that finds no player     ─▶ 600,000 ms or more after t: made new, at the join
//// a reset asked of an empty copy  ─▶ made new, at the reset
//// a reset for a match begun at m  ─▶ refused by a copy made new at m or later
//// made new                        ─▶ nothing stays dead; lives before the next are of no run
//// ```
////
//// - **A dungeon**, here, is a World row of the dungeon kind or a built expedition
////   (genesis_prime/data/world/dungeon `is_dungeon`).
//// - **What is killed stays dead** until the reset: bezgelor's own choice for an instance, a
////   marked guess.
//// - **The reset** after 10 minutes with no player inside is bezgelor's time, a marked
////   guess. It has no timer: the next join checks the time.
//// - **In use:** a player is inside or starting, or the last one went less than the reset
////   time ago. The entrance's dialog says which it is.
//// - **A login** enters the copy it was saved in only while the copy is in use and was made
////   new before the save. One made new at the save's time or later is another run, and the
////   player stands outside.
//// - **Kept in the map's memory:** an empty copy's map runs on, idle, until the server
////   restarts.

import genesis_prime/data/gap
import genesis_prime/data/table/loader/store as table_store
import genesis_prime/data/world/dungeon
import genesis_prime/data/world/spawn_id.{type SpawnId}
import genesis_prime/platform/step/step.{type Now}
import gleam/bool
import gleam/list
import gleam/option.{type Option, None, Some}
import gleam/set.{type Set}

/// How long a dungeon's copy stands empty before it is fresh: a marked guess.
const reset_after_ms = 600_000

/// What one map remembers.
pub opaque type Copy {
  /// A map of a world that is no dungeon.
  NoDungeon
  /// `slain` are the spawns killed since the copy was last made new, at
  /// `made_new_at_unix_ms`, `None` before its map starts; `first_life` is the first creature
  /// life of that run, 0 until the copy is made new; `emptied_at_ms` is the monotonic time
  /// the last player went, `None` when none has gone since.
  DungeonCopy(
    slain: Set(SpawnId),
    first_life: Int,
    made_new_at_unix_ms: Option(Int),
    emptied_at_ms: Option(Int),
  )
}

/// What a new map of the world remembers: nothing killed.
pub fn new(tables tables: table_store.Tables, world_id world_id: Int) -> Copy {
  use <- bool.guard(
    when: !dungeon.is_dungeon(tables:, world_id:),
    return: NoDungeon,
  )
  DungeonCopy(
    slain: set.new(),
    first_life: 0,
    made_new_at_unix_ms: None,
    emptied_at_ms: None,
  )
}

/// A player killed the creature of the spawn.
pub fn killed(copy copy: Copy, spawn spawn: SpawnId) -> Copy {
  case copy {
    NoDungeon -> NoDungeon
    DungeonCopy(slain:, ..) ->
      DungeonCopy(..copy, slain: set.insert(slain, spawn))
  }
}

/// Whether the creature of the life was started in this run of the copy. A map of no
/// dungeon has one run.
pub fn of_this_run(copy copy: Copy, life life: Int) -> Bool {
  case copy {
    NoDungeon -> True
    DungeonCopy(first_life:, ..) -> life >= first_life
  }
}

/// The spawns killed since the last reset, none for a map of no dungeon.
pub fn slain(copy: Copy) -> List(SpawnId) {
  case copy {
    NoDungeon -> []
    DungeonCopy(slain:, ..) -> set.to_list(slain)
  }
}

/// Whether the map must not start a creature at the spawn.
pub fn stays_dead(copy copy: Copy, spawn spawn: SpawnId) -> Bool {
  case copy {
    NoDungeon -> False
    DungeonCopy(slain:, ..) -> set.contains(slain, spawn)
  }
}

/// The last player in the map went, at monotonic time `now_ms`.
pub fn emptied(copy copy: Copy, now_ms now_ms: Int) -> Copy {
  case copy {
    NoDungeon -> NoDungeon
    DungeonCopy(..) -> DungeonCopy(..copy, emptied_at_ms: Some(now_ms))
  }
}

/// A player joins the map, which holds no player: a copy that stood empty for the reset time
/// or more is reset, `next_life` being the next creature life the map gives.
pub fn joined_empty(
  copy copy: Copy,
  now now: Now,
  next_life next_life: Int,
) -> Copy {
  case copy {
    DungeonCopy(emptied_at_ms: Some(since_ms), ..)
      if now.monotonic_ms - since_ms >= reset_after_ms
    -> reset(copy:, now:, next_life:)
    DungeonCopy(..) -> copy
    NoDungeon -> NoDungeon
  }
}

/// The copy made new: nothing stays dead, and a save made until now was made in an earlier
/// run, as was each creature life before `next_life`, the next one the map gives.
pub fn reset(copy copy: Copy, now now: Now, next_life next_life: Int) -> Copy {
  case copy {
    NoDungeon -> NoDungeon
    DungeonCopy(..) ->
      DungeonCopy(
        slain: set.new(),
        first_life: next_life,
        made_new_at_unix_ms: Some(step.unix_milliseconds(now:)),
        emptied_at_ms: None,
      )
  }
}

/// Whether the copy was made new at the Unix time `unix_ms` or later.
pub fn made_new_since(copy copy: Copy, unix_ms unix_ms: Int) -> Bool {
  case copy {
    DungeonCopy(made_new_at_unix_ms: Some(made_ms), ..) -> made_ms >= unix_ms
    DungeonCopy(made_new_at_unix_ms: None, ..) | NoDungeon -> False
  }
}

/// Whether the copy is in use at monotonic time `now_ms`: a player is inside or starting
/// (`occupied`), or the last one went less than the reset time ago. A login gives the time of
/// its save, `saved_at_unix_ms`, and the copy is in use for it only if it was made new before
/// that time.
pub fn in_use(
  copy copy: Copy,
  occupied occupied: Bool,
  saved_at_unix_ms saved_at_unix_ms: Option(Int),
  now_ms now_ms: Int,
) -> Bool {
  case copy {
    NoDungeon -> False
    DungeonCopy(made_new_at_unix_ms:, emptied_at_ms:, ..) -> {
      let lived_in = case emptied_at_ms {
        Some(since_ms) -> occupied || now_ms - since_ms < reset_after_ms
        None -> occupied
      }
      let saved_in_this_run = case saved_at_unix_ms, made_new_at_unix_ms {
        None, _ -> True
        Some(saved_ms), Some(made_ms) -> made_ms < saved_ms
        Some(_), None -> False
      }
      lived_in && saved_in_this_run
    }
  }
}

/// What a dungeon's copy does not do.
pub fn gaps() -> List(gap.Entry) {
  list.map(
    [
      "a dungeon's copy is not saved, so a server restart or a lost map brings back what was killed in it",
      "a dungeon has no rewards and its loot is that of any creature, and a boss with no kit of its own attacks as any creature does",
      "a dungeon with no return place offers no Exit Instance",
      "a dungeon's copy can be made new between a login's question about it and its join (its ten minutes end, its party resets it or its map ends), and the player then stands at its saved place in the copy made new",
      "a quest object used in a dungeon's copy stays used in a copy made new",
      "an empty dungeon copy's map runs on until the server restarts, and what it takes of memory is not measured",
      "a dungeon has no lockout, so the list of saved instances (0x071a) is empty",
      "a group's instance difficulty (0x412) is not taken: only Normal is offered, and no stock add-on sends it",
      "a dead player's Sync to Group is refused, a guess, and the player is told nothing",
      "the line that answers the reset of all instances is the server's own text, a guess",
    ],
    fn(missing) { gap.Entry(area: "Dungeons", missing:) },
  )
}
