-module(json_blueprint_ffi).
-export([nested/3, coerce/1, utf8_byte_size_exceeds/2]).

coerce(X) -> X.

utf8_byte_size_exceeds(Source, Max) when is_binary(Source) ->
    byte_size(Source) > Max.

%% The depth lives in the process, so a panic that a caller catches must still
%% restore it.
nested(Limit, Open, TooDeep) ->
    case erlang:get(json_blueprint_nested) of
        Limit ->
            TooDeep();
        undefined ->
            erlang:put(json_blueprint_nested, 1),
            try
                Open()
            after
                erlang:erase(json_blueprint_nested)
            end;
        Depth ->
            erlang:put(json_blueprint_nested, Depth + 1),
            try
                Open()
            after
                erlang:put(json_blueprint_nested, Depth)
            end
    end.
