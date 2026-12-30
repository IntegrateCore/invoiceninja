import {chromium,request} from '@playwright/test';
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
await page.goto('/tasks/'+task+'/edit');
const duration=page.locator('input[value="01:00:00"]').first();
await duration.fill('02:00:00');await page.keyboard.press('Tab');await page.waitForTimeout(1450);
const save=page.waitForResponse(r=>r.request().method()==='PUT'&&new URL(r.url()).pathname===t);
await page.getByRole('button',{name:'Save',exact:true}).first().click();
assert.equal((await save).status(),200);
await check(2);
for(const status_id of [done,open]){assert.equal((await put({status_id})).status_id,status_id);await check(2)}
console.log('PASS open Save, close, reopen, detail and mobile projection');
await page.goto('/tasks/create?client='+id);
await page.getByText(/2 hours remaining/).first().waitFor();
assert.ok(await page.getByRole('button',{name:'Save',exact:true}).first().isEnabled());
console.log('PASS two-hour nonblocking warning');
}finally{await browser.close();await api.dispose()}
