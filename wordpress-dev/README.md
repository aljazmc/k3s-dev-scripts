# wordpress-dev

Development environment for [WordPress](https://wordpress.org) themes, in [k3s](https://k3s.io).

It is the counterpart of [docker-dev-scripts/wordpress-dev](https://github.com/aljazmc/docker-dev-scripts/tree/main/wordpress-dev), with the same software.

## Usage

```sh
./project.sh start      # generate the project, install the dependencies, start and install WordPress
./project.sh wp         # run WP-CLI
./project.sh composer   # run Composer
./project.sh autoload   # regenerate the optimized Composer autoloader
./project.sh phpunit    # run the tests in tests/php/
./project.sh watch      # run the tests again whenever a file changes
./project.sh yarn       # run Yarn
./project.sh kubectl    # run kubectl in the namespace of this environment
./project.sh clean      # remove everything from the cluster, and all files here; asks first, unless called with --force
```

`<name>` is the name of the directory that contains `project.sh`, e.g. `wordpress-dev` (`PROJECT_NAME` in `project.sh`). It is also the namespace in the cluster and the host name.

| Service        | URL                                       | Credentials         |
| -------------- | ----------------------------------------- | ------------------- |
| WordPress      | http://wordpress-dev.localhost            |                     |
| Administration | http://wordpress-dev.localhost/wp-admin   | `<name>` / `<name>` |
| phpMyAdmin     | http://phpmyadmin.wordpress-dev.localhost | `root` / `<name>`   |

If port 80 is taken, choose another one for the cluster with `HTTP_PORT=8000 ./project.sh start`, and add it to the addresses, as in http://wordpress-dev.localhost:8000. The cluster keeps it, see [Ports](../README.md#ports).

On the first run (no `src/` yet) `./project.sh start`:

1. creates the theme structure `src/{assets/{ts,scss,fonts,img},parts,patterns,styles,templates}` and `tests/{ts,php}`
2. runs `yarn init` (and removes the `README.md`, `.git`, `.editorconfig` and `.gitattributes` it would add, if they did not exist before)
3. writes `composer.json` and `phpunit.xml`, and installs PHP_CodeSniffer with the [WordPress coding standards](https://github.com/WordPress/WordPress-Coding-Standards), PHPCompatibilityWP, VariableAnalysis, PHPUnit and PHPUnit Watcher. `phpcs.xml` is copied from the WPCS sample.

On later runs it runs `composer install` and `yarn install` instead. Meanwhile the official `wordpress` image copies WordPress into this directory, and WP-CLI installs it once the database is ready.

Existing files are not overwritten, so you can develop your own project in their place.

## Commands

```sh
./project.sh wp plugin list
./project.sh phpunit
./project.sh composer exec phpcs
./project.sh yarn add -D sass
```

## In the cluster

`k3s.yml` describes everything in the namespace `<name>`. `start` generates it on the first run and applies it on every run, so you can edit it and run `start` again.

- `wordpress`: Apache with PHP and WordPress, with this directory mounted at `/var/www/html`
- `database`: MariaDB, with its data in the persistent volume `database`
- `phpmyadmin`: a web page for the database
- `tools`: containers with Composer, Node.js and WP-CLI, which wait for your commands

WordPress stores its address, with the port, in the database. It also requests itself at that address, for its scheduled tasks, so in its pod the host name leads to the pod itself.

Pods that write to this directory run with your user and group id, so the files they create are owned by you.

## License

WordPress is free and open-source software licensed under the [GNU General Public License, version 2 or later](https://wordpress.org/about/license/). The WordPress coding standards are licensed under the [MIT License](https://github.com/WordPress/WordPress-Coding-Standards/blob/develop/LICENSE).
