// Self-contained result page. Do not load publisher scripts in the device origin.
import {readFileSync,writeFileSync} from 'node:fs';
const read=name=>readFileSync(name,'utf8');
const css=read('../../udid/lookup.css').replace('url(flow.webp)','url(https://nextjailbreak.com/udid/flow.webp)')+'\n'+read('support.css');
const js=read('../../udid/models.js')+'\n'+read('view.js');
const view=read('view.template').replace('/*STYLE*/',()=>css).replace('/*SCRIPT*/',()=>js);
if(/<script[^>]+src=|monetag|googletagmanager|quge5/i.test(view))throw Error('Unexpected third-party script in private view');
writeFileSync('generated-view.mjs','export default '+JSON.stringify(view)+';\n');
