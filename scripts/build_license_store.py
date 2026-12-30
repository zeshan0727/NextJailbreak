#!/usr/bin/env python3
"""Build the Next Jailbreak tweak store pages.

Every tweak's Buy License button opens /license/<product>/?device=...&model=...&ios=...
Each of those pages, and /license/ itself, is the same store: the tweak the buyer came
from is shown first, the other paid tweaks are listed below, and tweaks this iPhone
already owns are marked from the same live license lists the tweaks check.

Run from the repository root:  python3 scripts/build_license_store.py
The success pages (/license/<product>/success/) are not touched.
"""
import html
import json
from pathlib import Path

ROOT = Path(__file__).resolve().parents[1]
PAYPAL_BUSINESS = "amara@zeshanbarvi.uk"

# Order on the page. "auto": activated by the PayPal sync; otherwise approved in NS Admin.
PRODUCTS = [
    {"id": "rotor", "name": "Rotor", "marker": "ROTOR", "package": "com.nextsolution.rotor",
     "price": "1.99", "icon": "/icons/rotor.png", "auto": True,
     "blurb": "A new home screen on a dial you turn with your thumb.",
     "points": ["App sections, search, Face ID app lock and nine themes", "RootHide and rootless, iOS 15+"]},
    {"id": "nextscenes", "name": "Next Scenes", "marker": "NEXTSCENES", "package": "com.nextsolution.nextscenes",
     "price": "1.99", "icon": "/icons/next-scenes.png", "auto": True,
     "blurb": "A complete glossy Lock Screen.",
     "points": ["Rolling clock, gauges you choose, notifications you can answer", "RootHide and rootless, iOS 16"]},
    {"id": "nextmessages", "name": "Next Messages", "marker": "NEXTMESSAGES", "package": "com.nextsolution.nextmessages",
     "price": "1.99", "icon": "/icons/next-messages.png", "auto": True,
     "blurb": "A glossy new look for the Messages app.",
     "points": ["Three looks, login codes, bank messages and a glossy chat", "RootHide and rootless, iOS 16"]},
    {"id": "nextphone", "name": "Next Phone", "marker": "NEXTPHONE", "package": "com.nextsolution.nextphone",
     "price": "1.99", "icon": "/icons/next-phone.png", "auto": True,
     "blurb": "A glossy new look for the Phone app and calls.",
     "points": ["Three looks, a new call screen and a button for each SIM", "RootHide and rootless, iOS 16"]},
    {"id": "nextphotos", "name": "Next Photos", "marker": "NEXTPHOTOS", "package": "com.nextsolution.nextphotos",
     "price": "1.99", "icon": "/icons/next-photos.png", "auto": True,
     "blurb": "A glossy new look for the Photos app.",
     "points": ["Three libraries, a new photo page and Clean up", "RootHide and rootless, iOS 16"]},
    {"id": "nextcontrol", "name": "Next Control", "marker": "NEXTCONTROL", "package": "com.nextsolution.nextcontrol",
     "price": "1.00", "icon": "/icons/next-control.png", "auto": True,
     "blurb": "Control Center in four new glossy designs.",
     "points": ["Gel, Cockpit, Glass Racks and Halo", "RootHide and rootless, iOS 15 to 17"]},
    {"id": "nextsettings", "name": "Next Settings", "marker": "NEXTSETTINGS", "package": "com.nextsolution.nextsettings",
     "price": "1.00", "icon": "/icons/next-settings.png", "auto": True,
     "blurb": "A glossy new look for the whole Settings app.",
     "points": ["Two new first pages: Tiles and Side rail", "RootHide and rootless, iOS 15 to 17"]},
    {"id": "nextnotify", "name": "Next Notify", "marker": "NEXTNOTIFY", "package": "com.nextsolution.nextnotify",
     "price": "2.99", "icon": "/icons/next-notify.png", "auto": True,
     "blurb": "Dynamic Island cards, 15 glow effects and floating icons.",
     "points": ["Notify Island, Notify Glow and Floating Icons", "RootHide and rootless, iOS 15+"]},
    {"id": "moduleglass", "name": "Module Glass", "marker": "MODULEGLASS", "package": "com.nextsolution.nextaura.cc-module-backgrounds",
     "price": "1.99", "icon": "/icons/nextaura/cc-module-backgrounds.png", "auto": True,
     "blurb": "Your own photos behind every Control Center module.",
     "points": ["Photo backgrounds, glowing Brightness and Volume sliders", "RootHide and rootless, iOS 15+"]},
    {"id": "nextlock", "name": "NextLock", "marker": "NEXTLOCK", "package": "com.nextsolution.lockglyphtime",
     "price": "1.99", "icon": "/NextLockIcon.png", "auto": True,
     "blurb": "Lock screen clock, photo and sticker customization.",
     "points": ["Custom clock plus four photo and sticker frames", "RootHide and rootless, iOS 15+"]},
    {"id": "quickfloat", "name": "QuickFloat Folders", "marker": "QUICKFLOAT", "package": "com.nextsolution.quickfloatfolders",
     "price": "0.99", "icon": "/icons/quickfloat-folders.png", "auto": True,
     "blurb": "Apps and controls in a floating panel, one swipe away.",
     "points": ["Three app folders and a Control Center page", "RootHide and rootless, iOS 15+"]},
]

