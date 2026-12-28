-- The ranks of the guild `$1`: the places `$2`, names `$3` and permission words `$4`, taken
-- together in order, with their tab rights words `$5` and daily money and repair limits `$6`
-- and `$7`.
insert into "character".guild_rank (
  guild_id, rank_index, name, permissions,
  bank_tab_rights, bank_money_limit, bank_repair_limit
)
select
  $1, rank.rank_index, rank.name, rank.permissions,
  rank.tab_rights, rank.money_limit, rank.repair_limit
from unnest(
  $2::int[], $3::text[], $4::int[], $5::bigint[], $6::bigint[], $7::bigint[]
) as rank(rank_index, name, permissions, tab_rights, money_limit, repair_limit);
