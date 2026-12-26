-- The character `$1`, which is being deleted, leads no auction any more. With time left its
-- bid is lost and the auction has none; after the end the sale stands, so the seller is still
-- paid and the item is lost with the winner.
update market_auction
set current_bid = case when ends_at > now() then 0 else current_bid end,
  top_bidder_id = null
where top_bidder_id = $1
returning auction_id;
