-- A guild's perks that are unlocked, with when each active one ends, and the lines of its news
-- list. A bank tab's perk is not here: a guild has it with its row of guild_bank_tab.

create table "character".guild_perk (
  guild_id bigint not null,
  perk_id integer not null,
  active_until timestamptz,
  constraint guild_perk_pkey primary key (guild_id, perk_id),
  constraint guild_perk_guild foreign key (guild_id)
    references "character".guild (guild_id) on delete cascade);

comment on column "character".guild_perk.perk_id is 'The client''s GuildPerk id, of a perk that is no bank tab.';
comment on column "character".guild_perk.active_until is 'When the perk''s activation ends; null or past while it is not active.';

create table "character".guild_news (
  entry_id bigint generated always as identity,
  guild_id bigint not null,
  kind smallint not null,
  character_id bigint not null default 0,
  value_1 integer not null default 0,
  value_2 integer not null default 0,
  at timestamptz not null default now(),
  constraint guild_news_pkey primary key (entry_id),
  constraint guild_news_guild foreign key (guild_id)
    references "character".guild (guild_id) on delete cascade,
  constraint guild_news_kind_is_shown check (kind between 1 and 6));

comment on column "character".guild_news.kind is 'GuildLib.CodeEnumGuildEventType: 1 perk unlocked, 2 perk activated, 3 member added, 4 member removed, 5 rank changed, 6 message of the day.';
comment on column "character".guild_news.character_id is 'The member of kinds 3 to 5, else 0. No key: a line outlives its character.';
comment on column "character".guild_news.value_1 is 'The perk of kinds 1 and 2, the old rank of kind 5, else 0.';
comment on column "character".guild_news.value_2 is 'The new rank of kind 5, else 0.';

create index guild_news_newest on "character".guild_news (guild_id, entry_id desc);
