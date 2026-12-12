# drupal-dev

Development environment for the [Drupal](https://www.drupal.org) content management system, in [k3s](https://k3s.io).

It is the counterpart of [docker-dev-scripts/drupal-dev](https://github.com/aljazmc/docker-dev-scripts/tree/main/drupal-dev), with the same software.

## Usage

```sh
./project.sh start      # build the image, generate the project, install Drupal and start the services
./project.sh composer   # run Composer
./project.sh drush      # run Drush
./project.sh kubectl    # run kubectl in the namespace of this environment
./project.sh clean      # remove everything from the cluster, and all files here; asks first, unless called with --force
```

`<name>` is the name of the directory that contains `project.sh`, e.g. `drupal-dev` (`PROJECT_NAME` in `project.sh`). It is also the namespace in the cluster and the host name.

| Service    | URL                                    | Credentials         |
| ---------- | -------------------------------------- | ------------------- |
| Drupal     | http://drupal-dev.localhost/user/login | `<name>` / `<name>` |
| phpMyAdmin | http://phpmyadmin.drupal-dev.localhost | `root` / `<name>`   |

If port 80 is taken, choose another one for the cluster with `HTTP_PORT=8000 ./project.sh start`, and add it to the addresses, as in http://drupal-dev.localhost:8000. The cluster keeps it, see [Ports](../README.md#ports).

Log in at `/user/login`: until you choose another front page, Drupal shows visitors *Access denied*.

On the first run (no `composer.json` yet) `./project.sh start` generates:

- a Composer-managed project from `drupal/recommended-project`, with [Drush](https://www.drush.org) and [Coder](https://www.drupal.org/project/coder) (PHP_CodeSniffer rules for Drupal)
- `phpcs.xml` for `web/modules/custom` and `web/themes/custom`

On later runs it runs `composer install` instead. Once the database is ready, and if it is empty, Drush installs the standard profile.

Existing files are not overwritten, so you can develop your own project in their place.

## Commands

```sh
./project.sh composer require drupal/admin_toolbar
./project.sh drush cache:rebuild
./project.sh composer exec phpcs
```

## In the cluster

`k3s.yml` describes everything in the namespace `<name>`. `start` generates it on the first run and applies it on every run, so you can edit it and run `start` again.

- `drupal`: Apache with PHP, with this directory mounted at `/opt/drupal`, so its `web/` is the document root
- `database`: MariaDB, with its data in the persistent volume `database`
- `phpmyadmin`: a web page for the database

The annotation `k3s-dev/probe-path` of the ingress tells the [monitoring](../victoriametrics-lab/) to request `/user/login` instead of the front page.

Pods that write to this directory run with your user and group id, so the files they create are owned by you.

## Image

Based on the official `drupal` image with the MariaDB client for Drush, PHP's development settings and OPcache checking for changed files on every request. `project.sh` builds it with Docker and copies it into the cluster as `<name>:dev`, and again when the `Dockerfile` has changed.

## License

Drupal is free and open-source software licensed under the [GNU General Public License, version 2 or later](https://www.drupal.org/about/licensing).
