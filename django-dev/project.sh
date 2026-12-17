#!/bin/bash

set -euo pipefail

## Variables

PROJECT_NAME=$(basename "$PWD") ## PROJECT_NAME = parent directory, also the namespace and the host name
PROJECT_UID=$(id -u)
PROJECT_GID=$(id -g)
CLUSTER=k3s-dev ## the container with k3s, shared by all environments
K3S_VERSION=v1.37.4-k3s1

## Functions: the cluster, the same in every environment

kubectl() {

    ## runs kubectl in the cluster, in the namespace of this environment
    local tty=()
    [[ -t 0 && -t 1 ]] && tty=(--tty)
    docker exec --interactive "${tty[@]}" "$CLUSTER" kubectl --namespace "$PROJECT_NAME" "$@"

}

run() {

    ## run <deployment>/<container> <command>...
    local tty=()
    [[ -t 0 && -t 1 ]] && tty=(--tty)
    kubectl exec --stdin "${tty[@]}" "deploy/${1%/*}" --container "${1#*/}" -- "${@:2}"

}

cluster() {

    local root port
    root=$(dirname "$PWD")

    if ! docker container inspect "$CLUSTER" > /dev/null 2>&1; then
        echo "Creating the cluster $CLUSTER. The first time, k3s takes a minute or two."
        ## pods mount the project from the same path as on the host; the port is open to this computer only;
        ## the kubelet stops pods at 1 GB of free space, not already at some percent of your disk
        docker run --detach --name "$CLUSTER" --hostname "$CLUSTER" --privileged \
            --tmpfs /run --tmpfs /var/run \
            --volume "$CLUSTER:/var/lib/rancher/k3s" \
            --volume "$root:$root" \
            --publish "127.0.0.1:${HTTP_PORT:-80}:80" \
            "rancher/k3s:$K3S_VERSION" server --node-name "$CLUSTER" --disable metrics-server \
            --kubelet-arg "eviction-hard=memory.available<100Mi,nodefs.available<1Gi,imagefs.available<1Gi" \
            --kubelet-arg "image-gc-high-threshold=100" > /dev/null \
            || { docker rm --force --volumes "$CLUSTER" > /dev/null 2>&1; exit 1; }
    elif [[ $(docker container inspect --format '{{.State.Running}}' "$CLUSTER") != true ]]; then
        docker start "$CLUSTER" > /dev/null
    fi

    if ! docker exec "$CLUSTER" test -f "$PWD/project.sh"; then
        echo "The cluster $CLUSTER was created for the environments in another directory:" >&2
        docker container inspect --format '{{range .Mounts}}{{if eq .Type "bind"}}{{.Source}}{{end}}{{end}}' "$CLUSTER" >&2
        echo "Clean those first, or remove the cluster and its databases with: docker rm -fv $CLUSTER && docker volume rm $CLUSTER" >&2
        exit 1
    fi

    port=$(docker port "$CLUSTER" 80/tcp | head -n 1)
    port=${port##*:}
    if [[ -n ${HTTP_PORT:-} && $HTTP_PORT != "$port" ]]; then
        echo "The cluster $CLUSTER uses port $port, not HTTP_PORT=$HTTP_PORT. The port is set when the first environment creates the cluster." >&2
        exit 1
    fi
    HTTP_PORT=$port
    DOMAIN=localhost
    [[ $HTTP_PORT == 80 ]] || DOMAIN=localhost:$HTTP_PORT
    SITE_URL=http://$PROJECT_NAME.$DOMAIN

    ## Traefik, which passes the requests on to the environments, starts last
    for _ in {1..150}; do
        kubectl --namespace kube-system rollout status deploy/traefik --timeout 5s > /dev/null 2>&1 < /dev/null && return
        sleep 2
    done
    echo "The cluster is not ready after 5 minutes, see docker logs $CLUSTER." >&2
    exit 1

}

apply() {

    kubectl apply --filename - < k3s.yml

}

await() {

    ## waits until commands can run in a container: await <deployment>/<container>
    for _ in {1..300}; do
        run "$1" true > /dev/null 2>&1 < /dev/null && return
        sleep 2
    done
    echo "$1 has not started after 10 minutes, see ./project.sh kubectl get pods and ./project.sh kubectl get events." >&2
    exit 1

}

rollout() {

    ## waits until the services answer
    local deployment
    for deployment in "$@"; do
        kubectl rollout status "deploy/$deployment" --timeout 10m < /dev/null
    done

}

image() {

    ## builds the image with Docker and copies it into the cluster, if it has changed
    local id
    docker build --quiet --provenance=false --tag "$PROJECT_NAME:dev" . > /dev/null
    id=$(docker image inspect --format '{{.Id}}' "$PROJECT_NAME:dev")
    if [[ $(kubectl get namespace "$PROJECT_NAME" --output 'jsonpath={.metadata.annotations.image}' < /dev/null) != "$id" ]]; then
        echo "Copying the image $PROJECT_NAME:dev into the cluster."
        docker save "$PROJECT_NAME:dev" | docker exec --interactive "$CLUSTER" ctr --namespace k8s.io images import - > /dev/null
        kubectl annotate --overwrite namespace "$PROJECT_NAME" "image=$id" < /dev/null
        kubectl delete pods --selector image=dev < /dev/null ## their deployments start them again, with the new image
    fi

}

generated() {

    find . -mindepth 1 -maxdepth 1 \
        | sed "
            /Dockerfile/d;
            /project.sh/d;
            /README.md/d;
        "

}

confirm() {

    if [[ ! project.sh -ef $0 ]]; then
        echo "clean removes the files of the current directory, so run it in the one of project.sh." >&2
        return 1
    fi

    [[ $1 == --force ]] && return

    echo "clean removes everything of this environment from the cluster (with the databases),"
    echo "the cluster too if nothing else runs in it, and these files in $PWD:"
    generated | sort

    if [[ ! -t 0 ]]; then
        echo "Nothing removed: run ./project.sh clean --force to remove them without being asked." >&2
        return 1
    fi

    read -r -p "Type yes to remove them: "
    [[ $REPLY == yes ]] || { echo "Nothing removed." >&2; return 1; }

}

clean() {

    confirm "${1:-}" || exit 1

    if docker container inspect "$CLUSTER" > /dev/null 2>&1; then
        cluster
        [[ ! -f k3s.yml ]] || kubectl delete --ignore-not-found --filename - < k3s.yml
        if [[ -z $(kubectl get namespaces --selector app.kubernetes.io/part-of=k3s-dev-scripts --output name < /dev/null) ]]; then
            echo "Removing the cluster $CLUSTER, as nothing else runs in it."
            docker rm --force --volumes "$CLUSTER" > /dev/null
            docker volume rm "$CLUSTER" > /dev/null
        fi
    fi

    docker image rm "$PROJECT_NAME:dev" > /dev/null 2>&1 || true

    generated | xargs -I {} rm -rf {}

}

## Functions: this environment

manifest() {

    if [[ ! -f k3s.yml ]]; then
        cat << EOF > k3s.yml
apiVersion: v1
kind: Namespace
metadata:
    name: $PROJECT_NAME
    labels:
        app.kubernetes.io/part-of: k3s-dev-scripts
---
apiVersion: v1
kind: Secret
metadata:
    name: credentials
    namespace: $PROJECT_NAME
stringData:
    POSTGRES_DB: "$PROJECT_NAME"
    POSTGRES_USER: "$PROJECT_NAME"
    POSTGRES_PASSWORD: "$PROJECT_NAME"
---
apiVersion: v1
kind: PersistentVolumeClaim
metadata:
    name: database
    namespace: $PROJECT_NAME
spec:
    accessModes: [ ReadWriteOnce ]
    resources: { requests: { storage: 2Gi } }
---
apiVersion: apps/v1
kind: Deployment
metadata:
    name: database
    namespace: $PROJECT_NAME
spec:
    selector:
        matchLabels: { app: database }
    strategy: { type: Recreate }
    template:
        metadata:
            labels: { app: database }
        spec:
            containers:
                - name: database
                  image: postgres:19.0
                  envFrom: [ { secretRef: { name: credentials } } ]
                  ports: [ { containerPort: 5432 } ]
                  readinessProbe:
                      exec: { command: [ pg_isready, -U, $PROJECT_NAME, -d, $PROJECT_NAME ] }
                      periodSeconds: 5
                  volumeMounts: [ { name: data, mountPath: /var/lib/postgresql } ]
            volumes:
                - name: data
                  persistentVolumeClaim: { claimName: database }
---
apiVersion: v1
kind: Service
metadata:
    name: database
    namespace: $PROJECT_NAME
spec:
    selector: { app: database }
    ports:
        - port: 5432
          targetPort: 5432
---
apiVersion: apps/v1
kind: Deployment
metadata:
    name: adminer
    namespace: $PROJECT_NAME
spec:
    selector:
        matchLabels: { app: adminer }
    strategy: { type: Recreate }
    template:
        metadata:
            labels: { app: adminer }
        spec:
            enableServiceLinks: false
            containers:
                - name: adminer
                  image: adminer:6.3.2
                  env: [ { name: ADMINER_DEFAULT_SERVER, value: database } ]
                  ports: [ { containerPort: 8080 } ]
                  readinessProbe: { tcpSocket: { port: 8080 }, periodSeconds: 5 }
---
apiVersion: v1
kind: Service
metadata:
    name: adminer
    namespace: $PROJECT_NAME
spec:
    selector: { app: adminer }
    ports:
        - port: 80
          targetPort: 8080
---
apiVersion: apps/v1
kind: Deployment
metadata:
    name: django
    namespace: $PROJECT_NAME
spec:
    selector:
        matchLabels: { app: django }
    strategy: { type: Recreate }
    template:
        metadata:
            labels: { app: django, image: dev }
        spec:
            ## your user and group id, so the files it creates are owned by you
            securityContext: { runAsUser: $PROJECT_UID, runAsGroup: $PROJECT_GID }
            enableServiceLinks: false
            terminationGracePeriodSeconds: 0 ## for development, stop at once
            containers:
                - name: django
                  image: $PROJECT_NAME:dev
                  imagePullPolicy: Never ## built by project.sh
                  command:
                      - sh
                      - -c
                      ## project.sh installs Django in this container first, and the server does not start without the database
                      - |
                          until [ -f manage.py ] && python -c "import django, socket; socket.create_connection(('database', 5432), 2)"; do
                              sleep 1
                          done 2> /dev/null
                          exec python manage.py runserver 0.0.0.0:8000
                  workingDir: /home/django
                  env:
                      - { name: HOME, value: "/home/django" }
                      - { name: DATABASE_HOST, value: "database" }
                      - { name: DATABASE_NAME, value: "$PROJECT_NAME" }
                      - { name: DATABASE_USER, value: "$PROJECT_NAME" }
                      - { name: DATABASE_PASSWORD, value: "$PROJECT_NAME" }
                  ports: [ { containerPort: 8000 } ]
                  readinessProbe: { tcpSocket: { port: 8000 }, periodSeconds: 3 }
                  volumeMounts:
                      - { name: project, mountPath: /home/django }
            volumes:
                - name: project
                  hostPath: { path: "$PWD", type: Directory }
---
apiVersion: v1
kind: Service
metadata:
    name: django
    namespace: $PROJECT_NAME
spec:
    selector: { app: django }
    ports:
        - port: 80
          targetPort: 8000
---
apiVersion: networking.k8s.io/v1
kind: Ingress
metadata:
    name: $PROJECT_NAME
    namespace: $PROJECT_NAME
spec:
    rules:
        - host: $PROJECT_NAME.localhost
          http:
              paths:
                  - path: /
                    pathType: Prefix
                    backend: { service: { name: django, port: { number: 80 } } }
        - host: adminer.$PROJECT_NAME.localhost
          http:
              paths:
                  - path: /
                    pathType: Prefix
                    backend: { service: { name: adminer, port: { number: 80 } } }
EOF
    fi

}

gitignore() {

    if [[ ! -f .gitignore ]]; then
        cat << EOF > .gitignore
## k3s related

/k3s.yml

## Python related

/.cache
/.venv
__pycache__/
*.py[cod]

## Django related

/db.sqlite3
/media
/staticfiles
EOF
    fi

}

manage() {

    ## manage.py of the project: ./project.sh manage makemigrations
    run django/django python manage.py "$@"

}

pip() {

    run django/django pip "$@"

}

install() {

    if [[ ! -f requirements.txt ]]; then
        cat << EOF > requirements.txt
Django==6.1.4
psycopg[binary]==3.3.10
EOF
    fi

    run django/django sh -c " \
        [ -d .venv ] || python3 -m venv .venv \
        && pip install pip==26.3.1 \
        && pip install -r requirements.txt"

    if [[ ! -f manage.py ]]; then

        run django/django django-admin startproject config .

        cat << 'EOF' >> config/settings.py


# Settings for the services in k3s.yml

import os  # noqa: E402

ALLOWED_HOSTS = ['.localhost', '127.0.0.1', '[::1]']

DATABASES = {
    'default': {
        'ENGINE': 'django.db.backends.postgresql',
        'HOST': os.environ['DATABASE_HOST'],
        'NAME': os.environ['DATABASE_NAME'],
        'USER': os.environ['DATABASE_USER'],
        'PASSWORD': os.environ['DATABASE_PASSWORD'],
    }
}
EOF

    fi

    rollout database
    run django/django python manage.py migrate
    run django/django python manage.py shell -c "
from django.contrib.auth import get_user_model
User = get_user_model()
if not User.objects.filter(username='$PROJECT_NAME').exists():
    User.objects.create_superuser('$PROJECT_NAME', 'foo@bar.com', '$PROJECT_NAME')
    print('Created superuser $PROJECT_NAME')
"
    run django/django python manage.py test

}

start() {

    cluster
    manifest
    apply
    image
    gitignore
    await django/django
    install
    rollout django adminer

    echo "Site: $SITE_URL  Admin: $SITE_URL/admin  Adminer: http://adminer.$PROJECT_NAME.$DOMAIN"

}

if ! declare -F "${1:-}" > /dev/null; then
    echo "Usage: $0 {start|clean|manage|pip|kubectl}" >&2
    exit 1
fi

"$1" "${@:2}"
