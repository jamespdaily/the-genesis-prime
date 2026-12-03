-- The reward tracks of the Contracts window a character holds, one row each, by RewardTrack id.
-- A track with no row has no points and nothing claimed.
select
  reward_track_id::int as reward_track_id,
  points,
  claimed_mask
from character_reward_track
where character_id = $1
order by reward_track_id;
