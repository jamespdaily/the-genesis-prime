-- Guilds: the guild, its ranks and its members, and the one row that fences a late write of the
-- guilds service (genesis_prime/platform/guilds/guilds_rule).

-- shared/text_rule.fits, in the database: a length in UTF-16 units and the units the client's
-- text check refuses (IsTextRuleCharacterAllowed 0x1403e0ae0). A character above U+FFFF is two
-- units. Line breaks are let through when `breaks`.
create function "character".text_fits(t text, fewest int, most int, breaks boolean)
returns boolean
language sql
immutable
strict
as $$
  select char_length(t) + char_length(regexp_replace(t, '[^\U00010000-\U0010FFFF]', '', 'g'))
      between fewest and most
    and (case when breaks then translate(t, E'\n\r', '') else t end)
      !~ '[\x01-\x1e\u007f-\u00a0\u00ad\u0d0a\u2028\u2029\ufdd0-\ufdef\ufeff\ufffe\uffff]'
$$;

-- The epoch every write of the guilds service names. A settle raises it, so a write that was
-- asked before the settle and runs after it changes nothing.
create table "character".guild_writer (
  only_row boolean not null default true,
  epoch bigint not null,
  constraint guild_writer_pkey primary key (only_row),
  constraint guild_writer_one_row check (only_row)
);

insert into "character".guild_writer (epoch) values (0);

-- The name follows the client's text rule 2: 3 to 25 characters, letters and digits, single
-- spaces between them.
create table "character".guild (
  guild_id bigint generated always as identity,
  guild_type smallint not null,
  name text not null,
  message_of_the_day text not null default '',
  info_message text not null default '',
  created_at timestamptz not null default now(),
  constraint guild_pkey primary key (guild_id),
  constraint guild_id_type unique (guild_id, guild_type),
  constraint guild_type_is_guild check (guild_type = 1),
  constraint guild_name_follows_rule_2 check (
    char_length(name) between 3 and 25
    and name ~ '^[A-Za-z0-9ÀÁÂÄÆÇÈÉÊËÌÍÎÏÑÒÓÔÖÙÚÛÜÝßàáâäæçèéêëìíîïñòóôöùúûüýÿŒœŸ]+( [A-Za-z0-9ÀÁÂÄÆÇÈÉÊËÌÍÎÏÑÒÓÔÖÙÚÛÜÝßàáâäæçèéêëìíîïñòóôöùúûüýÿŒœŸ]+)*$'
  ),
  constraint motd_fits check ("character".text_fits(message_of_the_day, 0, 200, true)),
  constraint info_fits check ("character".text_fits(info_message, 0, 400, true))
);

create unique index guild_name_per_type
  on "character".guild (guild_type, lower(name collate "und-x-icu"));

-- Rank 0 is the leader's and 9 the lowest. The permission bits are the GuildPermission rows the
-- client's guild type 1 uses.
create table "character".guild_rank (
  guild_id bigint not null,
  rank_index smallint not null,
  name text not null,
  permissions integer not null,
  constraint guild_rank_pkey primary key (guild_id, rank_index),
  constraint guild_rank_guild
    foreign key (guild_id) references "character".guild (guild_id) on delete cascade,
  constraint rank_is_real check (rank_index between 0 and 9),
  constraint rank_name_fits check (
    "character".text_fits(name, 1, 16, false) and name !~ '^ | $'
  ),
  constraint rank_permissions_allowed check (permissions & ~671105020 = 0)
);

create unique index guild_rank_name
  on "character".guild_rank (guild_id, lower(name collate "und-x-icu"));

-- One row for each guild a character is in, at most one of each guild type.
create table "character".guild_member (
  character_id bigint not null,
  guild_type smallint not null,
  guild_id bigint not null,
  rank_index smallint not null,
  note text not null default '',
  joined_at timestamptz not null default now(),
  constraint guild_member_pkey primary key (character_id, guild_type),
  constraint guild_member_character
    foreign key (character_id) references "character"."character" (character_id)
    on delete cascade,
  constraint guild_member_type_is_guild check (guild_type = 1),
  constraint guild_member_guild
    foreign key (guild_id, guild_type) references "character".guild (guild_id, guild_type)
    on delete cascade,
  constraint guild_member_rank
    foreign key (guild_id, rank_index) references "character".guild_rank (guild_id, rank_index),
  constraint note_fits check ("character".text_fits(note, 0, 32, false))
);

create index guild_member_roster on "character".guild_member (guild_id);
create unique index guild_one_master
  on "character".guild_member (guild_id) where rank_index = 0;

-- A guild that exists has a member of rank 0 when a transaction ends.
create function "character".guild_has_a_leader()
returns trigger
language plpgsql
as $$
declare
  changed bigint;
begin
  if tg_op = 'DELETE' then
    changed := old.guild_id;
  else
    changed := new.guild_id;
  end if;
  if exists (select 1 from "character".guild where guild_id = changed)
    and not exists (
      select 1 from "character".guild_member where guild_id = changed and rank_index = 0
    )
  then
    raise exception using
      errcode = 'check_violation',
      constraint = 'guild_has_a_leader',
      message = 'a guild has no leader';
  end if;
  return null;
end
$$;

create constraint trigger guild_founded_with_a_leader
  after insert on "character".guild
  deferrable initially deferred
  for each row execute function "character".guild_has_a_leader();

create constraint trigger guild_keeps_a_leader
  after update of rank_index or delete on "character".guild_member
  deferrable initially deferred
  for each row execute function "character".guild_has_a_leader();

comment on table "character".guild_writer is
  'The one row whose epoch a settle of the guilds service raises.';
comment on column "character".guild_writer.only_row is
  'True in the one row.';
comment on column "character".guild_writer.epoch is
  'How many settles there have been.';

comment on table "character".guild is 'Each guild.';
comment on column "character".guild.guild_id is 'The guild.';
comment on column "character".guild.guild_type is 'The client''s guild type: 1, a guild.';
comment on column "character".guild.name is 'The guild''s name, unique in its type whatever the case.';
comment on column "character".guild.message_of_the_day is 'The message of the day.';
comment on column "character".guild.info_message is 'The info text.';
comment on column "character".guild.created_at is 'When the guild was founded.';

comment on table "character".guild_rank is 'Each rank of a guild.';
comment on column "character".guild_rank.guild_id is 'The guild.';
comment on column "character".guild_rank.rank_index is 'The rank''s place: 0 the leader''s, 9 the lowest.';
comment on column "character".guild_rank.name is 'The rank''s name, unique in the guild whatever the case.';
comment on column "character".guild_rank.permissions is 'The rank''s permission bits: bit n is GuildPermission row n.';

comment on table "character".guild_member is 'Each member of a guild.';
comment on column "character".guild_member.character_id is 'The character.';
comment on column "character".guild_member.guild_type is 'The guild''s type.';
comment on column "character".guild_member.guild_id is 'The guild.';
comment on column "character".guild_member.rank_index is 'The member''s rank.';
comment on column "character".guild_member.note is 'The member''s own note.';
comment on column "character".guild_member.joined_at is 'When the character joined.';
