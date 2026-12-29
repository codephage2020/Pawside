package main

import (
	"bufio"
	"encoding/json"
	"fmt"
	"os"
	"strings"
)

type tool struct{ name, cmd, description, fields string }

var tools = []tool{
	{"paw_get_state", "state", "Read local pet state and interaction permissions.", ""},
	{"paw_say", "say", "Show a short public message by the pet.", "text! source mood ttl progress"},
	{"paw_set_status", "status", "Report public progress. Use idle to clear your session.", "state! label source sessionId ttl progress"},
	{"paw_ask_user", "ask", "Ask a conversational question. Only answered conveys a reply. Keep privileged approvals in the original application.", "prompt! source taskTicket actions allowInput wait timeout title detail"},
	{"paw_ask_result", "result", "Read a question using its private ticket.", "ticket!"},
	{"paw_cancel_ask", "cancel", "Cancel a pending question.", "ticket!"},
	{"paw_listen", "listen", "Wait for one message explicitly requested by the user.", "source! timeout"},
	{"paw_task", "task", "Start, check, finish or cancel your own task. Keep its ticket private. Process updates before finishing.", "action! ticket source label progress"},
	{"paw_ime_hint", "ime", "Show a local hint or suggestions.", "text badge language suggestions ttl copyOnPick"},
	{"paw_act", "act", "Play a pet gesture or a user-enabled desktop action.", "action! pet value"},
	{"paw_plugins", "plugins", "Read enabled plugin events.", ""},
	{"paw_emit", "plugins/emit", "Trigger an enabled plugin event.", "plugin! event! text progress session"},
}

func (t tool) schema() M {
	props := M{}
	required := []string{}
	for _, field := range strings.Fields(t.fields) {
		k := strings.TrimSuffix(field, "!")
		if k != field {
			required = append(required, k)
		}
		typ := "string"
		switch k {
		case "ttl", "timeout", "progress":
			typ = "number"
		case "allowInput", "wait", "copyOnPick":
			typ = "boolean"
		case "actions", "suggestions":
			typ = "array"
		}
		p := M{"type": typ}
		if typ == "array" {
			p["items"] = M{"oneOf": []M{{"type": "string"}, {"type": "object", "properties": M{"id": M{"type": "string"}, "label": M{"type": "string"}}, "required": []string{"id", "label"}}}}
			p["maxItems"] = 4
		}
		props[k] = p
	}
	return M{"name": t.name, "description": t.description, "inputSchema": M{"type": "object", "properties": props, "required": required, "additionalProperties": false}}
}
func rpc(req M) M {
	params, _ := req["params"].(map[string]any)
	switch req.str("method") {
	case "initialize":
		v := M(params).str("protocolVersion")
		switch v {
		case "2024-11-05", "2025-03-26", "2025-06-18", "2025-11-25":
		default:
			v = "2025-06-18"
		}
		return M{"protocolVersion": v, "capabilities": M{"tools": M{}, "resources": M{}}, "serverInfo": M{"name": "pawtrio", "version": "1.0.0"}}
	case "ping":
		return M{}
	case "tools/list":
		list := []M{}
		for _, t := range tools {
			list = append(list, t.schema())
		}
		return M{"tools": list}
	case "resources/list":
		return M{"resources": []M{{"uri": "paw://state", "name": "PawTrio", "mimeType": "application/json"}}}
	case "resources/read":
		if params["uri"] != "paw://state" {
			return nil
		}
		c, e := discover()
		if e != nil {
			return nil
		}
		out, e := c.invoke("state", M{})
		if e != nil {
			return nil
		}
		return M{"contents": []M{{"uri": "paw://state", "mimeType": "application/json", "text": encode(out)}}}
	case "tools/call":
		args, _ := params["arguments"].(map[string]any)
		if args == nil {
			args = map[string]any{}
		}
		for _, t := range tools {
			if t.name == params["name"] {
				if (t.cmd == "ask" || t.cmd == "listen") && args["timeout"] == nil && args["wait"] != false {
					args["timeout"] = 45
				}
				c, e := discover()
				var out M
				if e == nil {
					out, e = c.invoke(t.cmd, args)
				}
				if e != nil {
					out = failure(e.Error())
				}
				return M{"content": []M{{"type": "text", "text": encode(out)}}, "isError": e != nil}
			}
		}
	}
	return nil
}
func mcp() error {
	in := bufio.NewScanner(os.Stdin)
	in.Buffer(make([]byte, 4096), 1<<20)
	for in.Scan() {
		var req M
		if json.Unmarshal(in.Bytes(), &req) != nil || req["id"] == nil {
			continue
		}
		result := rpc(req)
		res := M{"jsonrpc": "2.0", "id": req["id"]}
		if result != nil {
			res["result"] = result
		} else {
			res["error"] = M{"code": -32601, "message": "Unsupported method or resource"}
		}
		fmt.Println(encode(res))
	}
	return in.Err()
}
