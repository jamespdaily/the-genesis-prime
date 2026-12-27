-- The auction `$1` is led by the character `$3` with the bid `$2`.
update market_auction
set current_bid = $2, top_bidder_id = $3
where auction_id = $1
returning auction_id;
