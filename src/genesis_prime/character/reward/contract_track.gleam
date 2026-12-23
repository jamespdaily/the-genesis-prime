//// The two reward tracks of the Contracts window, one for each kind of contract: the PvP track
//// and the PvE track. The window draws only when the client holds an active track of each kind
//// and a reward for every milestone (`Contracts.DrawRewards`).
////
//// ```
//// load: RewardTrack 4 and 5 ─▶ costs (the client's reader keeps them, `milestones_of`)
//// load: RewardTrackRewards + Prerequisite ─▶ a candidate row for each milestone, class and faction
//// play: held rows ─▶ judged ─▶ kept rows ─▶ entries (one reward id for each milestone) ─▶ 0x07D3
//// ```
////
//// - Each kind has exactly one RewardTrack row, so that row is the active track of its kind and
////   the active bit is always 1 (`RewardTrack.rewardTrackTypeEnum`: 0 PvP, 1 PvE).
//// - The costs are those up to the first 0, never below the one before, at least one and at
////   most ten (`0x1404d2150`).
//// - A row of RewardTrackRewards is a candidate for milestone `i` when its `rewardPointFlags`
////   holds bit `i` and the class and base faction pass its Prerequisite row: the types 3 (class)
////   and 250 (base faction) are the only conditions those rows hold.
//// - The client shows a reward only when exactly one candidate passes (`0x1406ba350`), so the
////   server sends one id for each milestone; which of the equal rows is the server's guess:
////   the character's number modulo the count of candidates, in id order.
//// - The client drops a track whose reward id has no RewardTrackRewards row (`0x1404d1230`).

import genesis_prime/character/item/currency
import genesis_prime/character/reward/rotation.{type Rotation}
import genesis_prime/data/gap
import genesis_prime/data/kind/currency_kind
import genesis_prime/data/message/bit_stream
import genesis_prime/data/message/reward_track_entry.{
  type RewardTrackEntry, RewardTrackEntry,
}
import genesis_prime/data/message/reward_track_progress.{RewardTrackProgress}
import genesis_prime/data/message/reward_track_update.{RewardTrackUpdate}
import genesis_prime/data/message/reward_tracks_reload.{RewardTracksReload}
import genesis_prime/data/table/game_formula
import genesis_prime/data/table/id.{
  GameFormulaId, PrerequisiteId, RewardTrackId, RewardTrackRewardsId,
}
import genesis_prime/data/table/loader/store as table_store
import genesis_prime/data/table/periodic_quest_group
import genesis_prime/data/table/prerequisite as prerequisite_table
import genesis_prime/data/table/quest2.{type Quest2}
import genesis_prime/data/table/reward_track
import genesis_prime/data/table/reward_track_rewards
import genesis_prime/platform/socket/frame.{type Frame, Frame}
import genesis_prime/platform/store/store.{type HeldRewardTrack, HeldRewardTrack}
import genesis_prime/shared/item/item_frame
import genesis_prime/shared/item/loadout
import genesis_prime/shared/quest/prerequisite
import gleam/bool
import gleam/dict.{type Dict}
import gleam/int
import gleam/list
import gleam/option.{type Option, None, Some}
import gleam/order
import gleam/result
import gleam/set
import gleam/string

/// The RewardTrack row of the PvP contracts (`rewardTrackTypeEnum` 0).
const pvp_track = 4

/// The RewardTrack row of the PvE contracts (`rewardTrackTypeEnum` 1).
const pve_track = 5

/// `rewardTrackTypeEnum` of the Challenge tracks (`RewardTrackType.Challenge`, fact
/// `opcode.0x7cd`'s registrar record), the tracks a completed challenge adds points to.
const challenge_track_type = 3

/// What `RewardTrack.rewardTrackTypeEnum` names, for the two kinds the window holds: the one
/// place the server reads that number.
type TrackKind {
  PvpContracts
  PveContracts
  OtherKind(number: Int)
}

fn kind_of(number: Int) -> TrackKind {
  case number {
    0 -> PvpContracts
    1 -> PveContracts
    other -> OtherKind(number: other)
  }
}

fn number_of(kind: TrackKind) -> Int {
  case kind {
    PvpContracts -> 0
    PveContracts -> 1
    OtherKind(number:) -> number
  }
}

