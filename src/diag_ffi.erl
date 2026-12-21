-module(diag_ffi).
-export([note/1, notes/0]).
note(N) ->
    persistent_term:put(diag_notes, [N | persistent_term:get(diag_notes, [])]),
    nil.
notes() ->
    lists:reverse(persistent_term:get(diag_notes, [])).
