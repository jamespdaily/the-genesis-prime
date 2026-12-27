-- A player's own status in the friends window: one row for each account that set anything
-- (its display name, public note, presence, stranger box and busy reply), and on each
-- character the box that refuses friend requests.

create table account.account_social (
  account_id bigint not null,
  display_name text,
  public_note text not null default '',
  presence smallint not null default 0,
  ignores_strangers boolean not null default false,
  busy_reply text,
  constraint account_social_pkey primary key (account_id),
  constraint account_social_account_exists
    foreign key (account_id) references account.account (account_id) on delete cascade,
  constraint account_social_presence_is_kept check (presence in (0, 2, 3)),
  constraint account_social_display_name_length
    check (char_length(display_name) between 3 and 32),
  constraint account_social_public_note_length check (char_length(public_note) <= 128),
  constraint account_social_busy_reply_length check (char_length(busy_reply) between 1 and 499),
  constraint account_social_busy_reply_is_of_busy check (busy_reply is null or presence = 2)
);

create unique index account_social_display_name_unique
  on account.account_social (lower(display_name collate "und-x-icu"));

comment on table account.account_social is
  'What each account set about itself in the friends window.';
comment on column account.account_social.display_name is
  'The name the account goes by among account friends; unique without regard to case.';
comment on column account.account_social.public_note is
  'The note account friends see.';
comment on column account.account_social.presence is
  'The state the player chose to keep over a login: 0 available, 2 busy, 3 invisible.';
comment on column account.account_social.ignores_strangers is
  'Whether account friend requests of strangers are ignored.';
comment on column account.account_social.busy_reply is
  'The automatic reply of a player who is busy.';

alter table "character".character
  add column friend_requests_blocked boolean not null default false;

comment on column "character".character.friend_requests_blocked is
  'Whether the character refuses friend requests.';
