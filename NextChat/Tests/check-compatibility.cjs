const fs=require('fs'),vm=require('vm'),assert=require('assert');
const raw=fs.readFileSync(require('path').join(__dirname,'../Sources/PageCheck.swift'),'utf8'),src=raw.split('#"""')[1].split('"""#')[0];
function setup(enabled=true,origin='https://chatgpt.com',pathname='/') {
 const handlers={},doc={scripts:[1,2],readyState:'complete',addEventListener:(k,f)=>handlers[k]=f,querySelector:s=>s.includes('composer-submit')?{disabled:true,getClientRects:()=>[1]}:null};
 class TestElement {
   constructor(style={},parent=null,connected=true,boxes=1){
     this.style={display:'block',visibility:'visible',contentVisibility:'visible',opacity:'1',...style};
     this.parentElement=parent;this.isConnected=connected;this.boxes=boxes;
     this.ownerDocument={defaultView:{getComputedStyle:e=>e.style}};
   }
   getRootNode(){return this.root||{}}
   getClientRects(){if(!(this instanceof TestElement))throw new TypeError('receiver');return Array(this.boxes).fill({width:10,height:10})}
 }
 const ctx={location:{origin,pathname},document:doc,addEventListener:doc.addEventListener,NativeURL:URL,AbortController,AbortSignal,EventTarget,Event,performance,setTimeout,clearTimeout,HTMLElement:TestElement,Element:TestElement};
 ctx.window=ctx;vm.createContext(ctx);
 vm.runInContext(`class URL extends NativeURL { constructor(...args){try{super(...args)}catch(e){throw new TypeError('Invalid URL')}} }; window.URL=URL; Object.groupBy=undefined; Map.groupBy=undefined; Promise.withResolvers=undefined; Promise.try=undefined; URL.canParse=undefined; URL.parse=undefined;`,ctx);
 vm.runInContext(src.replace('/*COMPAT_MODE*/true',String(enabled)),ctx);return {ctx,handlers};
}
(async()=>{
 const previous = Object.getOwnPropertyDescriptor(AbortSignal,'any');
 // Exercise the compatibility implementation even when Node already provides the API.
 Object.defineProperty(AbortSignal,'any',{value:undefined,writable:true,configurable:true});
 const {ctx,handlers}=setup();
 ctx.compatAbortAny = AbortSignal.any;
 if(previous) Object.defineProperty(AbortSignal,'any',previous); else delete AbortSignal.any;
 // Preserve the tested function in the VM rather than changing Node's native helper.

 const run=s=>vm.runInContext(s,ctx);
 assert.equal(ctx.__nc23PageCheck().patched.length,10);
 assert.equal(ctx.__nc23PageCheck().send,'disabled');
 assert(run(`new Element().checkVisibility({visibilityProperty:true})`));
 assert(!run(`new Element({visibility:'hidden'}).checkVisibility({visibilityProperty:true})`));
 assert(run(`new Element({visibility:'hidden'}).checkVisibility()`));
 assert(!run(`new Element({visibility:'collapse'}).checkVisibility({checkVisibilityCSS:true})`));
 assert(!run(`new Element({},new Element({display:'none'})).checkVisibility()`));
 assert(!run(`new Element({display:'contents'}).checkVisibility()`));
 assert(!run(`new Element({},null,false).checkVisibility()`));
 assert(!run(`new Element({},null,true,0).checkVisibility()`));
 assert(!run(`new Element({},new Element({contentVisibility:'hidden'})).checkVisibility()`));
 assert(run(`new Element({visibility:'visible'},new Element({visibility:'hidden'})).checkVisibility({visibilityProperty:true})`));
 assert(!run(`new Element({},new Element({opacity:'0'})).checkVisibility({opacityProperty:true})`));
 assert(!run(`new Element({opacity:'0'}).checkVisibility({checkOpacity:true})`));
 assert(run(`new Element({opacity:'0'}).checkVisibility()`));
 assert(!run(`(()=>{const e=new Element();e.root={host:new Element({contentVisibility:'hidden'})};return e.checkVisibility()})()`));
 assert(!run(`(()=>{const e=new Element();e.assignedSlot=new Element({opacity:'0'});return e.checkVisibility({opacityProperty:true})})()`));
 assert.throws(()=>run(`Element.prototype.checkVisibility.call({})`));
 assert.throws(()=>run(`new Element().checkVisibility(5)`));
 assert(run(`!Object.getOwnPropertyDescriptor(Element.prototype,'checkVisibility').enumerable`));

 assert(run(`(()=>{const a=new AbortController(),b=new AbortController(),c=compatAbortAny([a.signal,b.signal,a.signal]);a.signal.dispatchEvent(new Event('abort'));if(c.aborted)return false;b.abort('test reason');return c.aborted && c.reason==='test reason' && !a.signal.aborted})()`));
 assert(run(`(()=>{const a=new AbortController();a.abort('first');return compatAbortAny([a.signal]).reason==='first' && !compatAbortAny([]).aborted})()`));
 assert.throws(()=>run(`compatAbortAny([new AbortController().signal,{}])`));
 assert.equal(await run(`new Promise(resolve=>requestIdleCallback(d=>resolve(d.didTimeout),{timeout:0}))`),true);
 assert.equal(await run(`new Promise(resolve=>{let fired=false;const id=requestIdleCallback(()=>{fired=true});cancelIdleCallback(id);setTimeout(()=>resolve(fired),20)})`),false);

 assert(run(`(()=>{const x=Object.groupBy([1,2,3],x=>x%2?'__proto__':'even');return Object.getPrototypeOf(x)===null && x.__proto__.join()==='1,3' && x.even[0]===2})()`));
 assert(run(`(()=>{const key=Symbol(),x=Object.groupBy([42],()=>key);return x[key][0]===42 && Object.keys(x).length===0})()`));
 assert(run(`(()=>{const key={},x=Map.groupBy([1,2,3],x=>x<3?key:NaN);return x.get(key).join()==='1,2' && x.get(NaN)[0]===3})()`));
 assert.equal(await run(`(()=>{class P extends Promise{}; const x=P.withResolvers(); if(!(x.promise instanceof P))throw Error();x.resolve(7);return x.promise})()`),7);
 assert.equal(await run(`Promise.try((a,b)=>a+b,2,3)`),5);
 await assert.rejects(run(`Promise.try(()=>{throw Error('test')})`),/test/);
 assert.equal(run(`URL.parse('/a','https://example.com').href`),'https://example.com/a');
 assert.equal(run(`URL.canParse('bad url')`),false);
 assert.equal(run(`URL.parse('bad url')`),null);
 assert.throws(()=>run(`URL.canParse(Symbol())`),/symbol/i);
 assert.throws(()=>run(`URL.canParse()`),/required/i);
 handlers.error({target:run("window"),error:{name:'SyntaxError'},message:'Invalid regular expression: invalid group specifier name PRIVATE',filename:'https://cdn.oaistatic.com/PRIVATE',lineno:8,colno:12});
 handlers.unhandledrejection({reason:{name:'TypeError',message:'PRIVATE.toSorted is not a function'}});
 handlers.error({target:{tagName:'SCRIPT',src:'PRIVATE'}});
 handlers.securitypolicyviolation({disposition:'enforce'});
 const data=ctx.__nc23PageCheck();
 assert(data.events.includes('JS SyntaxError regexp group'));
 assert(data.events.includes('Promise TypeError toSorted'));
 assert(data.events.includes('script failed'));
 assert(data.sites[0].origin==='official asset');
 const {details,...safeData}=data; assert(!JSON.stringify(safeData).includes('PRIVATE'));
 assert(details.some(d=>d.message.includes('PRIVATE')));
 assert(!JSON.stringify(details).includes('oaistatic.com'));
 ctx.location.pathname='/auth/login';assert.strictEqual(ctx.__nc23PageCheck(),null);
 const control=setup(false);assert.equal(control.ctx.__nc23PageCheck().patched.length,0);
 for(const [origin,path] of [['https://example.com','/'],['https://chatgpt.com','/auth/login'],['http://chatgpt.com','/']])assert(!setup(true,origin,path).ctx.__nc23PageCheck);
 console.log('PASS: ten compatibility helpers including checkVisibility and composed ancestor visibility, abort propagation and validation, idle cancellation, regex failure, separate review-only messages, control mode and scope');
})().catch(e=>{console.error(e);process.exitCode=1});
