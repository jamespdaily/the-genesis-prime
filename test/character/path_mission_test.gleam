//// Which path missions a Soldier's or an Explorer's kills and uses move
//// (genesis_prime/character/path_mission), a pure rule over the client's own rows (the
//// shared load). Expected values come from these places.
//// - The rows: PathMission.pathMissionTypeEnum 4 (PathSoldierAssassinate) and 7
////   (PathSoldierSWAT) count kills of a creature or of a TargetGroup's member; 5 and 6
////   (PathSoldierActivate, soldierActivateModeEnum 0 adds one a use, 1 and 2 keep a
////   checklist) and 17 (PathExplorerActivate) count uses.
//// - `0x14056b260`: the client reads a checklist's second word as one bit a place in the
////   checklist; `0x14056d0d0` counts the bits set.
//// - `0x140570990`: the client offers a Soldier's use target only when the mission's state
////   word is exactly 1.
//// - `0x140570810`: the client offers a Soldier's beacon while the mission is not started.
//// - `Creature2.pathMissionIdSoldier`: a creature that names a mission of types 4 to 7 is
////   the mission's beacon.
////
//// - `0x14056fbe0`, `0x140398470`, `0x1403d7c30`: the client claims a place only for a live
////   player, for a mission of its path and side whose prerequisite holds, of an episode it
////   holds, that is not completed, at a node whose bit is clear.
//// - A bounty (type 26) sets bit n of its first word when the quest of column n of its
////   PathSettlerSheriff row is completed, and is done when every column it names is
////   (`0x140680180`, `0x14056d330`).
////
//// Marked guesses: a mission whose beacon no creature of this server's world is, or that
//// names no beacon, counts without being started; a completed mission is never set back.

import genesis_prime/character/path_mission.{
  type Book, type Subject, Advanced, Book, Killed, Used,
}
import genesis_prime/data/table/id.{WorldLocation2Id}
import genesis_prime/data/table/world_location2
import genesis_prime/data/world/checklist_index
import genesis_prime/data/world/spawn_id.{SpawnId}
import genesis_prime/data/world/start_place
import genesis_prime/platform/store/store.{type HeldPathMission, HeldPathMission}
import genesis_prime/shared/player/path_target
import gleam/dict
import gleam/int
import gleam/list
import gleam/option.{None}
import gleam/set
import support/fixture_tables
import support/quest_support
import tools/owned_test

const dominion = 166

const exile = 167

const soldier = 0

const explorer = 3

fn kill(creature creature: Int) -> Subject {
  Killed(unit: quest_support.unit_of(creature:))
}

/// A use of a unit of the creature at the place `index` of a checklist, -1 for a unit with
/// none.
fn use_of(creature creature: Int, index index: Int) -> Subject {
  Used(unit: quest_support.unit_of(creature:), checklist_index: index)
}

fn row(
  mission mission: Int,
  completed completed: Bool,
  word word: Int,
  state state: Int,
) -> HeldPathMission {
  HeldPathMission(
    path_mission_id: mission,
    completed:,
    objective_word: word,
    state_word: state,
  )
}

/// A book that holds the rows and the episodes, with nothing owed.
fn book(rows rows: List(HeldPathMission), held held: List(Int)) -> Book {
  Book(rows:, held: set.from_list(held), current: None, owed: [])
}

fn advance(
  path path: Int,
  faction faction: Int,
  book book: Book,
  beaconed beaconed: List(Int),
  subjects subjects: List(Subject),
) -> path_mission.Advanced {
  path_mission.advance(
    tables: fixture_tables.shared(),
    path:,
    faction:,
    book:,
    beaconed: set.from_list(beaconed),
    subjects:,
  )
}

