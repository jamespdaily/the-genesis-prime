-- A guild's bank holds money. Each rank has its tab rights and its daily money and repair
-- limits, each member a count of what it took on a day, and each log its newest lines.

alter table "character".guild
  add column bank_money bigint not null default 0,
  add constraint guild_bank_money_is_not_negative check (bank_money >= 0);

alter table "character".guild_rank
  add column bank_tab_rights bigint not null default 0,
  add column bank_money_limit bigint not null default 0,
  add column bank_repair_limit bigint not null default 0,
  add constraint guild_rank_bank_values check (
    bank_tab_rights between 0 and 1152921504606846975
    and bank_money_limit >= 0 and bank_repair_limit >= 0);

-- The leader's and the second rank have every bank right and no limit, as a guild founded from
-- now on: five tabs of six bits, each the item limit of no limit, visible and open to deposits,
-- with no authenticator, and the rights to name a tab and to read the logs.
update "character".guild_rank
set bank_tab_rights = 528349151,
    bank_money_limit = 9223372036854775807,
    bank_repair_limit = 9223372036854775807
where rank_index in (0, 1);

update "character".guild_rank
set permissions = permissions | 536879104
where rank_index = 1;

create table "character".guild_bank_use (
  guild_id bigint not null,
  character_id bigint not null,
  day date not null,
  money_taken bigint not null default 0,
  repair_spent bigint not null default 0,
  items_taken integer[] not null default '{0,0,0,0,0}',
  constraint guild_bank_use_pkey primary key (guild_id, character_id),
  constraint guild_bank_use_guild foreign key (guild_id)
    references "character".guild (guild_id) on delete cascade,
  constraint guild_bank_use_character foreign key (character_id)
    references "character"."character" (character_id) on delete cascade,
  constraint guild_bank_use_is_not_negative check (
    money_taken >= 0 and repair_spent >= 0
    and cardinality(items_taken) = 5 and 0 <= all (items_taken))
);

create index guild_bank_use_character on "character".guild_bank_use (character_id);

create table "character".guild_bank_log (
  entry_id bigint generated always as identity,
  guild_id bigint not null,
  log smallint not null,
  kind smallint not null,
  character_id bigint not null,
  item2_id integer not null default 0,
  amount bigint not null,
  at timestamptz not null default now(),
  constraint guild_bank_log_pkey primary key (entry_id),
  constraint guild_bank_log_guild foreign key (guild_id)
    references "character".guild (guild_id) on delete cascade
);

create index guild_bank_log_newest
  on "character".guild_bank_log (guild_id, log, entry_id desc);

-- A letter of a disbanded guild (kind 13) has no sender and no subject, as the letters of the
-- exchange and the auction house.
alter table "character".character_mail
  drop constraint character_mail_kind_is_known,
  add constraint character_mail_kind_is_known check (kind between 0 and 13);

comment on column "character".guild.bank_money is 'The credits in the guild''s bank.';
comment on column "character".guild_rank.bank_tab_rights is 'The rank''s rights on the bank''s tabs, six bits a tab: the item limit''s index, visible, deposit and authenticator.';
comment on column "character".guild_rank.bank_money_limit is 'The most credits the rank takes out in a day; 9223372036854775807 for no limit.';
comment on column "character".guild_rank.bank_repair_limit is 'The most credits the rank spends on repairs from the bank in a day; 9223372036854775807 for no limit.';
comment on table "character".guild_bank_use is 'What each member has taken from the guild''s bank on one day.';
comment on column "character".guild_bank_use.guild_id is 'The guild.';
comment on column "character".guild_bank_use.character_id is 'The character, which keeps its count if it leaves the guild and joins again.';
comment on column "character".guild_bank_use.day is 'The day (UTC) the counts are of.';
comment on column "character".guild_bank_use.money_taken is 'The credits taken out that day.';
comment on column "character".guild_bank_use.repair_spent is 'The credits spent on repairs from the bank that day.';
comment on column "character".guild_bank_use.items_taken is 'The items taken out of each of the five tabs that day.';
comment on table "character".guild_bank_log is 'The newest lines of each of a guild''s bank logs.';
comment on column "character".guild_bank_log.entry_id is 'The line; a higher number is a newer line.';
comment on column "character".guild_bank_log.guild_id is 'The guild.';
comment on column "character".guild_bank_log.log is 'The log: 0 to 4 a tab, 10 money, 11 repairs.';
comment on column "character".guild_bank_log.kind is '0 for in, 1 for out.';
comment on column "character".guild_bank_log.character_id is 'The character that did it, which may since be deleted.';
comment on column "character".guild_bank_log.item2_id is 'The item, an Item2 id, 0 for money.';
comment on column "character".guild_bank_log.amount is 'The credits, or how many of the item.';
comment on column "character".guild_bank_log.at is 'When it was done.';
comment on column "character".character_mail.kind is '0 for a mail a character wrote, 1 for the mail that brings a cash on delivery payment to its seller, 2 to 7 for a letter of the commodity exchange: bought, buy cancelled, buy expired, sold, sell cancelled, sell expired; 8 to 12 for a letter of the auction house: sold, won, outbid, expired, cancelled; 13 for the money of a disbanded guild''s bank.';
