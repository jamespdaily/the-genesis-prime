%% Finds where Erlang source calls or refers to named functions, read with
%% Erlang's own scanner, so comments, strings and whitespace are what the
%% compiler sees. Each target is {target, Module, Function}; it counts when
%% Function is qualified by Module, or unqualified when Module is erlang (an
%% auto-imported BIF), and is called (followed by `(`) or referred to as a fun
%% (followed by `/`). Gives the line of each, or the line where the text stops
%% scanning.
-module(erlang_calls_ffi).
-export([lines/2, module_lines/2, functions/1, atom_lines/2, timed_receive_lines/1,
         zero_receives/1]).

%% Reads Text with the scanner and gives Fun the tokens; text that does not
%% scan gives the line where it stops.
scanned(Text, Fun) ->
    case erl_scan:string(unicode:characters_to_list(Text)) of
        {ok, Tokens, _End} -> Fun(Tokens);
        {error, {Anno, _Module, _Reason}, _} -> [erl_anno:line(Anno)]
    end.

%% The line of each atom the text writes that is Name or starts with Name and
%% an underscore (`pgo` and `pgo_pool_sup` for Name `pgo`), read with the same
%% scanner, so a comment or a string is not one; text that does not scan gives
%% the line where it stops.
atom_lines(Text, Name) ->
    Whole = binary_to_atom(Name),
    Prefix = binary_to_list(Name) ++ "_",
    scanned(Text, fun(Tokens) ->
        [erl_anno:line(Anno) || {atom, Anno, Atom} <- Tokens,
                                Atom =:= Whole orelse
                                    lists:prefix(Prefix, atom_to_list(Atom))]
    end).

%% The line of the `after` of each `receive` whose timeout is not the integer 0
%% or `infinity`, read with the same scanner. A stack of the open blocks tells a receive's
%% `after` from a try's: each block opener is pushed, `end` pops, and a form's
%% end empties the stack, since a `fun` in a type has no `end`. Text that does
%% not scan gives the line where it stops.
timed_receive_lines(Text) ->
    scanned(Text, fun(Tokens) ->
        [Line || {Line, _Function} <- timed(Tokens, [], none, [], timeout)]
    end).

%% The line and function name of the `after` of each `receive` whose timeout is
%% the integer 0, read as `timed_receive_lines` reads, so a receive that only
%% looks is found and a `try`'s `after`, a comment or a string is not. The
%% function is the one whose form holds the `receive` ({Line, Function}); text
%% that does not scan gives {Line, <<>>} for the line where it stops.
zero_receives(Text) ->
    case erl_scan:string(unicode:characters_to_list(Text)) of
        {ok, Tokens, _End} -> timed(Tokens, [], none, [], zero);
        {error, {Anno, _Module, _Reason}, _} -> [{erl_anno:line(Anno), <<>>}]
    end.

%% Open is the stack of open blocks, Function the atom that starts the form
%% being read (`none` between forms), Found the result so far, Want the timeout
%% to find: `timeout` is one that is neither 0 nor `infinity`, `zero` is 0.
timed([], _Open, _Function, Found, _Want) ->
    lists:reverse(Found);
timed([{dot, _} | Rest], _Open, _Function, Found, Want) ->
    timed(Rest, [], none, Found, Want);
timed([{atom, _, Name} | Rest], Open, none, Found, Want) ->
    case Rest of
        [{'(', _} | _] -> timed(Rest, Open, Name, Found, Want);
        _ -> timed(Rest, Open, none, Found, Want)
    end;
timed([{'receive', _} | Rest], Open, Function, Found, Want) ->
    timed(Rest, ['receive' | Open], Function, Found, Want);
timed([{'after', Anno} | Rest], ['receive' | _] = Open, Function, Found, Want) ->
    Entry = {erl_anno:line(Anno), function_name(Function)},
    case {Want, Rest} of
        {zero, [{integer, _, 0}, {'->', _} | _]} ->
            timed(Rest, Open, Function, [Entry | Found], Want);
        {zero, _} ->
            timed(Rest, Open, Function, Found, Want);
        {timeout, [{integer, _, 0}, {'->', _} | _]} ->
            timed(Rest, Open, Function, Found, Want);
        {timeout, [{atom, _, infinity}, {'->', _} | _]} ->
            timed(Rest, Open, Function, Found, Want);
        {timeout, _} ->
            timed(Rest, Open, Function, [Entry | Found], Want)
    end;
