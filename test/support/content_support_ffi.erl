%% The content terms a key holds: each content table's name and id, sorted, read from
%% the persistent terms the store writes them to (genesis_prime/data/table/loader/store,
%% `put_content`, whose key is `{Key, {content_term, Table, Id}}`, and `put_shared_content`,
%% whose key is `{Key, {shared_content_term, Table}}` and whose value begins with its ids).
-module(content_support_ffi).
-export([terms/1]).

terms(Key) ->
    lists:sort([{Table, Id}
                || {{Held, {content_term, Table, Id}}, _} <- persistent_term:get(),
                   Held =:= Key]
               ++ [{Table, Id}
                || {{Held, {shared_content_term, Table}}, {Ids, _}} <- persistent_term:get(),
                   Held =:= Key, Id <- 'gleam@set':to_list(Ids)]).
