-- Cash on delivery, and the mail that pays it to its seller. A mail asks credits for its goods or
-- carries credits, never both. A payment's mail (kind 1) has no texts of its own: the client
-- shows two of its own.
alter table "character".character_mail
  add column cod_credits bigint not null default 0,
  add column kind smallint not null default 0,
  add constraint character_mail_cod_is_not_negative check (cod_credits >= 0),
  add constraint character_mail_cod_or_gift check (cod_credits = 0 or gift_credits = 0),
  add constraint character_mail_kind_is_known check (kind in (0, 1)),
  drop constraint character_mail_subject_fits,
  drop constraint character_mail_body_fits,
  add constraint character_mail_subject_fits
    check (
      case
        when kind = 1 then subject = ''
        else char_length(subject) between 1 and 49 and subject !~ '[\r\n]'
      end
    ),
  add constraint character_mail_body_fits
    check (case when kind = 1 then body = '' else char_length(body) between 1 and 499 end);

comment on table "character".character_mail is 'One row for each mail, kept until the recipient deletes it or it runs out.';
comment on column "character".character_mail.cod_credits is 'The credits the recipient pays before it may take the goods; 0 when nothing is asked or it was paid.';
comment on column "character".character_mail.kind is '0 for a mail a character wrote, 1 for the mail that brings a cash on delivery payment to its seller.';
