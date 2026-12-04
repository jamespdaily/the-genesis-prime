-module(soak_log_filter_ffi).
-export([install/0, remove/0, blank/1, filter/2]).

-define(FILTER_ID, soak_blank_passwords).

%% A primary filter runs in the logging process before any handler sees the event, so the
%% password is gone from every handler's output, the crash report's text included.
install() ->
    _ = logger:remove_primary_filter(?FILTER_ID),
    ok = logger:add_primary_filter(?FILTER_ID, {fun ?MODULE:filter/2, nil}),
    nil.

remove() ->
    _ = logger:remove_primary_filter(?FILTER_ID),
    nil.

filter(Event, _Extra) ->
    blank(Event).

%% The term with the value of each `password` key (atom, binary or string) replaced by <<>>,
%% in maps, lists (also improper ones), tuples and {password, Value} pairs. A password that
%% is only part of a text is left alone.
blank(Map) when is_map(Map) ->
    maps:fold(fun(Key, Value, Acc) ->
                      case is_password_key(Key) of
                          true -> Acc#{Key => <<>>};
                          false -> Acc#{Key => blank(Value)}
                      end
              end, #{}, Map);
blank({Key, _Value}) when Key =:= password; Key =:= <<"password">>; Key =:= "password" ->
    {Key, <<>>};
blank(Tuple) when is_tuple(Tuple) ->
    list_to_tuple([blank(Item) || Item <- tuple_to_list(Tuple)]);
blank([Head | Tail]) ->
    [blank(Head) | blank(Tail)];
blank(Other) ->
    Other.

is_password_key(password) -> true;
is_password_key(<<"password">>) -> true;
is_password_key("password") -> true;
is_password_key(_) -> false.
