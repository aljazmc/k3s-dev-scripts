#!/bin/bash

set -euo pipefail

## Variables

PROJECT_NAME=$(basename "$PWD") ## PROJECT_NAME = parent directory, also the namespace and the host name
PROJECT_UID=$(id -u)
PROJECT_GID=$(id -g)
CLUSTER=k3s-dev ## the container with k3s, shared by all environments
K3S_VERSION=v1.37.4-k3s1
PHP_VERSION=8.6.0
WORDPRESS_VERSION=7.2.0
WPCLI_VERSION=3.0.1
YARN_VERSION=4.19.0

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
apiVersion: v1
kind: ConfigMap
metadata:
    name: listen
    namespace: $PROJECT_NAME
data:
    listen.conf: |
        ## Apache listens on port 80 already
        $([[ $HTTP_PORT == 80 ]] || echo "Listen $HTTP_PORT")
---
apiVersion: apps/v1
kind: Deployment
metadata:
    name: wordpress
    namespace: $PROJECT_NAME
spec:
    selector:
        matchLabels: { app: wordpress }
    strategy: { type: Recreate }
    template:
        metadata:
            labels: { app: wordpress }
        spec:
            ## your user and group id, so the files it creates are owned by you
            securityContext: { runAsUser: $PROJECT_UID, runAsGroup: $PROJECT_GID }
            enableServiceLinks: false
            ## WordPress calls itself by its URL, so this name is the pod itself and Apache listens on that port too
            hostAliases: [ { ip: 127.0.0.1, hostnames: [ $PROJECT_NAME.localhost ] } ]
            containers:
                - name: wordpress
                  image: wordpress:$WORDPRESS_VERSION-php${PHP_VERSION%.*}-apache
                  workingDir: /var/www/html
                  env:
                      - { name: WORDPRESS_DB_HOST, value: "database" }
                      - { name: WORDPRESS_DB_USER, value: "$PROJECT_NAME" }
                      - { name: WORDPRESS_DB_PASSWORD, value: "$PROJECT_NAME" }
                      - { name: WORDPRESS_DB_NAME, value: "$PROJECT_NAME" }
                  ports: [ { containerPort: 80 } ]
                  readinessProbe:
                      ## the entrypoint writes wp-config.php after copying WordPress
                      exec: { command: [ test, -f, /var/www/html/wp-config.php ] }
                      periodSeconds: 3
                  volumeMounts:
                      - { name: project, mountPath: /var/www/html }
                      - { name: listen, mountPath: /etc/apache2/conf-enabled/zz-listen.conf, subPath: listen.conf }
            volumes:
                - name: project
                  hostPath: { path: "$PWD", type: Directory }
                - name: listen
                  configMap: { name: listen }
---
apiVersion: v1
kind: Service
metadata:
    name: wordpress
    namespace: $PROJECT_NAME
spec:
    selector: { app: wordpress }
    ports:
        - port: 80
          targetPort: 80
---
apiVersion: apps/v1
kind: Deployment
metadata:
    name: tools
    namespace: $PROJECT_NAME
spec:
    selector:
        matchLabels: { app: tools }
    strategy: { type: Recreate }
    template:
        metadata:
            labels: { app: tools }
        spec:
            ## your user and group id, so the files it creates are owned by you
            securityContext: { runAsUser: $PROJECT_UID, runAsGroup: $PROJECT_GID }
            enableServiceLinks: false
            terminationGracePeriodSeconds: 0 ## sleep ignores the request to stop
            containers:
                ## waits for the commands of project.sh
                - name: composer
                  image: composer:2.11.4
                  command: [ sleep, infinity ]
                  workingDir: /app
                  env:
                      - { name: COMPOSER_HOME, value: "/tmp/composer" }
                  volumeMounts:
                      - { name: project, mountPath: /app }
                - name: node
                  image: aljazmc/node-alpine:26.13.1
                  command: [ sleep, infinity ]
                  workingDir: /app
                  env:
                      - { name: HOME, value: "/app" }
                      - { name: NODE_ENV, value: "development" }
                  volumeMounts:
                      - { name: project, mountPath: /app }
                - name: wpcli
                  image: wordpress:cli-$WPCLI_VERSION-php${PHP_VERSION%.*}
                  command: [ sleep, infinity ]
                  workingDir: /var/www/html
                  env:
                      - { name: HOME, value: "/tmp" }
                      - { name: WORDPRESS_DB_HOST, value: "database" }
                      - { name: WORDPRESS_DB_USER, value: "$PROJECT_NAME" }
                      - { name: WORDPRESS_DB_PASSWORD, value: "$PROJECT_NAME" }
                      - { name: WORDPRESS_DB_NAME, value: "$PROJECT_NAME" }
                  volumeMounts:
                      - { name: project, mountPath: /var/www/html }
            volumes:
                - name: project
                  hostPath: { path: "$PWD", type: Directory }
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
                    backend: { service: { name: wordpress, port: { number: 80 } } }
        - host: phpmyadmin.$PROJECT_NAME.localhost
          http:
              paths:
                  - path: /
                    pathType: Prefix
                    backend: { service: { name: phpmyadmin, port: { number: 80 } } }
EOF
    fi

}

