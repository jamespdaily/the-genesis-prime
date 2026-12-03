-- The reward tracks of the Contracts window a character holds, one row for each track. A character
-- that earned nothing on a track has no row for it.
--
-- The checks name the limits the client's own reader keeps: a RewardTrack id is 14 bits and not 0
-- (0 is "every track" in the removal message), the points are one 32-bit word, and the claimed
-- mask has one bit for each of the at most ten milestones. Whether a track exists is not decided
-- here.
create table character_reward_track (
  character_id bigint not null,
  reward_track_id smallint not null,
  points bigint not null,
  claimed_mask bigint not null,
  constraint character_reward_track_pkey primary key (character_id, reward_track_id),
  constraint character_reward_track_character_exists
    foreign key (character_id) references character (character_id) on delete cascade,
  constraint character_reward_track_id_in_range
    check (reward_track_id between 1 and 16383),
  constraint character_reward_track_points_in_range
    check (points between 0 and 4294967295),
  constraint character_reward_track_claimed_mask_in_range
    check (claimed_mask between 0 and 1023)
);
comment on table character_reward_track is 'The reward tracks of the Contracts window a character holds, one row for each track.';
comment on column character_reward_track.reward_track_id is 'The RewardTrack row, as the client''s table numbers it; whether a track exists is not decided here.';
comment on column character_reward_track.points is 'The points earned on the track, one 32-bit word as the client reads it.';
comment on column character_reward_track.claimed_mask is 'Bit i is set when the track''s milestone i is claimed.';
