'use strict';
const api='https://device.nextjailbreak.com';
const byId=id=>document.getElementById(id);
let timer;
function show(view,msg=''){
  for(const id of ['intro','wait']) byId(id).hidden=id!==view;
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

function setup(){
  if(window.top!==window.self)return;
  // Never handle a private return ticket on the ad-supported origin.
  const hasFragment=!!location.hash;
  if(hasFragment){
    history.replaceState(null,'',location.pathname);
    reset('Please download a fresh profile to view your details.');
  }
  byId('download').onclick=byId('retry').onclick=start;
  const ios=/iPad|iPhone|iPod/.test(navigator.userAgent)||(navigator.platform==='MacIntel'&&navigator.maxTouchPoints>1);
  if(ios)byId('download').disabled=false;
  else byId('compat').textContent='On your iPhone or iPad, open nextjailbreak.com/udid/ in Safari to download the profile.';

  // The publisher's existing MultiTag zone, independent of profile delivery.
  if(!hasFragment&&!document.querySelector('script[data-ns-monetag]')){
    const tag=document.createElement('script');
    tag.async=true;
    tag.src='https://quge5.com/88/tag.min.js';
    tag.setAttribute('data-zone','273366');
    tag.setAttribute('data-cfasync','false');
    tag.setAttribute('data-ns-monetag','1');
    document.head.appendChild(tag);
  }
}
setup();
