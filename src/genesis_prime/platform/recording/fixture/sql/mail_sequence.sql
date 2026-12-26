-- Where the mail id sequence stands: the last value it gave (or the value it
-- gives first, when it has given none) and whether it has given one, which the
-- fixture of a recorded session (genesis_prime/platform/recording/fixture) restores
-- with `setval`, so a mail a replay makes gets the id it got live.
select last_value, is_called from "character".character_mail_mail_id_seq;
