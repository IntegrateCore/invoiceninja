import {chromium} from '@playwright/test';
import assert from 'node:assert/strict';
import fs from 'node:fs';
const base=process.env.QA_URL;
assert.equal(base,'http://127.0.0.1:8082');
const {client_id:id,token}=JSON.parse(fs.readFileSync(process.env.QA_SESSION_FILE));
const browser=await chromium.launch({executablePath:process.env.PLAYWRIGHT_EXECUTABLE_PATH});
const page=await browser.newPage({baseURL:base});page.setDefaultTimeout(15000);
await page.addInitScript(({base,token})=>{if(location.origin===base)localStorage.setItem('X-NINJA-TOKEN',token)},{base,token});
try{
await page.goto('/settings/company_details/defaults');
const source=page.getByText(/^Source Code$/i).first();
await source.click();
const textarea=page.locator('textarea:visible').last();
const original=await textarea.inputValue();
assert.ok(original.includes('brand'));
const next=original.replace('Hello','Dear');
assert.notEqual(original,next);
const apply=page.getByRole('button',{name:'Apply',exact:true}).last();
await textarea.fill(next+'<iframe src="about:blank"></iframe>');await apply.click();
await page.getByText(/Nothing applied/).waitFor();
await textarea.fill(next);await apply.click();
const save=page.waitForResponse(r=>r.request().method()==='PUT'&&r.url().includes('/api/v1/companies/'));
await page.getByRole('button',{name:'Save',exact:true}).first().click();
const response=await save;assert.equal(response.status(),200);
assert.equal((await response.json()).data.settings.invoice_terms,next);
await page.reload();await source.click();assert.equal(await textarea.inputValue(),next);
console.log('PASS company invoice terms: custom source, unsafe rejection, edit, Save, API response and reload');
 }catch(err){console.log('fixture',new URL(page.url()).pathname,(await page.locator('body').innerText()).slice(-640));throw err}finally{await browser.close()}