CSS = """
:root{color-scheme:dark;--line:#2c5537;--text:#f5faf7;--muted:#a9b8ae;--green:#71f994;--cyan:#4cd5ff}
*{box-sizing:border-box}body{margin:0;min-height:100vh;background:radial-gradient(circle at 12% 0,#123e24 0,transparent 36%),radial-gradient(circle at 88% 100%,#211b59 0,transparent 38%),#050806;font-family:-apple-system,BlinkMacSystemFont,"Segoe UI",sans-serif;color:var(--text);padding:18px 14px 28px}
.wrap{max-width:620px;margin:auto}
.brand{font-weight:900;font-size:16px;letter-spacing:.06em}.brand span{background:linear-gradient(90deg,var(--green),var(--cyan));-webkit-background-clip:text;color:transparent}
h1{font-size:28px;line-height:1.1;margin:14px 0 6px}.lead{color:#cad5ce;line-height:1.5;font-size:15px;margin:0}
.dev{margin:16px 0;padding:13px 14px;border-radius:16px;background:#101a14;border:1px solid #2b5035}
.label{font-size:11px;text-transform:uppercase;letter-spacing:.08em;color:#8da397;margin-bottom:5px}
.device{font-family:ui-monospace,SFMono-Regular,Menlo,monospace;font-weight:800;font-size:15px;word-break:break-all}.meta{margin-top:5px;color:#a9b8ae;font-size:12.5px}
.ok{color:var(--green);font-size:12.5px;margin-top:6px}.bad{color:#ff8b91;font-size:12.5px;margin-top:6px}
.hero{position:relative;border-radius:22px;padding:18px;margin-top:22px;background:linear-gradient(145deg,#0b1510,#10152a 65%,#080a0e);border:1.5px solid var(--green);box-shadow:0 0 0 4px rgba(113,249,148,.08),0 22px 60px #000a}
.flag{position:absolute;top:-11px;left:16px;background:var(--green);color:#04130a;font-size:11px;font-weight:900;letter-spacing:.06em;padding:4px 10px;border-radius:20px}
.top{display:flex;gap:14px;align-items:center}.top img{width:66px;height:66px;border-radius:16px;flex:none}
.top b{font-size:22px;display:block}.top p{margin:3px 0 0;color:#b8c7bd;font-size:14px;line-height:1.4}
.price{font-size:40px;font-weight:900;margin:14px 0 2px}.price small{font-size:15px;color:var(--muted);font-weight:600}
.feat{margin:8px 0 14px;padding:0;list-style:none;color:#cad5ce;font-size:14px;line-height:1.75}.feat li:before{content:"\\2713  ";color:var(--green);font-weight:900}
.pay{width:100%;border:0;border-radius:14px;padding:14px 16px;font-size:17px;font-weight:800;background:#ffc439;color:#111;cursor:pointer}
.pay:disabled,.buy:disabled{opacity:.4;cursor:not-allowed}
.note{font-size:12.5px;color:#9fb0a5;margin-top:10px;line-height:1.45}
h2{font-size:17px;margin:24px 2px 10px;color:#dfe8e2}
.row{display:flex;align-items:center;gap:12px;padding:12px;border-radius:18px;background:#0c1410;border:1px solid #1f3a28;margin-bottom:10px}
.row img{width:52px;height:52px;border-radius:13px;flex:none}.row .t{flex:1;min-width:0}.row b{font-size:16px;display:block}.row p{margin:2px 0 0;color:#a9b8ae;font-size:12.5px;line-height:1.35}
.buy{flex:none;border:0;border-radius:12px;padding:9px 12px;font-weight:800;font-size:14px;background:#ffc439;color:#111;min-width:74px;text-align:center;cursor:pointer}
.own{flex:none;border-radius:12px;padding:8px 10px;font-weight:800;font-size:12.5px;color:var(--green);background:rgba(113,249,148,.1);border:1px solid rgba(113,249,148,.35);text-align:center;line-height:1.25}
.offer{margin:0 0 4px;padding:11px 13px;border-radius:14px;background:rgba(255,196,57,.1);border:1px solid rgba(255,196,57,.35);color:#ffd77a;font-size:13.5px;font-weight:700;line-height:1.4}
.was{text-decoration:line-through;opacity:.55;font-weight:700;margin-right:5px}.price .was{font-size:24px;opacity:.5}
.off{display:inline-block;margin-left:6px;padding:2px 7px;border-radius:8px;background:#ffc439;color:#111;font-size:11px;font-weight:900;vertical-align:2px}
.fine{font-size:12px;color:#87988d;line-height:1.55;margin-top:16px}.back{display:inline-block;margin-top:14px;color:var(--green);text-decoration:none;font-weight:700;font-size:14px}
"""