pub fn a_kill_advances_the_missions_that_name_the_creature_or_its_group_test() -> Nil {
  use <- owned_test.run(60_000)
  // 669 (Exile, episode 51): kill creature 19234 once.
  assert advance(
      path: soldier,
      faction: exile,
      book: book(rows: [], held: [51]),
      beaconed: [],
      subjects: [kill(creature: 19_234)],
    )
    == Advanced(
      changes: [row(mission: 669, completed: True, word: 1, state: 0)],
      completed: 1,
    )
    as "a kill of the named creature counts, and the count of 1 completes it"
  // 1965 (both factions, episode 458): kill any member of group 4254, 16 times.
  assert advance(
      path: soldier,
      faction: exile,
      book: book(
        rows: [row(mission: 1965, completed: False, word: 3, state: 0)],
        held: [
          458,
        ],
      ),
      beaconed: [],
      subjects: [kill(creature: 34_900), kill(creature: 62_078)],
    )
    == Advanced(
      changes: [row(mission: 1965, completed: False, word: 5, state: 0)],
      completed: 0,
    )
    as "each member of the target group adds one to the count"
  // 2424 (type 7, Dominion, episode 294): creature 41146, 5 times.
  assert advance(
      path: soldier,
      faction: dominion,
      book: book(
        rows: [row(mission: 2424, completed: False, word: 4, state: 0)],
        held: [
          294,
        ],
      ),
      beaconed: [],
      subjects: [kill(creature: 41_146), kill(creature: 41_146)],
    )
    == Advanced(
      changes: [row(mission: 2424, completed: True, word: 5, state: 0)],
      completed: 1,
    )
    as "a SWAT mission counts kills up to its count, and no further"
  let changed_nothing = Advanced(changes: [], completed: 0)
  assert advance(
      path: soldier,
      faction: exile,
      book: book(rows: [], held: [51]),
      beaconed: [],
      subjects: [kill(creature: 19_161)],
    )
    == changed_nothing
    as "a creature no kill mission names changes nothing"
  assert advance(
      path: explorer,
      faction: exile,
      book: book(rows: [], held: [51]),
      beaconed: [],
      subjects: [kill(creature: 19_234)],
    )
    == changed_nothing
    as "a Soldier's mission does not count for an Explorer"
  assert advance(
      path: soldier,
      faction: exile,
      book: book(rows: [], held: []),
      beaconed: [],
      subjects: [kill(creature: 19_234)],
    )
    == changed_nothing
    as "a mission of an episode the client does not hold changes nothing"
  assert advance(
      path: soldier,
      faction: exile,
      book: book(
        rows: [row(mission: 669, completed: True, word: 1, state: 0)],
        held: [
          51,
        ],
      ),
      beaconed: [],
      subjects: [kill(creature: 19_234)],
    )
    == changed_nothing
    as "a completed mission is never counted again"
}

