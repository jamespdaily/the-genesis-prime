-- A character's mail, one row for each mail: who it is for, who sent it, its two texts and when
-- it is due.
--
-- `mail_id` is the mail's key in every later message about it (0x05A3 lists it, 0x0122 opens it,
-- 0x011E deletes it): the database makes it when the row is inserted and never makes it again,
-- so a deleted mail's id is not met again. The client keeps its own list and merges what it is
-- told by this id.
--
-- The two length checks are a backstop that is never stricter than the rules the server holds.
-- The client's text rules count UTF-16 units and `char_length` counts code points, which are
-- never more than units: rule 8 (the subject) takes 1 to 49 units with no line break and rule 9
-- (the body) takes up to 499 units; the server's rule also refuses an empty body, so the table
-- does too. A mail outlives its sender: the sender's id is emptied when that character is
-- deleted, and the client then shows its own text for an unknown sender. A mail goes with its
-- recipient. There is no column for a gift, cash on delivery, an attachment or an expiry:
-- the server carries none of them.
create table "character".character_mail (
  mail_id bigint generated always as identity,
  recipient_id bigint not null,
  sender_id bigint,
  subject text not null,
  body text not null,
  sent_at timestamptz not null default now(),
  deliver_at timestamptz not null default now(),
  read_at timestamptz,
  constraint character_mail_pkey primary key (mail_id),
  constraint character_mail_recipient_exists
    foreign key (recipient_id) references "character"."character" (character_id) on delete cascade,
  constraint character_mail_sender_exists
    foreign key (sender_id) references "character"."character" (character_id) on delete set null,
  constraint character_mail_subject_fits
    check (char_length(subject) between 1 and 49 and subject !~ '[\r\n]'),
  constraint character_mail_body_fits
    check (char_length(body) between 1 and 499),
  constraint character_mail_due_not_early
    check (deliver_at >= sent_at)
);
create index character_mail_recipient_due on "character".character_mail (recipient_id, deliver_at);
comment on table "character".character_mail is 'A character''s mail, one row for each mail, kept until the recipient deletes it.';
comment on column "character".character_mail.mail_id is 'The mail''s key in every later message about it, never made twice.';
comment on column "character".character_mail.recipient_id is 'The character the mail is for; the mail goes with it when that character is deleted.';
comment on column "character".character_mail.sender_id is 'The character that sent the mail; empty when that character was deleted.';
comment on column "character".character_mail.subject is 'The subject the client shows: 1 to 49 characters, no line break.';
comment on column "character".character_mail.body is 'The text the client shows: 1 to 499 characters, line breaks allowed.';
comment on column "character".character_mail.sent_at is 'When the mail was saved.';
comment on column "character".character_mail.deliver_at is 'When the recipient is first shown the mail; never before it was sent.';
comment on column "character".character_mail.read_at is 'When the recipient first opened the mail; empty while it is unread.';
