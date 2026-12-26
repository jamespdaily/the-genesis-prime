-- Takes the row lock of each auction the character `$1` sells or leads, in ascending id, until
-- the transaction ends: the first statement of its deletion that touches an auction.
select auction_id
from market_auction
where seller_id = $1 or top_bidder_id = $1
order by auction_id
for update;
