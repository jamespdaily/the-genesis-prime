-- The talents a character has picked in its tradeskills: one row for each talent tier that holds
-- a pick, so a tier takes one. The talent points are not stored: they follow from the completed
-- achievements. A tradeskill the character dropped keeps its rows.
--
-- The checks name the limits of the values: a tradeskill id and a bonus id are above 0, and a
-- tier index is one of the ten a profession record holds. Whether a tradeskill, a tier or a bonus
-- exists is not decided here.
create table "character".character_tradeskill_talent (
  character_id bigint not null,
  tradeskill_id integer not null,
  tier_index integer not null,
  bonus_id integer not null,
  constraint character_tradeskill_talent_pkey primary key (character_id, tradeskill_id, tier_index),
  constraint character_tradeskill_talent_character_exists
    foreign key (character_id) references "character"."character" (character_id) on delete cascade,
  constraint character_tradeskill_talent_tradeskill_is_positive
    check (tradeskill_id > 0),
  constraint character_tradeskill_talent_tier_is_one_of_ten
    check (tier_index between 0 and 9),
  constraint character_tradeskill_talent_bonus_is_positive
    check (bonus_id > 0)
);
comment on table "character".character_tradeskill_talent is 'The talents a character has picked in its tradeskills, one row for each talent tier that holds a pick.';
comment on column "character".character_tradeskill_talent.tradeskill_id is 'The Tradeskill row, as the client''s table numbers it.';
comment on column "character".character_tradeskill_talent.tier_index is 'The place of the talent tier among the tradeskill''s TradeskillTalentTier rows, from 0.';
comment on column "character".character_tradeskill_talent.bonus_id is 'The TradeskillBonus row picked in the tier.';
