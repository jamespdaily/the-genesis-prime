//// A contract turned in at a Protostar Contract Dispenser (`quest_turn_in.take`, with
//// `quest.is_contract_dispenser` and `contract_track.turn_in_points`). Expected values come from
//// these places, and never from the helpers that build the input.
//// - `0x140c49938` and `0x140479560.contract_mark` (the client facts): the player's turn-in of a
////   contract is received by a unit of interaction kind 85, which Creature2 `activationFlags`
////   0x8000000 marks (only Creature2 69721, the Protostar Contract Dispenser), within 6.0 meters
////   edge to edge. The client's near check (`0x14045a640`) tests the range only, so a dispenser
////   that is dead or Hostile still receives.
//// - `Quest2.flags` 0x80000 is a contract; the 0x035D that turns one in names reward id 0
////   (`Quest2Reward` rows of a contract are fixed rows, not choices).
//// - GameFormula 1193 holds the points of a contract quality, `dataint0` to `dataint03` for the
////   qualities 1 to 4 (Good 50, Excellent 150, Superb 450, Legendary 500), and
////   PeriodicQuestGroup `contractTypeEnum` 1 (PvP) and 2 (PvE) with `contractQualityEnum` says
////   the quality of each contract group: the fixture's groups 49 to 51 are the PvP ones of Good,
////   Excellent and Superb, 52 to 54 the PvE ones. RewardTrack 4 is the PvP track and 5 the PvE
////   track (`rewardTrackTypeEnum` 0 and 1). No group of the client has quality 4, so a Legendary
////   row is a planted edit of a group's `contractQualityEnum`.
//// - The server's choices, marked guesses: the points a quest with no group (10514 to 10517) and
////   a group of another type add are 0, and the points grow past the last milestone to the
////   32-bit word the client reads.
//// - The fixture's contracts: 9884 (group 49, PvP Good), 9886 (50, PvP Excellent), 9896 (51, PvP
////   Superb), 9880 (52, PvE Good), 9894 (53, PvE Excellent), 9910 (54, PvE Superb); each has one
////   fixed item row.

import character/quest/quest_turn_in_support as support
import genesis_prime/character/quest/quest
import genesis_prime/character/quest/quest_turn_in
import genesis_prime/data/table/creature2
import genesis_prime/data/table/game_formula
import genesis_prime/data/table/loader/store as table_store
import genesis_prime/data/table/quest2
import genesis_prime/platform/store/store.{
  type HeldRewardTrack, HeldRewardTrack, RewardTrackPoints,
}
import genesis_prime/shared/quest/quest_row
import gleam/dict
import gleam/int
import gleam/list
import gleam/option.{None, Some}
import gleam/set
import gleam/string
import support/character_tables
import support/client_tables
import support/fixture_tables
import support/planted_table.{Integer}
import support/quest_support
import tools/owned_test
import unitest

const dispenser = 69_721

/// The client's mark of the dispenser: Creature2 `activationFlags` bit 0x8000000.
const contract_mark = 0x8000000

const pvp_good = 9884

const pvp_excellent = 9886

const pvp_superb = 9896

const pve_good = 9880

const pve_excellent = 9894

const pve_superb = 9910

const pvp_track = 4

const pve_track = 5

fn at_dispenser(quest_id quest_id: Int, gap gap: Float) -> support.Scene {
  support.at_dispenser(quest_id:, gap:)
}

fn accepted(
  scene scene: support.Scene,
  tables tables: table_store.Tables,
) -> Bool {
  case support.taken(scene:, tables:) {
    quest_turn_in.Asks(..) -> True
    quest_turn_in.Refused(..) -> False
  }
}

/// The one log key a refused turn-in leaves, with its one warning.
fn refusal_key(
  scene scene: support.Scene,
  tables tables: table_store.Tables,
) -> String {
  let #(effects, logged) = support.refused(scene:, tables:)
  assert list.length(effects) == 1
    as "a refusal is one log line and nothing sent"
  let assert [key] = set.to_list(logged) as "one reason is logged"
  key
}

fn points_of(
  scene scene: support.Scene,
  tables tables: table_store.Tables,
) -> option.Option(store.RewardTrackPoints) {
  support.asked(scene:, tables:).0.track_points
}

pub fn the_only_creature_with_the_contract_mark_is_the_protostar_dispenser_test() -> Nil {
  use <- owned_test.run(60_000)
  use <- unitest.guard(client_tables.present())
  let tables = client_tables.shared()
  let marked =
    creature2.all(tables)
    |> list.filter(fn(row) {
      int.bitwise_and(row.activation_flags, contract_mark) != 0
    })
    |> list.map(fn(row) { row.id })
  assert marked == [dispenser] as "the client's table marks one creature"
  let found =
    creature2.all(tables)
    |> list.filter(quest.is_contract_dispenser)
    |> list.map(fn(row) { row.id })
  assert found == [dispenser]
    as "the rule finds the dispenser by the mark and no other creature"
}

