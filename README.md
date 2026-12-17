# k3s-dev-scripts

[![License: MIT](https://img.shields.io/badge/license-MIT-blue.svg)](LICENSE)
[![k3s](https://img.shields.io/badge/k3s-in%20Docker-ffc61c?logo=k3s&logoColor=white)](https://k3s.io/)
[![Environments](https://img.shields.io/badge/environments-7-0a7bbb)](#environments)
[![Conventional Commits](https://img.shields.io/badge/Conventional%20Commits-1.0.0-fe5196?logo=conventionalcommits&logoColor=white)](CONTRIBUTING.md#commits)

**Web development environments in Kubernetes, one command each.** Pick Django,
Drupal, Joomla, LAMP, Laravel or WordPress. `./project.sh start` runs it in
[k3s](https://k3s.io/), a small Kubernetes, and watches it with VictoriaMetrics and
Grafana if you like. k3s itself runs in a Docker container, so your system needs
nothing but Docker.

They are the web environments of
[docker-dev-scripts](https://github.com/aljazmc/docker-dev-scripts), for learning
and trying out Kubernetes with software you know. For everyday work, those are
lighter.

## Quick start

```sh
git clone https://github.com/aljazmc/k3s-dev-scripts.git
cd k3s-dev-scripts/lamp-dev       # or any other environment
./project.sh start
cd ../victoriametrics-lab         # the monitoring, if you want it
./project.sh start
./project.sh traffic              # a few minutes of visits, to have something to see
```

The first start takes a few minutes, mostly for downloads, and the next ones seconds.
Open http://lamp-dev.localhost for the site and http://victoriametrics-lab.localhost
for Grafana, where `victoriametrics-lab` is both the user and the password.

The site is made of the files in `lamp-dev/`: change one and reload the page. Put your
own project in place of the example, and run `./project.sh start` again: it keeps the
files that exist. All of them belong to you, not to root.

## Requirements

- GNU/Linux with Bash and [Docker](https://docs.docker.com/engine/install/), running
- 4 GB of free memory for a few environments; k3s alone takes less than 1 GB
- about 15 GB of disk space for all of them, or 5 GB for one

You don't need to install k3s or `kubectl`, nor to edit `/etc/hosts`: browsers send
every name that ends in `.localhost` to your own computer.

## Environments

The `README.md` of each environment has its passwords and other commands.

| Environment | What's inside | Address |
| --- | --- | --- |
| [django-dev](django-dev/) | Django, PostgreSQL, Adminer | http://django-dev.localhost |
| [drupal-dev](drupal-dev/) | Drupal 11, MariaDB, phpMyAdmin | http://drupal-dev.localhost/user/login |
| [joomla-dev](joomla-dev/) | Joomla, MariaDB, phpMyAdmin | http://joomla-dev.localhost |
| [lamp-dev](lamp-dev/) | Apache, PHP 8.6, MariaDB, phpMyAdmin | http://lamp-dev.localhost |
| [laravel-dev](laravel-dev/) | Laravel, MariaDB, phpMyAdmin, Node.js | http://laravel-dev.localhost |
| [wordpress-dev](wordpress-dev/) | WordPress, MariaDB, phpMyAdmin, Node.js | http://wordpress-dev.localhost |
| **Monitoring** | | |
| [victoriametrics-lab](victoriametrics-lab/) | VictoriaMetrics, Grafana | http://victoriametrics-lab.localhost |

phpMyAdmin and Adminer are at `phpmyadmin.` and `adminer.` in front of the host name,
such as http://phpmyadmin.lamp-dev.localhost.

> [!WARNING]
> The passwords are easy to guess, and the container of k3s is privileged, which means
> that it can do anything on your computer. It is for experiments on your own
> computer: only that one can open the sites. Never use it on a server.

## Usage

Run the commands in the directory of the environment.

| Command | What it does |
| --- | --- |
| `./project.sh start` | sets up the environment and runs it |
| `./project.sh clean` | removes it, after asking |
| `./project.sh kubectl …` | runs `kubectl` in the namespace of the environment |
| `./project.sh composer …`, `phpunit`, `wp`, `manage` and others | run a tool in the pods, see the `README.md` of the environment |

> [!CAUTION]
> `./project.sh clean` removes **your own files and databases too**: everything in
> the directory of the environment except `project.sh`, `Dockerfile` and `README.md`,
> and its namespace in the cluster. It lists the files and asks first, unless you add
> `--force`. The last `clean` removes the cluster as well.

### Several at once

All environments share one cluster and one port, so you can run as many as your
memory allows. Each has a namespace and a host name of its own.

### Ports

The cluster uses port 80 of your computer, for all environments. If it is taken,
choose another one when you start the first environment:

```sh
HTTP_PORT=8000 ./project.sh start   # the site on http://lamp-dev.localhost:8000
```

The cluster remembers the port, so you need `HTTP_PORT` only the first time. To change
it later, `clean` every environment first.

### Stopping and starting

```sh
docker stop k3s-dev     # stops everything, and keeps your files and databases
./project.sh start      # starts the cluster again, with everything in it
```

The cluster doesn't start with your computer, so run `start` after a restart as well.

## Looking around in Kubernetes

`./project.sh kubectl` takes every `kubectl` command:

```sh
./project.sh kubectl get all                          # what runs in this environment
./project.sh kubectl get pods --all-namespaces        # in all of them
./project.sh kubectl logs deploy/web --follow         # the log of Apache in lamp-dev
./project.sh kubectl exec -it deploy/web -- bash      # a shell in its pod
./project.sh kubectl describe pod -l app=database     # why a pod doesn't start
./project.sh kubectl scale deploy/phpmyadmin --replicas 0   # stop phpMyAdmin
./project.sh kubectl delete pod -l app=web            # delete a pod, and see Kubernetes replace it
```

Then change `k3s.yml` and run `./project.sh start`, which applies it. Something to
try: two replicas of the web server, a memory limit, or another environment variable.

## How it works

An environment is a directory with up to three files. Git ignores the rest.

| File | Purpose |
| --- | --- |
| `project.sh` | writes `k3s.yml` and the example, installs what they need and runs it |
| `Dockerfile` | builds the image; `joomla-dev` and `wordpress-dev` use ready-made ones |
| `README.md` | describes the environment |

`start`:

1. creates the Docker container `k3s-dev` from the official image
   [rancher/k3s](https://hub.docker.com/r/rancher/k3s), if there is none
2. writes `k3s.yml` and applies it
3. builds the image with Docker, if there is a `Dockerfile`, and copies it into the
   cluster
4. installs the project with the tools in the pods

```mermaid
flowchart LR
    browser([Browser]) -->|"port 80"| traefik
    subgraph k3s-dev [Docker container k3s-dev]
        traefik[Traefik]
        subgraph env [Namespace lamp-dev]
            web[web] --> database[(database)]
            phpmyadmin[phpmyadmin] --> database
            tools[tools]
        end
        subgraph lab [Namespace victoriametrics-lab]
            grafana[Grafana] --> vm[VictoriaMetrics]
        end
        traefik -->|lamp-dev.localhost| web
        traefik -->|phpmyadmin.lamp-dev.localhost| phpmyadmin
        traefik -->|victoriametrics-lab.localhost| grafana
        vm -.->|monitors| env
    end
    files[/"Your files in lamp-dev/"/] --- web
    files --- tools
```

If you know Docker Compose, this is what replaces it here:

| Docker Compose | Kubernetes, in `k3s.yml` |
| --- | --- |
| project | `Namespace` |
| service | `Deployment`, which keeps a pod running, and `Service`, which gives it a name |
| `ports` | `Ingress`, which picks the service by the host name |
| `volumes` with a name | `PersistentVolumeClaim` |
| `volumes` with a directory | `hostPath` |
| `environment` with passwords | `Secret` |
| `healthcheck` | `readinessProbe` |
| `docker compose run --rm composer` | `kubectl exec` in the pod `tools` |

Your files get into the pods in two steps: the container `k3s-dev` mounts this
repository at the same path as on your computer, and the pods mount their directory
from there. That is why all environments have to be in the same place. The databases
and the images of the cluster are in the Docker volume `k3s-dev`.

The versions of the images are pinned in `project.sh`, so an environment is set up the
same way next month. `k3s.yml` keeps the ones it was made with: after an update of
`project.sh`, delete it and run `start` again.

## Troubleshooting

`start` stops at the first error, so the last message is the one to solve. Then
run `./project.sh start` again. These show more:

```sh
./project.sh kubectl get pods
./project.sh kubectl get events --sort-by .lastTimestamp
docker logs k3s-dev
```

| What you see | What to do |
| --- | --- |
| `permission denied while trying to connect to the docker API` | Add yourself to the `docker` group and log in again, see [Docker's guide](https://docs.docker.com/engine/install/linux-postinstall/). |
| `failed to connect to the docker API` | Start Docker, such as with `sudo systemctl start docker`. |
| `port is already allocated` or `address already in use` | Stop what uses port 80, or choose another with `HTTP_PORT`, see [Ports](#ports). |
| `The cluster k3s-dev uses port …, not HTTP_PORT=…` | The port is set when the cluster is created. Leave `HTTP_PORT` out to keep it. |
| `The cluster k3s-dev was created for the environments in another directory` | The repository was moved, or there are two copies. Follow the message. |
| `The cluster is not ready after 5 minutes` | Run `start` again; the first time, k3s downloads its own parts. Then look into `docker logs k3s-dev`. |
| A pod is `ImagePullBackOff` | The image can't be downloaded. Check the connection; Docker Hub also limits downloads per hour. Kubernetes tries again by itself. |
| A pod is `Evicted` or `Pending` | Less than 1 GB of disk space is left. Free some and wait a few minutes. |
| `404 page not found` | There is no site with that host name. Check it with `./project.sh kubectl get ingress`. |
| The name `….localhost` is not found | Some programs don't know such names, though browsers and curl do. Add the name to `/etc/hosts` after `127.0.0.1`. |
| `Nothing removed: run ./project.sh clean --force` | Without a terminal, `clean` can't ask you. `--force` removes everything without asking. |

To remove everything, even if the scripts can't: `docker rm -fv k3s-dev && docker
volume rm k3s-dev`. This deletes the databases of all environments, but not the files
in their directories.

## License

The scripts are under the [MIT License](LICENSE). The software they download has
licenses of its own, listed in the `README.md` of each environment. k3s is under the
[Apache License 2.0](https://github.com/k3s-io/k3s/blob/main/LICENSE).
