# django-dev

Development environment for the [Django](https://www.djangoproject.com) web framework with PostgreSQL, in [k3s](https://k3s.io).

It is the counterpart of [docker-dev-scripts/django-dev](https://github.com/aljazmc/docker-dev-scripts/tree/main/django-dev), with the same software.

## Usage

```sh
./project.sh start     # build the image, generate the project, migrate and start the services
./project.sh manage    # run manage.py, such as ./project.sh manage startapp blog
./project.sh pip       # run pip in the virtual environment
./project.sh kubectl   # run kubectl in the namespace of this environment
./project.sh clean     # remove everything from the cluster, and all files here; asks first, unless called with --force
```

`<name>` is the name of the directory that contains `project.sh`, e.g. `django-dev` (`PROJECT_NAME` in `project.sh`). It is also the namespace in the cluster and the host name.

| Service | URL                                 | Credentials                     |
| ------- | ----------------------------------- | ------------------------------- |
| Django  | http://django-dev.localhost         |                                 |
| Admin   | http://django-dev.localhost/admin   | `<name>` / `<name>`             |
| Adminer | http://adminer.django-dev.localhost | PostgreSQL, `<name>` / `<name>` |

If port 80 is taken, choose another one for the cluster with `HTTP_PORT=8000 ./project.sh start`, and add it to the addresses, as in http://django-dev.localhost:8000. The cluster keeps it, see [Ports](../README.md#ports).

`./project.sh start`:

1. starts the cluster, if it does not run yet, builds the image and starts the pods
2. creates `requirements.txt` with `Django` and `psycopg[binary]` if it is missing, and installs it into the virtual environment `.venv/`
3. on the first run generates a project with the `config` settings package and appends the database settings to `config/settings.py`, which read the environment set in `k3s.yml`
4. applies the migrations, creates the superuser if it does not exist and runs the tests

`runserver` starts once Django is installed and the database is ready, and restarts when you change a file.

Existing files are not overwritten, so you can develop your own project in their place.

## Commands

```sh
./project.sh manage startapp blog
./project.sh manage test
./project.sh pip list
```

Add packages to `requirements.txt` and run `./project.sh start` again to install them.

## In the cluster

`k3s.yml` describes everything in the namespace `<name>`. `start` generates it on the first run and applies it on every run, so you can edit it and run `start` again.

- `django`: `runserver`, with this directory mounted at `/home/django`
- `database`: PostgreSQL, with its data in the persistent volume `database`
- `adminer`: a web page for the database

Pods that write to this directory run with your user and group id, so the files they create are owned by you.

## Image

Based on `debian:13.8` with `python3` and `python3-venv`. `.venv/bin` is first in `PATH`, so `python` and `pip` are the virtual environment's. `project.sh` builds it with Docker and copies it into the cluster as `<name>:dev`, and again when the `Dockerfile` has changed.

## License

Django is free and open-source software licensed under the [BSD 3-Clause License](https://github.com/django/django/blob/main/LICENSE).
