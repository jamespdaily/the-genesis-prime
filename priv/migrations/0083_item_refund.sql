-- The refund of an item bought from a vendor: the moment its window ends (Unix milliseconds,
-- the purchase plus the window, which runs on the wall clock also while the character is
-- logged out), the price of one item of the stack, and the currency type the price is in.
-- The client counts the window from the 0x111 it receives and shows the entries as the
-- item's sell price while the window is open (0x140569d30, 0x1406756d0), so a stack carries
-- one window and one price for all its items: a stack with no refund holds three empty
-- columns, and the three are set together. A price is at least 1, since a price record with
-- an amount of 0 holds no price (0x1403d8cb0), so a purchase at 0 stamps nothing.
--
-- How long the window lasts is a game number: the client holds no length, and Jim chose
-- 2 hours on 2026-11-18. The name and its unit go into `game_number_name` first, which
-- the row's unit is checked against (migration 0014). The window is a whole number of
-- milliseconds above 0: a purchase adds it to its moment.

alter table character_item
  add column refund_until_unix_ms bigint,
  add column refund_unit_price int,
  add column refund_currency_type_id int,
  add constraint character_item_refund_is_whole check (
    (refund_until_unix_ms is null) = (refund_unit_price is null)
    and (refund_until_unix_ms is null) = (refund_currency_type_id is null)
  ),
  add constraint character_item_refund_price_is_positive check (
    refund_unit_price is null or refund_unit_price >= 1
  );

comment on column character_item.refund_until_unix_ms is
  'The moment the stack''s refund window ends, in Unix milliseconds; empty for a stack with no refund.';
comment on column character_item.refund_unit_price is
  'The credits or other currency one item of the stack is refunded for; empty with the window.';
comment on column character_item.refund_currency_type_id is
  'The CurrencyType of the refund price; empty with the window.';

insert into game_number_name (name, unit) values
  ('refund_window_ms', 'ms');

-- The client counts each window from the 0x111 that carries it and holds no length; 2 hours is the server's choice.
insert into game_number (name, value, unit, source) values
  ('refund_window_ms', 7200000, 'ms', 'server_choice');

alter table game_number
  add constraint game_number_refund_window_ms_is_a_whole_positive_ms
    check (name <> 'refund_window_ms' or (value > 0 and value = trunc(value)));
