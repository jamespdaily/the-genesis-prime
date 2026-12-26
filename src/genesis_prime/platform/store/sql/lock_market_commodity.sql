-- Takes the lock of the commodity `$1` (an Item2 id) until the transaction ends, so the posts,
-- cancels and settlements of one commodity run one after another and each reads the orders the
-- one before it committed. No row stands for a commodity, so the lock is an advisory one, keyed
-- apart from every other advisory lock by its first number. A transaction that takes several
-- takes them in ascending id. Counts the one lock so that the statement gives a row.
select count(*)::int as held
from (select pg_advisory_xact_lock(117, $1::int)) as taken;
