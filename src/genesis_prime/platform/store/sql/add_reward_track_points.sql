-- The points a turned-in contract adds to a reward track, in one statement: the points of the
-- character `$1`'s row of the track `$4` (of the account `$2`) are set to `$6`, and the row is
-- made with no milestone claimed when the character holds none. It changes only while the
-- character is still held by the login that asks (its `session_epoch` is `$3`, as
-- load_character.sql told it) and only while the track's stored points are exactly `$5` (a
-- missing row reads as 0), so of two turn-ins that run together the second changes nothing and
-- returns no row. The check of the points is made again against the row at the moment of the
-- write. The stored claimed mask is kept. The row it returns holds the points and the claimed
-- mask after the change.
--
-- It runs after lock_character_for_save.sql in one transaction, so it waits for a login that
-- is raising the epoch and then reads the epoch that login stored.
with allowed as (
  select character.character_id
  from character
  where character.character_id = $1
    and character.account_id = $2
    and character.session_epoch = $3
    and coalesce((
      select held.points
      from character_reward_track as held
      where held.character_id = character.character_id
        and held.reward_track_id = $4
    ), 0) = $5
)
insert into character_reward_track (character_id, reward_track_id, points, claimed_mask)
select allowed.character_id, $4, $6, 0
from allowed
on conflict (character_id, reward_track_id) do update
  set points = excluded.points
  where character_reward_track.points = $5
returning points, claimed_mask;
