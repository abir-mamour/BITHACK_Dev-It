'use strict';
// Local UI prototype only. Replace storage with authenticated API calls before deployment.
const KEY = 'ms.events.demo.v1';
const $ = id => document.getElementById(id);
const page = document.body.dataset.page;
const fields = ['eventType','eventTitle','organizer','entity','startDate','endDate','location','objectives','budget'];
const labels = {draft:'Brouillon',n2_pending:'En attente de validation N2',n3_pending:'En attente de validation N3',n2_rejected:'Refus N2',n3_rejected:'Refus N3',n3_approved:'Validé par N3'};
function read() { try { const data = JSON.parse(localStorage.getItem(KEY)); return Array.isArray(data) ? data : []; } catch { return []; } }
function save(items) { localStorage.setItem(KEY, JSON.stringify(items)); }
function selected() { return read().find(e => e.id === new URLSearchParams(location.search).get('id')); }
function go(file, id) { location.href = file + (id ? '?id=' + encodeURIComponent(id) : ''); }
function text(id, value) { if ($(id)) $(id).textContent = value ?? '—'; }
function message(value) { const el = $('pageMessage') || $('draftStatus'); if (el) el.textContent = value; }
function date(v) { return v ? v.split('-').reverse().join('/') : '—'; }
function money(v) { return v !== '' && v != null && Number.isFinite(Number(v)) ? new Intl.NumberFormat('fr-DZ').format(Number(v)) + ' DA' : '—'; }
function dates(e) { return e.startDate === e.endDate ? date(e.startDate) : `${date(e.startDate)} → ${date(e.endDate)}`; }
function update(e, changes) { const items = read(); const i = items.findIndex(x => x.id === e.id); if (i < 0) throw Error('Dossier introuvable.'); items[i] = {...items[i], ...changes, updatedAt:new Date().toISOString()}; save(items); }
function addHistory(e, status, comment='') { return [...(e.history || []), {status, comment, at:new Date().toISOString()}]; }
function link(file, id, label) { const a=document.createElement('a'); a.href=file+'?id='+encodeURIComponent(id); a.textContent=label; a.className='propose-btn'; return a; }
function renderList() {
 const items=read(); text('totalCount',items.length); text('approvedCount',items.filter(e=>e.status==='n3_approved').length); text('pendingCount',items.filter(e=>['n2_pending','n3_pending'].includes(e.status)).length);
 const list=$('eventList'); if(!items.length) list.textContent='Aucun événement. Créez votre première proposition.';
 for(const e of items) { const card=document.createElement('article'); card.className='event-card'; const info=document.createElement('div'); const h=document.createElement('h3'); h.className='event-title'; h.textContent=e.eventTitle||'Brouillon sans titre'; const p=document.createElement('p'); p.className='status'; p.textContent=labels[e.status]||'Inconnu'; const detail=document.createElement('p'); detail.className='event-info'; detail.textContent=dates(e)+' · '+(e.location||'Lieu non renseigné'); info.append(h,p,detail); card.append(info,link(e.status==='draft'?'create-event.html':'validation.html',e.id,'Ouvrir')); list.append(card); }
}
function validate(field) {
 let error=''; if(!field.value.trim()) error='Ce champ est obligatoire.'; else if(!field.checkValidity()) error='Valeur invalide.';
 if(field.id==='endDate' && $('startDate').value && field.value < $('startDate').value) error='La date de fin doit être égale ou postérieure à la date de début.';
 if(field.id==='budget' && (!Number.isFinite(Number(field.value)) || Number(field.value)<0)) error='Le budget doit être positif ou nul.';
 field.classList.toggle('invalid',!!error); field.classList.toggle('valid',!error); field.setAttribute('aria-invalid',String(!!error)); const msg=$(field.id+'Message'); if(msg){msg.textContent=error||'✓ Valide';msg.className='validation-message '+(error?'error':'success');} return !error;
}
function initForm() {
 const e=selected(); const form=$('eventForm'); const editable=['draft','n2_rejected','n3_rejected'];
 if(new URLSearchParams(location.search).has('id') && (!e || !editable.includes(e.status))) { form.querySelectorAll('input,select,textarea,button').forEach(x=>x.disabled=true); message('Ce dossier ne peut pas être modifié.'); return; }
 if(e) fields.forEach(id=>{$(id).value=e[id]??'';});
 fields.forEach(id=>$(id).addEventListener('input',()=>{validate($(id));if(id==='startDate'&&$('endDate').value)validate($('endDate'));}));
 function persist(status) { const current=e?read().find(x=>x.id===e.id):null; if(e&&(!current||!editable.includes(current.status))) throw Error('Ce dossier ne peut plus être modifié.'); const data=Object.fromEntries(fields.map(id=>[id,$(id).value.trim()])); const id=e?.id||crypto.randomUUID(); const changes={...data,status,history:addHistory(current||{},status)}; if(current) update(current,changes); else save([...read(),{id,...changes,updatedAt:new Date().toISOString()}]); go(status==='draft'?'create-event.html':'validation.html',id); }
 document.querySelector('[data-action="saveDraft"]').addEventListener('click',()=>{try{persist('draft');}catch(err){message(err.message);}});
 form.addEventListener('submit',ev=>{ev.preventDefault();const valid=fields.map(id=>validate($(id))).every(Boolean);if(!valid){form.querySelector('.invalid')?.focus();return;}try{persist('n2_pending');}catch(err){message(err.message);}});
}
function renderDossier(e) {
 const values={n2Type:e.eventType,n2Title:e.eventTitle,n2Organizer:e.organizer,n2Entity:e.entity,n2Dates:dates(e),n2Location:e.location,n2Budget:money(e.budget),n2Objectives:e.objectives,n3Title:e.eventTitle,n3Organizer:e.organizer,n3Date:dates(e),n3Budget:money(e.budget),n3N2Opinion:e.n2Comment!==undefined?'Favorable':'—',n3N2Comment:e.n2Comment||'Aucun commentaire',validationEventTitle:e.eventTitle,validationEventDate:dates(e),validationEventBudget:money(e.budget)}; Object.entries(values).forEach(([k,v])=>text(k,v));
}
function initWorkflow() {
 const e=selected(); const buttons=document.querySelectorAll('[data-action]');
 if(!e){message('Aucun dossier sélectionné. Retournez au tableau de bord.');buttons.forEach(b=>{if(!['showDashboard','showValidationPage'].includes(b.dataset.action))b.disabled=true;});return;}
 renderDossier(e); text('n2Status',labels[e.status]); text('n3N2Status',['n3_pending','n3_approved','n3_rejected'].includes(e.status)?'Avis N2 : favorable':'Avis N2 non favorable');
 if(page==='validation') {
  text('organizerWorkflowStatus',labels[e.status]); const passed=['n3_pending','n3_approved','n3_rejected'].includes(e.status); $('n2Step').className='step '+(passed?'completed':e.status==='n2_pending'?'current':''); $('n3Step').className='step '+(e.status==='n3_approved'?'completed':e.status==='n3_pending'?'current':''); text('n2StepStatus',passed?'Avis favorable':e.status==='n2_rejected'?'Refusé':e.status==='draft'?'Non soumis':'En attente'); text('n3StepStatus',e.status==='n3_approved'?'Validé (publication non connectée)':e.status==='n3_rejected'?'Refusé':e.status==='n3_pending'?'En attente':'Non commencé');
  const history=document.createElement('ul'); for(const h of e.history||[]){const li=document.createElement('li');li.textContent=new Date(h.at).toLocaleString('fr-DZ')+' — '+labels[h.status]+(h.comment?' : '+h.comment:'');history.append(li);} $('pageMessage').replaceChildren(history);
  if(e.status==='n3_approved'){const p=document.createElement('p');p.textContent='Budget alloué : '+money(e.allocatedBudget)+' — Code : '+e.budgetCode;$('pageMessage').append(p);}
  buttons.forEach(b=>{const a=b.dataset.action;if(a==='showEventPage')b.disabled=!['draft','n2_rejected','n3_rejected'].includes(e.status);if(a==='showN2Page')b.disabled=e.status!=='n2_pending';if(a==='showN3Page')b.disabled=e.status!=='n3_pending';});return;
 }
 const expected=page==='dean'?'n2_pending':'n3_pending';
 if(e.status!==expected){message('Ce dossier ne peut pas être traité à cette étape.');buttons.forEach(b=>{if(/^(approve|reject)/.test(b.dataset.action))b.disabled=true;});}
 buttons.forEach(b=>{if(!/^(approve|reject)/.test(b.dataset.action))return;b.addEventListener('click',()=>{try{
  const current=selected();if(!current||current.status!==expected)throw Error('Le statut du dossier a changé.'); const approve=b.dataset.action.startsWith('approve'); const comment=$(page==='dean'?'n2Reason':'n3Comment').value.trim();if(!approve&&!comment)throw Error('Veuillez indiquer le motif du refus.');
  let status,changes;if(page==='dean'){status=approve?'n3_pending':'n2_rejected';changes={n2Comment:comment};}else{status=approve?'n3_approved':'n3_rejected';changes={n3Comment:comment};if(approve){const budget=$('allocatedBudget').value;const code=$('budgetCode').value.trim();if(budget===''||!Number.isFinite(Number(budget))||Number(budget)<0||!$('allocatedBudget').checkValidity()||!code)throw Error('Veuillez saisir un budget valide et un code budgétaire.');Object.assign(changes,{allocatedBudget:budget,budgetCode:code});}}
  update(current,{...changes,status,history:addHistory(current,status,comment)});go('validation.html',current.id);
 }catch(err){message(err.message);}});});
}
const routes={showDashboard:'organizer.html',showEventPage:'create-event.html',showValidationPage:'validation.html',showN2Page:'dean.html',showN3Page:'rector.html'};
document.querySelectorAll('[data-action]').forEach(el=>{const action=el.dataset.action;if(routes[action])el.addEventListener('click',()=>go(routes[action],action==='showDashboard'?null:selected()?.id));});
if(page==='organizer')renderList();else if(page==='create-event')initForm();else initWorkflow();