JS = """
(function(){
  var P=window.NJ_PRODUCTS, SEL=document.body.getAttribute('data-selected')||'';
  var q=new URLSearchParams(location.search);
  var d=(q.get('device')||'').trim().toUpperCase().replace(/\\s+/g,'');
  var model=(q.get('model')||'').trim(), ios=(q.get('ios')||'').trim();
  var valid=/^(NJ-[A-F0-9]{4}(?:-[A-F0-9]{4}){5}|NS-[A-F0-9]{4}(?:-[A-F0-9]{4}){3})$/.test(d);
  var back=new URLSearchParams(); if(valid){back.set('device',d); if(model)back.set('model',model); if(ios)back.set('ios',ios);}
  var here=location.origin+location.pathname+(valid?('?'+back.toString()):'');
  if(valid){
    document.getElementById('device').textContent=d;
    document.getElementById('deviceMeta').textContent=[model,ios?('iOS '+ios):''].filter(Boolean).join(' \\u00b7 ');
    var s=document.getElementById('deviceState'); s.className='ok'; s.textContent='Every purchase on this page is attached to this iPhone.';
    Array.prototype.forEach.call(document.querySelectorAll('[data-buy]'),function(b){b.disabled=false;});
  }
  var price={}; P.forEach(function(p){price[p.id]=p.price;});
  var cut={};
  function half(v){return (Math.round(Math.round(parseFloat(v)*100)/2)/100).toFixed(2);}
  function field(f,n,v){var i=document.createElement('input');i.type='hidden';i.name=n;i.value=v;f.appendChild(i);}
  function buy(id){
    if(!valid)return; var p=P.filter(function(x){return x.id===id;})[0]; if(!p)return;
    var f=document.createElement('form'); f.method='post'; f.action='https://www.paypal.com/cgi-bin/webscr';
    field(f,'cmd','_xclick'); field(f,'business',window.NJ_BUSINESS); field(f,'item_name',p.name+' License \\u2014 '+d+(cut[id]?' (50% off)':''));
    field(f,'amount',price[id]); field(f,'currency_code','USD'); field(f,'no_shipping','1'); field(f,'charset','utf-8');
    field(f,'custom',[p.marker,d,p.package,model,ios].join('|'));
    field(f,'return','https://nextjailbreak.com/license/'+p.id+'/success/?'+back.toString());
    field(f,'cancel_return',here);
    field(f,'notify_url','https://pay.nextjailbreak.com/paypal/ipn');
    document.body.appendChild(f); f.submit();
  }
  Array.prototype.forEach.call(document.querySelectorAll('[data-buy]'),function(b){b.addEventListener('click',function(){buy(b.getAttribute('data-buy'));});});
  if(!valid||!(window.crypto&&crypto.subtle))return;
  var owned={};
  Promise.all(P.map(function(p){
    var text=new TextEncoder().encode(d+'|'+p.package+'|nextsolution-license-v1');
    return Promise.all([crypto.subtle.digest('SHA-256',text),fetch('https://raw.githubusercontent.com/zeshan0727/NextJailbreak/main/licenses/'+p.id+'.json?t='+Date.now(),{cache:'no-store'}).then(function(r){return r.json();})]).then(function(r){
      var hex=Array.prototype.map.call(new Uint8Array(r[0]),function(x){return ('0'+x.toString(16)).slice(-2);}).join('');
      if((r[1].active||[]).map(function(t){return String(t).toLowerCase();}).indexOf(hex)>=0)owned[p.id]=true;
    }).catch(function(){});
  })).then(function(){
    var count=Object.keys(owned).length;
    P.forEach(function(p){
      var b=document.querySelector('[data-buy="'+p.id+'"]'); if(!b)return;
      if(owned[p.id]){
        if(p.id===SEL){b.disabled=true;b.textContent='\u2713 Already active on this iPhone';}
        else{var o=document.createElement('div');o.className='own';o.innerHTML='\u2713 Active on<br>this iPhone';b.replaceWith(o);}
        return;
      }
      if(!count)return;
      cut[p.id]=true; price[p.id]=half(p.price);
      var tag=document.createElement('span'); tag.className='off'; tag.textContent='50% OFF';
      var n=document.getElementById('name-'+p.id); if(n)n.appendChild(tag);
      if(p.id===SEL){
        b.textContent='Pay $'+price[p.id]+' with PayPal';
        var hp=document.getElementById('heroPrice'); if(hp)hp.innerHTML='<span class="was">$'+p.price+'</span>$'+price[p.id]+' <small>USD \u00b7 lifetime</small>';
      } else b.innerHTML='<span class="was">$'+p.price+'</span>$'+price[p.id];
    });
    var offer=document.getElementById('offer');
    if(count&&offer)offer.textContent='You own '+count+' tweak'+(count>1?'s':'')+' on this iPhone, so every other tweak is 50% off.';
  });
})();
"""

