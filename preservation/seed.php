<?php
require '/var/www/html/vendor/autoload.php';
$app=require '/var/www/html/bootstrap/app.php';
$app->make(Illuminate\Contracts\Console\Kernel::class)->bootstrap();
if(config('app.url')!=='http://127.0.0.1:8082'|| config('integratecore.url')!=='http://file-library'||App\Models\Client::withTrashed()->exists()|| App\Models\User::sole()->email!=='fixture@example.test') throw new RuntimeException('Not an empty isolated fixture');
$co=App\Models\Company::sole();
$settings=$co->settings; $settings->name="Fixture Company"; $settings->invoice_terms='<div class="brand"><p>Hello $client.name</p><table><tbody><tr><td>$invoice.balance</td></tr></tbody></table></div>'; $co->settings=$settings; $co->save();
$files=app(App\Services\IntegrateCore\ClientFiles::class);
$lib=app(App\Services\IntegrateCore\FileLibrary::class);
foreach([6,7] as $id){
 $c=App\Factory\ClientFactory::create($co->id,1);
 $c->id=$id;
 $c->number="TEST-$id";
 $c->name="Fixture $id";
 $c->consulting_hours_balance=4;
 $c->consulting_hours_funded=true;
 $s=$c->settings;$s->currency_id='1';$c->settings=$s;
 $c->saveQuietly();
 $lib->request('POST',"resources/Folder$id/",['body'=>'']);
 $files->assign($c,"Folder$id");
}
$lib->request('POST','resources/Folder7/Project%20Docs/',['body'=>'']);
$lib->upload('Folder7/Project Docs/contract.txt','fixture agreement');
$files->sync($c,true);
App\Models\Document::where('url','Folder7/Project Docs/contract.txt')->update(['is_public'=>true]);
$open=$co->task_statuses()->where('name','In progress')->firstOrFail();
$done=$co->task_statuses()->where('name','Completed')->firstOrFail();
$t=App\Factory\TaskFactory::create($co->id,1);
$t->number='QA-101';
$t->client_id=$c->id;
$t->status_id=$open->id;
$t->description='Preservation';
$t->time_log='[]';
$t->save();
echo "rounding ".$co->settings->task_round_to_nearest." up=".(int)$co->settings->task_round_up."\n"; echo json_encode(['open'=>$open->hashed_id,'done'=>$done->hashed_id,'task'=>$t->hashed_id,'slot'=>$co->consulting_hours_custom_field]);
