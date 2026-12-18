-- The reports about another player join the bug reports and suggestions in support_report, one
-- row each, kept for the people who run the server to read; nothing in the server reads them
-- back. A player report holds the reported character, the reason (the client's report window
-- offers Spam 0, Bot 1, Cheat 2 and AFK 3), the source (Default 0 to Overturn 11), the unit the
-- player had selected (the existing unit_id column: null when the client sent 0), the report's
-- time as the client sent it (days from now, 0 or less for a past time) and whether the
-- reporter asked to ignore the player permanently. The text is what the client sent: the
-- reported chat line or the typed name, and empty for a report made on a unit.
--
-- The reported character is cleared when that character is deleted, as the reporter's is: the
-- report outlives both. The limit of the text, 500 for a bug report and a suggestion and 501 for a
-- report about a player (the chat line's most, since a chat report carries the line), is a backstop
-- this project chose; the client states none.
alter table "character".support_report
  drop constraint support_report_kind_known,
  drop constraint support_report_text_fits,
  add column reported_character_id bigint,
  add column reason smallint,
  add column source smallint,
  add column days_from_now double precision,
  add column ignore_permanently boolean,
  add constraint support_report_kind_known
    check (kind in ('bug', 'suggestion', 'player')),
  add constraint support_report_reported_character_exists
    foreign key (reported_character_id) references "character"."character" (character_id) on delete set null,
  add constraint support_report_reason_known
    check (reason between 0 and 3),
  add constraint support_report_source_known
    check (source between 0 and 11),
  add constraint support_report_player_columns
    check (
      case when kind = 'player'
        then reason is not null and source is not null
          and days_from_now is not null and ignore_permanently is not null
        else reported_character_id is null and reason is null and source is null
          and days_from_now is null and ignore_permanently is null
      end
    ),
  add constraint support_report_text_fits
    check (
      case
        when kind = 'player' then char_length(text) <= 501
        else char_length(text) between 1 and 500
      end
    );
comment on table "character".support_report is 'A bug report, a suggestion or a report about another player that a player sent, kept as sent.';
comment on column "character".support_report.kind is 'What the player sent: bug for a bug report, suggestion for a suggestion, player for a report about another player.';
comment on column "character".support_report.unit_id is 'The id of the unit the player had selected (a bug report) or reported (a player report), as the client sent it; null when it sent none.';
comment on column "character".support_report.reported_character_id is 'The character a player report is about; null for the other kinds and once that character is deleted.';
comment on column "character".support_report.reason is 'The reason of a player report as the client sends it: Spam 0, Bot 1, Cheat 2, AFK 3; null for the other kinds.';
comment on column "character".support_report.source is 'Where a player report was made as the client sends it: Default 0, Mail 1, FriendRequest 2, PartyRequest 3, InWorld 4, Chat 5, GuildRequest 6, PvpMatch 7, TradeRequest 8, AccountFriendRequest 9, NeighborRequest 10, Overturn 11; null for the other kinds.';
comment on column "character".support_report.days_from_now is 'The time of a player report as the client sent it, in days from the moment it was sent (0 or less for a past time); null for the other kinds.';
comment on column "character".support_report.ignore_permanently is 'Whether the reporter asked to ignore the reported player permanently; null for the other kinds.';
