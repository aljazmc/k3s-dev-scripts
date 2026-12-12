# laravel-dev

Development environment for the [Laravel](https://laravel.com) PHP framework, in [k3s](https://k3s.io).

It is the counterpart of [docker-dev-scripts/laravel-dev](https://github.com/aljazmc/docker-dev-scripts/tree/main/laravel-dev), with the same software.

## Usage

```sh
./project.sh start      # build the image, generate the project, migrate, build the assets and start the services
./project.sh artisan    # run Artisan
./project.sh composer   # run Composer
./project.sh npm        # run npm
./project.sh kubectl    # run kubectl in the namespace of this environment
./project.sh clean      # remove everything from the cluster, and all files here; asks first, unless called with --force
```

`<name>` is the name of the directory that contains `project.sh`, e.g. `laravel-dev` (`PROJECT_NAME` in `project.sh`). It is also the namespace in the cluster and the host name.

| Service    | URL                                     | Credentials       |
| ---------- | --------------------------------------- | ----------------- |
| Laravel    | http://laravel-dev.localhost            |                   |
| phpMyAdmin | http://phpmyadmin.laravel-dev.localhost | `root` / `<name>` |

If port 80 is taken, choose another one for the cluster with `HTTP_PORT=8000 ./project.sh start`, and add it to the addresses, as in http://laravel-dev.localhost:8000. The cluster keeps it, see [Ports](../README.md#ports).

`./project.sh start`:

1. starts the cluster, if it does not run yet, builds the image and starts the pods
2. generates a project from `laravel/laravel` if there is no `artisan` yet
3. installs the Composer dependencies
4. creates `.env` for the `database` service, with an application key, if it is missing
5. runs the migrations once the database is ready
6. installs the npm packages and builds the frontend assets with Vite

Existing files are not overwritten, so you can develop your own project in their place.

## Commands

```sh
./project.sh artisan make:controller HelloController
./project.sh artisan test
./project.sh composer require laravel/sanctum
./project.sh npm run build -- --watch
```

The last one builds the assets again whenever they change. Vite's development server (`npm run dev`) is not reachable from the browser here; use `docker-dev-scripts` if you need it.

## In the cluster

`k3s.yml` describes everything in the namespace `<name>`. `start` generates it on the first run and applies it on every run, so you can edit it and run `start` again.

- `laravel`: Apache with PHP, with this directory mounted at `/var/www/html`
- `database`: MariaDB, with its data in the persistent volume `database`
- `phpmyadmin`: a web page for the database
- `tools`: containers with Composer and Node.js, which wait for your commands

Pods that write to this directory run with your user and group id, so the files they create are owned by you.

## Image

Based on `php:8.6-apache-trixie` with the `mbstring`, `mysqli` and `pdo_mysql` extensions, `mod_rewrite`, the document root in `public/` and PHP's development settings. `PHP_VERSION` in `project.sh` sets the PHP version of the image and of Composer's dependency resolution. `project.sh` builds it with Docker and copies it into the cluster as `<name>:dev`, and again when the `Dockerfile` has changed.

## License

Laravel is free and open-source software licensed under the [MIT License](https://github.com/laravel/framework/blob/master/LICENSE.md).