GA = """<script async src="https://www.googletagmanager.com/gtag/js?id=G-7GJ4N0HV92"></script>
<script>window.dataLayer=window.dataLayer||[];function gtag(){dataLayer.push(arguments);}gtag('js',new Date());gtag('config','G-7GJ4N0HV92');</script>"""


def esc(text):
    return html.escape(text, quote=True)


def activation_note(p):
    if p["auto"]:
        return f"Activates by itself once PayPal confirms the payment. Settings \u2192 {esc(p['name'])} \u2192 Check Activation shows it right away."
    return f"{esc(p['name'])} is activated once Next Jailbreak approves your Device ID after the payment."


def page(selected):
    sel = next((p for p in PRODUCTS if p["id"] == selected), None)
    others = [p for p in PRODUCTS if p is not sel]
    title = f"Buy {sel['name']} License" if sel else "Tweak Store"
    where = f"Settings \u2192 {sel['name']} \u2192 Buy License" if sel else "a tweak's Settings page \u2192 Buy License"
    hero = ""
    if sel:
        hero = f"""<div class="hero"><div class="flag">YOU'RE BUYING</div>
<div class="top"><img src="{sel['icon']}" alt="" width="66" height="66"><div><b id="name-{sel['id']}">{esc(sel['name'])}</b><p>{esc(sel['blurb'])}</p></div></div>
<div class="price" id="heroPrice">${sel['price']} <small>USD \u00b7 lifetime</small></div>
<ul class="feat">{''.join(f'<li>{esc(x)}</li>' for x in sel['points'])}</ul>
<button class="pay" type="button" data-buy="{sel['id']}" disabled>Pay ${sel['price']} with PayPal</button>
<div class="note">{activation_note(sel)}</div></div>
<h2>More tweaks for this iPhone</h2>"""
    rows = "".join(f"""<div class="row"><img src="{p['icon']}" alt="" width="52" height="52"><div class="t"><b id="name-{p['id']}">{esc(p['name'])}</b><p>{esc(p['blurb'])}</p></div><button class="buy" type="button" data-buy="{p['id']}" disabled>${p['price']}</button></div>""" for p in others)
    manual = [p["name"] for p in PRODUCTS if not p["auto"]]
    auto = [p["name"] for p in PRODUCTS if p["auto"]]
    fine = (f"Each tweak is a separate PayPal payment to {PAYPAL_BUSINESS}. {', '.join(auto[:-1])} and {auto[-1]} activate by themselves once PayPal confirms the payment"
            + (f"; {' and '.join(manual)} is activated once Next Jailbreak approves your Device ID." if manual else ".")
            + " Once this iPhone owns any tweak, every other tweak is 50% off, applied automatically.")
    data = [{k: p[k] for k in ("id", "name", "marker", "package", "price")} for p in PRODUCTS]
    return f"""<!doctype html>
<html lang="en">
<head>
<meta charset="utf-8">
<meta name="viewport" content="width=device-width,initial-scale=1">
<title>{esc(title)} \u2014 Next Jailbreak</title>
<meta name="robots" content="noindex,follow">
<style>{CSS}</style>
{GA}
</head>
<body data-selected="{sel['id'] if sel else ''}">
<div class="wrap">
<div class="brand">NEXT <span>JAILBREAK</span></div>
<h1>Tweak Store</h1>
<p class="lead">One-time payment, lifetime license for this iPhone.</p>
<div class="dev"><div class="label">Your Device ID</div><div class="device" id="device">Missing Device ID</div><div class="meta" id="deviceMeta"></div>
<div class="bad" id="deviceState">Open this page from {esc(where)}.</div></div>
<div class="offer" id="offer">Buy any tweak and every other tweak is 50% off on this iPhone.</div>
{hero}
{rows}
<p class="fine">{esc(fine)}</p>
<a class="back" href="https://nextjailbreak.com/">\u2190 Next Jailbreak</a>
</div>
<script>window.NJ_PRODUCTS={json.dumps(data)};window.NJ_BUSINESS={json.dumps(PAYPAL_BUSINESS)};</script>
<script>{JS}</script>
</body>
</html>
"""


def main():
    (ROOT / "license" / "index.html").write_text(page(None))
    for p in PRODUCTS:
        out = ROOT / "license" / p["id"] / "index.html"
        out.parent.mkdir(parents=True, exist_ok=True)
        out.write_text(page(p["id"]))
    print("wrote", 1 + len(PRODUCTS), "store pages")


if __name__ == "__main__":
    main()
