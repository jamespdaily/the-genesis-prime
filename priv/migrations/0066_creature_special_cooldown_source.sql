-- Column `creature_special.cooldown_source`: the rule that gave a special's `cooldown_ms`.
--
-- `client` is the client's own number: the importer takes the cooldown from the special's
-- Spell4 row (`Spell4.spellCoolDown`, in milliseconds) where the row gives one, that is where
-- the column is above 0. `server_choice` is the server's guess of 10000 ms where the row gives
-- none: the client holds no cadence for a creature's special (it reads a cooldown only for the
-- player's own unit), so the value is the server's. The mark tells a Spell4 row whose own
-- column is exactly 10000 (Spell4 46149) from a guess that has the same value, so a re-import
-- does not keep a stale mark.
--
-- The rows that exist when this runs hold 10000 ms: migrations 0035 and 0037 wrote them on
-- spells whose `spellCoolDown` is 0 (Spell4 55283, 55296, 55308, 55317, 55327 and 55330), and
-- an import run before this wrote the flat guess for every special. All are `server_choice`,
-- the rule that gave their value; the next import retires and writes again the rows whose
-- Spell4 row gives a cooldown of its own. A row has no default: each writer names the rule.

alter table creature_special add column cooldown_source text;

update creature_special set cooldown_source = 'server_choice';

alter table creature_special alter column cooldown_source set not null;

alter table creature_special
  add constraint creature_special_cooldown_source_is_a_content_source
    foreign key (cooldown_source) references content_source (name),
  add constraint creature_special_cooldown_source_is_client_or_server_choice
    check (cooldown_source in ('client', 'server_choice'));

comment on column creature_special.cooldown_source is 'The rule that gave cooldown_ms: client (the special''s Spell4 spellCoolDown, above 0) or server_choice (the server''s guess of 10000 ms where the row gives none).';
