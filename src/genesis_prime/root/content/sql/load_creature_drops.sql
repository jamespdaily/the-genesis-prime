-- Every drop list no run has retired, with its rows, in creature and item order: one result
-- row for each item of a list, and one with no item for a list that has no row, so the
-- load can refuse it. A list's `kills` is the one the page recorded; `rank_guess` says the list is a guess.
select
  l.creature_id,
  l.id as list_id,
  l.kills,
  l.rank_guess,
  d.item2_id,
  d.drops
from creature_drop_list as l
left join creature_drop as d on d.list_id = l.id
where l.retired_by_import is null
order by l.creature_id, d.item2_id;
