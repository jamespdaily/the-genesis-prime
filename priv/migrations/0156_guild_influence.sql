-- A guild's kills earn it influence, with a bonus from a daily pool, and it buys its bank tabs
-- with the influence and names them.

alter table "character".guild
  add column influence integer not null default 0,
  add column bonus_day date not null default '1970-01-01',
  add column bonus_used integer not null default 0,
  add constraint guild_influence_in_bounds check (influence between 0 and 2500000),
  add constraint guild_bonus_in_bounds check (bonus_used between 0 and 200000);

-- What a guild has had of today's (UTC) bonus pool, from its bonus_day and bonus_used.
create function "character".bonus_used_today(bonus_day date, bonus_used integer)
returns integer
language sql stable
as $$
  select case
    when bonus_day = (now() at time zone 'utc')::date then bonus_used
    else 0
  end
$$;

create table "character".guild_bank_tab (
  guild_id bigint not null,
  tab smallint not null,
  name text not null default '',
  constraint guild_bank_tab_pkey primary key (guild_id, tab),
  constraint guild_bank_tab_guild foreign key (guild_id)
    references "character".guild (guild_id) on delete cascade,
  constraint guild_bank_tab_is_real check (tab between 0 and 4),
  constraint guild_bank_tab_name_fits check (
    "character".text_fits(name, 0, 20, false) and name !~ '^ | $')
);

comment on column "character".guild.influence is 'The influence the guild holds.';
comment on column "character".guild.bonus_day is 'The day (UTC) bonus_used counts.';
comment on column "character".guild.bonus_used is 'What the guild has had of the daily pool of bonus influence on bonus_day.';
comment on table "character".guild_bank_tab is 'Each bank tab a guild has bought.';
comment on column "character".guild_bank_tab.guild_id is 'The guild.';
comment on column "character".guild_bank_tab.tab is 'The tab, counted from 0.';
comment on column "character".guild_bank_tab.name is 'The tab''s name, empty until it is named.';

-- A log line's kind is read into one of two moves, and the read panics on any other number.
alter table "character".guild_bank_log
  add constraint guild_bank_log_kind_is_known check (kind in (0, 1));
