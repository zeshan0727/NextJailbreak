"""Single-user paper trading review gateway. Python 3.11+, standard library only.
Run behind HTTPS reverse proxy; do not expose the plain HTTP listener.
Set OPENAI_API_KEY, NEXATRADE_GATEWAY_TOKEN and explicitly NEXATRADE_DAILY_USD.
"""
import os,json,time,sqlite3,hmac,urllib.request,urllib.error
from datetime import datetime,timezone
from http.server import BaseHTTPRequestHandler,HTTPServer
from pathlib import Path
MODEL="gpt-5.4-mini-2026-03-17"
PROMPT=Path(__file__).with_name("agent_prompt.txt").read_text()
KEY=os.environ["OPENAI_API_KEY"]
TOKEN=os.environ["NEXATRADE_GATEWAY_TOKEN"]
if len(TOKEN)<32: raise ValueError("Gateway token must be at least 32 characters")
CAP=max(0,min(0.10,float(os.environ.get("NEXATRADE_DAILY_USD","0"))))
DB=os.environ.get("NEXATRADE_BUDGET_DB","budget.sqlite3")
OUT=512
SCHEMA={"type":"object","additionalProperties":False,"required":["reviews"],"properties":{"reviews":{"type":"array","items":{"type":"object","additionalProperties":False,"required":["epic","action","reason"],"properties":{"epic":{"type":"string"},"action":{"type":"string","enum":["BUY","SELL","WAIT","HOLD","CLOSE"]},"reason":{"type":"string"}}}}}}
def reserve(body):
    # Deliberately conservative input-token estimate: serialized byte length
    # plus 1024 tokens overhead. Reserve max output tokens before each call.
    cost=(len(body)+1024)*0.75/1e6+OUT*4.50/1e6
    day=datetime.now(timezone.utc).date().isoformat()
    with sqlite3.connect(DB) as db:
        db.execute("CREATE TABLE IF NOT EXISTS spend(day TEXT PRIMARY KEY, usd REAL, calls INTEGER, last REAL)")
        db.execute("BEGIN IMMEDIATE")
        old=db.execute("SELECT usd,calls,last FROM spend WHERE day=?",(day,)).fetchone() or (0.,0,0.)
        if old[0]+cost>CAP or old[1]>=12 or time.time()-old[2]<60: return False,old[0]
        total=old[0]+cost
        db.execute("INSERT OR REPLACE INTO spend VALUES(?,?,?,?)",(day,total,old[1]+1,time.time()))
        return True,total
class Handler(BaseHTTPRequestHandler):
    def reply(self,status,body):
        b=json.dumps(body,allow_nan=False).encode()
        self.send_response(status);self.send_header("Content-Type","application/json");self.send_header("Cache-Control","no-store");self.send_header("Content-Length",str(len(b)));self.end_headers();self.wfile.write(b)
    def do_POST(self):
        if self.path!="/review":return self.reply(404,{"error":"not_found"})
        if not hmac.compare_digest(self.headers.get("Authorization",""),"Bearer "+TOKEN):return self.reply(401,{"error":"unauthorized"})
        try:
            n=int(self.headers.get("Content-Length","0"))
            if not 0<n<=12000:raise ValueError()
            data=json.loads(self.rfile.read(n))
            rows=data["markets"]
            if not isinstance(rows,list) or not 1<=len(rows)<=6:raise ValueError()
            allowed={"epic","bid","ask","quote_epoch","range","closes","local_bias","position","pnl","planned_loss","entry","stop","size","peak","held_seconds","mid_ticks"}
            import math
            def num(x):return isinstance(x,(int,float)) and not isinstance(x,bool) and math.isfinite(x)
            seen=set()
            for r in rows:
                if set(r)!=allowed or not isinstance(r["epic"],str) or not r["epic"].isalnum() or len(r["epic"])>32 or r["epic"] in seen:raise ValueError()
                seen.add(r["epic"])
                if not all(num(r[k]) for k in ("bid","ask","quote_epoch","range","pnl","planned_loss","entry","stop","size","peak","held_seconds")):raise ValueError()
                if not 0<r["bid"]<=r["ask"] or not r["range"]>0 or r["planned_loss"]<0 or not -3<=time.time()-r["quote_epoch"]<=10:raise ValueError()
                if r["local_bias"] not in ("BUY","SELL","WAIT") or r["position"] not in ("BUY","SELL","NONE"):raise ValueError()
                if not isinstance(r["mid_ticks"],list) or len(r["mid_ticks"])>6 or not all(num(x) and x>0 for x in r["mid_ticks"]):raise ValueError()
                if not isinstance(r["closes"],list) or not 10<=len(r["closes"])<=20 or not all(num(x) and x>0 for x in r["closes"]):raise ValueError()
            body=json.dumps({"model":MODEL,"instructions":PROMPT,"input":json.dumps({"markets":rows},separators=(",",":")),"store":False,"reasoning":{"effort":"none"},"max_output_tokens":OUT,"text":{"format":{"type":"json_schema","name":"market_review","strict":True,"schema":SCHEMA}}},separators=(",",":")).encode()
        except (ValueError,KeyError,TypeError,OverflowError):return self.reply(400,{"error":"invalid_or_stale_market_data"})
        ok,spent=reserve(body)
        if not ok:return self.reply(429,{"error":"budget_or_rate_limit","spent_usd":spent})
        try:
            req=urllib.request.Request("https://api.openai.com/v1/responses",data=body,headers={"Authorization":"Bearer "+KEY,"Content-Type":"application/json"})
            with urllib.request.urlopen(req,timeout=18) as res: result=json.load(res)
            if result.get("status")!="completed":raise ValueError("incomplete")
            txt="".join(c["text"] for item in result.get("output",[]) if item.get("type")=="message" for c in item.get("content",[]) if c.get("type")=="output_text")
            parsed=json.loads(txt)
            reviews=parsed["reviews"]
            if len(reviews)!=len(rows) or {r["epic"] for r in reviews}!=seen:raise ValueError("missing review")
            by_epic={r["epic"]:r for r in rows}
            for r in reviews:
                if set(r)!={"epic","action","reason"} or not isinstance(r["reason"],str):raise ValueError()
                src=by_epic[r["epic"]]
                allowed_actions=("HOLD","CLOSE") if src["position"]!="NONE" else ("WAIT","BUY","SELL")
                if r["action"] not in allowed_actions: r["action"]="HOLD" if src["position"]!="NONE" else "WAIT"
                r["reason"]=r["reason"][:160]
            self.reply(200,{"reviews":reviews,"spent_usd":spent,"model":MODEL,"usage":result.get("usage",{})})
        except Exception:self.reply(502,{"error":"openai_review_failed","spent_usd":spent})
if __name__=="__main__":HTTPServer(("127.0.0.1",8080),Handler).serve_forever()
