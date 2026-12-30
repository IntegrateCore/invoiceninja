# syntax=docker/dockerfile:1.7

FROM php:8.4.29-fpm-bookworm@sha256:8f2f9ada86be4a7b638132043aad265b384ff175a2204e17fd292850ce12a16a AS php-runtime

ENV APP_HOME=/var/www/html \
    COMPOSER_ALLOW_SUPERUSER=1 \
    DEBIAN_FRONTEND=noninteractive

WORKDIR /var/www/html

# Release builds refresh cached operating system packages at least weekly.
ARG SYSTEM_PACKAGES_WEEK=local
RUN apt-get update && apt-get install -y --no-install-recommends \
        ca-certificates \
        curl \
        git \
        gnupg \
        libfcgi-bin \
        mariadb-client \
        nginx \
        supervisor \
        unzip \
        fonts-noto-cjk-extra \
        fonts-wqy-microhei \
        fonts-wqy-zenhei \
        xfonts-wqy \
    && rm -rf /var/lib/apt/lists/*

COPY --from=ghcr.io/mlocati/php-extension-installer@sha256:ac4b252c153a9f6de5578ff2c417790aba836bb49855543144606033eceda253 /usr/bin/install-php-extensions /usr/local/bin/

RUN install-php-extensions \
        bcmath \
        curl \
        exif \
        gd \
        intl \
        mbstring \
        opcache \
        pcntl \
        pdo_mysql \
        soap \
        zip

# Imagick can fail intermittently while downloading/unpacking PECL archives.
RUN set -eux; \
    for attempt in 1 2 3; do \
        if install-php-extensions imagick; then \
            break; \
        fi; \
        if [ "$attempt" -eq 3 ]; then \
            exit 1; \
        fi; \
        sleep "$((attempt * 5))"; \
    done

# Keep both SAPIs and the rebuilt extensions on a fixed PHP 8.4 release.
RUN php -r 'if (PHP_VERSION_ID < 80429 || PHP_VERSION_ID >= 80500) { fwrite(STDERR, "PHP 8.4.29 or newer 8.4 is required\n"); exit(1); }' \
    && php-fpm -v | grep -F "PHP $(php -r 'echo PHP_VERSION;')" \
    && php -r 'foreach (["bcmath", "exif", "gd", "intl", "soap", "Zend OPcache"] as $extension) { if (!extension_loaded($extension) || phpversion($extension) !== PHP_VERSION) { fwrite(STDERR, "Missing or mismatched PHP extension: $extension\n"); exit(1); } }'

FROM php-runtime AS app

RUN if [ "$(dpkg --print-architecture)" = "amd64" ]; then \
        mkdir -p /etc/apt/keyrings && \
        curl -fsSL https://dl.google.com/linux/linux_signing_key.pub | gpg --dearmor -o /etc/apt/keyrings/google.gpg && \
        echo "deb [arch=amd64 signed-by=/etc/apt/keyrings/google.gpg] https://dl.google.com/linux/chrome/deb/ stable main" > /etc/apt/sources.list.d/google-chrome.list && \
        apt-get update && \
        apt-get install -y --no-install-recommends google-chrome-stable && \
        rm -rf /var/lib/apt/lists/*; \
    else \
        apt-get update && \
        apt-get install -y --no-install-recommends chromium && \
        rm -rf /var/lib/apt/lists/*; \
    fi

COPY --from=composer:2 /usr/bin/composer /usr/local/bin/composer

COPY docker/php.ini /usr/local/etc/php/conf.d/99-invoiceninja.ini
COPY docker/php-fpm.conf /usr/local/etc/php-fpm.d/zz-invoiceninja.conf
COPY docker/nginx.conf /etc/nginx/conf.d/default.conf
COPY docker/supervisord.conf /etc/supervisor/conf.d/supervisord.conf
COPY docker/entrypoint.sh /usr/local/bin/entrypoint.sh
COPY preload.php /var/www/html/preload.php

RUN chmod +x /usr/local/bin/entrypoint.sh \
    && mkdir -p /var/www/.config /var/www/html/storage /var/www/html/bootstrap/cache \
    && rm -f /etc/nginx/sites-enabled/default \
    && chown -R www-data:www-data /var/www \
    && sed -i 's/^listen = 9000/listen = 127.0.0.1:9000/' /usr/local/etc/php-fpm.d/zz-invoiceninja.conf

COPY --chown=www-data:www-data composer.json composer.lock ./
COPY --chown=www-data:www-data tools/verifactu/composer.json tools/verifactu/composer.lock ./tools/verifactu/

RUN --mount=type=cache,target=/var/www/.cache/composer,uid=33,gid=33 \
    runuser -u www-data -- composer install \
        --no-dev \
        --no-interaction \
        --no-progress \
        --optimize-autoloader \
        --prefer-dist \
        --no-scripts \
    && runuser -u www-data -- composer --no-plugins check-platform-reqs --no-dev \
    && runuser -u www-data -- composer --working-dir=tools/verifactu --no-plugins install --no-scripts --no-interaction --no-progress --prefer-dist --no-dev \
    && runuser -u www-data -- composer --working-dir=tools/verifactu --no-plugins check-platform-reqs --no-dev

COPY --chown=www-data:www-data . .

RUN runuser -u www-data -- mkdir -p storage/framework/cache/data storage/framework/sessions storage/framework/views bootstrap/cache \
    && runuser -u www-data -- php artisan package:discover --ansi \
    && find storage bootstrap/cache public -type d ! -perm 0755 -exec chmod 755 {} + \
    && find storage bootstrap/cache public -type f ! -perm 0644 -exec chmod 644 {} +

HEALTHCHECK --start-period=90s CMD curl -fsS http://127.0.0.1/health >/dev/null || exit 1

ENTRYPOINT ["/usr/local/bin/entrypoint.sh"]
CMD ["supervisord", "-c", "/etc/supervisor/conf.d/supervisord.conf"]
