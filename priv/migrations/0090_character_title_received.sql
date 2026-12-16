-- The time a character received a title, in unix seconds. A title with a lifetime
-- (CharacterTitle.lifeTimeSeconds) is held by the client from its receipt until the lifetime
-- has run (IsOwnedTitleHeld, opcode.0x18b.remaining_unit), so the remaining time a play sends
-- is worked out from this time. A title without a lifetime does not read it. The value is the
-- time of the grant, a marked guess: the client has no grant rule of its own.
alter table character_title
  add column received_unix_seconds bigint not null default 0,
  add constraint character_title_received_not_negative check (received_unix_seconds >= 0);
comment on column character_title.received_unix_seconds is 'When the title was received, in unix seconds; the start of the lifetime of a title whose CharacterTitle row has one. 0 for a row stored before the time was kept, which no lifetime title is.';
