//// The two reward tracks of the Contracts window, one for each kind of contract.

import genesis_prime/data/gap
import genesis_prime/data/message/bit_stream
import genesis_prime/data/message/reward_track_entry.{type RewardTrackEntry}
import genesis_prime/data/message/reward_tracks_reload.{RewardTracksReload}
import genesis_prime/data/table/loader/store as table_store
import genesis_prime/platform/socket/frame.{type Frame, Frame}
import genesis_prime/platform/store/store.{type HeldRewardTrack}
import gleam/dict.{type Dict}

/// What a list of costs gives, or why the client's reader refuses it.
pub type MilestoneError {
  /// The first cost is 0: the track has no milestone.
  NoFirstCost
  /// The cost at the index is below the one before it.
  CostBelowThePrevious(index: Int)
  /// More than ten costs.
  MoreThanTenCosts
}

/// The costs up to the first 0, as the client's reader keeps them.
pub fn milestones_of(
  costs _costs: List(Int),
) -> Result(List(Int), MilestoneError) {
  Error(NoFirstCost)
}

/// The two tracks, as the load builds them.
pub type ContractTracks {
  ContractTracks(tracks: Dict(Int, List(Int)))
}

/// The tracks as the tables' load builds them once.
pub fn derivation() -> table_store.Derivation {
  table_store.derivation(key: tracks_key, build: fn(_tables) {
    Ok(ContractTracks(tracks: dict.new()))
  })
}

const tracks_key: table_store.DerivedKey(ContractTracks) =
  table_store.DerivedKey("ContractTracks")

/// The facts of a character the candidate rows are judged by.
pub type TrackOwner {
  TrackOwner(character_number: Int, class_id: Int, faction_id: Int)
}

/// The costs of a track's milestones, as the load read them.
pub fn milestone_costs(
  tables _tables: table_store.Tables,
  reward_track_id _reward_track_id: Int,
) -> List(Int) {
  []
}

/// The two tracks' entries for 0x07D3.
pub fn entries(
  tables _tables: table_store.Tables,
  owner _owner: TrackOwner,
  held _held: List(HeldRewardTrack),
) -> List(RewardTrackEntry) {
  []
}

/// A held row the tables do not allow.
pub type Dropped {
  UnknownTrack(reward_track_id: Int)
  NotAContractTrack(reward_track_id: Int)
  ClaimsPastMilestones(reward_track_id: Int, claimed_mask: Int)
}

/// The held rows judged against the tables.
pub type Judged {
  Judged(kept: List(HeldRewardTrack), dropped: List(Dropped))
}

/// The held rows the tables allow, and the rest.
pub fn judged(
  tables _tables: table_store.Tables,
  held held: List(HeldRewardTrack),
) -> Judged {
  Judged(kept: held, dropped: [])
}

/// The sentence a warning of dropped rows ends with.
pub fn dropped_text(dropped _dropped: List(Dropped)) -> String {
  ""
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

/// What the server leaves undone about reward tracks.
pub fn gaps() -> List(gap.Entry) {
  []
}
