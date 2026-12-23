-- The ranks of the guild `$1`: the places `$2`, names `$3` and permission words `$4`, taken
-- together in order.
insert into "character".guild_rank (guild_id, rank_index, name, permissions)
select $1, rank.rank_index, rank.name, rank.permissions
from unnest($2::int[], $3::text[], $4::int[]) as rank(rank_index, name, permissions);
