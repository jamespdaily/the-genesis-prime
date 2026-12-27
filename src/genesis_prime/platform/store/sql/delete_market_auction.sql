-- The auction `$1` is deleted, and its item with it: for a buyer who was deleted, or once
-- nothing is left to hand over.
delete from market_auction
where auction_id = $1
returning auction_id;
