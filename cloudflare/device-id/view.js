const byId=id=>document.getElementById(id);
let clearTimer;
function reset(msg){
  clearTimeout(clearTimer);
  byId('id').textContent='';
  byId('summary-model').textContent='';
  byId('summary-id').textContent='';
  byId('details').replaceChildren();
  resetSupport();
  showDevice(false);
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
  byId('summary-model').textContent=models[product]||product||'Your device';
  byId('summary-id').textContent='UDID ending '+udid.slice(-5);
  byId('details').replaceChildren();
  const pad=product?.startsWith('iPad');
  const version=product&&build&&releases[(pad?'pad':'phone')+build];
  row('Model',models[product]||product);
  if(product&&models[product])row('Model identifier',product);
  row('Serial number',serial,true);
  if(version)row('System',(pad?'iPadOS ':'iOS ')+version);
  row('OS build',build);
  resetSupport();
  showDevice(false);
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
const sheet=byId('review-sheet');
const form=byId('renewal');
let reviewedAmount='';
function selection(){
  const value=form.elements.namedItem('amount').value;
  return ['3.00','4.50','7.00','10.00'].includes(value)?value:'';
}
function invalidateReview(){
  reviewedAmount='';
  byId('contribute').disabled=true;
  byId('review-total').textContent='';
  byId('review-tier').textContent='';
  byId('review-model').textContent='';
  byId('review-id').textContent='';
}
function closeReview(){
  if(sheet.open)sheet.close();
  invalidateReview();
}
function resetSupport(){
  closeReview();
  form.reset();
  byId('payment-info').open=false;
  byId('review').disabled=true;
}
function showDevice(open){
  byId('device-panel').hidden=!open;
  byId('show-device').setAttribute('aria-expanded',String(open));
  byId('device-link').hidden=open;
}
byId('show-device').onclick=()=>showDevice(byId('device-panel').hidden);
byId('device-link').onclick=()=>{
  showDevice(true);
  byId('show-device').focus({preventScroll:true});
  byId('support').scrollIntoView({block:'start'});
};
byId('summary-copy').onclick=async()=>{
  const value=byId('id').textContent;
  if(!value)return;
  const caption=byId('summary-id');
  const previous='UDID ending '+value.slice(-5);
  try{
    await navigator.clipboard.writeText(value);
    if(byId('id').textContent!==value)return;
    caption.textContent='UDID copied';
    setTimeout(()=>{if(byId('id').textContent===value)caption.textContent=previous},1600);
  }catch{showDevice(true);byId('id').scrollIntoView({block:'center'})}
};
form.addEventListener('change',()=>{
  closeReview();
  byId('review').disabled=!selection();
});
byId('review').onclick=()=>{
  const amount=selection();
  if(!amount || byId('done').hidden)return;
  reviewedAmount=amount;
  byId('review-total').textContent='$'+amount+' USD';
  const tier=form.querySelector('input[name="amount"]:checked + span data').textContent;
  byId('review-tier').textContent='Renewal tier · '+tier;
  byId('review-model').textContent=byId('summary-model').textContent;
  byId('review-id').textContent='UDID ending '+byId('id').textContent.slice(-5);
  byId('contribute').disabled=false;
  sheet.showModal();
  sheet.scrollTop=0;
};
byId('change').onclick=closeReview;
sheet.addEventListener('close',()=>{if(!sheet.open)invalidateReview()});
form.addEventListener('submit',event=>{
  if(byId('done').hidden || !sheet.open || !reviewedAmount || reviewedAmount!==selection() || byId('contribute').disabled){
    event.preventDefault();
    return;
  }
  byId('contribute').disabled=true;
  setTimeout(resetSupport,500);
});
display();
