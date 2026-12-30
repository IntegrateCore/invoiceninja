<?php

namespace Tests\Unit;

use App\Services\EDocument\Standards\Verifactu\Models\Invoice;
use App\Services\EDocument\Standards\Verifactu\Signing\SigningService;
use DOMDocument;
use PHPUnit\Framework\TestCase;
use RobRichards\XMLSecLibs\XMLSecurityKey;

final class VerifactuXmlTest extends TestCase
{
    public function test_both_invoice_signers_and_authenticated_round_trip(): void
    {
        $private = tempnam(sys_get_temp_dir(), 'xml-key-');
        $public = tempnam(sys_get_temp_dir(), 'xml-cert-');

        try {
            $key = openssl_pkey_new(['private_key_bits' => 2048, 'private_key_type' => OPENSSL_KEYTYPE_RSA]);
            $csr = openssl_csr_new(['commonName' => 'test.invalid'], $key);
            $cert = openssl_csr_sign($csr, null, $key, 1);
            self::assertTrue(openssl_pkey_export_to_file($key, $private));
            self::assertTrue(openssl_x509_export_to_file($cert, $public));

            $xml = '<Invoice><Amount>10.50</Amount></Invoice>';
            $invoice = (new Invoice())->setPrivateKeyPath($private)->setCertificatePath($public)->setPublicKeyPath($public);
            $doc = new DOMDocument();
            $doc->loadXML($xml);
            $invoice->signXml($doc);
            $service = new SigningService($xml, file_get_contents($private), file_get_contents($public));

            foreach ([$doc->saveXML(), $service->sign()] as $signed) {
                $parsed = new DOMDocument();
                self::assertTrue($parsed->loadXML($signed));
                self::assertTrue($invoice->verifySignature($parsed));
                $duplicate = clone $parsed;
                $signature = $duplicate->getElementsByTagNameNS('*', 'Signature')->item(0);
                $duplicate->documentElement->appendChild($signature->cloneNode(true));
                self::assertFalse($invoice->verifySignature($duplicate));
                $parsed->getElementsByTagName('Amount')->item(0)->nodeValue = '0';
                self::assertFalse($invoice->verifySignature($parsed));
            }

            self::assertTrue(class_exists(\phpseclib4\Crypt\RSA::class));
            self::assertTrue(class_exists(\phpseclib3\Crypt\RSA::class));
            $aes = new XMLSecurityKey(XMLSecurityKey::AES256_GCM);
            $aes->generateSessionKey();
            self::assertSame($xml, $aes->decryptData($aes->encryptData($xml)));
        } finally {
            unlink($private);
            unlink($public);
        }
    }
}