pub fn a_contract_turn_in_needs_a_kind_85_unit_within_six_meters_edge_to_edge_test() -> Nil {
  use <- owned_test.run(60_000)
  let tables = character_tables.shared()
  list.each(
    [
      #(5.9, True, "inside the range"),
      #(6.0, True, "at the range, which the client's test includes"),
      #(6.01, False, "beyond the range"),
    ],
    fn(row) {
      let #(gap, expected, why) = row
      assert accepted(scene: at_dispenser(quest_id: pvp_good, gap:), tables:)
        == expected
        as why
    },
  )
}

pub fn a_contract_turn_in_with_no_dispenser_near_is_refused_test() -> Nil {
  use <- owned_test.run(60_000)
  let tables = character_tables.shared()
  let scene = support.scene(quest_id: pvp_good)
  assert refusal_key(
      scene: support.Scene(..scene, picture: dict.new()),
      tables:,
    )
    == "no dispenser"
    as "no unit shown"
  assert refusal_key(scene:, tables:) == "no dispenser"
    as "Dorian Walker, a creature that receives other quests, is shown and is no dispenser"
}

pub fn a_quest_giver_does_not_receive_a_contract_test() -> Nil {
  use <- owned_test.run(60_000)
  use tables <- support.with_changes(changes: [support.receiving(pvp_good)])
  assert refusal_key(scene: support.scene(quest_id: pvp_good), tables:)
    == "no dispenser"
    as "a creature whose row names the contract as a quest it receives is not the receiver"
}

pub fn the_dispenser_does_not_receive_a_plain_quest_test() -> Nil {
  use <- owned_test.run(60_000)
  let tables = character_tables.shared()
  assert refusal_key(scene: at_dispenser(quest_id: 10_520, gap: 1.0), tables:)
    == "no receiver"
    as "quest 10520 is no contract: only a creature that names it receives it"
}

pub fn a_contract_not_achieved_is_refused_test() -> Nil {
  use <- owned_test.run(60_000)
  let tables = character_tables.shared()
  let scene = at_dispenser(quest_id: pvp_good, gap: 1.0)
  list.each(
    [
      #([], "state 0", "the log holds no row of it"),
      #([quest_support.untouched(quest_id: pvp_good)], "state 1", "accepted"),
      #(
        [quest_support.completed(quest_id: pvp_good, at: 1)],
        "state 3",
        "completed",
      ),
    ],
    fn(row) {
      let #(log, key, why) = row
      assert refusal_key(scene: support.Scene(..scene, log:), tables:) == key
        as why
    },
  )
}

pub fn a_contract_turn_in_with_a_reward_id_is_refused_test() -> Nil {
  use <- owned_test.run(60_000)
  let tables = character_tables.shared()
  let scene = at_dispenser(quest_id: pvp_good, gap: 1.0)
  assert refusal_key(scene: support.Scene(..scene, reward_id: 6877), tables:)
    == "reward choice"
    as "a contract has no choice row, so a reward id other than 0 is one the client does not send"
}

pub fn a_contract_turn_in_adds_the_points_of_its_quality_test() -> Nil {
  use <- owned_test.run(60_000)
  let tables = character_tables.shared()
  list.each(
    [
      #(pvp_good, 50, "Good"),
      #(pvp_excellent, 150, "Excellent"),
      #(pvp_superb, 450, "Superb"),
    ],
    fn(row) {
      let #(quest_id, points, quality) = row
      assert points_of(scene: at_dispenser(quest_id:, gap: 1.0), tables:)
        == Some(RewardTrackPoints(
          held: HeldRewardTrack(
            reward_track_id: pvp_track,
            points: 0,
            claimed_mask: 0,
          ),
          after: points,
        ))
        as quality
    },
  )
  // No group of the client has quality 4, Legendary: the PvP Superb group is made one.
  use tables <- support.with_changes(changes: [
    #("PeriodicQuestGroup", 51, [#("contractQualityEnum", Integer(4))]),
  ])
  let assert Some(RewardTrackPoints(after:, ..)) =
    points_of(scene: at_dispenser(quest_id: pvp_superb, gap: 1.0), tables:)
    as "a Legendary contract adds points"
  assert after == 500 as "GameFormula 1193 dataint03"
}

pub fn a_contract_adds_its_points_to_the_track_of_its_type_test() -> Nil {
  use <- owned_test.run(60_000)
  let tables = character_tables.shared()
  list.each(
    [
      #(pvp_good, pvp_track, 50),
      #(pve_good, pve_track, 50),
      #(pve_excellent, pve_track, 150),
      #(pve_superb, pve_track, 450),
    ],
    fn(row) {
      let #(quest_id, track, points) = row
      assert points_of(scene: at_dispenser(quest_id:, gap: 1.0), tables:)
        == Some(RewardTrackPoints(
          held: HeldRewardTrack(
            reward_track_id: track,
            points: 0,
            claimed_mask: 0,
          ),
          after: points,
        ))
    },
  )
}

