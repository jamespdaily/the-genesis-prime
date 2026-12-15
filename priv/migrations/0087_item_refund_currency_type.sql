-- The currency type of a refund is one a wallet holds: 1 to 14, the range of
-- character_currency (migration 0024). The client's reader takes a type of 15 as a marker of
-- a part, not money, and no CurrencyType row is above 14 (0x140569d30.refund, 0x1406756d0:
-- a type below 15 is money), so a refund in any other type is a price the client cannot show.

alter table character_item
  add constraint character_item_refund_currency_type_is_money check (
    refund_currency_type_id is null or refund_currency_type_id between 1 and 14
  );
