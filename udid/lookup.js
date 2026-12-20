'use strict';
const api='https://device.nextjailbreak.com';
const byId=id=>document.getElementById(id);
let timer,clearTimer;
function show(view,msg=''){
  for(const id of ['intro','wait','done']) byId(id).hidden=id!==view;
  byId('message').textContent=msg;
  window.scrollTo(0,0);
}
const post=async(path,body='')=>{
  const response=await fetch(api+path,{method:'POST',body,credentials:'include',cache:'no-store',redirect:'error'});
  if(!response.ok) throw Error();
  return response;
};
function reset(msg=''){
  clearTimeout(timer);
  clearTimeout(clearTimer);
  byId('id').textContent='';
  byId('details').replaceChildren();
  byId('copy').querySelector('span').textContent='Copy UDID';
  show('intro',msg);
}
async function start(){
  const download=byId('download');
  if(download.disabled)return;
  download.disabled=byId('retry').disabled=true;
  byId('message').textContent='';
  try{
    await post('/start');
    show('wait');
    clearTimeout(timer);
    timer=setTimeout(()=>reset('Download a new profile if you still need your device details.'),480000);
    location.assign(api+'/device.mobileconfig');
  }catch{
    reset('Couldn’t start the download. Check your connection and try again in Safari.');
  }finally{
    download.disabled=byId('retry').disabled=false;
  }
}
async function copy(value,label){
  const old=label.textContent;
  if(old==='Copied')return;
  try{
    await navigator.clipboard.writeText(value);
    label.textContent='Copied';
    setTimeout(()=>{label.textContent=old},1800);
  }catch{
    byId('message').textContent='Touch and hold the value to copy it manually.';
  }
}
function row(label,value,canCopy=false){
  const line=document.createElement('div'), term=document.createElement('dt'), desc=document.createElement('dd');
  term.textContent=label;
  desc.textContent=value||'Not provided by iOS';
  if(canCopy&&value){
    const btn=document.createElement('button');
    btn.textContent='Copy';
    btn.setAttribute('aria-label','Copy '+label);
    btn.onclick=()=>copy(value,btn);
    desc.append(btn);
  }
  line.append(term,desc);
  byId('details').append(line);
}
function render({udid,product,serial,build}){
  if(!udid)throw Error();
  clearTimeout(timer);
  byId('id').textContent=udid;
  byId('details').replaceChildren();
  const pad=product?.startsWith('iPad');
  const version=product&&build&&releases[(pad?'pad':'phone')+build];
  row('Model',models[product]||product);
  if(product&&models[product])row('Model identifier',product);
  row('Serial number',serial,true);
  if(version)row('System',(pad?'iPadOS ':'iOS ')+version);
  row('OS build',build);
  show('done');
  clearTimeout(clearTimer);
  clearTimer=setTimeout(()=>reset('Your result was cleared after 10 minutes.'),600000);
}

async function readReturn(){
  const fragment=location.hash.slice(1);
  if(!fragment)return;
  history.replaceState(null,'',location.pathname);
  if(fragment==='cookies')return reset('Allow cookies and use Safari for both the download and the result.');
  if(!/^result=[A-Za-z0-9_-]{40,1200}$/.test(fragment))
    return reset('The profile response was invalid or expired. Download a new profile and try again.');
  show('wait');
  byId('progress').textContent='Opening your device details…';
  try{
    const response=await post('/result',fragment.slice(7));
    render(await response.json());
  }catch{
    reset('Couldn’t open this result. Use the same Safari browser and browsing mode, then download a new profile.');
  }finally{
    byId('progress').textContent='Waiting for your device…';
  }
}
byId('clear').onclick=()=>reset();
byId('copy').onclick=()=>copy(byId('id').textContent,byId('copy').querySelector('span'));
byId('download').onclick=byId('retry').onclick=start;
window.addEventListener('hashchange',readReturn);
window.addEventListener('pagehide',()=>{if(!byId('done').hidden)reset()});
if(window.top===window.self){
  const ios=/iPad|iPhone|iPod/.test(navigator.userAgent)||(navigator.platform==='MacIntel'&&navigator.maxTouchPoints>1);
  if(ios)byId('download').disabled=false;
  else byId('compat').textContent='On your iPhone or iPad, open nextjailbreak.com/udid/ in Safari to download the profile.';
  readReturn();
}