/// Each contract track in the order the window reads them, with its kind.
const contract_tracks = [#(pvp_track, PvpContracts), #(pve_track, PveContracts)]

/// The most costs a RewardTrack row holds: the client keeps at most ten milestones
/// (`0x1404d2150`).
const most_milestones = 10

/// The Prerequisite condition type of a class (`Prerequisite.prerequisiteTypeId.3`).
const class_condition = 3

/// The Prerequisite condition type of a base faction (`Prerequisite.prerequisiteTypeId.250`).
const base_faction_condition = 250

/// What a list of costs gives, or why the client's reader refuses it.
pub type MilestoneError {
  /// The first cost is 0: the track has no milestone.
  NoFirstCost
  /// The cost at the index is below the one before it.
  CostBelowThePrevious(index: Int)
  /// More than ten costs.
  MoreThanTenCosts
}

/// The costs up to the first 0, as the client's reader keeps them (`0x1404d2150`): at least
/// one, at most ten, none below the one before it.
pub fn milestones_of(
  costs costs: List(Int),
) -> Result(List(Int), MilestoneError) {
  use <- bool.guard(
    list.length(costs) > most_milestones,
    Error(MoreThanTenCosts),
  )
  let kept = list.take_while(costs, fn(cost) { cost != 0 })
  case kept {
    [] -> Error(NoFirstCost)
    _ -> {
      let below =
        list.window_by_2(kept)
        |> list.index_map(fn(pair, index) { #(index + 1, pair) })
        |> list.find(fn(found) { found.1.1 < found.1.0 })
      case below {
        Ok(#(index, _)) -> Error(CostBelowThePrevious(index:))
        Error(Nil) -> Ok(kept)
      }
    }
  }
}

/// The two tracks, as the load builds them: the costs of each track's milestones.
pub type ContractTracks {
  ContractTracks(tracks: Dict(Int, List(Int)))
}

/// The tracks as the tables' load builds them once. A missing row, a row of another type,
/// a track with a parent, a second row of a kind, costs the client's reader refuses, or a
/// milestone with no candidate row for a class and faction a player can make fails the load.
pub fn derivation() -> table_store.Derivation {
  table_store.derivation(key: tracks_key, build: fn(tables) {
    build(tables)
    |> result.map_error(unproven_text)
  })
}

const tracks_key: table_store.DerivedKey(ContractTracks) =
  table_store.DerivedKey("ContractTracks")

/// Why the tables cannot give the window a milestone, a track or a reward.
pub type Unproven {
  /// The table has no RewardTrack row for a track the window needs.
  TrackMissing(track_id: Int)
  /// The track's row is of another kind than the window needs.
  TrackOfAnotherKind(track_id: Int, found: Int, wanted: Int)
  /// The track has a parent, so its value would be sent as 0.
  TrackHasParent(track_id: Int, parent: Int)
  /// A second row of the kind exists, so which is active is not the server's to say.
  TrackNotAlone(track_id: Int, kind: Int)
  /// The costs break a limit of the client's reader.
  CostsRefused(track_id: Int, error: MilestoneError)
  /// No row passes for the class and faction at the milestone.
  NoRewardPasses(place: Place)
  /// A candidate row names a Prerequisite the server cannot judge.
  RewardNotJudged(place: Place, reward_id: Int, why: Unjudged)
}

/// A milestone of a track, for a class and a faction.
pub type Place {
  Place(track_id: Int, milestone: Int, class_id: Int, faction_id: Int)
}

/// Why a Prerequisite row cannot be judged.
pub type Unjudged {
  PrerequisiteMissing(prerequisite_id: Int)
  ConditionNotRead(prerequisite_id: Int, condition_type: Int)
}

/// The words that name why the load fails or a play is refused.
pub fn unproven_text(unproven: Unproven) -> String {
  case unproven {
    TrackMissing(track_id:) ->
      track_name(track_id)
      <> " is missing: the Contracts window needs an active track of each kind"
    TrackOfAnotherKind(track_id:, found:, wanted:) ->
      track_name(track_id)
      <> " is of type "
      <> int.to_string(found)
      <> ", the Contracts window needs type "
      <> int.to_string(wanted)
    TrackHasParent(track_id:, parent:) ->
      track_name(track_id)
      <> " has the parent RewardTrack "
      <> int.to_string(parent)
      <> ": the value of a child track is sent as 0, which only a track with no parent is safe with"
    TrackNotAlone(track_id:, kind:) ->
      track_name(track_id)
      <> " is not the only track of type "
      <> int.to_string(kind)
      <> ": which one is active needs the choose message, which the server does not read"
    CostsRefused(track_id:, error:) ->
      track_name(track_id)
      <> ": "
      <> case error {
        NoFirstCost -> "the first cost is 0, so the track has no milestone"
        CostBelowThePrevious(index:) ->
          "the cost at index "
          <> int.to_string(index)
          <> " is below the one before it, which the client's reader refuses"
        MoreThanTenCosts -> "more costs than the ten the client's reader keeps"
      }
    NoRewardPasses(place:) ->
      place_name(place)
      <> " has no RewardTrackRewards row the class and faction pass: the window cannot draw a milestone with no reward"
    RewardNotJudged(place:, reward_id:, why:) ->
      place_name(place)
      <> ": RewardTrackRewards "
      <> int.to_string(reward_id)
      <> case why {
        PrerequisiteMissing(prerequisite_id:) ->
          " names Prerequisite "
          <> int.to_string(prerequisite_id)
          <> ", which the table lacks"
        ConditionNotRead(prerequisite_id:, condition_type:) ->
          " names Prerequisite "
          <> int.to_string(prerequisite_id)
          <> ", which holds the condition type "
          <> int.to_string(condition_type)
          <> " the server does not read for a reward"
      }
  }
}

fn track_name(track_id: Int) -> String {
  "RewardTrack " <> int.to_string(track_id)
}

fn place_name(place: Place) -> String {
  track_name(place.track_id)
  <> " milestone "
  <> int.to_string(place.milestone)
  <> " class "
  <> int.to_string(place.class_id)
  <> " faction "
  <> int.to_string(place.faction_id)
}

fn build(tables: table_store.Tables) -> Result(ContractTracks, Unproven) {
  use costs <- result.try(
    list.try_map(contract_tracks, fn(track) {
      let #(track_id, kind) = track
      use costs <- result.map(track_costs(tables:, track_id:, kind:))
      #(track_id, costs)
    }),
  )
  use Nil <- result.map(
    list.try_each(players(tables:), fn(player) {
      list.try_each(costs, fn(track) {
        let #(track_id, milestones) = track
        list.index_map(milestones, fn(_, milestone) { milestone })
        |> list.try_each(fn(milestone) {
          candidates(
            tables:,
            track_id:,
            milestone:,
            class_id: player.0,
            faction_id: player.1,
          )
          |> result.map(fn(_) { Nil })
        })
      })
    }),
  )
  ContractTracks(tracks: dict.from_list(costs))
}

/// The costs of a track whose row must exist with the type of its kind.
fn track_costs(
  tables tables: table_store.Tables,
  track_id track_id: Int,
  kind kind: TrackKind,
) -> Result(List(Int), Unproven) {
  use row <- result.try(
    reward_track.get(tables:, id: RewardTrackId(track_id))
    |> result.replace_error(TrackMissing(track_id:)),
  )
  use <- bool.guard(
    kind_of(row.reward_track_type_enum) != kind,
    Error(TrackOfAnotherKind(
      track_id:,
      found: row.reward_track_type_enum,
      wanted: number_of(kind),
    )),
  )
  use <- bool.guard(
    row.reward_track_id_parent != 0,
    Error(TrackHasParent(track_id:, parent: row.reward_track_id_parent)),
  )
  use <- bool.guard(
    list.any(reward_track.all(tables), fn(other) {
      other.id != track_id && kind_of(other.reward_track_type_enum) == kind
    }),
    Error(TrackNotAlone(track_id:, kind: number_of(kind))),
  )
  costs_of(row:)
}

/// The costs of a track row's milestones, as the client's reader keeps them.
fn costs_of(row row: reward_track.RewardTrack) -> Result(List(Int), Unproven) {
  milestones_of(costs: [
    row.reward_point_cost00,
    row.reward_point_cost01,
    row.reward_point_cost02,
    row.reward_point_cost03,
    row.reward_point_cost04,
    row.reward_point_cost05,
    row.reward_point_cost06,
    row.reward_point_cost07,
    row.reward_point_cost08,
    row.reward_point_cost09,
  ])
  |> result.map_error(fn(error) { CostsRefused(track_id: row.id, error:) })
}

/// The class and faction of each character a player can make: the enabled CharacterCreation
/// rows, as the loadouts read them (`genesis_prime/shared/item/loadout`).
fn players(tables tables: table_store.Tables) -> List(#(Int, Int)) {
  loadout.playable_rows(tables:)
  |> list.map(fn(row) { #(row.class_id, row.faction_id) })
  |> set.from_list
  |> set.to_list
  |> list.sort(fn(left, right) {
    int.compare(left.0, right.0)
    |> order.break_tie(int.compare(left.1, right.1))
  })
}

/// The RewardTrackRewards ids a milestone of a track may give a class and faction, in id
/// order; a milestone with none, or a candidate whose Prerequisite row the server does not
/// read, is the reason the load fails.
fn candidates(
  tables tables: table_store.Tables,
  track_id track_id: Int,
  milestone milestone: Int,
  class_id class_id: Int,
  faction_id faction_id: Int,
) -> Result(Rotation, Unproven) {
  let bit = int.bitwise_shift_left(1, milestone)
  let place = Place(track_id:, milestone:, class_id:, faction_id:)
  use passing <- result.try(
    reward_track_rewards.all(tables)
    |> list.filter(fn(row) {
      row.reward_track_id == track_id
      && int.bitwise_and(row.reward_point_flags, bit) != 0
    })
    |> list.try_fold([], fn(passing, row) {
      use passed <- result.map(
        passes(
          tables:,
          prerequisite_id: row.prerequisite_id,
          class_id:,
          faction_id:,
        )
        |> result.map_error(fn(why) {
          RewardNotJudged(place:, reward_id: row.id, why:)
        }),
      )
      case passed {
        True -> [row.id, ..passing]
        False -> passing
      }
    }),
  )
  rotation.from_ids(ids: list.sort(passing, int.compare))
  |> result.replace_error(NoRewardPasses(place:))
}

/// Whether a class and base faction pass the Prerequisite row of a reward row. Id 0 has no
/// row and passes (`0x140758020`). The conditions kept are those up to the first type 0 and
/// the row passes when all of them do, or any of them with flags bit 0 (`0x1404a1ca0`); a
/// type other than class and base faction is a reason the server cannot judge the row.
fn passes(
  tables tables: table_store.Tables,
  prerequisite_id prerequisite_id: Int,
  class_id class_id: Int,
  faction_id faction_id: Int,
) -> Result(Bool, Unjudged) {
  use <- bool.guard(prerequisite_id == 0, Ok(True))
  use row <- result.try(
    prerequisite_table.get(tables:, id: PrerequisiteId(prerequisite_id))
    |> result.replace_error(PrerequisiteMissing(prerequisite_id:)),
  )
  let conditions =
    [
      #(row.prerequisite_type_id0, row.prerequisite_comparison_id0, row.value0),
      #(row.prerequisite_type_id1, row.prerequisite_comparison_id1, row.value1),
      #(row.prerequisite_type_id2, row.prerequisite_comparison_id2, row.value2),
    ]
    |> list.take_while(fn(condition) { condition.0 != 0 })
  use held <- result.map(
    list.try_map(conditions, fn(condition) {
      let #(type_id, comparison, value) = condition
      let measured = case type_id == class_condition {
        True -> Ok(class_id)
        False ->
          case type_id == base_faction_condition {
            True -> Ok(faction_id)
            False ->
              Error(ConditionNotRead(prerequisite_id:, condition_type: type_id))
          }
      }
      use measured <- result.map(measured)
      prerequisite.compare(
        relation: prerequisite.relation_of(code: comparison),
        measured:,
        value:,
      )
    }),
  )
  case int.bitwise_and(row.flags, 1) {
    0 -> list.all(held, fn(passed) { passed })
    _ -> list.any(held, fn(passed) { passed })
  }
}

/// The costs of a track's milestones, as the load read them; none for a track the window
/// does not hold.
pub fn milestone_costs(
  tables tables: table_store.Tables,
  reward_track_id reward_track_id: Int,
) -> List(Int) {
  let ContractTracks(tracks:) = table_store.derived(tables:, key: tracks_key)
  dict.get(tracks, reward_track_id) |> result.unwrap([])
}

/// The facts of a character the candidate rows are judged by.
pub type TrackOwner {
  TrackOwner(character_number: Int, class_id: Int, faction_id: Int)
}

/// The two tracks' entries for 0x07D3, the PvP track first: the held points and claimed mask
/// of each (0 when no row is held), one reward id for each milestone, and the active bit,
/// which each kind's one track always has. A track the character holds no row for is sent
/// with no points.
pub fn entries(
  tables tables: table_store.Tables,
  owner owner: TrackOwner,
  held held: List(HeldRewardTrack),
) -> Result(List(RewardTrackEntry), Unproven) {
  list.try_map(contract_tracks, fn(track) {
    let #(track_id, _) = track
    use reward_ids <- result.map(reward_ids_of(
      tables:,
      owner:,
      track_id:,
      costs: milestone_costs(tables:, reward_track_id: track_id),
    ))
    let row = held_row(held:, track_id:)
    RewardTrackEntry(
      reward_track_id: track_id,
      points: row.points,
      claimed_milestones: row.claimed_mask,
      field_5: 0,
      reward_ids:,
      active: 1,
    )
  })
}

/// The reward id of each milestone of a track: the one the character's turn picks among the rows
/// the milestone may give its class and faction.
fn reward_ids_of(
  tables tables: table_store.Tables,
  owner owner: TrackOwner,
  track_id track_id: Int,
  costs costs: List(Int),
) -> Result(List(Int), Unproven) {
  list.index_map(costs, fn(_, milestone) { milestone })
  |> list.try_map(fn(milestone) {
    use rewards <- result.map(candidates(
      tables:,
      track_id:,
      milestone:,
      class_id: owner.class_id,
      faction_id: owner.faction_id,
    ))
    rotation.at(rotation: rewards, turn: owner.character_number)
  })
}

/// The entry for 0x07CD of a Challenge track (type 3) holding the points the character has earned
/// in it, with no milestone claimed and the active bit set: the client makes the entry the active
/// track of its type, and a challenge track is not a kind the server judges alone (`track_costs`),
/// so its costs and rewards are read here from the row. The claimed mask and the active bit are
/// guesses.
pub fn challenge_entry(
  tables tables: table_store.Tables,
  owner owner: TrackOwner,
  reward_track_id track_id: Int,
  points points: Int,
) -> Result(RewardTrackEntry, Unproven) {
  use row <- result.try(
    reward_track.get(tables:, id: RewardTrackId(track_id))
    |> result.replace_error(TrackMissing(track_id:)),
  )
  use <- bool.guard(
    row.reward_track_type_enum != challenge_track_type,
    Error(TrackOfAnotherKind(
      track_id:,
      found: row.reward_track_type_enum,
      wanted: challenge_track_type,
    )),
  )
  use costs <- result.try(costs_of(row:))
  use reward_ids <- result.map(reward_ids_of(tables:, owner:, track_id:, costs:))
  RewardTrackEntry(
    reward_track_id: track_id,
    points:,
    claimed_milestones: 0,
    field_5: 0,
    reward_ids:,
    active: 1,
  )
}

/// The 0x07CD that shows one reward track entry.
pub fn entry_frame(entry entry: RewardTrackEntry) -> Frame {
  Frame(
    message_id: reward_track_update.message_id,
    body: bit_stream.must(RewardTrackUpdate(entry:), reward_track_update.encode),
  )
}

/// A held row the tables do not allow.
pub type Dropped {
  /// The table has no RewardTrack row for the id.
  UnknownTrack(reward_track_id: Int)
  /// The track is not one of the two the Contracts window holds.
  NotAContractTrack(reward_track_id: Int)
  /// A milestone bit is claimed past the track's last milestone.
  ClaimsPastMilestones(reward_track_id: Int, claimed_mask: Int)
}

/// The held rows judged against the tables.
pub type Judged {
  Judged(kept: List(HeldRewardTrack), dropped: List(Dropped))
}

/// The held rows the tables allow, and the rest, in the order they were held. Nothing is
/// clamped: a row that breaks a limit is dropped whole.
pub fn judged(
  tables tables: table_store.Tables,
  held held: List(HeldRewardTrack),
) -> Judged {
  list.fold(held, Judged(kept: [], dropped: []), fn(judged, row) {
    let fault = fault_of(tables:, row:)
    case fault {
      Ok(Nil) -> Judged(..judged, kept: list.append(judged.kept, [row]))
      Error(dropped) ->
        Judged(..judged, dropped: list.append(judged.dropped, [dropped]))
    }
  })
}

fn fault_of(
  tables tables: table_store.Tables,
  row row: HeldRewardTrack,
) -> Result(Nil, Dropped) {
  let track_id = row.reward_track_id
  case reward_track.get(tables:, id: RewardTrackId(track_id)) {
    Error(_) -> Error(UnknownTrack(reward_track_id: track_id))
    Ok(_) ->
      case is_contract_track(track_id:) {
        False -> Error(NotAContractTrack(reward_track_id: track_id))
        True -> {
          let milestones =
            list.length(milestone_costs(tables:, reward_track_id: track_id))
          case row.claimed_mask >= int.bitwise_shift_left(1, milestones) {
            True ->
              Error(ClaimsPastMilestones(
                reward_track_id: track_id,
                claimed_mask: row.claimed_mask,
              ))
            False -> Ok(Nil)
          }
        }
      }
  }
}

/// The sentence a warning of dropped rows ends with, one clause for each row.
pub fn dropped_text(dropped dropped: List(Dropped)) -> String {
  list.map(dropped, fn(row) {
    case row {
      UnknownTrack(reward_track_id:) ->
        "reward track "
        <> int.to_string(reward_track_id)
        <> " has no RewardTrack row"
      NotAContractTrack(reward_track_id:) ->
        "reward track "
        <> int.to_string(reward_track_id)
        <> " is not a contract track"
      ClaimsPastMilestones(reward_track_id:, claimed_mask:) ->
        "reward track "
        <> int.to_string(reward_track_id)
        <> " has claimed milestones past its last (mask "
        <> int.to_string(claimed_mask)
        <> ")"
    }
  })
  |> string.join("; ")
}

/// 0x07D3 for the entries.
pub fn frame(entries entries: List(RewardTrackEntry)) -> Frame {
  Frame(
    message_id: reward_tracks_reload.message_id,
    body: bit_stream.must(
      RewardTracksReload(tracks: entries),
      reward_tracks_reload.encode,
    ),
  )
}

/// A milestone claim the client's own check allows and the tables give: what the store is asked
/// to save and what the client is told.
pub type Claim {
  Claim(
    /// The claimed mask the track must hold for the claim to be saved.
    expected_mask: Int,
    /// The track's row after the claim: the same points, the milestone's bit set.
    row: HeldRewardTrack,
    /// What the chosen slot gives.
    choice: Choice,
    /// The credits held after the reward's credits are added under the cap (the credits held
    /// when the reward pays none).
    credits_after: Int,
  )
}

/// What the chosen slot of a reward gives.
pub type Choice {
  /// An Item2 row and how many of it, for the bags.
  ChosenItem(item2_id: Int, amount: Int)
  /// An AccountItem row, for the account's inventory.
  ChosenAccountItem(account_item_id: Int)
}

/// Why a claim is refused: nothing is sent and nothing is written.
pub type Refusal {
  /// No RewardTrackRewards row of a contract track has the id.
  NoSuchReward(reward_id: Int)
  /// The id is a reward of the track, but not the one the server sent this character for any
  /// milestone.
  NotSentToThisCharacter(reward_id: Int)
  /// The milestone's bit is already claimed.
  AlreadyClaimed(milestone: Int)
  /// The track's points are below the milestone's cost.
  CostNotReached(points: Int, cost: Int)
  /// The reward has no choice at the index.
  NoSuchChoice(choice_index: Int, choices: Int)
  /// The reward kind of the chosen slot is one the server does not give.
  ChoiceNotRead(kind: Int)
  /// The reward's currency is one the server does not pay with a claim.
  CurrencyNotRead(currency_type_id: Int)
  /// The tables give this character no reward for the track.
  NotJudged(unproven: Unproven)
}

/// The claim of the milestone whose reward is `reward_id`, with the choice `choice_index`,
/// for a character holding `held` and `credits_held`: the client's own check
/// (`RewardTrackCanClaim`) must hold, the id must be the one the server sent this character for
/// the milestone, and the chosen slot must be one the server gives.
pub fn claim(
  tables tables: table_store.Tables,
  owner owner: TrackOwner,
  held held: List(HeldRewardTrack),
  reward_id reward_id: Int,
  choice_index choice_index: Int,
  credits_held credits_held: Int,
) -> Result(Claim, Refusal) {
  use reward <- result.try(
    reward_track_rewards.get(tables:, id: RewardTrackRewardsId(reward_id))
    |> result.replace_error(NoSuchReward(reward_id:)),
  )
  let track_id = reward.reward_track_id
  use <- bool.guard(
    !is_contract_track(track_id:),
    Error(NoSuchReward(reward_id:)),
  )
  let costs = milestone_costs(tables:, reward_track_id: track_id)
  use sent <- result.try(
    reward_ids_of(tables:, owner:, track_id:, costs:)
    |> result.map_error(fn(unproven) { NotJudged(unproven:) }),
  )
  use milestone <- result.try(
    list.index_map(sent, fn(id, milestone) { #(id, milestone) })
    |> list.find(fn(pair) { pair.0 == reward_id })
    |> result.map(fn(pair) { pair.1 })
    |> result.replace_error(NotSentToThisCharacter(reward_id:)),
  )
  let HeldRewardTrack(points:, claimed_mask:, ..) = held_row(held:, track_id:)
  let bit = int.bitwise_shift_left(1, milestone)
  use <- bool.guard(
    int.bitwise_and(claimed_mask, bit) != 0,
    Error(AlreadyClaimed(milestone:)),
  )
  let cost = list.drop(costs, milestone) |> list.first |> result.unwrap(0)
  use <- bool.guard(points < cost, Error(CostNotReached(points:, cost:)))
  let slots = choice_slots(reward)
  use #(kind, id, amount) <- result.try(
    list.drop(slots, choice_index)
    |> list.first
    |> result.replace_error(NoSuchChoice(
      choice_index:,
      choices: list.length(slots),
    )),
  )
  use choice <- result.try(case kind, amount {
    kind, amount if kind == item2_kind -> Ok(ChosenItem(item2_id: id, amount:))
    kind, 1 if kind == account_item_kind ->
      Ok(ChosenAccountItem(account_item_id: id))
    _, _ -> Error(ChoiceNotRead(kind:))
  })
  use credits_after <- result.map(credits_after(tables:, reward:, credits_held:))
  Claim(
    expected_mask: claimed_mask,
    row: HeldRewardTrack(
      reward_track_id: track_id,
      points:,
      claimed_mask: int.bitwise_or(claimed_mask, bit),
    ),
    choice:,
    credits_after:,
  )
}

/// Whether the RewardTrack id is one of the two Contracts tracks.
fn is_contract_track(track_id track_id: Int) -> Bool {
  list.any(contract_tracks, fn(track) { track.0 == track_id })
}

/// The row the character holds for a track: its points and claimed mask, none and nothing
/// claimed for a track with no row.
fn held_row(
  held held: List(HeldRewardTrack),
  track_id track_id: Int,
) -> HeldRewardTrack {
  list.find(held, fn(row) { row.reward_track_id == track_id })
  |> result.unwrap(HeldRewardTrack(
    reward_track_id: track_id,
    points: 0,
    claimed_mask: 0,
  ))
}

/// The slot kind of an Item2 choice: 0 is an Item2 row and 1 an AccountItem row. The client's
/// tables do not name the kinds of `rewardTrackRewardTypeEnum`, so this reading is a guess.
const item2_kind = 0

/// The slot kind of an AccountItem choice. Every such slot of the contract tracks gives one, so
/// a slot of more than one is not read.
const account_item_kind = 1

/// The choices of a reward in slot order, each its kind, id and count: a slot exists when its
/// id is not 0 and its count is above 0, a guess, as the client's reader of the slots was not traced.
fn choice_slots(
  reward: reward_track_rewards.RewardTrackRewards,
) -> List(#(Int, Int, Int)) {
  [
    #(
      reward.reward_track_reward_type_enum00,
      reward.reward_choice_id00,
      reward.reward_choice_count00,
    ),
    #(
      reward.reward_track_reward_type_enum01,
      reward.reward_choice_id01,
      reward.reward_choice_count01,
    ),
    #(
      reward.reward_track_reward_type_enum02,
      reward.reward_choice_id02,
      reward.reward_choice_count02,
    ),
  ]
  |> list.filter(fn(slot) { slot.1 != 0 && slot.2 > 0 })
}

/// The credits held after the reward's credits are added: only credits (currency 1) are paid
/// with a claim, a guess from the claim of bezgelor's `rewards/tracks.ex`, which pays the
/// reward's currency with the item.
fn credits_after(
  tables tables: table_store.Tables,
  reward reward: reward_track_rewards.RewardTrackRewards,
  credits_held credits_held: Int,
) -> Result(Int, Refusal) {
  case
    reward.currency_amount > 0,
    currency_kind.kind_of(number: reward.currency_type_id)
  {
    False, _ -> Ok(credits_held)
    True, currency_kind.Credits ->
      Ok(currency.added(
        held: credits_held,
        paid: reward.currency_amount,
        cap: currency.cap(tables:, currency_type_id: currency.credits_type),
      ))
    True, _ -> Error(CurrencyNotRead(currency_type_id: reward.currency_type_id))
  }
}

/// The words that name why a claim is refused.
pub fn refusal_text(refusal refusal: Refusal) -> String {
  case refusal {
    NoSuchReward(reward_id:) ->
      "no reward track holds the reward " <> int.to_string(reward_id)
    NotSentToThisCharacter(reward_id:) ->
      "the reward "
      <> int.to_string(reward_id)
      <> " is not the one the server sent this character for any milestone"
    AlreadyClaimed(milestone:) ->
      "milestone " <> int.to_string(milestone) <> " is already claimed"
    CostNotReached(points:, cost:) ->
      "the track holds "
      <> int.to_string(points)
      <> " points and the milestone costs "
      <> int.to_string(cost)
    NoSuchChoice(choice_index:, choices:) ->
      "the reward has "
      <> int.to_string(choices)
      <> " choices and the client chose "
      <> int.to_string(choice_index)
    ChoiceNotRead(kind:) ->
      "the chosen reward is of kind "
      <> int.to_string(kind)
      <> ", which the server does not give"
    CurrencyNotRead(currency_type_id:) ->
      "the reward pays currency "
      <> int.to_string(currency_type_id)
      <> ", which the server does not pay with a claim"
    NotJudged(unproven:) -> unproven_text(unproven)
  }
}

/// The reason the claim's items are shown for: 39, RewardTrack in Item.CodeEnumItemUpdateReason
/// (row 39 of the table at 0x140c33530, read with client_pe: LootForge 38, RewardTrack 39; the
/// fact file's `Item.CodeEnumItemUpdateReason`).
const item_reason = 39

/// The frames of a claim the store saved, in order: each stack made (0x111) and each stack that
/// grew (0x17F), `added` (the entries the account's inventory gained), the credits when the claim
/// raised them, and the 0x07D5 of the track's row.
pub fn claimed_frames(
  tables tables: table_store.Tables,
  grow grow: List(store.StackGrowth),
  made made: List(store.HeldItem),
  added added: List(Frame),
  credits_before credits_before: Int,
  credits_after credits_after: Int,
  row row: HeldRewardTrack,
  now_unix_ms now_unix_ms: Int,
) -> List(Frame) {
  list.flatten([
    item_frame.placed_frames(
      tables:,
      made:,
      grow:,
      now_unix_ms:,
      reason: item_reason,
    ),
    added,
    case credits_after == credits_before {
      True -> []
      False ->
        currency.total_frames(
          currency_type_id: currency.credits_type,
          before: credits_before,
          total: credits_after,
        )
    },
    [progress_frame(row:)],
  ])
}

/// The GameFormula row whose dataint0 to dataint03 are the points of a contract of quality 1 to 4
/// (Good, Excellent, Superb, Legendary), the client's table of what a contract is worth
/// (`0x1406a3340`, Contract:GetRewardTrackValue). The client falls back to 20, 100, 200 and 500
/// when the row is missing; the server's choice is to fail the load instead.
pub const points_formula = 1193

/// The most points a track's word holds: the client's word is 32 bits wide, so points stop at its
/// last value (the server's choice; the client's own add is not read).
const most_points = 4_294_967_295

/// The points a turned-in contract adds to its reward track, with the row held and the points
/// after, or none when the quest adds nothing. The quest's PeriodicQuestGroup gives the track
/// (contract type 1 is the PvP track, 2 the PvE one: `0x1406a31e0` and `0x1406a3280`) and the
/// quality that picks the points (`0x1406a3340`). A
/// contract with no group and a group of another type or quality add 0 points: the client's
/// tables name no track for them, so this is the server's guess.
pub fn turn_in_points(
  quest quest: Quest2,
  reward_tracks reward_tracks: List(HeldRewardTrack),
  tables tables: table_store.Tables,
) -> Option(store.RewardTrackPoints) {
  case
    periodic_quest_group.get(tables:, id: quest2.periodic_quest_group_id(quest))
  {
    Error(Nil) -> None
    Ok(group) -> {
      let formula = case
        game_formula.get(tables:, id: GameFormulaId(points_formula))
      {
        Ok(formula) -> formula
        Error(Nil) -> panic as "the load requires GameFormula row 1193"
      }
      let points = case group.contract_quality_enum {
        1 -> Ok(formula.dataint0)
        2 -> Ok(formula.dataint01)
        3 -> Ok(formula.dataint02)
        4 -> Ok(formula.dataint03)
        _ -> Error(Nil)
      }
      let track = case group.contract_type_enum {
        1 -> Ok(pvp_track)
        2 -> Ok(pve_track)
        _ -> Error(Nil)
      }
      case points, track {
        Ok(points), Ok(track) -> {
          let held = held_row(held: reward_tracks, track_id: track)
          Some(store.RewardTrackPoints(
            held:,
            after: int.min(held.points + points, most_points),
          ))
        }
        _, _ -> None
      }
    }
  }
}

/// The 0x07D5 that tells the client a track's points and claimed mask.
pub fn progress_frame(row row: HeldRewardTrack) -> Frame {
  let body =
    bit_stream.must(
      RewardTrackProgress(
        reward_track_id: row.reward_track_id,
        points: row.points,
        claimed_milestones: row.claimed_mask,
        field_4: 0,
        active: 1,
      ),
      reward_track_progress.encode,
    )
  Frame(message_id: reward_track_progress.message_id, body:)
}

/// What the server leaves undone about reward tracks.
pub fn gaps() -> List(gap.Entry) {
  [
    gap.Entry(
      area: "Contracts window",
      missing: "the reward tracks other than the two Contracts ones: the reload sends 2 of the 32 RewardTrack rows, so the 8 Loyalty and 1 Zone tracks are not sent, a Challenge track (one of the 21 Challenge tracks) is sent only as the entry of a completed challenge, a track's removal (0x7D0) is never sent, the 0x7D5 is sent only as the answer of a claim of a Contracts track, and the value a child track's IsUnlocked reads (0x7CD) is sent as 0",
    ),
    gap.Entry(
      area: "Contracts window",
      missing: "a turned-in contract adds the points of its quality to its track, but a contract with no periodic group adds 0 points and a group of another type adds 0 points (both the server's guess, since the client's tables name no track for them); the choose message (0x7CF) is not read, a reward with no item choice is refused, and a claim of an item the bags have no room for is answered with the 0x106 code 27 as a guess, since the client's own check does not test the bags and holds no answer for it",
    ),
    gap.Entry(
      area: "Contracts window",
      missing: "the 4 contracts that no periodic group holds are refused with code 17 for every player, as the client's contracts manager refuses them (0x14048a2b0)",
    ),
    gap.Entry(
      area: "Contracts window",
      missing: "the slot limit of a contract accept is reward property 37 (4 at the Hybrid tier 1 the server sends), and a held Good contract takes no slot, as the client's code at 0x14048a2b0 reads; that is a guess for the second, since it was read in the code and not run live, and the first group the client's manager lists for a type is taken as the lowest id of the type, a guess",
    ),
    gap.Entry(
      area: "Contracts window",
      missing: "which of the equal reward rows of a milestone a character is sent, and which Good contract of a side is the day's, are the server's guess: the character's number modulo the count of rows, and one contract a day in id order, since the client holds no rule for either",
    ),
  ]
}
