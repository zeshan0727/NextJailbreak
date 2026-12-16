import SwiftUI
import WebKit

// Standard report includes only fixed categories. Detailed engine messages are optional
// local review only, never included in the normal share report. No stacks or page data.
enum PageProbe {
    static let install = #"""
    (function () {
      'use strict';
      function allowed() {
        return location.origin === 'https://chatgpt.com' &&
          !/^\/(?:auth|api|oauth|login|signup|account|verify|payments|checkout)/i.test(location.pathname);
      }
      if (!allowed()) return;
      var events = [], started = Date.now();
      var features = {
        'toSorted': typeof Array.prototype.toSorted,
        'toReversed': typeof Array.prototype.toReversed,
        'toSpliced': typeof Array.prototype.toSpliced,
        'findLast': typeof Array.prototype.findLast,
        'Object.groupBy': typeof Object.groupBy,
        'Map.groupBy': typeof Map.groupBy,
        'withResolvers': typeof Promise.withResolvers,
        'Promise.try': typeof Promise.try,
        'structuredClone': typeof window.structuredClone,
        'AbortSignal.any': typeof window.AbortSignal === 'function' ? typeof AbortSignal.any : 'undefined',
        'URL.canParse': typeof URL.canParse,
        'URL.parse': typeof URL.parse,
        'URLPattern': typeof window.URLPattern,
        'Intl.Segmenter': typeof Intl.Segmenter,
        'requestIdleCallback': typeof window.requestIdleCallback,
        'cancelIdleCallback': typeof window.cancelIdleCallback,
        'showPopover': typeof HTMLElement.prototype.showPopover,
        'startViewTransition': typeof document.startViewTransition,
        'ResizeObserver': typeof window.ResizeObserver,
        'TextDecoderStream': typeof window.TextDecoderStream,
        'replaceChildren': typeof Element.prototype.replaceChildren,
        'checkVisibility': typeof Element.prototype.checkVisibility
      };
      var names = Object.keys(features), patched = [], patchFailed = [], sites = [], details = [];
      var compatibility = /*COMPAT_MODE*/true;
      var syntaxTarget = null;
      // Only install missing, small standard APIs. Never replace existing implementations.
      function install(target, key, name, fn) {
        if (!compatibility || typeof target[key] !== 'undefined') return;
        try {
          Object.defineProperty(target, key, {value:fn,writable:true,configurable:true,enumerable:false});
          patched.push(name);
        } catch (_) { patchFailed.push(name); }
      }
      function group(items, callback, objectKeys) {
        if (items == null || typeof callback !== 'function') throw new TypeError('Invalid groupBy arguments');
        var result = objectKeys ? Object.create(null) : new Map(), index = 0;
        for (var value of items) {
          if (index >= Number.MAX_SAFE_INTEGER) throw new TypeError('Invalid groupBy index');
          var key = callback(value, index++);
          if (objectKeys) {
            // Computed property performs ToPropertyKey (including Symbol and string-hint conversion).
            key = Reflect.ownKeys({[key]:0})[0];
            if (!Object.prototype.hasOwnProperty.call(result,key)) result[key] = [];
            result[key].push(value);
          } else {
            if (!result.has(key)) result.set(key, []);
            result.get(key).push(value);
          }
        }
        return result;
      }
      install(Object,'groupBy','Object.groupBy',function groupBy(items, callback) { return group(items,callback,true); });
      install(Map,'groupBy','Map.groupBy',function groupBy(items, callback) { return group(items,callback,false); });
      install(Promise,'withResolvers','withResolvers',function withResolvers() {
        var resolve, reject;
        var promise = new this(function (r,j) {
          if (resolve !== undefined || reject !== undefined) throw new TypeError('Promise capability already initialized');
          resolve = r; reject = j;
        });
        if (typeof resolve !== 'function' || typeof reject !== 'function') throw new TypeError('Invalid promise capability');
        return {promise:promise, resolve:resolve, reject:reject};
      });
      install(Promise,'try','Promise.try',function promiseTry(callback) {
        var receiver = this, args = Array.prototype.slice.call(arguments,1), resolve, reject;
        var promise = new receiver(function(r,j) {
          if (resolve !== undefined || reject !== undefined) throw new TypeError('Promise capability already initialized');
          resolve=r; reject=j;
        });
        if (typeof resolve !== 'function' || typeof reject !== 'function') throw new TypeError('Invalid promise capability');
        var value;
        try { value = Reflect.apply(callback,undefined,args); } catch(e) { reject(e); return promise; }
        resolve(value); return promise;
      });
      function domString(value) {
        if (typeof value === 'symbol') throw new TypeError('Cannot convert symbol to string');
        return String(value);
      }
      function parseURL(args) {
        if (!args.length) throw new TypeError('URL required');
        var input = domString(args[0]), base = args[1] === undefined ? undefined : domString(args[1]);
        try { return base === undefined ? new URL(input) : new URL(input,base); }
        catch(e) { if (e instanceof TypeError) return null; throw e; }
      }
      install(URL,'canParse','URL.canParse',function canParse(url) { return parseURL(arguments) !== null; });
      install(URL,'parse','URL.parse',function parse(url) { return parseURL(arguments); });

      // Use native controllers and native abort reasons. Weak references avoid retaining
      // abandoned composite signals. Event-based approximation cannot intercept a
      // source listener which prevents all subsequent listeners from firing.
      if (typeof AbortSignal === 'function' && typeof AbortController === 'function' &&
          typeof WeakRef === 'function' && typeof FinalizationRegistry === 'function') {
        var abortedGet = Object.getOwnPropertyDescriptor(AbortSignal.prototype,'aborted');
        var reasonGet = Object.getOwnPropertyDescriptor(AbortSignal.prototype,'reason');
        if (abortedGet && reasonGet && typeof reasonGet.get === 'function') {
          var keepController = new WeakMap();
          function detach(entries) {
            entries.forEach(function(entry) {
              var input = entry.source.deref();
              if (input) EventTarget.prototype.removeEventListener.call(input,'abort',entry.handler,true);
            });
            entries.length = 0;
          }
          var finalizer = new FinalizationRegistry(detach);
          function handlerFor(sourceRef, controllerRef, entries, token) {
            return function fire() {
              var input = sourceRef.deref(), controller = controllerRef.deref();
              if (!controller) { detach(entries); finalizer.unregister(token); return; }
              if (input && abortedGet.get.call(input)) {
                detach(entries); finalizer.unregister(token);
                controller.abort(reasonGet.get.call(input));
                keepController.delete(controller.signal);
              }
            };
          }
          install(AbortSignal,'any','AbortSignal.any',function any(signals) {
            if (signals == null || typeof signals[Symbol.iterator] !== 'function') throw new TypeError('Invalid signal sequence');
            var inputs = Array.from(signals), controller = new AbortController();
            // Validate every argument first, including when an earlier signal is aborted.
            inputs.forEach(function(input) { abortedGet.get.call(input); });
            for (var input of inputs) {
              if (abortedGet.get.call(input)) {
                controller.abort(reasonGet.get.call(input)); return controller.signal;
              }
            }
            if (!inputs.length) return controller.signal;
            var entries = [], token = {}, ref = new WeakRef(controller);
            keepController.set(controller.signal,controller);
            finalizer.register(controller.signal,entries,token);
            new Set(inputs).forEach(function(input) {
              var sourceRef = new WeakRef(input), handler = handlerFor(sourceRef,ref,entries,token);
              entries.push({source:sourceRef,handler:handler});
              EventTarget.prototype.addEventListener.call(input,'abort',handler,true);
            });
            return controller.signal;
          });
        }
      }
      if (typeof window.requestIdleCallback === 'undefined' && typeof window.cancelIdleCallback === 'undefined') {
        // Timer-based idle approximation, with cancellation and a bounded work budget.
        install(window,'requestIdleCallback','requestIdleCallback',function requestIdleCallback(callback, options) {
          if (typeof callback !== 'function') throw new TypeError('Idle callback must be callable');
          var begin = performance.now(), limit = options && options.timeout !== undefined ? Number(options.timeout) >>> 0 : Infinity;
          return setTimeout(function() {
            var deadline = performance.now() + 8, timedOut = performance.now()-begin >= limit;
            callback({didTimeout:timedOut,timeRemaining:function() { return timedOut ? 0 : Math.max(0,deadline-performance.now()); }});
          },1);
        });
        install(window,'cancelIdleCallback','cancelIdleCallback',function cancelIdleCallback(id) { clearTimeout(id); });
      }
      // ChatGPT explicitly calls element.checkVisibility({visibilityProperty:true}).
      // Match the useful CSSOM visibility checks without forcing controls to be visible.
      // Native skipped content-visibility:auto state is not exposed on iOS 16.
      var elementRects = Element.prototype.getClientRects;
      function composedParent(element) {
        if (element.assignedSlot) return element.assignedSlot;
        if (element.parentElement) return element.parentElement;
        var root = element.getRootNode();
        return root && root.host ? root.host : null;
      }
      install(Element.prototype,'checkVisibility','checkVisibility',function checkVisibility(options) {
        // Calling the native method supplies the Element receiver brand check.
        var rects = elementRects.call(this);
        if (options != null && typeof options !== 'object' && typeof options !== 'function')
          throw new TypeError('Invalid CheckVisibilityOptions');
        options = options || {};
        var checkVisibilityCSS = Boolean(options.checkVisibilityCSS) || Boolean(options.visibilityProperty);
        var checkOpacity = Boolean(options.checkOpacity) || Boolean(options.opacityProperty);
        if (!this.isConnected || !rects.length) return false;
        var view = this.ownerDocument && this.ownerDocument.defaultView;
        if (!view) return false;
        var style = view.getComputedStyle(this);
        if (style.display === 'none' || style.display === 'contents') return false;
        if (checkVisibilityCSS && (style.visibility === 'hidden' || style.visibility === 'collapse')) return false;
        // Check opacity and non-rendered content through the composed ancestor tree.
        // A visible descendant may explicitly override an ancestor's visibility:hidden.
        for (var el = this; el; el = composedParent(el)) {
          var current = el === this ? style : view.getComputedStyle(el);
          if (current.display === 'none' || current.contentVisibility === 'hidden') return false;
          if (checkOpacity && Number(current.opacity) === 0) return false;
        }
        return true;
      });

      var syntaxMissing = [];
      [
        ['RegExp lookbehind','(?<=a)b',''],
        ['RegExp Unicode sets','[a&&a]','v'],
        ['RegExp match indices','a','d'],
        ['RegExp named groups','(?<x>a)',''],
        ['RegExp modifiers','(?i:a)','']
      ].forEach(function(test) {
        try { new RegExp(test[1],test[2]); } catch (_) { syntaxMissing.push(test[0]); }
      });
      var extraNames = ['groupBy','withResolvers','canParse','requestIdleCallback','cancelIdleCallback','URLPattern','showPopover','hidePopover','togglePopover','startViewTransition','structuredClone','replaceChildren','setHTMLUnsafe','getHTML','getSetCookie','isWellFormed','toWellFormed','findLastIndex'];
      function sourceSite(e) {
        if (sites.length >= 8 || !e || !(e.lineno > 0) || !(e.colno >= 0)) return;
        var origin = 'unknown';
        try {
          var source = new URL(e.filename), host = source.hostname;
          origin = host === 'chatgpt.com' && source.pathname === location.pathname ? 'document' :
            host === 'chatgpt.com' ? 'site script' : /(^|\.)(oaistatic\.com|openai\.com)$/.test(host) ? 'official asset' : 'other';
        } catch (_) {}
        var item = {origin:origin,line:Math.min(e.lineno,999999),column:Math.min(e.colno,999999)};
        if (!sites.some(function(x){return x.origin===item.origin && x.line===item.line && x.column===item.column;})) sites.push(item);
      }
      function scriptKind(type) {
        type = String(type || '').trim().toLowerCase().split(';')[0];
        if (type === 'module') return 'module';
        if (type === 'importmap') return 'import map';
        if (type === 'application/json' || type === 'application/ld+json') return 'JSON data';
        if (!type || /^(?:text|application)\/(?:x-)?(?:java|ecma)script$/.test(type)) return 'classic';
        return 'other';
      }
      function moduleStats() {
        var maps = 0, modules = 0;
        for (var script of Array.from(document.scripts)) {
          var kind = scriptKind(script.type);
          if (kind === 'import map') maps++;
          if (kind === 'module') modules++;
        }
        var support = false;
        try { support = Boolean(window.HTMLScriptElement && HTMLScriptElement.supports && HTMLScriptElement.supports('importmap')); } catch (_) {}
        return {maps:maps,modules:modules,nativeImportMap:support};
      }
      function syntaxMarkers(text, line) {
        var result = [];
        if (/\bstatic\s*\{/.test(text)) result.push('class static block');
        if (/\b(?:from|import)\s*["'][^"']+["']\s*with\s*\{/.test(text)) result.push('import attributes');
        if (/\b(?:from|import)\s*["'][^"']+["']\s*assert\s*\{/.test(text)) result.push('import assertions');
        if (/\bimport\(\s*["'][^"']+["']\s*,\s*\{/.test(text)) result.push('dynamic import options');
        if (/\bimport\s*\{/.test(text)) result.push('named import');
        if (/\bexport\s*\{/.test(text)) result.push('named export');
        if (/\(\?<[=!]/.test(text)) result.push('regexp lookbehind');
        if (/^\s*\{\s*"/.test(text)) result.push('JSON-like start');
        if (/^\s*\{/.test(line)) result.push('line starts with brace');
        return result;
      }
      function candidate(script, line, column, attribution) {
        if (!script) return null;
        var kind = scriptKind(script.type), external = Boolean(script.src);
        var text = !external && (kind === 'classic' || kind === 'module') ? String(script.textContent || '') : '';
        // Only fixed marker labels leave the standard report; never collect JSON payloads.
        return {kind:kind,external:external,markers:syntaxMarkers(text,''),attribution:attribution};
      }
      function rememberSyntax(event) {
        if (syntaxTarget || !allowed() || !event.error || event.error.name !== 'SyntaxError') return;
        try {
          var source = new URL(event.filename,location.href), here = new URL(location.href);
          if (source.protocol !== 'https:') return;
          var documentSource = source.origin === here.origin && source.pathname === here.pathname;
          var exact = document.currentScript;
          var guess = exact || (documentSource && document.readyState === 'loading' ? document.scripts[document.scripts.length-1] : null);
          syntaxTarget = {url:source.href,documentSource:documentSource,line:event.lineno || 0,column:event.colno || 0,
            candidate:candidate(guess,event.lineno,event.colno,exact ? 'current script' : 'last parser script')};
        } catch (_) {}
      }
      function inspectHTML(text, line, column) {
        var scripts = /<script\b((?:"[^"]*"|'[^']*'|[^'"<>])*)>([\s\S]*?)<\/script\s*>/gi, m;
        var count = 0, found = null;
        while ((m = scripts.exec(text))) {
          count++;
          var open = 8+m[1].length, start = 1 + (text.slice(0,m.index+open).match(/\n/g)||[]).length;
          var lines = m[2].split('\n'), end = start+lines.length-1;
          if (line < start || line > end) continue;
          var type = /\btype\s*=\s*(?:"([^"]*)"|'([^']*)'|([^\s>]+))/i.exec(m[1]);
          var kind = scriptKind(type && (type[1] || type[2] || type[3]));
          var isExecutable = kind === 'classic' || kind === 'module';
          var row = lines[line-start] || '';
          // Only show fragments of executable scripts in the separate local review.
          // The fresh response can vary from the original navigation.
          var at = Math.max(0,(column||1)-1);
          var snippet = isExecutable ? row.slice(Math.max(0,at-100),Math.max(0,at-100)+240) : '';
          found = {status:'matched document script',kind:kind,start:start,end:end,
            markers:isExecutable ? syntaxMarkers(m[2],row) : [],snippet:snippet};
        }
        return found ? Object.assign(found,{count:count}) : {status:'no matching script line',count:count};
      }
      async function readLimited(response) {
        if (!response.body || typeof response.body.getReader !== 'function') throw Error('unreadable');
        var reader=response.body.getReader(),decoder=new TextDecoder(),size=0,parts=[];
        try {
          while (true) {
            var step=await reader.read();
            if (step.done) break;
            size+=step.value.byteLength;
            if(size>3000000){await reader.cancel();throw Error('too large');}
            parts.push(decoder.decode(step.value,{stream:true}));
          }
          parts.push(decoder.decode());return parts.join('');
        } finally { reader.releaseLock(); }
      }
      Object.defineProperty(window,'__nc24InspectSyntax',{value:async function(){
        if (!allowed() || !syntaxTarget) return {status:'no captured syntax error'};
        var target=syntaxTarget, source=new URL(target.url), here=new URL(location.href);
        // User explicitly taps Inspect. Same-origin GET only, no redirects, no data sent elsewhere.
        if(source.origin!==here.origin) return {status:'external source cannot be inspected'};
        if(!target.documentSource && !/\.(?:js|mjs)$/i.test(source.pathname)) return {status:'source is not a script file'};
        if(target.documentSource && source.pathname!==here.pathname) return {status:'page changed'};
        if(!target.line) return {status:'engine supplied no source line'};
        var controller=new AbortController(), timer=setTimeout(function(){controller.abort();},8000);
        try {
          var response=await fetch(source.href,{method:'GET',credentials:'same-origin',redirect:'error',cache:'no-store',
            headers:{Accept:target.documentSource?'text/html':'text/javascript,application/javascript'},signal:controller.signal});
          if(!response.ok) return {status:'source fetch failed',http:response.status};
          var type=response.headers.get('content-type')||'';
          if(target.documentSource && !/text\/html/i.test(type) || !target.documentSource && !/(?:java|ecma)script/i.test(type))
            return {status:'unexpected response type'};
          var text=await readLimited(response);
          if(!allowed() || syntaxTarget!==target || new URL(location.href).pathname!==here.pathname) return {status:'page changed'};
          if(target.documentSource) return inspectHTML(text,target.line,target.column);
          var lines=text.split('\n'), line=lines[target.line-1];
          if(line===undefined) return {status:'no matching script line'};
          var at=Math.max(0,(target.column||1)-1);
          return {status:'matched script file',kind:'script file',start:target.line,end:target.line,markers:syntaxMarkers(text,line),snippet:line.slice(Math.max(0,at-100),Math.max(0,at-100)+240)};
        } catch (_) {return {status:'source inspection unavailable'};}
        finally {clearTimeout(timer);}
      }});
      function record(code) {
        if (events.length < 16 && allowed() && events.indexOf(code) === -1) events.push(code);
      }
      function collectDetail(kind,error,fallback,event) {
        if (!allowed() || details.length >= 6) return;
        try {
          var type = error && error.name;
          if (['TypeError','SyntaxError','ReferenceError','RangeError'].indexOf(type) < 0) return;
          var message = typeof fallback === 'string' && fallback ? fallback : error && error.message;
          if (typeof message !== 'string' || !message.trim()) return;
          // Prefer native engine text without resource URLs, stacks or DOM content.
          var item = {type:kind+' '+type,message:message.slice(0,700),
            line:event && Number.isInteger(event.lineno) ? Math.max(0,Math.min(999999,event.lineno)) : 0,
            column:event && Number.isInteger(event.colno) ? Math.max(0,Math.min(999999,event.colno)) : 0};
          if (!details.some(function(x){return x.type===item.type && x.message===item.message && x.line===item.line && x.column===item.column;})) details.push(item);
        } catch (_) {}
      }
      function classify(kind, error, fallback) {
        try {
          var m = (typeof fallback === 'string' && fallback) ||
            (typeof error === 'string' ? error : (error && error.message)) || '';
          m = typeof m === 'string' ? m.slice(0, 512) : '';
          var feature = names.concat(extraNames).find(function (n) { return m.indexOf(n) !== -1; });
          var reason = feature || (/lookbehind|group specifier|invalid group|invalid capture group/i.test(m) ? 'regexp group' :
            /(?:invalid|unsupported).*(?:flag)|(?:flag).*(?:invalid|unsupported)/i.test(m) ? 'regexp flag' :
            /regular expression|regexp/i.test(m) ? 'regexp' :
            /unexpected (?:end|eof)|unterminated/i.test(m) ? 'unexpected end' :
            /unexpected (?:token|identifier).{0,12}(?:\bwith\b|\bassert\b)/i.test(m) ? 'import syntax' :
            /unexpected token/i.test(m) ? 'unexpected token' :
            /module script|dynamically imported|importing a module|chunkload|loading chunk/i.test(m) ? 'module' :
            /unexpected token|syntaxerror|unexpected identifier/i.test(m) ? 'syntax' :
            /is not a function/i.test(m) ? 'missing function' :
            /can't find variable|is not defined/i.test(m) ? 'missing global' :
            /load failed|failed to fetch|networkerror/i.test(m) ? 'network' :
            /hydrat|react error #4(18|23|25)/i.test(m) ? 'hydration' :
            /securityerror|access is denied|operation is insecure/i.test(m) ? 'security' :
            /script error/i.test(m) ? 'opaque script' : 'other');
          var name = error && error.name;
          var type = ['TypeError','SyntaxError','ReferenceError','RangeError','SecurityError','AbortError'].indexOf(name) >= 0 ? name : 'error';
          record(kind + ' ' + type + ' ' + reason);
        } catch (_) { record('unclassified'); }
      }
      window.addEventListener('error', function (event) {
        if (!allowed()) return;
        var tag = event.target && event.target.tagName;
        if (tag === 'SCRIPT') return record('script failed');
        if (tag === 'LINK') return record('link failed');
        if (event.target === window) {
          classify('JS', event.error, event.message); sourceSite(event); collectDetail('JS',event.error,event.message,event); rememberSyntax(event);
        }
      }, true);
      window.addEventListener('unhandledrejection', function (e) {
        if (allowed()) { classify('Promise', e.reason); collectDetail('Promise',e.reason,null,null); }
      });
      document.addEventListener('securitypolicyviolation', function (e) {
        if (e.disposition === 'enforce') record('CSP blocked resource');
      });
      function state(selector) {
        var node = document.querySelector(selector);
        if (!node) return 'missing';
        if (node.getClientRects().length === 0) return 'hidden';
        if (node.disabled || node.readOnly || node.getAttribute('aria-disabled') === 'true' ||
            node.closest('[inert]') || getComputedStyle(node).pointerEvents === 'none') return 'disabled';
        return 'present';
      }
      Object.defineProperty(window, '__nc24PageCheck', {value:function () {
        if (!allowed()) return null;
        return {
          moduleStats:moduleStats(), syntaxCandidate:syntaxTarget ? syntaxTarget.candidate : null,
          age:Math.max(0,Math.floor((Date.now()-started)/1000)),
          ready:document.readyState,
          scripts:document.scripts.length,
          composer:state('#prompt-textarea,textarea[name="prompt-textarea"],form [contenteditable="true"],main textarea'),
          send:state('#composer-submit-button,[data-testid="send-button"],[data-testid*="composer-send"],button[aria-label="Send prompt" i]'),
          model:state('[data-testid*="model-switcher"],[data-testid*="model-selector"],button[aria-label*="model" i]'),
          missing:names.filter(function(n){return features[n] === 'undefined' && patched.indexOf(n) === -1;}),
          compatibility:compatibility, patched:patched.slice(), patchFailed:patchFailed.slice(),
          syntaxMissing:syntaxMissing.slice(), sites:sites.slice(),
          events:events.slice(), details:details.slice()
        };
      }});
    })();
    """#
    static func script(compatibilityEnabled: Bool) -> String {
        install.replacingOccurrences(of: "/*COMPAT_MODE*/true", with: compatibilityEnabled ? "true" : "false")
    }
    static let read = "typeof window.__nc24PageCheck === 'function' ? window.__nc24PageCheck() : null"
    static let features = Set(["toSorted","toReversed","toSpliced","findLast","Object.groupBy","Map.groupBy","withResolvers","Promise.try","structuredClone","AbortSignal.any","URL.canParse","URL.parse","URLPattern","Intl.Segmenter","requestIdleCallback","cancelIdleCallback","showPopover","startViewTransition","ResizeObserver","TextDecoderStream","replaceChildren","checkVisibility"])
    static let allowed: Set<String> = {
        var values: Set<String> = ["script failed","link failed","CSP blocked resource","unclassified"]
        let reasons = features.union(["groupBy","canParse","cancelIdleCallback","hidePopover","togglePopover","setHTMLUnsafe","getHTML","getSetCookie","isWellFormed","toWellFormed","findLastIndex","regexp group","regexp flag","unexpected end","import syntax","unexpected token","regexp","module","syntax","missing function","missing global","network","hydration","security","opaque script","other"])
        for source in ["JS","Promise"] {
            for type in ["TypeError","SyntaxError","ReferenceError","RangeError","SecurityError","AbortError","error"] {
                for reason in reasons { values.insert("\(source) \(type) \(reason)") }
            }
        }
        return values
    }()

    // Never append this to the regular report. Explicitly reveal/review on device only.
    static func reviewDetails(_ result: Any?) -> String {
        guard let data = result as? [String:Any] else { return "No exact errors captured." }
        let types = Set(["JS TypeError","JS SyntaxError","JS ReferenceError","JS RangeError","Promise TypeError","Promise SyntaxError","Promise ReferenceError","Promise RangeError"])
        let rows = (data["details"] as? [[String:Any]] ?? []).prefix(6).compactMap { item -> String? in
            guard let type = item["type"] as? String, types.contains(type),
                  let message = item["message"] as? String, !message.isEmpty,
                  let line = item["line"] as? Int, let column = item["column"] as? Int,
                  (0...999999).contains(line), (0...999999).contains(column) else { return nil }
            return "\(type) · line \(line), column \(column)\n" + String(message.prefix(700))
        }
        return rows.isEmpty ? "No exact errors captured." : rows.joined(separator: "\n\n")
    }

    static let markerNames = Set(["class static block","import attributes","import assertions","dynamic import options","named import","named export","regexp lookbehind","JSON-like start","line starts with brace"])
    static let scriptKinds = Set(["classic","module","import map","JSON data","other","script file"])
    static func markers(_ result: [String:Any]) -> String {
        let values = (result["markers"] as? [String] ?? []).prefix(9).filter { markerNames.contains($0) }
        return values.isEmpty ? "None detected" : values.joined(separator: ", ")
    }
    static func formatSource(_ result: Any?) -> (String,String) {
        guard let data = result as? [String:Any], let status = data["status"] as? String,
              ["no captured syntax error","external source cannot be inspected","source is not a script file","page changed","engine supplied no source line","source fetch failed","unexpected response type","matched document script","matched script file","no matching script line","source inspection unavailable"].contains(status) else {
            return ("Inspection unavailable.","")
        }
        var lines = ["Source inspection · " + status]
        if let statusCode = data["http"] as? Int, (100...599).contains(statusCode) { lines.append("HTTP \(statusCode)") }
        if let count = data["count"] as? Int, (0...9999).contains(count) { lines.append("Fresh response script tags \(count)") }
        if let kind = data["kind"] as? String, scriptKinds.contains(kind) { lines.append("Script type " + kind) }
        if let start = data["start"] as? Int, let end = data["end"] as? Int, (1...999999).contains(start), (start...999999).contains(end) { lines.append("Lines \(start)–\(end)") }
        if data["markers"] != nil { lines.append("Syntax markers " + markers(data)) }
        let snippet = String((data["snippet"] as? String ?? "").prefix(240))
        return (lines.joined(separator:"\n"), snippet)
    }
    static func format(_ result: Any?) -> String {
        guard let data = result as? [String:Any] else {
            return "No page sample. Open ChatGPT in Direct mode and wait for the page to load."
        }
        func pick(_ key: String, _ options: [String] = ["missing","present","disabled","hidden"]) -> String {
            guard let value = data[key] as? String, options.contains(value) else { return "unknown" }
            return value
        }
        func count(_ key: String) -> String {
            guard let n = data[key] as? Int, (0...999999).contains(n) else { return "?" }
            return String(n)
        }
        let events = (data["events"] as? [String] ?? []).prefix(16).filter { allowed.contains($0) }
        let missing = (data["missing"] as? [String] ?? []).prefix(features.count).filter { features.contains($0) }
        let ready = pick("ready", ["loading","interactive","complete"])
        let patched = (data["patched"] as? [String] ?? []).prefix(20).filter { features.contains($0) }
        let patchFailed = (data["patchFailed"] as? [String] ?? []).prefix(20).filter { features.contains($0) }
        let syntaxTests = Set(["RegExp lookbehind","RegExp Unicode sets","RegExp match indices","RegExp named groups","RegExp modifiers"])
        let syntaxMissing = (data["syntaxMissing"] as? [String] ?? []).prefix(5).filter { syntaxTests.contains($0) }
        let sites = (data["sites"] as? [[String:Any]] ?? []).prefix(8).compactMap { item -> String? in
            guard let origin = item["origin"] as? String, ["document","site script","official asset","other","unknown"].contains(origin),
                  let line = item["line"] as? Int, let column = item["column"] as? Int,
                  (1...999999).contains(line), (0...999999).contains(column) else { return nil }
            return "\(origin) line \(line), column \(column)"
        }
        let mode = (data["compatibility"] as? Bool ?? false) ? "ON" : "OFF"
        var moduleSummary = "Module support unavailable"
        if let m = data["moduleStats"] as? [String:Any], let maps = m["maps"] as? Int, let modules = m["modules"] as? Int,
           (0...9999).contains(maps), (0...9999).contains(modules) {
            moduleSummary = "Import maps native \((m["nativeImportMap"] as? Bool ?? false) ? "yes" : "no") · \(maps) map tags · \(modules) module tags"
        }
        var candidateSummary = ""
        if let c = data["syntaxCandidate"] as? [String:Any], let kind = c["kind"] as? String, scriptKinds.contains(kind),
           let attribution = c["attribution"] as? String, ["current script","last parser script"].contains(attribution) {
            candidateSummary = "\nSyntax candidate (\(attribution)): \(kind) · markers " + markers(c)
        }
        return [
            "Document \(ready) · \(count("age"))s · \(count("scripts")) script tags",
            moduleSummary + candidateSummary,
            "Composer \(pick("composer")) · Send \(pick("send")) · Model \(pick("model"))",
            "Compatibility \(mode)\nAdded: " + (patched.isEmpty ? "None" : patched.joined(separator: ", ")) + (patchFailed.isEmpty ? "" : "\nInstall failed: " + patchFailed.joined(separator: ", ")),
            "Page errors\n" + (events.isEmpty ? "None captured" : events.joined(separator: "\n")) + (sites.isEmpty ? "" : "\n" + sites.joined(separator: "\n")),
            "Unsupported regex features\n" + (syntaxMissing.isEmpty ? "None detected" : syntaxMissing.joined(separator: ", ")),
            "Unavailable APIs\n" + (missing.isEmpty ? "None detected" : missing.joined(separator: ", "))
        ].joined(separator: "\n\n")
    }
}

struct PageCheckView: View {
    @ObservedObject var browser: Browser
    @State private var sample = "Checking page…"
    @State private var request = UUID()
    @State private var copied = false
    @State private var localDetails = "No exact errors captured."
    @State private var sourceSummary = ""
    @State private var sourceSnippet = ""
    @State private var inspecting = false
    @State private var sourceRequest = UUID()
    @State private var showDetails = false
    @State private var detailsCopied = false
    @AppStorage("nc21CompatibilityEnabled") private var compatibilityEnabled = true
    private var report: String {
        "Next Chat 1.0.0 (24) · iOS \(UIDevice.current.systemVersion)\nNetwork \(browser.online ? "available" : "offline") · \(browser.pageStage)\n\n" + sample + (sourceSummary.isEmpty ? "" : "\n\n" + sourceSummary)
    }

    private var reviewedText: String {
        localDetails + (sourceSnippet.isEmpty ? "" : "\n\nCandidate source fragment (fresh response; review):\n" + sourceSnippet)
    }

    private func inspectSource() {
        let view = browser.web
        guard view.url?.scheme == "https", view.url?.host == "chatgpt.com" else { sourceSummary = "No ChatGPT page available."; return }
        let id = UUID()
        sourceRequest = id
        inspecting = true
        sourceSummary = ""
        sourceSnippet = ""
        detailsCopied = false
        copied = false
        DispatchQueue.main.asyncAfter(deadline: .now() + 12) {
            if sourceRequest == id { sourceRequest = UUID(); inspecting = false; sourceSummary = "Source inspection timed out." }
        }
        Task { @MainActor [weak view] in
            guard sourceRequest == id else { return }
            guard let view = view, view === browser.web else {
                sourceRequest = UUID(); inspecting = false; sourceSummary = "Tab changed."; return
            }
            do {
                let value = try await view.callAsyncJavaScript("return typeof window.__nc24InspectSyntax === 'function' ? await window.__nc24InspectSyntax() : null",
                                                               arguments: [:], in: nil, contentWorld: .page)
                guard sourceRequest == id else { return }
                sourceRequest = UUID()
                inspecting = false
                guard view === browser.web else { sourceSummary = "Tab changed."; return }
                let inspection = PageProbe.formatSource(value)
                sourceSummary = inspection.0
                sourceSnippet = inspection.1
            } catch {
                guard sourceRequest == id else { return }
                sourceRequest = UUID()
                inspecting = false
                sourceSummary = "Source inspection failed · code \((error as NSError).code)"
            }
        }
    }

    private func refresh() {
        copied = false
        showDetails = false
        detailsCopied = false
        localDetails = "No exact errors captured."
        sourceRequest = UUID(); inspecting = false; sourceSummary = ""; sourceSnippet = ""
        let id = UUID()
        request = id
        let view = browser.web
        guard view.url?.scheme == "https", view.url?.host == "chatgpt.com" else {
            sample = "No ChatGPT page available in Direct mode."
            return
        }
        sample = "Checking page…"
        DispatchQueue.main.asyncAfter(deadline: .now() + 5) {
            if request == id { sample = "WebKit did not respond within 5 seconds." }
        }
        view.evaluateJavaScript(PageProbe.read) { [weak view] value, error in
            guard request == id else { return }
            request = UUID()
            guard let view = view, view === browser.web else { sample = "Tab changed. Refresh the report."; return }
            if let error = error {
                sample = "Page check failed · code \((error as NSError).code)"
            } else {
                sample = PageProbe.format(value)
                localDetails = PageProbe.reviewDetails(value)
            }
        }
    }

    var body: some View {
        List {
            Section {
                Button { refresh() } label: { Label("Refresh report", systemImage: "arrow.clockwise") }
                Button {
                    UIPasteboard.general.setItems([["public.utf8-plain-text": report]], options: [.localOnly: true])
                    copied = true
                } label: { Label(copied ? "Copied" : "Copy report", systemImage: copied ? "checkmark" : "doc.on.doc") }
                ShareLink(item: report) { Label("Share report", systemImage: "square.and.arrow.up") }
            } footer: {
                Text("Use Direct mode. Wait 15 seconds after opening ChatGPT, then refresh. The report excludes chats, URLs and account details.")
            }
            Section {
                Toggle("Compatibility fixes", isOn: $compatibilityEnabled)
            } footer: {
                Text("Restart Next Chat completely to apply a change. Existing sign-in data is kept.")
            }
            Section {
                DisclosureGroup(isExpanded: $showDetails) {
                    Text(reviewedText).font(.system(.footnote, design: .monospaced)).textSelection(.enabled)
                    Button {
                        UIPasteboard.general.setItems([["public.utf8-plain-text": reviewedText]], options: [.localOnly: true])
                        detailsCopied = true
                    } label: {
                        Label(detailsCopied ? "Copied" : "Copy reviewed errors", systemImage: detailsCopied ? "checkmark" : "doc.on.doc")
                    }.disabled(localDetails == "No exact errors captured." && sourceSnippet.isEmpty)
                } label: {
                    Label("Exact JavaScript errors", systemImage: "exclamationmark.triangle")
                }
            } footer: {
                Text("Local review only. Exact error text can contain private website data. Inspect it before choosing to copy or share. The normal report never includes this text.")
            }
            Section {
                Button { inspectSource() } label: {
                    if inspecting { ProgressView() }
                    else { Label("Inspect failing script", systemImage: "magnifyingglass") }
                }.disabled(inspecting)
            } footer: {
                Text("Makes one same-site read-only request for the failing source when tapped. A fresh response may differ. Only fixed labels enter the standard report; any source fragment requires local review above.")
            }
            Section("Current tab") {
                Text(report).font(.system(.footnote, design: .monospaced)).textSelection(.enabled)
            }
            Section {
                Text("Build 24 inspects the remaining syntax error and import-map support. It preserves the previous compatibility fixes. No external loader or security-policy changes are included.")
                    .font(.footnote).foregroundStyle(.secondary)
            }
        }
        .navigationTitle("Page diagnostics")
        .navigationBarTitleDisplayMode(.inline)
        .onAppear { refresh() }
        .onDisappear { request = UUID(); sourceRequest = UUID(); sourceSnippet = ""; localDetails = "No exact errors captured."; showDetails = false }
    }
}
