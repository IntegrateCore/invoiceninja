<?php

namespace Tests\Unit\Company;

use App\Jobs\Company\CompanyImport;
use App\Models\Company;
use App\Models\Document;
use App\Models\User;
use Illuminate\Support\Facades\Http;
use Illuminate\Support\Facades\Storage;
use Tests\TestCase;

class ImportBoundaryTest extends TestCase
{
    public function testOnlyOwnedArchiveDocumentsAreImported(): void
    {
        Http::preventStrayRequests();
        $files = Storage::fake('extract');
        $disk = Storage::fake(config('filesystems.default'));
        $company = new Company();
        $company->id = 17;
        $company->company_key = 'target';
        $job = new CompanyImport($company, new User(), 'generated.zip', []);
        $zip = new \ZipArchive();
        self::assertTrue($zip->open($files->path('generated.zip'), \ZipArchive::CREATE));
        $documents = [];
        foreach (['source/documents/ok.pdf', 'other/documents/no.pdf', 'source2/documents/no.pdf', 'source/documents/missing.pdf', 'source/backups/bad.pdf', 'Mapped client/report.pdf', 'Mapped client/unlabelled.pdf'] as $url) {
            $documents[] = ['url' => $url, 'disk' => str_starts_with($url, 'Mapped') ? 'integratecore' : 'local', 'name' => 'sample.pdf', 'documentable_id' => 1, 'documentable_type' => Company::class,
                'user_id' => null, 'assigned_user_id' => null, 'vendor_id' => null, 'project_id' => null, 'type' => 'pdf',
                'hash' => 'example', 'size' => 7, 'width' => 0, 'height' => 0, 'is_default' => false, 'preview' => '',
                'custom_value1' => '', 'custom_value2' => '', 'custom_value3' => '', 'custom_value4' => '', 'deleted_at' => null];
            if (!str_ends_with($url, 'unlabelled.pdf')) {
                $documents[array_key_last($documents)]['is_public'] = $url === 'source/documents/ok.pdf';
            }
            if (!str_ends_with($url, 'missing.pdf')) {
                $zip->addFromString('documents/'.$url, 'fixture');
            }
        }
        $disk->put('other/documents/no.pdf', 'unchanged');
        $zip->addFromString('backup.json', json_encode(compact('documents'), JSON_THROW_ON_ERROR));
        self::assertTrue($zip->close());
        $disk->put('generated.zip', $files->get('generated.zip'));
        $file = (new \ReflectionMethod($job, 'unzipFile'))->invoke($job);
        foreach (['file_path' => $file, 'root_file_path' => dirname($file).'/', 'old_company_key' => 'source'] as $property => $value) {
            (new \ReflectionProperty($job, $property))->setValue($job, $value);
        }
        // Capture the persistence boundary without needing a database.
        $saved = [];
        Document::saving(function (Document $document) use (&$saved) {
            $saved[] = [$document->company_id, $document->url, $document->is_public];
            return false;
        });
        (new \ReflectionMethod($job, 'import_documents'))->invoke($job);
        self::assertSame('fixture', $disk->get('target/documents/ok.pdf'));
        self::assertSame('unchanged', $disk->get('other/documents/no.pdf'));
        $disk->assertMissing('source2/documents/no.pdf');
        self::assertCount(3, $saved);
        self::assertSame([17, 'target/documents/ok.pdf', true], $saved[0]);
        self::assertMatchesRegularExpression('~^target/documents/[a-f0-9]{40}[.]pdf$~', $saved[1][1]);
        self::assertSame('fixture', $disk->get($saved[1][1]));
        self::assertFalse($saved[1][2]);
        self::assertFalse($saved[2][2]);
        self::assertNotSame($saved[1][1], $saved[2][1]);
    }

    public function testTermsAreSafeAfterSubstitutionAndForLegacyData(): void
    {
        $this->withoutVite();
        config(['ninja.disable_purify_html' => true]);
        $entity = new class {
            public $number = '123';
            public $terms = '<strong onclick="fixture()">Payment</strong>';
            public function parseHtmlVariables($field, $variables)
            {
                return '<strong>Payment</strong><a href="javascript:fixture()">details</a>';
            }
        };
        foreach ([[], ['name' => 'customer']] as $variables) {
            $html = view('portal.ninja2020.invoices.includes.terms', [
                'entities' => [$entity], 'entity_type' => 'Invoice', 'variables' => $variables,
            ])->render();
            self::assertStringContainsString('<strong>Payment</strong>', $html);
            self::assertStringNotContainsString('fixture()', $html);
        }
    }
}
