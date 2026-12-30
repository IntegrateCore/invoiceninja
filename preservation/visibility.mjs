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
await page.goto('/clients/'+id+'/documents_overview');
const row=page.getByRole('row').filter({hasText:'private.txt'});
await row.waitFor();
for(const label of ['Private','Shared']){
 const response=page.waitForResponse(r=>r.request().method()==='PUT'&&r.url().includes('/api/v1/documents/'));
 await row.getByRole('button',{name:label,exact:true}).click();assert.equal((await response).status(),200);
}
await row.getByRole('button',{name:'Private',exact:true}).waitFor();
console.log('PASS visibility controls and refresh');
}finally{await browser.close()}
