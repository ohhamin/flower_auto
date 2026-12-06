function(order, explicit) {
  'use strict';
  const normalize = s => String(s || '').replace(/[\s*＊:：()（）·+\-]/g,'').toLowerCase();
  const result = {screen:'none',filled:0,done:[],skipped:[]};
  const host = location.hostname.toLowerCase();
  if (location.protocol !== 'https:' || !['xn--js0b539d.net','꽃팡.net'].includes(host) || (location.port && location.port !== '443')) return result;
  const text = normalize(document.body?.innerText || '');
  const visible = e => !!e && e.isConnected && e.getClientRects().length > 0 && getComputedStyle(e).visibility !== 'hidden';
  const controls = Array.from(document.querySelectorAll('input,select,textarea')).filter(e => visible(e) && !e.disabled && !['hidden','password','submit','button','reset','file','image'].includes((e.type||'').toLowerCase()));
  const editable = e => !e.readOnly && !e.disabled;
  const labels = e => {
    const out = [];
    const add = x => { if(x && String(x).trim().length<=90) out.push(normalize(x)); };
    for(const l of Array.from(e.labels || [])) add(l.innerText || l.textContent);
    add(e.getAttribute('aria-label'));add(e.getAttribute('placeholder'));
    const labelled = e.getAttribute('aria-labelledby');
    if(labelled) for(const id of labelled.split(/\s+/)) add(document.getElementById(id)?.innerText);
    // Nearby labels, excluding multi-field containers and headings belonging to a different control.
    let node=e;
    for(let depth=0;node && depth<4;depth++,node=node.parentElement) {
      if(node!==e && node.querySelectorAll('input:not([type=hidden]),select,textarea').length>1) break;
      const prev=node.previousElementSibling;
      if(prev && !prev.matches('input,select,textarea') && !prev.querySelector('input,select,textarea,button')) add(prev.innerText||prev.textContent);
      if(node!==e) {
        for(const l of node.querySelectorAll('label,legend')) {
          if(!l.htmlFor || l.htmlFor===e.id) add(l.innerText||l.textContent);
        }
        add(node.innerText);
      }
    }
    return new Set(out.filter(Boolean));
  };
  const find = (names, predicate=()=>true) => {
    const expected=new Set(names.map(normalize));
    const found=controls.filter(e=>editable(e)&&predicate(e)&&Array.from(labels(e)).some(l=>expected.has(l)));
    return found.length===1?found[0]:null;
  };
  const report=(title,ok)=>{ (ok?result.done:result.skipped).push(title); if(ok) result.filled++; };
  const write=(e,v)=>{
    if(!e||!editable(e)||!v) return false;
    const before=String(e.value||'');
    if(before===v) return true;
    // A default date may be replaced; never overwrite a user-entered nonempty value.
    if(before && !(e.type==='date'&&before===e.defaultValue)) return false;
    const proto=e.tagName==='TEXTAREA'?HTMLTextAreaElement.prototype:HTMLInputElement.prototype;
    const setter=Object.getOwnPropertyDescriptor(proto,'value')?.set;
    if(!setter) return false;
    setter.call(e,v);
    e.dispatchEvent(new Event('input',{bubbles:true}));e.dispatchEvent(new Event('change',{bubbles:true}));
    return e.value===v;
  };
  const textField=(key,title,names)=>{
    const val=String(order[key]||'').trim(); if(!val)return;
    report(title,write(find(names,e=>e.tagName==='TEXTAREA'||(e.tagName==='INPUT'&&!['radio','checkbox'].includes(e.type))),val));
  };
  const select=(key,title,names,values)=>{
    const val=String(order[key]||'').trim(); if(!val)return;
    const e=find(names,e=>e.tagName==='SELECT'); if(!e){report(title,false);return;}
    const matches=Array.from(e.options).filter(o=>!o.disabled&&values.map(normalize).includes(normalize(o.textContent)));
    if(matches.length!==1){report(title,false);return;}
    const target=matches[0],current=e.options[e.selectedIndex];
    if(current===target){report(title,true);return;}
    if(current && current.value && !current.defaultSelected && e.selectedIndex!==0){report(title,false);return;}
    e.value=target.value;e.dispatchEvent(new Event('input',{bubbles:true}));e.dispatchEvent(new Event('change',{bubbles:true}));
    report(title,e.value===target.value);
  };
  const radio=(title,choice)=>{
    const e=find([choice],e=>e.type==='radio'); if(!e){report(title,false);return;}
    if(e.checked){report(title,true);return;}
    const group=controls.filter(x=>x.type==='radio'&&x.name&&x.name===e.name);
    const checked=group.find(x=>x.checked);
    if(!e.name||group.length<2||(checked&&!checked.defaultChecked)){report(title,false);return;}
    e.click();report(title,e.checked);
  };
  // Search popup only: never run on a login form or arbitrary page.
  if(text.includes('도로명주소')&&text.includes('지번주소')&&text.includes('검색')&&!text.includes('경조사어')){
    result.screen='address';
    if(!explicit)return result;
    const search=controls.filter(e=>editable(e)&&e.tagName==='INPUT'&&['text','search'].includes(e.type));
    const field=find(['검색','검색어','배송지검색','주소검색','상호'],e=>e.tagName==='INPUT'&&['text','search'].includes(e.type))||(search.length===1?search[0]:null);
    if(order.place)report('배송지 검색어',write(field,String(order.place)));
    return result;
  }
  if(!(text.includes('본부발주')&&text.includes('배송지')&&text.includes('경조사어')&&text.includes('발주하기')&&text.includes('받는분')))return result;
  result.screen='order';
  textField('productDetail','상세 상품명',['상세상품명']);
  select('quantity','수량',['수량'],[String(order.quantity||''),String(order.quantity||'')+'개']);
  textField('originalAmount','원청액',['원청금액','원청액','원청액옵션제외']);
  textField('recipient','받는 분 성함',['받는분성함','받는분성명','받는분']);
  const contact=String(order.mobile||order.telephone||'').trim();
  if(contact)report('받는 분 연락처',write(find(['받는분연락처','받는분휴대폰','휴대폰','연락처'],e=>e.tagName==='INPUT'&&['text','tel','number'].includes(e.type)),contact));
  textField('date','배달일자',['배송요청일시','배송요청일','배달일시','배달일자']);
  const time=String(order.time||'');
  if(order.deliveryMode==='즉시발송')select('deliveryMode','배송 시간',['배송요청일시','배송요청시간','배달일시','배달시간'],['즉시발송']);
  else if(time) {
    const names=[time,time+'까지'];
    const parts=time.split(':'); if(parts.length===2){names.push(Number(parts[0])+'시 '+parts[1]+'분');if(parts[1]==='00')names.push(Number(parts[0])+'시');}
    select('time','배송 시간',['배송요청일시','배송요청시간','배달일시','배달시간'],names);
  }
  // Never fill the address ID / lookup result itself.
  textField('addressDetail','상세 장소',['상세주소','상세장소','배송지상세','배송지상세주소']);
  if(order.messageType)radio('메시지 종류',String(order.messageType));
  textField('ribbon','경조사어',['경조사어직접입력','경조사어']);
  // Ribbon fields: require a group with exactly five visible text inputs and the exact group heading.
  const ribbonTitle=Array.from(document.querySelectorAll('label,legend,div,span,td,th,p')).filter(e=>visible(e)&&normalize(e.innerText)==='보내는분리본글');
  let groups=[];
  for(const heading of ribbonTitle){
    for(let p=heading.parentElement,depth=0;p&&depth<5;p=p.parentElement,depth++){
      const inputs=controls.filter(e=>p.contains(e)&&e.tagName==='INPUT'&&e.type==='text'&&editable(e));
      if(inputs.length===5){if(!groups.some(g=>g.every((x,i)=>x===inputs[i])))groups.push(inputs);break;}
      if(inputs.length>5)break;
    }
  }
  const ribbonGroup=groups.length===1?groups[0]:null;
  for(let i=1;i<=5;i++){const val=String(order['ribbonSender'+i]||'').trim();if(val)report('리본글 '+i,write(ribbonGroup?.[i-1],val));}
  textField('notes','요청사항',['요청사항','기타요청사항','배송요청사항']);
  if(order.photoRequest==='요청'||order.photoRequest==='미요청'){
    const e=find(['현장사진요청'],x=>x.type==='checkbox'),wanted=order.photoRequest==='요청';
    if(e&&e.checked!==wanted&&e.checked===e.defaultChecked)e.click();
    report('현장사진 요청',!!e&&e.checked===wanted);
  }
  result.skipped.push('상품 검색 및 선택','배송지 검색 및 선택','최종 결제액 확인');
  return result;
}