pub fn a_use_advances_the_missions_that_name_the_creature_test() -> Nil {
  use <- owned_test.run(60_000)
  // 665 (type 5, mode 1, Exile, episode 51): a checklist of 4 places of creature 19161.
  assert advance(
      path: soldier,
      faction: exile,
      book: book(rows: [], held: [51]),
      beaconed: [],
      subjects: [
        use_of(creature: 19_161, index: 2),
        use_of(creature: 19_161, index: 2),
      ],
    )
    == Advanced(
      changes: [row(mission: 665, completed: False, word: 4, state: 0)],
      completed: 0,
    )
    as "a checklist unit used twice sets its one bit"
  assert advance(
      path: soldier,
      faction: exile,
      book: book(rows: [], held: [51]),
      beaconed: [],
      subjects: [use_of(creature: 19_161, index: -1)],
    )
    == Advanced(changes: [], completed: 0)
    as "a unit with no checklist index sets no bit"
  // 664 (type 6, mode 1, Exile, episode 51): a checklist of 6 places of creature 19544.
  assert advance(
      path: soldier,
      faction: exile,
      book: book(rows: [], held: [51]),
      beaconed: [],
      subjects: [use_of(creature: 19_544, index: 5)],
    )
    == Advanced(
      changes: [row(mission: 664, completed: False, word: 32, state: 0)],
      completed: 0,
    )
    as "a type 6 mission keeps a checklist too"
  // 1151 (type 5, mode 0, Exile, episode 124): creature 24855, 8 uses.
  assert advance(
      path: soldier,
      faction: exile,
      book: book(rows: [], held: [124]),
      beaconed: [],
      subjects: [
        use_of(creature: 24_855, index: -1),
        use_of(creature: 24_855, index: -1),
        use_of(creature: 24_855, index: -1),
      ],
    )
    == Advanced(
      changes: [row(mission: 1151, completed: False, word: 3, state: 0)],
      completed: 0,
    )
    as "mode 0 adds one a use"
  // 1151 again, in a world with its beacon (`0x140570990` offers a use target only at state
  // word 1): the same use before the beacon is used, then after.
  assert advance(
      path: soldier,
      faction: exile,
      book: book(
        rows: [row(mission: 1151, completed: False, word: 0, state: 0)],
        held: [124],
      ),
      beaconed: [1151],
      subjects: [use_of(creature: 24_855, index: -1)],
    )
    == Advanced(changes: [], completed: 0)
    as "a use counts nothing before the mission's beacon is used"
  assert advance(
      path: soldier,
      faction: exile,
      book: book(
        rows: [row(mission: 1151, completed: False, word: 0, state: 1)],
        held: [124],
      ),
      beaconed: [1151],
      subjects: [use_of(creature: 24_855, index: -1)],
    )
    == Advanced(
      changes: [row(mission: 1151, completed: False, word: 1, state: 1)],
      completed: 0,
    )
    as "a use of a started mission's target counts"
  // 802 (type 5, mode 2, Exile, episode 124): creature 21380, done at 4 places.
  assert advance(
      path: soldier,
      faction: exile,
      book: book(
        rows: [row(mission: 802, completed: False, word: 7, state: 0)],
        held: [
          124,
        ],
      ),
      beaconed: [],
      subjects: [use_of(creature: 21_380, index: 6)],
    )
    == Advanced(
      changes: [row(mission: 802, completed: True, word: 71, state: 0)],
      completed: 1,
    )
    as "mode 2 is done once `count` bits are set, whichever places they are"
  // 1021 (type 17, both factions, episode 31): creature 23702, 3 places.
  assert advance(
      path: explorer,
      faction: exile,
      book: book(rows: [], held: [31]),
      beaconed: [],
      subjects: [
        use_of(creature: 23_702, index: 0),
        use_of(creature: 23_702, index: 1),
        use_of(creature: 23_702, index: 2),
      ],
    )
    == Advanced(
      changes: [row(mission: 1021, completed: True, word: 7, state: 0)],
      completed: 1,
    )
    as "an Explorer's activation mission keeps a checklist"
}

pub fn a_beacon_use_starts_its_mission_and_a_kill_before_it_counts_nothing_test() -> Nil {
  use <- owned_test.run(60_000)
  let tables = fixture_tables.shared()
  // Creature 35434 (no activate spell, used by 0xb3) is 1965's beacon, 18988 (spell 1817,
  // used by a cast) is 669's; 19234 is 669's target and no beacon.
  assert path_target.beaconed(tables:, creature_ids: [35_434, 18_988, 19_234])
    == set.from_list([1965, 669])
    as "the creatures that name a mission are its beacons"
  assert path_target.offers(
    tables:,
    path: soldier,
    unit: quest_support.unit_of(creature: 35_434),
  )
    as "a Soldier is offered the beacon that no spell activates"
  assert !path_target.offers(
    tables:,
    path: explorer,
    unit: quest_support.unit_of(creature: 35_434),
  )
    as "an Explorer is not"
  list.each(
    [
      #(1965, 458, 35_434, 34_808),
      #(669, 51, 18_988, 19_234),
    ],
    fn(case_) {
      let #(mission, episode, beacon, target) = case_
      // A kill, the beacon's use, then another kill.
      let after =
        advance(
          path: soldier,
          faction: exile,
          book: book(rows: [], held: [episode]),
          beaconed: [mission],
          subjects: [
            kill(creature: target),
            use_of(creature: beacon, index: -1),
            kill(creature: target),
          ],
        )
      let assert [changed] = after.changes
      assert changed.state_word == 1
        as "the beacon's use sets the state word to 1"
      assert changed.objective_word == 1
        as "only the kill after the beacon counts"
      assert advance(
          path: soldier,
          faction: exile,
          book: book(rows: [], held: [episode]),
          beaconed: [mission],
          subjects: [kill(creature: target)],
        )
        == Advanced(changes: [], completed: 0)
        as "a kill before the beacon's use counts nothing"
      assert advance(
          path: soldier,
          faction: exile,
          book: book(
            rows: [row(mission:, completed: False, word: 0, state: 1)],
            held: [episode],
          ),
          beaconed: [mission],
          subjects: [use_of(creature: beacon, index: -1)],
        )
        == Advanced(changes: [], completed: 0)
        as "a second use of the beacon changes nothing"
    },
  )
  // A mission whose beacon no creature of the world is counts without it (a marked guess).
  assert advance(
      path: soldier,
      faction: exile,
      book: book(rows: [], held: [51]),
      beaconed: [],
      subjects: [kill(creature: 19_234)],
    ).completed
    == 1
    as "669 with no beacon spawned counts at once"
  // 645 (group 1786, episode 46) and 835 (group 2247, Exile, episode 131) name no beacon.
  assert advance(
      path: soldier,
      faction: exile,
      book: book(rows: [], held: [46, 131]),
      beaconed: [],
      subjects: [kill(creature: 18_361), kill(creature: 20_981)],
    ).changes
    == [
      row(mission: 645, completed: False, word: 1, state: 0),
      row(mission: 835, completed: False, word: 1, state: 0),
    ]
    as "a mission that names no beacon counts without one"
}