composerjson() {

    if [[ ! -f composer.json ]]; then
        cat << EOF > composer.json
{
    "name": "$PROJECT_NAME/$PROJECT_NAME",
    "type": "project",
    "config": {
        "allow-plugins": {
            "dealerdirect/phpcodesniffer-composer-installer": true
        },
        "platform": {
            "php": "$PHP_VERSION"
        }
    }
}
EOF
    fi

}

configphpunit() {

    if [[ ! -f phpunit.xml ]]; then
        cat << 'EOF' > phpunit.xml
<?xml version="1.0" encoding="UTF-8"?>
<phpunit xmlns:xsi="http://www.w3.org/2001/XMLSchema-instance"
         xsi:noNamespaceSchemaLocation="vendor/phpunit/phpunit/phpunit.xsd"
         bootstrap="vendor/autoload.php"
         cacheDirectory=".phpunit.cache"
         colors="true">
    <testsuites>
        <testsuite name="default">
            <directory>tests/php</directory>
        </testsuite>
    </testsuites>
    <source>
        <include>
            <directory>src</directory>
        </include>
    </source>
</phpunit>
EOF
    fi

}

configphpunitwatcher() {

    if [[ ! -f phpunit-watcher.yml ]]; then
        cat << EOF > phpunit-watcher.yml
watch:
    directories:
        - src
        - tests
    fileMask: '*.php'
    notifications:
        passingTests: false
    phpunit:
        binaryPath: vendor/bin/phpunit
        arguments: '--stop-on-failure'
        timeout: 180
EOF
    fi

}

gitignore() {

    if [[ ! -f .gitignore ]]; then
        cat << EOF > .gitignore
## k3s related

/k3s.yml

## Node/JavaScript related

/.cache
/.config
/.eslintrc.mjs
/.npm
/.pnp.cjs
/.yarn
/.yarnrc
/.yarnrc.yml
/jest.config.js
/node_modules
/package.json
/tsconfig.json
/yarn.lock

## PHP related

/.phpdoc
/.phpunit.cache
/composer.json
/composer.lock
/phpcs.xml
/phpunit-watcher.yml
/phpunit.xml
/vendor

## WordPress related

.htaccess
index.php
license.txt
readme.html
wp-activate.php
wp-admin/
wp-blog-header.php
wp-comments-post.php
wp-config-docker.php
wp-config-sample.php
wp-config.php
wp-content/
wp-cron.php
wp-includes/
wp-links-opml.php
wp-load.php
wp-login.php
wp-mail.php
wp-settings.php
wp-signup.php
wp-trackback.php
xmlrpc.php
EOF
    fi

}

yarninit() {

    ## yarn init also creates these files, remove the ones that did not exist before
    local extras=(.editorconfig .gitattributes .git README.md) created=() file

    for file in "${extras[@]}"; do
        [[ -e $file ]] || created+=("$file")
    done

    run tools/node corepack yarn@$YARN_VERSION init

    for file in "${created[@]}"; do
        rm -rf "./$file"
    done

}

composer() {

    run tools/composer composer "$@"

}

phpunit() {

    run tools/wpcli vendor/bin/phpunit "$@"

}

watch() {

    ## runs the tests again whenever a file changes
    run tools/wpcli vendor/bin/phpunit-watcher watch "$@"

}

wp() {

    ## WP-CLI: ./project.sh wp plugin list
    run tools/wpcli wp "$@"

}

yarn() {

    run tools/node yarn "$@"

}

autoload() {

    composer dump-autoload -o

}

install() {

    if [[ ! -d src ]]; then

        ## Creating directory structure
        mkdir -p {src/{assets/{ts,scss,fonts,img},parts,patterns,styles,templates},tests/{ts,php}}

        ## Setting up node related stuff
        yarninit

        ## Setting up php related stuff
        composerjson
        configphpunit

        composer require --dev \
            dealerdirect/phpcodesniffer-composer-installer:1.2.1 \
            squizlabs/php_codesniffer:3.13.6 \
            wp-coding-standards/wpcs:3.4.1 \
            sirbrillig/phpcs-variable-analysis:3.0.0 \
            phpcompatibility/phpcompatibility-wp:2.1.8 \
            phpunit/phpunit:13.5.2 \
            spatie/phpunit-watcher:1.25.0
        cp vendor/wp-coding-standards/wpcs/phpcs.xml.dist.sample phpcs.xml

    else

        composer install
        yarn install

    fi

    ## waits until the database is ready and WordPress is copied
    rollout database wordpress

    wp core is-installed 2> /dev/null || wp core install \
        --url="$SITE_URL" \
        --title="$PROJECT_NAME" \
        --admin_user="$PROJECT_NAME" \
        --admin_password="$PROJECT_NAME" \
        --admin_email=foo@bar.com \
        --skip-email

}

start() {

    cluster
    manifest
    apply
    configphpunitwatcher
    gitignore
    await tools/composer
    await tools/node
    await tools/wpcli
    install
    rollout phpmyadmin

    echo "Site: $SITE_URL  Administration: $SITE_URL/wp-admin  phpMyAdmin: http://phpmyadmin.$PROJECT_NAME.$DOMAIN"

}

if ! declare -F "${1:-}" > /dev/null; then
    echo "Usage: $0 {start|clean|autoload|composer|phpunit|watch|wp|yarn|kubectl}" >&2
    exit 1
fi

"$1" "${@:2}"
