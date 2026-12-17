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

    ## Drupal makes web/sites/default read-only
    [[ ! -d web/sites ]] || chmod -R u+w web/sites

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
    MARIADB_ROOT_PASSWORD: "$PROJECT_NAME"
    MARIADB_DATABASE: "$PROJECT_NAME"
    MARIADB_USER: "$PROJECT_NAME"
    MARIADB_PASSWORD: "$PROJECT_NAME"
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
                  image: mariadb:13.1.2-ubi
                  envFrom: [ { secretRef: { name: credentials } } ]
                  ports: [ { containerPort: 3306 } ]
                  readinessProbe:
                      exec: { command: [ healthcheck.sh, --connect, --innodb_initialized ] }
                      periodSeconds: 5
                      timeoutSeconds: 5
                  volumeMounts: [ { name: data, mountPath: /var/lib/mysql } ]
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
        - port: 3306
          targetPort: 3306
---
apiVersion: apps/v1
kind: Deployment
metadata:
    name: phpmyadmin
    namespace: $PROJECT_NAME
spec:
    selector:
        matchLabels: { app: phpmyadmin }
    strategy: { type: Recreate }
    template:
        metadata:
            labels: { app: phpmyadmin }
        spec:
            enableServiceLinks: false
            containers:
                - name: phpmyadmin
                  image: phpmyadmin/phpmyadmin:5.2.3
                  env: [ { name: PMA_HOST, value: database } ]
                  ports: [ { containerPort: 80 } ]
                  readinessProbe: { tcpSocket: { port: 80 }, periodSeconds: 5 }
---
apiVersion: v1
kind: Service
metadata:
    name: phpmyadmin
    namespace: $PROJECT_NAME
spec:
    selector: { app: phpmyadmin }
    ports:
        - port: 80
          targetPort: 80
---
apiVersion: apps/v1
kind: Deployment
metadata:
    name: drupal
    namespace: $PROJECT_NAME
spec:
    selector:
        matchLabels: { app: drupal }
    strategy: { type: Recreate }
    template:
        metadata:
            labels: { app: drupal, image: dev }
        spec:
            ## your user and group id, so the files it creates are owned by you
            securityContext: { runAsUser: $PROJECT_UID, runAsGroup: $PROJECT_GID }
            enableServiceLinks: false
            containers:
                - name: drupal
                  image: $PROJECT_NAME:dev
                  imagePullPolicy: Never ## built by project.sh
                  workingDir: /opt/drupal
                  env:
                      - { name: COMPOSER_HOME, value: "/tmp/composer" }
                  ports: [ { containerPort: 80 } ]
                  readinessProbe: { tcpSocket: { port: 80 }, periodSeconds: 3 }
                  volumeMounts:
                      - { name: project, mountPath: /opt/drupal }
            volumes:
                - name: project
                  hostPath: { path: "$PWD", type: Directory }
---
apiVersion: v1
kind: Service
metadata:
    name: drupal
    namespace: $PROJECT_NAME
spec:
    selector: { app: drupal }
    ports:
        - port: 80
          targetPort: 80
---
apiVersion: networking.k8s.io/v1
kind: Ingress
metadata:
    name: $PROJECT_NAME
    namespace: $PROJECT_NAME
    annotations:
        ## visitors may not see the front page, so the monitoring requests this one
        k3s-dev/probe-path: /user/login
spec:
    rules:
        - host: $PROJECT_NAME.localhost
          http:
              paths:
                  - path: /
                    pathType: Prefix
                    backend: { service: { name: drupal, port: { number: 80 } } }
        - host: phpmyadmin.$PROJECT_NAME.localhost
          http:
              paths:
                  - path: /
                    pathType: Prefix
                    backend: { service: { name: phpmyadmin, port: { number: 80 } } }
EOF
    fi

}

gitignore() {

    if [[ ! -f .gitignore ]]; then
        cat << EOF > .gitignore
## k3s related

/k3s.yml

## PHP related

/vendor

## Drupal related

/web/core
/web/libraries
/web/modules/contrib
/web/profiles/contrib
/web/themes/contrib
/web/sites/*/files
/web/sites/*/private
/web/sites/*/services.yml
/web/sites/*/settings.php
/web/sites/*/settings.local.php
/web/sites/simpletest
EOF
    fi

}

phpcs() {

    if [[ ! -f phpcs.xml ]]; then
        cat << EOF > phpcs.xml
<?xml version="1.0"?>
<ruleset name="$PROJECT_NAME">
    <arg name="extensions" value="php,module,inc,install,test,profile,theme,info,yml"/>
    <file>web/modules/custom</file>
    <file>web/themes/custom</file>
    <exclude-pattern>*/node_modules/*</exclude-pattern>
    <rule ref="Drupal"/>
    <rule ref="DrupalPractice"/>
</ruleset>
EOF
    fi

}

composer() {

    run drupal/drupal composer "$@"

}

drush() {

    run drupal/drupal drush "$@"

}

install() {

    if [[ ! -f composer.json ]]; then

        ## composer create-project needs an empty directory
        rm -rf drupal
        run drupal/drupal composer create-project \
            --no-install --no-interaction drupal/recommended-project drupal 11.5.1
        cp -a drupal/. .
        rm -rf drupal

        mkdir -p web/{modules,themes}/custom

        ## the project asks for any ^11.5 of these
        run drupal/drupal composer require --no-update \
            drupal/core-composer-scaffold:11.5.1 \
            drupal/core-project-message:11.5.1 \
            drupal/core-recipe-unpack:11.5.1 \
            drupal/core-recommended:11.5.1
        ## Drush 13 needs Drupal 11; move to Drupal 12 together with Drush 15, once it is stable
        run drupal/drupal composer require drush/drush:13.8.1
        run drupal/drupal composer config \
            allow-plugins.dealerdirect/phpcodesniffer-composer-installer true
        run drupal/drupal composer require --dev drupal/coder:9.0.1
        ## the project locks 8.8.0, which has a security hole (GHSA-jxpx-53gf-mvvw)
        run drupal/drupal composer update guzzlehttp/guzzle:8.8.1

    else

        run drupal/drupal composer install

    fi

    rollout database

    local bootstrap
    bootstrap=$(run drupal/drupal drush status --field=bootstrap < /dev/null)
    if [[ $bootstrap != *Successful* ]]; then
        run drupal/drupal drush site:install standard \
            --db-url="mysql://$PROJECT_NAME:$PROJECT_NAME@database:3306/$PROJECT_NAME" \
            --site-name="$PROJECT_NAME" \
            --account-name="$PROJECT_NAME" \
            --account-pass="$PROJECT_NAME" \
            --account-mail=foo@bar.com \
            --yes
        ## forget the pages that the monitoring requested during the installation
        run drupal/drupal drush cache:rebuild
    fi

}

start() {

    cluster
    manifest
    apply
    image
    gitignore
    phpcs
    await drupal/drupal
    install
    rollout drupal phpmyadmin

    echo "Site: $SITE_URL/user/login  phpMyAdmin: http://phpmyadmin.$PROJECT_NAME.$DOMAIN"

}

if ! declare -F "${1:-}" > /dev/null; then
    echo "Usage: $0 {start|clean|composer|drush|kubectl}" >&2
    exit 1
fi

"$1" "${@:2}"
