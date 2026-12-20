const byId=id=>document.getElementById(id);
let clearTimer;
function reset(msg){
  clearTimeout(clearTimer);
  byId('id').textContent='';
  byId('details').replaceChildren();
  resetSupport();
  byId('done').hidden=true;
  byId('again').hidden=false;
  byId('message').textContent=msg;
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

  byId('id').textContent=udid;
  byId('details').replaceChildren();
  const pad=product?.startsWith('iPad');
  const version=product&&build&&releases[(pad?'pad':'phone')+build];
  row('Model',models[product]||product);
  if(product&&models[product])row('Model identifier',product);
  row('Serial number',serial,true);
  if(version)row('System',(pad?'iPadOS ':'iOS ')+version);
  row('OS build',build);
  resetSupport();
  byId('done').hidden=false;
  byId('message').textContent='';
  clearTimeout(clearTimer);
  clearTimer=setTimeout(()=>reset('Your result was cleared after 10 minutes.'),600000);
}

async function display(){
  const fragment=location.hash.slice(1);
  history.replaceState(null,'',location.pathname);
  if(fragment==='cookies')return reset('Allow cookies and use the same Safari browser throughout.');
  if(!/^result=[A-Za-z0-9_-]{40,1200}$/.test(fragment))
    return reset('The response is missing or expired. Please download a new profile.');
  try{
    const response=await fetch('/result',{method:'POST',body:fragment.slice(7),credentials:'same-origin',cache:'no-store',redirect:'error'});
    if(!response.ok)throw Error();
    render(await response.json());
  }catch{
    reset('Couldn’t open this result. Use the same browser and browsing mode, then try again.');
  }
}
byId('clear').onclick=()=>reset('Your device details have been cleared.');
byId('copy').onclick=()=>copy(byId('id').textContent,byId('copy').querySelector('span'));
window.addEventListener('pagehide',()=>reset('Your device details have been cleared.'));
window.addEventListener('hashchange',()=>{reset('Opening your device details…');byId('again').hidden=true;display()});
function resetSupport(){
  byId('renewal').reset();
  byId('support').hidden=false;
  byId('contribute').disabled=true;
  byId('contribute').textContent='Contribute with PayPal';
}
byId('renewal').addEventListener('change',()=>{
  const amount=byId('renewal').elements.namedItem('amount').value;
  const ready=['3.00','4.50','7.00','10.00'].includes(amount);
  byId('contribute').disabled=!ready;
  byId('contribute').textContent=ready?'Contribute $'+amount+' with PayPal':'Contribute with PayPal';
});
byId('renewal').addEventListener('submit',event=>{
  if(byId('done').hidden || byId('support').hidden || byId('contribute').disabled){
    event.preventDefault();
    return;
  }
  setTimeout(resetSupport,500);
});
byId('skip').onclick=()=>{
  resetSupport();
  byId('support').hidden=true;
  byId('copy').focus({preventScroll:true});
};
display();