// Mission 665 (type 5) is PathSoldierActivate 9: four uses of Creature2 19161, mode 1, so
// its second word keeps one bit for each unit, at the unit's checklist index.
pub fn the_targets_of_a_path_checklist_get_distinct_indexes_and_complete_it_test() -> Nil {
  use <- owned_test.run(60_000)
  let spawns = [SpawnId(1), SpawnId(2), SpawnId(3), SpawnId(4)]
  let indexes =
    checklist_index.assign(
      tables: fixture_tables.shared(),
      candidates: list.map(spawns, fn(spawn) {
        checklist_index.Candidate(
          spawn:,
          unit: quest_support.unit_of(creature: 19_161),
        )
      }),
    )
  let held =
    list.map(spawns, fn(spawn) {
      let assert Ok(index) = dict.get(indexes, spawn)
      index
    })
  assert list.sort(held, int.compare) == [0, 1, 2, 3]
  let Advanced(completed:, ..) =
    advance(
      path: soldier,
      faction: exile,
      book: book(rows: [], held: [51]),
      beaconed: [],
      subjects: list.map(held, use_of(creature: 19_161, index: _)),
    )
  assert completed == 1
}

// The rule queues the changed rows as the events come, so a later event counts over them
// and not over the saved rows alone.
pub fn what_an_event_owes_adds_to_what_is_owed_already_test() -> Nil {
  use <- owned_test.run(60_000)
  let owing = fn(held_book, creature) {
    path_mission.owing(
      tables: fixture_tables.shared(),
      path: soldier,
      faction: exile,
      book: held_book,
      beaconed: set.new(),
      subjects: [kill(creature:)],
    )
  }
  let saved = [row(mission: 1965, completed: False, word: 3, state: 0)]
  let after =
    book(rows: saved, held: [458])
    |> owing(34_900)
    |> owing(62_078)
  assert after.owed == [row(mission: 1965, completed: False, word: 5, state: 0)]
  assert after.rows == saved as "nothing is held until the store answers"
  assert owing(book(rows: saved, held: [458]), 19_234).owed == []
    as "a kill that moves no mission owes nothing"
}

/// The place at the WorldLocation2 row `location`, `off` units along x from it.
fn standing(location location: Int, off off: Float) -> start_place.Place {
  let assert Ok(row) =
    world_location2.get(
      tables: fixture_tables.shared(),
      id: WorldLocation2Id(location),
    )
    as "the fixture holds the location"
  let assert Ok(stand) =
    start_place.place(
      world_id: row.world_id,
      world_zone_id: row.world_zone_id,
      x: row.position0 +. off,
      y: row.position1,
      z: row.position2,
      facing: start_place.unturned,
    )
    as "a location is in a world"
  stand
}

/// A claim of a place: who claims what, standing where.
type Claimed {
  Claimed(
    path: Int,
    faction: Int,
    held: List(Int),
    rows: List(HeldPathMission),
    mission: Int,
    node: Int,
    stand: start_place.Place,
    dead: Bool,
    prerequisite: Bool,
  )
}

