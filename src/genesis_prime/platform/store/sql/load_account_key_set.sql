-- The key bindings the account `$1` saved, in the order of their action ids, with the twelve
-- numbers of each as the client sent them. An account that saved none has no row.
select action_id, words
from account_key_binding
where account_id = $1
order by action_id;
