# Meteo monitoring

<p align="center">
  <img src="img/weather_device.png" alt="ESP32 weather station device" width="480">
</p>

This project aggregates telemetry from this physical [ESP32 weather station](https://github.com/rinatsalikhov/weather-station-firmware), storing its temperature, humidity, and pressure readings over time and visualizing them with Prometheus and Grafana.

Docker-based monitoring for the sensor's native Prometheus endpoint: Prometheus scrapes the device directly, stores the history, and Grafana graphs the readings.

| Grafana dashboard | Prometheus |
|---|---|
| ![Grafana Meteo overview dashboard showing temperature, pressure, humidity and history graphs](img/grafana_sample.png) | ![Prometheus view showing the meteo target and scraped metrics](img/prometheus_sample.png) |
| *Meteo overview: live readings and 24-hour temperature, pressure, and humidity graphs.* | *Prometheus scraping the ESP32 `/metrics` endpoint and storing the time series.* |

```
ESP32 (http://192.168.1.133/metrics)
        │  Prometheus scrape, once per SCRAPE_INTERVAL (default 60 s)
        ▼
  Prometheus (:9090) ── TSDB in ./data/prometheus, RETENTION_TIME
        │
        ▼
  Grafana (:3000) ── provisioned "Meteo overview" dashboard
```

There is no exporter container: the firmware already serves
`text/plain; version=0.0.4` on `/metrics`, so Prometheus can use the device as
a scrape target as-is.

All persistent data is stored in `./data/` next to `docker-compose.yml` (Prometheus TSDB in `./data/prometheus`, Grafana DB in `./data/grafana`), so copying the whole project folder moves the stack and its history together.

## Quick start

Requirements: Docker Engine with Compose v2 (on Windows: Docker Desktop and
WSL2).

```bash
cd meteo-monitoring
cp .env.example .env      # optional; defaults already point at 192.168.1.133
docker compose up -d
```

Then open:

| Service    | URL                     | Notes                                    |
|------------|-------------------------|------------------------------------------|
| Grafana    | http://localhost:3000   | `admin` / password from `.env`           |
| Prometheus | http://localhost:9090   | Status → Targets should show `meteo` UP  |

The "Meteo overview" dashboard is provisioned automatically and set as the
Grafana home page. It shows current values plus 24 h history for temperature,
pressure and humidity.

Useful commands:

```bash
docker compose logs -f prometheus
docker compose ps
docker compose up -d                 # after changing .env
docker compose down                  # keeps ./data
```

## Configuration

All settings live in `.env` (copy of `.env.example`):

| Variable                  | Default                | Purpose                                      |
|---------------------------|------------------------|----------------------------------------------|
| `DEVICE_TARGET`           | `192.168.1.133:80`     | ESP32 Prometheus endpoint (`host:port`)      |
| `SCRAPE_INTERVAL`         | `60s`                  | Device poll interval = history resolution    |
| `RETENTION_TIME`          | `1y`                   | Prometheus retention                         |
| `PROMETHEUS_PORT`         | `9090`                 | Host port for Prometheus                     |
| `GRAFANA_PORT`            | `3000`                 | Host port for Grafana                        |
| `GRAFANA_ADMIN_USER`      | `admin`                | Grafana admin user                           |
| `GRAFANA_ADMIN_PASSWORD`  | `change-me`            | Grafana admin password — **change it**       |

`SCRAPE_INTERVAL` is the "once a minute" knob: Prometheus both polls the device
and writes one sample per series at that interval. Accepts Prometheus durations
(`15s`, `1m`, `5m`, ...).

Changing `.env` requires `docker compose up -d` (Compose recreates affected
containers). Prometheus itself does **not** expand environment variables in its
config file, so `prometheus/entrypoint.sh` renders `prometheus.yml.tmpl` into
`/tmp/prometheus.yml` at container start. After editing either file, apply it
with:

```bash
docker compose up -d --force-recreate prometheus
```

`curl -X POST http://localhost:9090/-/reload` only reloads the already rendered
config, so it will not pick up template or `.env` changes.

## Metrics and dashboard

The device exposes (see http://192.168.1.133/metrics):

| Metric                      | Meaning                                    |
|-----------------------------|--------------------------------------------|
| `meteo_temperature_celsius` | Air temperature (°C)                       |
| `meteo_humidity_percent`    | Relative humidity (%)                      |
| `meteo_pressure_mmhg`       | Pressure in mmHg (device native unit)      |
| `meteo_uptime_seconds`      | Device uptime (declared as counter)        |
| `meteo_wifi_rssi_dbm`       | Wi-Fi signal strength (dBm)                |

Prometheus adds `up{job="meteo"}` (1 = last scrape succeeded, 0 = device
unreachable) and `scrape_duration_seconds`. The dashboard uses `up` for the
device status panel and derives hectopascals with
`meteo_pressure_mmhg * 1.33322387415`.

When the device is unreachable, `up` drops to 0 immediately and the series go
stale after a few minutes, so the graphs show a gap instead of a misleading
flat line.

## Historical data

Readings are stored in `./data/prometheus` (TSDB blocks) and kept for
`RETENTION_TIME` (default 1 year). Grafana's database lives next to them in
`./data/grafana`. Both are plain folders inside the project, so copying or
moving the project folder carries the whole history. At a 60 s scrape interval
and five series, a year of history is only a few MB.

To back up the database:

```bash
docker compose stop
tar czf backup/prometheus-$(date +%F).tar.gz -C data/prometheus .
docker compose start
```

`docker compose down` (and even `down -v`) keeps `./data`; to delete the
history, remove the `data/` folder itself.

## Tweaking the dashboard

The dashboard is provisioned from `grafana/provisioning/dashboards/meteo.json`.
Edits made in the Grafana UI are stored in `./data/grafana` and survive
restarts, but they are not written back to the JSON file. To make a change
permanent in the repository, export the dashboard JSON and replace that file.

## Troubleshooting

| Symptom                              | Check                                                                       |
|--------------------------------------|-----------------------------------------------------------------------------|
| Prometheus target `meteo` is DOWN    | `curl http://192.168.1.133/metrics` from the host                           |
| Prometheus restarts / bad config     | `docker compose logs prometheus`; check `DEVICE_TARGET` is `host:port`      |
| Prometheus can't reach the device    | Ensure Docker can reach `192.168.1.133` (LAN/VPN, firewall); default bridge works |
| Grafana panels say "No data"         | Prometheus → Status → Targets; dashboard time range; `up` panel             |
| Device IP changed                    | Update `DEVICE_TARGET` in `.env`, then `docker compose up -d`               |
| Port already in use                  | Change `PROMETHEUS_PORT` / `GRAFANA_PORT` in `.env`                         |
| Stale or missing points              | Check `up` and Prometheus → Targets → scrape errors                         |

## Layout

```
.
├─ docker-compose.yml
├─ .env.example
├─ data/                         # runtime data (git-ignored, Docker creates it)
│  ├─ prometheus/                # TSDB blocks
│  └─ grafana/                   # Grafana database, users, UI edits
├─ prometheus/
│  ├─ prometheus.yml.tmpl        # scrape config template (env placeholders)
│  └─ entrypoint.sh              # renders the template -> /tmp/prometheus.yml
└─ grafana/
   └─ provisioning/
      ├─ datasources/prometheus.yml
      └─ dashboards/
         ├─ dashboards.yml
         └─ meteo.json           # temperature / pressure / humidity dashboard
```