fn claim(of claimed: Claimed) -> Result(Book, path_mission.Refusal) {
  path_mission.placed(
    tables: fixture_tables.shared(),
    path: claimed.path,
    faction: claimed.faction,
    book: book(rows: claimed.rows, held: claimed.held),
    claim: path_mission.Claim(mission_id: claimed.mission, node: claimed.node),
    stand: claimed.stand,
    dead: claimed.dead,
    prerequisite_holds: fn(_) { claimed.prerequisite },
  )
}

pub fn a_place_is_refused_when_test() -> Nil {
  use <- owned_test.run(60_000)
  // Mission 35 (Exile Explorer, episode 9) has one place, at WorldLocation2 8912.
  let scout =
    Claimed(
      path: explorer,
      faction: exile,
      held: [9],
      rows: [],
      mission: 35,
      node: 0,
      stand: standing(location: 8912, off: 0.0),
      dead: False,
      prerequisite: True,
    )
  let assert Ok(taken) = claim(of: scout) as "the claim is accepted"
  assert taken.owed == [row(mission: 35, completed: True, word: 1, state: 0)]
    as "its one place completes it"
  list.each(
    [
      #(
        Claimed(..scout, stand: standing(location: 8912, off: 100.0)),
        path_mission.TooFar,
        "too far",
      ),
      #(Claimed(..scout, dead: True), path_mission.Dead, "dead"),
      #(Claimed(..scout, path: soldier), path_mission.NotListed, "other path"),
      #(
        Claimed(..scout, faction: dominion),
        path_mission.NotListed,
        "other side",
      ),
      #(
        Claimed(
          ..scout,
          faction: dominion,
          held: [17],
          mission: 1076,
          prerequisite: False,
        ),
        path_mission.PrerequisiteUnmet,
        "prerequisite unmet",
      ),
      #(Claimed(..scout, held: []), path_mission.NotListed, "episode not held"),
      #(
        Claimed(..scout, rows: [
          row(mission: 35, completed: True, word: 1, state: 0),
        ]),
        path_mission.Completed,
        "completed",
      ),
      // Vista 2203 (Dominion, episode 283) has three places, the first at 32622.
      #(
        Claimed(
          ..scout,
          faction: dominion,
          held: [283],
          rows: [row(mission: 2203, completed: False, word: 1, state: 0)],
          mission: 2203,
          stand: standing(location: 32_622, off: 0.0),
        ),
        path_mission.AlreadyClaimed,
        "bit set",
      ),
      #(Claimed(..scout, node: 1), path_mission.NoSuchPlace, "node too high"),
      #(
        Claimed(..scout, path: 1, held: [36], mission: 2120),
        path_mission.NotAPlaceMission,
        "a bounty has no places",
      ),
    ],
    fn(refused) {
      let #(claimed, refusal, because) = refused
      assert claim(of: claimed) == Error(refusal) as because
    },
  )
}

pub fn a_bounty_quest_sets_its_columns_bit_test() -> Nil {
  use <- owned_test.run(60_000)
  let bounties = fn(held, quests: List(Int)) {
    path_mission.bounties(
      tables: fixture_tables.shared(),
      path: 1,
      faction: exile,
      book: book(rows: [], held: [held]),
      quest_done: fn(quest) { list.contains(quests, quest) },
    ).owed
  }
  // PathSettlerSheriff 9 (mission 2120, episode 36) names Quest2 3889 alone; 15 (mission
  // 2165, episode 57) names 5002 and 5327.
  list.each(
    [
      #(36, [], [], "no quest done owes nothing"),
      #(
        36,
        [3889],
        [row(mission: 2120, completed: True, word: 1, state: 0)],
        "one quest",
      ),
      #(
        57,
        [5002, 5327],
        [row(mission: 2165, completed: True, word: 3, state: 0)],
        "two of two",
      ),
      #(
        57,
        [5327],
        [row(mission: 2165, completed: False, word: 2, state: 0)],
        "one of two",
      ),
    ],
    fn(case_) {
      let #(episode, quests, owed, because) = case_
      assert bounties(episode, quests) == owed as because
    },
  )
}
