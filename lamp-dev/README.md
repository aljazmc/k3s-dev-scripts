# lamp-dev

LAMP (Linux, Apache, MariaDB, PHP) development environment in [k3s](https://k3s.io).

It is the counterpart of [docker-dev-scripts/lamp-dev](https://github.com/aljazmc/docker-dev-scripts/tree/main/lamp-dev), with the same software.

## Usage

```sh
./project.sh start      # build the image, generate the project, run the tests and start the services
./project.sh composer   # run Composer
./project.sh autoload   # regenerate the optimized Composer autoloader
./project.sh phpcs      # check the coding style
./project.sh phpunit    # run the tests
./project.sh watch      # run the tests again whenever a file changes
./project.sh kubectl    # run kubectl in the namespace of this environment
./project.sh clean      # remove everything from the cluster, and all files here; asks first, unless called with --force
```

`<name>` is the name of the directory that contains `project.sh`, e.g. `lamp-dev` (`PROJECT_NAME` in `project.sh`). It is also the namespace in the cluster and the host name.

| Service    | URL                                  | Credentials       |
| ---------- | ------------------------------------ | ----------------- |
| Apache     | http://lamp-dev.localhost            |                   |
| phpMyAdmin | http://phpmyadmin.lamp-dev.localhost | `root` / `<name>` |

If port 80 is taken, choose another one for the cluster with `HTTP_PORT=8000 ./project.sh start`, and add it to the addresses, as in http://lamp-dev.localhost:8000. The cluster keeps it, see [Ports](../README.md#ports).

On the first run (no `composer.json` yet) `./project.sh start` generates a small PHP project:

- `public/index.php`: the document root. It connects to the database with PDO and greets with `src/Hello.php`.
- `src/Hello.php`: autoloaded under the `App\` namespace, tested in `tests/HelloTest.php` (`Tests\` namespace)
- `composer.json` with PHPUnit, PHPUnit Watcher and PHP_CodeSniffer, `phpunit.xml`, `phpcs.xml` (PSR-12) and `phpunit-watcher.yml`

On later runs it runs `composer install` instead. It then runs the tests.

Existing files are not overwritten, so you can develop your own project in their place.

## Commands

```sh
./project.sh phpunit
./project.sh phpcs
./project.sh composer require monolog/monolog
```

## In the cluster

`k3s.yml` describes everything in the namespace `<name>`. `start` generates it on the first run and applies it on every run, so you can edit it and run `start` again.

- `web`: Apache with PHP, with this directory mounted at `/var/www/html`. PHP gets the database settings as the `DB_HOST`, `DB_NAME`, `DB_USER` and `DB_PASSWORD` environment variables.
- `database`: MariaDB, with its data in the persistent volume `database`
- `phpmyadmin`: a web page for the database
- `tools`: a container with Composer, which waits for your commands

Pods that write to this directory run with your user and group id, so the files they create are owned by you.

## Image

Based on `php:8.6-apache-trixie` with the `mbstring`, `mysqli` and `pdo_mysql` extensions, `mod_rewrite`, the document root in `public/` and PHP's development settings. `PHP_VERSION` in `project.sh` sets the PHP version of the image and of Composer's dependency resolution. `project.sh` builds it with Docker and copies it into the cluster as `<name>:dev`, and again when the `Dockerfile` has changed.

## License

PHP is licensed under the [PHP License](https://www.php.net/license/), Apache HTTP Server under the [Apache License 2.0](https://www.apache.org/licenses/LICENSE-2.0) and MariaDB Server under the [GNU General Public License, version 2](https://mariadb.com/kb/en/mariadb-license/).
