-- Takes the lock of the auction `$1` until the transaction ends, so the bids, cancels and
-- settlements of one auction run one after another and each reads the row the one before it
-- committed. It is an advisory lock keyed apart from every other by its first number, so no
-- row is locked before the characters the auction names are. A transaction that takes several
-- takes them in ascending id. Counts the one lock so that the statement gives a row.
select count(*)::int as held
from (select pg_advisory_xact_lock(119, $1::int)) as taken;
