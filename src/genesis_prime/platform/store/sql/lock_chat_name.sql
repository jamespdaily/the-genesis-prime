-- Takes a lock on the name, as the channel is found by it (the same fold as the channel table's
-- unique index), until the transaction ends, so two joins to a name no channel holds yet run one
-- after another: the second finds the channel the first made and joins it, where without the lock
-- it would insert the same name and be refused by the index. Rows are not locked, as no row
-- exists to lock yet. Counts the one locked name so that the statement gives a row.
select count(*)::int as held
from (
  select pg_advisory_xact_lock(hashtextextended(lower($1::text collate "und-x-icu"), 0))
) as taken;