timed([{'fun', _} | Rest], Open, Function, Found, Want) ->
    case Rest of
        [{'(', _} | _] -> timed(Rest, [block | Open], Function, Found, Want);
        [{var, _, _}, {'(', _} | _] ->
            timed(Rest, [block | Open], Function, Found, Want);
        _ -> timed(Rest, Open, Function, Found, Want)
    end;
timed([{Opener, _} | Rest], Open, Function, Found, Want)
  when Opener =:= 'try'; Opener =:= 'case'; Opener =:= 'if'; Opener =:= 'begin';
       Opener =:= 'maybe' ->
    timed(Rest, [block | Open], Function, Found, Want);
timed([{'end', _} | Rest], [_ | Open], Function, Found, Want) ->
    timed(Rest, Open, Function, Found, Want);
timed([_ | Rest], Open, Function, Found, Want) ->
    timed(Rest, Open, Function, Found, Want).

function_name(none) -> <<>>;
function_name(Name) -> atom_to_binary(Name).

lines(Text, Targets) ->
    Wanted = [{binary_to_atom(M), binary_to_atom(F)} || {target, M, F} <- Targets],
    scanned(Text, fun(Tokens) ->
        [Line || {Module, Name, Line} <- references(Tokens, none, none, []),
                 lists:member({bif(Module), Name}, Wanted)]
    end).

%% The line of each call or fun reference of any function of the named modules,
%% read as `lines` reads it.
module_lines(Text, Modules) ->
    Wanted = [binary_to_atom(M) || M <- Modules],
    scanned(Text, fun(Tokens) ->
        [Line || {Module, _Name, Line} <- references(Tokens, none, none, []),
                 lists:member(bif(Module), Wanted)]
    end).

%% Each function form of Text as {Name, [{reference, Module, Function, Line}]},
%% the module <<>> for a bare name and <<"?">> for one a variable or a macro
%% qualifies. An attribute form (it starts with `-`) is no function.
functions(Text) ->
    {ok, Tokens, _End} = erl_scan:string(unicode:characters_to_list(Text)),
    [{atom_to_binary(Name),
      [{reference, written(Module), atom_to_binary(Function), Line}
       || {Module, Function, Line} <- references(Form, none, none, [])]}
     || [{atom, _, Name} | _] = Form <- forms(Tokens, [], [])].

%% The tokens of each form, its closing dot left out.
forms([], _Form, Forms) ->
    lists:reverse(Forms);
forms([{dot, _} | Rest], Form, Forms) ->
    forms(Rest, [], [lists:reverse(Form) | Forms]);
forms([Token | Rest], Form, Forms) ->
    forms(Rest, [Token | Form], Forms).

written(unqualified) -> <<>>;
written(none) -> <<"?">>;
written(Module) -> atom_to_binary(Module).

%% Every call or fun reference, as {Module, Name, Line}. Before is the token
%% just before the current one, BeforeThat the one before.
references([], _, _, Found) ->
    lists:reverse(Found);
references([{atom, Anno, Name} = Token | Rest], Before, BeforeThat, Found) ->
    Next = case called_or_referred(Rest) of
               true ->
                   [{module_of(Before, BeforeThat), Name, erl_anno:line(Anno)} | Found];
               false ->
                   Found
           end,
    references(Rest, Token, Before, Next);
references([Token | Rest], Before, _BeforeThat, Found) ->
    references(Rest, Token, Before, Found).

%% The module a name is qualified by.
module_of({':', _}, {atom, _, Module}) -> Module;
module_of({':', _}, _) -> none;
module_of(_, _) -> unqualified.

%% An unqualified name is erlang's, as an auto-imported BIF.
bif(unqualified) -> erlang;
bif(Module) -> Module.

called_or_referred([{'(', _} | _]) -> true;
called_or_referred([{'/', _} | _]) -> true;
called_or_referred(_) -> false.
