-- Takes a key share lock on each character of `$1`, in ascending id, until the transaction ends:
-- the owners of the orders a post may trade with, or the sellers and leaders of auctions, which
-- a deletion of one of them then waits for. A character deleted while this waited gives no row,
-- so the orders or the auctions are read again after this.
select character_id
from character
where character_id = any($1::bigint[])
order by character_id
for key share;
