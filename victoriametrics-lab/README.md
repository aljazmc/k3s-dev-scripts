# victoriametrics-lab

Monitoring for all environments of this repository: [VictoriaMetrics](https://victoriametrics.com) collects, [Grafana](https://grafana.com) shows. It finds the environments in the cluster by itself.

It is the counterpart of [docker-lab-scripts/victoriametrics-lab](https://github.com/aljazmc/docker-lab-scripts/tree/main/victoriametrics-lab), the lightest of the labs there: one small program collects and stores the metrics, and needs no setup.

## Usage

```sh
./project.sh start     # start the monitoring
./project.sh traffic   # request the sites for a few minutes, to have something to look at
./project.sh kubectl   # run kubectl in the namespace of the monitoring
./project.sh clean     # remove everything from the cluster, and all files here; asks first, unless called with --force
```

`<name>` is the name of the directory that contains `project.sh`, e.g. `victoriametrics-lab` (`PROJECT_NAME` in `project.sh`). It is also the namespace in the cluster and the host name.

| Service         | URL                                               | Credentials         |
| --------------- | ------------------------------------------------- | ------------------- |
| Grafana         | http://victoriametrics-lab.localhost              | `<name>` / `<name>` |
| VictoriaMetrics | http://metrics.victoriametrics-lab.localhost/vmui |                     |

If port 80 is taken, choose another one for the cluster with `HTTP_PORT=8000 ./project.sh start`, and add it to the addresses, as in http://victoriametrics-lab.localhost:8000. The cluster keeps it, see [Ports](../README.md#ports).

Start it before or after the environments, as you like. A site appears on the dashboard within a minute or two after it starts, and disappears when you `clean` it.

## What it monitors

Every 15 seconds, VictoriaMetrics asks:

| Job               | Source                        | What you see                                                                   |
| ----------------- | ----------------------------- | ------------------------------------------------------------------------------ |
| `sites`           | `blackbox-exporter`           | whether the site of every environment answers, with which status and how fast  |
| `databases`       | `blackbox-exporter`           | whether the database of every environment accepts connections                  |
| `traefik`         | Traefik, the ingress of k3s   | requests and status codes of every service                                     |
| `containers`      | the kubelet, with its cAdvisor | network traffic, processor and memory of every environment                    |
| `victoriametrics` | VictoriaMetrics               | its own metrics, not on the dashboard                                          |

`sites` requests the front page through Traefik, like a browser. If it is not for visitors, name another page in the ingress of the environment, as `drupal-dev` does: `k3s-dev/probe-path: /user/login`. An environment is recognized by its host name, `<something>-dev.localhost`, and its database by the name of the service, `database`.

## Configuration

`start` generates these files on the first run and does not overwrite them afterwards. Edit them and run `start` again: it copies them into the cluster and restarts what uses them.

- `config/victoriametrics/scrape.yml`: what to collect, in the Prometheus format
- `config/blackbox/blackbox.yml`: when a site or a database counts as up
- `config/grafana/environments.json`: the dashboard `Environments`, which is also the home page
- `config/grafana/datasource.yml` and `provider.yml`: where Grafana finds the metrics and the dashboard
- `k3s.yml`: everything in the namespace `<name>`, and the permission of VictoriaMetrics to look up what runs in the cluster, read only

The metrics are kept for 30 days in the persistent volume `victoriametrics`. Grafana keeps nothing: to keep a dashboard that you changed there, export it to `config/grafana/environments.json`.

## License

VictoriaMetrics and the Blackbox exporter are licensed under the [Apache License 2.0](https://github.com/VictoriaMetrics/VictoriaMetrics/blob/master/LICENSE), Grafana under the [GNU Affero General Public License v3.0](https://github.com/grafana/grafana/blob/main/LICENSE).
