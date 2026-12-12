# joomla-dev

Development environment for the [Joomla!](https://www.joomla.org) content management system, in [k3s](https://k3s.io).

It is the counterpart of [docker-dev-scripts/joomla-dev](https://github.com/aljazmc/docker-dev-scripts/tree/main/joomla-dev), with the same software.

## Usage

```sh
./project.sh start      # install Joomla and start the services
./project.sh composer   # run Composer
./project.sh autoload   # regenerate the optimized Composer autoloader
./project.sh phpunit    # run the tests in tests/
./project.sh kubectl    # run kubectl in the namespace of this environment
./project.sh clean      # remove everything from the cluster, and all files here; asks first, unless called with --force
```

`<name>` is the name of the directory that contains `project.sh`, e.g. `joomla-dev` (`PROJECT_NAME` in `project.sh`). It is also the namespace in the cluster and the host name.

| Service       | URL                                       | Credentials                  |
| ------------- | ----------------------------------------- | ---------------------------- |
| Joomla        | http://joomla-dev.localhost               |                              |
| Administrator | http://joomla-dev.localhost/administrator | `<name>` / `<name>-password` |
| phpMyAdmin    | http://phpmyadmin.joomla-dev.localhost    | `root` / `<name>`            |

If port 80 is taken, choose another one for the cluster with `HTTP_PORT=8000 ./project.sh start`, and add it to the addresses, as in http://joomla-dev.localhost:8000. The cluster keeps it, see [Ports](../README.md#ports).

Joomla requires an administrator password of at least 12 characters, so it is `<name>-password`.

On the first run `./project.sh start`:

1. starts the cluster, if it does not run yet, and the pods
2. generates `composer.json` with PHPUnit and PHP_CodeSniffer, `phpunit.xml` and `phpcs.xml` (PSR-12) for your code in `src/` and `tests/`
3. waits until the official `joomla` image has copied Joomla into this directory and installed it, once the database is ready

Existing files are not overwritten, so you can develop your own project in their place.

## Commands

```sh
./project.sh phpunit
./project.sh composer exec phpcs
./project.sh kubectl exec deploy/joomla -- php cli/joomla.php list
```

## In the cluster

`k3s.yml` describes everything in the namespace `<name>`. `start` generates it on the first run and applies it on every run, so you can edit it and run `start` again.

- `joomla`: Apache with PHP and Joomla, with this directory mounted at `/var/www/html`
- `database`: MariaDB, with its data in the persistent volume `database`
- `phpmyadmin`: a web page for the database
- `tools`: a container with Composer, which waits for your commands

Pods that write to this directory run with your user and group id, so the files they create are owned by you.

## License

Joomla! is free and open-source software licensed under the [GNU General Public License, version 2 or later](https://docs.joomla.org/Joomla_Licenses).
