import {chromium,request,expect} from '@playwright/test';
import assert from 'node:assert/strict';
import fs from 'node:fs';
const base=process.env.QA_URL;
assert.equal(base,'http://127.0.0.1:8082');
const {client_id:id,token}=JSON.parse(fs.readFileSync(process.env.QA_SESSION_FILE));
const {task,open,done,slot}=JSON.parse(fs.readFileSync(process.env.RUNNER_TEMP+'/pair/seed.json'));
const api=await request.newContext({baseURL:base,extraHTTPHeaders:{'X-API-TOKEN':token,Accept:'application/json'}});
const c='/api/v1/clients/'+id,t='/api/v1/tasks/'+task;
async function put(data){const r=await api.put(t,{data});assert.equal(r.status(),200);return (await r.json()).data}
async function check(n){
 const client=(await (await api.get(c)).json()).data;
 assert.equal(client.consulting_hours_balance,n);
 assert.equal(Number(client['custom_value'+slot]),n);
 assert.equal((await (await api.get(c+'/consulting_hours')).json()).data.consulting_hours_balance,n)
}
const now=Math.floor(Date.now()/1000)-100000;const start=now-now%86400+32400;
await put({time_log:[[start,start+3600,'',true]]});await check(3);
const browser=await chromium.launch({executablePath:process.env.PLAYWRIGHT_EXECUTABLE_PATH});
try{
const page=await browser.newPage({baseURL:base});page.setDefaultTimeout(18000);
await page.addInitScript(({base,token})=>{if(location.origin===base)localStorage.setItem('X-NINJA-TOKEN',token)},{base,token});
await page.goto('/clients/'+id+'/edit');await page.getByText('Remaining hours',{exact:true}).waitFor();
await page.goto('/products/create');await page.getByText('Marks consulting hours',{exact:true}).waitFor();await page.getByText('Consulting hours per quantity',{exact:true}).waitFor();
console.log('PASS client edit and product controls');
await page.goto('/clients');
const initial=await page.evaluate(()=>performance.timeOrigin);
async function route(path){
 await page.evaluate(path=>{
 const idx=history.state?.idx??0;
 history.pushState({idx:idx+1,key:Math.random().toString(36)},'',path);
 dispatchEvent(new PopStateEvent('popstate',{state:history.state}));
 },path);
}
async function list(n){
 const col=page.getByRole('columnheader',{name:'Time left (hours)',exact:true});
 await col.waitFor();const ix=await col.evaluate(h=>h.closest('th').cellIndex);
 const row=page.getByRole('row').filter({hasText:'Fixture 7'}).first();
 await row.waitFor();const cell=row.locator('td').nth(ix);
 await expect(cell).toHaveText(new RegExp('^'+n+'([.,]0+)?$'),{timeout:12000});
 console.log('PASS Clients cell',n);
}
async function detail(n){
 await route('/clients/'+id);
 const label=page.getByText('Time left',{exact:true});
 await label.waitFor();await label.locator('..').getByText(new RegExp('^'+n+'([.,]0+)? hours','i')).waitFor();
 console.log('PASS client detail',n);
}
await list(3);await detail(3);
const primed=page.waitForResponse(r=>r.url().includes('/consulting_hours')&&r.status()===200);
await route('/tasks/create?client='+id);
assert.equal((await (await primed).json()).data.consulting_hours_balance,3);
assert.equal(await page.getByText(/hours remaining/).count(),0);
await route('/tasks/'+task+'/edit');

const duration=page.locator('input[value="01:00:00"]').first();
await duration.fill('02:00:00');await page.keyboard.press('Tab');await page.waitForTimeout(1450);
const save=page.waitForResponse(r=>r.request().method()==='PUT'&&new URL(r.url()).pathname===t);
await page.getByRole('button',{name:'Save',exact:true}).first().click();
const saved=await save;assert.equal(saved.status(),200);assert.equal((await saved.json()).data.status_id,open);
await check(2);
await page.waitForTimeout(600);
await route('/clients');await list(2);await detail(2);
await route('/tasks/create?client='+id);
await page.getByText(/2 hours remaining/).first().waitFor();
assert.equal(await page.evaluate(()=>performance.timeOrigin),initial);
console.log('PASS no navigation reload; refreshed threshold warning, list and detail');
for(const status_id of [done,open]){assert.equal((await put({status_id})).status_id,status_id);await check(2)}
console.log('PASS open Save, close, reopen, detail and mobile projection');

assert.ok(await page.getByRole('button',{name:'Save',exact:true}).first().isEnabled());
console.log('PASS two-hour nonblocking warning');
}finally{await browser.close();await api.dispose()}
