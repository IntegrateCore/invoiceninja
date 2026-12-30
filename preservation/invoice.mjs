import {execFileSync} from 'node:child_process';
import {chromium,request,expect} from '@playwright/test';
import fs from 'node:fs';
import assert from 'node:assert/strict';
const base=process.env.QA_URL;assert.equal(base,'http://127.0.0.1:8082');
const {client_id:id,token}=JSON.parse(fs.readFileSync(process.env.QA_SESSION_FILE));
const api=await request.newContext({baseURL:base,extraHTTPHeaders:{'X-API-TOKEN':token,Accept:'application/json'}});
const terms='<div class="brand"><p>Legacy consulting clause</p><table><tbody><tr><td>Template reference</td></tr></tbody></table></div>';
const notes='<p><strong>Historical note</strong></p>';
const response=await api.get('/api/v1/invoices/'+process.env.HISTORICAL_ID);
assert.equal(response.status(),200);
const inv=(await response.json()).data;
assert.equal(inv.terms,terms);
const browser=await chromium.launch({executablePath:process.env.PLAYWRIGHT_EXECUTABLE_PATH});
try{
 const page=await browser.newPage({baseURL:base});page.setDefaultTimeout(18000);
 page.on('pageerror', e=>console.log('browser error',e.message.slice(0,140),e.stack?.split('\n').slice(1,3)));
page.on('response',r=>{if(r.status()>=400) console.log('http',r.status(),new URL(r.url()).pathname.slice(0,60))});
async function visit(path){
 await page.goto('/clients');
 await page.getByRole('columnheader',{name:'Time left (hours)',exact:true}).waitFor();
 await page.evaluate(path=>{
 const idx=history.state?.idx??0;
 history.pushState({idx:idx+1,key:Math.random().toString(36)},'',path);
 dispatchEvent(new PopStateEvent('popstate',{state:history.state}));
 },path);
}
await page.addInitScript(({base,token})=>{if(location.origin===base)localStorage.setItem('X-NINJA-TOKEN',token)},{base,token});
 await visit('/invoices/'+inv.id+'/edit');
 await page.getByText('Public Notes',{exact:true}).first().click();
 const visual=page.locator('.ProseMirror:visible').filter({hasText:'Historical note'}).first();
 await visual.click();await page.keyboard.press('End');await page.keyboard.type(' revised');
 await page.getByText('Terms',{exact:true}).first().click();
 const source=page.getByText(/^Source Code$/i).first();
 await source.click();
 const area=page.locator('textarea:visible').last();
 await expect(area).toHaveValue(terms);
 const next=terms.replace('Legacy','Revised');
 await area.fill(next);await page.getByRole('button',{name:'Apply',exact:true}).last().click();
 const path='/api/v1/invoices/'+inv.id;
 const saved=page.waitForResponse(r=>r.request().method()==='PUT'&&new URL(r.url()).pathname===path);
 await page.getByRole('button',{name:/^Save( Invoice)?$/}).first().click();assert.ok((await saved).ok());
 const updated=(await (await api.get(path)).json()).data;
 assert.equal(updated.terms,next);assert.ok(updated.public_notes.includes('Historical note revised'));assert.ok(updated.public_notes.includes('<strong>'));assert.equal(updated.footer,inv.footer);
 await visit('/invoices/'+inv.id+'/edit');await page.getByText('Terms',{exact:true}).first().click();
 await source.click();await expect(area).toHaveValue(next);
 console.log('PASS invoice visual and source edits with saved layout, footer, reopen');
 const pdf=await api.get('/api/v1/invoice/'+updated.invitations[0].key+'/download');
 assert.equal(pdf.status(),200);
 const bytes=await pdf.body();assert.equal(bytes.subarray(0,4).toString(),'%PDF');
 const text=execFileSync('pdftotext',['-','-'],{input:bytes}).toString().replace(/\s+/g,' ');
 for(const phrase of ['Revised consulting clause','Template reference','Historical note revised'])assert.ok(text.includes(phrase),phrase);
 console.log('PASS downloaded invoice PDF has edited terms, table and notes');
 }catch(err){console.log('fixture',new URL(page.url()).pathname,(await page.locator('body').innerText()).slice(-640));throw err}finally{await browser.close();await api.dispose()}
