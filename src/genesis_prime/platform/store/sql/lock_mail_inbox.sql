-- Takes a lock on the inbox of the character `$1` until the transaction ends, so two mails that
-- come to it at once are counted one after another and both never pass its cap. No row is
-- locked, as the mail to be counted may not exist yet. Only a send takes it, after the sender's
-- row lock and before send_mail.sql, which counts. Counts the one lock so that the statement
-- gives a row.
select count(*)::int as held
from (
  select pg_advisory_xact_lock(hashtextextended('mail inbox ' || $1::bigint::text, 0))
) as taken;
