-- The money a killed creature drops. The client holds no amount, chance or weight for it and
-- no retail record holds a sample, so the factor and the spread of the rule
-- (genesis_prime/shared/creature/kill_money) are bezgelor's designed numbers, taken as this
-- server's guess.

insert into game_number_name (name, unit) values
  ('kill_money_factor', 'multiplier'),
  ('kill_money_spread', 'fraction');

insert into game_number (name, value, unit, source) values
  ('kill_money_factor', 1.25, 'multiplier', 'bezgelor_guess'),
  ('kill_money_spread', 0.25, 'fraction', 'bezgelor_guess');

alter table game_number
  add constraint game_number_kill_money_factor_is_above_0
    check (name <> 'kill_money_factor' or value > 0),
  add constraint game_number_kill_money_spread_is_from_0_below_1
    check (name <> 'kill_money_spread' or (value >= 0 and value < 1));
