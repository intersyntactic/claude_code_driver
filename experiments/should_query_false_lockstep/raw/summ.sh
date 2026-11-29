# summ <out.jsonl>: what the model did: blocks (text or tool name), tool input, stop reason, any error
f=$1; tmp=$(mktemp); grep "^{" "$1" > "$tmp"; f=$tmp
jq -rs '
 ([.[]|select(.type=="stream_event")|.event]) as $ev
 | {stop:([$ev[]|select(.type=="message_delta")|.delta.stop_reason]|first),
    blocks:[$ev[]|select(.type=="content_block_start")|.content_block|(.type+(if .name then ":"+.name else "" end))],
    input:([$ev[]|select(.type=="content_block_delta" and .delta.type=="input_json_delta")|.delta.partial_json]|join("")),
    text:([$ev[]|select(.type=="content_block_delta" and .delta.type=="text_delta")|.delta.text]|join("")|.[0:160]),
    err:([.[]|select(.type=="result" and .is_error==true)|.result]|first),
    api_err:([.[]|select(.type=="assistant" and (.error!=null or .message.model=="<synthetic>"))|.message.content[0].text]|first)}|@json' $f 2>/dev/null || grep -v '^{' $f | head -3