pub fn a_contract_with_no_group_turns_in_and_adds_no_points_test() -> Nil {
  use <- owned_test.run(60_000)
  use <- unitest.guard(client_tables.present())
  let tables = client_tables.shared()
  list.each([10_514, 10_515, 10_516, 10_517], fn(quest_id) {
    let scene = support.at_dispenser_in(quest_id:, tables:)
    assert points_of(scene:, tables:) == None
      as "a contract no periodic group holds adds no points (a marked guess: the client names no quality for it)"
  })
}

pub fn turn_in_points_add_to_the_held_points_and_keep_the_claimed_mask_test() -> Nil {
  use <- owned_test.run(60_000)
  let tables = character_tables.shared()
  let held = [
    HeldRewardTrack(reward_track_id: pve_track, points: 700, claimed_mask: 1),
    HeldRewardTrack(reward_track_id: pvp_track, points: 200, claimed_mask: 5),
  ]
  let scene =
    support.Scene(
      ..at_dispenser(quest_id: pvp_excellent, gap: 1.0),
      reward_tracks: held,
    )
  assert points_of(scene:, tables:)
    == Some(RewardTrackPoints(
      held: HeldRewardTrack(
        reward_track_id: pvp_track,
        points: 200,
        claimed_mask: 5,
      ),
      after: 350,
    ))
    as "the track of the contract's type is the one raised, and its mask is the one held"
}

pub fn a_track_with_no_row_starts_from_zero_points_test() -> Nil {
  use <- owned_test.run(60_000)
  let tables = character_tables.shared()
  let scene =
    support.Scene(..at_dispenser(quest_id: pve_good, gap: 1.0), reward_tracks: [
      HeldRewardTrack(reward_track_id: pvp_track, points: 900, claimed_mask: 3),
    ])
  assert points_of(scene:, tables:)
    == Some(RewardTrackPoints(
      held: HeldRewardTrack(
        reward_track_id: pve_track,
        points: 0,
        claimed_mask: 0,
      ),
      after: 50,
    ))
    as "the held row is of the PvP track: the PvE track holds nothing"
}

pub fn track_points_stop_at_the_32_bit_word_test() -> Nil {
  use <- owned_test.run(60_000)
  let tables = character_tables.shared()
  let word = 4_294_967_295
  let held: HeldRewardTrack =
    HeldRewardTrack(
      reward_track_id: pvp_track,
      points: word - 100,
      claimed_mask: 0,
    )
  let scene =
    support.Scene(
      ..at_dispenser(quest_id: pvp_excellent, gap: 1.0),
      reward_tracks: [held],
    )
  assert points_of(scene:, tables:)
    == Some(RewardTrackPoints(held:, after: word))
    as "the client's word holds 32 bits: 150 points stop at its last value (the server's choice)"
}

pub fn every_contract_quest_turns_in_with_reward_zero_test() -> Nil {
  use <- owned_test.run(60_000)
  use <- unitest.guard(client_tables.present())
  let tables = client_tables.shared()
  let contracts =
    quest2.all(tables)
    |> list.filter(quest_row.is_contract)
  assert list.length(contracts) == 55
    as "the client's Quest2 table holds 55 rows of flag 0x80000"
  list.each(contracts, fn(row) {
    assert accepted(
      scene: support.at_dispenser_in(quest_id: row.id, tables:),
      tables:,
    )
      as {
        "contract " <> int.to_string(row.id) <> " is turned in with reward id 0"
      }
  })
}

pub fn quest_turn_in_gaps_no_longer_list_contracts_test() -> Nil {
  use <- owned_test.run(60_000)
  use <- unitest.tag("gaps")
  let tables = character_tables.shared()
  let assert quest_turn_in.Asks(effects:, logged:, ..) =
    support.taken(scene: at_dispenser(quest_id: pvp_good, gap: 1.0), tables:)
    as "a contract at the dispenser is turned in"
  assert effects == []
    as "no line says the contract's reward is left out: the points are given"
  assert set.to_list(logged) == []
  assert list.filter(quest_turn_in.gaps(), fn(entry) {
      string.contains(string.lowercase(entry.missing), "contract")
    })
    == []
    as "no turn-in gap is about contracts"
}

pub fn a_load_without_the_points_formula_row_fails_test() -> Nil {
  use <- owned_test.run(60_000)
  assert list.flat_map(quest_turn_in.requirements(), fn(requirement) {
      requirement.missing(fixture_tables.shared())
    })
    == []
    as "the requirements hold on the client's rows"
  let assert Ok(rows) =
    fixture_tables.remove(
      rows: fixture_tables.rows(),
      table: "GameFormula",
      id: 1193,
    )
    as "the client's table holds GameFormula 1193"
  assert fixture_tables.edited(
      rows:,
      entries: [game_formula.entry()],
      requirements: quest_turn_in.requirements(),
      derivations: [],
    )
    == Error(table_store.RowMissing(
      from_table: "the server's contract points",
      column: "GameFormula id",
      to_table: "GameFormula",
      id: 1193,
    ))
    as "the points come from GameFormula 1193, so a load without the row fails"
}
