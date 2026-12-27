-- Up to `$2` public homes that are not the character `$1`'s own, in a random order, each by its
-- owner's id and name. With `$2` such homes or fewer, all of them. With more, the next public
-- home at or after each of `$3` random residence ids, each home once, so the time does not grow
-- with the number of homes. Every read of `residence` is of the public homes alone (the index
-- residence_open), and each name is read by the character's key: a plain join reads every
-- character when the plan is reused.
with few as (
  select character_id from residence
  where privacy = 0 and character_id <> $1
  order by residence_id
  limit $2::int + 1
),
sampled as (select count(*) > $2::int as needed from few),
bounds as (
  select
    (select residence_id from residence where privacy = 0 order by residence_id limit 1) as low,
    (select residence_id from residence where privacy = 0 order by residence_id desc limit 1) as high
),
points as materialized (
  select low + floor(random() * (high - low + 1))::bigint as at
  from bounds, generate_series(1, case when (select needed from sampled) then $3::int else 0 end)
),
picked as (
  select distinct home.character_id
  from points
  cross join lateral (
    select residence.character_id from residence
    where residence.privacy = 0
      and residence.residence_id >= points.at
      and residence.character_id <> $1
    order by residence.residence_id
    limit 1
  ) as home
),
listed as (
  select character_id from picked
  union
  select character_id from few where not (select needed from sampled)
)
select chosen.character_id, named.name
from (select character_id from listed order by random() limit $2::int) as chosen
cross join lateral (
  select character.name from character
  where character.character_id = chosen.character_id
  limit 1
) as named;
