/* Standalone design prototype. Routes and durations are illustrative, never navigation directions. */
'use strict';
const $ = (id) => document.getElementById(id);
const paths = {
  calendar:'M6 3v3m12-3v3M3 9h18M5 5h14a2 2 0 0 1 2 2v12a2 2 0 0 1-2 2H5a2 2 0 0 1-2-2V7a2 2 0 0 1 2-2Z',
  people:'M16 21v-2a4 4 0 0 0-4-4H6a4 4 0 0 0-4 4v2m17 0v-2a4 4 0 0 0-3-3.87M9 11a4 4 0 1 0 0-8 4 4 0 0 0 0 8Zm8-7a4 4 0 0 1 0 7',
  wallet:'M20 8V5a2 2 0 0 0-2-2H5a3 3 0 0 0 0 6h15v12H5a3 3 0 0 1-3-3V6m18 7h-5v4h5m-2-2h.01',
  plane:'m22 2-7 20-4-9-9-4 20-7ZM22 2 11 13',
  ticket:'M3 7h18v4a2 2 0 0 0 0 4v4H3v-4a2 2 0 0 0 0-4V7Zm12 0v3m0 3v3m0 2v1',
  note:'M14 2H5a2 2 0 0 0-2 2v16a2 2 0 0 0 2 2h14a2 2 0 0 0 2-2V9l-7-7Zm0 0v7h7M7 13h10M7 17h7',
  list:'M8 6h13M8 12h13M8 18h13M3 6h.01M3 12h.01M3 18h.01',
  map:'m3 6 6-3 6 3 6-3v15l-6 3-6-3-6 3V6Zm6-3v15m6-12v15',
  pin:'M20 10c0 6-8 12-8 12S4 16 4 10a8 8 0 1 1 16 0ZM15 10a3 3 0 1 1-6 0 3 3 0 0 1 6 0Z',
  plus:'M12 5v14M5 12h14',
  fit:'M8 3H3v5m13-5h5v5M3 16v5h5m13-5v5h-5M9 9h6v6H9Z',
  expand:'M8 3H3v5m13-5h5v5M3 16v5h5m13-5v5h-5',
  edit:'m15 5 4 4M4 20l4-1L21 6a2.8 2.8 0 0 0-4-4L4 15l-1 6Z',
  close:'m6 6 12 12M6 18 18 6',
  walk:'M14 4h.01M13 8l-3 5 4 3v6m-4-9-4 7m7-12 3 4h4m-7-4-4-1-3 4',
  drive:'m5 7 2-4h10l2 4m-14 0h14l2 4v7H3v-7l2-4Zm-2 7h18M6 18v3m12-3v3M6 11h.01M18 11h.01',
  transit:'M5 16V5a2 2 0 0 1 2-2h10a2 2 0 0 1 2 2v11a2 2 0 0 1-2 2H7a2 2 0 0 1-2-2Zm0-9h14M5 13h14M8 18l-3 4m11-4 3 4M8 16h.01m8 0h.01',
  moon:'M20 14A9 9 0 0 1 10 4a9 9 0 1 0 10 10Z',
  sun:'M12 2v2m0 16v2M2 12h2m16 0h2M5 5l1 1m12 12 1 1M5 19l1-1M18 6l1-1M16 12a4 4 0 1 1-8 0 4 4 0 0 1 8 0Z',
  up:'m6 14 6-6 6 6', down:'m6 10 6 6 6-6', trash:'M3 6h18M9 6V3h6v3M5 6l1 15h12l1-15M10 10v7m4-7v7',
  chevron:'m9 6 6 6-6 6', left:'m15 6-6 6 6 6', hotel:'M3 21V7h18v14M3 12h18M7 7V3h10v4M7 16h3m4 0h3M10 21v-3h4v3', station:'M5 17V5a2 2 0 0 1 2-2h10a2 2 0 0 1 2 2v12H5ZM5 8h14M8 17l-3 5m11-5 3 5M8 13h.01M16 13h.01',
  route:'M5 5h12a4 4 0 0 1 0 8H7a4 4 0 0 0 0 8h12M5 5h.01M19 21h.01'
};
function icon(name) {return `<svg class="icon" viewBox="0 0 24 24" aria-hidden="true"><path d="${paths[name] || paths.pin}"/></svg>`;}
function escapeHTML(value) {return String(value ?? '').replace(/[&<>"']/g, c => ({'&':'&amp;','<':'&lt;','>':'&gt;','"':'&quot;',"'":'&#39;'}[c]));}
document.querySelectorAll('[data-icon]').forEach(el => el.insertAdjacentHTML('afterbegin',icon(el.dataset.icon)));
$('theme').innerHTML=icon('moon');$('expand').innerHTML=icon('expand');
['close-form','close-about','close-move'].forEach(id => $(id).innerHTML=icon('close'));
$('previous-day').innerHTML=icon('left');$('next-day').innerHTML=icon('chevron');
const places = [
  {id:'eiffel',name:'Eiffel Tower',address:'Champ de Mars, 5 Avenue Anatole France',lat:48.8584,lon:2.2945},
  {id:'tuileries',name:'Jardin des Tuileries',address:'Place de la Concorde, 75001 Paris',lat:48.8635,lon:2.3275},
  {id:'louvre',name:'Louvre Museum',address:'Rue de Rivoli, 75001 Paris',lat:48.8606,lon:2.3376},
  {id:'notredame',name:'Notre-Dame de Paris',address:'6 Parvis Notre-Dame, 75004 Paris',lat:48.853,lon:2.3499},
  {id:'sacre',name:'Sacré-Cœur',address:'35 Rue du Chevalier de la Barre',lat:48.8867,lon:2.3431},
  {id:'montmartre',name:'Place du Tertre',address:'Place du Tertre, 75018 Paris',lat:48.8865,lon:2.3409},
  {id:'moulin',name:'Moulin Rouge',address:'82 Boulevard de Clichy, 75018 Paris',lat:48.8841,lon:2.3323},
  {id:'orsay',name:'Musée d’Orsay',address:'Esplanade Valéry Giscard d’Estaing',lat:48.86,lon:2.3266},
  {id:'luxembourg',name:'Luxembourg Gardens',address:'Rue de Médicis, 75006 Paris',lat:48.8462,lon:2.3372},
  {id:'pantheon',name:'Panthéon',address:'Place du Panthéon, 75005 Paris',lat:48.8462,lon:2.3464},
  {id:'marais',name:'Place des Vosges',address:'Place des Vosges, 75004 Paris',lat:48.8556,lon:2.3655},
  {id:'pic',name:'Île de la Jatte',address:'Boulevard du Parc, Neuilly-sur-Seine',lat:48.8918,lon:2.2759,city:'Neuilly-sur-Seine'},
  {id:'neuilly-market',name:'Place du Marché',address:'Place du Marché, Neuilly-sur-Seine',lat:48.8845,lon:2.2699,city:'Neuilly-sur-Seine'},
  {id:'triomphe',name:'Arc de Triomphe',address:'Place Charles de Gaulle, 75008 Paris',lat:48.8738,lon:2.295},
];
const dayInfo=[{date:'Fri, 14 May',full:'Friday, 14 May',title:'The Paris essentials',city:'Paris',color:'#7c3aed'}, {date:'Sat, 15 May',full:'Saturday, 15 May',title:'A day in Montmartre',city:'Paris',color:'#2563eb'}, {date:'Sun, 16 May',full:'Sunday, 16 May',title:'Gardens & little streets',city:'Paris',color:'#0f766e'}, {date:'Mon, 17 May',full:'Monday, 17 May',title:'A morning by the Seine',city:'Neuilly-sur-Seine',color:'#b45309'}];
const seed = () => ({days:[
  [makeActivity('eiffel',0,3,'Book tickets in advance. Leave time to enjoy the view together.'),makeActivity('tuileries',0,2,'A picnic and a slow stroll through the gardens.'),makeActivity('louvre',64,3,'Book an afternoon slot. Pick a few highlights.'),makeActivity('notredame',0,2,'Walk along the Seine afterwards.')],
  [makeActivity('sacre',0,3,'Start early, before the crowds.'),makeActivity('montmartre',0,2,'Find a café for lunch.'),makeActivity('moulin',0,1,'See the famous windmill.'),makeActivity('orsay',48,3,'A family afternoon with the Impressionists.')],
  [makeActivity('luxembourg',0,2,'Sail a little boat on the pond.'),makeActivity('pantheon',39,2,''),makeActivity('marais',0,2,'A relaxed afternoon in the Marais.')],[makeActivity('pic',0,2,'A walk in the park before lunch.'),makeActivity('neuilly-market',0,2,'Coffee on the square.')]],modes:{}});
function makeActivity(place,price,priority,notes) {return {...places.find(p=>p.id===place),id:crypto.randomUUID(),place,price,priority,notes};}
let data;try{const saved=JSON.parse(localStorage.getItem('hamster-map-design-v2'));data=saved&&Array.isArray(saved.days)&&saved.days.length===4?saved:seed();}catch{data=seed();}
const expandedDetails=new Set();
let moving=null, listForm=null;
let mapScope='all', mapCity='Paris';
let day=0, selected=null, popup=null, editing=null, placing=null, listMode=false, view={x:0,y:0,w:1100,h:800}, toastTimer;
const hotels=[
  {id:'paris-hotel',name:'Hôtel Le Six',address:'14 Rue Stanislas, Paris',city:'Paris',lat:48.8437,lon:2.3296,start:0,checkout:2},
  {id:'neuilly-hotel',name:'Hôtel des Sablons',address:'Rue de Chartres, Neuilly-sur-Seine',city:'Neuilly-sur-Seine',lat:48.8815,lon:2.2725,start:2,checkout:3}
];
const stations=[
  {id:'nord',name:'Gare du Nord',city:'Paris',lat:48.8809,lon:2.3553,description:'Arrival · Friday, 14 May'},
  {id:'montparnasse',name:'Gare Montparnasse',city:'Paris',lat:48.8411,lon:2.3208,description:'Arrival in Paris · Sunday, 16 May'},
  {id:'sablons',name:'Les Sablons',city:'Neuilly-sur-Seine',lat:48.8809,lon:2.2723,description:'Arrival and departure · 16–17 May'}
];
const modes={walk:{label:'Walking',short:'Walk',color:'#7c3aed',speed:4.5},drive:{label:'Driving',short:'Drive',color:'#2563eb',speed:20},transit:{label:'Public transport',short:'Transit',color:'#0f766e',speed:16}};
const activities=()=>data.days[day];
const money=n=>new Intl.NumberFormat('en-GB',{style:'currency',currency:'EUR',maximumFractionDigits:n%1?2:0}).format(n);
function save(){try{localStorage.setItem('hamster-map-design-v2',JSON.stringify(data));}catch{showToast('Browser storage is unavailable. Edits will last until this page is closed.');}}
function point(a){return {x:((a.lon+180)/360*16384-8295)*256,y:((1-Math.asinh(Math.tan(a.lat*Math.PI/180))/Math.PI)/2*16384-5634)*256};}
function fromPoint(x,y){return {lon:(x/256+8295)/16384*360-180,lat:Math.atan(Math.sinh(Math.PI*(1-2*(y/256+5634)/16384)))*180/Math.PI};}
function legMode(a,b){return data.modes[`${a.id}:${b.id}`] || ((a.place==='eiffel'||b.place==='orsay')?'transit':'walk');}
function legStats(a,b,mode){const p=point(a),q=point(b);const km=Math.hypot(p.x-q.x,p.y-q.y)*.0063*1.22;return {km,mins:Math.max(2,Math.round(km/modes[mode].speed*60+(mode==='transit'?7:mode==='drive'?4:0)))};}
function totals(){let km=0,mins=0,legs=0;activities().forEach((a,i)=>{const b=activities()[i+1];if(b&&a.lat!=null&&b.lat!=null){const s=legStats(a,b,legMode(a,b));km+=s.km;mins+=s.mins;legs++;}});return {km,mins,legs};}
function time(n){return n>=60?`${Math.floor(n/60)} h ${n%60?`${n%60} min`:''}`:`${n} min`;}
function render(){
  renderNavigation();
  $('day-date').textContent=dayInfo[day].full;$('day-title').textContent=dayInfo[day].title;
  const t=totals(),cost=activities().reduce((s,a)=>s+Number(a.price),0);
  $('day-summary').innerHTML=`<span>${activities().length} ${activities().length===1?'activity':'activities'}</span><span>${t.legs?`${time(t.mins)} travel`:'Your day, your pace'}</span><span class="cost">${money(cost)}</span>`;
  $('trip-budget').innerHTML=icon('wallet')+money(data.days.flat().reduce((s,a)=>s+Number(a.price),0));
  const scroll=$('activities').scrollTop;
  $('activities').innerHTML=activities().length?activities().map((a,i)=>{
    const b=activities()[i+1],m=b&&legMode(a,b),stats=b&&a.lat!=null&&b.lat!=null&&legStats(a,b,m);
    return `<article class="activity-card priority-${a.priority} ${selected===a.id?'selected':''}" data-card="${a.id}"><button class="activity-main" data-select="${a.id}" aria-pressed="${selected===a.id}" aria-label="Select ${escapeHTML(a.name)}"><span class="stop-number">${i+1}</span><span class="activity-text"><span class="activity-name">${escapeHTML(a.name)}</span><span class="activity-address">${escapeHTML(a.address||'Address optional')}</span><span class="activity-meta"><span>${money(Number(a.price))}</span><span class="priority-label">${['','If we have time','Would love to','Must see'][a.priority]}</span></span>${a.lat==null?'<span class="unplaced">No pin · place on map</span>':''}</span></button><div class="card-tools"><button class="icon-button" data-edit="${a.id}" aria-label="Edit ${escapeHTML(a.name)}" title="Edit activity">${icon('edit')}</button>${i?`<button class="icon-button" data-up="${a.id}" aria-label="Move ${escapeHTML(a.name)} earlier" title="Move earlier">${icon('up')}</button>`:''}</div></article>${b?`<div class="leg"><div class="leg-label">${icon('route')}${stats?`${time(stats.mins)} · ${stats.km.toFixed(1)} km`:'Add locations to build this route'}</div><div class="leg-modes">${Object.entries(modes).map(([key,v])=>`<button class="mode-button" data-mode="${key}" data-leg="${i}" aria-pressed="${m===key}" aria-label="${v.label} from ${escapeHTML(a.name)} to ${escapeHTML(b.name)}" title="${v.label}">${icon(key)}${v.short}</button>`).join('')}</div></div>`:''}`;
  }).join(''):`<div class="empty-state">${icon('map')}<h3>A day of possibilities</h3><p>Add your first activity and<br>start connecting the dots.</p></div>`;
  $('activities').scrollTop=scroll;
  $('map-day-label').textContent=scopeLabel();
  $('sidebar-city').textContent=dayInfo[day].city;
  $('activities').style.setProperty('--day-color',dayInfo[day].color);
  renderLegend();
  $('route-summary').innerHTML=t.legs?`${icon('route')}<div><strong>${t.km.toFixed(1)} km</strong> total route</div><span class="summary-divider"></span><div><strong>${time(t.mins)}</strong> travel</div>`:`${icon('pin')}<span>${activities().length?'Add two locations to see your route':'Your next adventure starts here'}</span>`;
  renderOriginalList();renderMap();renderPopup();
}
function sidebarDays(){return dayInfo.map((_,i)=>i).filter(i=>mapScope!=='city'||dayInfo[i].city===mapCity);}
function visibleDays(){return dayInfo.map((_,i)=>i).filter(i=>mapScope==='all'||(mapScope==='city'?dayInfo[i].city===mapCity:i===day));}
function visibleActivities(){return visibleDays().flatMap(d=>data.days[d].map((a,i)=>({...a,day:d,number:i+1})));}
function visibleHotels(){return hotels.filter(h=>mapScope==='all'||(mapScope==='city'?h.city===mapCity:h.start<=day&&h.checkout>=day));}
function visibleStations(){return mapScope==='day'?[]:stations.filter(s=>mapScope==='all'||s.city===mapCity);}
function scopeLabel(){return mapScope==='all'?'All trip days':mapScope==='city'?`All days in ${mapCity}`:`Day ${day+1} · ${dayInfo[day].date}`;}
function renderNavigation(){
  if(mapScope==='city'&&!sidebarDays().includes(day))mapCity=dayInfo[day].city;
  const days=sidebarDays();
  $('sidebar-day').innerHTML=days.map(i=>`<option value="${i}">Day ${i+1} · ${dayInfo[i].date}</option>`).join('');$('sidebar-day').value=day;
  $('map-day').innerHTML=dayInfo.map((d,i)=>`<option value="${i}">Day ${i+1} · ${d.date}</option>`).join('');$('map-day').value=day;
  $('previous-day').disabled=day===days[0];$('next-day').disabled=day===days.at(-1);
  $('city-filter-label').hidden=mapScope!=='city';$('day-filter-label').hidden=mapScope!=='day';$('map-city').value=mapCity;
  document.querySelectorAll('[data-scope]').forEach(b=>b.setAttribute('aria-pressed',String(b.dataset.scope===mapScope)));
}
function renderLegend(){
  $('map-legend').innerHTML=visibleDays().map(i=>`<span><i style="background:${dayInfo[i].color}"></i>Day ${i+1}</span>`).join('')+
    `<span class="legend-hotel">${icon('hotel')}Hotels</span>`+(mapScope==='day'?'':`<span class="legend-station">${icon('station')}Stations</span>`);
}
function setScope(scope){
  mapScope=scope;
  if(scope==='city'&&!sidebarDays().includes(day))day=sidebarDays()[0];
  selected=null;popup=null;cancelPlacement();render();fit();
}
function setDay(i){
  if(i==null)return;day=Number(i);selected=null;popup=null;cancelPlacement();$('activities').scrollTop=0;render();
  if(mapScope==='day')fit();
}
function renderMap(){
  const rect=$('map-canvas').getBoundingClientRect();if(!rect.width)return;
  view.w=Math.min(view.w,1792,1536*rect.width/rect.height);view.h=view.w*rect.height/rect.width;
  view.x=Math.max(0,Math.min(1792-view.w,view.x));view.y=Math.max(0,Math.min(1536-view.h,view.y));
  $('map').setAttribute('viewBox',`${view.x} ${view.y} ${view.w} ${view.h}`);
  const scale=view.w/rect.width, points=[],display=new Map(),items=visibleActivities();
  const entries=[...items.map(a=>({...a,kind:'activity'})),...visibleHotels().map(h=>({...h,kind:'hotel'})),...visibleStations().map(s=>({...s,kind:'station'}))];
  entries.forEach(a=>{
    if(a.lat==null)return;
    const p=point(a);let q={...p};
    const inside=p.x>=view.x&&p.x<=view.x+view.w&&p.y>=view.y&&p.y<=view.y+view.h;
    if(inside){
      const minX=view.x+25*scale,maxX=view.x+view.w-25*scale,minY=view.y+25*scale,maxY=view.y+view.h-65*scale;
      const base={x:Math.max(minX,Math.min(maxX,p.x)),y:Math.max(minY,Math.min(maxY,p.y))};
      const offsets=[[0,0]];
      for(let ring=1;ring<7;ring++)for(let dx=-ring;dx<=ring;dx++)for(let dy=-ring;dy<=ring;dy++)if(Math.max(Math.abs(dx),Math.abs(dy))===ring)offsets.push([dx,dy]);
      q=base;
      for(const [dx,dy] of offsets){
        const candidate={x:base.x+dx*44*scale,y:base.y+dy*44*scale};
        if(candidate.x<minX||candidate.x>maxX||candidate.y<minY||candidate.y>maxY)continue;
        if(points.every(v=>Math.hypot(candidate.x-v.x,candidate.y-v.y)>=41*scale)){q=candidate;break;}
      }
    }
    points.push(q);display.set(a.id,q);
  });
  let lines='';
  if(visibleDays().includes(day))activities().forEach((a,i)=>{
    const b=activities()[i+1];if(!b||a.lat==null||b.lat==null)return;
    const p=point(a),q=point(b),m=legMode(a,b),color=dayInfo[day].color;
    const middle={x:p.x+(q.x-p.x)*.5,y:p.y+(q.y-p.y)*.34};
    const d=`M${p.x},${p.y} L${middle.x},${middle.y} L${q.x},${q.y}`;
    lines+=`<path d="${d}" fill="none" stroke="white" stroke-width="${7*scale}" stroke-linejoin="round" opacity=".9"/><path class="route-line" data-route="${i}" d="${d}" fill="none" stroke="${color}" stroke-width="${3*scale}" stroke-linejoin="round" ${m==='walk'?`stroke-dasharray="${4*scale} ${5*scale}"`:''}/><path class="route-line" data-route="${i}" d="${d}" fill="none" stroke="transparent" stroke-width="${18*scale}"/>`;
  });
  $('routes').innerHTML=lines;
  $('markers').innerHTML=entries.filter(a=>a.lat!=null).map(a=>{
    const p=point(a),q=display.get(a.id),isActivity=a.kind==='activity',color=isActivity?dayInfo[a.day].color:a.kind==='hotel'?'#be185d':'#334155';
    const isSelected=selected===a.id||popup?.id===a.id;
    const label=isActivity?(mapScope==='day'?a.number:`${a.day+1}.${a.number}`):'';
    const title=isActivity?`Day ${a.day+1}, activity ${a.number}: ${a.name}`:`${a.kind==='hotel'?'Hotel':'Transfer station'}: ${a.name}`;
    const leader=Math.hypot(p.x-q.x,p.y-q.y)>1?`<line x1="${p.x}" y1="${p.y}" x2="${q.x}" y2="${q.y}" stroke="${color}" stroke-width="${scale}"/>`:'';
    const drawing=isActivity?`<circle r="18" fill="${color}" stroke="white" stroke-width="3"/><text text-anchor="middle" y="4.5" fill="white" font-family="system-ui" font-size="${mapScope==='day'?14:11}" font-weight="700">${label}</text>`:`<rect x="-18" y="-18" width="36" height="36" rx="8" fill="${color}" stroke="white" stroke-width="3"/><g transform="translate(-10,-10) scale(.833)" fill="none" stroke="white" stroke-width="1.7" stroke-linecap="round" stroke-linejoin="round"><path d="${paths[a.kind]}"/></g>`;
    return leader+`<g class="marker" data-marker="${a.id}" data-kind="${a.kind}" ${isActivity?`data-day="${a.day}"`:''} role="button" tabindex="0" aria-label="${escapeHTML(title)}" transform="translate(${q.x},${q.y}) scale(${scale})"><title>${escapeHTML(title)}</title>${isSelected?`<circle r="26" fill="${color}" opacity=".2"/>`:''}${drawing}</g>`;
  }).join('');
}
function fit(){
  const all=[...visibleActivities(),...visibleHotels(),...visibleStations()].filter(a=>a.lat!=null).map(point),r=$('map-canvas').getBoundingClientRect();if(!r.width)return;
  if(!all.length){view={x:100,y:150,w:1450,h:1000};renderMap();return;}
  const minX=Math.min(...all.map(p=>p.x)),maxX=Math.max(...all.map(p=>p.x)),minY=Math.min(...all.map(p=>p.y)),maxY=Math.max(...all.map(p=>p.y));
  const w=Math.max(500,(maxX-minX)*1.3,(maxY-minY)*r.width/r.height*1.35),h=w*r.height/r.width;
  view={x:(minX+maxX-w)/2,y:(minY+maxY-h)/2,w,h};renderMap();
}
function zoom(factor){const w=Math.max(200,Math.min(2200,view.w*factor)),r=w/view.w;view.x+=view.w*(1-r)/2;view.y+=view.h*(1-r)/2;view.w=w;renderMap();}
function renderPopup(){const el=$('map-popup');el.hidden=!popup;if(!popup)return;
  if(popup.type==='activity'){
    const a=activities().find(a=>a.id===popup.id);if(!a){el.hidden=true;return;}
    el.innerHTML=`<button class="icon-button close-popup" data-close-popup aria-label="Close map details">${icon('close')}</button><div class="eyebrow">Activity ${activities().indexOf(a)+1} · Day ${day+1}</div><h3>${escapeHTML(a.name)}</h3><p>${escapeHTML(a.address||'Add a location to show this activity on the map.')}</p>${a.notes?`<p>${escapeHTML(a.notes)}</p>`:''}<span class="activity-meta">${money(Number(a.price))} · ${['','If we have time','Would love to','Must see'][a.priority]}</span><div class="popup-actions"><button class="primary" data-edit="${a.id}">${icon('edit')}Edit activity</button><button class="secondary" data-place="${a.id}">${icon('pin')}${a.lat==null?'Place on map':'Move pin'}</button></div><div class="popup-actions">${activities().indexOf(a)>0?`<button class="secondary" data-up="${a.id}">${icon('up')}Move earlier</button>`:''}<button class="secondary" data-delete="${a.id}">${icon('trash')}Remove</button></div>`;
  }else if(popup.type==='hotel'||popup.type==='station'){
    const item=(popup.type==='hotel'?hotels:stations).find(a=>a.id===popup.id);if(!item){el.hidden=true;return;}
    el.innerHTML=`<button class="icon-button close-popup" data-close-popup aria-label="Close map details">${icon('close')}</button><div class="place-popup-type ${popup.type}">${icon(popup.type)}${popup.type==='hotel'?'Hotel':'Transfer station'}</div><h3>${escapeHTML(item.name)}</h3><p>${escapeHTML(item.address||item.city)}</p><p>${popup.type==='hotel'?`Check-in ${dayInfo[item.start].date} · Checkout ${dayInfo[item.checkout].date}`:escapeHTML(item.description)}</p>`;
  }else{
    const i=popup.index,a=activities()[i],b=activities()[i+1];if(!a||!b){el.hidden=true;return;}
    const m=legMode(a,b);
    el.innerHTML=`<button class="icon-button close-popup" data-close-popup aria-label="Close route details">${icon('close')}</button><div class="eyebrow">Route ${i+1} · Day ${day+1}</div><h3>${escapeHTML(a.name)}</h3><p>to ${escapeHTML(b.name)}</p><div class="leg-modes">${Object.entries(modes).map(([key,v])=>`<button class="mode-option" data-mode="${key}" data-leg="${i}" aria-pressed="${m===key}">${icon(key)}${v.label}<span>${time(legStats(a,b,key).mins)}</span></button>`).join('')}</div><p class="field-hint">Illustrative travel times for this prototype.</p>`;
  }
}
function selectActivity(id){const d=data.days.findIndex(items=>items.some(a=>a.id===id));if(d<0)return;day=d;selected=id;popup={type:'activity',id};render();const card=document.querySelector(`[data-card="${id}"]`);if(card){const container=$('activities');container.scrollTo({top:container.scrollTop+card.getBoundingClientRect().top-container.getBoundingClientRect().top-8,behavior:'smooth'});}}
function showToast(message){$('toast').textContent=message;$('toast').hidden=false;clearTimeout(toastTimer);toastTimer=setTimeout(()=>$('toast').hidden=true,2800);}
function openForm(id){if(listMode){listForm={id:id||null,day};renderOriginalList();$('list-panel').querySelector('[name="name"]').focus();return;}editing=id||null;const a=id?activities().find(a=>a.id===id):null;
  $('form-title').textContent=a?'Edit activity':'Add activity';$('form-day').textContent=`Day ${day+1} · ${dayInfo[day].date}`;
  $('activity-name').value=a?.name||'';$('activity-address').value=a?.address||'';$('activity-price').value=a?.price||0;$('activity-notes').value=a?.notes||'';$('activity-priority').value=a?.priority||2;
  $('activity-place').innerHTML='<option value="custom">Freeform activity</option>'+places.map(p=>`<option value="${p.id}">${p.name}</option>`).join('');$('activity-place').value=a?.place||'custom';
  $('activity-day').innerHTML=dayInfo.map((d,i)=>`<option value="${i}">Day ${i+1} · ${d.date}</option>`).join('');$('activity-day').value=day;
  $('activity-dialog').showModal();
}
function changeMode(index,mode){const a=activities()[index],b=activities()[index+1];data.modes[`${a.id}:${b.id}`]=mode;save();render();showToast(`${modes[mode].label} selected for route ${index+1}`);}
function beginPlace(id){placing=id;popup=null;$('map-popup').hidden=true;$('placement-hint').hidden=false;$('map-canvas').classList.add('placing');if(listMode)setView(false);}
function setView(list){
  listMode=list;
  listForm=null;
  if(list){cancelPlacement();popup=null;renderPopup();document.querySelector('.workspace').classList.remove('expanded');}
  $('planner').hidden=list;
  $('list-panel').hidden=!list;
  $('expand').hidden=list;
  $('list-view').setAttribute('aria-pressed',String(list));
  $('map-view').setAttribute('aria-pressed',String(!list));
  if(list)renderOriginalList();else{render();fit();}
}
function renderOriginalList(){
  const total=data.days.flat().reduce((s,a)=>s+Number(a.price),0);
  $('list-panel').innerHTML=`<div class="original-budget"><span class="original-budget-total">${icon('wallet')}${money(total)}</span><span class="original-budget-secondary">Activities <span>${money(total)}</span></span></div><div class="original-days">${data.days.map((items,d)=>`<section class="original-day" data-list-day="${d}" aria-label="${dayInfo[d].full}"><h2 class="original-day-heading">${String(14+d).padStart(2,'0')}.05.2027 ${dayInfo[d].full.split(',')[0]}</h2><div class="original-destination"><span class="original-flag">🇫🇷</span><span>${dayInfo[d].city}</span><span class="original-tools"><button disabled aria-label="Edit destination Paris">${icon('edit')}</button><button disabled aria-label="Delete destination Paris">${icon('trash')}</button></span></div><div class="original-activities">${items.map((a,i)=>`${listForm?.id===a.id?originalInlineForm(a,i):`<article class="original-activity original-priority-${a.priority}"><div class="original-activity-row"><div class="original-activity-name"><span class="original-number">${i+1}</span><span class="original-title">${escapeHTML(a.name)} <button class="original-toggle" data-details="${a.id}" aria-expanded="${expandedDetails.has(a.id)}" aria-controls="details-${a.id}" aria-label="Toggle details for ${escapeHTML(a.name)}">${icon(expandedDetails.has(a.id)?'down':'chevron')}</button></span></div><div class="original-activity-end"><span class="original-price">${money(Number(a.price))}</span><span class="original-tools"><button data-move="${a.id}" aria-label="Move ${escapeHTML(a.name)} to day" title="Move to day">${icon('calendar')}</button><button data-edit="${a.id}" aria-label="Edit ${escapeHTML(a.name)}" title="Edit">${icon('edit')}</button><button data-delete="${a.id}" aria-label="Delete ${escapeHTML(a.name)}" title="Delete">${icon('trash')}</button></span></div></div><div class="original-details" id="details-${a.id}" ${expandedDetails.has(a.id)?'':'hidden'}>${a.address?`<div class="original-address">${icon('pin')}<span>${escapeHTML(a.address)}</span></div>`:''}${a.notes?`<p>${escapeHTML(a.notes)}</p>`:''}</div></article>`}`).join('')}${listForm&&listForm.id===null&&listForm.day===d?originalInlineForm(null,items.length):`<button class="original-add" data-list-add="${d}">${icon('plus')}Add activity</button>`}</div><hr></section>`).join('')}</div>`;
}
function originalInlineForm(a,index){
  return `<form class="original-inline-form" data-inline-form><div class="original-form-header"><span>${index+1}</span><strong>${a?escapeHTML(a.name):'Add new activity'}</strong></div><div class="original-form-grid"><div class="original-form-fields"><div class="original-name-priority"><label>Activity Name<input name="name" value="${escapeHTML(a?.name||'')}" placeholder="e.g. Visit the Louvre" maxlength="100" required></label><div class="original-priority"><span>Priority</span><div>${[1,2,3].map(n=>`<button type="button" class="original-star" data-star="${n}" aria-label="Priority ${n}" aria-pressed="${n<=(a?.priority||2)}">★</button>`).join('')}</div><input name="priority" type="hidden" value="${a?.priority||2}"></div></div><label>Price<div class="original-money"><input name="price" type="number" min="0" step="0.01" value="${a?.price??''}"><select aria-label="Currency"><option>EUR</option></select></div></label><label>Link<input name="link" type="url" value="${escapeHTML(a?.link||'')}" placeholder="https://..."></label><label>Address<input name="address" value="${escapeHTML(a?.address||'')}" placeholder="e.g. Rue de Rivoli, 75001 Paris"></label><div class="original-inline-actions"><button type="button" class="secondary" data-inline-cancel>Cancel</button><button type="submit" class="primary">Save</button></div></div><label class="original-description">Description<textarea name="notes" rows="9">${escapeHTML(a?.notes||'')}</textarea></label></div></form>`;
}
$('list-panel').addEventListener('click',e=>{
  const cancel=e.target.closest('[data-inline-cancel]');
  if(cancel){listForm=null;renderOriginalList();return;}
  const star=e.target.closest('[data-star]');if(!star)return;
  const form=star.closest('form'),rating=Number(star.dataset.star);form.elements.priority.value=rating;
  form.querySelectorAll('[data-star]').forEach(button=>button.setAttribute('aria-pressed',String(Number(button.dataset.star)<=rating)));
});
$('list-panel').addEventListener('submit',e=>{
  if(!e.target.matches('[data-inline-form]'))return;e.preventDefault();
  const form=new FormData(e.target),items=data.days[listForm.day],old=items.find(a=>a.id===listForm.id),name=form.get('name').trim();
  if(!name){e.target.elements.name.setCustomValidity('Enter an activity name');e.target.elements.name.reportValidity();return;}
  const a={...old,id:old?.id||crypto.randomUUID(),name,price:Number(form.get('price')),priority:Number(form.get('priority')),link:form.get('link'),address:form.get('address'),notes:form.get('notes')};
  if(old)items[items.indexOf(old)]=a;else items.push({...a,place:'custom',lat:null,lon:null});
  listForm=null;save();render();
});
$('list-panel').addEventListener('input',e=>{if(e.target.name==='name')e.target.setCustomValidity('');});
function openMove(id){
  moving=id;const a=activities().find(a=>a.id===id);
  $('move-name').textContent=a.name;
  $('move-days').innerHTML=dayInfo.map((d,i)=>`<button class="move-day" data-move-target="${i}" ${i===day?'disabled':''}><span><strong>Day ${i+1}</strong><small>${d.full}</small></span><span>${i===day?'Current day':'Move here'}</span></button>`).join('');
  $('move-dialog').showModal();
}
$('close-move').onclick=()=>$('move-dialog').close();
$('move-days').onclick=e=>{const el=e.target.closest('[data-move-target]');if(!el)return;const index=activities().findIndex(a=>a.id===moving),target=Number(el.dataset.moveTarget);data.days[target].push(activities().splice(index,1)[0]);save();$('move-dialog').close();render();showToast('Activity moved');};
document.querySelectorAll('[data-scope]').forEach(b=>b.onclick=()=>setScope(b.dataset.scope));
$('map-city').onchange=()=>{mapCity=$('map-city').value;setScope('city');};
$('map-day').onchange=()=>setDay($('map-day').value);
$('sidebar-day').onchange=()=>setDay($('sidebar-day').value);
$('previous-day').onclick=()=>{const days=sidebarDays();setDay(days[days.indexOf(day)-1]);};
$('next-day').onclick=()=>{const days=sidebarDays();setDay(days[days.indexOf(day)+1]);};
$('list-view').onclick=()=>setView(true);$('map-view').onclick=()=>setView(false);$('add').onclick=()=>openForm();
$('fit').onclick=fit;$('zoom-in').onclick=()=>zoom(.75);$('zoom-out').onclick=()=>zoom(1.33);
$('expand').onclick=()=>{const expanded=document.querySelector('.workspace').classList.toggle('expanded');$('expand').setAttribute('aria-label',expanded?'Exit expanded planner':'Expand planner');fit();};
$('theme').onclick=()=>{const dark=document.documentElement.classList.toggle('dark');$('theme').innerHTML=icon(dark?'sun':'moon');$('theme').setAttribute('aria-label',dark?'Toggle light theme':'Toggle dark theme');};
$('about').onclick=()=>$('about-dialog').showModal();$('close-about').onclick=$('start').onclick=()=>$('about-dialog').close();
$('reset').onclick=()=>{data=seed();mapScope='all';mapCity='Paris';save();setDay(0);fit();$('about-dialog').close();showToast('Sample trip restored');};
$('close-form').onclick=$('cancel-form').onclick=()=>$('activity-dialog').close();
$('activity-place').onchange=()=>{const p=places.find(p=>p.id===$('activity-place').value);if(p){$('activity-address').value=p.address;if(!$('activity-name').value||places.some(p=>p.name===$('activity-name').value))$('activity-name').value=p.name;}};
$('activity-form').onsubmit=e=>{e.preventDefault();const form=new FormData(e.target),targetDay=Number(form.get('day')),old=activities().find(a=>a.id===editing),place=form.get('place'),p=places.find(p=>p.id===place);const name=form.get('name').trim();if(!name){$('activity-name').setCustomValidity('Enter an activity name');$('activity-name').reportValidity();return;}
  const a={id:old?.id||crypto.randomUUID(),name,address:form.get('address').trim(),price:Number(form.get('price')),priority:Number(form.get('priority')),notes:form.get('notes').trim(),place,lat:p?.lat??(place===old?.place?old?.lat:null),lon:p?.lon??(place===old?.place?old?.lon:null)};
  if(old){const i=activities().indexOf(old);activities().splice(i,1);if(targetDay===day)activities().splice(i,0,a);else data.days[targetDay].push(a);}else data.days[targetDay].push(a);
  save();$('activity-dialog').close();day=targetDay;selected=a.id;popup={type:'activity',id:a.id};render();fit();showToast(old?'Activity updated':'Activity added');
};
$('activity-name').oninput=()=>$('activity-name').setCustomValidity('');
document.addEventListener('click',e=>{
  const el=e.target.closest('[data-select],[data-edit],[data-mode],[data-close-popup],[data-marker],[data-route],[data-place],[data-up],[data-delete],[data-details],[data-list-add],[data-move]');if(!el)return;
  const listDay=el.closest('[data-list-day]');if(listDay)day=Number(listDay.dataset.listDay);
  if(el.dataset.details){const id=el.dataset.details;expandedDetails.has(id)?expandedDetails.delete(id):expandedDetails.add(id);renderOriginalList();return;}
  if(el.dataset.listAdd!=null){day=Number(el.dataset.listAdd);openForm();return;}
  if(el.dataset.move){openMove(el.dataset.move);return;}
  if(el.dataset.select)selectActivity(el.dataset.select);
  if(el.dataset.edit)openForm(el.dataset.edit);
  if(el.dataset.mode)changeMode(Number(el.dataset.leg),el.dataset.mode);
  if(el.hasAttribute('data-close-popup')){popup=null;renderPopup();}
  if(el.dataset.marker){if(el.dataset.kind==='activity')selectActivity(el.dataset.marker);else{popup={type:el.dataset.kind,id:el.dataset.marker};selected=null;renderPopup();renderMap();}}
  if(el.dataset.route!=null){popup={type:'route',index:Number(el.dataset.route)};renderPopup();}
  if(el.dataset.place)beginPlace(el.dataset.place);
  if(el.dataset.up){const i=activities().findIndex(a=>a.id===el.dataset.up);if(i>0){[activities()[i-1],activities()[i]]=[activities()[i],activities()[i-1]];save();render();showToast('Activity moved earlier · route updated');}}
  if(el.dataset.delete){const i=activities().findIndex(a=>a.id===el.dataset.delete);activities().splice(i,1);selected=null;popup=null;save();render();fit();showToast('Activity removed from the sample trip');}
});
$('map').addEventListener('keydown',e=>{if((e.key==='Enter'||e.key===' ')&&e.target.matches('[role="button"]')){e.preventDefault();e.target.dispatchEvent(new MouseEvent('click',{bubbles:true}));}});
function cancelPlacement(){placing=null;$('placement-hint').hidden=true;$('map-canvas').classList.remove('placing');}
$('cancel-place').onclick=cancelPlacement;
document.addEventListener('keydown',e=>{if(e.key==='Escape'){if(placing)cancelPlacement();else if(popup){popup=null;renderPopup();}else if(document.querySelector('.workspace.expanded')){$('expand').click();}}});
let drag=null;
$('map-canvas').addEventListener('pointerdown',e=>{if(e.target.closest('[role="button"],[data-route]')||e.button!==0)return;drag={x:e.clientX,y:e.clientY,vx:view.x,vy:view.y,moved:false};e.currentTarget.setPointerCapture(e.pointerId);});
$('map-canvas').addEventListener('pointermove',e=>{if(!drag||placing)return;const rect=e.currentTarget.getBoundingClientRect(),dx=e.clientX-drag.x,dy=e.clientY-drag.y;drag.moved=Math.abs(dx)+Math.abs(dy)>4;view.x=drag.vx-dx*view.w/rect.width;view.y=drag.vy-dy*view.h/rect.height;renderMap();});
$('map-canvas').addEventListener('pointerup',e=>{if(placing&&drag&&!drag.moved){const rect=e.currentTarget.getBoundingClientRect(),p=fromPoint(view.x+(e.clientX-rect.left)/rect.width*view.w,view.y+(e.clientY-rect.top)/rect.height*view.h),a=activities().find(a=>a.id===placing);Object.assign(a,p,{place:'custom'});selected=a.id;popup={type:'activity',id:a.id};cancelPlacement();save();render();showToast('Activity location updated');}drag=null;});
$('map-canvas').addEventListener('pointercancel',()=>drag=null);
$('map-canvas').addEventListener('wheel',e=>{if(e.ctrlKey||e.metaKey){e.preventDefault();zoom(e.deltaY>0?1.1:.9);}},{passive:false});
const tileMarkup=[];for(let x=8295;x<8302;x++)for(let y=5634;y<5640;y++)tileMarkup.push(`<image href="assets/${x}-${y}.png" x="${(x-8295)*256}" y="${(y-5634)*256}" width="256" height="256"/>`);$('tiles').innerHTML=tileMarkup.join('');
new ResizeObserver(()=>fit()).observe($('map-canvas'));
render();setView(false);
